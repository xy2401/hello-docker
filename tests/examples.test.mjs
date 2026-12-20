import assert from 'node:assert/strict'
import { test } from 'node:test'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { createHash } from 'node:crypto'
import { buildBatch, createSession, selectExamples } from '../scripts/examples/collect.mjs'
import { readExample, verifyRecord } from '../scripts/examples/record.mjs'
import { toolRecords } from '../scripts/examples/tools.mjs'

const id = 'sha256:' + 'a'.repeat(64)
const digest = 'sha256:' + 'b'.repeat(64)
const ref = 'registry.invalid/demo@' + digest
const source = 'demos/java/Hello.java'
const task = {
  repository: 'hello-lang', sourceFile: source, language: 'java', version: '21', imageKey: 'JDK',
  versionArgv: ['java', '-version'], argv: ['java', '/src/Hello.java'],
  assertion: 'value', assertVersion: text => assert.match(text, /version "21/),
  assertOutput: text => assert.equal(text, '42\n'),
}
const probe = { ...task, sourceFile: 'demos/java/env', argv: null }
const ctx = {
  engine: 'podman', repository: 'xy2401/hello-lang', sourceSha: 'd'.repeat(40), sourceDirty: false,
  toolSha: 'c'.repeat(40), toolDirty: false, execution: 'local-wsl', workflowUrl: null,
}
const version = 'openjdk version "21.0.1"\n'
const ok = (stdout, stderr = '') => ({ stdout, stderr, exitCode: 0, timeMs: 2 })

function setup(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'example-test-'))
  t.after(() => fs.rmSync(root, { recursive: true, force: true }))
  fs.mkdirSync(path.join(root, 'demos/java/docker'), { recursive: true })
  fs.writeFileSync(path.join(root, source), 'class Hello {}\r\n')
  return root
}

function session(root, log, override = {}, context = ctx) {
  return createSession(root, context.engine, async (engine, args) => {
    assert.equal(engine, context.engine)
    log.push(args)
    const mock = override[args[0]]
    if (mock) return mock(args)
    if (args[0] === 'info') return ok(JSON.stringify(engine === 'podman'
      ? { version: { Version: '5.7.0' }, host: { security: { rootless: true } } }
      : { ServerVersion: '27.0.5', SecurityOptions: [] }))
    if (args[0] === 'image') return ok(JSON.stringify([{ Id: id.slice(7), Os: 'linux', Architecture: 'amd64', Digest: digest }]))
    if (args[0] === 'rm') return ok('')
    assert.equal(args[0], 'run')
    assert(args.includes('--network=none') && args.includes('--pull=never') && args.includes(id))
    if (args.at(-1) === '-version') return ok('', version)
    const folder = args[args.indexOf('-v') + 1].split(':/src:ro')[0]
    assert.deepEqual(fs.readdirSync(folder), ['Hello.java'])
    assert.equal(fs.readFileSync(path.join(folder, 'Hello.java'), 'utf8'), 'class Hello {}\n')
    return ok('42\n')
  }, () => context)
}

test('a verified dataset is read-only and the answer file stays outside the container', async t => {
  const root = setup(t)
  const original = process.env.HELLO_DATASET_DIR
  process.env.HELLO_DATASET_DIR = root
  t.after(() => {
    if (original === undefined) delete process.env.HELLO_DATASET_DIR
    else process.env.HELLO_DATASET_DIR = original
  })
  const file = 'demos/java/reference.json'
  const mount = 'fixtures/reference.json'
  const demo = { ...task, dataset: { mount, name: 'sample.bin' }, extraFiles: [{ file, mount }] }
  const dataset = { name: 'sample.bin', bytes: 3, sha256: createHash('sha256').update('abc').digest('hex') }
  fs.writeFileSync(path.join(root, file), JSON.stringify({ dataset, answer: 42 }))
  const raw = path.join(root, dataset.name)
  fs.writeFileSync(raw, 'abc')
  let invoked = 0
  const worker = await session(root, [], { run(args) {
    if (args.at(-1) === '-version') return ok('', version)
    invoked++
    const mounts = args.filter((_, i) => args[i - 1] === '-v')
    assert.equal(mounts.length, 2)
    assert(mounts.some(m => m.endsWith(':/src:ro')))
    const staged = mounts.find(m => m.endsWith(':/dataset:ro')).split(':/dataset:ro')[0]
    assert.deepEqual(fs.readdirSync(staged), ['sample.bin'])
    assert.equal(fs.readFileSync(path.join(staged, 'sample.bin'), 'utf8'), 'abc')
    assert(!fs.existsSync(path.resolve(staged, '..', mount)))
    return ok('42\n')
  } })
  const run = () => buildBatch(root, [{ task: demo, ref }], worker)
  const wrong = { ...demo, dataset: { mount, name: 'other.bin' } }
  await assert.rejects(buildBatch(root, [{ task: wrong, ref }], worker), /does not match/)
  const record = [...(await run()).values()][0].record
  assert.equal(record.recipe.files[1].file, file)
  fs.writeFileSync(raw, 'xyz')
  await assert.rejects(run, /checksum mismatch/)
  fs.writeFileSync(raw, 'ab')
  await assert.rejects(run, /pinned size/)
  assert.equal(invoked, 1)
})

