import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { loadManifest } from '../scripts/lib/manifest.mjs'
import { makePlan, qualifyImage } from '../scripts/lib/plan.mjs'
import { runScenario, checkContainer, inspectEngine, inspectImage } from '../scripts/lib/runner.mjs'
import { checkEvidence } from '../scripts/lib/evidence.mjs'

const root = fileURLToPath(new URL('../', import.meta.url))
const load = id => loadManifest(root, 'scenarios/' + id + '.json')
const imageId = 'c'.repeat(64)
const local = {
  execution: 'local-wsl', engine: 'podman', pull: false, repository: 'xy2401/hello-docker',
  branch: 'main', workflowUrl: null, runId: 'wsl-fixture', attempt: '1',
  sourceSha: 'a'.repeat(40), toolSha: 'b'.repeat(40), sourceDirty: false, toolDirty: false,
}

async function run(t, id, mutate = () => {}, context = local) {
  const output = fs.mkdtempSync(path.join(os.tmpdir(), 'podman-fixture-'))
  t.after(() => {
    assert.equal(path.dirname(output), path.resolve(os.tmpdir()))
    assert(path.basename(output).startsWith('podman-fixture-'))
    fs.rmSync(output, { recursive: true, force: true })
  })
  const calls = []
  const execute = async (program, args, opts) => {
    calls.push({ program, args, timeout: opts.timeoutMs })
    let stdout = ''
    if (args[0] === 'info') stdout = JSON.stringify({ version: { Version: '5.7.0' }, host: { hostname: 'private-host', security: { rootless: true } } })
    if (args[0] === 'image' && args[1] === 'inspect') {
      stdout = JSON.stringify([{ Id: imageId, Architecture: 'amd64', Os: 'linux', Digest: args.at(-1).split('@')[1], Config: { Env: ['private-token'] } }])
    }
    if (args[0] === 'inspect') {
      stdout = JSON.stringify([{ Image: imageId, State: { Running: false, ExitCode: 0 }, Mounts: [], Hostname: 'private-host' }])
    }
    if (program === 'podman-compose' && args[0] === '--version') stdout = 'podman-compose version 1.5.0\n'
    if (program === 'python3') stdout = JSON.stringify({ services: { client: { image: opts.env.PYTHON_IMAGE }, server: { image: opts.env.PYTHON_IMAGE } } })
    if (args.includes('up')) stdout = 'http=200\npayload=hello-docker\n'
    if (args[0] === 'run') stdout = id === 'image-build' ? 'artifact=hello-docker\nbuild-only=absent\n' : 'container=hello-docker\nproc=readable\nGNU bash, version 5.2.37\n'
    const record = { stdout, stderr: '', exitCode: 0, error: null, timedOut: false, truncated: false, timeMs: 1, signal: null }
    mutate(program, args, record)
    return record
  }
  const result = await runScenario(root, load(id), output, { context, execute })
  const steps = JSON.parse(fs.readFileSync(path.join(output, 'steps.json')))
  return { calls, steps, result, output }
}

test('Podman plan qualifies registry names, requires immutable cached images, and never invokes a shell', () => {
  assert.equal(qualifyImage('alpine:3'), 'docker.io/library/alpine:3')
  assert.equal(qualifyImage('vendor/app:1'), 'docker.io/vendor/app:1')
  for (const ref of ['docker.io/library/bash:5', 'localhost:1234/ns/a', 'ghcr.io/test/app']) assert.equal(qualifyImage(ref), ref)
  const podman = makePlan(root, load('compose-http'), 'probe', { engine: 'podman' })
  const docker = makePlan(root, load('compose-http'))
  for (const plan of [docker, podman]) assert(!plan.prepare.some(s => s.phase === 'pull'))
  assert.deepEqual(docker.prepare.at(-1).args.slice(-3), ['config', '--format', 'json'])
  const yaml = podman.prepare.at(-1)
  assert.equal(yaml.program, 'python3')
  assert.match(yaml.args[1], /yaml\.safe_load/)
  assert.equal(yaml.args[2], 'podman-compose')
  assert.equal(yaml.args.at(-1), 'config')
  assert(!yaml.args.includes('--format'))
  assert.equal(podman.execute.program, 'podman-compose')
  assert(!podman.execute.args.includes('--pull'))
  assert(podman.execute.args.includes('--podman-run-args=--pull=never'))
  assert.equal(podman.inspect.args.at(-1), podman.name + '_client_1')
  assert.throws(() => makePlan(root, load('image-build'), 'probe', { engine: 'invalid' }), /Invalid engine/)
})

