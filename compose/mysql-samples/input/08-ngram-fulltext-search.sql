-- 命中 InnoDB WITH PARSER ngram 中文全文索引并按相关性得分降序返回
SELECT
  id,
  title,
  ROUND(MATCH(title, summary) AGAINST('分布式事务与隔离级别' IN NATURAL LANGUAGE MODE), 4) AS relevance_score
FROM kb_articles
WHERE MATCH(title, summary) AGAINST('+分布式 +事务' IN BOOLEAN MODE)
ORDER BY relevance_score DESC, id ASC;
