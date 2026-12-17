-- =====================================================================
-- BiteInsight : Food Delivery Analytics  |  01_schema.sql
-- Normalised (3NF) schema with primary keys, foreign keys, CHECK
-- constraints and indexes.  Target: MySQL 8.0+ (also runs on MariaDB 10.6+)
-- =====================================================================

DROP DATABASE IF EXISTS biteinsight;
CREATE DATABASE biteinsight CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE biteinsight;

-- ---------- master / dimension tables ----------
CREATE TABLE cities (
    city_id      TINYINT UNSIGNED PRIMARY KEY,
    city_name    VARCHAR(40)  NOT NULL UNIQUE,
    state        VARCHAR(40)  NOT NULL
);

CREATE TABLE restaurants (
    restaurant_id   SMALLINT UNSIGNED PRIMARY KEY,
    restaurant_name VARCHAR(80)  NOT NULL,
    city_id         TINYINT UNSIGNED NOT NULL,
    cuisine         VARCHAR(30)  NOT NULL,
    rating          DECIMAL(2,1) NOT NULL CHECK (rating BETWEEN 1.0 AND 5.0),
    cost_for_two    SMALLINT UNSIGNED NOT NULL,
    onboarded_on    DATE NOT NULL,
    CONSTRAINT fk_rest_city FOREIGN KEY (city_id) REFERENCES cities(city_id),
    CONSTRAINT uq_rest_name_city UNIQUE (restaurant_name, city_id)
);

CREATE TABLE menu_items (
    item_id        SMALLINT UNSIGNED PRIMARY KEY,
    restaurant_id  SMALLINT UNSIGNED NOT NULL,
    item_name      VARCHAR(60) NOT NULL,
    category       ENUM('Main','Side','Dessert','Beverage') NOT NULL,
    is_veg         BOOLEAN NOT NULL,
    price          DECIMAL(7,2) NOT NULL CHECK (price > 0),
    CONSTRAINT fk_item_rest FOREIGN KEY (restaurant_id) REFERENCES restaurants(restaurant_id)
);

-- raw customer feed exactly as received (duplicates, messy text, blanks)
CREATE TABLE customers_raw (
    customer_id  INT,
    full_name    VARCHAR(80),
    gender       VARCHAR(5),
    email        VARCHAR(120),
    city_id      VARCHAR(5),
    signup_date  VARCHAR(20)
);

-- clean customer table, filled by 03_data_cleaning.sql
CREATE TABLE customers (
    customer_id  INT UNSIGNED PRIMARY KEY,
    full_name    VARCHAR(80) NOT NULL,
    gender       ENUM('M','F') NOT NULL,
    email        VARCHAR(120) NULL,
    city_id      TINYINT UNSIGNED NOT NULL,
    signup_date  DATE NOT NULL,
    CONSTRAINT fk_cust_city FOREIGN KEY (city_id) REFERENCES cities(city_id)
);

CREATE TABLE delivery_partners (
    partner_id    SMALLINT UNSIGNED PRIMARY KEY,
    partner_name  VARCHAR(80) NOT NULL,
    city_id       TINYINT UNSIGNED NOT NULL,
    vehicle_type  ENUM('Bike','Scooter','Bicycle') NOT NULL,
    joined_on     DATE NOT NULL,
    CONSTRAINT fk_partner_city FOREIGN KEY (city_id) REFERENCES cities(city_id)
);

-- ---------- transaction / fact tables ----------
CREATE TABLE orders (
    order_id          INT UNSIGNED PRIMARY KEY,
    customer_id       INT UNSIGNED NOT NULL,
    restaurant_id     SMALLINT UNSIGNED NOT NULL,
    partner_id        SMALLINT UNSIGNED NULL,          -- NULL when cancelled before pickup
    order_ts          DATETIME NOT NULL,
    status            ENUM('Delivered','Cancelled','Refunded') NOT NULL,
    payment_method    VARCHAR(20) NOT NULL,
    discount          DECIMAL(8,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
    delivery_fee      DECIMAL(6,2) NOT NULL DEFAULT 0,
    delivery_minutes  SMALLINT UNSIGNED NULL,
    customer_rating   TINYINT UNSIGNED NULL CHECK (customer_rating BETWEEN 1 AND 5),
    CONSTRAINT fk_order_cust    FOREIGN KEY (customer_id)   REFERENCES customers(customer_id),
    CONSTRAINT fk_order_rest    FOREIGN KEY (restaurant_id) REFERENCES restaurants(restaurant_id),
    CONSTRAINT fk_order_partner FOREIGN KEY (partner_id)    REFERENCES delivery_partners(partner_id)
);

CREATE TABLE order_items (
    order_id    INT UNSIGNED NOT NULL,
    item_id     SMALLINT UNSIGNED NOT NULL,
    quantity    TINYINT UNSIGNED NOT NULL CHECK (quantity > 0),
    unit_price  DECIMAL(7,2) NOT NULL,
    PRIMARY KEY (order_id, item_id),
    CONSTRAINT fk_oi_order FOREIGN KEY (order_id) REFERENCES orders(order_id) ON DELETE CASCADE,
    CONSTRAINT fk_oi_item  FOREIGN KEY (item_id)  REFERENCES menu_items(item_id)
);

-- audit table written by a trigger (see 06_views_procedures_triggers.sql)
CREATE TABLE order_status_audit (
    audit_id    INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id    INT UNSIGNED NOT NULL,
    old_status  VARCHAR(12),
    new_status  VARCHAR(12),
    changed_at  DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- ---------- indexes for the most common filters / joins ----------
-- (the order_ts index is added in 07_query_optimization.sql to show before/after)
CREATE INDEX idx_orders_cust    ON orders (customer_id);
CREATE INDEX idx_orders_rest    ON orders (restaurant_id);
CREATE INDEX idx_rest_city      ON restaurants (city_id, cuisine);
