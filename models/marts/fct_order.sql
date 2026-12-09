-- Grain: one row per customer order (2,600 rows). This is the companion fact my
-- Milestone 2 evolution note predicted. Tip is recorded once per order, so it can
-- only be summed at this grain. Summing it over lines gave $12,702.50 instead of
-- the real $6,587.50 in Milestone 1.
-- The dimension keys are taken from fct_order_line, so both facts always point at
-- the same customer, restaurant, driver version, date and hour.

with lines as (
    select * from {{ ref('fct_order_line') }}
),

orders as (
    select order_id, tip_amount from {{ ref('stg_orders') }}
),

order_totals as (
    select
        order_id,
        any_value(date_key)          as date_key,
        any_value(time_key)          as time_key,
        any_value(customer_key)      as customer_key,
        any_value(restaurant_key)    as restaurant_key,
        any_value(driver_key)        as driver_key,
        any_value(order_status)      as order_status,
        any_value(payment_method)    as payment_method,
        any_value(order_datetime)    as order_datetime,
        count(*)                     as line_count,
        countif(is_quantity_missing) as missing_quantity_line_count,
        sum(quantity)                as item_quantity,
        sum(net_amount)              as order_net_amount
    from lines
    group by order_id
)

select
    order_totals.order_id,
    order_totals.date_key,
    order_totals.time_key,
    order_totals.customer_key,
    order_totals.restaurant_key,
    order_totals.driver_key,
    order_totals.order_status,
    order_totals.payment_method,
    order_totals.order_datetime,
    order_totals.line_count,
    order_totals.missing_quantity_line_count,
    order_totals.item_quantity,
    order_totals.order_net_amount,
    orders.tip_amount,
    orders.tip_amount is not null    as is_tip_recorded
from order_totals
inner join orders
    on order_totals.order_id = orders.order_id
