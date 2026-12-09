-- One row per restaurant location (42 rows, including 41 and 42 with no orders).
-- Cleaning from Milestone 1 profiling:
--   restaurant 41 is "nonna's kitchen " and 42 is "SAKURA HOUSE", so names that
--   are padded or all one case are trimmed and put in title case;
--   cuisine has a lowercase "sushi", and BBQ has to stay upper case;
--   is_active is stored as 1/0, so it is cast to a real BOOL.

select
    cast(restaurant_id as int64) as restaurant_id,
    case
        when restaurant_name != trim(restaurant_name)
          or restaurant_name = upper(restaurant_name)
          or restaurant_name = lower(restaurant_name)
        then initcap(trim(restaurant_name), ' ')
        else restaurant_name
    end                          as restaurant_name,
    case
        when upper(trim(cuisine)) = 'BBQ' then 'BBQ'
        else initcap(trim(cuisine))
    end                          as cuisine,
    cast(zip as string)          as zip,
    trim(city)                   as city,
    upper(trim(state))           as state,
    cast(commission_rate as numeric) as commission_rate,
    cast(is_active as int64) = 1 as is_active
from {{ source('metroeats', 'restaurants') }}
