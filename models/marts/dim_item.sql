-- One row per menu item (Type 1). Category comes from menu_items, which already
-- has the 5 clean values, so no query has to repeat INITCAP(LOWER(item_category)).

select
    row_number() over (order by item_id)        as item_key,
    item_id,
    item_name,
    item_category,
    base_price,
    case
        when base_price < 8  then 'Under $8'
        when base_price < 15 then '$8 to $14.99'
        else '$15 and up'
    end                                         as price_band,
    item_category = 'Drink'                     as is_beverage,
    current_timestamp()                         as row_updated_at
from {{ ref('stg_menu_items') }}
