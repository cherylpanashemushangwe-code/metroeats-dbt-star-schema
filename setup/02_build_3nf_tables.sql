-- =====================================================================
-- Final Project setup step 2: build the 3NF tables the dbt sources read
-- Author:  Cheryl Mushangwe
-- Dialect: Google BigQuery (GoogleSQL), dataset metroeats
--
-- Subset I chose: metroeats.orders. It is one row per order line, and the
-- customer, restaurant and item details are copied onto every line, so it is
-- where the redundancy and the anomalies live.
--
-- PRIMARY KEY and FOREIGN KEY are declared NOT ENFORCED, as BigQuery requires.
-- Run the whole file top to bottom (about 10 seconds). It is STEPS 3 to 5 of my
-- Milestone 1 normalization script, without the anomaly demos.

-- =====================================================================
-- STEP 3: FIRST NORMAL FORM (1NF)
-- Rules: every cell holds one atomic value from one domain, rows are
-- unique, and the table has a primary key.
--   * customer_name holds two facts, so I split it into first and last name.
--   * order_datetime becomes a real DATETIME.
--   * casing is standardized so each column holds one value per meaning
--     ('DESSERT', 'dessert' and 'Dessert' become 'Dessert').
--   * exact duplicate rows are removed with SELECT DISTINCT.
--   * (order_id, item_id) cannot be the key: STEP 1 shows the same item can
--     appear on two lines of one order with different quantities. So I add
--     line_no, and the key becomes (order_id, line_no).
-- =====================================================================

CREATE OR REPLACE TABLE `metroeats.orders_1nf` AS
WITH cleaned AS (
  SELECT DISTINCT
         order_id,
         SAFE.PARSE_DATETIME('%Y-%m-%d %H:%M:%S', order_datetime) AS order_datetime,
         customer_id,
         SPLIT(customer_name, ' ')[SAFE_OFFSET(0)] AS customer_first_name,
         SPLIT(customer_name, ' ')[SAFE_OFFSET(1)] AS customer_last_name,
         customer_email, customer_zip, customer_city, customer_state,
         restaurant_id, restaurant_name, restaurant_cuisine,
         driver_id,
         item_id, item_name,
         INITCAP(item_category)  AS item_category,
         unit_price, quantity, line_total, discount, tip,
         LOWER(payment_method)   AS payment_method,
         INITCAP(order_status)   AS order_status
  FROM   `metroeats.orders`
)
SELECT order_id,
       ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY item_id, quantity, discount) AS line_no,
       * EXCEPT (order_id)
FROM   cleaned;

-- 1NF check: row count after removing duplicates, and the key is unique
SELECT COUNT(*)                                                          AS rows_1nf,
       COUNT(DISTINCT CONCAT(CAST(order_id AS STRING), '-', CAST(line_no AS STRING))) AS distinct_keys
FROM   `metroeats.orders_1nf`;


-- =====================================================================
-- STEP 4: SECOND NORMAL FORM (2NF)
-- The key is (order_id, line_no). Every order-level column depends on
-- order_id alone, which is only part of the key (a partial dependency):
--   order_id -> order_datetime, customer_id, customer columns,
--               restaurant_id, restaurant columns, driver_id,
--               payment_method, order_status, tip
-- I move those to orders_2nf. What stays in order_lines_2nf depends on the
-- whole key.
-- =====================================================================

CREATE OR REPLACE TABLE `metroeats.orders_2nf` AS
SELECT order_id,
       ANY_VALUE(order_datetime)      AS order_datetime,
       ANY_VALUE(customer_id)         AS customer_id,
       ANY_VALUE(customer_first_name) AS customer_first_name,
       ANY_VALUE(customer_last_name)  AS customer_last_name,
       ANY_VALUE(customer_email)      AS customer_email,
       ANY_VALUE(customer_zip)        AS customer_zip,
       ANY_VALUE(customer_city)       AS customer_city,
       ANY_VALUE(customer_state)      AS customer_state,
       ANY_VALUE(restaurant_id)       AS restaurant_id,
       ANY_VALUE(restaurant_name)     AS restaurant_name,
       ANY_VALUE(restaurant_cuisine)  AS restaurant_cuisine,
       ANY_VALUE(driver_id)           AS driver_id,
       ANY_VALUE(payment_method)      AS payment_method,
       ANY_VALUE(order_status)        AS order_status,
       ANY_VALUE(tip)                 AS tip
