import assert from 'node:assert/strict'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { runArgs, ServiceGroup } from '../scripts/examples/services.mjs'

const config = {
  group: 'teaching-11111111-0000-0000-0000-000000000000',
  images: { app: { id: 'sha256:' + 'e'.repeat(64) } },
  root: fileURLToPath(new URL('../', import.meta.url)), volumes: { db: {} }, services: { app: {} },
}
const service = { image: 'app', command: ['sh', '-c', 'echo ok'], mounts: [['package.json', '/sample/package.json', 'ro'], ['db', '/data', 'rw']] }

test('service groups use private DNS, approved IDs and read-only inputs', () => {
  const args = runArgs('app', service, config)
  assert(args.includes('--pull=never') && args.includes(config.group))
  assert(!args.includes('-p') && !args.includes('--privileged'))
  assert(args.includes(config.group + '-db:/data:rw'))
  assert(args.some(arg => arg.endsWith(':/sample/package.json:ro')))
  assert.deepEqual(args.slice(-4), [config.images.app.id, ...service.command])
})

test('reject foreign resources, escaping paths and unapproved images', () => {
  const invoke = patch => runArgs('app', { ...service, ...patch }, config)
  assert.throws(() => invoke({ image: 'another' }))
  assert.throws(() => invoke({ limits: { pids: -1 } }))
  assert.throws(() => invoke({ limits: { cpus: '4 --privileged' } }))
  const bounded = invoke({ limits: { cpus: 4, memoryMiB: 8192, pids: 4096 } })
  assert(bounded.includes('8192m') && bounded.includes('4096') && bounded.includes('4'))
  assert.throws(() => invoke({ mounts: [['package.json', '/src', 'rw']] }))
  assert.throws(() => invoke({ mounts: [['..', '/src', 'ro']] }))
  assert.throws(() => invoke({ mounts: [['package.json', '/x/../src', 'ro']] }))
  assert.throws(() => new ServiceGroup(config).name('foreign'))
  assert.throws(() => new ServiceGroup({ ...config, group: 'other' }))
})
