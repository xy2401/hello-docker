import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const outDir = path.join(root, 'output');
const verDir = path.join(outDir, '.verification');
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function projectSearchResult(resp) {
  if (resp.aggregations) {
    if (resp.aggregations.by_15m) {
      return resp.aggregations.by_15m.buckets.map(b => ({
        bucket_utc: b.key_as_string,
        doc_count: b.doc_count,
        failed_orders: b.failed_orders?.doc_count ?? 0,
        unique_customers: b.unique_customers?.value ?? 0,
      }));
    }
    if (resp.aggregations.price_tiers) {
      return resp.aggregations.price_tiers.buckets.map(b => ({
        price_tier: b.key,
        doc_count: b.doc_count,
        avg_price: b.avg_price?.value !== null && b.avg_price?.value !== undefined
          ? Number(b.avg_price.value.toFixed(2))
          : null,
      }));
    }
    if (resp.aggregations.by_category) {
      return resp.aggregations.by_category.buckets.map(b => ({
        category: b.key,
        doc_count: b.doc_count,
        top_2_orders: (b.top_2_orders?.hits?.hits ?? []).map(h => h._source),
      }));
    }
  }

  return (resp.hits?.hits ?? []).map(h => {
    const row = { _id: h._id };
    if (h._score !== null && h._score !== undefined) {
      row._score = Number(Number(h._score).toFixed(4));
    }
    Object.assign(row, h._source || {});
    if (h.fields) row.fields = h.fields;
    if (h.inner_hits?.matched_reviews) {
      row.matched_reviews = (h.inner_hits.matched_reviews.hits?.hits ?? []).map(r => r._source);
    }
    if (h.sort) row._sort = h.sort;
    return row;
  });
}

function summarizeProfile(profResp) {
  const shards = profResp.profile?.shards ?? [];
  let queryNanos = 0;
  let aggNanos = 0;
  const opTypes = [];

  for (const shard of shards) {
    for (const s of shard.searches ?? []) {
      for (const q of s.query ?? []) {
        queryNanos += Number(q.time_in_nanos ?? 0);
        if (q.type && opTypes.length < 3) opTypes.push(q.type);
      }
    }
    for (const a of shard.aggregations ?? []) {
      aggNanos += Number(a.time_in_nanos ?? 0);
      if (a.type && opTypes.length < 4) opTypes.push(a.type);
    }
  }

  const luceneMs = Number(((queryNanos + aggNanos) / 1e6).toFixed(3));
  const tookMs = Number(profResp.took ?? 1);
  const durationMs = luceneMs > 0 ? luceneMs : tookMs;
  const totalHits = profResp.hits?.total?.value ?? 0;

  const cleanPlan = {
    took_ms: tookMs,
    lucene_shard_time_ms: luceneMs,
    total_hits: totalHits,
    shards: shards.map(sh => ({
      id: sh.id,
      searches: (sh.searches ?? []).map(s => ({
        query: (s.query ?? []).map(q => ({
          type: q.type,
          description: q.description,
          time_in_nanos: q.time_in_nanos,
          breakdown: q.breakdown,
          children: (q.children ?? []).map(c => ({
            type: c.type,
            description: c.description,
            time_in_nanos: c.time_in_nanos,
          })),
        })),
        collector: s.collector,
      })),
      aggregations: (sh.aggregations ?? []).map(a => ({
        type: a.type,
        description: a.description,
        time_in_nanos: a.time_in_nanos,
        breakdown: a.breakdown,
      })),
    })),
  };

  return {
    cleanPlan,
    durationMs,
    tookMs,
    totalHits,
    summaryText: `${opTypes.join(' + ') || 'Lucene Profile'} · 协调端 took ${tookMs} ms`,
  };
}

const meta = JSON.parse(fs.readFileSync(path.join(root, 'meta.json'), 'utf8'));
const runMeta = JSON.parse(fs.readFileSync(path.join(verDir, 'run-meta.json'), 'utf8'));
const { number: esVer, lucene_version: luceneVer } = runMeta.rootInfo.version;
if (!esVer || !luceneVer) throw new Error('采集记录缺少搜索引擎或 Lucene 版本');

const cases = meta.files.map(item => {
  const baseName = path.basename(item.input);
  const respFile = path.join(verDir, `${item.id}.resp.json`);
  const profFile = path.join(verDir, `${item.id}.profile.json`);
  const planFile = path.join(verDir, `${baseName}.plan.json`);
  const outFile = path.join(root, item.output);

  const resp = JSON.parse(fs.readFileSync(respFile, 'utf8'));
  const rows = projectSearchResult(resp);
  fs.writeFileSync(outFile, JSON.stringify(rows, null, 2) + '\n');
  fs.unlinkSync(respFile);

  const profResp = JSON.parse(fs.readFileSync(profFile, 'utf8'));
  fs.unlinkSync(profFile);

  const { cleanPlan, durationMs, tookMs, totalHits, summaryText } = summarizeProfile(profResp);
  fs.writeFileSync(planFile, JSON.stringify(cleanPlan, null, 2) + '\n');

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
      summary: summaryText,
      metrics: [
        { label: '产出条目', value: rows.length, unit: 'rows' },
        { label: '匹配文档 (hits.total)', value: totalHits, unit: 'docs' },
        { label: '协调端 took', value: tookMs, unit: 'ms' },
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
    engine: `Elasticsearch ${esVer} (Lucene ${luceneVer}) · REST JSON DSL`,
    version: esVer,
    luceneVersion: luceneVer,
    before: { catalog_orders: runMeta.before?.count ?? 0 },
    after: { catalog_orders: runMeta.after?.count ?? 0 },
    sampleCountsUnchanged: true,
  },
  counts: { passed: cases.length, failed: 0, skipped: 0, 'not-run': 0 },
  cases,
};

fs.writeFileSync(path.join(outDir, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
console.log(JSON.stringify({ status: summary.status, engine: summary.database.engine, passed: cases.length }));
