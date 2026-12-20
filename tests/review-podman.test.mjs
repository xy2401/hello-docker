import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import test from 'node:test'
import { sha256 } from '../scripts/lib/paths.mjs'
import { reviewPodman, validateReview } from '../scripts/lib/review-podman.mjs'

const root = fileURLToPath(new URL('../', import.meta.url))
const ids = ['container-basics', 'image-build', 'compose-http']
const manifest = id => 'scenarios/' + id + '.json'
const record = id => JSON.parse(fs.readFileSync(path.join(root, 'evidence', id, 'review.json')))
const archive = process.env.PODMAN_REVIEW_ARCHIVE
const lang = process.env.LANG_REVIEW_ROOT

// Present a different checkout or corrupt artifact without writing to either.
function replaceRead(t, file, mutate) {
  const read = fs.readFileSync
  const target = fs.realpathSync(file)
  return t.mock.method(fs, 'readFileSync', (name, encoding) => {
    if (typeof name !== 'string' || path.resolve(name) !== target) return read(name, encoding)
    const result = mutate(read(name, 'utf8'))
    return encoding === 'utf8' ? result : Buffer.from(result)
  })
}

test('offline scenario reviews disclose missing host attributes and preserve the Compose warning', () => {
  for (const id of ids) {
    const review = validateReview(record(id), root, manifest(id))
    assert.equal(review.engine.rootless, null)
    assert.equal(review.sourceDirty, null)
    assert.equal(review.toolDirty, null)
    assert.equal(review.workflowUrl, null)
    assert.doesNotMatch(JSON.stringify(review), /\/mnt\/|\/home\/|[a-z]:[\\/]|127\.0\.0\.1|\b10\.\d+\.\d+\.\d+/i)
    if (id === 'compose-http') {
      assert.match(review.stderr, /did not shut down/)
      assert.equal(review.stdout, 'http=200\npayload=hello-docker\n')
      assert.notEqual(review.outputSha256, review.artifacts['stdout.txt'])
    } else assert.equal(review.outputSha256, review.artifacts['stdout.txt'])
  }
})

test('review checks fail on swapped scenarios, overwritten output and recalculated self-hashes', () => {
  const review = record('container-basics')
  assert.throws(() => validateReview(review, root, manifest('image-build')), /Projection differs/)
  assert.throws(() => validateReview({ ...review, stdout: 'changed' }, root, manifest('container-basics')), /Review was modified/)
  const { reviewSha256, ...forged } = review
  forged.toolSha = 'a'.repeat(40)
  const newHash = sha256(JSON.stringify(forged))
  assert.notEqual(newHash, reviewSha256)
  assert.throws(() => validateReview({ ...forged, reviewSha256: newHash }, root, manifest('container-basics')), /Projection differs/)
})

test('only complete LF and CRLF checkouts of the exact input are valid', t => {
  const review = record('container-basics')
  const check = () => validateReview(review, root, manifest(review.scenarioId))
  const file = path.join(root, '.env.versions')
  for (const eol of ['\n', '\r\n']) {
    const mock = replaceRead(t, file, text => text.replace(/\r?\n/g, eol))
    assert.equal(check().status, 'passed')
    mock.mock.restore()
  }
  const mock = replaceRead(t, file, text => text.replace(/\r?\n/g, '\n').replace('\n', '\r\n'))
  assert.throws(check, /Mixed line endings/)
  mock.mock.restore()
  replaceRead(t, file, text => text + '# edited\n')
  assert.throws(check, /Source changed/)
})

// Standalone CI validates the frozen records above. The workspace can also
// reproduce each review from the original archive via these explicit inputs.
test('read-only archive replay reproduces all published Docker records', { skip: !archive }, () => {
  for (const id of ids) assert.deepEqual(reviewPodman(archive, root, manifest(id)), record(id))
})

test('Python source, readonly mount, image and assertions match the archived batch', { skip: !archive || !lang }, () => {
  const result = reviewPodman(archive, lang, 'support/docker/python-basic.json')
  const stored = JSON.parse(fs.readFileSync(path.join(lang, 'demos/python/docker-pilot/review.json')))
  assert.deepEqual(result, stored)
  assert.equal(result.assertions.length, 3)
})

test('archive replay rejects altered environment, scenario steps and output', { skip: !archive }, t => {
  const id = 'image-build'
  const review = record(id)
  for (const file of ['environment.json', id + '/steps.json', id + '/stdout.txt']) {
    const mock = replaceRead(t, path.join(archive, 'data', review.runId, file), text => text + ' ')
    assert.throws(() => reviewPodman(archive, root, manifest(id)), /modified|Changed artifact/)
    mock.mock.restore()
  }
})
