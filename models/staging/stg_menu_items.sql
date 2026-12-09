-- One row per menu item. menu_items already has the 5 clean categories, which is
-- why Milestone 1 takes the category from here and not from the orders extract.
-- restaurant_id is not carried forward: in orders, every item appears at more
-- than one restaurant (150 violations of item_id -> restaurant_id), so the
-- restaurant belongs to the order, not to the item.

select
    cast(item_id as int64)        as item_id,
    trim(item_name)               as item_name,
    initcap(trim(item_category))  as item_category,
    cast(base_price as numeric)   as base_price
from {{ source('metroeats', 'menu_items') }}
