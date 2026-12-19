-- PostgreSQL 14+ 原生 CYCLE 子句自动检测并阻断分类树中的脏数据环路
WITH RECURSIVE category_tree (id, parent_id, name, depth) AS (
  SELECT id, parent_id, name, 1
  FROM categories
  WHERE parent_id IS NULL
  UNION ALL
  SELECT c.id, c.parent_id, c.name, t.depth + 1
  FROM categories AS c
  INNER JOIN category_tree AS t ON c.parent_id = t.id
  WHERE t.depth < 10
) CYCLE id SET is_cycle USING traversal_path
SELECT
  id,
  parent_id,
  name,
  depth,
  is_cycle,
  traversal_path::text AS visited_chain
FROM category_tree
ORDER BY depth, id;
