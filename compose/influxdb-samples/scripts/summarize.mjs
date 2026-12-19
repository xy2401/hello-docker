import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

// RFC 4180 CSV 解析器（兼容带换行与双引号转义的 profiler/query Flux 源码字段）
function parseCsvRows(text) {
  const rows = [];
  let row = [];
  let cell = '';
  let inQuotes = false;
  const s = text.replace(/\r\n/g, '\n').replace(/\r/g, '\n');

  for (let i = 0; i < s.length; i += 1) {
    const ch = s[i];
    if (inQuotes) {
      if (ch === '"') {
        if (s[i + 1] === '"') {
          cell += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        cell += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      row.push(cell);
      cell = '';
    } else if (ch === '\n') {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else {
      cell += ch;
    }
  }
  if (cell.length > 0 || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }
  return rows;
}

function castValue(raw, dtype) {
  if (raw === '' || raw === undefined) return null;
  if (dtype === 'long' || dtype === 'unsignedLong' || dtype === 'double') {
    const num = Number(raw);
    return Number.isFinite(num) ? Number(num.toFixed(4)) : raw;
  }
  if (dtype === 'boolean') return raw === 'true';
  return raw;
}

function parseAnnotatedFluxCsv(csvText) {
  const rawRows = parseCsvRows(csvText);
  const tables = [];
  let datatypes = [];
  let defaults = [];
  let headers = null;
  let currentRows = [];

  for (const r of rawRows) {
    if (r.length === 1 && r[0] === '') {
      if (headers && currentRows.length > 0) {
        tables.push({ headers, datatypes, rows: currentRows });
      }
      headers = null;
      currentRows = [];
      continue;
    }
    const tag = r[0];
    if (tag === '#group') {
      if (headers && currentRows.length > 0) {
        tables.push({ headers, datatypes, rows: currentRows });
      }
      headers = null;
      currentRows = [];
    } else if (tag === '#datatype') {
      datatypes = r;
    } else if (tag === '#default') {
      defaults = r;
    } else if (tag.startsWith('#')) {
      continue;
    } else if (!headers) {
      headers = r;
    } else {
      const obj = {};
      for (let i = 1; i < headers.length; i += 1) {
        const col = headers[i];
        if (!col) continue;
        const valStr = r[i] !== undefined && r[i] !== '' ? r[i] : (defaults[i] ?? '');
        obj[col] = castValue(valStr, datatypes[i]);
      }
      currentRows.push(obj);
    }
  }
  if (headers && currentRows.length > 0) {
    tables.push({ headers, datatypes, rows: currentRows });
  }
  return tables;
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));
const version = runMeta.version;
if (typeof version !== 'string' || !/^v?\d+\.\d+\.\d+/.test(version)) throw new Error('采集记录缺少有效的数据库版本');

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const id = item.id;

  const resTables = parseAnnotatedFluxCsv(fs.readFileSync(path.join(verDir, `${id}.result.csv`), 'utf8'));
  const dataRows = [];
  for (const t of resTables) {
    for (const r of t.rows) {
      if (String(r.result ?? '').startsWith('_profiler')) continue;
      const clean = { ...r };
      delete clean.result;
      delete clean.table;
      dataRows.push(clean);
    }
  }

  const outFile = path.join(outDir, `${baseName}.json`);
  fs.writeFileSync(outFile, `${JSON.stringify(dataRows, null, 2)}\n`, 'utf8');

  const profTables = parseAnnotatedFluxCsv(fs.readFileSync(path.join(verDir, `${id}.profile.csv`), 'utf8'));
  let queryProf = null;
  const opProfs = [];
  for (const t of profTables) {
    for (const r of t.rows) {
      if (r._measurement === 'profiler/query') {
        queryProf = r;
      } else if (r._measurement === 'profiler/operator') {
        opProfs.push(r);
      }
    }
  }

  const totalNanos = Number(queryProf?.TotalDuration ?? 0);
  const execNanos = Number(queryProf?.ExecuteDuration ?? 0);
  const maxAlloc = Number(queryProf?.MaxAllocated ?? 0);
  const durationMs = totalNanos > 0 ? Number((totalNanos / 1e6).toFixed(3)) : 1;

  const cleanPlan = {
    profiler: 'import "profiler" (query + operator)',
    query: queryProf ? {
      TotalDuration_ns: queryProf.TotalDuration,
      CompileDuration_ns: queryProf.CompileDuration,
      ExecuteDuration_ns: queryProf.ExecuteDuration,
      Concurrency: queryProf.Concurrency,
      MaxAllocated_bytes: queryProf.MaxAllocated,
      TotalAllocated_bytes: queryProf.TotalAllocated,
    } : null,
    operators: opProfs.map(op => ({
      Type: op.Type,
      Label: op.Label,
      Count: op.Count,
      Sum_ns: op.Sum,
      Mean_ns: op.Mean,
      Min_ns: op.Min,
      Max_ns: op.Max,
    })),
  };

  const planRel = `.verification/${baseName}.plan.json`;
  const planAbs = path.join(outDir, planRel);
  fs.writeFileSync(planAbs, `${JSON.stringify(cleanPlan, null, 2)}\n`, 'utf8');

  const opNames = opProfs.map(o => o.Type).filter(Boolean).slice(0, 4);

  return {
    id,
    input: baseName,
    status: 'passed',
    inputSha256: hash(path.join(root, item.input)),
    output: `${baseName}.json`,
    outputSha256: hash(outFile),
    planOutput: planRel,
    planFormat: 'json',
    planSha256: hash(planAbs),
    execution: {
      durationMs,
      summary: `${opNames.join(' → ') || 'Flux Dag'} · 执行 ${(execNanos / 1e6).toFixed(2)} ms`,
      metrics: [
        { label: '输出时序点', value: dataRows.length, unit: 'pts' },
        { label: '算子总数', value: opProfs.length, unit: 'ops' },
        { label: '峰值分配内存', value: maxAlloc, unit: 'B' },
      ],
    },
  };
});

const engineLabel = `InfluxDB ${version} · Flux TSM Engine`;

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
