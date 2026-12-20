import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { readExample, sources } from '../../../../scripts/examples/record.mjs'

export const root = fileURLToPath(new URL('../../../../', import.meta.url))
const dir = 'compose/mongo-samples/'
const batch = dir + 'search/official/'
const load = name => JSON.parse(fs.readFileSync(path.join(root, name), 'utf8'))
const spec = load(batch + 'instance.json')
const ids = ['15-search-movies', '16-vector-search']

function validateRows(rows, firstRank, seed) {
  assert.equal(rows.length, 5)
  assert.equal(new Set(rows.map(row => row.id)).size, 5)
  for (const [i, row] of rows.entries()) {
    assert.match(row.id, /^[a-f0-9]{24}$/)
    assert(row.title && Number.isInteger(row.year))
    assert(Number.isInteger(row.rank) && row.rank >= 1 && row.rank <= spec.expected.vectors)
    assert(Number.isInteger(row.copies) && row.copies >= 1)
    if (firstRank) {
      assert(row.representative, 'Expected the first document for this film')
      assert.equal(row.filmRank, firstRank + i, 'Exact film rank differs from full cosine scan')
    }
    assert(Number.isFinite(row.score) && row.score >= 0 && row.score <= 1.000001)
    assert(Number.isFinite(row.cosineScore) && Math.abs(row.score - row.cosineScore) < 1e-5, 'Score differs from cosine scan')
    if (i) assert(rows[i - 1].score >= row.score, 'Scores must descend')
    if (firstRank) assert.notEqual(row.id, seed.id)
  }
}

export function validateResult({ counts, search, vector }) {
  assert.deepEqual(counts, spec.expected)
  assert.equal(search.index, 'movieSearchIndex')
  for (const facet of [search.original, search.control]) {
    assert(Number.isSafeInteger(facet.total) && facet.total >= 0)
    assert.equal(facet.movies.length, Math.min(5, facet.total))
    for (const row of facet.movies) assert(row.title && /^[a-f0-9]{24}$/.test(row.id))
  }
  assert(search.control.movies.some(row => row.id === '573a1390f29313caabcd42e8' && row.title === 'The Great Train Robbery'))
  assert.equal(vector.index, 'vector_index')
  assert.equal(vector.field, 'plot_embedding_voyage_3_large')
  assert.equal(vector.similarity, 'cosine')
  assert.equal(vector.dimensions, 2048)
  assert.deepEqual(vector.seed, { ...spec.seed, encoding: 'BSON subtype 9 / float32 LE' })
  assert.equal(vector.checked, counts.vectors)
  validateRows(vector.original, 0, spec.seed)
  const first = vector.original[0]
  assert.equal(first.id, spec.seed.id)
  assert.equal(first.title, spec.seed.title)
  assert.equal(first.rank, 1)
  assert(Math.abs(first.score - 1) < 1e-5)
  validateRows(vector.recommendations, 2, spec.seed)
  const films = vector.recommendations.map(row => JSON.stringify([row.title, row.year]))
  assert.equal(new Set(films).size, 5)
  for (const row of vector.original.slice(1)) {
    const film = vector.recommendations[row.filmRank - 2]
    if (film && row.representative) assert.equal(row.id, film.id)
  }
}

export const task = {
  repository: 'hello-docker', language: 'mongodb-search', sourceFile: batch + 'check.js',
  version: '8.0.40', versionArgv: spec.versionArgv, argv: spec.argv,
  extraFiles: [batch + 'instance.json', batch + 'ranking.cjs', ...ids.map(id => dir + 'input/' + id + '.js')]
    .map(file => ({ file, mount: 'src/' + path.basename(file) })),
  assertion: 'official-mflix-search-and-2048d-nearest-neighbors',
  assertVersion(value) {
    assert.match(value, /mongorestore version: \d+\.\d+\.\d+/)
    assert.match(value, /MongoDB 8\.0\.40\nmongosh \d+\.\d+\.\d+/)
  },
  assertOutput(stdout, stderr) {
    assert.equal(stderr.trim(), '')
    validateResult(JSON.parse(stdout))
  },
}

// The whole source batch stays immutable. Relate both supplemental results to
// their original query bytes and run ID, never to a collection name alone.
export function verifyInputs() {
  const summary = load(dir + 'output/summary.json')
  const inputs = sources(root, task)
  const cases = ids.map(id => {
    const row = summary.cases.find(item => item.id === id)
    assert.equal(row.status, 'skipped')
    const input = inputs.find(file => file.file === dir + 'input/' + id + '.js')
    assert.equal(row.inputSha256, input.sha256)
    return { id, inputSha256: input.sha256 }
  })
  return { sourceRunId: summary.runId, cases }
}

export function officialEvidence() {
  const record = readExample(root, task)
  if (!record) return null
  assert(!record.sourceDirty && !record.toolDirty)
  assert.equal(record.imageRef, spec.refs.server)
  return {
    ...verifyInputs(), scope: 'official-mflix', archive: spec.archive,
    execution: record.execution, engine: record.engine, capturedAt: record.capturedAt,
    sourceSha: record.sourceSha, toolSha: record.toolSha, imageRef: record.imageRef,
    imageId: record.imageId, runtime: record.runtime, result: JSON.parse(record.output),
  }
}
