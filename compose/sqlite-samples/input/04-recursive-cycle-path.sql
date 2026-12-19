-- 递归 CTE 手动维护路径串并用 instr() 阻断 4 -> 2 有向图环路
WITH RECURSIVE walk(node_id, node_name, depth, visited_path) AS (
  SELECT 1, '网关入口', 1, '/1/'
  UNION ALL
  SELECT
    e.child_id,
    e.child_name,
    w.depth + 1,
    w.visited_path || e.child_id || '/'
  FROM category_edges AS e
  INNER JOIN walk AS w ON e.parent_id = w.node_id
  WHERE w.depth < 10
    AND instr(w.visited_path, '/' || e.child_id || '/') = 0
)
SELECT node_id, node_name, depth, visited_path
FROM walk
ORDER BY depth, node_id;
