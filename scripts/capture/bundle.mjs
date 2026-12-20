import fs from 'node:fs';
import path from 'node:path';
import { release } from 'node:os';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { makeSiteBundle, commandsFromFiles, transitionIndex, sha256, stableJson, inside, safeRelative } from './data.mjs';
import { normalizeSnapshot } from './normalize.mjs';
import { captureOrigin, engineSummary, publicCapture, validateOrigin } from './provenance.mjs';

const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const write = (file, data) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, stableJson(data)); };
const quote = value => "'" + String(value).replaceAll("'", "'\\''") + "'";
const text = file => fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
const safeId = value => typeof value === 'string' && /^[a-z][a-z0-9-]*$/.test(value);
function filesIn(root) {
  return fs.readdirSync(root, { withFileTypes: true }).flatMap(item => item.isDirectory() ? filesIn(path.join(root, item.name)) : item.isFile() ? [path.join(root, item.name)] : []);
}
// Most artifacts share a handful of directories. Resolve each directory once,
// while rejecting file symlinks, rather than repeatedly resolving a Windows/WSL
// mount for every small JSON chunk.
function artifactResolver(root) {
  const base = fs.realpathSync(root), directories = new Map();
  return name => {
    const file = path.join(base, safeRelative(name)), parent = path.dirname(file);
    if (!directories.has(parent)) {
      const real = fs.realpathSync(parent);
      if (real !== base && !real.startsWith(base + path.sep)) throw new Error('Artifact directory escapes root');
      directories.set(parent, real);
    }
    if (!fs.lstatSync(file).isFile()) throw new Error('Artifact must be a regular file');
    return file;
  };
}
function sourceAt(directory) {
  const git = (...args) => execFileSync('git', ['-C', directory, ...args], { encoding: 'utf8', timeout: 15000 }).trim();
  const remote = git('remote', 'get-url', 'origin');
  return {
    root: fs.realpathSync(git('rev-parse', '--show-toplevel')),
    commit: git('rev-parse', 'HEAD'),
    dirty: !!git('status', '--porcelain', '--untracked-files=normal'),
    repository: remote.replace(/^git@github\.com:/, 'https://github.com/').replace(/\.git$/, ''),
  };
}
function recordedEngine(workspace) {
  return engineSummary(text(path.join(workspace, 'results/engine.txt')).trim(), read(path.join(workspace, 'results/engine.json')));
}
export function validateRecipe(recipe) {
  if (!safeId(recipe.product?.id) || typeof recipe.product.version !== 'string' || !recipe.product.version.trim() || !Array.isArray(recipe.examples) || recipe.examples.length !== 5) throw new Error('Recipe needs a product/version and five example groups');
  if (!Array.isArray(recipe.stages) || recipe.stages.length < 2 || recipe.stages.some(stage => !safeId(stage.id) || stage.id.includes('-to-') || typeof stage.label !== 'string' || !stage.label.trim()) || new Set(recipe.stages.map(stage => stage.id)).size !== recipe.stages.length) throw new Error('Declare distinct image stages with labels');
  if (!recipe.productRoots?.length || !recipe.commandRoots?.length || [...recipe.productRoots, ...recipe.commandRoots].some(root => !root.startsWith('/') || root === '/' || root.split('/').includes('..'))) throw new Error('Declare specific installed product roots and command roots');
  const groups = new Set();
  for (const group of recipe.examples) {
    if (!safeId(group.id) || groups.has(group.id) || !group.steps?.length) throw new Error('Invalid/duplicate example group');
    groups.add(group.id); const steps = new Set();
    for (const step of group.steps) {
      if (!safeId(step.id) || steps.has(step.id) || !step.argv?.length || step.argv.some(arg => typeof arg !== 'string' || arg.includes('\0')) || !step.assertions?.length || (step.stdin != null && typeof step.stdin !== 'string')) throw new Error('Invalid example step');
      steps.add(step.id);
      for (const assertion of step.assertions) if (!['stdout', 'stderr', 'exitCode'].includes(assertion.stream) || !['equals', 'includes', 'matches'].includes(assertion.op)) throw new Error('Unsupported assertion');
      if (!step.assertions.some(assertion => assertion.stream === 'exitCode' && assertion.op === 'equals' && Number.isInteger(assertion.value) && assertion.value >= 0 && assertion.value <= 255)) throw new Error('Every step must assert an expected exit code');
    }
  }
  return recipe;
}
export function prepare(workspace, recipeFile, toolDirectory, sourceRoot) {
  if (!sourceRoot || !toolDirectory) throw new Error('Product checkout and tool directory are required');
  if (process.platform !== 'linux' || (process.env.GITHUB_ACTIONS !== 'true' && !/microsoft/i.test(release()))) {
    throw new Error('Layered capture requires Linux GitHub Actions or WSL');
  }
  const source = sourceAt(sourceRoot), tool = sourceAt(toolDirectory);
  if (fs.realpathSync(sourceRoot) !== source.root) throw new Error('Expected the product repository root');
  return prepareCapture(workspace, recipeFile, toolDirectory, captureOrigin({
    sourceRepository: source.repository, sourceSha: source.commit, sourceDirty: source.dirty,
    toolSha: tool.commit, toolDirty: tool.dirty, engine: recordedEngine(workspace),
  }, process.env));
}
export function prepareCapture(workspace, recipeFile, toolDirectory, origin) {
  validateOrigin(origin);
  const recipe = validateRecipe(read(recipeFile));
  if (recipe.sourceRepository && recipe.sourceRepository !== origin.sourceRepository) throw new Error('Recipe repository mismatch');
  const sourceHashes = Object.fromEntries(filesIn(path.join(workspace, 'scripts')).map(file => [path.relative(workspace, file).split(path.sep).join('/'), sha256(fs.readFileSync(file))]));
  for (const file of filesIn(toolDirectory).filter(file => /\.(mjs|sh|yaml)$/.test(file))) sourceHashes[`tool/${path.relative(toolDirectory, file).split(path.sep).join('/')}`] = sha256(fs.readFileSync(file));
  const id = `capture-${new Date().toISOString().replace(/[^0-9]/g, '')}-${randomBytes(4).toString('hex')}`;
  const state = {
    ...origin, id, protocolVersion: 2, status: 'failed', sourceHashes,
    recipeSha256: sha256(fs.readFileSync(recipeFile)), capturedAt: new Date().toISOString(),
    platform: 'linux/amd64', base: recipe.base, errors: [],
    ...(recipe.fixtureOnly && { fixtureOnly: true }),
  };
  write(path.join(workspace, 'run.json'), state);
  const script = ['#!/usr/bin/env bash', 'set -euo pipefail', 'source /capture/scripts/common/record.sh', 'mkdir -p /capture/work /capture/results/examples', 'cd /capture/work'];
  for (const [name, value] of Object.entries(recipe.environment ?? {})) {
    if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) throw new Error('Invalid environment key');
    script.push(`export ${name}=${quote(value)}`);
  }
  fs.writeFileSync(path.join(workspace, 'scripts/prepare.sh'), recipe.prepare || ':\n');
  script.push('source /capture/scripts/prepare.sh > /capture/results/prepare.stdout 2> /capture/results/prepare.stderr', "printf '0\\n' > /capture/results/prepare.exit");
  for (const group of recipe.examples) {
    if (group.prepare) script.push(group.prepare);
    for (const step of group.steps) {
      const out = path.join(workspace, 'results/examples', group.id, step.id);
      fs.mkdirSync(out, { recursive: true }); fs.writeFileSync(path.join(out, 'stdin'), step.stdin ?? '');
      script.push(`capture_step ${quote(group.id)} ${quote(step.id)} ${step.argv.map(quote).join(' ')}`);
    }
  }
  fs.writeFileSync(path.join(workspace, 'scripts/cases.sh'), script.join('\n') + '\n');
  for (const file of filesIn(path.join(workspace, 'scripts'))) state.sourceHashes[path.relative(workspace, file).split(path.sep).join('/')] = sha256(fs.readFileSync(file));
  write(path.join(workspace, 'run.json'), state);
  return state;
}
export function parseExit(value) {
  if (!/^(0|[1-9][0-9]{0,2})\n?$/.test(value)) return null;
  const result = Number(value); return result <= 255 ? result : null;
}
export function stagesFromBuild(recipeFile, imagesFile, engine) {
  const bytes = fs.readFileSync(recipeFile);
  const recipe = validateRecipe(JSON.parse(bytes));
  const record = read(imagesFile);
  if (recipe.schemaVersion !== 1 || recipe.platform !== 'linux/amd64' ||
      record.schemaVersion !== 1 || !Array.isArray(record.stages) || !Number.isFinite(Date.parse(record.createdAt))) {
    throw new Error('Invalid recipe platform or image build record');
  }
  if (record.recipeSha256 !== sha256(bytes)) throw new Error('Recipe changed since the image build');
  if (!['podman', 'docker'].includes(record.engine) || engine !== record.engine) throw new Error('Image build engine mismatch');
  if (!isDeepStrictEqual(record.stages.map(stage => stage.id), recipe.stages.map(stage => stage.id))) {
    throw new Error('Build stages must match the recipe order');
  }
  const seen = new Set();
  return record.stages.map(({ id, image }) => {
    if (typeof image !== 'string' || !/^(sha256:)?[a-f0-9]{64}$/.test(image)) throw new Error('Invalid image ID for ' + id);
    const digest = image.replace(/^sha256:/, '');
    if (seen.has(digest)) throw new Error('Duplicate stage image ID');
    seen.add(digest);
    return { id, image };
  });
}
export function validateImages(workspace) {
  const names = text(path.join(workspace, 'results/stages.txt')).trim().split('\n');
  const recipe = read(path.join(workspace, 'recipe.json'));
  if (!isDeepStrictEqual(names, recipe.stages.map(stage => stage.id))) throw new Error('Image stages must match the recipe order');
  const stages = names.map(id => ({ id, image: read(path.join(workspace, `results/image-${id}.json`))[0] }));
  const imagesFile = path.join(workspace, 'results/build-images.json');
  const build = fs.existsSync(imagesFile) ? stagesFromBuild(path.join(workspace, 'recipe.json'), imagesFile,
    text(path.join(workspace, 'results/engine.txt')).trim()) : null;
  for (let index = 0; index < stages.length; index++) {
    const current = stages[index].image, parent = stages[index - 1]?.image;
    if (current.Architecture !== 'amd64' || current.Os !== 'linux' || !/^(sha256:)?[a-f0-9]{64}$/.test(current.Id) ||
        !Array.isArray(current.RootFS?.Layers) || !current.RootFS.Layers.length) throw new Error('Expected linux/amd64 image identity and layers');
    if (build && build[index].image.replace(/^sha256:/, '') !== current.Id.replace(/^sha256:/, '')) throw new Error('Inspection differs from build record');
    if (parent && (current.RootFS.Layers.length <= parent.RootFS.Layers.length || JSON.stringify(current.RootFS.Layers.slice(0, parent.RootFS.Layers.length)) !== JSON.stringify(parent.RootFS.Layers))) throw new Error(`${stages[index].id} does not extend the captured parent image`);
  }
  return stages;
}
function imageChain(stages, recipe) {
  return stages.map((stage, index) => ({
    id: stage.id, label: recipe.stages[index].label,
    imageId: stage.image.Id, parentImageId: stages[index - 1]?.image.Id ?? null,
  }));
}
export function differences(before, after, transition) {
  const output = [];
  for (const name of [...new Set([...before.keys(), ...after.keys()])].sort()) {
    const old = before.get(name), current = after.get(name);
    if (!old || !current) { output.push({ path: name, transition, change: old ? 'removed' : 'added', fields: [], before: old ?? null, after: current ?? null }); continue; }
    const keys = ['type', 'sha256', 'hashStatus', 'mode', 'uid', 'gid', 'linkTarget', 'acl', 'xattrs', 'capabilities', 'attributes', 'linuxFileFlags'];
    if (old.type === 'file' || current.type === 'file') keys.push('sizeBytes');
    const fields = keys.filter(key => JSON.stringify(old[key] ?? null) !== JSON.stringify(current[key] ?? null));
    if (JSON.stringify([...(old.hardlinkPaths ?? [])].sort()) !== JSON.stringify([...(current.hardlinkPaths ?? [])].sort())) fields.push('hardlinkPaths');
    if (fields.length) output.push({ path: name, transition, change: 'modified', fields, before: old, after: current });
  }
  return output;
}
function collectExamples(workspace, recipe, captureId) {
  return { schemaVersion: 1, captureId, product: recipe.product, preparation: { command: recipe.prepare ?? null, stdout: text(path.join(workspace, 'results/prepare.stdout')), stderr: text(path.join(workspace, 'results/prepare.stderr')), exitCode: parseExit(text(path.join(workspace, 'results/prepare.exit'))) }, examples: recipe.examples.map(group => {
    const steps = group.steps.map(step => {
      const directory = path.join(workspace, 'results/examples', group.id, step.id);
      const exitCode = parseExit(text(path.join(directory, 'exit')));
      const required = ['stdout', 'stderr', 'argv.nul', 'stdin', 'cwd'];
      const expectedArgv = Buffer.from(step.argv.join('\0') + '\0');
      const expectedCwd = step.cwd ?? '/capture/work';
      const cwd = text(path.join(directory, 'cwd')).trim();
      const ran = exitCode !== null && required.every(name => fs.existsSync(path.join(directory, name)))
        && fs.readFileSync(path.join(directory, 'argv.nul')).equals(expectedArgv)
        && fs.readFileSync(path.join(directory, 'stdin')).equals(Buffer.from(step.stdin ?? ''))
        && cwd === expectedCwd;
      const value = { ...step, cwd: cwd || expectedCwd, stdin: step.stdin ?? null, stdout: ran ? text(path.join(directory, 'stdout')) : null, stderr: ran ? text(path.join(directory, 'stderr')) : null, exitCode, status: ran ? 'passed' : 'not-run' };
      value.assertions = step.assertions.map(assertion => ({ ...assertion, passed: ran && (assertion.op === 'equals' ? value[assertion.stream] === assertion.value : assertion.op === 'includes' ? String(value[assertion.stream]).includes(String(assertion.value)) : new RegExp(assertion.value).test(String(value[assertion.stream]))) }));
      if (ran && value.assertions.some(assertion => !assertion.passed)) value.status = 'failed';
      if (ran && step.format === 'json') { try { value.result = JSON.parse(value.stdout); } catch { value.status = 'failed'; value.parseError = 'Declared JSON output is invalid'; } }
      return value;
    });
    return { ...group, steps, status: steps.every(step => step.status === 'passed') ? 'passed' : 'failed' };
  }) };
}
export function finish(workspace) {
  const recipe = validateRecipe(read(path.join(workspace, 'recipe.json'))), state = read(path.join(workspace, 'run.json'));
  if (state.recipeSha256 !== sha256(fs.readFileSync(path.join(workspace, 'recipe.json')))) throw new Error('Recipe changed during capture');
  for (const [name, expected] of Object.entries(state.sourceHashes).filter(([name]) => name.startsWith('scripts/'))) {
    if (!fs.existsSync(inside(workspace, name)) || sha256(fs.readFileSync(inside(workspace, name))) !== expected) state.errors.push(`Source changed during capture: ${name}`);
  }
  const stages = validateImages(workspace);
  const snapshots = stages.map(stage => {
    try {
      const result = normalizeSnapshot(path.join(workspace, 'results', stage.id), { stage: stage.id, imageId: stage.image.Id });
      // Exit 2 preserves per-command diagnostics; unsupported optional fields are
      // distinguished from failed traversal/hashing by the normalizer.
      if (![0, 2].includes(parseExit(text(path.join(workspace, `results/${stage.id}.exit`))))) { result.summary.complete = false; state.errors.push(`Collector exited unsuccessfully: ${stage.id}`); }
      fs.writeFileSync(path.join(workspace, `files.${stage.id}.jsonl`), [result.header, ...result.entries.values(), result.summary].map(item => JSON.stringify(item)).join('\n') + '\n');
      return result;
    } catch (error) { state.errors.push(`${stage.id}: ${error.message}`); return { entries: new Map(), header: {}, summary: { complete: false, entries: 0 } }; }
  });
  const final = snapshots.at(-1), base = snapshots[0], previous = snapshots.at(-2);
  const changes = [];
  for (let index = 1; index < stages.length; index++) changes.push(...differences(snapshots[index - 1].entries, snapshots[index].entries, `${stages[index - 1].id}-to-${stages[index].id}`));
  if (stages.length > 2) changes.push(...differences(base.entries, final.entries, `${stages[0].id}-to-${stages.at(-1).id}`));
  const finalChanges = new Set(differences(previous.entries, final.entries, 'product').map(item => item.path));
  const baseChanges = new Set(differences(base.entries, final.entries, 'total').map(item => item.path));
  const records = [...final.entries.values()].map(file => {
    const productRoot = recipe.productRoots.find(root => file.path === root || file.path.startsWith(root + '/'));
    const first = snapshots.findIndex(snapshot => snapshot.entries.has(file.path));
    const owned = !!productRoot && finalChanges.has(file.path);
    return { ...file, origin: owned ? 'product' : base.entries.has(file.path) && !baseChanges.has(file.path) ? 'system' : previous.entries.has(file.path) && !finalChanges.has(file.path) ? 'dependency' : 'unconfirmed', introducedAt: stages[first]?.id ?? stages.at(-1).id, ownership: owned ? { method: 'declared-install-root', root: productRoot, imageId: stages.at(-1).image.Id, recipeSha256: state.recipeSha256, note: '安装目录归属；缓存、系统工具及包装脚本不计为产品命令。' } : null };
  });
  const commands = commandsFromFiles(records, recipe), examples = collectExamples(workspace, recipe, state.id);
  state.stages = imageChain(stages, recipe);
  state.snapshots = Object.fromEntries(stages.map((stage, index) => [stage.id, snapshots[index].summary]));
  if (!isDeepStrictEqual(state.engine, recordedEngine(workspace))) throw new Error('Engine changed during capture');
  state.base = { ...(recipe.base ?? {}), image: stages[0].image.Id };
  if (!commands.length) state.errors.push('No product commands could be attributed');
  if (examples.preparation.exitCode !== 0 || parseExit(text(path.join(workspace, 'results/cases.exit'))) !== 0) state.errors.push('Example preparation or container execution failed');
  state.status = !state.errors.length && snapshots.every(snapshot => snapshot.summary.complete) && examples.examples.every(group => group.status === 'passed') ? 'passed' : 'partial';
  write(path.join(workspace, 'examples.json'), examples);
  fs.writeFileSync(path.join(workspace, 'differences.jsonl'), changes.map(item => JSON.stringify(item)).join('\n') + '\n');
  state.artifacts = {};
  for (const file of [...filesIn(path.join(workspace, 'results')), ...filesIn(path.join(workspace, 'scripts')), ...fs.readdirSync(workspace).filter(name => /^(recipe\.json|examples\.json|differences\.jsonl|files\..+\.jsonl)$/.test(name)).map(name => path.join(workspace, name))]) {
    const bytes = fs.readFileSync(file); state.artifacts[path.relative(workspace, file).split(path.sep).join('/')] = { sha256: sha256(bytes), sizeBytes: bytes.length };
  }
  write(path.join(workspace, 'run.json'), state);
  const site = path.join(workspace, 'site');
  makeSiteBundle(site, recipe, publicCapture(state), records, changes, commands, examples);
  console.log(JSON.stringify({ captureId: state.id, status: state.status, files: records.length, commands: commands.length, changes: changes.length, snapshots: state.snapshots, errors: state.errors }));
  return state;
}
export function verify(workspace) {
  const state = read(path.join(workspace, 'run.json')), site = path.join(workspace, 'site'), manifest = read(path.join(site, 'manifest.json'));
  if (manifest.schemaVersion !== 1 || state.protocolVersion !== 2 || !/^capture-[a-z0-9-]+$/.test(state.id) ||
      !['passed', 'partial', 'failed'].includes(state.status) || !isDeepStrictEqual(publicCapture(state), manifest.capture)) {
    throw new Error('Mixed or unsupported capture provenance');
  }
  for (const [root, artifacts] of [[workspace, state.artifacts], [site, manifest.artifacts]]) {
    const resolve = artifactResolver(root);
    if (!artifacts || !Object.keys(artifacts).length) throw new Error('Missing artifact hashes');
    for (const [name, expected] of Object.entries(artifacts)) {
      if (root === site && !name.startsWith(`runs/${state.id}/`)) throw new Error('Mixed capture artifact path');
      const bytes = fs.readFileSync(resolve(name));
      if (sha256(bytes) !== expected.sha256 || bytes.length !== expected.sizeBytes) throw new Error(`Artifact mismatch: ${name}`);
      if (root === site) { const value = JSON.parse(bytes); if (value.schemaVersion !== 1 || value.captureId !== state.id || (value.product && JSON.stringify(value.product) !== JSON.stringify(manifest.product))) throw new Error('Mixed batch or product'); }
    }
  }
  if (sha256(fs.readFileSync(path.join(workspace, 'recipe.json'))) !== state.recipeSha256) throw new Error('Recipe hash mismatch');
  const recipe = validateRecipe(read(path.join(workspace, 'recipe.json')));
  if (!isDeepStrictEqual(recipe.product, manifest.product)) throw new Error('Product mismatch');
  if (recipe.sourceRepository && recipe.sourceRepository !== state.sourceRepository) throw new Error('Recipe repository mismatch');
  if (!state.artifacts['results/engine.json'] || !state.artifacts['results/engine.txt'] ||
      !isDeepStrictEqual(state.engine, recordedEngine(workspace))) throw new Error('Engine evidence mismatch');
  if (Boolean(recipe.fixtureOnly) !== Boolean(state.fixtureOnly)) throw new Error('Fixture provenance mismatch');
  const chain = imageChain(validateImages(workspace), recipe);
  if (!isDeepStrictEqual(state.stages, chain) || state.base.image !== chain[0].imageId ||
      state.platform !== 'linux/amd64' || !Number.isFinite(Date.parse(state.capturedAt))) {
    throw new Error('Capture stages or platform do not match recorded images');
  }
  for (const name of [manifest.catalog, manifest.examples, manifest.fileIndex, manifest.diffIndex]) if (!manifest.artifacts[name]) throw new Error('Missing bundle entrypoint');
  const load = name => { if (!manifest.artifacts[name]) throw new Error('Unhashed chunk reference'); return read(inside(site, name)); };
  const fileIndex = load(manifest.fileIndex), diffIndex = load(manifest.diffIndex), paths = new Set();
  const examples = load(manifest.examples);
  if (!isDeepStrictEqual(examples, read(path.join(workspace, 'examples.json'))) ||
      !isDeepStrictEqual(examples, collectExamples(workspace, recipe, state.id)) ||
      examples.examples.some(group => group.steps.some(step => typeof step.cwd !== 'string' || !step.cwd.startsWith('/')))) throw new Error('Invalid example evidence or working directory');
  let count = 0, changes = 0;
  for (const directory of fileIndex.directories) {
    let directoryCount = 0;
    for (const name of directory.chunks) {
      const chunk = load(name);
      if (chunk.directory !== directory.path) throw new Error('Directory chunk mismatch');
      for (const file of chunk.files) {
        if (paths.has(file.path) || !file.path.startsWith('/') || (file.path === '/' ? '/' : path.posix.dirname(file.path)) !== directory.path) throw new Error('Duplicate or misplaced file');
        paths.add(file.path); directoryCount++;
      }
    }
    if (directoryCount !== directory.count) throw new Error('Directory count mismatch');
    count += directoryCount;
  }
  const transitions = transitionIndex(state.stages);
  for (const name of diffIndex.chunks) {
    const chunk = load(name);
    changes += chunk.changes.length;
    transitions.add(name, chunk.changes);
  }
  if (!isDeepStrictEqual(diffIndex.transitions, transitions.values())) throw new Error('Invalid transition index');
  if (count !== fileIndex.total || changes !== diffIndex.total) throw new Error('Index count mismatch');
  if (state.status === 'passed') {
    if (state.errors.length || chain.some(stage => !state.snapshots[stage.id]?.complete) ||
        examples.preparation.exitCode !== 0 || parseExit(text(path.join(workspace, 'results/cases.exit'))) !== 0 ||
        examples.examples.some(group => group.status !== 'passed')) throw new Error('Invalid passed status');
    // Partial captures may have missing/changed scripts. A successful capture
    // must bind the executed script bytes to the originally recorded inputs.
    for (const [name, hash] of Object.entries(state.sourceHashes)) {
      const archived = safeRelative(name).replace(/^tool\//, 'scripts/common/');
      if (!hash || state.artifacts[archived]?.sha256 !== hash) throw new Error('Invalid source hash: ' + name);
    }
    for (const name of Object.keys(state.artifacts).filter(name => name.startsWith('scripts/'))) {
      if (!state.sourceHashes[name]) throw new Error('Missing source hash: ' + name);
    }
  }
  return { state, manifest };
}
function readVersionIndex(destination) {
  const index = read(path.join(destination, 'versions.json'));
  const lock = read(path.join(destination, 'import-lock.json'));
  if (index.schemaVersion !== 1 || !Array.isArray(index.versions) || !index.versions.length || lock.schemaVersion !== 1 || lock.protocolVersion !== 2) throw new Error('Invalid version index or import lock');
  const seen = new Set(), captures = new Set();
  for (const item of index.versions) {
    if (typeof item.version !== 'string' || !item.version.trim() || seen.has(item.version) || captures.has(item.captureId) ||
      !safeId(item.product) || item.product !== lock.product || item.status !== 'passed' ||
      !/^capture-[a-z0-9-]+$/.test(item.captureId) || item.manifestFile !== `runs/${item.captureId}/manifest.json` ||
      !/^[a-f0-9]{64}$/.test(item.manifestSha256)) throw new Error('Invalid or duplicate version entry');
    seen.add(item.version);
    captures.add(item.captureId);
  }
  const current = index.versions.find(item => item.captureId === lock.captureId);
  if (!current || Object.entries(current).some(([key, value]) => lock[key] !== value)) throw new Error('Import lock does not match current version');
  return index;
}
export function pruneRuns(destination) {
  const activeIds = new Set(readVersionIndex(destination).versions.map(item => item.captureId));
  const runsDir = path.join(destination, 'runs');
  const removed = [];
  if (activeIds.size > 0 && fs.existsSync(runsDir)) {
    for (const entry of fs.readdirSync(runsDir, { withFileTypes: true })) {
      if (!entry.isDirectory() || activeIds.has(entry.name)) continue;
      if (!/^capture-[a-z0-9-]+$/.test(entry.name)) continue;
      fs.rmSync(inside(destination, `runs/${entry.name}`), { recursive: true, force: true });
      removed.push(entry.name);
    }
  }
  removed.sort();
  return { kept: [...activeIds].sort(), removed };
}
export function importBundle(workspace, destination) {
  const { state, manifest } = verify(workspace), source = path.join(workspace, 'site');
  if (state.status !== 'passed' || state.fixtureOnly) throw new Error('Only passed non-fixture evidence may be imported');
  const versionsFile = path.join(destination, 'versions.json');
  const runsDir = path.join(destination, 'runs');
  const versions = fs.existsSync(versionsFile) || fs.existsSync(path.join(destination, 'import-lock.json')) || (fs.existsSync(runsDir) && fs.readdirSync(runsDir).length)
    ? readVersionIndex(destination) : { schemaVersion: 1, versions: [] };
  if (versions.versions.some(item => item.product !== manifest.product.id)) throw new Error('Cannot mix products in one version index');
  fs.mkdirSync(destination, { recursive: true });
  for (const name of Object.keys(manifest.artifacts)) {
    const bytes = fs.readFileSync(inside(source, name)), target = inside(destination, name);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    if (fs.existsSync(target) && sha256(fs.readFileSync(target)) !== sha256(bytes)) throw new Error('Immutable batch already exists with different content');
    fs.writeFileSync(target, bytes);
  }
  const manifestFile = `runs/${state.id}/manifest.json`, bytes = fs.readFileSync(path.join(source, 'manifest.json'));
  if (fs.existsSync(inside(destination, manifestFile)) && sha256(fs.readFileSync(inside(destination, manifestFile))) !== sha256(bytes)) throw new Error('Immutable manifest changed');
  fs.writeFileSync(inside(destination, manifestFile), bytes);
  // A version index points at immutable manifests; changing the latest lock is atomic.
  const entry = { version: manifest.product.version, captureId: state.id, manifestFile, manifestSha256: sha256(bytes), product: manifest.product.id, status: state.status };
  versions.versions = [entry, ...versions.versions.filter(item => item.version !== entry.version)];
  write(versionsFile, versions);
  write(path.join(destination, 'import-lock.json.next'), { schemaVersion: 1, ...entry, sourceRepository: state.sourceRepository, sourceSha: state.sourceSha, toolSha: state.toolSha, protocolVersion: state.protocolVersion });
  fs.renameSync(path.join(destination, 'import-lock.json.next'), path.join(destination, 'import-lock.json'));
  const pruned = pruneRuns(destination);
  console.log(JSON.stringify({ imported: state.id, status: state.status, destination, pruned: pruned.removed }));
}
export function archive(workspace, destination) {
  const { state, manifest } = verify(workspace);
  if (fs.existsSync(destination)) throw new Error('Archive directory already exists');
  fs.mkdirSync(destination, { recursive: true });
  const directories = new Set([path.resolve(destination)]);
  for (const name of ['run.json', ...Object.keys(state.artifacts), 'site/manifest.json', ...Object.keys(manifest.artifacts).map(name => `site/${name}`)]) {
    const target = path.resolve(destination, safeRelative(name)), directory = path.dirname(target);
    if (!directories.has(directory)) { fs.mkdirSync(directory, { recursive: true }); directories.add(directory); }
    fs.copyFileSync(inside(workspace, name), target);
  }
  verify(destination);
  console.log(JSON.stringify({ archived: state.id, destination }));
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [command, ...args] = process.argv.slice(2);
  try {
    if (command === 'prepare') prepare(...args);
    else if (command === 'build-stages') {
      for (const { id, image } of stagesFromBuild(...args)) console.log(id + '=' + image);
    }
    else if (command === 'validate-images') validateImages(...args);
    else if (command === 'finish') { if (finish(...args).status !== 'passed') process.exitCode = 2; }
    else if (command === 'verify') console.log(JSON.stringify({ valid: true, status: verify(...args).state.status }));
    else if (command === 'import') importBundle(...args);
    else if (command === 'prune') console.log(JSON.stringify(pruneRuns(...args)));
    else if (command === 'archive') archive(...args);
    else throw new Error('bundle.mjs prepare|build-stages|validate-images|finish|verify|import|prune|archive');
  } catch (error) { console.error(error.stack); process.exitCode = 1; }
}
