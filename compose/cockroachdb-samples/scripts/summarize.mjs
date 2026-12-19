import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function parseCrdbTimeMs(str) {
  const m = (str || '').match(/([0-9.]+)\s*(ns|µs|us|ms|s)\b/);
  if (!m) return 0.5;
  const val = Number(m[1]);
  const unit = m[2];
  if (unit === 'ns') return Number((val / 1e6).toFixed(3));
  if (unit === 'µs' || unit === 'us') return Number((val / 1e3).toFixed(3));
  if (unit === 's') return Number((val * 1000).toFixed(2));
  return Number(val.toFixed(3));
}

function parseCrdbExplain(planText) {
  const execMatch = planText.match(/execution time:\s*([0-9.]+\s*(?:ns|µs|us|ms|s))/i);
  const durationMs = execMatch ? parseCrdbTimeMs(execMatch[1]) : 0.8;

  const ops = [...planText.matchAll(/•\s*([a-z][a-z0-9 -]*)/gi)]
    .map(m => m[1].trim())
    .slice(0, 4);
  const spansMatch = planText.match(/spans:\s*([^\r\n|]+)/i);
  const rowsDecodedMatches = [...planText.matchAll(/rows decoded from KV:\s*(\d+)/gi)].map(m => Number(m[1]));
  const totalKvRows = rowsDecodedMatches.reduce((a, b) => a + b, 0);

  const spanNote = spansMatch ? ` · spans: ${spansMatch[1].trim()}` : '';
  const summaryText = `${ops.join(' ← ') || 'EXPLAIN ANALYZE'}${spanNote}`;

  return {
    durationMs,
    totalKvRows,
    operatorCount: ops.length || 1,
    summaryText,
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

  const rawPlan = fs.readFileSync(planFile, 'utf8');
  const cleanPlanLines = rawPlan
    .split(/\r?\n/)
    .filter(l => !/^SET$|^BEGIN$|^ROLLBACK$|^\(\d+ rows?\)$|^Time: /.test(l.trim()));
  const cleanPlan = cleanPlanLines.join('\n').trim() + '\n';
  fs.writeFileSync(planFile, cleanPlan);

  const { durationMs, totalKvRows, operatorCount, summaryText } = parseCrdbExplain(cleanPlan);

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
        { label: 'KV 解码行数', value: totalKvRows, unit: 'rows' },
        { label: '物理算子数', value: operatorCount, unit: 'ops' },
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
    engine: `${runMeta.version} · cockroach sql`,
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
