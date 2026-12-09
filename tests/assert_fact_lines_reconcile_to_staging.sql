-- Custom (singular) test: the star must hold exactly the lines and revenue that
-- staging holds. It returns a row, and so fails, if fct_order_line has more or
-- fewer lines than stg_order_lines, or if delivered net revenue differs.
-- Why it matters: a fan-out in any of the six dimension joins (two driver versions
-- valid on one date, a duplicated customer) adds rows and inflates net_amount; a
-- broken join drops rows. Either way the Milestone 2 total of $81,739.56 in
-- delivered net revenue would no longer match, and every dashboard built on the
-- star would disagree with the numbers already reported.

with staging_side as (
    select
        count(*) as line_count,
        sum(case
                when initcap(o.order_status) = 'Delivered' and l.quantity_raw != 99
                then l.unit_price * l.quantity_raw - coalesce(l.discount_raw, 0)
            end) as delivered_net_amount
    from {{ ref('stg_order_lines') }} as l
    inner join {{ ref('stg_orders') }} as o
        on l.order_id = o.order_id
),

fact_side as (
    select
        count(*) as line_count,
        sum(case when order_status = 'Delivered' then net_amount end) as delivered_net_amount
    from {{ ref('fct_order_line') }}
)

select
    staging_side.line_count           as staging_lines,
    fact_side.line_count              as fact_lines,
    staging_side.delivered_net_amount as staging_revenue,
    fact_side.delivered_net_amount    as fact_revenue
from staging_side
cross join fact_side
where staging_side.line_count != fact_side.line_count
   or staging_side.delivered_net_amount != fact_side.delivered_net_amount
