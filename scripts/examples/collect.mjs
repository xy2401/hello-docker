import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseArgs } from 'node:util'
import { engineSummary, validateOrigin } from '../capture/provenance.mjs'
import { executionContext, inspectImage } from '../lib/runner.mjs'
import { executeProcess } from '../lib/process.mjs'
import { parseEnv } from '../lib/manifest.mjs'
import { stageDataset } from './dataset.mjs'
import { evidencePath, immutableImage, makeRecord, sources, verifyRecord } from './record.mjs'

const toolRoot = fileURLToPath(new URL('../../', import.meta.url))
const string = { type: 'string' }

export function selectExamples(tasks, args, locks) {
  const { values } = parseArgs({ args, options: {
    lang: string, example: string, dataset: string, version: string, image: string, engine: string, plan: { type: 'boolean' },
  } })
  if (!values.lang && !values.example && !values.dataset) throw new Error('Select --lang, --dataset or --example demos/... first')
  if (values.engine && !['podman', 'docker'].includes(values.engine)) throw new Error('Invalid engine')
  const matches = tasks.filter(task =>
    // An ordinary language run must not acquire an implicit large input.
    (values.dataset === undefined ? !task.dataset || values.example !== undefined : task.dataset?.name === values.dataset) &&
    (values.lang === undefined || task.language === values.lang) &&
    (values.example === undefined || task.sourceFile === values.example) &&
    (values.version === undefined || task.version === values.version))
  if (!matches.length) throw new Error('No matching registered example')
  if (new Set(matches.map(item => item.sourceFile)).size !== matches.length) throw new Error('Duplicate example')
  if (values.image && new Set(matches.map(item => item.imageKey)).size > 1) {
    throw new Error('Select one image family with --version or --example before setting --image')
  }
  const selected = matches.map(task => {
    const ref = values.image ?? locks[task.imageKey]
    if (!immutableImage(ref)) throw new Error('Supply immutable --image for ' + task.sourceFile)
    return { task, ref }
  })
  return { selected, engine: values.engine, plan: values.plan === true }
}

// Only this module selects the real process adapter. Test doubles may exercise
// the in-memory batch builder but never publish files via the CLI.
export async function createSession(root, engine, execute = executeProcess, context = executionContext) {
  const ctx = context(root, toolRoot, { engine, pull: false })
  const binary = ctx.engine
  assert(['podman', 'docker'].includes(binary) && !ctx.pull, 'Invalid container context')
  async function invoke(args) {
    const result = await execute(binary, args, { cwd: root, timeoutMs: 90_000 })
    const { stdout, stderr, exitCode, timeMs } = result
    if (result.error || result.timedOut || result.truncated || result.signal || exitCode !== 0) {
      throw new Error(binary + ' ' + args[0] + ' failed (' + exitCode + '): ' + (result.error || stderr || 'incomplete run').slice(0, 1500))
    }
    return { stdout, stderr, exitCode, timeMs }
  }
  const info = await invoke(['info', '--format', binary === 'podman' ? 'json' : '{{json .}}'])
  const origin = {
    engine: engineSummary(binary, JSON.parse(info.stdout)), execution: ctx.execution,
    sourceRepository: 'https://github.com/' + ctx.repository, sourceSha: ctx.sourceSha, sourceDirty: ctx.sourceDirty,
    toolSha: ctx.toolSha, toolDirty: ctx.toolDirty, workflowUrl: ctx.workflowUrl,
  }
  validateOrigin(origin)
  const images = new Map()
  async function inspect(ref) {
    if (!immutableImage(ref)) throw new Error('Expected immutable image ID or digest')
    if (!images.has(ref)) {
      const { stdout } = await invoke(['image', 'inspect', ref])
      const architecture = JSON.parse(stdout)[0]?.Architecture
      assert.match(architecture, /^[a-z0-9_]+$/)
      const image = inspectImage(stdout, ref, 'linux/' + architecture)
      if (ref.startsWith('sha256:')) assert.equal(image.id, ref, 'Inspected image ID mismatch')
      images.set(ref, image)
    }
    return images.get(ref)
  }
  async function run(ref, argv, mounts = []) {
    const image = await inspect(ref)
    const name = 'teaching-' + randomUUID()
    assert(argv.length > 0 && argv.every(arg => typeof arg === 'string' && !arg.includes('\0')))
    const args = ['run', '--rm', '--name', name, '--network=none', '--pull=never',
      '--cap-drop=ALL', '--security-opt=no-new-privileges', '--workdir=/tmp']
    for (const [from, to] of mounts) args.push('-v', from + ':' + to + ':ro')
    args.push('--entrypoint', argv[0], image.id, ...argv.slice(1))
    try {
      return await invoke(args)
    } catch (error) {
      // Killing a CLI on timeout can leave its container behind. Only target
      // the fresh, unique name created for this one command.
      await execute(binary, ['rm', '-f', name], { cwd: root, timeoutMs: 10_000 }).catch(() => {})
      throw error
    }
  }
  return { origin, inspect, run }
}

