import assert from 'node:assert/strict'
import fs from 'node:fs'
import { evaluateAssertions, loadManifest } from './manifest.mjs'
import { verifyReviewLock, verifyTextInput } from './review-lock.mjs'
import { makePlan } from './plan.mjs'
import { checkComposeConfig, checkContainer, inspectImage } from './runner.mjs'
import { portableArgs, sha256, sourceHashes, within } from './paths.mjs'

// One-time audit of the immutable WSL pilot. Never import its executable
// scripts and never present the historical steps as a fresh scenario run.
const batch = 'local-20261004-e8ece368'
const files = ['run.mjs', 'data/preflight.json', 'data/latest.json', ...[
  'environment.json', 'summary.json', 'steps.json', 'before.json', 'after.json', 'verification.json',
].map(name => 'data/' + batch + '/' + name)]
const hashRecord = value => sha256(JSON.stringify(value))
const commit = /^[a-f0-9]{40}$/
const digest = /^[a-f0-9]{64}$/
const archiveAnchor = 'ad27a54692c777dce17159106beec7f6335d7e6ac50aeb1ab1646fefd93d8724'


function target(root, manifestPath) {
  const manifest = loadManifest(root, manifestPath)
  const project = manifestPath === 'support/docker/python-basic.json' && manifest.id === 'python-basic'
    ? 'hello-lang' : 'hello-docker'
  if (project === 'hello-docker') {
    assert(['container-basics', 'image-build', 'compose-http'].includes(manifest.id))
    assert.equal(manifestPath, 'scenarios/' + manifest.id + '.json')
  }
  return { project, manifest, plan: makePlan(root, manifest, batch, { engine: 'podman' }) }
}

// These inputs are text. Recreate only a uniform LF or CRLF Git checkout,
// never trim whitespace or allow arbitrary line-ending mixtures.
function checkSources(root, manifest, recorded) {
  const current = sourceHashes(root, manifest)
  assert.deepEqual(Object.keys(current).sort(), Object.keys(recorded).sort(), 'Source set changed')
  for (const [file, hash] of Object.entries(current)) {
    if (hash === recorded[file]) continue
    verifyTextInput(root, file, recorded[file])
  }
}

function successful(step, distro) {
  assert(step && !step.error && !step.timedOut && !step.truncated && !step.signal && step.exitCode === 0, 'Unsuccessful execution step')
  const seconds = step.command.args[7]
  assert(/^[1-9]\d*s$/.test(seconds) && parseInt(seconds, 10) <= 300)
  assert.deepEqual(step.command, {
    program: 'wsl.exe',
    args: ['--distribution', distro, '--exec', 'timeout', '--verbose', '--signal=TERM', '--kill-after=2s', seconds, 'env',
      ...Object.entries(step.env ?? {}).map(([k, v]) => k + '=' + v), step.program, ...step.args],
    env: {},
  })
}

function checkPreservation(before, after, all) {
  for (const resource of ['containers', 'networks', 'volumes', 'images']) {
    for (const [key, data] of [['before', before], ['after', after]]) {
      const step = all.find(s => s.phase === key + '-' + resource)
      assert.equal(step.exitCode, 0)
      assert.deepEqual(data[resource], JSON.parse(step.stdout))
    }
    const id = item => item.Id || item.id || item.Name || item.name
    for (const old of before[resource]) {
      const current = after[resource].find(item => id(item) === id(old))
      assert(current && id(old), 'Pre-existing resource removed')
      if (resource === 'containers') {
        assert.equal(current.State, old.State)
        assert.equal(current.ExitCode, old.ExitCode)
      }
    }
  }
  assert(!JSON.stringify(after).includes(batch), 'Pilot resources remain')
}

