-- =====================================================================
-- 03_data_cleaning.sql : profile the raw customer feed, clean it,
-- then load the transaction tables.
-- Run from project root:  mysql --local-infile=1 -u root -p < sql/03_data_cleaning.sql
-- =====================================================================
USE biteinsight;

-- ---------- 1. Profiling the raw feed ----------
-- 1a. total rows vs distinct customer ids  -> shows duplicate rows
SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT customer_id) AS distinct_customers,
       COUNT(*) - COUNT(DISTINCT customer_id) AS duplicate_rows
FROM customers_raw;

-- 1b. missing / blank emails
SELECT SUM(email IS NULL OR TRIM(email) = '') AS blank_emails FROM customers_raw;

-- 1c. names with extra spaces or ALL-CAPS formatting
SELECT COUNT(*) AS messy_names
FROM customers_raw
WHERE full_name <> TRIM(full_name) OR BINARY full_name = BINARY UPPER(full_name);

-- ---------- 2. Clean + de-duplicate into customers ----------
-- keep one row per customer_id; prefer the row that has an email and
-- correctly-cased text (ROW_NUMBER picks the "best" duplicate)
INSERT INTO customers (customer_id, full_name, gender, email, city_id, signup_date)
SELECT customer_id,
       -- Title Case the name: trim, lower, then capitalise first & last name
       CONCAT(UPPER(LEFT(fn, 1)), LOWER(SUBSTRING(fn, 2)), ' ',
              UPPER(LEFT(ln, 1)), LOWER(SUBSTRING(ln, 2)))            AS full_name,
       gender,
       NULLIF(LOWER(TRIM(email)), '')                                    AS email,
       CAST(city_id AS UNSIGNED)                                         AS city_id,
       CAST(signup_date AS DATE)                                         AS signup_date
FROM (
    SELECT r.*,
           SUBSTRING_INDEX(TRIM(full_name), ' ', 1)  AS fn,
           SUBSTRING_INDEX(TRIM(full_name), ' ', -1) AS ln,
           ROW_NUMBER() OVER (
               PARTITION BY customer_id
               ORDER BY (TRIM(email) = '' OR email IS NULL),      -- rows WITH email first
                        (BINARY full_name = BINARY UPPER(full_name)) -- well-formatted first
           ) AS rn
    FROM customers_raw r
) ranked
WHERE rn = 1;

-- 2b. verify: no duplicates, no padded names remain
SELECT COUNT(*) AS clean_customers,
       COUNT(DISTINCT customer_id) AS distinct_ids,
       SUM(full_name <> TRIM(full_name)) AS padded_names,
       SUM(email IS NULL) AS customers_without_email
FROM customers;

-- ---------- 3. Load transactions (they reference clean customers) ----------
LOAD DATA LOCAL INFILE 'data/orders.csv' INTO TABLE orders
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(order_id, customer_id, restaurant_id, @partner_id, order_ts, status, payment_method,
 discount, delivery_fee, @delivery_minutes, @customer_rating)
SET partner_id       = NULLIF(@partner_id, ''),
    delivery_minutes = NULLIF(@delivery_minutes, ''),
    customer_rating  = NULLIF(@customer_rating, '');

LOAD DATA LOCAL INFILE 'data/order_items.csv' INTO TABLE order_items
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

-- ---------- 4. Integrity checks after load ----------
-- orphan rows (should all be 0 thanks to foreign keys)
SELECT
  (SELECT COUNT(*) FROM orders o LEFT JOIN customers c ON c.customer_id = o.customer_id WHERE c.customer_id IS NULL) AS orphan_orders,
  (SELECT COUNT(*) FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id WHERE o.order_id IS NULL)     AS orphan_items,
  (SELECT COUNT(*) FROM orders WHERE status = 'Delivered' AND delivery_minutes IS NULL)                            AS delivered_without_time,
  (SELECT COUNT(*) FROM orders o JOIN customers c ON c.customer_id = o.customer_id WHERE DATE(o.order_ts) < c.signup_date) AS orders_before_signup;
