-- arrayExists 高阶函数约束平行数组的同一索引位置同时满足 grade = 'A' 且 score <= 8
SELECT
  store_id,
  store_name,
  city,
  grades_grade,
  grades_score
FROM store_inspections
WHERE arrayExists((g, s) -> g = 'A' AND s <= 8, grades_grade, grades_score)
ORDER BY store_id ASC;
