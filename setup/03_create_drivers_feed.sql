-- =====================================================================
-- Final Project Milestone 3: one-time setup before the first dbt run
-- Author:  Cheryl Mushangwe
--
-- drivers_feed stands in for the daily driver export from HR. The dbt
-- snapshot reads it, and the SCD Type 2 demo changes it, so the original
-- drivers table (used by Milestones 1 and 2) is never touched.
-- Run once.
-- =====================================================================

CREATE OR REPLACE TABLE `metroeats.drivers_feed` AS
SELECT driver_id, driver_name, vehicle_type, region, hire_date, status
FROM   `metroeats.drivers`;

SELECT COUNT(*) AS drivers_feed_rows      -- expect 30
FROM   `metroeats.drivers_feed`;