function readArchive(archiveRoot) {
  const read = file => fs.readFileSync(within(archiveRoot, file, { exists: true }))
  const entries = Object.fromEntries(files.map(file => [file, read(file)]))
  const archiveHashes = Object.fromEntries(files.map(file => [file, sha256(entries[file])]))
  assert.equal(hashRecord(archiveHashes), archiveAnchor, 'The original pilot archive was modified')
  const directory = 'data/' + batch + '/'
  const json = name => JSON.parse(entries[directory + name + '.json'])
  const summary = json('summary')
  const environment = json('environment')
  const preflight = JSON.parse(entries['data/preflight.json'])
  const validation = json('verification')
  const all = json('steps')
  assert.deepEqual(JSON.parse(entries['data/latest.json']), { directory: batch, passed: true })
  assert(preflight.containerRunsAuthorized && environment.distro === preflight.distro)
  assert.equal(environment.auditScriptSha256, archiveHashes['run.mjs'])
  assert(commit.test(environment.toolCommit))
  assert.equal(environment.podman.Client.Version, preflight.podman)
  assert.equal(environment.podman.Client.OsArch, 'linux/amd64')
  assert.match(environment.kernel, /microsoft.*WSL/i)
  for (const [phase, value] of [['tools', environment.podman], ['kernel', environment.kernel], ['compose-tool', environment.compose]]) {
    const step = all.find(s => s.phase === phase)
    successful(step, environment.distro)
    assert.deepEqual(phase === 'tools' ? JSON.parse(step.stdout) : step.stdout.trim(), value)
  }
  for (const record of [summary, validation]) {
    assert(record.schemaVersion === 1 && record.execution === 'local-podman' && record.passed && record.runId === batch)
  }
  assert(summary.fatal === null && summary.preservation.passed && summary.timeMs < 1200000)
  assert(validation.existingResourcesPreserved && validation.noTestResourcesRemain)
  checkPreservation(json('before'), json('after'), all)
  return { archiveHashes, summary, environment, preflight, validation, all, readCase: name => read(directory + name) }
}

