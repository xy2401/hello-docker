-- 读取单元格微秒写入时间戳 WRITETIME(amount) 与非冻结 SET<TEXT> 标签集合
SELECT order_id, created_at, amount, WRITETIME(amount) AS amount_writetime_us, coupon_code, tags
FROM shop_lab.orders_by_tenant
WHERE tenant_id = 'cn-east'
LIMIT 4;
