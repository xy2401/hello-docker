import assert from 'node:assert/strict';
import { test } from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { differences, stagesFromBuild, validateRecipe, validateImages, parseExit } from '../scripts/capture/bundle.mjs';
import { commandsFromFiles, transitionIndex, sha256 } from '../scripts/capture/data.mjs';

const stages = [{ id: 'ubuntu', label: 'Ubuntu' }, { id: 'sdkman', label: 'SDKMAN' }];

test('transition labels and chunk lists follow the captured stages', () => {
  const index = transitionIndex([...stages, { id: 'jdk', label: 'Java' }]);
  const first = { transition: 'ubuntu-to-sdkman' }, second = { transition: 'sdkman-to-jdk' };
  index.add('a', [first, first, second]);
  index.add('b', [second]);
  assert.deepEqual(index.values(), [
    { id: first.transition, label: 'Ubuntu → SDKMAN', chunks: ['a'], count: 2 },
    { id: second.transition, label: 'SDKMAN → Java', chunks: ['a', 'b'], count: 2 },
  ]);
  assert.throws(() => index.add('c', [{ transition: 'jdk-to-unknown' }]), /Unknown transition/);
});

test('empty or malformed exit evidence is never a successful exit', () => {
  for (const value of ['', '\n', ' ', '-1', '256', '0\ntruncated', '00']) assert.equal(parseExit(value), null);
  assert.equal(parseExit('0\n'), 0);
  assert.equal(parseExit('42'), 42);
});

test('stable filesystem diff distinguishes permissions, content, deletion and links from runtime metadata', () => {
  const entry = { path: '/file', type: 'file', mode: 0o100644, uid: 0, gid: 0, sha256: 'a', hashStatus: 'complete', sizeBytes: '1', inode: '1', times: { accessed: 1 } };
  const before = new Map([['/file', entry], ['/removed', { ...entry, path: '/removed' }], ['/link', { path: '/link', type: 'symlink', linkTarget: 'file' }]]);
  const after = new Map([['/file', { ...entry, inode: '100', times: { accessed: 100 } }], ['/link', { path: '/link', type: 'symlink', linkTarget: 'elsewhere' }]]);
  assert.deepEqual(differences(before, after, 'a-to-b').map(item => [item.path, item.change, item.fields]), [['/link', 'modified', ['linkTarget']], ['/removed', 'removed', []]]);
  after.set('/file', { ...entry, mode: 0o100600, sha256: 'b' });
  assert.deepEqual(differences(before, after, 'a-to-b')[0].fields, ['sha256', 'mode']);
});

test('generic recipe accepts unrelated software and rejects ambiguous ownership and duplicate step ids', () => {
  const recipe = { stages, product: { id: 'other-tool', version: '1.0' }, productRoots: ['/opt/other'], commandRoots: ['/opt/other/bin'], examples: Array.from({ length: 5 }, (_, i) => ({ id: `case-${i}`, steps: [{ id: 'version', argv: ['other', '--version'], assertions: [{ stream: 'exitCode', op: 'equals', value: 0 }] }] })) };
  assert.equal(validateRecipe(recipe), recipe);
  assert.throws(() => validateRecipe({ ...recipe, stages: [stages[0], { id: 'jdk' }] }), /stages/);
  assert.throws(() => validateRecipe({ ...recipe, productRoots: ['/'] }), /specific/);
  const invalid = structuredClone(recipe); invalid.examples[0].steps.push(invalid.examples[0].steps[0]);
  assert.throws(() => validateRecipe(invalid), /step/);
});