export async function buildBatch(root, selected, session) {
  const outputs = new Map()
  const versions = new Map()
  for (const { task, ref } of selected) {
    assert.equal(session.origin.sourceRepository, 'https://github.com/xy2401/' + task.repository)
    const { id } = await session.inspect(ref)
    const inputs = sources(root, task)
    const capturedAt = new Date().toISOString()
    const key = JSON.stringify([id, task.versionArgv])
    if (!versions.has(key)) versions.set(key, await session.run(ref, task.versionArgv))
    const versionResult = versions.get(key)
    task.assertVersion((versionResult.stdout + '\n' + versionResult.stderr).trim())
    let programResult = null
    if (task.argv) {
      // Copy only the verified source and declared fixtures, never mount a checkout.
      const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'teaching-example-'))
      try {
        const mounts = new Map()
        if (task.dataset) mounts.set(await stageDataset(dir, inputs, task.dataset), '/dataset')
        for (const input of inputs) {
          // The input lock also contains reference answers. Never mount it.
          if (input.mount === task.dataset?.mount) continue
          const file = path.join(dir, input.mount)
          fs.mkdirSync(path.dirname(file), { recursive: true })
          fs.writeFileSync(file, input.text, { flag: 'wx' })
          const folder = input.mount.split('/')[0]
          mounts.set(path.join(dir, folder), '/' + folder)
        }
        programResult = await session.run(ref, task.argv, mounts)
      } finally {
        fs.rmSync(dir, { recursive: true, force: true })
      }
    }
    const record = makeRecord(task, inputs, {
      origin: session.origin, imageRef: ref, imageId: id, capturedAt, versionResult, programResult,
    })
    outputs.set(evidencePath(root, task), { task, record })
  }
  for (const { task, record } of outputs.values()) verifyRecord(root, task, record)
  return outputs
}

// Keep originals on a partial write/rename failure. Only a completed batch
// reaches this step, and only the exact selected target files are replaced.
export function publish(files) {
  const pending = []
  const suffix = '.' + randomUUID() + '.tmp'
  try {
    for (const [file, contents] of files) {
      const temp = file + suffix
      const old = fs.existsSync(file) ? fs.readFileSync(file) : null
      pending.push({ file, temp, old })
      fs.writeFileSync(temp, contents, { flag: 'wx' })
    }
    for (const entry of pending) {
      fs.renameSync(entry.temp, entry.file)
      entry.committed = true
    }
  } catch (error) {
    for (const { file, committed, old } of pending) {
      if (committed && old) fs.writeFileSync(file, old)
      else if (committed) fs.unlinkSync(file)
    }
    throw error
  } finally {
    for (const { temp } of pending) fs.rmSync(temp, { force: true })
  }
}

export async function collectExamples(root, tasks, args) {
  const locks = parseEnv(fs.readFileSync(path.join(root, '.env.versions'), 'utf8'))
  const { selected, engine, plan } = selectExamples(tasks, args, locks)
  if (plan) {
    console.log(JSON.stringify(selected.map(({ task, ref }) => ({
      sourceFile: task.sourceFile, language: task.language, version: task.version, imageRef: ref,
      ...(task.dataset ? { dataset: task.dataset.name } : {}),
      versionArgv: task.versionArgv, argv: task.argv, assertion: task.assertion,
    })), null, 2))
    return
  }
  const session = await createSession(root, engine)
  const batch = await buildBatch(root, selected, session)
  publish(new Map([...batch].map(([file, { record }]) => [file, JSON.stringify(record, null, 2) + '\n'])))
  for (const file of batch.keys()) console.log(path.relative(root, file))
}
