-- One row per restaurant location (Type 1). brand_name flattens the brand out of
-- the name ("Leafy Co #5" becomes "Leafy Co"), since profiling found 42 locations
-- but only 10 brands. Brand stays an attribute here instead of a separate table.

select
    row_number() over (order by restaurant_id)                 as restaurant_key,
    restaurant_id,
    restaurant_name,
    trim(regexp_replace(restaurant_name, r'\s*#\d+$', ''))     as brand_name,
    cuisine,
    zip,
    city,
    state,
    commission_rate,
    is_active,
    current_timestamp()                                        as row_updated_at
from {{ ref('stg_restaurants') }}
