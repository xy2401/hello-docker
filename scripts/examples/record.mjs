// Build-time reader. This module and capture/provenance.mjs also ship with each site.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { validateOrigin } from '../capture/provenance.mjs'

const hash = text => createHash('sha256').update(text).digest('hex')
const imageId = /^sha256:[0-9a-f]{64}$/
const repositoryDigest = /^[a-z0-9][a-z0-9._:/-]*@sha256:[a-f0-9]{64}$/
export const immutableImage = ref => typeof ref === 'string' && (imageId.test(ref) || repositoryDigest.test(ref))

function inputPath(root, name) {
  assert.match(name, /^(demos|scripts|compose)\/(?:[\w.-]+\/)*[\w.-]+$/)
  assert(!name.split('/').some(part => part === '.' || part === '..'), 'Invalid example path')
  const file = path.resolve(root, name)
  // Check existing parents as well: a symlinked directory could redirect output.
  const parent = fs.realpathSync(path.dirname(file))
  assert.equal(parent, path.join(fs.realpathSync(root), path.dirname(name)), 'Unexpected link in example path')
  const stat = fs.lstatSync(file, { throwIfNoEntry: false })
  assert(!stat || stat.isFile(), 'Expected a regular example file')
  return file
}

export function evidencePath(root, task) {
  return inputPath(root, task.sourceFile + '.example.json')
}

export function sources(root, task) {
  const input = []
  if (task.argv) {
    const file = task.sourceFile
    input.push({ file, mount: 'src/' + path.basename(file) }, ...(task.extraFiles || []))
  }
  const seen = new Set()
  return input.map(({ file, mount }) => {
    assert.match(mount, /^(src|fixtures)\/(?:[\w-]+\/)*[\w-][\w.-]*$/)
    assert(!seen.has(mount), 'Duplicate mount')
    seen.add(mount)
    const text = fs.readFileSync(inputPath(root, file), 'utf8').replace(/\r\n/g, '\n')
    assert(text.trim(), 'Empty example input: ' + file)
    return { file, mount, text, sha256: hash(text) }
  })
}

export function recipe(task, inputs) {
  const { sourceFile, language, version, versionArgv, argv } = task
  const files = inputs.map(({ file, mount, sha256 }) => ({ file, mount, sha256 }))
  return {
    sourceFile, language, version, versionArgv, argv, files,
    sourceSha256: argv ? files[0].sha256 : hash(JSON.stringify(versionArgv)),
  }
}

function checkStep(step) {
  assert.deepEqual(Object.keys(step).sort(), ['exitCode', 'stderr', 'stdout', 'timeMs'])
  assert.equal(step.exitCode, 0, 'Example command failed')
  assert(Number.isSafeInteger(step.timeMs) && step.timeMs >= 0, 'Invalid elapsed time')
  assert(typeof step.stdout === 'string' && typeof step.stderr === 'string', 'Missing output stream')
  assert((step.stdout + step.stderr).trim(), 'Empty command output')
}

function checkBody(task, inputs, body) {
  const { origin, imageRef, imageId: id, capturedAt, versionResult, programResult } = body
  assert.deepEqual(Object.keys(body).sort(), [
    'capturedAt', 'imageId', 'imageRef', 'kind', 'origin', 'programResult', 'recipe', 'schemaVersion', 'versionResult',
  ])
  assert.equal(body.kind, 'teaching-example')
  assert.equal(body.schemaVersion, 1)
  assert.deepEqual(Object.keys(origin).sort(), [
    'engine', 'execution', 'sourceDirty', 'sourceRepository', 'sourceSha', 'toolDirty', 'toolSha', 'workflowUrl',
  ])
  assert.deepEqual(Object.keys(origin.engine).sort(), ['name', 'rootless', 'version'])
  validateOrigin(origin)
  assert.equal(origin.sourceRepository, 'https://github.com/xy2401/' + task.repository)
  assert(immutableImage(imageRef), 'Expected image ID or digest')
  assert.match(id, imageId)
  if (imageId.test(imageRef)) assert.equal(imageRef, id, 'Inspected ID differs from selected ID')
  assert.equal(new Date(capturedAt).toISOString(), capturedAt, 'Invalid capture time')
  assert.deepEqual(body.recipe, recipe(task, inputs), 'Source, command or fixture changed')
  checkStep(versionResult)
  const runtime = (versionResult.stdout + '\n' + versionResult.stderr).trim()
  task.assertVersion(runtime)
  const assertions = ['runtime-version']
  if (task.argv) {
    checkStep(programResult)
    task.assertOutput(programResult.stdout, programResult.stderr)
    assertions.push(task.assertion)
  } else {
    assert.equal(programResult, null, 'Probe must only record the version command')
  }
  const output = task.argv ? programResult.stdout : runtime
  assert(output.trim(), 'Missing program output')
  return { assertions, output, runtime }
}

export function makeRecord(task, inputs, result) {
  const body = { schemaVersion: 1, kind: 'teaching-example', recipe: recipe(task, inputs), ...result }
  const { assertions, output } = checkBody(task, inputs, body)
  const record = { ...body, assertions, outputSha256: hash(output) }
  return { ...record, recordSha256: hash(JSON.stringify(record)) }
}

export function verifyRecord(root, task, record) {
  const { recordSha256, ...checked } = record
  assert.equal(recordSha256, hash(JSON.stringify(checked)), 'Corrupt example record')
  const { assertions, outputSha256, ...body } = checked
  const result = checkBody(task, sources(root, task), body)
  assert.deepEqual(assertions, result.assertions)
  assert.equal(outputSha256, hash(result.output))
  const { origin, imageRef, imageId, capturedAt, versionResult, programResult } = body
  const command = (task.argv ?? task.versionArgv).map(arg => /^[\w./:=+-]+$/.test(arg)
    ? arg : "'" + arg.replaceAll("'", "'\\''") + "'").join(' ')
  return {
    status: 'container', ...origin, imageId, imageRef, capturedAt, command,
    output: result.output, runtime: result.runtime, stderr: programResult?.stderr ?? '',
    exitCode: 0, timeMs: versionResult.timeMs + (programResult?.timeMs ?? 0),
  }
}

export function readExample(root, task) {
  const file = evidencePath(root, task)
  return fs.existsSync(file) ? verifyRecord(root, task, JSON.parse(fs.readFileSync(file, 'utf8'))) : null
}
