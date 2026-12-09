# MetroEats star schema in dbt (BigQuery)

ALY 6000 Final Project, Milestone 3. Cheryl Mushangwe.

This project turns my Milestone 1 tables for the MetroEats food-delivery data into a
star schema in BigQuery.

## Layers

| Folder | What it holds | Materialized as |
|---|---|---|
| `models/staging` | one `stg_` model per source table, clean, rename and cast only | views |
| `models/intermediate` | `int_order_lines_enriched` (lines joined to their order, quantity 99 and discount rules) and `int_driver_versions` (snapshot turned into dated SCD Type 2 versions) | views |
| `models/marts` | `fct_order_line`, `fct_order`, `dim_date`, `dim_time`, `dim_customer`, `dim_restaurant`, `dim_item`, `dim_driver` | tables |
| `snapshots` | `snap_drivers`, SCD Type 2 history of driver region, status and vehicle type (check strategy) | snapshot table |
| `tests` | three singular tests: fact reconciles to staging, driver versions do not overlap, tips are not double counted | |

## Grain

* `fct_order_line`: one row per item line on one customer order (5,008 rows).
* `fct_order`: one row per order (2,600 rows). Tip lives here because it is recorded once per order.

## Sources

BigQuery dataset `metroeats`: `orders_3nf`, `order_lines_3nf`, `customers`, `restaurants`,
`menu_items` and `drivers_feed` (a copy of `drivers` that the SCD Type 2 demo changes).

## Run

```
dbt debug
dbt run --select staging
dbt snapshot
dbt run
dbt test
```

The snapshot reads `stg_drivers`, so the staging views are built first. `dbt build` runs all of it in DAG order in one command. The lineage graph is in `dbt docs generate` then `dbt docs serve`.
