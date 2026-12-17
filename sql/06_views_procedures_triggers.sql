-- =====================================================================
-- 06_views_procedures_triggers.sql : reusable database objects
-- Views, a stored function, stored procedures (IN params, transaction
-- with error handling) and a trigger that writes an audit log.
-- Run with the mysql CLI (it understands DELIMITER).
-- =====================================================================
USE biteinsight;

-- ---------- VIEWS ----------
-- V1. one row per order with its value - the base for dashboards / Power BI
CREATE OR REPLACE VIEW v_order_summary AS
SELECT o.order_id,
       DATE(o.order_ts)                         AS order_date,
       HOUR(o.order_ts)                         AS order_hour,
       c.city_name,
       r.restaurant_id,
       r.restaurant_name,
       r.cuisine,
       o.status,
       o.payment_method,
       SUM(oi.quantity * oi.unit_price)         AS items_value,
       o.discount,
       o.delivery_fee,
       SUM(oi.quantity * oi.unit_price) - o.discount + o.delivery_fee AS net_value,
       o.delivery_minutes,
       o.customer_rating
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN restaurants r  ON r.restaurant_id = o.restaurant_id
JOIN cities c       ON c.city_id = r.city_id
GROUP BY o.order_id, DATE(o.order_ts), HOUR(o.order_ts), c.city_name, r.restaurant_id, r.restaurant_name,
         r.cuisine, o.status, o.payment_method, o.discount, o.delivery_fee,
         o.delivery_minutes, o.customer_rating;

-- V2. monthly KPIs per city
CREATE OR REPLACE VIEW v_monthly_city_kpis AS
SELECT city_name,
       DATE_FORMAT(order_date, '%Y-%m')               AS month,
       COUNT(*)                                       AS orders,
       SUM(status = 'Delivered')                      AS delivered,
       ROUND(SUM(CASE WHEN status = 'Delivered' THEN items_value END), 0) AS gmv,
       ROUND(AVG(CASE WHEN status = 'Delivered' THEN delivery_minutes END), 1) AS avg_delivery_min,
       ROUND(100 * AVG(status = 'Cancelled'), 2)      AS cancel_rate_pct
FROM v_order_summary
GROUP BY city_name, DATE_FORMAT(order_date, '%Y-%m');

-- ---------- STORED FUNCTION ----------
-- F1. delivery SLA label used in reports
DROP FUNCTION IF EXISTS fn_delivery_sla;
DELIMITER //
CREATE FUNCTION fn_delivery_sla(p_minutes INT)
RETURNS VARCHAR(12)
DETERMINISTIC
BEGIN
    RETURN CASE
        WHEN p_minutes IS NULL THEN 'N/A'
        WHEN p_minutes <= 30    THEN 'On Time'
        WHEN p_minutes <= 45    THEN 'Late'
        ELSE 'Very Late'
    END;
END //
DELIMITER ;

-- ---------- STORED PROCEDURES ----------
-- P1. restaurant performance report for any restaurant and date range
DROP PROCEDURE IF EXISTS sp_restaurant_report;
DELIMITER //
CREATE PROCEDURE sp_restaurant_report(IN p_restaurant_id INT, IN p_from DATE, IN p_to DATE)
BEGIN
    SELECT v.restaurant_name,
           COUNT(*)                                            AS orders,
           SUM(v.status = 'Delivered')                         AS delivered,
           ROUND(SUM(CASE WHEN v.status = 'Delivered' THEN v.items_value END), 0) AS gmv,
           ROUND(AVG(v.customer_rating), 2)                    AS avg_rating,
           ROUND(100 * AVG(fn_delivery_sla(v.delivery_minutes) = 'On Time'), 1) AS on_time_pct
    FROM v_order_summary v
    WHERE v.restaurant_id = p_restaurant_id
      AND v.order_date BETWEEN p_from AND p_to
    GROUP BY v.restaurant_name;
END //
DELIMITER ;

-- P2. cancel an order safely inside a transaction (rolls back on error)
DROP PROCEDURE IF EXISTS sp_cancel_order;
DELIMITER //
CREATE PROCEDURE sp_cancel_order(IN p_order_id INT)
BEGIN
    DECLARE v_status VARCHAR(12);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SELECT CONCAT('Error: order ', p_order_id, ' not cancelled') AS result;
    END;

    START TRANSACTION;
    SELECT status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;

    IF v_status IS NULL THEN
        ROLLBACK;
        SELECT CONCAT('Order ', p_order_id, ' does not exist') AS result;
    ELSEIF v_status <> 'Delivered' THEN
        ROLLBACK;
        SELECT CONCAT('Order ', p_order_id, ' is already ', v_status) AS result;
    ELSE
        UPDATE orders
        SET status = 'Refunded', customer_rating = NULL
        WHERE order_id = p_order_id;
        COMMIT;
        SELECT CONCAT('Order ', p_order_id, ' refunded') AS result;
    END IF;
END //
DELIMITER ;

-- ---------- TRIGGER ----------
-- T1. log every status change of an order
DROP TRIGGER IF EXISTS trg_order_status_audit;
DELIMITER //
CREATE TRIGGER trg_order_status_audit
AFTER UPDATE ON orders
FOR EACH ROW
BEGIN
    IF OLD.status <> NEW.status THEN
        INSERT INTO order_status_audit (order_id, old_status, new_status)
        VALUES (OLD.order_id, OLD.status, NEW.status);
    END IF;
END //
DELIMITER ;

-- ---------- quick demo ----------
SELECT * FROM v_monthly_city_kpis WHERE month = '2025-12' ORDER BY gmv DESC;

CALL sp_restaurant_report(1, '2025-01-01', '2025-12-31');

SELECT fn_delivery_sla(delivery_minutes) AS sla, COUNT(*) AS orders
FROM orders WHERE status = 'Delivered'
GROUP BY sla ORDER BY orders DESC;

-- demo the transaction + trigger on a copy-safe order, then undo it
SET @demo_order  = (SELECT MIN(order_id) FROM orders WHERE status = 'Delivered');
SET @demo_rating = (SELECT customer_rating FROM orders WHERE order_id = @demo_order);
CALL sp_cancel_order(@demo_order);
CALL sp_cancel_order(@demo_order);          -- second call: already refunded
SELECT order_id, old_status, new_status FROM order_status_audit;
-- restore demo order so analysis numbers stay unchanged
UPDATE orders SET status = 'Delivered', customer_rating = @demo_rating WHERE order_id = @demo_order;
DELETE FROM order_status_audit;
