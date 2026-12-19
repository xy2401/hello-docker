-- 递归 CTE 用 INT8[] 数组记录访问路径并阻断 4 -> 2 有向图环路
WITH RECURSIVE walk (node_id, node_name, depth, visited, path_str) AS (
  SELECT
    1::INT8,
    'Multi-Region 路由层'::STRING,
    1::INT8,
    ARRAY[1::INT8],
    '/1/'::STRING
  UNION ALL
  SELECT
    e.child_id,
    e.child_name,
    w.depth + 1,
    array_append(w.visited, e.child_id),
    w.path_str || e.child_id::STRING || '/'
  FROM category_edges AS e
  INNER JOIN walk AS w ON e.parent_id = w.node_id
  WHERE w.depth < 10
    AND NOT (e.child_id = ANY(w.visited))
)
SELECT node_id, node_name, depth, path_str
FROM walk
ORDER BY depth, node_id;
