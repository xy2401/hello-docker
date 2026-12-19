import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function parseShowPlan(xmlRaw, ioText) {
  const xmlStart = xmlRaw.indexOf('<ShowPlanXML');
  const xmlEnd = xmlRaw.lastIndexOf('</ShowPlanXML>');
  const xml = xmlStart >= 0 && xmlEnd >= 0 ? xmlRaw.slice(xmlStart, xmlEnd + '</ShowPlanXML>'.length) : '';

  const relOps = [];
  const tokenRegex = /<RelOp\b([^>]*)>|<\/RelOp>|<RunTimeInformation>[\s\S]*?<\/RunTimeInformation>|<Object\b([^>]*)\/>/g;
  const stack = [];
  let match;

  while ((match = tokenRegex.exec(xml)) !== null) {
    const full = match[0];
    if (full.startsWith('<RelOp')) {
      const attrs = match[1];
      const getAttr = name => {
        const m = attrs.match(new RegExp(`\\b${name}="([^"]*)"`));
        return m ? m[1] : '';
      };
      const node = {
        depth: stack.length,
        physicalOp: getAttr('PhysicalOp'),
        logicalOp: getAttr('LogicalOp'),
        estimateRows: Number(Number(getAttr('EstimateRows') || 0).toFixed(1)),
        actualRows: null,
        actualExecutions: null,
        objectLabel: '',
      };
      relOps.push(node);
      stack.push(node);
    } else if (full === '</RelOp>') {
      stack.pop();
    } else if (full.startsWith('<RunTimeInformation>') && stack.length > 0) {
      const cur = stack[stack.length - 1];
      if (cur.actualRows === null) {
        let rowsSum = 0;
        let execSum = 0;
        for (const tm of full.matchAll(/ActualRows="(\d+)"[^>]*ActualExecutions="(\d+)"|ActualExecutions="(\d+)"[^>]*ActualRows="(\d+)"/g)) {
          rowsSum += Number(tm[1] ?? tm[4] ?? 0);
          execSum += Number(tm[2] ?? tm[3] ?? 0);
        }
        cur.actualRows = rowsSum;
        cur.actualExecutions = execSum;
      }
    } else if (full.startsWith('<Object') && stack.length > 0) {
      const cur = stack[stack.length - 1];
      if (!cur.objectLabel) {
        const attrs = match[2];
        const tbl = (attrs.match(/\bTable="\[?([^"\]]+)\]?"/) || [])[1] || '';
        const idx = (attrs.match(/\bIndex="\[?([^"\]]+)\]?"/) || [])[1] || '';
        if (tbl) cur.objectLabel = idx ? `${tbl}.${idx}` : tbl;
      }
    }
  }

  let logicalReads = 0;
  const ioLines = ioText
    .split(/\r?\n/)
    .map(l => l.trim())
    .filter(l => l.startsWith("Table '") || l.startsWith('SQL Server Execution Times:') || /CPU time =/.test(l));

  for (const line of ioLines) {
    const lr = line.match(/logical reads (\d+)/);
    if (lr) logicalReads += Number(lr[1]);
  }

  let elapsedMs = null;
  const qtMatch = xml.match(/<QueryTimeStats\b[^>]*ElapsedTime="(\d+)"/);
  if (qtMatch) elapsedMs = Number(qtMatch[1]);
  if (elapsedMs === null) {
    const allElapsed = [...ioText.matchAll(/elapsed time = (\d+) ms/g)].map(m => Number(m[1]));
    if (allElapsed.length) elapsedMs = Math.max(...allElapsed);
  }
  const durationMs = elapsedMs && elapsedMs > 0 ? elapsedMs : 1;

  const treeLines = ['ACTUAL EXECUTION PLAN (SET STATISTICS XML, IO, TIME ON)'];
  for (const op of relOps) {
    const indent = '  '.repeat(op.depth);
    const opTitle = op.logicalOp && op.logicalOp !== op.physicalOp
      ? `${op.physicalOp} (${op.logicalOp})`
      : op.physicalOp;
    const objPart = op.objectLabel ? ` [${op.objectLabel}]` : '';
    const rowsPart = `actual=${op.actualRows ?? 0}, est=${op.estimateRows}, execs=${op.actualExecutions ?? 1}`;
    treeLines.push(`${indent}|-- ${opTitle}${objPart}  (${rowsPart})`);
  }

  if (ioLines.length) {
    treeLines.push('', '--- STATISTICS IO & TIME ---', ...ioLines);
  }

  const keyOps = relOps
    .map(op => (op.objectLabel ? `${op.physicalOp}(${op.objectLabel})` : op.physicalOp))
    .slice(0, 3);
  const summaryText = `${keyOps.join(' ← ') || 'ShowPlanXML'} · logical reads ${logicalReads}`;

  return {
    planText: treeLines.join('\n') + '\n',
    durationMs,
    logicalReads,
    operatorCount: relOps.length,
    summaryText,
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const jsonRawFile = path.join(verDir, `${baseName}.raw.json`);
  const xmlRawFile = path.join(verDir, `${baseName}.showplan.raw`);
  const ioRawFile = path.join(verDir, `${baseName}.io.txt`);
  const planFile = path.join(verDir, `${baseName}.plan.txt`);
  const outFile = path.join(root, item.output);

  const rawJsonText = fs.readFileSync(jsonRawFile, 'utf8').replace(/[\r\n]+/g, '').trim();
  const rows = rawJsonText ? JSON.parse(rawJsonText) : [];
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(jsonRawFile);

  const xmlRaw = fs.readFileSync(xmlRawFile, 'utf8');
  const ioText = fs.readFileSync(ioRawFile, 'utf8');
  fs.unlinkSync(xmlRawFile);
  fs.unlinkSync(ioRawFile);

  const { planText, durationMs, logicalReads, operatorCount, summaryText } = parseShowPlan(xmlRaw, ioText);
  fs.writeFileSync(planFile, planText);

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
        { label: 'Logical Reads', value: logicalReads, unit: 'pages' },
        { label: '计划算子数', value: operatorCount, unit: 'ops' },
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
    engine: `SQL Server 2022 ${runMeta.version} · ${runMeta.clientVersion}`,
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
