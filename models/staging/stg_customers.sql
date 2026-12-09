-- One row per customer from the raw customers table. I use the raw table
-- instead of customers_3nf because it also has loyalty_tier, phone and signup_date.

select
    cast(customer_id as int64)    as customer_id,
    trim(first_name)              as first_name,
    trim(last_name)               as last_name,
    lower(trim(email))            as email,
    trim(phone)                   as phone,
    cast(zip as string)           as zip,
    trim(city)                    as city,
    upper(trim(state))            as state,
    initcap(trim(loyalty_tier))   as loyalty_tier,
    cast(signup_date as date)     as signup_date
from {{ source('metroeats', 'customers') }}
