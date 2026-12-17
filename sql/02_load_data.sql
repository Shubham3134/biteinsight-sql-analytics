-- =====================================================================
-- 02_load_data.sql : bulk-load the CSV files
-- Run from the project root folder:
--   mysql --local-infile=1 -u root -p < sql/02_load_data.sql
-- (MySQL server needs:  SET GLOBAL local_infile = 1;)
-- customers are NOT loaded here - they come from customers_raw after
-- cleaning (03_data_cleaning.sql), so orders are loaded in that script.
-- =====================================================================
USE biteinsight;

LOAD DATA LOCAL INFILE 'data/cities.csv' INTO TABLE cities
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'data/restaurants.csv' INTO TABLE restaurants
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'data/menu_items.csv' INTO TABLE menu_items
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'data/delivery_partners.csv' INTO TABLE delivery_partners
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'data/customers_raw.csv' INTO TABLE customers_raw
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES;

SELECT 'cities' AS tbl, COUNT(*) AS row_count FROM cities
UNION ALL SELECT 'restaurants', COUNT(*) FROM restaurants
UNION ALL SELECT 'menu_items', COUNT(*) FROM menu_items
UNION ALL SELECT 'delivery_partners', COUNT(*) FROM delivery_partners
UNION ALL SELECT 'customers_raw', COUNT(*) FROM customers_raw;
