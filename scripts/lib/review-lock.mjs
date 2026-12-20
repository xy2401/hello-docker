import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

const sha256 = value => createHash('sha256').update(value).digest('hex')
// Lock the four independently verified projections. A standalone checkout can
// detect metadata substitution even if the review's self-hash is recomputed.
const reviewLocks = {
  'container-basics': 'fba1f293bf8dc493f19b54844c9520e649ea1d9d7c05bf0a19c933509d63eb9f',
  'image-build': '390c27ba34a4017ad0ce099dd4caeb717f789e8af0e0e927a4158478fa5ff8b9',
  'compose-http': '7a4772332592a195f7b9cdc2fe12d6db358585f3e91e1a8dbb83682a4d7ce11f',
  'python-basic': '7dcbefac49596090986dd3f9b769698e811168d99e8cdec3d881a4524c79b1d1',
}

export function verifyReviewLock(review, id) {
  const { reviewSha256, ...body } = review
  assert.equal(sha256(JSON.stringify(body)), reviewSha256, 'Review was modified')
  assert.equal(reviewSha256, reviewLocks[id], 'Projection differs from the reviewed archive')
}

export function verifyTextInput(root, file, expected) {
  const bytes = fs.readFileSync(path.join(root, file))
  if (sha256(bytes) === expected) return
  const text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes)
  const lf = text.replaceAll('\r\n', '\n')
  const crlf = lf.replaceAll('\n', '\r\n')
  assert(!lf.includes('\r') && (text === lf || text === crlf), 'Mixed line endings: ' + file)
  assert.equal(sha256(text === lf ? crlf : lf), expected, 'Source changed: ' + file)
}
