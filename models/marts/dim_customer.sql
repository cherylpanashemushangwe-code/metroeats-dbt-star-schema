-- One row per customer (Type 1). City and state sit on the same row as the
-- customer, so the zip_codes table from Milestone 1 is flattened in, not snowflaked.
-- Reaching state took two joins in the 3NF design (orders_3nf to customers_3nf to
-- zip_codes) and four Milestone 2 queries needed it.

select
    row_number() over (order by customer_id)    as customer_key,
    customer_id,
    first_name,
    last_name,
    concat(first_name, ' ', last_name)          as full_name,
    email,
    phone,
    zip,
    city,
    state,
    loyalty_tier,
    signup_date,
    email is not null or phone is not null      as is_contactable,
    current_timestamp()                         as row_updated_at
from {{ ref('stg_customers') }}
