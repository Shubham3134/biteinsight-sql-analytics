-- =====================================================================
-- 04_business_analysis.sql : business KPIs and trends
-- Concepts: JOINs, GROUP BY / HAVING, CASE, CTEs, window functions
--           (LAG, DENSE_RANK, SUM OVER), date functions, subqueries
-- GMV  = value of food items on delivered orders (qty * unit_price)
-- Net revenue = GMV - discount + delivery fee
-- =====================================================================
USE biteinsight;

-- Q1. Headline KPIs for 2025
WITH order_value AS (
    SELECT o.order_id, o.status, o.discount, o.delivery_fee, o.delivery_minutes,
           SUM(oi.quantity * oi.unit_price) AS items_value
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    GROUP BY o.order_id, o.status, o.discount, o.delivery_fee, o.delivery_minutes
)
SELECT COUNT(*)                                                         AS total_orders,
       SUM(status = 'Delivered')                                        AS delivered_orders,
       ROUND(100 * SUM(status = 'Cancelled') / COUNT(*), 2)             AS cancellation_rate_pct,
       ROUND(SUM(CASE WHEN status = 'Delivered' THEN items_value END), 0)                              AS gmv,
       ROUND(SUM(CASE WHEN status = 'Delivered' THEN items_value - discount + delivery_fee END), 0)    AS net_revenue,
       ROUND(AVG(CASE WHEN status = 'Delivered' THEN items_value END), 2)                              AS avg_order_value,
       ROUND(AVG(CASE WHEN status = 'Delivered' THEN delivery_minutes END), 1)                         AS avg_delivery_min
FROM order_value;

-- Q2. Monthly GMV with month-over-month growth (LAG)
WITH monthly AS (
    SELECT DATE_FORMAT(o.order_ts, '%Y-%m') AS month,
           SUM(oi.quantity * oi.unit_price) AS gmv,
           COUNT(DISTINCT o.order_id)       AS orders
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status = 'Delivered'
    GROUP BY DATE_FORMAT(o.order_ts, '%Y-%m')
)
SELECT month, orders, ROUND(gmv, 0) AS gmv,
       ROUND(100 * (gmv - LAG(gmv) OVER (ORDER BY month)) / LAG(gmv) OVER (ORDER BY month), 1) AS mom_growth_pct,
       ROUND(SUM(gmv) OVER (ORDER BY month), 0)                                               AS running_total_gmv
FROM monthly
ORDER BY month;

-- Q3. City performance: orders, GMV, share of total, avg delivery time
SELECT c.city_name,
       COUNT(DISTINCT o.order_id)                                         AS delivered_orders,
       ROUND(SUM(oi.quantity * oi.unit_price), 0)                         AS gmv,
       ROUND(100 * SUM(oi.quantity * oi.unit_price)
             / SUM(SUM(oi.quantity * oi.unit_price)) OVER (), 1)          AS gmv_share_pct,
       ROUND(AVG(o.delivery_minutes), 1)                                  AS avg_delivery_min
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN restaurants r  ON r.restaurant_id = o.restaurant_id
JOIN cities c       ON c.city_id = r.city_id
WHERE o.status = 'Delivered'
GROUP BY c.city_name
ORDER BY gmv DESC;

-- Q4. Top 3 restaurants by GMV in every city (DENSE_RANK + PARTITION BY)
WITH rest_gmv AS (
    SELECT c.city_name, r.restaurant_name, r.cuisine, r.rating,
           SUM(oi.quantity * oi.unit_price) AS gmv
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN restaurants r  ON r.restaurant_id = o.restaurant_id
    JOIN cities c       ON c.city_id = r.city_id
    WHERE o.status = 'Delivered'
    GROUP BY c.city_name, r.restaurant_name, r.cuisine, r.rating
), ranked AS (
    SELECT *, DENSE_RANK() OVER (PARTITION BY city_name ORDER BY gmv DESC) AS rnk
    FROM rest_gmv
)
SELECT city_name, rnk, restaurant_name, cuisine, rating, ROUND(gmv, 0) AS gmv
FROM ranked
WHERE rnk <= 3
ORDER BY city_name, rnk;

-- Q5. Cuisine mix: orders, GMV and average order value
SELECT r.cuisine,
       COUNT(DISTINCT o.order_id)                                              AS orders,
       ROUND(SUM(oi.quantity * oi.unit_price), 0)                              AS gmv,
       ROUND(SUM(oi.quantity * oi.unit_price) / COUNT(DISTINCT o.order_id), 1) AS aov
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN restaurants r  ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'Delivered'
GROUP BY r.cuisine
ORDER BY gmv DESC;

-- Q6. Peak ordering hours and weekday vs weekend demand
SELECT HOUR(order_ts) AS hour_of_day,
       COUNT(*) AS orders,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_orders
