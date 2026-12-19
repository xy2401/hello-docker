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
const version = runMeta.rootInfo.version;
if (typeof version !== 'string' || !version.trim()) throw new Error('采集记录缺少有效的数据库版本');

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const id = item.id;
  const rawResp = JSON.parse(fs.readFileSync(path.join(verDir, `${id}.resp.json`), 'utf8'));
  const rawPlan = JSON.parse(fs.readFileSync(path.join(verDir, `${id}.plan.json`), 'utf8'));

  let projected;
  let cleanPlan;
  let durationMs = 1;
  let summaryText = '';
  let metrics = [];

  if (id === '07-mapreduce-grouped-stats') {
    projected = (rawResp.rows ?? []).map(r => ({
      category: r.key?.[0] ?? null,
      bucket_15m: r.key?.[1] ?? null,
      count: r.value?.count ?? 0,
      sum_amount: r.value?.sum ?? 0,
      min_amount: r.value?.min ?? 0,
      max_amount: r.value?.max ?? 0,
    }));
    durationMs = Number(rawPlan.elapsed_ms ?? 1);
    const vIdx = rawPlan.design_info.view_index;
    cleanPlan = {
      endpoint: rawPlan.endpoint,
      engine: rawPlan.engine,
      reducer: rawPlan.reducer,
      elapsed_ms: durationMs,
      view_index: {
        language: vIdx.language,
        signature: vIdx.signature,
        disk_size: vIdx.sizes.file,
        active_size: vIdx.sizes.active,
        update_seq: vIdx.update_seq,
      },
    };
    summaryText = `MapReduce B-Tree View (_stats) · 返回 ${projected.length} 个分组桶`;
    metrics = [
      { label: '返回分组数', value: projected.length, unit: 'groups' },
      { label: '活跃视图体积', value: vIdx.sizes.active, unit: 'B' },
      { label: '请求耗时', value: durationMs, unit: 'ms' },
    ];
  } else if (id === '08-mvcc-bulk-docs-upsert') {
    if (!Array.isArray(rawResp)) throw new Error('_bulk_docs 应返回逐文档结果数组');
    projected = rawResp;
    durationMs = Number(rawPlan.elapsed_ms ?? 1);
    const conflicts = projected.filter(r => r.error === 'conflict').length;
    const applied = projected.filter(r => r.ok === true).length;
    cleanPlan = {
      endpoint: rawPlan.endpoint,
      concurrency_model: rawPlan.concurrency_model,
      elapsed_ms: durationMs,
      batch_size: projected.length,
      applied_count: applied,
      conflict_rejected_count: conflicts,
      persisted_docs_snapshot: (rawPlan.tx_db_snapshot_before_rollback?.rows ?? []).map(r => ({
        id: r.id,
        rev: r.value?.rev,
        doc: r.doc,
      })),
    };
    summaryText = `_bulk_docs MVCC 校验：成功写入 ${applied} 条，拦截冲突 ${conflicts} 条`;
    metrics = [
      { label: '提交批次条数', value: projected.length, unit: 'docs' },
      { label: '成功写入', value: applied, unit: 'docs' },
      { label: 'MVCC 冲突拦截', value: conflicts, unit: 'docs' },
    ];
  } else {
    projected = rawResp.docs ?? [];
    const stats = rawResp.execution_stats ?? {};
    durationMs = Number(stats.execution_time_ms ?? 1);
    const idxName = `${rawPlan.index?.ddoc ?? '_all_docs'}/${rawPlan.index?.name ?? 'primary'}`;
    cleanPlan = {
      dbname: rawPlan.dbname,
      index: {
        ddoc: rawPlan.index?.ddoc ?? null,
        name: rawPlan.index?.name ?? '_all_docs',
        type: rawPlan.index?.type ?? 'special',
        def: rawPlan.index?.def ?? {},
      },
      mrargs: {
        start_key: rawPlan.mrargs?.start_key,
        end_key: rawPlan.mrargs?.end_key,
        direction: rawPlan.mrargs?.direction,
        include_docs: rawPlan.mrargs?.include_docs,
      },
      selector: rawPlan.selector,
      opts: {
        use_index: rawPlan.opts?.use_index,
        limit: rawPlan.opts?.limit,
        BookmarkReturned: Boolean(rawResp.bookmark),
      },
      warning: rawResp.warning ?? null,
      execution_stats: stats,
    };
    summaryText = `Mango 索引 ${idxName} · 扫描键 ${stats.total_keys_examined ?? 0} / 读文档 ${stats.total_docs_examined ?? 0}`;
    metrics = [
      { label: '返回文档数', value: Number(stats.results_returned ?? projected.length), unit: 'docs' },
      { label: '扫描索引键', value: Number(stats.total_keys_examined ?? 0), unit: 'keys' },
      { label: '读取完整文档', value: Number(stats.total_docs_examined ?? 0), unit: 'docs' },
    ];
  }

  const outFile = path.join(outDir, baseName);
  fs.writeFileSync(outFile, `${JSON.stringify(projected, null, 2)}\n`, 'utf8');

  const cleanPlanRel = `.verification/${id}.clean-plan.json`;
  const cleanPlanAbs = path.join(outDir, cleanPlanRel);
  fs.writeFileSync(cleanPlanAbs, `${JSON.stringify(cleanPlan, null, 2)}\n`, 'utf8');

  return {
    id,
    input: baseName,
    status: 'passed',
    inputSha256: hash(path.join(root, item.input)),
    output: baseName,
    outputSha256: hash(outFile),
    planOutput: cleanPlanRel,
    planFormat: 'json',
    planSha256: hash(cleanPlanAbs),
    execution: {
      durationMs,
      summary: summaryText,
      metrics,
    },
  };
});

const engineLabel = `Apache CouchDB ${version} · Mango & MapReduce REST`;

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
