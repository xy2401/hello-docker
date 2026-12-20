import assert from 'node:assert/strict'

export const datasetMount = 'fixtures/movie-reference.json'
export const datasetFile = 'demos/vectors/movie-reference.json'

export function checkTop(rows, expected, tolerance = 1e-5) {
  assert.equal(rows.length, expected.length, '程序结果行数不符')
  rows.forEach(([key, score], index) => {
    assert.equal(key, expected[index].key, '程序结果 Top-K 顺序不符')
    assert(Number.isFinite(score) && Math.abs(expected[index].score - score) <= tolerance, '程序结果分数不符')
  })
}

export function checkMovieOutput(stdout, reference) {
  const [header, ...lines] = stdout.trim().split(/\r?\n/)
  assert.equal(header, reference.documents + ' ' + reference.films, '程序结果数据规模不符')
  const rows = lines.map(line => {
    const pair = line.trim().split(/\s+/)
    assert.equal(pair.length, 2, '程序结果列数不符')
    return pair.map(Number)
  })
  checkTop(rows, reference.queries[0].top)
}

// Use the actual number of available answers, count distinct movies and never
// let duplicated documents increase recall.
export function recallAtK(expected, actual, k) {
  assert(Number.isInteger(k) && k > 0)
  const target = new Set(expected.slice(0, k))
  assert(target.size > 0)
  return [...new Set(actual.slice(0, k))].filter(key => target.has(key)).length / target.size
}

export function percentile(samples, fraction) {
  assert(samples.length && samples.every(v => Number.isFinite(v) && v >= 0))
  assert(fraction > 0 && fraction <= 1)
  return [...samples].sort((a, b) => a - b)[Math.ceil(samples.length * fraction) - 1]
}
