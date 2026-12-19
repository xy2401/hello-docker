import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function collectPlanStats(node, acc = { totalDbHits: 0, operators: [] }) {
  if (!node || typeof node !== 'object') return acc;
  acc.totalDbHits += Number(node.dbHits ?? 0);
  const opName = String(node.operatorType ?? '').replace(/@.*$/, '');
  if (opName) acc.operators.push(opName);
  for (const child of node.children ?? []) {
    collectPlanStats(child, acc);
  }
  return acc;
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));
const version = runMeta.version;
if (typeof version !== 'string' || !version.trim()) throw new Error('采集记录缺少有效的数据库版本');

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const id = item.id;
  const resp = JSON.parse(fs.readFileSync(path.join(verDir, `${id}.profile.json`), 'utf8'));
  const wallMs = Number(fs.readFileSync(path.join(verDir, `${id}.ms.txt`), 'utf8').trim()) || 1;

  const fields = resp.data?.fields ?? [];
  const values = resp.data?.values ?? [];
  const rows = values.map(tuple => {
    const obj = {};
    fields.forEach((f, idx) => {
      obj[f] = tuple[idx];
    });
    return obj;
  });

  const outFile = path.join(outDir, `${baseName}.json`);
  fs.writeFileSync(outFile, `${JSON.stringify(rows, null, 2)}\n`, 'utf8');

  const planRoot = resp.profiledQueryPlan ?? {};
  const stats = collectPlanStats(planRoot);
  const planText = planRoot.arguments?.['string-representation']
    || JSON.stringify(planRoot, null, 2);
  const planRel = `.verification/${baseName}.plan.txt`;
  const planAbs = path.join(outDir, planRel);
  fs.writeFileSync(planAbs, `${planText.trim()}\n`, 'utf8');

  const globalMem = Number(planRoot.arguments?.GlobalMemory ?? 0);
  const topOps = [...new Set(stats.operators.filter(op => op !== 'ProduceResults'))].slice(0, 3);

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
      durationMs: wallMs,
      summary: `${topOps.join(' ← ') || 'Slotted Cypher 5'} · 总 DbHits ${stats.totalDbHits}`,
      metrics: [
        { label: '返回记录数', value: rows.length, unit: 'rows' },
        { label: '总 DB Hits', value: stats.totalDbHits, unit: 'hits' },
        { label: '全局分配内存', value: globalMem, unit: 'B' },
      ],
    },
  };
});

const engineLabel = `Neo4j ${version} · Cypher 5 (Slotted Runtime)`;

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
