import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'

export const dimensions = 2048
export const stride = 8 + dimensions * 4
export const digest = bytes => createHash('sha256').update(bytes).digest('hex')

export function vectorBytes(base64) {
  const packed = Buffer.from(base64, 'base64')
  assert.equal(packed.length, dimensions * 4 + 2)
  assert.equal(packed[0], 0x27, 'Expected BSON float32 vector')
  assert.equal(packed[1], 0, 'Unexpected padding')
  return packed.subarray(2)
}

export function cosine(a, b) {
  assert(a.length && a.length === b.length && a.length % 4 === 0)
  let xy = 0, xx = 0, yy = 0
  for (let i = 0; i < a.length; i += 4) {
    const x = a.readFloatLE(i), y = b.readFloatLE(i)
    xy += x * y
    xx += x * x
    yy += y * y
  }
  assert(xx > 0 && yy > 0 && Number.isFinite(xx + yy + xy), 'Invalid or zero vector')
  return xy / Math.sqrt(xx * yy)
}

// One row per source document. Row 0 is the query. A movie key identifies a
// (title, year) pair and is assigned on the first occurrence in ObjectId order.
export function releaseYear(value) {
  // Ten series carry a start year and a malformed separator in this pinned archive.
  if (Number.isSafeInteger(value)) return value
  const first = /^(\d{4})è(?:\d{4})?$/.exec(value)
  assert(first, 'Expected a release year or a known year range')
  return Number(first[1])
}

export function encodeCorpus(documents, seed) {
  const sorted = [...documents].sort((a, b) => a.id.localeCompare(b.id, 'en'))
  const index = sorted.findIndex(row => row.id === seed.id)
  assert(index >= 0, 'Query movie not found')
  const [first] = sorted.splice(index, 1)
  assert.equal(digest(first.vector), seed.sha256, 'Unexpected seed embedding')
  sorted.unshift(first)
  const keys = new Map(), ids = new Set(), labels = []
  const bytes = Buffer.alloc(sorted.length * stride)
  for (const [i, doc] of sorted.entries()) {
    const { id, title, vector } = doc
    const year = releaseYear(doc.year)
    assert(/^[0-9a-f]{24}$/.test(id) && !ids.has(id), 'Invalid or repeated document ID')
    ids.add(id)
    assert(typeof title === 'string' && title && Number.isSafeInteger(year) && year > 1800 && year < 3000)
    assert.equal(vector.length, dimensions * 4)
    const identity = JSON.stringify([title, year])
    if (!keys.has(identity)) keys.set(identity, keys.size + 1)
    const key = keys.get(identity)
    bytes.writeUInt32LE(key, i * stride)
    bytes.writeUInt32LE(year, i * stride + 4)
    vector.copy(bytes, i * stride + 8)
    labels.push({ key, id, title, year })
  }
  return { bytes, labels }
}

// Exhaustive reference. Filtering precedes scoring, duplicate films keep
// their highest score, and the smaller key wins a score tie.
export function exactTop(bytes, labels, queryIndex = 0, minYear = 0, k = 5) {
  assert.equal(bytes.length, labels.length * stride)
  assert(Number.isInteger(k) && k > 0 && labels[queryIndex])
  const vec = i => bytes.subarray(i * stride + 8, (i + 1) * stride)
  const query = vec(queryIndex), best = new Map()
  for (const [i, row] of labels.entries()) {
    if (row.key === labels[queryIndex].key || row.year < minYear) continue
    const score = (1 + cosine(query, vec(i))) / 2
    if (!best.has(row.key) || best.get(row.key).score < score) best.set(row.key, { ...row, score })
  }
  return [...best.values()].sort((a, b) => b.score - a.score || a.key - b.key).slice(0, k)
}

export function makeReference(bytes, labels, queryIds) {
  assert.equal(new Set(queryIds).size, queryIds.length)
  const queries = queryIds.map(id => {
    const row = labels.findIndex(movie => movie.id === id)
    assert(row >= 0, 'No vector for ' + id)
    const top = exactTop(bytes, labels, row)
    const recent = exactTop(bytes, labels, row, 2000)
    assert(top.length === 5 && recent.length === 5)
    return { row, ...labels[row], top, recent }
  })
  assert.equal(queries[0].row, 0)
  return { format: 'uint32le key + uint32le year + 2048 float32le', dimensions, stride,
    documents: labels.length, films: new Set(labels.map(m => m.key)).size,
    dataset: { name: 'movies.f32', bytes: bytes.length, sha256: digest(bytes) }, queries }
}
