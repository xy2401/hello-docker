-- ASOF LEFT JOIN 将每笔交易自动对齐到成交时刻之前最新的一档行情报价
SELECT
  t.trade_id,
  t.symbol,
  strftime(t.trade_ts, '%H:%M:%S') AS trade_time,
  t.trade_price,
  strftime(q.quote_ts, '%H:%M:%S') AS matched_quote_time,
  q.bid_price,
  ROUND(t.trade_price - q.bid_price, 2) AS spread_vs_bid
FROM trades AS t
ASOF LEFT JOIN quotes AS q
  ON t.symbol = q.symbol
 AND t.trade_ts >= q.quote_ts
ORDER BY t.trade_id;