test('dataset exercises require their input name or an explicit example path', () => {
  const movie = { ...task, sourceFile: 'demos/java/vectors/Read.java', dataset: { name: 'movies.f32', mount: 'fixtures/ref.json' } }
  const select = args => selectExamples([task, movie], args, { JDK: ref }).selected.map(x => x.task)
  assert.deepEqual(select(['--lang', 'java']), [task])
  assert.deepEqual(select(['--dataset', 'movies.f32']), [movie])
  assert.deepEqual(select(['--example', movie.sourceFile]), [movie])
  assert.throws(() => select(['--lang', 'java', '--dataset', 'unknown']), /No matching/)
  assert.throws(() => select(['--dataset', 'movies.f32', '--example', task.sourceFile]), /No matching/)
})

test('selectors require a scoped request and an immutable image, with no implicit pulls', () => {
  const tasks = [task, probe, { ...task, version: '25', sourceFile: 'demos/java/other', imageKey: 'JDK25' }]
  const choose = args => selectExamples(tasks, args, { JDK: ref })
  assert.throws(() => choose([]), /Select/)
  assert.throws(() => choose(['--example', 'demos/java/../evil']), /No matching/)
  assert.throws(() => choose(['--lang', 'java', '--image', id]), /one image family/)
  assert.throws(() => choose(['--example', source, '--image', 'demo:latest']), /immutable/)
  assert.throws(() => choose(['--lang', 'java', '--pull']))
  assert.equal(choose(['--example', source]).selected.length, 1)
  assert.equal(choose(['--lang', 'java', '--version', '21']).selected.length, 2)
})

test('WSL records include version stderr, command and only selected sources, rechecked on read', async t => {
  const root = setup(t)
  const log = []
  const batch = await buildBatch(root, [{ task, ref }, { task: probe, ref }], await session(root, log))
  assert.deepEqual(log.map(args => args[0]), ['info', 'image', 'run', 'run'])
  assert.equal(batch.size, 2)
  for (const [file, { record, task: item }] of batch) {
    assert(!fs.existsSync(file))
    fs.writeFileSync(file, JSON.stringify(record))
    const view = readExample(root, item)
    assert.equal(view.output, item.argv ? '42\n' : version.trim())
    assert.equal(view.engine.name, 'podman')
    assert.equal(view.execution, 'local-wsl')
    assert.equal(view.imageId, id)
    assert.equal(view.sourceSha, ctx.sourceSha)
    assert.throws(() => verifyRecord(root, item, { ...record, imageId: digest }), /Corrupt/)
  }
  assert.throws(() => readExample(root, { ...task, argv: ['java', 'Else'] }), /changed/)
  fs.writeFileSync(path.join(root, source), 'class Else {}')
  assert.throws(() => readExample(root, task), /changed/)
})

test('Docker requires Actions and stamped workflow origin, while WSL requires rootless Podman', async t => {
  const root = setup(t)
  await assert.rejects(session(root, [], {}, { ...ctx, engine: 'docker' }), /WSL/)
  await assert.rejects(session(root, [], {}, { ...ctx, execution: 'fixture' }), /origin/)
  await assert.rejects(session(root, [], {}, { ...ctx, execution: 'local' }), /origin/)
  const cloud = { ...ctx, execution: 'github-actions', engine: 'docker', workflowUrl: 'https://github.com/xy2401/hello-lang/actions/runs/14' }
  for (const engine of ['docker', 'podman']) {
    const run = await session(root, [], {}, { ...cloud, engine })
    const records = await buildBatch(root, [{ task, ref: id }], run)
    const { record } = [...records.values()][0]
    assert.equal(verifyRecord(root, task, record).workflowUrl, cloud.workflowUrl)
  }
})

test('no publication on changed digest, nonzero exit, invalid field assertion or missing input', async t => {
  const root = setup(t)
  const capture = async (overrides, image = ref) => buildBatch(root, [{ task, ref: image }], await session(root, [], overrides))
  await assert.rejects(capture({}, digest), /mismatch/)
  await assert.rejects(capture({}, 'image@' + id), /digest mismatch/)
  await assert.rejects(capture({ run: () => ({ ...ok('fake'), exitCode: 2 }) }), /failed/)
  await assert.rejects(capture({ run: () => ({ ...ok(version), truncated: true }) }), /failed/)
  await assert.rejects(capture({ run: args => args.at(-1) === '-version' ? ok(version) : ok('fake') }), /42/)
  await assert.rejects(capture({ run: () => ok('openjdk version "17"') }), /21/)
  fs.unlinkSync(path.join(root, source))
  await assert.rejects(capture({}), /ENOENT/)
  assert.equal(fs.existsSync(path.join(root, source + '.example.json')), false)
})

test('tool inventory checks the selected example image and never executes a demo', async t => {
  const root = setup(t)
  const batch = await buildBatch(root, [{ task, ref }], await session(root, []))
  const item = { repository: 'hello-lang', id: 'java', keys: ['JDK'], examples: [[task, 0]] }
  const log = []
  const tools = await session(root, log, { run: () => ok('PATH=/bin\njava\n') })
  await assert.rejects(toolRecords(root, item, tools, [ref]), /First capture/)
  for (const [file, { record }] of batch) fs.writeFileSync(file, JSON.stringify(record))
  const outputs = await toolRecords(root, item, tools, [ref])
  assert.equal(outputs.size, 3)
  assert.match([...outputs.values()][1], /Hello.java.+local-wsl/)
  assert(log.every(args => !args.includes('/src/Hello.java')))
  await assert.rejects(toolRecords(root, { ...item, required: ['javac'] }, tools, [ref]), /Required tool missing/)
  const checked = await toolRecords(root, { ...item, required: ['java'], checkSession: async () => 'sum=29' }, tools, [ref])
  assert.match([...checked.values()][1], /sum=29/)
})
