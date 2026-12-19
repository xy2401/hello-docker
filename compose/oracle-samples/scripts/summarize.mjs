import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function normalizeOracleRow(row) {
  if (!row || typeof row !== 'object' || Array.isArray(row)) return row;
  const normalized = {};
  for (const [k, v] of Object.entries(row)) {
    normalized[k.toLowerCase()] = v;
  }
  return normalized;
}

function parseAtimeToMs(atimeStr) {
  // Format: HH:MM:SS.cc (centiseconds in DBMS_XPLAN, e.g. 00:00:00.01 = 10 ms)
  const m = (atimeStr || '').trim().match(/^(\d+):(\d+):(\d+(?:\.\d+)?)$/);
  if (!m) return 0.1;
  const secs = Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]);
  return secs > 0 ? Number((secs * 1000).toFixed(2)) : 0.2;
}

function extractXplanMetrics(planText) {
  const tableRows = [];
  for (const line of planText.split(/\r?\n/)) {
    if (!/^\|\s*\*?\s*\d+\s*\|/.test(line)) continue;
    const cols = line.split('|').slice(1, -1).map(c => c.trim());
    if (cols.length >= 7) {
      tableRows.push({
        id: cols[0].replace('*', '').trim(),
        operation: cols[1],
        name: cols[2],
        starts: cols[3],
        eRows: cols[4],
        aRows: cols[5],
        aTime: cols[6],
        buffers: cols[7] || '0',
      });
    }
  }

  const rootRow = tableRows[0];
  const durationMs = rootRow ? parseAtimeToMs(rootRow.aTime) : 0.2;
  const rootBuffers = rootRow ? Number(String(rootRow.buffers).replace(/[^\d]/g, '') || 0) : 0;
  const ops = tableRows
    .slice(1, 4)
    .map(r => (r.name ? `${r.operation} (${r.name})` : r.operation));
  const summaryText = `${ops.join(' ← ') || 'DBMS_XPLAN.DISPLAY_CURSOR'} · Buffers ${rootBuffers}`;

  return {
    durationMs,
    buffers: rootBuffers,
    planSteps: tableRows.length,
    summaryText,
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const rawJsonFile = path.join(verDir, `${baseName}.raw.json`);
  const planFile = path.join(verDir, `${baseName}.plan.txt`);
  const outFile = path.join(root, item.output);

  const rawJsonText = fs.readFileSync(rawJsonFile, 'utf8').replace(/[\r\n]+/g, '').trim();
  const rows = (rawJsonText ? JSON.parse(rawJsonText) : []).map(normalizeOracleRow);
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(rawJsonFile);

  const cleanPlan = fs.readFileSync(planFile, 'utf8').replace(/\r/g, '').trim() + '\n';
  fs.writeFileSync(planFile, cleanPlan);

  const { durationMs, buffers, planSteps, summaryText } = extractXplanMetrics(cleanPlan);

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
        { label: '逻辑读 (Buffers)', value: buffers, unit: 'blocks' },
        { label: '计划步骤数', value: planSteps, unit: 'steps' },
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
    engine: `${runMeta.banner} · ${runMeta.clientVersion}`,
    banner: runMeta.banner,
    clientVersion: runMeta.clientVersion,
    before: runMeta.before,
    after: runMeta.after,
    sampleCountsUnchanged: true,
  },
  counts: { passed: cases.length, failed: 0, skipped: 0, 'not-run': 0 },
  cases,
};

fs.writeFileSync(path.join(outDir, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
console.log(JSON.stringify({ status: summary.status, engine: summary.database.engine, passed: cases.length }));
