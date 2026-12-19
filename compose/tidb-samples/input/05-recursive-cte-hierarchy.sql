-- 递归 CTE 锚点 CAST 扩宽与 LOCATE 防环遍历
WITH RECURSIVE walk AS (
  SELECT
    1 AS node_id,
    CAST('分布式网关层' AS CHAR(64)) AS node_name,
    1 AS depth,
    CAST('/1/' AS CHAR(256)) AS visited_path
  UNION ALL
  SELECT
    e.child_id,
    e.child_name,
    w.depth + 1,
    CONCAT(w.visited_path, e.child_id, '/')
  FROM category_edges AS e
  INNER JOIN walk AS w ON e.parent_id = w.node_id
  WHERE w.depth < 10
    AND LOCATE(CONCAT('/', e.child_id, '/'), w.visited_path) = 0
)
SELECT node_id, node_name, depth, visited_path
FROM walk
ORDER BY depth, node_id;
