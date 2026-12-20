import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { parseArgs } from 'node:util'
import { spawnSync } from 'node:child_process'
import { createSession, publish } from '../examples/collect.mjs'
import { validateOrigin } from '../capture/provenance.mjs'
import { stageArchive } from '../examples/service-example.mjs'
import { withServices } from '../examples/services.mjs'
import { officialEvidence } from '../../compose/mongo-samples/search/official/evidence.mjs'
import { digest, encodeCorpus, makeReference, vectorBytes } from './corpus.mjs'

const root = fileURLToPath(new URL('../../', import.meta.url))
const cache = path.join(os.homedir(), '.cache/hello-docker')
const { values } = parseArgs({ options: {
  archive: { type: 'string', default: path.join(cache, 'mongodb/sampledata.archive') },
  download: { type: 'boolean' },
} })
const base = path.join(root, 'compose/mongo-samples/search/official')
const { archive, seed, refs, services, expected, timeoutMs } = JSON.parse(fs.readFileSync(path.join(base, 'instance.json')))
const prior = officialEvidence()
assert(prior && prior.archive.sha256 === archive.sha256)
const session = await createSession(root, 'podman')
assert(!session.origin.sourceDirty && !session.origin.toolDirty, 'Use a clean checkout')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'movie-vectors-'))
try {
  if (values.download) {
    assert(!fs.existsSync(values.archive), 'Use the existing file or supply an unused path')
    const tmp = path.join(dir, 'download')
    const result = spawnSync('curl', ['--disable', '--fail', '--silent', '--show-error', '--max-time', '360',
      '--header', 'If-Match: "' + archive.etag + '"', '--output', tmp, archive.url], { stdio: 'inherit' })
    assert.equal(result.status, 0, 'Download failed')
    await stageArchive(tmp, dir, archive)
    fs.mkdirSync(path.dirname(values.archive), { recursive: true })
    fs.copyFileSync(tmp, values.archive, fs.constants.COPYFILE_EXCL)
    fs.rmSync(tmp)
  } else await stageArchive(values.archive, dir, archive)
  const script = fs.readFileSync(new URL('./export.js', import.meta.url), 'utf8').replaceAll('\r\n', '\n')
  fs.mkdirSync(path.join(dir, 'src'))
  fs.writeFileSync(path.join(dir, 'src/export.js'), script, { flag: 'wx' })
  const documents = await withServices(session, { root: dir, refs, services }, async stack => {
    await stack.start('db')
    await stack.ready('db', timeoutMs)
    stack.exec('db', ['mongorestore', '--quiet', '--stopOnError', '--nsInclude=sample_mflix.embedded_movies',
      '--archive=/data-input/sampledata.archive'])
    const count = Number(stack.exec('db', ['mongosh', '--quiet', '--norc',
      'mongodb://127.0.0.1:27017/sample_mflix', '--file', '/src/export.js']).stdout.trim())
    assert.equal(count, expected.vectors)
    const rows = []
    for (let i = 1; i <= count; i += 800) {
      const output = stack.exec('db', ['sed', '-n', i + ',' + (i + 799) + 'p', '/tmp/embeddings.ndjson'])
      for (const line of output.stdout.trimEnd().split('\n')) {
        const { data, ...movie } = JSON.parse(line)
        rows.push({ ...movie, vector: vectorBytes(data) })
      }
    }
    assert.equal(rows.length, expected.vectors)
    return rows
  })
  const yearRanges = documents.filter(row => typeof row.year === 'string').length
  assert.equal(yearRanges, 10)
  const { bytes, labels } = encodeCorpus(documents, seed)
  const report = makeReference(bytes, labels, [seed.id, '573a1390f29313caabcd42e8', '573a13b5f29313caabd42722', '573a13c5f29313caabd6ee61'])
  assert.deepEqual(report.queries[0].top.map(x => x.id), prior.result.vector.recommendations.map(x => x.id))
  const output = path.join(cache, 'vectors')
  fs.mkdirSync(output, { recursive: true })
  const target = path.join(output, report.dataset.name)
  if (fs.existsSync(target)) assert.equal(digest(fs.readFileSync(target)), report.dataset.sha256)
  else fs.writeFileSync(target, bytes, { flag: 'wx', mode: 0o600 })
  const image = await session.inspect(refs.server)
  const record = { ...report, yearRanges, source: { ...session.origin, archive, seed, imageRef: refs.server,
    imageId: image.id, exportSha256: digest(script), measuredAt: new Date().toISOString() } }
  const resultFile = path.join(root, 'demos/vectors/movie-reference.json')
  fs.mkdirSync(path.dirname(resultFile), { recursive: true })
  // A second preparation of the same corpus must not invalidate every
  // downstream recipe just because wall-clock time or Git HEAD changed.
  if (fs.existsSync(resultFile)) {
    const { source, ...previous } = JSON.parse(fs.readFileSync(resultFile, 'utf8'))
    validateOrigin(source)
    assert(!source.sourceDirty && !source.toolDirty)
    assert.deepEqual(previous, { ...report, yearRanges }, 'Changed corpus or reference ranking')
    for (const key of ['archive', 'seed', 'exportSha256', 'imageRef']) {
      assert.deepEqual(source[key], record.source[key], 'Changed preparation input: ' + key)
    }
    console.log('Reproduced the pinned movie reference. Kept original evidence.')
  } else {
    publish(new Map([[resultFile, JSON.stringify(record, null, 2) + '\n']]))
  }
  console.log('Prepared', report.documents, 'vectors,', report.films, 'films', report.dataset)
  for (const row of report.queries) console.log(row.title, row.row, row.top.map(m => m.key + ' ' + m.title))
} finally {
  fs.rmSync(dir, { recursive: true, force: true })
}
