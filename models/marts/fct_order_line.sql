-- Grain: one row per item line on one customer order, as placed in the app.
-- 5,008 rows, keyed by (order_id, line_no). order_id and line_no are degenerate
-- dimensions: they identify the order but have no table of their own.
-- order_status and payment_method are kept on the fact as degenerate attributes.
-- The driver key is an as-of join: the driver version whose effective dates
-- contain the order date. Every other dimension is Type 1 and joins on its
-- natural key. Tip is not here: it is an order-level amount (see fct_order).

with lines as (
    select * from {{ ref('int_order_lines_enriched') }}
),

customers as (
    select customer_key, customer_id from {{ ref('dim_customer') }}
),

restaurants as (
    select restaurant_key, restaurant_id from {{ ref('dim_restaurant') }}
),

items as (
    select item_key, item_id from {{ ref('dim_item') }}
),

drivers as (
    select driver_key, driver_id, effective_date, expiration_date
    from {{ ref('dim_driver') }}
),

dates as (
    select date_key, full_date from {{ ref('dim_date') }}
)

select
    concat(cast(lines.order_id as string), '-', cast(lines.line_no as string))
                                                    as order_line_id,
    lines.order_id,
    lines.line_no,
    coalesce(dates.date_key, -1)                    as date_key,
    lines.order_hour                                as time_key,
    customers.customer_key,
    restaurants.restaurant_key,
    items.item_key,
    drivers.driver_key,
    lines.order_status,
    lines.payment_method,
    lines.order_datetime,
    lines.unit_price,
    lines.quantity,
    lines.is_quantity_missing,
    lines.gross_amount,
    lines.discount_amount,
    lines.net_amount,
    1                                               as line_count
from lines
left join dates
    on lines.order_date = dates.full_date
left join customers
    on lines.customer_id = customers.customer_id
left join restaurants
    on lines.restaurant_id = restaurants.restaurant_id
left join items
    on lines.item_id = items.item_id
left join drivers
    on lines.driver_id = drivers.driver_id
   and lines.order_date between drivers.effective_date and drivers.expiration_date
