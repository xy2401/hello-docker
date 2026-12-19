-- LWT 条件幂等插入：重复幂等键返回 [applied] = False 与既有已支付记录快照
INSERT INTO shop_lab.payment_idempotency (idempotency_key, order_id, status, amount)
VALUES ('IDEM-EVT-9001', 'ORD-9999-DUP', 'RETRY_BLOCKED', 999)
IF NOT EXISTS;
