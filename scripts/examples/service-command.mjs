// The parent collector owns the scoped network, containers and cleanup.
// This process only handles the limited orchestration verbs used by lab scripts.
import fs from 'node:fs'
import assert from 'node:assert/strict'
import { ServiceGroup, podman } from './services.mjs'

const file = process.env.HELLO_CAPTURE_STACK
assert(file && process.env.WSL_DISTRO_NAME)
const config = JSON.parse(fs.readFileSync(file, 'utf8'))
const stack = new ServiceGroup(config)
const [command, ...args] = process.argv.slice(2)
const names = args.filter(s => !s.startsWith('-'))
const check = name => assert(stack.inspect(name), 'Service does not exist: ' + name)
switch (command) {
  case 'up':
    assert(args.every(arg => !arg.startsWith('-') || ['-d', '--no-deps'].includes(arg)))
    for (const name of names.length ? names : Object.keys(config.services)) {
      await stack.start(name, { noDeps: args.includes('--no-deps') })
    }
    break
  case 'logs':
    for (const name of names) {
      check(name)
      process.stdout.write(stack.logs(name))
    }
    break
  case 'wait':
    for (const name of names) {
      check(name)
      const code = stack.wait(name)
      console.log(name, code)
      if (code) process.exitCode = code
    }
    break
  case 'exit':
    check(args[0])
    assert(!stack.inspect(args[0]).State.Running)
    console.log(stack.inspect(args[0]).State.ExitCode)
    break
  case 'ready':
    await stack.ready(args[0])
    break
  case 'http':
    // A distroless broker may have no HTTP client. Share only its network namespace.
    check(args[0])
    assert.match(args[1], /^http:\/\/127\.0\.0\.1:\d+\/[a-zA-Z0-9._/-]+$/)
    assert.match(config.images.probe.id, /^sha256:[0-9a-f]{64}$/)
    podman(['run', '--rm', '--pull=never', '--network', 'container:' + stack.name(args[0]),
      '--label', 'org.hello-docker.capture=' + config.group, '--cap-drop=ALL', '--security-opt=no-new-privileges',
      '--entrypoint', 'node', config.images.probe.id, '-e',
      'fetch(process.argv[1], {signal: AbortSignal.timeout(3000)}).then(r => process.exit(r.ok ? 0 : 1))', args[1]])
    break
  case 'exec': {
    assert.equal(args[0], '-T')
    check(args[1])
    const res = stack.exec(args[1], args.slice(2), { allowFailure: true })
    process.stdout.write(res.stdout)
    process.stderr.write(res.stderr)
    process.exitCode = res.exitCode
    break
  }
  default: throw new Error('Unsupported service command: ' + command)
}
