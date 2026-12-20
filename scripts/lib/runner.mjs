import fs from 'node:fs'
import path from 'node:path'
import { randomUUID } from 'node:crypto'
import os from 'node:os'
import { execFileSync } from 'node:child_process'
import { makePlan } from './plan.mjs'
import { evaluateAssertions } from './manifest.mjs'
import { executeProcess } from './process.mjs'
import { portableArgs, sha256, sourceHashes } from './paths.mjs'

const git = (directory, ...args) => execFileSync('git', ['-C', directory, ...args], { encoding: 'utf8', timeout: 10_000 }).trim()
const dirty = directory => Boolean(git(directory, 'status', '--porcelain'))
const fullSha = /^[a-f0-9]{40}$/
const wsl = () => process.platform === 'linux' && Boolean(process.env.WSL_DISTRO_NAME) && /microsoft/i.test(os.release())

export function actionsContext(root, toolRoot) {
  if (process.env.GITHUB_ACTIONS !== 'true' || process.platform !== 'linux') throw new Error('Cloud publication requires a Linux GitHub Actions runner')
  const sourceSha = git(root, 'rev-parse', 'HEAD')
  const hasToolGit = fs.existsSync(path.join(toolRoot, '.git'))
  const toolSha = process.env.HELLO_DOCKER_TOOL_SHA || git(toolRoot, 'rev-parse', 'HEAD')
  if (!fullSha.test(sourceSha) || !fullSha.test(toolSha)) throw new Error('Source and tool must reference full commit SHAs')
  if (hasToolGit && git(toolRoot, 'rev-parse', 'HEAD') !== toolSha) throw new Error('Tool checkout does not match the declared tool SHA')
  if (process.env.GITHUB_SHA !== sourceSha) throw new Error('Checkout does not match the workflow source SHA')
  if (!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(process.env.GITHUB_REPOSITORY || '') || !/^\d+$/.test(process.env.GITHUB_RUN_ID || '')) throw new Error('Missing Actions provenance')
  return {
    execution: 'github-actions',
    repository: process.env.GITHUB_REPOSITORY,
    sourceSha, toolSha, sourceDirty: dirty(root), toolDirty: hasToolGit && dirty(toolRoot),
    branch: process.env.GITHUB_REF_NAME,
    workflowUrl: 'https://github.com/' + process.env.GITHUB_REPOSITORY + '/actions/runs/' + process.env.GITHUB_RUN_ID,
    runId: process.env.GITHUB_RUN_ID,
    attempt: process.env.GITHUB_RUN_ATTEMPT || '1',
  }
}

