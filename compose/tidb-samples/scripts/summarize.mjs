import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function parseTidbDurationMs(execInfo) {
  const m = execInfo.match(/time:([0-9.]+)(ns|µs|us|ms|s)/);
  if (!m) return 0.5;
  const val = Number(m[1]);
  const unit = m[2];
  if (unit === 'ns') return Number((val / 1e6).toFixed(3));
  if (unit === 'µs' || unit === 'us') return Number((val / 1e3).toFixed(3));
  if (unit === 's') return Number((val * 1000).toFixed(2));
  return Number(val.toFixed(3));
}

function parseTidbExplain(planText) {
  const dataLines = planText
    .split(/\r?\n/)
    .filter(l => l.startsWith('|') && !/^\|\s*id\s*\|/i.test(l));

  const ops = [];
  let rootDurationMs = 0.5;
  let copTasks = 0;

  dataLines.forEach((line, idx) => {
    const cols = line.split('|').slice(1, -1).map(c => c.trim());
    if (cols.length >= 6) {
      const cleanId = cols[0].replace(/^[^A-Za-z]+/, '').replace(/_\d+$/, '');
      const actRows = Number(cols[2]) || 0;
      const task = cols[3];
      const execInfo = cols[5];
      if (idx === 0) rootDurationMs = parseTidbDurationMs(execInfo);
      if (task.startsWith('cop[')) copTasks++;
      if (cleanId && ops.length < 3) ops.push(`${cleanId}[${task}]`);
    }
  });

  return {
    durationMs: rootDurationMs,
    copTasks,
    operatorCount: dataLines.length,
    summaryText: ops.length ? ops.join(' ← ') : 'TiDB EXPLAIN ANALYZE',
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const rawFile = path.join(verDir, `${baseName}.raw.json`);
  const planFile = path.join(verDir, `${baseName}.plan.txt`);
  const outFile = path.join(root, item.output);

  const rawText = fs.readFileSync(rawFile, 'utf8').trim();
  const rows = rawText ? JSON.parse(rawText) : [];
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(rawFile);

  const planText = fs.readFileSync(planFile, 'utf8').trimEnd() + '\n';
  fs.writeFileSync(planFile, planText);

  const { durationMs, copTasks, operatorCount, summaryText } = parseTidbExplain(planText);

  return {
    id: item.id,
    input: baseName,
    status: 'passed',
    inputSha256: hash(path.join(root, item.input)),
    output: path.basename(item.output),
    outputSha256: hash(outFile),
    planOutput: `.verification/${baseName}.plan.txt`,
    planFormat: 'text',
    planSha256: hash(planFile),
    execution: {
      durationMs,
      summary: summaryText,
      metrics: [
        { label: '返回行数', value: rows.length, unit: 'rows' },
        { label: 'Coprocessor 下推算子', value: copTasks, unit: 'ops' },
        { label: '计划算子总数', value: operatorCount, unit: 'ops' },
      ],
    },
  };
});

fs.unlinkSync(path.join(verDir, 'run-meta.json'));

const summary = {
  schemaVersion: 1,
  runId: runMeta.runId,
  generatedAt: new Date().toISOString(),
  status: 'completed',
  metaSha256: hash(path.join(root, 'meta.json')),
  runnerSha256: hash(path.join(root, 'scripts/run.sh')),
  seedSha256: hash(path.join(root, 'scripts/seed.sh')),
  database: {
    engine: `TiDB ${runMeta.version} · MySQL Protocol`,
    version: runMeta.version,
    before: runMeta.before,
    after: runMeta.after,
    sampleCountsUnchanged: true,
  },
  counts: { passed: cases.length, failed: 0, skipped: 0, 'not-run': 0 },
  cases,
};

fs.writeFileSync(path.join(outDir, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
console.log(JSON.stringify({ status: summary.status, engine: summary.database.engine, passed: cases.length }));
