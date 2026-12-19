import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';

export const sha256 = bytes => createHash('sha256').update(bytes).digest('hex');
export const stableJson = value => JSON.stringify(value, null, 2) + '\n';

export function safeRelative(name) {
  if (typeof name !== 'string' || !name || name.startsWith('/') || name.includes('\\') || name.split('/').some(part => !part || part === '.' || part === '..') || /[\0\r\n:]/.test(name)) throw new Error(`Unsafe artifact path: ${name}`);
  return name;
}
export function inside(root, relative) {
  const result = path.resolve(root, safeRelative(relative));
  const base = path.resolve(root);
  if (!result.startsWith(base + path.sep)) throw new Error('Artifact escapes root');
  let ancestor = result;
  while (!fs.existsSync(ancestor)) ancestor = path.dirname(ancestor);
  const realRoot = fs.realpathSync(base);
  const realAncestor = fs.realpathSync(ancestor);
  if (realAncestor !== realRoot && !realAncestor.startsWith(realRoot + path.sep)) throw new Error('Artifact symlink escapes root');
  return result;
}

export function commandsFromFiles(files, recipe) {
  const byPath = new Map(files.map(file => [file.path, file]));
  return files.filter(file => {
    const target = file.type === 'symlink' ? byPath.get(file.resolvedPath) : file;
    return file.origin === 'product' && target?.origin === 'product' && target.type === 'file'
      && (target.mode & 0o111) && recipe.commandRoots.some(root => file.path.startsWith(root + '/') && !file.path.slice(root.length + 1).includes('/'));
  }).map(file => {
    const name = path.posix.basename(file.path);
    return { id: file.path, name, path: file.path, realPath: file.resolvedPath ?? file.path,
      sha256: (byPath.get(file.resolvedPath) ?? file).sha256, ownership: file.ownership,
      purpose: recipe.commandNotes[name]?.purpose ?? '发行包内辅助命令；用途说明待补充。',
      category: recipe.commandNotes[name]?.category ?? '辅助工具', verified: true };
  });
}

// Build the transition index as chunks pass through, without re-reading them per stage.
export function transitionIndex(stages) {
  const labels = new Map(stages.map(stage => [stage.id, stage.label]));
  const entries = new Map();
  return {
    add(chunk, changes) {
      for (const { transition: id } of changes) {
        if (!entries.has(id)) {
          const [before, after, extra] = id.split('-to-');
          if (extra !== undefined || !labels.has(before) || !labels.has(after)) throw new Error('Unknown transition stage');
          entries.set(id, { id, label: `${labels.get(before)} → ${labels.get(after)}`, count: 0, chunks: [] });
        }
        const transition = entries.get(id);
        transition.count++;
        if (transition.chunks.at(-1) !== chunk) transition.chunks.push(chunk);
      }
    },
    values: () => [...entries.values()],
  };
}

export function makeSiteBundle(destination, recipe, capture, files, differences, commands, examples) {
  fs.mkdirSync(destination, { recursive: true });
  const artifacts = {};
  const prefix = `runs/${capture.id}`;
  if (!/^[a-z0-9-]{1,100}$/.test(capture.id)) throw new Error('Invalid capture id');
  const write = (name, value) => {
    const relative = `${prefix}/${name}`, bytes = Buffer.from(stableJson(value));
    const file = inside(destination, relative);
    fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, bytes);
    artifacts[relative] = { sha256: sha256(bytes), sizeBytes: bytes.length };
    return relative;
  };
  const catalog = write('catalog.json', { schemaVersion: 1, captureId: capture.id, product: recipe.product, commands });
  const exampleFile = write('examples.json', examples);
  const directories = new Map();
  for (const file of files) {
    const directory = file.path === '/' ? '/' : path.posix.dirname(file.path);
    if (!directories.has(directory)) directories.set(directory, []);
    directories.get(directory).push(file);
  }
  const index = [];
  for (const [directory, items] of [...directories].sort(([a], [b]) => a.localeCompare(b))) {
    const chunks = [];
    items.sort((a, b) => a.path.localeCompare(b.path));
    for (let start = 0; start < items.length; start += 500) chunks.push(write(`files/${sha256(directory).slice(0, 16)}-${start / 500}.json`, { schemaVersion: 1, captureId: capture.id, directory, files: items.slice(start, start + 500) }));
    index.push({ path: directory, count: items.length, chunks });
  }
  const fileIndex = write('file-index.json', { schemaVersion: 1, captureId: capture.id, total: files.length, directories: index });
  const chunks = [], transitions = transitionIndex(capture.stages);
  for (let start = 0; start < differences.length; start += 250) {
    const changes = differences.slice(start, start + 250);
    const chunk = write(`diff/${start / 250}.json`, { schemaVersion: 1, captureId: capture.id, changes });
    chunks.push(chunk);
    transitions.add(chunk, changes);
  }
  const diff = write('diff-index.json', { schemaVersion: 1, captureId: capture.id, total: differences.length, chunks, transitions: transitions.values() });
  const manifest = { schemaVersion: 1, product: recipe.product, capture, catalog, examples: exampleFile, fileIndex, diffIndex: diff, artifacts };
  fs.writeFileSync(path.join(destination, 'manifest.json'), stableJson(manifest));
  return manifest;
}