FROM orders
GROUP BY HOUR(order_ts)
ORDER BY orders DESC
LIMIT 5;

SELECT CASE WHEN DAYOFWEEK(order_ts) IN (1, 7) THEN 'Weekend' ELSE 'Weekday' END AS day_type,
       COUNT(*) / COUNT(DISTINCT DATE(order_ts)) AS avg_orders_per_day
FROM orders
GROUP BY day_type;

-- Q7. Payment method mix and cancellation rate per method
SELECT payment_method,
       COUNT(*) AS orders,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)        AS share_pct,
       ROUND(100 * AVG(status = 'Cancelled'), 2)                AS cancel_rate_pct
FROM orders
GROUP BY payment_method
ORDER BY orders DESC;

-- Q8. Does delivery time hurt customer rating?  (bucketed with CASE)
SELECT CASE WHEN delivery_minutes <= 25 THEN '1) <=25 min'
            WHEN delivery_minutes <= 35 THEN '2) 26-35 min'
            WHEN delivery_minutes <= 45 THEN '3) 36-45 min'
            ELSE '4) >45 min' END              AS delivery_bucket,
       COUNT(*)                                 AS rated_orders,
       ROUND(AVG(customer_rating), 2)           AS avg_rating
FROM orders
WHERE status = 'Delivered' AND customer_rating IS NOT NULL
GROUP BY delivery_bucket
ORDER BY delivery_bucket;

-- Q9. Delivery partner leaderboard per city (min 50 deliveries, HAVING)
WITH partner_stats AS (
    SELECT c.city_name, p.partner_name, p.vehicle_type,
           COUNT(*)                      AS deliveries,
           ROUND(AVG(o.delivery_minutes), 1) AS avg_minutes,
           ROUND(AVG(o.customer_rating), 2)  AS avg_rating
    FROM orders o
    JOIN delivery_partners p ON p.partner_id = o.partner_id
    JOIN cities c            ON c.city_id = p.city_id
    WHERE o.status = 'Delivered'
    GROUP BY c.city_name, p.partner_id, p.partner_name, p.vehicle_type
    HAVING COUNT(*) >= 50
)
SELECT *
FROM (SELECT ps.*, ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY avg_minutes) AS fastest_rank
      FROM partner_stats ps) t
WHERE fastest_rank = 1
ORDER BY avg_minutes;

-- Q10. Best-selling dishes overall + veg share (subquery in SELECT)
SELECT mi.item_name,
       SUM(oi.quantity) AS units_sold,
       ROUND(SUM(oi.quantity * oi.unit_price), 0) AS gmv
FROM order_items oi
JOIN menu_items mi ON mi.item_id = oi.item_id
JOIN orders o      ON o.order_id = oi.order_id
WHERE o.status = 'Delivered'
GROUP BY mi.item_name
ORDER BY units_sold DESC
LIMIT 10;

SELECT ROUND(100 * SUM(CASE WHEN mi.is_veg THEN oi.quantity END) / SUM(oi.quantity), 1) AS veg_units_pct
FROM order_items oi
JOIN menu_items mi ON mi.item_id = oi.item_id;

-- Q11. Highly rated (>= 4.3) restaurants earning below their city's average
--      GMV -> candidates for marketing push (AVG() OVER PARTITION BY city)
WITH rest_gmv AS (
    SELECT r.restaurant_id, r.restaurant_name, r.city_id, r.rating,
           SUM(oi.quantity * oi.unit_price) AS gmv
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN restaurants r  ON r.restaurant_id = o.restaurant_id
    WHERE o.status = 'Delivered'
    GROUP BY r.restaurant_id, r.restaurant_name, r.city_id, r.rating
), with_city_avg AS (
    SELECT rg.*, AVG(gmv) OVER (PARTITION BY city_id) AS city_avg_gmv
    FROM rest_gmv rg
)
SELECT w.restaurant_name, c.city_name, w.rating,
       ROUND(w.gmv, 0) AS gmv, ROUND(w.city_avg_gmv, 0) AS city_avg_gmv
FROM with_city_avg w
JOIN cities c ON c.city_id = w.city_id
WHERE w.rating >= 4.3 AND w.gmv < w.city_avg_gmv
ORDER BY w.rating DESC, w.gmv
LIMIT 10;

-- Q12. Correlated subquery + EXISTS: restaurants rated above their city's
--      average rating that ALSO had at least one refunded order in Q4
SELECT r.restaurant_name, r.city_id, r.rating
FROM restaurants r
WHERE r.rating > (SELECT AVG(r2.rating) FROM restaurants r2 WHERE r2.city_id = r.city_id)
  AND EXISTS (SELECT 1 FROM orders o
              WHERE o.restaurant_id = r.restaurant_id
                AND o.status = 'Refunded'
                AND o.order_ts >= '2025-10-01')
ORDER BY r.rating DESC
LIMIT 10;
