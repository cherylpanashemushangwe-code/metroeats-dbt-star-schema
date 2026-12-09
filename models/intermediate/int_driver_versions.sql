-- Turns the snapshot into business-dated SCD Type 2 versions.
-- dbt_valid_from is the moment the snapshot ran, which is long after the 2024 and
-- 2025 orders. If I used it as the start of the first version, every order would
-- fall before every driver version and the as-of join would drop all of them.
-- So the first version of each driver starts at the earliest evidence that the
-- driver existed: the hire date, or the first order date when that is earlier.
-- This matters because 714 orders are dated before the driver's hire_date, and
-- drivers 13 and 26 were hired after the last order (Milestone 1 prediction).
-- Later versions start on the date the snapshot saw the change.

with snapshot_rows as (
    select * from {{ ref('snap_drivers') }}
),

first_orders as (
    select
        driver_id,
        min(date(order_datetime)) as first_order_date
    from {{ ref('stg_orders') }}
    group by driver_id
),

numbered as (
    select
        snapshot_rows.*,
        first_orders.first_order_date,
        row_number() over (
            partition by snapshot_rows.driver_id
            order by snapshot_rows.dbt_valid_from
        ) as version_no
    from snapshot_rows
    left join first_orders
        on snapshot_rows.driver_id = first_orders.driver_id
),

dated as (
    select
        *,
        case
            when version_no = 1
                then least(hire_date, coalesce(first_order_date, hire_date))
            else date(dbt_valid_from)
        end as effective_date
    from numbered
)

select
    driver_id,
    version_no,
    -- Type 1: the current name is shown on every version (a name fix rewrites history)
    first_value(driver_name) over (
        partition by driver_id
        order by dbt_valid_from desc
    )                                               as driver_name,
    vehicle_type,
    region,
    status,
    hire_date,
    first_order_date,
    effective_date,
    coalesce(
        date_sub(lead(effective_date) over (partition by driver_id order by dbt_valid_from),
                 interval 1 day),
        date '9999-12-31'
    )                                               as expiration_date,
    dbt_valid_to is null                            as is_current,
    dbt_valid_from,
    dbt_scd_id
from dated