test('only cloud execution can enable explicit pulls; all fixture results remain test data', async t => {
  await assert.rejects(run(t, 'container-basics', undefined, { ...local, pull: true }), /Only GitHub Actions/)
  await assert.rejects(run(t, 'container-basics', undefined, { ...local, engine: 'docker' }), /rootless Podman/)
  const { calls, result } = await run(t, 'container-basics', undefined, { ...local, execution: 'github-actions', pull: true })
  assert.equal(calls.filter(call => call.args[0] === 'pull').length, 1)
  assert.equal(result.execution, 'fixture')
})

for (const id of ['container-basics', 'image-build', 'compose-http']) test(id + ' Podman checks image identity, uses scoped cleanup and omits private data', async t => {
  const { calls, steps, result, output } = await run(t, id)
  assert.equal(result.status, 'passed', result.errors.join('; '))
  assert.deepEqual(result.engine, { name: 'podman', version: '5.7.0', rootless: true })
  assert.equal(result.execution, 'fixture')
  assert.equal(Object.values(result.images)[0].id, 'sha256:' + imageId)
  assert(!calls.some(call => ['pull', 'prune'].includes(call.args[0])))
  assert(calls.some(call => call.args[0] === 'inspect'))
  assert(calls.some(call => call.args[0] === 'rm' || call.args.includes('down')))
  if (id === 'image-build') {
    const build = calls.find(call => call.args[0] === 'build')
    assert(build.args.includes('--pull=never') && build.args.includes('--force-rm'))
    assert.equal(result.builtImage.id, 'sha256:' + imageId)
  }
  const json = JSON.stringify({ result, steps })
  assert(!json.includes('private-host') && !json.includes('private-token'))
  assert(!json.includes(JSON.stringify(root).slice(1, -1)))
  assert.throws(() => checkEvidence(root, load(id), output), /Fixture/)
  assert.equal(checkEvidence(root, load(id), output, { allowFixture: true }).status, 'passed')
})

test('rootful and missing-cache cases stop before execution and never self-install or pull', async t => {
  const rootful = await run(t, 'container-basics', (_, args, output) => {
    if (args[0] === 'info') output.stdout = output.stdout.replace('"rootless":true', '"rootless":false')
  })
  assert.equal(rootful.calls.length, 1)
  assert.equal(rootful.result.status, 'failed')
  const missing = await run(t, 'image-build', (_, args, output) => {
    if (args[0] === 'image') Object.assign(output, { exitCode: 125, stderr: 'image not found' })
  })
  assert.equal(missing.result.status, 'failed')
  assert.deepEqual(missing.calls.map(call => call.args[0]), ['info', 'image'])
  assert.throws(() => inspectEngine('{"Client":{"Version":"1.0"}}', 'docker'), /metadata/)
  assert.throws(() => inspectEngine('{"ServerVersion":"27.2.0"}', 'docker'), /metadata/)
  assert.deepEqual(inspectEngine('{"ServerVersion":"27.2.0","SecurityOptions":["name=rootless"]}', 'docker'),
    { name: 'docker', version: '27.2.0', rootless: true })
})

test('timeouts trigger independent cleanup, wrong image IDs and unsafe mounts invalidate results', async t => {
  const expired = await run(t, 'container-basics', (_, args, output) => {
    if (args[0] === 'run') Object.assign(output, { timedOut: true, exitCode: 137, error: 'timed out' })
  })
  assert.equal(expired.result.status, 'failed')
  const cleanup = expired.calls.at(-1)
  assert.deepEqual(cleanup.args.slice(0, 4), ['rm', '--force', '--time', '2'])
  assert.equal(cleanup.timeout, 30000)
  const bad = await run(t, 'compose-http', (_, args, output) => {
    if (args[0] === 'inspect') output.stdout = output.stdout.replace(imageId, 'f'.repeat(64))
  })
  assert.equal(bad.result.status, 'failed')
  assert.match(bad.result.errors[0], /differs/)
  const image = JSON.stringify([{ Id: imageId, Digest: 'sha256:' + 'b'.repeat(64), Os: 'linux', Architecture: 'amd64' }])
  assert.throws(() => inspectImage(image, 'bash@sha256:' + 'a'.repeat(64), 'linux/amd64'), /digest/)
  const inspect = JSON.stringify([{ Image: imageId, State: { Running: false, ExitCode: 0 }, Mounts: [{ Destination: '/demos', RW: true }] }])
  assert.throws(() => checkContainer(inspect, { mounts: [{ target: '/demos' }] }, 'sha256:' + imageId), /read-only/)
})
