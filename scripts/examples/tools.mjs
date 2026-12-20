// Tool inventories consume verified example records. They never execute or
// publish a teaching example and never treat a cached .out.txt as evidence.
import fs from 'node:fs'
import path from 'node:path'
import assert from 'node:assert/strict'
import { parseArgs } from 'node:util'
import { parseEnv } from '../lib/manifest.mjs'
import { createSession, publish } from './collect.mjs'
import { immutableImage, readExample } from './record.mjs'

const executables = ['sh', '-ec', 'echo "PATH=$PATH"; for d in $(echo "$PATH" | tr : " ") "$@"; do [ -d "$d" ] || continue; for f in "$d"/*; do [ -f "$f" ] && [ -x "$f" ] && basename "$f"; done; done | sort -u', 'path-inventory']

export async function toolRecords(root, item, session, refs) {
  const { origin } = session
  assert.equal(origin.sourceRepository, 'https://github.com/xy2401/' + item.repository)
  assert.equal(refs.length, item.keys.length)
  const inventory = []
  const images = []
  for (const ref of refs) {
    assert(immutableImage(ref), 'Missing immutable tool image')
    const image = await session.inspect(ref)
    images.push(image)
    const command = item.inventoryCommand ?? [...executables, ...(item.roots ?? [])]
    const { stdout } = await session.run(ref, command)
    assert(stdout.trim().split('\n').length > 1, 'Empty PATH inventory')
    inventory.push('## ' + ref + '\n' + JSON.stringify(image) + '\n' + stdout.trim())
  }
  if (item.builtins) {
    const { stdout } = await session.run(refs[0], item.builtins)
    assert(stdout.trim(), 'Empty builtin inventory')
    inventory.push('## builtins/cmdlets\n' + stdout.trim())
  }
  let samples = []
  const available = new Set(inventory.join('\n').split('\n'))
  for (const name of item.required ?? []) assert(available.has(name), 'Required tool missing: ' + name)
  if (item.checkSession) {
    samples = [await item.checkSession(session, refs)]
  } else {
    for (const [task, index] of item.examples) {
      const record = readExample(root, task)
      assert(record, 'First capture --example ' + task.sourceFile)
      assert.equal(record.imageId, images[index].id, 'Changed example image: ' + task.sourceFile)
      samples.push('## ' + task.sourceFile + ' · ' + record.capturedAt + ' · ' + record.execution +
        '\n' + record.command + '\n' + record.output.trim())
    }
  }
  assert(samples.length && samples.every(text => text.trim()), 'No verified sessions')
  const capturedAt = new Date().toISOString()
  const records = new Map()
  for (const [kind, contents] of Object.entries({
    inventory: inventory.join('\n\n'), session: samples.join('\n\n'),
    assert: 'PASS inventoryImages: ' + images.length + '\nPASS checkedSessions: ' + samples.length + '\nRESULT: all assertions passed',
  })) {
    const text = [
      '---', 'status: verified', 'capturedAt: ' + capturedAt, 'dockerImage: ' + refs[0],
      'imageId: ' + images[0].id, 'origin: ' + JSON.stringify(origin), 'exitCode: 0', '---', contents.trimEnd(), '',
    ].join('\n')
    records.set(path.join(root, 'demos', item.id, 'docker', kind + '.out.txt'), text)
  }
  return records
}

export async function collectTools(root, entries, args) {
  const { values } = parseArgs({ args, options: {
    lang: { type: 'string', multiple: true }, image: { type: 'string', multiple: true }, engine: { type: 'string' }, plan: { type: 'boolean' },
  } })
  const ids = values.lang ?? []
  assert(ids.length && new Set(ids).size === ids.length, 'Select unique inventories with --lang')
  assert(!values.image || ids.length === 1, 'Use image overrides for one inventory at a time')
  const locks = parseEnv(fs.readFileSync(path.join(root, '.env.versions'), 'utf8'))
  const plans = ids.map(id => {
    const item = entries.find(entry => entry.id === id)
    assert(item, 'Unknown inventory: ' + id)
    const refs = values.image ?? item.keys.map(key => locks[key])
    return { item, refs }
  })
  if (values.plan) {
    const output = plans.map(({ item, refs }) => ({
      id: item.id, keys: item.keys, refs, examples: item.examples.map(([task]) => task.sourceFile),
    }))
    console.log(JSON.stringify(output.length === 1 ? output[0] : output, null, 2))
    return
  }
  for (const { item, refs } of plans) {
    assert(refs.length === item.keys.length && refs.every(immutableImage),
      'Supply each immutable --image in order: ' + item.keys.join(', '))
  }
  const session = await createSession(root, values.engine)
  const output = new Map()
  for (const { item, refs } of plans) {
    console.log('Checking', item.id)
    const files = await toolRecords(root, item, session, refs)
    for (const [file, contents] of files) output.set(file, contents)
  }
  publish(output)
  console.log('Published', output.size, 'files for', ids.join(', '))
}
