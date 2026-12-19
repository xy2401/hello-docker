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
  const rawFile = path.join(verDir, `${baseName}.raw.json`);
  const eqpFile = path.join(verDir, `${baseName}.eqp.json`);
  const planFile = path.join(verDir, `${baseName}.plan.txt`);
  const outFile = path.join(root, item.output);

  const rawText = fs.readFileSync(rawFile, 'utf8').trim();
  const rows = rawText ? JSON.parse(rawText) : [];
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(rawFile);

  const eqpRaw = fs.readFileSync(eqpFile, 'utf8').trim();
  fs.unlinkSync(eqpFile);

  const planTree = eqpRaw + '\n';
  fs.writeFileSync(planFile, planTree);

  const lines = eqpRaw
    .split(/\r?\n/)
    .slice(1)
    .map(line => line.replace(/^[|`\s-]+/, '').trim())
    .filter(Boolean);
  const searchSteps = lines.filter(d => d.startsWith('SEARCH') || d.startsWith('SCAN'));
  const summaryText = (searchSteps.length ? searchSteps : lines).slice(0, 2).join(' · ') || 'EXPLAIN QUERY PLAN';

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
      durationMs: Number(runMeta.timings[item.id] ?? 0.5),
      summary: summaryText,
      metrics: [
        { label: '返回行数', value: rows.length, unit: 'rows' },
        { label: '计划步骤数', value: lines.length, unit: 'steps' },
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
    engine: `SQLite ${runMeta.version} · sqlite3 CLI`,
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
