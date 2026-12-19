-- 单分区内沿聚簇键前缀 bucket_15m 执行免 Shuffle GROUP BY 统计
SELECT region, bucket_15m, count(*) AS sample_rows, sum(req_count) AS total_requests, max(p99_ms) AS peak_p99_ms
FROM shop_lab.metrics_by_region_bucket
WHERE region = 'cn-east'
GROUP BY bucket_15m;
