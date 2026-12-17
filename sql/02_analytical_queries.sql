-- =====================================================================
-- Final Project Milestone 3: analytical queries on the MetroEats star schema
-- Author:  Cheryl Mushangwe
-- Dialect: Google BigQuery (GoogleSQL)
-- Runs against the tables dbt built in dataset metroeats_dw
-- (run dbt snapshot and dbt run first).
--
-- The Milestone 1 rules no longer have to be typed into every query.
-- Status and category are already clean in the star, and the quantity 99 lines
-- already have a NULL net_amount, so SUM skips them. The only filter I still
-- write is order_status = 'Delivered'.
--
-- HOW TO RUN: run one query at a time and screenshot the result.
-- =====================================================================


-- =====================================================================
-- Q1. Ranking function (RANK) with a CTE
-- Business question: which restaurants lead delivered net revenue in their own
-- city, and how much of the city's revenue does each one take?
-- I partition by the restaurant's city on purpose. A restaurant in Austin
-- competes with other Austin restaurants for drivers and customers, not with
-- one in Boston, and Austin has 11 of the 42 locations, so a single national
-- ranking would mostly rank Austin. RANK (not ROW_NUMBER) lets two restaurants
-- with the same revenue share a place, and restaurant_id only orders the output.
-- =====================================================================

WITH restaurant_revenue AS (
  SELECT rest.city,
         rest.restaurant_id,
         rest.restaurant_name,
         rest.cuisine,
         COUNT(DISTINCT fact.order_id) AS delivered_orders,
         SUM(fact.net_amount)          AS net_revenue
  FROM   `metroeats_dw.fct_order_line` AS fact
  JOIN   `metroeats_dw.dim_restaurant` AS rest ON fact.restaurant_key = rest.restaurant_key
  WHERE  fact.order_status = 'Delivered'
  GROUP  BY rest.city, rest.restaurant_id, rest.restaurant_name, rest.cuisine
)
SELECT city,
       RANK() OVER (PARTITION BY city ORDER BY net_revenue DESC)            AS rank_in_city,
       restaurant_name,
       cuisine,
       delivered_orders,
       ROUND(net_revenue, 2)                                                AS net_revenue,
       ROUND(net_revenue / SUM(net_revenue) OVER (PARTITION BY city) * 100, 1)
                                                                            AS pct_of_city_revenue
FROM   restaurant_revenue
WHERE  TRUE
QUALIFY rank_in_city <= 3
ORDER  BY city, rank_in_city, restaurant_id;


-- =====================================================================
-- Q2. Running total and moving average (OVER with ORDER BY) with a CTE
-- Business question: how is delivered revenue building up over the year, and
-- what is the underlying monthly trend once month-to-month noise is smoothed?
-- The running total is partitioned by year on purpose, so it restarts each
-- January and reads as year-to-date revenue. The 3-month moving average is not
-- partitioned, so December 2024 and January 2025 still smooth across the new year.
-- February 2025 is a partial month (is_partial_month from dim_date), so I leave
-- it out of the moving average instead of letting 4 days of orders drag it down.
-- =====================================================================

WITH monthly AS (
  SELECT dt.year_num,
         dt.month_start_date              AS order_month,
         LOGICAL_OR(dt.is_partial_month)  AS is_partial_month,
         COUNT(DISTINCT fact.order_id)    AS delivered_orders,
         SUM(fact.net_amount)             AS net_revenue
  FROM   `metroeats_dw.fct_order_line` AS fact
  JOIN   `metroeats_dw.dim_date`       AS dt ON fact.date_key = dt.date_key
  WHERE  fact.order_status = 'Delivered'
  GROUP  BY dt.year_num, dt.month_start_date
)
SELECT order_month,
       is_partial_month,
       delivered_orders,
       ROUND(net_revenue, 2)                                                 AS net_revenue,
       ROUND(SUM(net_revenue) OVER (PARTITION BY year_num ORDER BY order_month
                                    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW), 2)
                                                                             AS ytd_net_revenue,
       IF(is_partial_month, NULL,
          ROUND(AVG(IF(is_partial_month, NULL, net_revenue))
                  OVER (ORDER BY order_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2))
                                                                             AS moving_avg_3_month
FROM   monthly
ORDER  BY order_month;


-- =====================================================================
-- Q3. LAG with a CTE, at order grain
-- Business question: how long do customers wait between delivered orders, and
-- do Gold members come back faster than Silver and Bronze members?
-- This question is about orders, not lines, so it reads fct_order. On
-- fct_order_line, an order with three lines would count as three "visits"
-- with 0 days between them.
-- LAG is partitioned by customer on purpose: the previous order has to be the
-- same customer's previous order, not whoever ordered just before.
-- Each customer's first order has no previous order, so its gap is NULL and
-- AVG skips it.
-- =====================================================================

WITH order_gaps AS (
  SELECT cust.loyalty_tier,
         cust.customer_id,
         ord.order_datetime,
         DATETIME_DIFF(ord.order_datetime,
                       LAG(ord.order_datetime) OVER (PARTITION BY cust.customer_id
                                                     ORDER BY ord.order_datetime, ord.order_id),
                       DAY)                                                  AS days_since_prev_order
  FROM   `metroeats_dw.fct_order`    AS ord
  JOIN   `metroeats_dw.dim_customer` AS cust ON ord.customer_key = cust.customer_key
  WHERE  ord.order_status = 'Delivered'
)
SELECT loyalty_tier,
       COUNT(DISTINCT customer_id)                                           AS customers,
       COUNT(*)                                                              AS delivered_orders,
       COUNT(days_since_prev_order)                                          AS repeat_orders,
       ROUND(AVG(days_since_prev_order), 1)                                  AS avg_days_between_orders,
       APPROX_QUANTILES(days_since_prev_order, 2 IGNORE NULLS)[OFFSET(1)]          AS median_days_between_orders
FROM   order_gaps
GROUP  BY loyalty_tier
ORDER  BY avg_days_between_orders;


-- =====================================================================
-- Check: the star returns the same delivered net revenue as Milestone 2
-- ($81,739.56 across all cuisines in query A2) and the same delivered orders (2,303).
-- =====================================================================

SELECT COUNT(DISTINCT order_id)  AS delivered_orders,
       ROUND(SUM(net_amount), 2) AS delivered_net_revenue
FROM   `metroeats_dw.fct_order_line`
WHERE  order_status = 'Delivered';
