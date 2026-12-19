-- 递归 CTE 锚点显式 CAST 扩宽路径字符串容量（防止截断报错）并用 LOCATE 防环
WITH RECURSIVE tree AS (
  SELECT
    id,
    parent_id,
    name,
    1 AS depth,
    CAST(CONCAT('/', id, '/') AS CHAR(256)) AS id_path
  FROM categories
  WHERE parent_id IS NULL
  UNION ALL
  SELECT
    c.id,
    c.parent_id,
    c.name,
    t.depth + 1,
    CONCAT(t.id_path, c.id, '/')
  FROM categories AS c
  INNER JOIN tree AS t ON c.parent_id = t.id
  WHERE t.depth < 10
    AND LOCATE(CONCAT('/', c.id, '/'), t.id_path) = 0
)
SELECT id, parent_id, name, depth, id_path
FROM tree
ORDER BY depth, id;
