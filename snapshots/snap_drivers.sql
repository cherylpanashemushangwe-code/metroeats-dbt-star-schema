{#
  SCD Type 2 history for drivers.
  The source only keeps each driver's current state, so this snapshot is what
  builds the history: every time dbt snapshot runs, it compares region, status
  and vehicle_type with the last stored version. If one of them changed, the old
  row is closed (dbt_valid_to is filled in) and a new row is opened.
  strategy = check, because drivers_feed has no reliable updated_at column.
  unique_key = driver_id, the natural key: one driver can have many versions.
  driver_name and hire_date are left out of check_cols on purpose: a name fix is
  a Type 1 correction and hire_date never changes (Type 0).
#}

{% snapshot snap_drivers %}

{{
    config(
        target_schema=target.schema,
        unique_key='driver_id',
        strategy='check',
        check_cols=['region', 'status', 'vehicle_type']
    )
}}

select
    driver_id,
    driver_name,
    vehicle_type,
    region,
    hire_date,
    status
from {{ ref('stg_drivers') }}

{% endsnapshot %}
