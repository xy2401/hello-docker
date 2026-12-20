// Short-lived service groups for WSL. No host ports, pulls, external networks,
// writable host bind mounts or pre-existing containers are used.
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { validateOrigin } from '../capture/provenance.mjs'

const id = /^sha256:[a-f0-9]{64}$/
const safeName = /^[a-z][a-z0-9-]{0,60}$/
const owner = 'org.hello-docker.capture'

export function podman(args, { timeout = 120_000, input, allowFailure = false } = {}) {
  const r = spawnSync('podman', args, { timeout, input, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 })
  if (r.error || r.signal || (!allowFailure && r.status !== 0)) {
    const detail = (r.stderr || r.stdout || '').slice(-2500)
    throw new Error('podman ' + args[0] + ' failed: ' + (r.error?.message || r.signal || r.status) + ' ' + detail)
  }
  return { stdout: r.stdout, stderr: r.stderr, exitCode: r.status }
}

export function mountArg(root, from, target) {
  const file = fs.realpathSync(path.resolve(root, from))
  const relative = path.relative(fs.realpathSync(root), file)
  assert(relative && !relative.startsWith('..') && !path.isAbsolute(relative) &&
    !file.slice(path.parse(file).root.length).includes(':'), 'Input outside staging area')
  assert(/^\/[\w./-]+$/.test(target) && !target.split('/').includes('..'), 'Invalid mount destination')
  return file + ':' + target + ':ro'
}

export function runArgs(name, service, config) {
  const { group, root, images, volumes } = config
  assert.match(group, /^teaching-[0-9a-f-]{36}$/)
  assert.match(name, safeName)
  assert(Object.hasOwn(images, service.image) && id.test(images[service.image].id), 'Unapproved image')
  const { cpus, memoryMiB, pids, nofile = 65536 } = service.limits ?? {}
  for (const value of [cpus, memoryMiB, pids, nofile]) {
    if (value !== undefined) assert(Number.isSafeInteger(value) && value > 0, 'Invalid service limit')
  }
  const args = ['run', '-d', '--pull=never', '--name', group + '-' + name,
    '--label', owner + '=' + group, '--network', group, '--network-alias', name,
    '--security-opt=no-new-privileges', '--no-healthcheck', '--ulimit', 'nofile=' + nofile + ':' + nofile]
  if (cpus) args.push('--cpus', String(cpus))
  if (memoryMiB) args.push('--memory', memoryMiB + 'm')
  if (pids) args.push('--pids-limit', String(pids))
  if (service.hostname) {
    assert.match(service.hostname, safeName)
    args.push('--hostname', service.hostname)
  }
  if (service.entrypoint) args.push('--entrypoint', service.entrypoint)
  if (service.workdir) args.push('--workdir', service.workdir)
  for (const [key, value] of Object.entries(service.environment || {})) {
    assert.match(key, /^[A-Za-z_][A-Za-z_0-9]*$/)
    args.push('--env', key + '=' + value)
  }
  for (const [from, to, mode] of service.mounts || []) {
    if (Object.hasOwn(volumes, from)) {
      assert.match(from, safeName)
      assert.match(to, /^\/[\w./-]+$/)
      assert(!to.split('/').includes('..') && ['ro', 'rw'].includes(mode))
      args.push('-v', group + '-' + from + ':' + to + ':' + mode)
    } else {
      assert.equal(mode, 'ro', 'Host inputs must be read-only')
      args.push('-v', mountArg(root, from, to))
    }
  }
  const command = service.command ?? []
  assert(Array.isArray(command) && command.every(arg => typeof arg === 'string'))
  return [...args, images[service.image].id, ...command]
}

export async function withServices(session, { root, refs, volumes = {}, services }, action) {
  validateOrigin(session.origin)
  assert.equal(session.origin.execution, 'local-wsl')
  assert.equal(session.origin.engine.name, 'podman')
  assert(session.origin.engine.rootless && process.env.WSL_DISTRO_NAME && /microsoft/i.test(os.release()))
  const images = {}
  for (const [key, ref] of Object.entries(refs)) images[key] = await session.inspect(ref)
  const group = 'teaching-' + randomUUID()
  const config = { root: fs.realpathSync(root), group, images, volumes, services }
  const stack = new ServiceGroup(config)
  const created = []
  podman(['network', 'create', '--internal', '--label', owner + '=' + group, group])
  try {
    for (const name of Object.keys(volumes)) {
      assert.match(name, safeName)
      podman(['volume', 'create', '--label', owner + '=' + group, group + '-' + name])
      created.push(group + '-' + name)
    }
    return await action(stack)
  } finally {
    const ids = podman(['ps', '-aq', '--filter', 'label=' + owner + '=' + group]).stdout.trim().split(/\s+/).filter(Boolean)
    if (ids.length) podman(['rm', '-f', '--time', '2', '--volumes', ...ids])
    if (created.length) podman(['volume', 'rm', ...created])
    podman(['network', 'rm', group])
  }
}

export class ServiceGroup {
  constructor(config) {
    assert.match(config.group, /^teaching-[0-9a-f-]{36}$/)
    this.config = config
  }
  name(name) {
    assert(safeName.test(name) && Object.hasOwn(this.config.services, name), 'Unregistered service: ' + name)
    return this.config.group + '-' + name
  }
  inspect(name) {
    const result = podman(['container', 'inspect', this.name(name)], { allowFailure: true })
    if (result.exitCode !== 0) return null
    const data = JSON.parse(result.stdout)[0]
    assert.equal(data.Config.Labels[owner], this.config.group, 'Foreign container')
    const expected = this.config.images[this.config.services[name].image].id
    assert.equal(data.Image.replace(/^sha256:/, ''), expected.slice(7), 'Wrong container image')
    return data
  }
  exec(name, argv, options = {}) {
    return podman(['exec', ...(options.input !== undefined ? ['-i'] : []), this.name(name), ...argv], options)
  }
  logs(name, tail = 1500) {
    const result = podman(['logs', '--tail', String(tail), this.name(name)])
    return result.stdout + result.stderr
  }
  async ready(name, timeout = 240_000) {
    const check = this.config.services[name].health
    assert(Array.isArray(check) && check.length)
    const until = Date.now() + timeout
    let last
    while (Date.now() < until) {
      if (!this.inspect(name)?.State.Running) throw new Error(name + ' exited: ' + this.logs(name, 25))
      last = this.exec(name, check, { allowFailure: true, timeout: 35_000 })
      if (last.exitCode === 0) return
      await delay(1800)
    }
    throw new Error(name + ' readiness timeout: ' + (last.stderr + last.stdout).slice(-500))
  }
  wait(name, timeout = 240_000) {
    const code = podman(['wait', this.name(name)], { timeout }).stdout.trim()
    assert.match(code, /^\d+$/)
    return Number(code)
  }
  async start(name, { noDeps = false, ancestors = [] } = {}) {
    this.name(name)
    assert(!ancestors.includes(name), 'Cyclic dependency')
    if (this.inspect(name)) return
    const service = this.config.services[name]
    if (!noDeps) {
      for (const [dep, { condition }] of Object.entries(service.depends_on || {})) {
        await this.start(dep, { ancestors: [...ancestors, name] })
        if (condition === 'service_healthy') await this.ready(dep)
        else if (condition === 'service_completed_successfully') {
          if (this.wait(dep) !== 0) throw new Error(dep + ' failed: ' + this.logs(dep, 25))
        } else assert.equal(condition, 'service_started')
      }
    }
    podman(runArgs(name, service, this.config))
    assert(this.inspect(name), 'Container creation failed: ' + name)
  }
}