test('build input fixes the recipe, engine, ordered stage IDs and actual images before scanning', t => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'capture-record-'));
  t.after(() => {
    assert.equal(path.dirname(directory), os.tmpdir());
    assert.ok(path.basename(directory).startsWith('capture-record-'));
    fs.rmSync(directory, { recursive: true, force: true });
  });
  const recipe = {
    schemaVersion: 1, platform: 'linux/amd64', stages, product: { id: 'jdk', version: '1.0' },
    productRoots: ['/usr/lib/jvm'], commandRoots: ['/usr/bin'],
    examples: Array.from({ length: 5 }, (_, i) => ({ id: 'group-' + i, steps: [{
      id: 'run', argv: ['true'], assertions: [{ stream: 'exitCode', op: 'equals', value: 0 }],
    }] })),
  };
  const recipeFile = path.join(directory, 'recipe.json');
  const imagesFile = path.join(directory, 'results/build-images.json');
  fs.mkdirSync(path.join(directory, 'results'));
  fs.writeFileSync(recipeFile, JSON.stringify(recipe));
  const ids = [{ id: 'ubuntu', image: 'a'.repeat(64) }, { id: 'sdkman', image: 'sha256:' + 'b'.repeat(64) }];
  const record = { schemaVersion: 1, createdAt: new Date().toISOString(), engine: 'podman',
    recipeSha256: sha256(fs.readFileSync(recipeFile)), stages: ids };
  const read = props => {
    fs.writeFileSync(imagesFile, JSON.stringify({ ...record, ...props }));
    return stagesFromBuild(recipeFile, imagesFile, 'podman');
  };
  for (const change of [
    { schemaVersion: 0 }, { engine: 'docker' }, { createdAt: 'invalid' },
    { recipeSha256: 'c'.repeat(64) }, { stages: ids.toReversed() }, { stages: ids.slice(1) },
    { stages: [...ids, ids[0]] }, { stages: [ids[0], { id: 'sdkman', image: 'sdkman:latest' }] },
    { stages: [ids[0], { id: 'sdkman', image: 'sha256:' + ids[0].image }] },
  ]) assert.throws(() => read(change));
  assert.deepEqual(read({}), ids);
  fs.writeFileSync(path.join(directory, 'results/stages.txt'), 'ubuntu\nsdkman\n');
  fs.writeFileSync(path.join(directory, 'results/engine.txt'), 'podman\n');
  function inspect(id, image, layers) {
    fs.writeFileSync(path.join(directory, 'results/image-' + id + '.json'),
      JSON.stringify([{ Id: image, Os: 'linux', Architecture: 'amd64', RootFS: { Layers: layers } }]));
  }
  inspect('ubuntu', ids[0].image, ['base']);
  inspect('sdkman', 'b'.repeat(64), ['base', 'install']);
  assert.equal(validateImages(directory).length, 2);
  inspect('sdkman', 'c'.repeat(64), ['base', 'install']);
  assert.throws(() => validateImages(directory), /Inspection differs/);
});

test('captured image chain must use compatible architecture and actual parent layers', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'capture-chain-'));
  try {
    fs.mkdirSync(path.join(root, 'results'));
    fs.writeFileSync(path.join(root, 'recipe.json'), JSON.stringify({ stages }));
    fs.writeFileSync(path.join(root, 'results/stages.txt'), 'ubuntu\nsdkman\n');
    const image = { Id: 'a'.repeat(64), Architecture: 'amd64', Os: 'linux', RootFS: { Layers: ['base'] } };
    const write = (name, value) => fs.writeFileSync(path.join(root, `results/image-${name}.json`), JSON.stringify([value]));
    write('ubuntu', image); write('sdkman', { ...image, Id: 'b'.repeat(64), RootFS: { Layers: ['base', 'manager'] } });
    assert.equal(validateImages(root).length, 2);
    write('sdkman', { ...image, Id: 'b'.repeat(64), RootFS: { Layers: ['different', 'manager'] } });
    assert.throws(() => validateImages(root), /parent/);
    fs.writeFileSync(path.join(root, 'results/stages.txt'), 'sdkman\nubuntu\n');
    assert.throws(() => validateImages(root), /recipe order/);
  } finally {
    assert.equal(path.dirname(root), os.tmpdir());
    assert.ok(path.basename(root).startsWith('capture-chain-'));
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test('only executable product files and resolved links to them are commands', () => {
  const recipe = { commandRoots: ['/opt/tool/bin'], commandNotes: {} };
  const binary = { path: '/opt/tool/bin/real', type: 'file', origin: 'product', mode: 0o100755 };
  const link = { type: 'symlink', origin: 'product', path: '/opt/tool/bin/link', resolvedPath: binary.path };
  const loop = { ...link, path: '/opt/tool/bin/loop', resolvedPath: null, linkState: 'cycle' };
  assert.deepEqual(commandsFromFiles([binary, link, loop], recipe).map(item => item.name), ['real', 'link']);
  assert.deepEqual(commandsFromFiles([{ ...binary, origin: 'system' }, link], recipe), []);
});
