-- Paxos 轻量级事务 (LWT)：对已存在幂等单重复提交返回 [applied] = False 与既有记录快照
INSERT INTO shop_lab.payment_idempotency (idempotency_key, order_id, status, amount)
VALUES ('IDEM-EVT-9001', 'ORD-9999-DUP', 'RETRY_BLOCKED', 999)
IF NOT EXISTS;