// Compare actual WSL argv to the locked project. The pilot used different build
// flag ordering and a separate YAML-to-JSON step. Neither is executed here.
function checkSteps(root, archive, record, steps, manifest, plan) {
  const { all, environment, preflight, readCase } = archive
  const start = all.findIndex(s => s.phase === 'execute' && s.args.includes(plan.name))
  const local = steps.findIndex(s => s.phase === 'execute')
  assert(start >= local && local > 0)
  assert.deepEqual(steps, all.slice(start - local, start - local + steps.length), 'Steps differ from the original batch')
  for (const step of steps) successful(step, environment.distro)
  const find = phase => steps.find(s => s.phase === phase)
  const mount = steps.flatMap(s => s.args).map(a => a.match(/(?:^|source=)(\/mnt\/[^,]+?\/hello-(?:docker|lang))\//)?.[1]).find(Boolean)
  const compare = (actual, expected) => {
    assert.equal(actual.phase, expected.phase)
    assert.equal(actual.program, expected.program)
    assert.deepEqual(actual.env ?? {}, expected.env)
    assert.deepEqual(mount ? portableArgs(actual.args, mount) : actual.args, portableArgs(expected.args, fs.realpathSync(root)), 'Changed command')
  }
  const prepared = plan.prepare.filter(s => ['image', 'build', 'built-image'].includes(s.phase))
  const images = {}
  for (const [role, ref] of Object.entries(plan.images)) {
    const lock = ref.split('@')[1]
    assert(preflight.images.some(i => i.lock === lock))
    const pull = all.slice(0, start).find(s => s.phase === 'pull' && s.args.at(-1).endsWith('@' + lock))
    successful(pull, environment.distro)
    assert.equal(pull.program, 'podman')
    assert.deepEqual(pull.args.slice(0, 3), ['pull', '--platform', manifest.platform])
    const inspected = inspectImage(find('image').stdout, ref, manifest.platform)
    images[role] = { ref, id: inspected.id }
  }
  let builtImage = null
  let expected = images[manifest.imageRole]
  let command = manifest.command
  if (manifest.kind === 'build') {
    const build = prepared.find(s => s.phase === 'build')
    build.args.splice(build.args.indexOf('--pull=never'), 1)
    build.args.splice(build.args.indexOf('--label'), 0, '--pull=false')
    const ref = find('built-image').args.at(-1)
    builtImage = { ref, id: inspectImage(find('built-image').stdout, ref, manifest.platform).id }
    expected = builtImage
  }
  if (manifest.kind === 'compose') {
    const config = find('compose-config')
    const parsed = find('compose-config-json')
    assert.equal(config.stdout, readCase(record.scenario + '/config.yaml').toString('utf8'))
    const client = checkComposeConfig(parsed.stdout, manifest, plan.images)
    command = JSON.parse(parsed.stdout).services[manifest.compose.exitService].command
    expected = Object.values(images).find(i => i.ref === client)
    prepared.push({ ...plan.execute, phase: 'compose-config', args: [...plan.execute.args.slice(0, plan.execute.args.indexOf('up')), 'config'] })
    prepared.push({ phase: 'compose-config-json', program: 'python3', env: {}, args: [
      '-c', 'import sys,yaml,json; print(json.dumps(yaml.safe_load(open(sys.argv[1]))))',
      mount.slice(0, -record.project.length) + 'reports/podman-local-2026-10-05/data/' + batch + '/compose-http/config.yaml',
    ] })
  }
  const calls = steps.filter(s => s.phase !== 'pull')
  const sequence = [...prepared, plan.execute, plan.inspect, ...plan.cleanup]
  assert.equal(calls.length, sequence.length)
  sequence.forEach((step, i) => compare(calls[i], step))
  const inspect = find('container-inspect').stdout
  checkContainer(inspect, manifest, expected.id)
  const container = JSON.parse(inspect)[0]
  assert.equal(container.Name, plan.inspect.args[1])
  assert.deepEqual(container.Config.Cmd, command)
  for (const input of manifest.mounts) {
    assert(container.Mounts.some(m => m.Destination === input.target && m.Source === mount + '/' + input.source && !m.RW))
  }
  return { images, builtImage, execution: find('execute') }
}

export function reviewPodman(archiveRoot, projectRoot, manifestPath) {
  const { project, manifest, plan } = target(projectRoot, manifestPath)
  const archive = readArchive(archiveRoot)
  const { environment, validation, summary, archiveHashes, readCase } = archive
  const read = file => readCase(manifest.id + '/' + file)
  const record = JSON.parse(read('result.json'))
  assert.deepEqual(record, summary.results.find(r => r.scenario === manifest.id), 'Scenario result differs from the original summary')
  assert.deepEqual(record.effectiveManifest, { ...manifest, resolvedImages: plan.images })
  assert(validation.checks.some(c => c.scenario === manifest.id && c.passed && c.sourceHashes && c.artifacts && c.execution && c.assertions))
  assert(record.execution === 'local-podman' && record.project === project && record.resourceName === plan.name)
  assert(record.passed && record.exitCode === 0 && record.expected === 'success' && !record.errors.length)
  checkSources(projectRoot, manifest, record.sourceHashes)
  for (const file of ['steps.json', 'stdout.txt', 'stderr.txt']) assert.equal(sha256(read(file)), record.artifacts[file], 'Changed artifact: ' + file)
  const { images, builtImage, execution } = checkSteps(projectRoot, archive, record, JSON.parse(read('steps.json')), manifest, plan)
  assert.equal(execution.exitCode, record.exitCode)
  assert.equal(execution.stdout, read('stdout.txt').toString('utf8'))
  assert.equal(execution.stderr, read('stderr.txt').toString('utf8'))
  assert.deepEqual(record.assertions, evaluateAssertions(manifest, execution.stdout, execution.stderr))
  // The Compose stdout also contains unrelated container IDs and server logs.
  const compose = manifest.kind === 'compose'
  const stdout = compose
    ? execution.stdout.replace(/\x1b\[[0-9;]*m/g, '').split('\n').filter(line => line.startsWith('[client] | ')).map(line => line.slice(11) + '\n').join('')
    : execution.stdout
  const review = {
    schemaVersion: 1, kind: 'podman-review', execution: 'local-wsl',
    engine: { name: 'podman', version: environment.podman.Client.Version, rootless: null },
    platform: manifest.platform, workflowUrl: null, runId: batch, project, scenarioId: manifest.id, status: 'passed',
    sourceSha: record.sourceCommit, toolSha: environment.toolCommit, sourceHashes: record.sourceHashes, sourceDirty: null, toolDirty: null,
    capturedAt: record.capturedAt, timeMs: record.timeMs, exitCode: record.exitCode, images, builtImage,
    composeVersion: compose ? archive.preflight.podmanCompose : null,
    stdout, stdoutScope: compose ? 'client' : 'complete', outputSha256: sha256(stdout), stderr: execution.stderr,
    assertions: record.assertions, artifacts: record.artifacts, archiveHashes,
  }
  return validateReview({ ...review, reviewSha256: hashRecord(review) }, projectRoot, manifestPath)
}

// Portable verification for a product checkout without the original 2026
// archive. The public projection includes hashes for the raw, unfiltered files.
export function validateReview(review, projectRoot, manifestPath) {
  const { project, manifest, plan } = target(projectRoot, manifestPath)
  verifyReviewLock(review, manifest.id)
  assert.equal(hashRecord(review.archiveHashes), archiveAnchor, 'Unexpected pilot archive')
  assert(review.schemaVersion === 1 && review.kind === 'podman-review' && review.execution === 'local-wsl' && review.runId === batch)
  assert(review.engine.name === 'podman' && review.engine.rootless === null && /^\d+\.\d+\.\d+$/.test(review.engine.version))
  assert(review.sourceDirty === null && review.toolDirty === null && review.workflowUrl === null)
  assert(review.status === 'passed' && review.exitCode === 0 && review.scenarioId === manifest.id && review.project === project)
  assert(commit.test(review.sourceSha) && commit.test(review.toolSha) && review.platform === manifest.platform)
  assert(Number.isFinite(Date.parse(review.capturedAt)) && Number.isInteger(review.timeMs) && review.timeMs >= 0)
  checkSources(projectRoot, manifest, review.sourceHashes)
  assert.deepEqual(Object.keys(review.images), Object.keys(plan.images))
  for (const [role, ref] of Object.entries(plan.images)) {
    assert.equal(review.images[role].ref, ref)
    assert(/^sha256:[a-f0-9]{64}$/.test(review.images[role].id))
  }
  if (manifest.kind === 'build') {
    assert.equal(review.builtImage.ref, plan.prepare.find(s => s.phase === 'built-image').args.at(-1))
    assert(/^sha256:[a-f0-9]{64}$/.test(review.builtImage.id))
  } else assert.equal(review.builtImage, null)
  const compose = manifest.kind === 'compose'
  assert.equal(review.stdoutScope, compose ? 'client' : 'complete')
  if (compose) assert(/^\d+\.\d+\.\d+$/.test(review.composeVersion))
  else assert.equal(review.composeVersion, null)
  assert.deepEqual(Object.keys(review.artifacts).sort(), ['stderr.txt', 'stdout.txt', 'steps.json'])
  assert(Object.values(review.artifacts).every(hash => digest.test(hash)))
  assert.equal(sha256(review.stderr), review.artifacts['stderr.txt'])
  assert.equal(sha256(review.stdout), review.outputSha256)
  if (!compose) assert.equal(review.outputSha256, review.artifacts['stdout.txt'])
  assert.deepEqual(review.assertions, evaluateAssertions(manifest, review.stdout, review.stderr))
  assert(review.assertions.length && review.assertions.every(a => a.passed))
  return review
}
