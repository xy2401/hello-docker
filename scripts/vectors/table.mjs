import assert from 'node:assert/strict'
import fs from 'node:fs'
import { dimensions, stride } from './corpus.mjs'

// Nine significant decimal digits suffice to round-trip a finite IEEE binary32.
// A '|' separator keeps the vector literal intact for SQL bulk import.
export function* movieLines(buffer) {
  assert(buffer.length && buffer.length % stride === 0, 'Truncated movie data')
  const values = new Array(dimensions)
  for (let start = 0; start < buffer.length; start += stride) {
    for (let i = 0; i < dimensions; i++) {
      const value = buffer.readFloatLE(start + 8 + 4 * i)
      assert(Number.isFinite(value), 'Non-finite coordinate')
      values[i] = value.toPrecision(9)
    }
    yield [start / stride, buffer.readUInt32LE(start), buffer.readUInt32LE(start + 4),
      '[' + values.join(',') + ']'].join('|') + '\n'
  }
}

export function writeMovieTable(source, target) {
  const fd = fs.openSync(target, 'wx', 0o400)
  try {
    for (const line of movieLines(fs.readFileSync(source))) fs.writeFileSync(fd, line)
    fs.fchmodSync(fd, 0o444)
  } finally { fs.closeSync(fd) }
}
