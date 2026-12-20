import assert from 'node:assert/strict'
import test from 'node:test'
import { officialEvidence, validateResult, verifyInputs } from '../compose/mongo-samples/search/official/evidence.mjs'
import ranking from '../compose/mongo-samples/search/official/ranking.cjs'

test('both original MFlix expressions bind to a validated archive and existing 2048d embedding', () => {
  const record = officialEvidence()
  assert.deepEqual(verifyInputs().cases.map(row => row.id), ['15-search-movies', '16-vector-search'])
  assert.equal(record.scope, 'official-mflix')
  assert.equal(record.archive.bytes, 398249219)
  assert.equal(record.result.vector.checked, 3403)
  assert.equal(record.result.vector.seed.title, 'The Matrix')
  assert.equal(record.result.vector.original[0].score, 1)
  assert.equal(record.result.search.original.total, 0)
  assert.equal(record.result.search.control.total, 1)
  assert.equal(record.result.vector.recommendations[0].title, 'TRON')
  assert(!JSON.stringify(record).includes('"queryVector":['))
})

test('reject a different seed, score drift, missing neighbors, duplicates or failed positive control', () => {
  const original = officialEvidence().result
  for (const modify of [
    data => { data.vector.seed.sha256 = 'f'.repeat(64) },
    data => { data.vector.dimensions = 1536 },
    data => { data.vector.checked-- },
    data => { data.vector.original[1].score -= 0.01 },
    data => { data.vector.original.pop() },
    data => { data.vector.recommendations[2] = data.vector.recommendations[1] },
    data => { data.vector.recommendations[0].id = data.vector.seed.id },
    data => { data.vector.recommendations[0].filmRank = 3 },
    data => { data.search.control = { total: 0, movies: [] } },
  ]) {
    const changed = structuredClone(original)
    modify(changed)
    assert.throws(() => validateResult(changed))
  }
})

test('cosine reference retains equal vectors and groups titles only within the same year', () => {
  const movie = (id, title, year, vector) => ({
    _id: { toHexString: () => id }, title, year, v: { toFloat32Array: () => Float32Array.from(vector) },
  })
  const input = [
    movie('d', 'Other', 2020, [-2, 0]), movie('b', 'Original', 1999, [2, 0]),
    movie('a', 'Original', 1999, [1, 0]), movie('c', 'Original', 2020, [0, 1]),
  ]
  const rows = ranking.rankByCosine(input, 'v', [1, 0])
  assert.deepEqual(rows.map(r => [r.id, r.cosineScore, r.filmRank, r.copies, r.representative]), [
    ['a', 1, 1, 2, true], ['b', 1, 1, 2, false], ['c', 0.5, 2, 1, true], ['d', 0, 3, 1, true],
  ])
  assert.throws(() => ranking.rankByCosine(input, 'v', [0, 0]))
  assert.throws(() => ranking.rankByCosine(input, 'v', [1, 0, 1]))
  assert.throws(() => ranking.rankByCosine([movie('a', 'Empty', 2000, [NaN, 0])], 'v', [1, 0]))
})
