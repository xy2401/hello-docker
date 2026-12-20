import assert from 'node:assert/strict'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { stageArchive } from '../scripts/examples/service-example.mjs'
import { runArgs, ServiceGroup } from '../scripts/examples/services.mjs'

const config = {
  group: 'teaching-11111111-0000-0000-0000-000000000000',
  images: { app: { id: 'sha256:' + 'e'.repeat(64) } },
  root: fileURLToPath(new URL('../', import.meta.url)), volumes: { db: {} }, services: { app: {} },
}
const service = { image: 'app', command: ['sh', '-c', 'echo ok'], mounts: [['package.json', '/sample/package.json', 'ro'], ['db', '/data', 'rw']] }

test('external archives require matching bytes and a pinned digest before startup', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'test-service-input-'))
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }))
  const file = path.join(dir, 'input')
  const bytes = Buffer.from([0, 128, 1, 255, 0, 1, 2])
  const lock = { bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') }
  fs.writeFileSync(file, bytes)
  await assert.rejects(stageArchive(undefined, dir, lock), /archive path/)
  await assert.rejects(stageArchive(file, dir, { ...lock, bytes: 4 }), /pinned size/)
  const invalid = fs.mkdtempSync(path.join(dir, 'invalid-'))
  await assert.rejects(stageArchive(file, invalid, { ...lock, sha256: 'f'.repeat(64) }), /checksum mismatch/)
  await stageArchive(file, dir, lock)
  assert.deepEqual(fs.readFileSync(path.join(dir, 'archive')), bytes)
  await assert.rejects(stageArchive(file, dir, lock), /EEXIST/)
})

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
