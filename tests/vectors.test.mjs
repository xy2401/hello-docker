import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { cosine, digest, encodeCorpus, exactTop, releaseYear, stride, vectorBytes } from '../scripts/vectors/corpus.mjs'
import { checkMovieOutput, recallAtK, percentile } from '../scripts/vectors/validation.mjs'

test('movie encoding, start-year normalization, pre-filter and movie-level tie breaking', () => {
  assert.equal(releaseYear('2004è2013'), 2004)
  assert.throws(() => releaseYear('2004?'))
  const item = (id, title, year, x, y) => {
    const vector = Buffer.alloc(8192)
    vector.writeFloatLE(x); vector.writeFloatLE(y, 4)
    return { id: String(id).padStart(24, '0'), title, year, vector }
  }
  const seed = item(7, 'query', 1999, 1, 0)
  const docs = [seed, item(3, 'A', 1989, 1, 0), item(1, 'B', 2010, 0, 1),
    item(2, 'B', 2010, 3, 4), item(4, 'C', 2002, 3, 4)]
  const { bytes, labels } = encodeCorpus(docs, { id: seed.id, sha256: digest(seed.vector) })
  assert.equal(bytes.length, 5 * stride)
  assert.equal(bytes.readUInt32LE(4), 1999)
  assert.deepEqual(exactTop(bytes, labels, 0, 2000, 2).map(x => [x.title, x.score]), [['B', 0.8], ['C', 0.8]])
  assert.equal(exactTop(bytes, labels)[0].title, 'A')
  assert.throws(() => cosine(seed.vector, Buffer.alloc(8192)))
  assert.throws(() => vectorBytes('invalid'))
  assert.throws(() => encodeCorpus(docs, { id: seed.id, sha256: 'wrong' }))
})

test('ranking and nearest-rank statistics reject fabricated scores and duplicate credit', () => {
  assert.equal(recallAtK([1, 2, 3], [1, 1, 2], 3), 2 / 3)
  assert.equal(percentile([8, 2, 5, 4], 0.95), 8)
  assert.equal(percentile([8, 2, 5, 4], 0.5), 4)
  assert.throws(() => percentile([], 0.95))
  const ref = JSON.parse(fs.readFileSync(new URL('../demos/vectors/movie-reference.json', import.meta.url)))
  const text = [ref.documents + ' ' + ref.films, ...ref.queries[0].top.map(x => x.key + ' ' + x.score)].join('\n')
  checkMovieOutput(text, ref)
  assert.throws(() => checkMovieOutput(text + ' fake', ref))
  assert.throws(() => checkMovieOutput(text.replace(/0\.\d+/, '1'), ref))
  assert.throws(() => checkMovieOutput(text.replace(/^[0-9]+/, '0'), ref))
})
