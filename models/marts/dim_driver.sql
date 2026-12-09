-- One row per driver version (SCD Type 2 on region, status and vehicle_type).
-- The surrogate key is numbered in the order versions were captured
-- (dbt_valid_from, then driver_id). On the first snapshot every driver gets the key
-- that matches their driver_id, and a later version gets the next free number,
-- so existing keys do not shift when history is added.

select
    row_number() over (order by dbt_valid_from, driver_id)  as driver_key,
    driver_id,
    driver_name,
    vehicle_type,
    region,
    status,
    hire_date,
    extract(year from hire_date)                            as hire_year,
    first_order_date,
    first_order_date < hire_date                            as is_hired_after_first_order,
    version_no,
    effective_date,
    expiration_date,
    is_current
from {{ ref('int_driver_versions') }}
