-- One row per order line, keyed by (order_id, line_no) as in Milestone 1.
-- quantity is renamed quantity_raw on purpose: it still holds the 99 code.
-- The rule that turns 99 into "unknown" is a business rule, so it lives in
-- int_order_lines_enriched, not here.

select
    cast(order_id as int64)    as order_id,
    cast(line_no as int64)     as line_no,
    cast(item_id as int64)     as item_id,
    cast(unit_price as numeric) as unit_price,
    cast(quantity as int64)    as quantity_raw,
    cast(discount as numeric)  as discount_raw
from {{ source('metroeats', 'order_lines_3nf') }}
