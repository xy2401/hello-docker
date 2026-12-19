-- ReplacingMergeTree 未合并分片下通过 argMax 按最新版本号强一致去重并排除软删除行
SELECT
  doc_id,
  argMax(title, ver) AS latest_title,
  argMax(status, ver) AS latest_status,
  max(ver) AS latest_ver
FROM doc_changelog
WHERE tenant_id = 101
GROUP BY doc_id
HAVING argMax(is_deleted, ver) = 0
ORDER BY doc_id ASC;