export function executionContext(root, toolRoot, { engine, pull = false } = {}) {
  if (engine !== undefined && !['podman', 'docker'].includes(engine)) throw new Error('Unsupported container engine')
  if (process.env.GITHUB_ACTIONS === 'true') return { ...actionsContext(root, toolRoot), engine: engine ?? 'docker', pull }
  if (!wsl() || (engine && engine !== 'podman') || pull) {
    throw new Error('Use a Linux GitHub Actions runner or WSL with rootless Podman and cached images only')
  }
  const remote = git(root, 'remote', 'get-url', 'origin').replace(/\.git$/, '')
  const repository = remote.match(/^(?:git@github\.com:|https:\/\/github\.com\/)([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+)$/)?.[1]
  if (!repository) throw new Error('Missing GitHub source repository')
  return {
    execution: 'local-wsl', engine: 'podman', pull: false, repository,
    sourceSha: git(root, 'rev-parse', 'HEAD'), toolSha: git(toolRoot, 'rev-parse', 'HEAD'),
    sourceDirty: dirty(root), toolDirty: dirty(toolRoot), branch: git(root, 'branch', '--show-current'),
    workflowUrl: null, runId: 'wsl-' + randomUUID(), attempt: '1',
  }
}

export function inspectEngine(output, name) {
  const info = JSON.parse(output)
  if (name === 'docker' && typeof info.ServerVersion === 'string' && info.ServerVersion.trim() && Array.isArray(info.SecurityOptions)) {
    return { name, version: info.ServerVersion, rootless: info.SecurityOptions.includes('name=rootless') }
  }
  if (name === 'podman' && typeof info.version?.Version === 'string' && info.version.Version.trim() && typeof info.host?.security?.rootless === 'boolean') {
    return { name, version: info.version.Version, rootless: info.host.security.rootless }
  }
  throw new Error('Missing container engine metadata for ' + name)
}

const imageId = id => /^(?:sha256:)?[a-f0-9]{64}$/.test(id) ? 'sha256:' + id.replace(/^sha256:/, '') : null
export function inspectImage(output, reference, platform) {
  const image = JSON.parse(output)[0]
  const [os, arch] = platform.split('/')
  if (!image || image.Os !== os || image.Architecture !== arch || !imageId(image.Id)) throw new Error('Image platform/id mismatch: ' + reference)
  const digest = reference.split('@')[1]
  if (digest && image.Digest !== digest && !image.RepoDigests?.some(ref => ref.endsWith('@' + digest))) throw new Error('Image digest mismatch: ' + reference)
  return { ref: reference, id: imageId(image.Id), os: image.Os, arch: image.Architecture, repoDigests: image.RepoDigests || [] }
}

export function checkComposeConfig(output, manifest, images = manifest.resolvedImages) {
  const config = JSON.parse(output)
  const client = config.services?.[manifest.compose.exitService]
  if (!client) throw new Error('Compose exit service is absent')
  const allowed = new Set(Object.values(images))
  for (const [name, service] of Object.entries(config.services)) {
    if (!allowed.has(service.image) || service.build || service.container_name || service.volumes?.length || service.ports?.length || service.privileged || service.network_mode === 'host' || (service.pull_policy && service.pull_policy !== 'never')) {
      throw new Error('Unsupported Compose service: ' + name)
    }
  }
  if (Object.values(config.volumes || {}).some(volume => volume.external) || Object.values(config.networks || {}).some(network => network.external)) throw new Error('External Compose resources are excluded')
  return client.image
}

export function checkContainer(output, manifest, expectedImageId) {
  const container = JSON.parse(output)[0]
  if (container?.State?.Running !== false || container.State.ExitCode !== 0) throw new Error('Container did not complete successfully')
  if (!expectedImageId || imageId(container.Image) !== expectedImageId) throw new Error('Executed image differs from inspected image')
  for (const mount of manifest.mounts) {
    if (!container.Mounts?.some(actual => actual.Destination === mount.target && actual.RW === false)) {
      throw new Error('Source mount is missing or not read-only: ' + mount.target)
    }
  }
}

// Keep the fields that can be independently checked. Raw inspect results can
// include host mount paths, environment variables and user-specific storage.
function publicMetadata(phase, stdout, name) {
  const data = JSON.parse(stdout)
  if (phase === 'engine') {
    const { version, rootless } = inspectEngine(stdout, name)
    return JSON.stringify(name === 'podman' ? { version: { Version: version }, host: { security: { rootless } } }
      : { ServerVersion: version, SecurityOptions: rootless ? ['name=rootless'] : [] })
  }
  if (phase === 'container-inspect') {
    const { State, Image, Mounts } = data[0]
    return JSON.stringify([{ State: { Running: State.Running, ExitCode: State.ExitCode }, Image,
      Mounts: (Mounts || []).map(({ Destination, RW }) => ({ Destination, RW })) }])
  }
  const { Id, Os, Architecture, RepoDigests, Digest } = data[0]
  return JSON.stringify([{ Id, Os, Architecture, RepoDigests, Digest }])
}

export async function runScenario(root, manifest, outputDir, { context, execute = executeProcess, signal } = {}) {
  if (!context) throw new Error('Missing execution context')
  const { engine: engineName = 'docker', pull = false } = context
  const native = execute === executeProcess
  if (pull && context.execution !== 'github-actions') throw new Error('Only GitHub Actions may pull approved images')
  if (context.execution === 'local-wsl' && engineName !== 'podman') throw new Error('WSL requires rootless Podman')
  if (native) {
    const actual = process.env.GITHUB_ACTIONS === 'true' && process.platform === 'linux' ? 'github-actions' : wsl() ? 'local-wsl' : null
    if (!actual || actual !== context.execution) throw new Error('Execution source does not match this host')
  }
  fs.mkdirSync(outputDir, { recursive: true })
  const hashes = sourceHashes(root, manifest)
  const runId = [context.runId, context.attempt, randomUUID().slice(0, 8)].join('-').toLowerCase()
  const plan = makePlan(root, manifest, runId, { engine: engineName, pull })
  const started = Date.now()
  const steps = []
  const images = {}
  const errors = []
  let engine = null
  let execution = null
  let cleanupNeeded = false
  let builtImage = null
  let composeVersion = null
  let clientRef = null
  const call = async (step, cleanup = false) => {
    const remaining = manifest.timeoutMs - (Date.now() - started)
    if (!cleanup && (remaining <= 0 || signal?.aborted)) throw new Error(signal?.aborted ? 'Execution cancelled' : 'Scenario deadline exceeded')
    const result = await execute(step.program, step.args, { cwd: root, env: step.env, timeoutMs: cleanup ? 30_000 : Math.max(1, remaining), signal: cleanup ? undefined : signal })
    const record = { ...step, ...result, args: portableArgs(step.args, fs.realpathSync(root)) }
    if (['engine', 'image', 'built-image', 'container-inspect'].includes(step.phase)) {
      record.stdout = ''
      if (result.exitCode === 0 && !result.truncated && !result.error && !result.timedOut) {
        record.stdout = publicMetadata(step.phase, result.stdout, engineName)
      }
    }
    steps.push(record)
    if (result.exitCode !== 0 || result.error || result.timedOut || result.truncated) {
      if (cleanup && /No such (?:container|image)|not found|No resource found/i.test(result.stderr || '')) return record
      throw new Error(step.phase + ': ' + (result.error || result.stderr?.trim() || 'exit ' + result.exitCode))
    }
    return record
  }
  try {
    for (const step of plan.prepare) {
      if (step.phase === 'build') cleanupNeeded = true
      const record = await call(step)
      if (step.phase === 'engine') {
        engine = inspectEngine(record.stdout, engineName)
        if (context.execution === 'local-wsl' && !engine.rootless) throw new Error('WSL requires rootless Podman')
      }
      if (step.phase === 'image') {
        const ref = step.args.at(-1)
        const image = inspectImage(record.stdout, ref, manifest.platform)
        for (const [role, value] of Object.entries(plan.images)) if (value === ref) images[role] = image
      }
      if (step.phase === 'built-image') builtImage = inspectImage(record.stdout, step.args.at(-1), manifest.platform)
      if (step.phase === 'compose-version') {
        composeVersion = record.stdout.trim()
        if (!composeVersion) throw new Error('Missing Compose version')
      }
      if (step.phase === 'compose-config') clientRef = checkComposeConfig(record.stdout, manifest, plan.images)
    }
    cleanupNeeded = true
    execution = await call(plan.execute)
    if (plan.inspect) {
      const inspected = await call(plan.inspect)
      const expected = clientRef ? Object.values(images).find(image => image.ref === clientRef) : builtImage ?? images[manifest.imageRole]
      checkContainer(inspected.stdout, manifest, expected?.id)
    }
  } catch (error) {
    errors.push(error.message)
    execution ||= steps.findLast(step => step.phase === 'execute') || null
  } finally {
    if (cleanupNeeded) for (const step of plan.cleanup) {
      try { await call(step, true) } catch (error) { errors.push(error.message) }
    }
  }
  const stdout = execution?.stdout || ''
  const stderr = execution?.stderr || ''
  const assertions = evaluateAssertions(manifest, stdout, stderr)
  if (assertions.some(item => !item.passed)) errors.push('Business assertions failed')
  try {
    if (JSON.stringify(sourceHashes(root, manifest)) !== JSON.stringify(hashes)) throw new Error('Scenario sources changed during execution')
  } catch (error) { errors.push('Scenario sources unavailable after execution: ' + error.message) }
  const status = errors.length === 0 && execution?.exitCode === 0 ? 'passed' : 'failed'
  const files = {
    'stdout.txt': stdout,
    'stderr.txt': stderr,
    'steps.json': JSON.stringify(steps, null, 2) + '\n',
  }
  const result = {
    schemaVersion: 1, scenarioId: manifest.id, kind: manifest.kind, platform: manifest.platform,
    execution: native ? context.execution : 'fixture', pull,
    status, resourceId: runId, workspace: '/workspace', capturedAt: new Date().toISOString(), timeMs: Date.now() - started,
    source: { repository: context.repository, sha: context.sourceSha, branch: context.branch },
    sourceDirty: context.sourceDirty ?? false, toolDirty: context.toolDirty ?? false,
    toolSha: context.toolSha, workflowUrl: context.workflowUrl, runId: context.runId,
    engine, images, builtImage, composeVersion,
    environment: { node: process.version, platform: process.platform, arch: process.arch, kernel: os.release(), runnerImage: process.env.ImageOS || null, runnerImageVersion: process.env.ImageVersion || null },
    exitCode: execution?.exitCode ?? -1,
    assertions, cleanup: steps.filter(step => step.phase === 'cleanup'), errors,
    sourceHashes: hashes, artifacts: Object.fromEntries(Object.entries(files).map(([name, value]) => [name, sha256(value)])),
  }
  for (const [name, value] of Object.entries(files)) fs.writeFileSync(path.join(outputDir, name), value)
  fs.writeFileSync(path.join(outputDir, 'result.json'), JSON.stringify(result, null, 2) + '\n')
  return result
}
