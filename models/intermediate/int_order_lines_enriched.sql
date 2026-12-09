-- The main reshaping step: each order line gets its order header (date, hour,
-- customer, restaurant, driver, status, payment), and the Milestone 1 money rules
-- are applied once, here, instead of in every query:
--   quantity 99 is a missing-value code (Observation 1), so quantity becomes NULL
--   and the line's money columns become NULL too. The row itself is kept, so line
--   and order counts stay complete;
--   a NULL discount means no discount (the rule used in every Milestone 2 query).
-- One row per (order_id, line_no), 5,008 rows. The inner join to orders cannot
-- add rows because order_id is unique in stg_orders (tested in staging.yml).

with lines as (
    select * from {{ ref('stg_order_lines') }}
),

orders as (
    select * from {{ ref('stg_orders') }}
),

joined as (
    select
        lines.order_id,
        lines.line_no,
        orders.order_datetime,
        date(orders.order_datetime)                 as order_date,
        extract(hour from orders.order_datetime)    as order_hour,
        orders.customer_id,
        orders.restaurant_id,
        orders.driver_id,
        lines.item_id,
        orders.order_status,
        orders.payment_method,
        lines.unit_price,
        lines.quantity_raw,
        lines.quantity_raw = 99                     as is_quantity_missing,
        nullif(lines.quantity_raw, 99)              as quantity,
        coalesce(lines.discount_raw, 0)             as discount_clean
    from lines
    inner join orders
        on lines.order_id = orders.order_id
)

select
    order_id,
    line_no,
    order_datetime,
    order_date,
    order_hour,
    customer_id,
    restaurant_id,
    driver_id,
    item_id,
    order_status,
    payment_method,
    unit_price,
    quantity_raw,
    is_quantity_missing,
    quantity,
    unit_price * quantity                                    as gross_amount,
    if(is_quantity_missing, null, discount_clean)            as discount_amount,
    unit_price * quantity - if(is_quantity_missing, null, discount_clean)
                                                             as net_amount
from joined
