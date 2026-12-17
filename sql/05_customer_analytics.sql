-- =====================================================================
-- 05_customer_analytics.sql : customer behaviour
-- Concepts: RFM segmentation with NTILE, monthly cohort retention,
--           repeat-purchase rate, churn flag, Pareto (80/20) analysis
-- =====================================================================
USE biteinsight;

-- C1. Repeat purchase rate: share of ordering customers with 2+ delivered orders
WITH cust_orders AS (
    SELECT customer_id, COUNT(*) AS n_orders
    FROM orders
    WHERE status = 'Delivered'
    GROUP BY customer_id
)
SELECT COUNT(*)                                        AS ordering_customers,
       SUM(n_orders >= 2)                              AS repeat_customers,
       ROUND(100 * SUM(n_orders >= 2) / COUNT(*), 1)   AS repeat_rate_pct,
       ROUND(AVG(n_orders), 2)                         AS avg_orders_per_customer
FROM cust_orders;

-- C2. RFM segmentation (Recency, Frequency, Monetary) scored 1-5 with NTILE
WITH base AS (
    SELECT o.customer_id,
           DATEDIFF('2025-12-31', MAX(DATE(o.order_ts)))     AS recency_days,
           COUNT(DISTINCT o.order_id)                        AS frequency,
           SUM(oi.quantity * oi.unit_price)                  AS monetary
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status = 'Delivered'
    GROUP BY o.customer_id
), scored AS (
    SELECT *,
           NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,   -- recent = 5
           NTILE(5) OVER (ORDER BY frequency)         AS f_score,
           NTILE(5) OVER (ORDER BY monetary)          AS m_score
    FROM base
), segmented AS (
    SELECT *,
           CASE
             WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
             WHEN r_score >= 3 AND f_score >= 3                  THEN 'Loyal'
             WHEN r_score >= 4 AND f_score <= 2                  THEN 'New / Promising'
             WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
             WHEN r_score <= 2 AND f_score <= 2                  THEN 'Hibernating'
             ELSE 'Needs Attention'
           END AS segment
    FROM scored
)
SELECT segment,
       COUNT(*)                                              AS customers,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)      AS pct_customers,
       ROUND(AVG(frequency), 1)                              AS avg_orders,
       ROUND(SUM(monetary), 0)                               AS segment_gmv,
       ROUND(100 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_gmv
FROM segmented
GROUP BY segment
ORDER BY segment_gmv DESC;

-- C3. Monthly cohort retention: % of each first-order cohort that ordered
--     again 1, 2 and 3 months later
WITH first_order AS (
    SELECT customer_id, DATE_FORMAT(MIN(order_ts), '%Y-%m-01') AS cohort_month
    FROM orders WHERE status = 'Delivered'
    GROUP BY customer_id
), activity AS (
    SELECT DISTINCT o.customer_id, f.cohort_month,
           TIMESTAMPDIFF(MONTH, f.cohort_month, DATE_FORMAT(o.order_ts, '%Y-%m-01')) AS month_number
    FROM orders o
    JOIN first_order f ON f.customer_id = o.customer_id
    WHERE o.status = 'Delivered'
)
SELECT DATE_FORMAT(cohort_month, '%Y-%m') AS cohort,
       COUNT(DISTINCT CASE WHEN month_number = 0 THEN customer_id END) AS cohort_size,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number = 1 THEN customer_id END)
                 / COUNT(DISTINCT CASE WHEN month_number = 0 THEN customer_id END), 1) AS m1_retention_pct,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number = 2 THEN customer_id END)
                 / COUNT(DISTINCT CASE WHEN month_number = 0 THEN customer_id END), 1) AS m2_retention_pct,
       ROUND(100 * COUNT(DISTINCT CASE WHEN month_number = 3 THEN customer_id END)
                 / COUNT(DISTINCT CASE WHEN month_number = 0 THEN customer_id END), 1) AS m3_retention_pct
FROM activity
WHERE cohort_month <= '2025-09-01'          -- cohorts with 3 full months of follow-up
GROUP BY cohort_month
ORDER BY cohort_month;

-- C4. Pareto check: what share of GMV comes from the top 20% of customers?
WITH spend AS (
    SELECT o.customer_id, SUM(oi.quantity * oi.unit_price) AS gmv
    FROM orders o JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status = 'Delivered'
    GROUP BY o.customer_id
), ranked AS (
    SELECT gmv, PERCENT_RANK() OVER (ORDER BY gmv DESC) AS pr FROM spend
)
SELECT ROUND(100 * SUM(CASE WHEN pr < 0.20 THEN gmv END) / SUM(gmv), 1) AS top20pct_customers_gmv_share
FROM ranked;

-- C5. Churn flag: customers who ordered in H1 2025 but not in the last 90 days
SELECT COUNT(*) AS churned_customers
FROM (
    SELECT customer_id, MAX(order_ts) AS last_order
    FROM orders
    WHERE status = 'Delivered'
    GROUP BY customer_id
    HAVING MIN(order_ts) < '2025-07-01' AND MAX(order_ts) < '2025-10-02'
) t;

-- C6. Average days between consecutive orders (LAG over each customer)
WITH seq AS (
    SELECT customer_id, order_ts,
           LAG(order_ts) OVER (PARTITION BY customer_id ORDER BY order_ts) AS prev_ts
    FROM orders WHERE status = 'Delivered'
)
SELECT ROUND(AVG(DATEDIFF(order_ts, prev_ts)), 1) AS avg_days_between_orders
FROM seq
WHERE prev_ts IS NOT NULL;

-- C7. Top 10 customers by lifetime value with their favourite cuisine
WITH cust_cuisine AS (
    SELECT o.customer_id, r.cuisine, COUNT(*) AS n,
           ROW_NUMBER() OVER (PARTITION BY o.customer_id ORDER BY COUNT(*) DESC, r.cuisine) AS rn
    FROM orders o JOIN restaurants r ON r.restaurant_id = o.restaurant_id
    WHERE o.status = 'Delivered'
    GROUP BY o.customer_id, r.cuisine
), ltv AS (
    SELECT o.customer_id, COUNT(DISTINCT o.order_id) AS orders,
           SUM(oi.quantity * oi.unit_price) AS lifetime_value
    FROM orders o JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status = 'Delivered'
    GROUP BY o.customer_id
)
SELECT c.full_name, ci.city_name, l.orders, ROUND(l.lifetime_value, 0) AS lifetime_value,
       cc.cuisine AS favourite_cuisine
FROM ltv l
JOIN customers c     ON c.customer_id = l.customer_id
JOIN cities ci       ON ci.city_id = c.city_id
JOIN cust_cuisine cc ON cc.customer_id = l.customer_id AND cc.rn = 1
ORDER BY l.lifetime_value DESC
LIMIT 10;
