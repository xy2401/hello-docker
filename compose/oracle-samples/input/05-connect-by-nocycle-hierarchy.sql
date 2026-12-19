-- CONNECT BY NOCYCLE 层级遍历配合 SYS_CONNECT_BY_PATH 与环路边界检测
SELECT
  child_id AS node_id,
  parent_id,
  child_name AS node_name,
  LEVEL AS depth,
  SYS_CONNECT_BY_PATH(child_name, '/') AS full_path,
  CONNECT_BY_ISCYCLE AS has_cycle
FROM category_edges
START WITH parent_id IS NULL
CONNECT BY NOCYCLE PRIOR child_id = parent_id
ORDER SIBLINGS BY child_id;
