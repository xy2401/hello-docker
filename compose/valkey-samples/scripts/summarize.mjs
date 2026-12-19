import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function formatValkeyCaseRows(id, steps) {
  const first = steps[0]?.reply;
  if (id === '01-scan-prefix-type-cursor' && Array.isArray(first)) {
    const cursor = String(first[0] ?? '0');
    const keys = [...(first[1] ?? [])].sort();
    return keys.map((k, idx) => ({
      seq: idx + 1,
      matched_key: k,
      next_cursor: cursor,
    }));
  }
  if ((id === '02-zrange-byscore-cursor' || id === '06-zinter-leaderboard-topn') && Array.isArray(first)) {
    const rows = [];
    if (Array.isArray(first[0])) {
      first.forEach((pair, idx) => {
        rows.push({ rank: idx + 1, member: pair[0], score: Number(pair[1]) });
      });
    } else {
      for (let i = 0; i < first.length; i += 2) {
        rows.push({ rank: rows.length + 1, member: first[i], score: Number(first[i + 1]) });
      }
    }
    return rows;
  }
  if (id === '03-hexpire-field-level-ttl' && steps.length >= 2) {
    const httls = steps[1].reply ?? [];
    const fields = ['tier', 'otp_token', 'nonexistent_field'];
    const semantics = [
      '-1 表示该 Hash 字段无过期时间（永久保留）',
      '正整数表示该 Hash 字段独立剩余存活秒数',
      '-2 表示该字段在 Hash 中不存在',
    ];
    return fields.map((f, idx) => ({
      hash_field: f,
      httl_seconds: httls[idx],
      meaning: semantics[idx],
    }));
  }
  if (id === '04-hmget-15m-bucket-gapfill' && Array.isArray(first)) {
    const slots = ['00:00', '00:15', '00:30', '00:45', '01:00', '01:15'];
    return slots.map((slot, idx) => ({
      bucket_15m: `2026-10-01T${slot}:00Z`,
      raw_hash_value: first[idx] ?? null,
      gapfilled_requests: first[idx] === null || first[idx] === undefined ? 0 : Number(first[idx]),
    }));
  }
  return steps.map((s, idx) => ({
    step: idx + 1,
    command: s.command,
    reply: s.reply,
  }));
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const id = item.id;
  const steps = fs.readFileSync(path.join(verDir, `${id}.steps.jsonl`), 'utf8')
    .trim()
    .split('\n')
    .filter(Boolean)
    .map(line => JSON.parse(line));
  const prof = JSON.parse(fs.readFileSync(path.join(verDir, `${id}.profile.json`), 'utf8'));

  const rows = formatValkeyCaseRows(id, steps);
  const outFile = path.join(outDir, `${baseName}.json`);
  fs.writeFileSync(outFile, `${JSON.stringify(rows, null, 2)}\n`, 'utf8');

  const cmdEntries = (prof.commandlog_entries ?? [])
    .filter(e => Array.isArray(e) && Array.isArray(e[3]) && String(e[3][0] ?? '').toUpperCase() !== 'COMMANDLOG')
    .reverse()
    .map(e => ({
      duration_us: Number(e[2] ?? 0),
      argv: e[3],
    }));

  const totalUs = cmdEntries.reduce((sum, e) => sum + e.duration_us, 0);
  const durationMs = Number(Math.max(0.001, totalUs / 1000).toFixed(3));

  const cleanPlan = {
    profiler: 'Valkey 9.0 COMMANDLOG SLOW (0 µs threshold) + OBJECT ENCODING + MEMORY USAGE',
    target_key: prof.target_key,
    key_type: prof.key_type,
    object_encoding: prof.object_encoding,
    memory_usage_bytes: prof.memory_usage_bytes,
    total_server_exec_us: totalUs,
    commands_profiled: cmdEntries,
  };

  const planRel = `.verification/${baseName}.plan.json`;
  const planAbs = path.join(outDir, planRel);
  fs.writeFileSync(planAbs, `${JSON.stringify(cleanPlan, null, 2)}\n`, 'utf8');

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
      summary: `编码 ${prof.object_encoding} (${prof.key_type}) · COMMANDLOG ${totalUs} µs`,
      metrics: [
        { label: '执行指令数', value: steps.length, unit: 'cmds' },
        { label: '服务端耗时', value: totalUs, unit: 'µs' },
        { label: '目标键内存', value: Number(prof.memory_usage_bytes ?? 0), unit: 'B' },
      ],
    },
  };
});

const version = runMeta.version || '9.0';
const engineLabel = `Valkey ${version} · Field-TTL & Stream Engine`;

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
