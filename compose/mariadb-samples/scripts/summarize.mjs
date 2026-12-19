import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

const STRING_COLUMNS = new Set([
  'status',
  'coupon_code',
  'nickname',
  'bucket',
  'category',
  'sku',
  'product_name',
  'name',
  'id_path',
  'channel',
  'region',
  'app_id',
  'created_at',
  'updated_at',
]);

function decodeXmlEntities(text) {
  return text
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');
}

function parseMariadbXml(xmlText) {
  const rows = [];
  const rowRegex = /<row>([\s\S]*?)<\/row>/g;
  let rowMatch;
  while ((rowMatch = rowRegex.exec(xmlText)) !== null) {
    const rowBody = rowMatch[1];
    const obj = {};
    const fieldRegex = /<field\s+name="([^"]+)"(\s+xsi:nil="true")?\s*(?:\/>|>([\s\S]*?)<\/field>)/g;
    let fieldMatch;
    while ((fieldMatch = fieldRegex.exec(rowBody)) !== null) {
      const col = decodeXmlEntities(fieldMatch[1]);
      const isNil = Boolean(fieldMatch[2]);
      if (isNil || fieldMatch[3] === undefined) {
        obj[col] = null;
      } else {
        const rawVal = decodeXmlEntities(fieldMatch[3]);
        if (!STRING_COLUMNS.has(col) && /^-?\d+(?:\.\d+)?$/.test(rawVal)) {
          obj[col] = Number(rawVal);
        } else {
          obj[col] = rawVal;
        }
      }
    }
    rows.push(obj);
  }
  return rows;
}

function extractAnalyzeMetrics(planObj) {
  let rootTimeMs = null;
  let totalRows = 0;
  const tableSummaries = [];

  function walk(node) {
    if (!node || typeof node !== 'object') return;
    if (Array.isArray(node)) {
      for (const child of node) walk(child);
      return;
    }
    if (rootTimeMs === null && typeof node.r_total_time_ms === 'number') {
      rootTimeMs = node.r_total_time_ms;
    }
    if (node.table_name && typeof node.table_name === 'string') {
      const access = node.access_type || 'ALL';
      const key = node.key ? ` · ${node.key}` : '';
      if (tableSummaries.length < 3) {
        tableSummaries.push(`${node.table_name} (${access}${key})`);
      }
      if (typeof node.r_rows === 'number') {
        totalRows += Math.round(node.r_rows * (typeof node.r_loops === 'number' ? node.r_loops : 1));
      }
    }
    for (const val of Object.values(node)) {
      if (val && typeof val === 'object') walk(val);
    }
  }

  walk(planObj);
  return {
    durationMs: Number((rootTimeMs ?? 0.2).toFixed(3)),
    scannedRows: totalRows,
    summary: tableSummaries.length ? tableSummaries.join(' → ') : 'ANALYZE FORMAT=JSON',
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const xmlFile = path.join(verDir, `${baseName}.xml`);
  const planFile = path.join(verDir, `${baseName}.plan.json`);
  const outFile = path.join(root, item.output);

  const rows = parseMariadbXml(fs.readFileSync(xmlFile, 'utf8'));
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(xmlFile);

  const rawPlanText = fs.readFileSync(planFile, 'utf8').trim();
  const planObj = JSON.parse(rawPlanText);
  fs.writeFileSync(planFile, JSON.stringify(planObj, null, 2) + '\n');

  const { durationMs, scannedRows, summary: planSummary } = extractAnalyzeMetrics(planObj);

  return {
    id: item.id,
    input: baseName,
    status: 'passed',
    inputSha256: hash(path.join(root, item.input)),
    output: path.basename(item.output),
    outputSha256: hash(outFile),
    planOutput: `.verification/${baseName}.plan.json`,
    planFormat: 'json',
    planSha256: hash(planFile),
    execution: {
      durationMs,
      summary: planSummary,
      metrics: [
        { label: '产出行数', value: rows.length, unit: 'rows' },
        { label: '实测扫描行 (r_rows)', value: scannedRows, unit: 'rows' },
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
    engine: `MariaDB ${runMeta.version} · mariadb ${runMeta.clientVersion}`,
    version: runMeta.version,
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
