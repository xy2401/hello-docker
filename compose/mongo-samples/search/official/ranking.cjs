const assert = require('node:assert/strict')

// Independent, exhaustive reference for the cosine index. Retain no raw embeddings.
function rankByCosine(documents, field, query) {
  const q2 = query.reduce((sum, value) => sum + value * value, 0)
  assert(q2 > 0 && Number.isFinite(q2), 'Invalid query vector')
  return documents.map(doc => {
    const values = doc[field].toFloat32Array()
    assert.equal(values.length, query.length)
    let dot = 0, squared = 0
    for (let i = 0; i < values.length; i++) {
      dot += values[i] * query[i]
      squared += values[i] * values[i]
    }
    assert(squared > 0 && Number.isFinite(squared) && Number.isFinite(dot), 'Invalid movie vector')
    const cosineScore = (1 + dot / Math.sqrt(q2 * squared)) / 2
    return { id: doc._id.toHexString(), title: doc.title, year: Number(doc.year), cosineScore }
  }).sort((a, b) => b.cosineScore - a.cosineScore || a.id.localeCompare(b.id))
}

module.exports = { rankByCosine }
