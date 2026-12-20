import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { createHash } from 'node:crypto'
import { pipeline } from 'node:stream/promises'
import { writeMovieTable } from '../vectors/table.mjs'

// The reader hashes the checked-in lock as a recipe input. A capture also
// checks the staged external bytes before a container can consume them.
export async function stageFile(source, target, lock) {
  assert(typeof source === 'string' && source.length, 'An existing archive path is required')
  assert(Number.isSafeInteger(lock.bytes) && lock.bytes > 0, 'Invalid archive size')
  assert.match(lock.sha256, /^[0-9a-f]{64}$/)
  const stat = fs.lstatSync(source)
  assert(stat.isFile() && stat.size === lock.bytes, 'Expected a regular archive of the pinned size')
  const hash = createHash('sha256')
  await pipeline(fs.createReadStream(source), async function* (chunks) {
    for await (const chunk of chunks) {
      hash.update(chunk)
      yield chunk
    }
  }, fs.createWriteStream(target, { flags: 'wx', mode: 0o400 }))
  assert.equal(hash.digest('hex'), lock.sha256, 'Archive checksum mismatch')
  fs.chmodSync(target, 0o444)
}

export async function stageDataset(dir, inputs, { name, mount }) {
  const file = inputs.find(file => file.mount === mount)
  assert(file, 'Missing dataset reference in the declared recipe inputs')
  const lock = JSON.parse(file.text).dataset
  assert.equal(lock.name, name, 'Selected dataset does not match the reference')
  assert.match(lock.name, /^[a-z0-9][a-z0-9_.-]+$/)
  const source = path.join(process.env.HELLO_DATASET_DIR || path.join(os.homedir(), '.cache/hello-docker/vectors'), lock.name)
  assert(fs.existsSync(source), 'Missing ' + lock.name + '. Prepare the dataset before capture or set HELLO_DATASET_DIR.')
  const folder = path.join(dir, 'dataset')
  fs.mkdirSync(folder)
  await stageFile(source, path.join(folder, lock.name), lock)
  const instance = inputs.find(file => file.mount === 'src/instance.json')
  const format = instance && JSON.parse(instance.text).datasetFormat
  if (format !== undefined) {
    assert.equal(format, 'movie-psv')
    assert.equal(lock.name, 'movies.f32')
    writeMovieTable(path.join(folder, lock.name), path.join(folder, 'movies.psv'))
  }
  return folder
}
