-- T-SQL 递归 CTE（禁止写 RECURSIVE 关键字）配合路径防环与 MAXRECURSION 50
WITH walk (node_id, node_name, depth, visited_path) AS (
  SELECT
    1,
    CAST(N'核心交易网关' AS NVARCHAR(64)),
    1,
    CAST('/1/' AS VARCHAR(256))
  UNION ALL
  SELECT
    e.child_id,
    e.child_name,
    w.depth + 1,
    CAST(w.visited_path + CAST(e.child_id AS VARCHAR(12)) + '/' AS VARCHAR(256))
  FROM dbo.category_edges AS e
  INNER JOIN walk AS w ON e.parent_id = w.node_id
  WHERE w.depth < 10
    AND CHARINDEX('/' + CAST(e.child_id AS VARCHAR(12)) + '/', w.visited_path) = 0
)
SELECT node_id, node_name, depth, visited_path
FROM walk
ORDER BY depth, node_id
OPTION (MAXRECURSION 50);