FROM   `metroeats.orders_1nf`
GROUP  BY order_id;

CREATE OR REPLACE TABLE `metroeats.order_lines_2nf` AS
SELECT order_id, line_no, item_id, item_name, item_category,
       unit_price, quantity, line_total, discount
FROM   `metroeats.orders_1nf`;

SELECT 'orders_2nf' AS table_name, COUNT(*) AS row_count FROM `metroeats.orders_2nf`
UNION ALL
SELECT 'order_lines_2nf', COUNT(*) FROM `metroeats.order_lines_2nf`;


-- =====================================================================
-- STEP 5: THIRD NORMAL FORM (3NF)
-- Transitive dependencies (a non-key column depending on another non-key column):
--   orders_2nf:      order_id -> customer_id -> first/last name, email, zip
--                    order_id -> customer_id -> customer_zip -> city, state
--                    order_id -> restaurant_id -> restaurant_name, cuisine
--   order_lines_2nf: (order_id, line_no) -> item_id -> item_name, item_category
--                    (order_id, line_no) -> unit_price, quantity -> line_total
-- Each determinant gets its own table. line_total is dropped because it can
-- always be recalculated, and a view puts it back for analysis.
-- unit_price stays on the line: it is the price paid on that order, which can
-- differ from today's menu price even though they match in this extract.
-- customer 5's Round Rock line is settled here: each customer keeps the city
-- that appears on most of their lines.
-- =====================================================================

-- Dropped in reverse order so STEP 5 can be re-run without foreign key errors
DROP VIEW  IF EXISTS `metroeats.v_order_lines`;
DROP TABLE IF EXISTS `metroeats.order_lines_3nf`;
DROP TABLE IF EXISTS `metroeats.orders_3nf`;
DROP TABLE IF EXISTS `metroeats.items_3nf`;
DROP TABLE IF EXISTS `metroeats.restaurants_3nf`;
DROP TABLE IF EXISTS `metroeats.customers_3nf`;
DROP TABLE IF EXISTS `metroeats.zip_codes`;

-- orders_3nf points at the existing drivers table, so drivers needs a declared key.
-- Run this line once; if you re-run STEP 5 later, skip it (the key will already exist).
ALTER TABLE `metroeats.drivers` ADD PRIMARY KEY (driver_id) NOT ENFORCED;

CREATE TABLE `metroeats.zip_codes` (
  zip   STRING NOT NULL,
  city  STRING,
  state STRING,
  PRIMARY KEY (zip) NOT ENFORCED
);

CREATE TABLE `metroeats.customers_3nf` (
  customer_id INT64 NOT NULL,
  first_name  STRING,
  last_name   STRING,
  email       STRING,
  zip         STRING,
  PRIMARY KEY (customer_id) NOT ENFORCED,
  CONSTRAINT fk_customer_zip FOREIGN KEY (zip) REFERENCES `metroeats.zip_codes` (zip) NOT ENFORCED
);

CREATE TABLE `metroeats.restaurants_3nf` (
  restaurant_id   INT64 NOT NULL,
  restaurant_name STRING,
  cuisine         STRING,
  PRIMARY KEY (restaurant_id) NOT ENFORCED
);

CREATE TABLE `metroeats.items_3nf` (
  item_id       INT64 NOT NULL,
  item_name     STRING,
  item_category STRING,
  PRIMARY KEY (item_id) NOT ENFORCED
);

CREATE TABLE `metroeats.orders_3nf` (
  order_id       INT64 NOT NULL,
  order_datetime DATETIME,
  customer_id    INT64 NOT NULL,
  restaurant_id  INT64 NOT NULL,
  driver_id      INT64,
  payment_method STRING,
  order_status   STRING,
  tip            NUMERIC,
  PRIMARY KEY (order_id) NOT ENFORCED,
  CONSTRAINT fk_order_customer   FOREIGN KEY (customer_id)   REFERENCES `metroeats.customers_3nf` (customer_id) NOT ENFORCED,
  CONSTRAINT fk_order_restaurant FOREIGN KEY (restaurant_id) REFERENCES `metroeats.restaurants_3nf` (restaurant_id) NOT ENFORCED,
  CONSTRAINT fk_order_driver     FOREIGN KEY (driver_id)     REFERENCES `metroeats.drivers` (driver_id) NOT ENFORCED
);

