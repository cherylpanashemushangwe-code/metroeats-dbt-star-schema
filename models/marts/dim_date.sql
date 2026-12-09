-- One row per calendar day, covering every full year that has orders, plus an
-- Unknown row with key -1 (the same pattern I used for FlexFit).
-- is_partial_month flags the last month of data when the data stops before the
-- month ends. February 2025 has only 4 days of orders, and in Milestone 2 it
-- showed up as a 91.9% "drop" that was not a real decline.

with bounds as (
    select
        min(date(order_datetime)) as first_order_date,
        max(date(order_datetime)) as last_order_date
    from {{ ref('stg_orders') }}
),

days as (
    select calendar_date
    from bounds,
    unnest(generate_date_array(
        date_trunc(first_order_date, year),
        last_day(last_order_date, year)
    )) as calendar_date
)

select
    cast(format_date('%Y%m%d', days.calendar_date) as int64)   as date_key,
    days.calendar_date                                          as full_date,
    extract(dayofweek from days.calendar_date)                  as day_of_week_num,
    format_date('%A', days.calendar_date)                       as day_of_week_name,
    extract(dayofweek from days.calendar_date) in (1, 7)        as is_weekend,
    extract(isoweek from days.calendar_date)                    as week_of_year,
    extract(month from days.calendar_date)                      as month_num,
    format_date('%B', days.calendar_date)                       as month_name,
    date_trunc(days.calendar_date, month)                       as month_start_date,
    extract(quarter from days.calendar_date)                    as quarter_num,
    extract(year from days.calendar_date)                       as year_num,
    date_trunc(days.calendar_date, month) = date_trunc(bounds.last_order_date, month)
        and bounds.last_order_date < last_day(bounds.last_order_date, month)
                                                                as is_partial_month
from days
cross join bounds

union all

select
    -1, null, null, 'Unknown', null, null, null, 'Unknown', null, null, null, null
