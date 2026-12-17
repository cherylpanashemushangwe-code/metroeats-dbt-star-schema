-- =====================================================================
-- Final Project Milestone 3: MetroEats star schema DDL
-- Author:  Cheryl Mushangwe
-- Dialect: Google BigQuery (GoogleSQL), project normalization-lab
--
-- This file declares the physical design of the star: surrogate keys, natural
-- keys, data types, NOT NULL, and the SCD Type 2 admin columns. It creates
-- empty tables in their own dataset, metroeats_star, so the declared design can
-- be inspected on its own. dbt builds and loads the same tables, with the same
-- column names, in metroeats_dw.
-- PRIMARY KEY and FOREIGN KEY are NOT ENFORCED, as BigQuery requires. They
-- document the keys and let the query optimizer use them.
--
-- HOW TO RUN: run the whole file once. Dimensions are created first because
-- the facts reference them.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS `metroeats_star`;


-- ---------------------------------------------------------------------
-- dim_date: one row per calendar day. date_key is YYYYMMDD; -1 = Unknown.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_date` (
  date_key          INT64   NOT NULL,   -- surrogate key, YYYYMMDD
  full_date         DATE,               -- natural key (NULL only on the Unknown row)
  day_of_week_num   INT64,              -- 1 = Sunday to 7 = Saturday
  day_of_week_name  STRING,
  is_weekend        BOOL,
  week_of_year      INT64,
  month_num         INT64,
  month_name        STRING,
  month_start_date  DATE,
  quarter_num       INT64,
  year_num          INT64,
  is_partial_month  BOOL,               -- TRUE for February 2025 (data ends on the 4th)
  PRIMARY KEY (date_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- dim_time: one row per hour of the day (0 to 23).
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_time` (
  time_key       INT64   NOT NULL,      -- surrogate key = hour of day
  hour_of_day    INT64   NOT NULL,      -- natural key
  hour_label     STRING,                -- "10 PM"
  daypart        STRING,                -- Late Night, Morning, Lunch, Afternoon, Dinner, Evening
  is_late_night  BOOL,                  -- 10 PM to 1:59 AM
  is_meal_peak   BOOL,                  -- lunch and dinner hours
  PRIMARY KEY (time_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- dim_customer: one row per customer. SCD Type 1 (zip, city, state flattened in).
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_customer` (
  customer_key    INT64     NOT NULL,   -- surrogate key
  customer_id     INT64     NOT NULL,   -- natural key
  first_name      STRING,
  last_name       STRING,
  full_name       STRING,
  email           STRING,
  phone           STRING,
  zip             STRING,
  city            STRING,
  state           STRING,
  loyalty_tier    STRING,
  signup_date     DATE,
  is_contactable  BOOL,                 -- has an email or a phone
  row_updated_at  TIMESTAMP NOT NULL,   -- Type 1 admin column: last overwrite
  PRIMARY KEY (customer_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- dim_restaurant: one row per restaurant location. SCD Type 1 (brand flattened in).
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_restaurant` (
  restaurant_key   INT64     NOT NULL,  -- surrogate key
  restaurant_id    INT64     NOT NULL,  -- natural key
  restaurant_name  STRING,
  brand_name       STRING,              -- name without the "#n" branch number
  cuisine          STRING,
  zip              STRING,
  city             STRING,
  state            STRING,
  commission_rate  NUMERIC,
  is_active        BOOL,
  row_updated_at   TIMESTAMP NOT NULL,  -- Type 1 admin column
  PRIMARY KEY (restaurant_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- dim_item: one row per menu item. SCD Type 1.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_item` (
  item_key        INT64     NOT NULL,   -- surrogate key
  item_id         INT64     NOT NULL,   -- natural key
  item_name       STRING,
  item_category   STRING,               -- one of 5 clean values
  base_price      NUMERIC,
  price_band      STRING,
  is_beverage     BOOL,
  row_updated_at  TIMESTAMP NOT NULL,   -- Type 1 admin column
  PRIMARY KEY (item_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- dim_driver: one row per driver VERSION. SCD Type 2 on region, status and
-- vehicle_type. driver_id repeats once per version, so it is not unique.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.dim_driver` (
  driver_key                  INT64  NOT NULL,  -- surrogate key, one per version
  driver_id                   INT64  NOT NULL,  -- natural key
  driver_name                 STRING,           -- Type 1
  vehicle_type                STRING,           -- Type 2
  region                      STRING,           -- Type 2
  status                      STRING,           -- Type 2
  hire_date                   DATE,             -- Type 0
  hire_year                   INT64,
  first_order_date            DATE,
  is_hired_after_first_order  BOOL,
  version_no                  INT64  NOT NULL,  -- 1 = first version
  effective_date              DATE   NOT NULL,  -- SCD admin: version starts
  expiration_date             DATE   DEFAULT DATE '9999-12-31' NOT NULL,  -- SCD admin: version ends
  is_current                  BOOL   DEFAULT TRUE NOT NULL,               -- SCD admin
  PRIMARY KEY (driver_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- fct_order_line: one row per item line on one customer order.
-- Primary key (order_id, line_no); order_line_id is the same key as one column.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.fct_order_line` (
  order_line_id        STRING   NOT NULL,  -- "order_id-line_no"
  order_id             INT64    NOT NULL,  -- degenerate dimension (DD)
  line_no              INT64    NOT NULL,  -- degenerate dimension (DD)
  date_key             INT64    NOT NULL,  -- FK dim_date (-1 = Unknown)
  time_key             INT64    NOT NULL,  -- FK dim_time
  customer_key         INT64    NOT NULL,  -- FK dim_customer
  restaurant_key       INT64    NOT NULL,  -- FK dim_restaurant
  item_key             INT64    NOT NULL,  -- FK dim_item
  driver_key           INT64    NOT NULL,  -- FK dim_driver (version valid on the order date)
  order_status         STRING   NOT NULL,  -- degenerate attribute (DD)
  payment_method       STRING   NOT NULL,  -- degenerate attribute (DD)
  order_datetime       DATETIME,           -- audit timestamp
  unit_price           NUMERIC,            -- non-additive
  quantity             INT64,              -- fully additive, NULL when coded 99
  is_quantity_missing  BOOL     NOT NULL,  -- TRUE when the source said 99
  gross_amount         NUMERIC,            -- fully additive, unit_price * quantity
  discount_amount      NUMERIC,            -- fully additive, NULL discount = 0
  net_amount           NUMERIC,            -- fully additive, gross - discount
  line_count           INT64    NOT NULL,  -- fully additive, always 1
  PRIMARY KEY (order_id, line_no) NOT ENFORCED,
  FOREIGN KEY (date_key)
    REFERENCES `metroeats_star.dim_date` (date_key) NOT ENFORCED,
  FOREIGN KEY (time_key)
    REFERENCES `metroeats_star.dim_time` (time_key) NOT ENFORCED,
  FOREIGN KEY (customer_key)
    REFERENCES `metroeats_star.dim_customer` (customer_key) NOT ENFORCED,
  FOREIGN KEY (restaurant_key)
    REFERENCES `metroeats_star.dim_restaurant` (restaurant_key) NOT ENFORCED,
  FOREIGN KEY (item_key)
    REFERENCES `metroeats_star.dim_item` (item_key) NOT ENFORCED,
  FOREIGN KEY (driver_key)
    REFERENCES `metroeats_star.dim_driver` (driver_key) NOT ENFORCED
);


-- ---------------------------------------------------------------------
-- fct_order: one row per customer order. Holds the order-level tip.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE `metroeats_star.fct_order` (
  order_id                     INT64    NOT NULL,  -- degenerate dimension (DD), primary key
  date_key                     INT64    NOT NULL,  -- FK dim_date
  time_key                     INT64    NOT NULL,  -- FK dim_time
  customer_key                 INT64    NOT NULL,  -- FK dim_customer
  restaurant_key               INT64    NOT NULL,  -- FK dim_restaurant
  driver_key                   INT64    NOT NULL,  -- FK dim_driver
  order_status                 STRING   NOT NULL,  -- degenerate attribute (DD)
  payment_method               STRING   NOT NULL,  -- degenerate attribute (DD)
  order_datetime               DATETIME,
  line_count                   INT64    NOT NULL,  -- fully additive
  missing_quantity_line_count  INT64    NOT NULL,  -- fully additive
  item_quantity                INT64,              -- fully additive
  order_net_amount             NUMERIC,            -- fully additive
  tip_amount                   NUMERIC,            -- fully additive, NULL = not recorded
  is_tip_recorded              BOOL     NOT NULL,
  PRIMARY KEY (order_id) NOT ENFORCED,
  FOREIGN KEY (date_key)
    REFERENCES `metroeats_star.dim_date` (date_key) NOT ENFORCED,
  FOREIGN KEY (time_key)
    REFERENCES `metroeats_star.dim_time` (time_key) NOT ENFORCED,
  FOREIGN KEY (customer_key)
    REFERENCES `metroeats_star.dim_customer` (customer_key) NOT ENFORCED,
  FOREIGN KEY (restaurant_key)
    REFERENCES `metroeats_star.dim_restaurant` (restaurant_key) NOT ENFORCED,
  FOREIGN KEY (driver_key)
    REFERENCES `metroeats_star.dim_driver` (driver_key) NOT ENFORCED
);


-- Check: list every table and column that was created (screenshot this).
SELECT table_name, column_name, data_type, is_nullable, column_default
FROM   `metroeats_star.INFORMATION_SCHEMA.COLUMNS`
ORDER  BY table_name, ordinal_position;
