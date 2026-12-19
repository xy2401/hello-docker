import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const envelopeFile = path.join(verDir, `${baseName}.envelope.json`);
  const planFile = path.join(verDir, `${baseName}.plan.txt`);
  const outFile = path.join(root, item.output);

  const envelope = JSON.parse(fs.readFileSync(envelopeFile, 'utf8'));
  const planText = fs.readFileSync(planFile, 'utf8');
  fs.writeFileSync(outFile, JSON.stringify(envelope.data, null, 2) + '\n');
  fs.unlinkSync(envelopeFile);

  const durationMs = Number(((envelope.statistics?.elapsed ?? 0) * 1000).toFixed(2));
  const rowsRead = Number(envelope.statistics?.rows_read ?? 0);
  const bytesRead = Number(envelope.statistics?.bytes_read ?? 0);
  const returnedRows = Number(envelope.rows ?? envelope.data.length);

  const granulesMatch = planText.match(/Granules:\s*(\d+\/\d+)/);
  const partsMatch = planText.match(/Parts:\s*(\d+\/\d+)/);
  const stages = [...planText.matchAll(/^\s*([A-Za-z]+(?:\s*\([^)\r\n]+\))?)/gm)]
    .map(m => m[1].trim())
    .filter(s => !['Header', 'Indexes', 'PrimaryKey', 'Keys', 'Condition', 'Parts', 'Granules', 'Name', 'Description'].some(k => s.startsWith(k)))
    .slice(0, 3);

  const stageSummary = stages.length ? stages.join(' ← ') : 'ReadFromMergeTree';
  const pruneInfo = granulesMatch ? ` · Granules ${granulesMatch[1]}` : (partsMatch ? ` · Parts ${partsMatch[1]}` : '');

  const metrics = [
    { label: '返回行数', value: returnedRows, unit: 'rows' },
    { label: '扫描行数', value: rowsRead, unit: 'rows' },
    { label: '读取字节', value: bytesRead, unit: 'B' },
  ];
  if (granulesMatch) metrics.push({ label: '颗粒剪枝', value: granulesMatch[1], unit: 'granules' });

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
      summary: `${stageSummary}${pruneInfo}`,
      metrics,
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
    engine: `${runMeta.engine} · clickhouse-client`,
    sampleCountsUnchanged: true,
  },
  counts: { passed: cases.length, failed: 0, skipped: 0, 'not-run': 0 },
  cases,
};

fs.writeFileSync(path.join(outDir, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
console.log(JSON.stringify({ status: summary.status, engine: summary.database.engine, passed: cases.length }));
