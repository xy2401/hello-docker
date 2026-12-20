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

// One sample per query and filter, never mix ANN, exact or filtered timings.
export function checkMeasurements(result, reference, modes) {
  assert.equal(result.documents, reference.documents)
  assert.equal(result.films, reference.films)
  assert.deepEqual(Object.keys(result.modes).sort(), Object.keys(modes).sort())
  const reports = []
  for (const [mode, exact] of Object.entries(modes)) {
    const samples = result.modes[mode]
    assert.equal(samples.length, reference.queries.length * 2)
    for (const minYear of [0, 2000]) {
      const times = [], queries = []
      for (const query of reference.queries) {
        const sample = samples.find(item => item.row === query.row && item.minYear === minYear)
        assert(sample, 'Missing query or filter')
        const expected = minYear ? query.recent : query.top
        const { top, ms } = sample
        assert.equal(top.length, expected.length)
        const keys = top.map(pair => pair[0])
        assert.equal(new Set(keys).size, keys.length, 'Duplicate movie')
        for (const [i, pair] of top.entries()) {
          const [key, score] = pair
          assert.equal(pair.length, 2)
          assert(Number.isInteger(key) && key >= 1 && key <= reference.films && key !== query.key)
          assert(Number.isFinite(score) && score >= 0 && score <= 1, 'Invalid score')
          if (i > 0) assert(top[i - 1][1] > score || (top[i - 1][1] === score && keys[i - 1] < key))
          const match = expected.find(item => item.key === key)
          if (match) checkTop([pair], [match])
          else assert(score <= expected.at(-1).score + 1e-5, 'Unrecognized high score')
        }
        if (exact) checkTop(top, expected)
        assert.equal(ms.length, 5)
        assert(ms.every(value => Number.isFinite(value) && value > 0), 'Invalid duration')
        times.push(...ms)
        queries.push({ row: query.row, top, recall: recallAtK(expected.map(item => item.key), keys, expected.length) })
      }
      reports.push({
        mode, minYear, exact, queries, count: times.length,
        recall: queries.reduce((sum, query) => sum + query.recall, 0) / queries.length,
        p50: percentile(times, 0.5), p95: percentile(times, 0.95),
      })
    }
  }
  return reports
}
