-- =====================================================================
-- 07_query_optimization.sql : reading EXPLAIN and fixing a slow query
-- Query: daily delivered orders + GMV for one month (a typical
-- dashboard query that filters on status and a date range).
-- =====================================================================
USE biteinsight;

-- ---------- BEFORE: no index on (status, order_ts) ----------
-- EXPLAIN shows type = ALL on orders  -> full table scan of every order
EXPLAIN
SELECT DATE(o.order_ts) AS day, COUNT(*) AS orders, SUM(oi.quantity * oi.unit_price) AS gmv
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'Delivered'
  AND o.order_ts >= '2025-12-01' AND o.order_ts < '2026-01-01'
GROUP BY DATE(o.order_ts);

-- Anti-pattern: wrapping the column in a function stops index use.
--   WHERE MONTH(order_ts) = 12           -- not sargable
-- Better: compare the raw column with a range (as above)  -- sargable

-- ---------- FIX: composite index, equality column first, range column second ----------
CREATE INDEX idx_orders_status_ts ON orders (status, order_ts);

-- ---------- AFTER ----------
-- EXPLAIN now shows type = range using idx_orders_status_ts and a much
-- smaller "rows" estimate (only December's delivered orders are read)
EXPLAIN
SELECT DATE(o.order_ts) AS day, COUNT(*) AS orders, SUM(oi.quantity * oi.unit_price) AS gmv
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'Delivered'
  AND o.order_ts >= '2025-12-01' AND o.order_ts < '2026-01-01'
GROUP BY DATE(o.order_ts);

-- the non-sargable version can only use the 'status' part of the index,
-- so it still reads every delivered order (~11.8k rows instead of ~2.6k):
EXPLAIN
SELECT COUNT(*) FROM orders WHERE status = 'Delivered' AND MONTH(order_ts) = 12;

-- ---------- covering index example ----------
-- the payment-mix query only needs payment_method + status, so an index
-- on both lets MySQL answer from the index alone ("Using index")
CREATE INDEX idx_orders_payment_status ON orders (payment_method, status);
EXPLAIN
SELECT payment_method, COUNT(*), SUM(status = 'Cancelled')
FROM orders
GROUP BY payment_method;
