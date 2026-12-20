import { within } from './paths.mjs'
export { quoteArgument, formatCommand } from './shell.mjs'

// Avoid Podman's short-name registry search. All inputs here have a digest lock.
export function qualifyImage(ref) {
  if (!ref.includes('/')) return 'docker.io/library/' + ref
  const registry = ref.split('/')[0]
  if (registry === 'localhost' || /[.:]/.test(registry)) return ref
  return 'docker.io/' + ref
}

// podman-compose 1.5.0 emits YAML, and its --pull option is a boolean.
// Use its existing Python/YAML dependency, forwarding argv without a shell.
// A missing dependency fails during preparation, before any service starts.
const composeJson = 'import json, subprocess, sys, yaml; print(json.dumps(yaml.safe_load(subprocess.check_output(sys.argv[1:]))))'

export function makePlan(root, manifest, runId = 'preview', { engine = 'docker', pull = false } = {}) {
  if (!/^[a-z0-9-]{1,80}$/.test(runId)) throw new Error('Invalid run id')
  if (!['docker', 'podman'].includes(engine) || typeof pull !== 'boolean') throw new Error('Invalid engine or pull policy')
  const podman = engine === 'podman'
  const images = Object.fromEntries(Object.entries(manifest.resolvedImages).map(([role, ref]) => [role, podman ? qualifyImage(ref) : ref]))
  const name = `hello-docker-${manifest.id}-${runId}`
  const label = `io.hello-docker.run=${runId}`
  const buildImage = `hello-docker-${manifest.id}:${runId}`
  const step = (phase, args, env = {}, program = engine) => ({ phase, program, args, env })
  const prepare = [step('engine', ['info', '--format', podman ? 'json' : '{{json .}}'])]
  for (const ref of new Set(Object.values(images))) {
    if (pull) prepare.push(step('pull', ['pull', '--platform', manifest.platform, ref]))
    prepare.push(step('image', ['image', 'inspect', ref]))
  }

  let execute
  let cleanup
  let inspect = null
  if (manifest.kind === 'compose') {
    const provider = podman ? 'podman-compose' : 'docker'
    const flags = podman ? ['--in-pod', 'false', '--podman-run-args=--pull=never'] : ['compose']
    const prefix = [...flags, '--project-name', name, '--file', within(root, manifest.compose.file, { exists: true })]
    const client = manifest.compose.exitService
    prepare.push(step('compose-version', podman ? ['--version'] : ['compose', 'version', '--short'], {}, provider))
    prepare.push(podman
      ? step('compose-config', ['-c', composeJson, provider, ...prefix, 'config'], images, 'python3')
      : step('compose-config', [...prefix, 'config', '--format', 'json'], images))
    execute = step('execute', [...prefix, 'up', ...(podman ? [] : ['--pull', 'never']), '--abort-on-container-exit', '--exit-code-from', client], images, provider)
    cleanup = [step('cleanup', [...prefix, 'down', '--volumes', '--remove-orphans', '--timeout', '10'], images, provider)]
    if (podman) inspect = step('container-inspect', ['inspect', `${name}_${client}_1`])
  } else {
    let image = images[manifest.imageRole]
    if (manifest.kind === 'build') {
      image = buildImage
      const policy = podman ? ['--layers=false', '--force-rm', '--pull=never'] : ['--pull=false']
      const args = ['build', ...policy, '--platform', manifest.platform, '--network', 'none', '--label', label, '--file', within(root, manifest.build.dockerfile, { exists: true }), '--tag', buildImage]
      for (const [arg, role] of Object.entries(manifest.build.args)) args.push('--build-arg', `${arg}=${images[role]}`)
      args.push(within(root, manifest.build.context, { exists: true }))
      prepare.push(step('build', args), step('built-image', ['image', 'inspect', buildImage]))
    }
    const args = ['run', '--name', name, '--label', label, '--platform', manifest.platform, '--pull', 'never', '--network', 'none']
    for (const mount of manifest.mounts) args.push('--mount', `type=bind,source=${within(root, mount.source, { exists: true })},target=${mount.target},readonly`)
    args.push(image, ...manifest.command)
    execute = step('execute', args)
    inspect = step('container-inspect', ['inspect', name])
    cleanup = [step('cleanup', ['rm', '--force', ...(podman ? ['--time', '2'] : []), name])]
    if (manifest.kind === 'build') cleanup.push(step('cleanup', ['image', 'rm', buildImage]))
  }
  return { schemaVersion: 1, scenarioId: manifest.id, platform: manifest.platform, name, images, prepare, execute, inspect, cleanup }
}