CREATE TABLE `metroeats.order_lines_3nf` (
  order_id   INT64 NOT NULL,
  line_no    INT64 NOT NULL,
  item_id    INT64 NOT NULL,
  unit_price NUMERIC,
  quantity   INT64,
  discount   NUMERIC,
  PRIMARY KEY (order_id, line_no) NOT ENFORCED,
  CONSTRAINT fk_line_order FOREIGN KEY (order_id) REFERENCES `metroeats.orders_3nf` (order_id) NOT ENFORCED,
  CONSTRAINT fk_line_item  FOREIGN KEY (item_id)  REFERENCES `metroeats.items_3nf` (item_id) NOT ENFORCED
);

-- Customers: keep the zip and city each customer has on most of their lines
INSERT INTO `metroeats.customers_3nf` (customer_id, first_name, last_name, email, zip)
SELECT customer_id, customer_first_name, customer_last_name, customer_email, customer_zip
FROM (
  SELECT customer_id, customer_first_name, customer_last_name, customer_email, customer_zip,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY COUNT(*) DESC) AS rn
  FROM   `metroeats.orders_1nf`
  GROUP  BY customer_id, customer_first_name, customer_last_name, customer_email, customer_zip
)
WHERE rn = 1;                                                    -- 200 rows

INSERT INTO `metroeats.zip_codes` (zip, city, state)
SELECT customer_zip, customer_city, customer_state
FROM (
  SELECT customer_zip, customer_city, customer_state,
         ROW_NUMBER() OVER (PARTITION BY customer_zip ORDER BY COUNT(*) DESC) AS rn
  FROM   `metroeats.orders_1nf`
  GROUP  BY customer_zip, customer_city, customer_state
)
WHERE rn = 1;                                                    -- 10 rows, Round Rock drops out

INSERT INTO `metroeats.restaurants_3nf` (restaurant_id, restaurant_name, cuisine)
SELECT DISTINCT restaurant_id, restaurant_name, restaurant_cuisine
FROM   `metroeats.orders_2nf`;                                   -- 40 rows

INSERT INTO `metroeats.items_3nf` (item_id, item_name, item_category)
SELECT DISTINCT item_id, item_name, item_category
FROM   `metroeats.order_lines_2nf`;                              -- 150 rows

INSERT INTO `metroeats.orders_3nf`
  (order_id, order_datetime, customer_id, restaurant_id, driver_id, payment_method, order_status, tip)
SELECT order_id, order_datetime, customer_id, restaurant_id, driver_id, payment_method, order_status, tip
FROM   `metroeats.orders_2nf`;                                   -- 2,600 rows

INSERT INTO `metroeats.order_lines_3nf` (order_id, line_no, item_id, unit_price, quantity, discount)
SELECT order_id, line_no, item_id, unit_price, quantity, discount
FROM   `metroeats.order_lines_2nf`;

CREATE OR REPLACE VIEW `metroeats.v_order_lines` AS
SELECT *, unit_price * quantity AS line_total
FROM   `metroeats.order_lines_3nf`;

-- Row counts for the screenshot
SELECT 'zip_codes' AS table_name, COUNT(*) AS row_count FROM `metroeats.zip_codes`
UNION ALL SELECT 'customers_3nf',   COUNT(*) FROM `metroeats.customers_3nf`
UNION ALL SELECT 'restaurants_3nf', COUNT(*) FROM `metroeats.restaurants_3nf`
UNION ALL SELECT 'items_3nf',       COUNT(*) FROM `metroeats.items_3nf`
UNION ALL SELECT 'orders_3nf',      COUNT(*) FROM `metroeats.orders_3nf`
UNION ALL SELECT 'order_lines_3nf', COUNT(*) FROM `metroeats.order_lines_3nf`;


