import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { readExample, sources } from '../../../scripts/examples/record.mjs'

export const root = fileURLToPath(new URL('../../../', import.meta.url))
const dir = 'compose/mongo-samples/'
const load = file => JSON.parse(fs.readFileSync(path.join(root, dir, file), 'utf8'))
const spec = load('search/instance.json')

export const task = {
  repository: 'hello-docker', language: 'mongodb-search', sourceFile: dir + 'search/check.js',
  version: '8.0.40', versionArgv: spec.versionArgv, argv: spec.argv,
  extraFiles: ['search/instance.json', 'input/15-search-movies.js', 'output/17-vector-hydration.js.json'].map(file =>
    ({ file: dir + file, mount: 'src/' + path.basename(file) })),
  assertion: 'mflix-indexed-subset-and-positive-control',
  assertVersion(value) { assert.match(value, /^MongoDB 8\.0\.40\nmongosh \d+\.\d+\.\d+/) },
  assertOutput(stdout, stderr) {
    assert.equal(stderr.trim(), '')
    assert.deepEqual(JSON.parse(stdout), {
      sample: '17-vector-hydration', indexed: 3, searchIndex: 'movieSearchIndex',
      original: [{ totalCount: [], results: [] }],
      control: [{ totalCount: [{ count: 1 }], results: [
        { id: '573a1390f29313caabcd42e8', title: 'The Great Train Robbery' },
      ] }],
      vectorIndex: { name: 'vector_index', queryable: true, dimensions: 2048, documents: 0 },
    })
  },
}

export function verifyInputs() {
  const summary = load('output/summary.json')
  const inputs = sources(root, task)
  const check = (id, mount, status, field) => {
    const row = summary.cases.find(item => item.id === id)
    assert.equal(row.status, status)
    assert.equal(row[field], inputs.find(item => item.mount === 'src/' + mount).sha256, 'Source has changed: ' + id)
  }
  check('15-search-movies', '15-search-movies.js', 'skipped', 'inputSha256')
  check('17-vector-hydration', '17-vector-hydration.js.json', 'passed', 'outputSha256')
  return summary.runId
}

export function searchEvidence() {
  const record = readExample(root, task)
  if (!record) return null
  assert(!record.sourceDirty && !record.toolDirty)
  assert.equal(record.imageRef, spec.refs.server)
  const inputs = sources(root, task)
  return {
    caseId: '15-search-movies', sourceRunId: verifyInputs(), scope: 'archived-subset',
    inputSha256: inputs.find(file => file.mount.endsWith('/15-search-movies.js')).sha256,
    sampleSha256: inputs.find(file => file.mount.endsWith('/17-vector-hydration.js.json')).sha256,
    execution: record.execution, engine: record.engine, sourceSha: record.sourceSha,
    toolSha: record.toolSha, capturedAt: record.capturedAt, imageRef: record.imageRef,
    imageId: record.imageId, runtime: record.runtime, result: JSON.parse(record.output),
  }
}
