-- =====================================================================
-- Final Project Milestone 3: SCD Type 2 change on dim_driver
-- Author:  Cheryl Mushangwe
--
-- Business scenario: driver 22, Zoe Carter, transfers from the North region to
-- the East region. North is the smallest region (3 drivers: 1, 5 and 22), so
-- where her past deliveries are counted moves North's numbers a lot.
--
-- Order of steps (the full commands are in 00_START_HERE.md):
--   STEP A  dbt run -s staging, dbt snapshot, dbt run   (first load, 30 driver versions)
--   STEP B  run the "before" query below and screenshot it
--   STEP C  run the UPDATE below (the HR export now says East)
--   STEP D  dbt snapshot, dbt run, dbt test   (the snapshot closes the North row
--           and opens an East row)
--   STEP E  run the "after" query and the two report queries, screenshot each
-- =====================================================================


-- STEP B (and again in STEP E): driver 22's rows in the Type 2 dimension
SELECT driver_key, driver_id, driver_name, region, status, vehicle_type,
       version_no, effective_date, expiration_date, is_current
FROM   `metroeats_dw.dim_driver`
WHERE  driver_id = 22
ORDER  BY version_no;


-- STEP C: the change arrives in the source
UPDATE `metroeats.drivers_feed`
SET    region = 'East'
WHERE  driver_id = 22;


-- STEP E: the reporting consequence.
-- Type 2 (what the star does): each delivery is counted in the region the
-- driver belonged to on the order date, through the as-of driver_key.
SELECT drv.region,
       COUNT(DISTINCT fact.order_id) AS delivered_orders,
       ROUND(SUM(fact.net_amount), 2) AS net_revenue
FROM   `metroeats_dw.fct_order_line` AS fact
JOIN   `metroeats_dw.dim_driver`     AS drv ON fact.driver_key = drv.driver_key
WHERE  fact.order_status = 'Delivered'
GROUP  BY drv.region
ORDER  BY drv.region;

-- What Type 1 would have reported: every delivery is moved to the driver's
-- CURRENT region, so all of Zoe Carter's 2024 North deliveries now count as East.
SELECT cur.region,
       COUNT(DISTINCT fact.order_id) AS delivered_orders,
       ROUND(SUM(fact.net_amount), 2) AS net_revenue
FROM   `metroeats_dw.fct_order_line` AS fact
JOIN   `metroeats_dw.dim_driver`     AS drv ON fact.driver_key = drv.driver_key
JOIN   `metroeats_dw.dim_driver`     AS cur ON drv.driver_id  = cur.driver_id
                                           AND cur.is_current
WHERE  fact.order_status = 'Delivered'
GROUP  BY cur.region
ORDER  BY cur.region;
