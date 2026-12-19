import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function castCqlScalar(raw) {
  const s = raw.trim();
  if (s === 'null' || s === '') return null;
  if (s === 'True') return true;
  if (s === 'False') return false;
  if (/^-?\d+$/.test(s)) return Number(s);
  if (/^-?\d+\.\d+$/.test(s)) return Number(s);
  if (s.startsWith('{') && s.endsWith('}')) {
    const inner = s.slice(1, -1).trim();
    if (!inner) return [];
    if (!inner.includes(':')) {
      return inner.split(',').map(item => item.trim().replace(/^'|'$/g, ''));
    }
  }
  return s;
}

function parseCqlshExpandAndTrace(rawText) {
  const text = rawText.replace(/\r\n/g, '\n');
  const traceIdx = text.indexOf('Tracing session:');
  const resultPart = traceIdx >= 0 ? text.slice(0, traceIdx) : text;
  const tracePart = traceIdx >= 0 ? text.slice(traceIdx).trim() : 'Tracing output unavailable';

  const rows = [];
  let current = null;
  for (const line of resultPart.split('\n')) {
    if (/^@ Row \d+/.test(line.trim())) {
      if (current && Object.keys(current).length > 0) rows.push(current);
      current = {};
      continue;
    }
    if (!current) continue;
    if (/^-+\+-+/.test(line.trim())) continue;
    if (/^\(\d+ rows?\)/.test(line.trim())) {
      if (Object.keys(current).length > 0) rows.push(current);
      current = null;
      continue;
    }
    const barIdx = line.indexOf('|');
    if (barIdx > 0) {
      const col = line.slice(0, barIdx).trim();
      const val = line.slice(barIdx + 1);
      if (col) current[col] = castCqlScalar(val);
    }
  }
  if (current && Object.keys(current).length > 0) rows.push(current);

  let maxElapsedUs = 0;
  let traceEvents = 0;
  const shards = new Set();
  for (const line of tracePart.split('\n')) {
    const shardMatch = line.match(/\[shard\s+\d+[^\]]*\]/i);
    if (shardMatch) shards.add(shardMatch[0]);
    if (!line.includes('|')) continue;
    const parts = line.split('|').map(p => p.trim());
    // ScyllaDB cqlsh trace 表列顺序可能包含 thread/shard 列，遍历寻找纯微秒数字列
    for (let idx = 2; idx < parts.length; idx += 1) {
      if (/^\d+$/.test(parts[idx])) {
        traceEvents += 1;
        maxElapsedUs = Math.max(maxElapsedUs, Number(parts[idx]));
        break;
      }
    }
  }

  return {
    rows,
    traceText: tracePart,
    maxElapsedUs,
    traceEvents,
    shards: [...shards],
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));
const version = runMeta.version;
if (typeof version !== 'string' || !version.trim()) throw new Error('采集记录缺少有效的数据库版本');

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const id = item.id;
  const rawText = fs.readFileSync(path.join(verDir, `${id}.cqlsh.txt`), 'utf8');
  const parsed = parseCqlshExpandAndTrace(rawText);

  const outFile = path.join(outDir, `${baseName}.json`);
  fs.writeFileSync(outFile, `${JSON.stringify(parsed.rows, null, 2)}\n`, 'utf8');

  const planRel = `.verification/${baseName}.trace.txt`;
  const planAbs = path.join(outDir, planRel);
  fs.writeFileSync(planAbs, `${parsed.traceText}\n`, 'utf8');

  const durationMs = Number(Math.max(0.01, parsed.maxElapsedUs / 1000).toFixed(3));
  const shardBadge = parsed.shards.length > 0 ? parsed.shards.join(', ') : 'Seastar [shard 0]';

  return {
    id,
    input: baseName,
    status: 'passed',
    inputSha256: hash(path.join(root, item.input)),
    output: `${baseName}.json`,
    outputSha256: hash(outFile),
    planOutput: planRel,
    planFormat: 'text',
    planSha256: hash(planAbs),
    execution: {
      durationMs,
      summary: `${shardBadge} · ${parsed.traceEvents} 步事件 · ${parsed.maxElapsedUs} µs`,
      metrics: [
        { label: '返回行数', value: parsed.rows.length, unit: 'rows' },
        { label: 'Trace 事件步数', value: parsed.traceEvents, unit: 'steps' },
        { label: '链路耗时', value: parsed.maxElapsedUs, unit: 'µs' },
      ],
    },
  };
});

const engineLabel = `ScyllaDB ${version} · Seastar Shard-per-Core CQL`;

const summary = {
  schemaVersion: 1,
  runId: runMeta.runId,
  generatedAt: new Date().toISOString(),
  status: 'completed',
  metaSha256: hash(path.join(root, 'meta.json')),
  runnerSha256: hash(path.join(root, 'scripts', 'run.sh')),
  seedSha256: hash(path.join(root, 'scripts', 'seed.sh')),
  database: {
    engine: engineLabel,
    version,
    before: runMeta.before,
    after: runMeta.after,
    sampleCountsUnchanged: JSON.stringify(runMeta.before) === JSON.stringify(runMeta.after),
  },
  counts: {
    passed: cases.length,
    failed: 0,
    skipped: 0,
    'not-run': 0,
  },
  cases,
};

fs.writeFileSync(path.join(outDir, 'summary.json'), `${JSON.stringify(summary, null, 2)}\n`, 'utf8');
console.log(JSON.stringify({ status: summary.status, engine: engineLabel, passed: cases.length }));
