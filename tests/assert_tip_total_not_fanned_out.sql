-- Custom (singular) test: total tips in fct_order must equal total tips in the
-- source orders. It returns a row, and so fails, if they differ.
-- Why it matters: tip is recorded once per order. In Milestone 1, summing tip over
-- order lines gave $12,702.50 instead of the real $6,587.50, because an order with
-- two lines carried its tip twice. This test fails if fct_order ever drifts back to
-- line grain and the tip-by-payment-method report starts doubling tips.

with source_total as (
    select sum(tip_amount) as tip_total from {{ ref('stg_orders') }}
),

fact_total as (
    select sum(tip_amount) as tip_total from {{ ref('fct_order') }}
)

select
    source_total.tip_total as source_tip_total,
    fact_total.tip_total   as fact_tip_total
from source_total
cross join fact_total
where source_total.tip_total != fact_total.tip_total
