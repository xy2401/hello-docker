-- FTS5 trigram 中文子串全文检索、BM25 相关性排序与上下文高亮
SELECT
  rowid AS doc_id,
  title,
  highlight(kb_docs, 1, '【', '】') AS matched_snippet,
  ROUND(bm25(kb_docs), 4) AS bm25_score
FROM kb_docs
WHERE kb_docs MATCH '分布式事务'
ORDER BY bm25(kb_docs) ASC;
