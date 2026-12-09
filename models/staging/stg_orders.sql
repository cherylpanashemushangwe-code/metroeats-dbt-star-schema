-- One row per order (order header) from my Milestone 1 3NF table.
-- Clean, rename and cast only: status and payment method are standardized by
-- case again here, so the warehouse does not depend on the 3NF step having done it.

select
    cast(order_id as int64)          as order_id,
    cast(order_datetime as datetime) as order_datetime,
    cast(customer_id as int64)       as customer_id,
    cast(restaurant_id as int64)     as restaurant_id,
    cast(driver_id as int64)         as driver_id,
    lower(trim(payment_method))      as payment_method,
    initcap(trim(order_status))      as order_status,
    cast(tip as numeric)             as tip_amount
from {{ source('metroeats', 'orders_3nf') }}
