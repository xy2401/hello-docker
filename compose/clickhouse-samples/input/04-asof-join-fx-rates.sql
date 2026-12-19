-- 大表在左、小汇率表在右：ASOF LEFT JOIN 匹配每笔交易时刻或之前最新的一条汇率
SELECT
  t.trade_id,
  t.currency,
  t.trade_ts,
  t.amount,
  fx.quote_ts,
  fx.rate_to_usd,
  round(t.amount * fx.rate_to_usd, 2) AS usd_notional
FROM trades AS t
ASOF LEFT JOIN fx_rates AS fx
  ON t.currency = fx.currency AND t.trade_ts >= fx.quote_ts
ORDER BY t.trade_id ASC;
