-- One row per driver, current state only, from drivers_feed (a copy of the raw
-- drivers table that stands in for the daily HR export). snap_drivers reads this
-- model, so the casing is fixed here: a change from "Active" to "ACTIVE" must not
-- look like a real status change and open a new Type 2 version.

select
    cast(driver_id as int64)      as driver_id,
    trim(driver_name)             as driver_name,
    initcap(trim(vehicle_type))   as vehicle_type,
    initcap(trim(region))         as region,
    cast(hire_date as date)       as hire_date,
    initcap(trim(status))         as status
from {{ source('metroeats', 'drivers_feed') }}
