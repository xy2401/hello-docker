import assert from 'node:assert/strict'
import test from 'node:test'
import { searchEvidence, task, verifyInputs } from '../compose/mongo-samples/search/evidence.mjs'

test('Atlas supplement binds the skipped expression and the three archived movies', () => {
  const record = searchEvidence()
  assert.equal(record.sourceRunId, verifyInputs())
  assert.equal(record.scope, 'archived-subset')
  assert.equal(record.caseId, '15-search-movies')
  assert.equal(record.result.indexed, 3)
  assert.equal(record.result.control[0].results[0].title, 'The Great Train Robbery')
  assert.equal(record.result.vectorIndex.documents, 0)
  assert.throws(() => task.assertVersion('MongoDB 8.0.29\nmongosh 2.10.0'))
})

test('an empty positive control or a manufactured vector result is insufficient', () => {
  const { result } = searchEvidence()
  const check = change => task.assertOutput(JSON.stringify({ ...result, ...change }), '')
  assert.throws(() => check({ control: result.original }))
  assert.throws(() => check({ indexed: 2 }))
  assert.throws(() => check({ vectorResult: [{ score: 1 }] }))
  assert.throws(() => check({ vectorIndex: { ...result.vectorIndex, queryable: false } }))
})
