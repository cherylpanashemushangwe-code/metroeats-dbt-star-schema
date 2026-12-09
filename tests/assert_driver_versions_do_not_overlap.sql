-- Custom (singular) test for the SCD Type 2 driver dimension.
-- It returns a row, and so fails, for any driver that has
--   (a) no current version or more than one current version, or
--   (b) two versions whose effective dates overlap.
-- Why it matters: fct_order_line finds the driver with
-- "order_date between effective_date and expiration_date". If two versions
-- overlap, an order on the overlapping day matches both, the line is duplicated,
-- and that driver's deliveries and revenue are counted twice in the regional report.
-- If no version is current, new orders from that driver get no driver_key.

with current_check as (
    select
        driver_id,
        'current versions = ' || cast(countif(is_current) as string) as problem
    from {{ ref('dim_driver') }}
    group by driver_id
    having countif(is_current) != 1
),

overlap_check as (
    select
        a.driver_id,
        'versions ' || cast(a.driver_key as string) || ' and '
            || cast(b.driver_key as string) || ' overlap' as problem
    from {{ ref('dim_driver') }} as a
    inner join {{ ref('dim_driver') }} as b
        on  a.driver_id = b.driver_id
        and a.driver_key < b.driver_key
        and a.effective_date <= b.expiration_date
        and b.effective_date <= a.expiration_date
)

select * from current_check
union all
select * from overlap_check
