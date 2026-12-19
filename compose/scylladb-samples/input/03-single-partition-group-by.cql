-- 单分区内沿聚簇键前缀 bucket_15m 执行单 Shard 零跨核 GROUP BY 聚合
SELECT region, bucket_15m, count(*) AS sample_rows, sum(req_count) AS total_requests, max(p99_ms) AS peak_p99_ms
FROM shop_lab.metrics_by_region_bucket
WHERE region = 'cn-east'
GROUP BY bucket_15m;
