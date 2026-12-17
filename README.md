# MetroEats Order Fulfillment Warehouse (BigQuery, dbt, Power BI)

ALY 6600 Data Warehousing and Querying, Final Project. Cheryl Mushangwe.

This repository takes a raw, messy export from MetroEats, a food-delivery marketplace,
and turns it into a tested star schema in Google BigQuery with dbt, then a Power BI
dashboard that reads only the star. It is the end of a four-milestone trail:

| Milestone | What I built | Where it lives here |
|---|---|---|
| 1 | Profiling of the raw export and a 3NF design | `setup/02_build_3nf_tables.sql` |
| 2 | Analytical SQL against the 3NF tables | totals reused as test targets |
| 3 | Star schema, dbt pipeline, SCD Type 2 on drivers | `models/`, `snapshots/`, `tests/`, `sql/` |
| 4 | Dashboard over the star | `dashboard/` |

The business question running through all of it: **where should MetroEats act next to
protect delivered revenue: in its restaurant mix, its driver network or its loyalty program?**

---

## Contents

1. [Data sources](#1-data-sources)
2. [Dimensional model](#2-dimensional-model)
3. [SCD decisions](#3-scd-decisions)
4. [dbt pipeline and DAG](#4-dbt-pipeline-and-dag)
5. [Testing strategy](#5-testing-strategy)
6. [Dashboard](#6-dashboard)
7. [Assumptions and limitations](#7-assumptions-and-limitations)
8. [Setup: run the project from scratch](#8-setup-run-the-project-from-scratch)
9. [Repository layout](#9-repository-layout)

---

## 1. Data sources

Five CSV files exported from the MetroEats transactional system (course dataset, in
`setup/data`). The export covers orders from January 2024 to 2025-02-04.

| File | BigQuery table | Grain | Rows |
|---|---|---|---|
| `fp_orders.csv` | `metroeats.orders` | one row per order line, with customer, restaurant and item details copied onto every line | 5,011 |
| `fp_customers.csv` | `metroeats.customers` | one row per customer | 200 |
| `fp_restaurants.csv` | `metroeats.restaurants` | one row per restaurant location | 42 |
| `fp_menu_items.csv` | `metroeats.menu_items` | one row per menu item | 150 |
| `fp_drivers.csv` | `metroeats.drivers` | one row per driver, current state only | 30 |

Profiling in Milestone 1 found the problems that shaped every later design decision:

* **`quantity = 99` is a missing-value code, not a bulk order.** Quantity only takes the
  values 1, 2, 3 and 99. The 62 lines coded 99 carry 46.8% of raw line revenue, so leaving
  them in would nearly double every revenue figure.
* **Tip is an order-level amount stored on every line.** Summing it over lines gives
  $12,702.50 instead of the real $6,587.50.
* **Categorical values have several spellings.** `item_category` has 15 spellings for
  5 values, `order_status` 5 for 2, `payment_method` 5 for 3, and `cuisine` has a stray
  lowercase "sushi".
* **`order_id + item_id` is not a key.** 20 orders contain the same item on two lines, so
  the key is `(order_id, line_no)`.
* **Driver history is missing.** The drivers table keeps only today's status and region,
  714 orders (27.5%) are dated before the driver's `hire_date`, and drivers 13 and 26 were
  hired after the last order.

The dbt sources are the Milestone 1 3NF tables `orders_3nf` (2,600) and
`order_lines_3nf` (5,008), the raw `customers`, `restaurants` and `menu_items`, and
`drivers_feed`, a copy of `drivers` that plays the role of the daily HR export so the
SCD Type 2 demo can change it without touching the original.

---

## 2. Dimensional model

Designed with the four Kimball steps: business process, grain, dimensions, facts.

* **Business process:** order fulfillment. A customer checks out at one restaurant,
  the system writes one order header and one line per item, and a driver delivers or the
  order is cancelled.
* **Grain of the main fact:** one row per item line on one customer order.

![Star schema ERD](docs/erd.png)

### Facts

| Table | Grain | Rows | Measures |
|---|---|---|---|
| `fct_order_line` | one row per order line | 5,008 | `quantity`, `gross_amount`, `discount_amount`, `net_amount`, `line_count` (fully additive); `unit_price` (non-additive) |
| `fct_order` | one row per order | 2,600 | `tip_amount`, `order_net_amount`, `item_quantity`, `line_count` (fully additive) |

`fct_order` exists because tip does not fit the line grain. It takes its dimension keys
from `fct_order_line`, so both facts always agree on who, where and when.
`order_id` and `line_no` are degenerate dimensions; `order_status` and `payment_method`
stay on the facts as degenerate attributes because they have only 2 and 3 values.

### Dimensions

| Table | Rows | SCD | Notes |
|---|---|---|---|
| `dim_customer` | 200 | Type 1 | city and state flattened in (the 3NF `zip_codes` table is gone) |
| `dim_restaurant` | 42 | Type 1 | `brand_name` pulled out of the location name (42 locations, 10 brands) |
| `dim_item` | 150 | Type 1 | clean category from `menu_items`, `price_band` |
| `dim_driver` | 30 (31 after the SCD demo) | **Type 2** | one row per driver version, `effective_date`, `expiration_date`, `is_current` |
| `dim_date` | 732 (731 days + Unknown) | Type 0 | every day of 2024 and 2025 plus an Unknown row (-1); `is_partial_month` |
| `dim_time` | 24 | Type 0 | one row per hour; `daypart`, `is_late_night` |

### Why this grain and not another

* **Order grain (2,600 rows)** would hold tip naturally but loses the item, so revenue by
  category, top items per category and the size of the quantity 99 error by category
  (Dessert alone carried $37,560.60 of it) could not be answered.
* **Restaurant-day grain** also loses the customer and the driver: no customer ranking,
  no loyalty analysis, no regional driver report.
* **Unit grain** adds rows with no new information and would turn the 62 lines coded 99
  into thousands of fake units.
* **Status event grain** (placed, picked up, delivered) would answer delivery-time
  questions, but the export has no event timestamps.

### Star versus the Milestone 1 3NF design

The star merges the order header into the line and flattens hierarchies, so every
question is one join per dimension and the case cleaning is done once. The price is
redundancy: `order_status` now sits on 5,008 lines instead of 2,600 orders. That is safe
only because dbt rebuilds the star from the 3NF tables on every run and the tests prove
nothing fanned out. 3NF stays the right design for the ordering system; the star is the
right design for reporting on top of it.

---

## 3. SCD decisions

| Dimension | Attribute | Type | Reason |
|---|---|---|---|
| `dim_driver` | `region` | **2** | a transfer must not move past deliveries to the new region; the regional delivery report decides driver staffing |
| `dim_driver` | `status` | **2** | Active or Inactive at the time of the order is what the inactive-driver share (Milestone 2 query A7) needs |
| `dim_driver` | `vehicle_type` | **2** | delivery comparisons by vehicle need the vehicle used on that order |
| `dim_driver` | `driver_name` | 1 | a name fix is a correction; the model copies the current name onto every version |
| `dim_driver` | `driver_id`, `hire_date` | 0 | identity and hire date never change |
| `dim_customer` | `customer_id`, `signup_date` | 0 | identity and the recorded signup date are facts about the past |
| `dim_customer` | names, email, phone | 1 | corrections or contact updates; reports want current contact details |
| `dim_customer` | `zip`, `city`, `state` | 1 | customer to zip held with no violations, so no customer moved; the one Round Rock conflict was a typo, and typos are overwritten |
| `dim_customer` | `loyalty_tier` | 1 | the source keeps only the current tier with no dates; first candidate for Type 2 |
| `dim_restaurant` | name, `brand_name`, `cuisine`, location | 1 | fixes such as "SAKURA HOUSE" and lowercase "sushi" are corrections every past order should show; a restaurant that moves gets a new id |
| `dim_restaurant` | `commission_rate` | 1 | no measure uses it yet; it becomes Type 2 (or is stored on the fact) if commission revenue is added |
| `dim_restaurant` | `is_active` | 1 | answers "is this restaurant on the platform today"; all 11 inactive restaurants still have orders, which stay where they are |
| `dim_item` | name, category, `base_price`, `price_band` | 1 | the price actually paid is on the fact as `unit_price`, so price history already lives in the fact |
| `dim_date`, `dim_time` | all | 0 | the calendar and the clock do not change |

**How Type 2 is built.** `snapshots/snap_drivers.sql` uses the `check` strategy on
`region`, `status` and `vehicle_type`, because the feed has no reliable `updated_at`.
Each `dbt snapshot` compares the feed with the last stored version and, when one of the
three columns changed, closes the old row and opens a new one.
`stg_drivers` fixes casing before the snapshot reads it, so "Active" to "ACTIVE" never
opens a fake version.

**The hardest decision: when does the first version start?** `dbt_valid_from` is the
moment the snapshot ran, long after the 2024 orders, so using it would drop every order
from the as-of join. I compared three options:

| Option | Result |
|---|---|
| start at `hire_date` | drops the 714 orders dated before the hire date; South loses the most (219 delivered orders) |
| start at a fixed early date such as 1900-01-01 | keeps every order but hides the data problem |
| **start at the earliest evidence: `hire_date` or first order date, whichever is earlier** | keeps every order and is a date I can explain (chosen) |

`int_driver_versions` applies this rule; later versions start on the date the snapshot saw
the change. `fct_order_line` finds the driver with an as-of join
(`order_date between effective_date and expiration_date`).

**Demonstrated consequence.** In the demo (`sql/03_scd2_change_demo.sql`) driver 22,
Zoe Carter, moves from North to East. With Type 2, North keeps 229 delivered orders and
$8,251.28. If region were Type 1, North would drop to 138 orders and $4,695.38: 91 orders
and $3,555.90 (about 40% of North's history) would move to a region where they never
happened. Company totals stay at 2,303 orders and $81,739.56 either way, which is exactly
why the error would go unnoticed.

---

## 4. dbt pipeline and DAG

Tested with dbt-core 1.12.8 and dbt-bigquery 1.12.5 on Python 3.13.

| Layer | Models | Materialized | Job |
|---|---|---|---|
| sources | 6 tables in `metroeats` | | declared in `models/staging/staging.yml` |
| staging | `stg_orders`, `stg_order_lines`, `stg_customers`, `stg_restaurants`, `stg_menu_items`, `stg_drivers` | views | clean, rename and cast only |
| snapshot | `snap_drivers` | snapshot table | SCD Type 2 history of drivers |
| intermediate | `int_order_lines_enriched`, `int_driver_versions` | views | business rules applied once: quantity 99 becomes NULL with NULL money columns, NULL discount means 0; driver versions dated |
| marts | 6 dimensions, `fct_order_line`, `fct_order` | tables | the star schema the dashboard reads |

16 models, 1 snapshot, 35 tests. Every model reads its input with `source()` or `ref()`,
so dbt works out the build order itself.

![dbt lineage graph](docs/dbt_dag.png)

Reading the DAG left to right: the six sources feed staging; `stg_drivers` feeds the
snapshot, which feeds `int_driver_versions` and then `dim_driver`; `stg_orders` and
`stg_order_lines` feed `int_order_lines_enriched`; all dimensions feed `fct_order_line`,
which feeds `fct_order`. `dim_time` has no parent because it is generated from the hours
0 to 23. The three singular tests sit at the end.

**Where the business rules live and why.** Staging only cleans, so a staging view can be
compared row for row with its source. The quantity 99 rule and the discount rule are
business decisions, so they live in one intermediate model instead of being repeated in
every query. In Milestone 2 almost every query carried `LOWER()`, `INITCAP()` and
`quantity <> 99`; against the star the only rule left is `order_status = 'Delivered'`.

---

## 5. Testing strategy

Every test description in `staging.yml`, `marts.yml` and `tests/` names the report that
would break if the test failed. A test I cannot tie to a broken report is not worth keeping.

| Kind | Where | What it protects |
|---|---|---|
| `unique` + `not_null` on every surrogate key and on `fct_order_line.order_line_id` | marts | the grain. A duplicate key on any join doubles revenue in every report sliced by that dimension |
| `unique` on `stg_orders.order_id` and `stg_customers.customer_id` | staging | the joins in the intermediate layer cannot fan out |
| `relationships` from fact keys to `dim_driver` and `dim_customer` | marts | no orphan keys, so regional and city totals add up to the company total |
| `not_null` on `fct_order_line.driver_key` | marts | the as-of join found a driver version for every order (this is what would fail with the `hire_date` start rule) |
| `accepted_values` on status, payment method, cuisine, category, driver status | marts | a new spelling such as "DELIVERED" cannot silently fall out of delivered revenue or split a group in two |
| `assert_fact_lines_reconcile_to_staging` | tests/ | the star holds exactly 5,008 lines and $81,739.56 of delivered net revenue, the Milestone 2 total |
| `assert_driver_versions_do_not_overlap` | tests/ | each driver has exactly one current version and no overlapping dates, so the as-of join returns one row |
| `assert_tip_total_not_fanned_out` | tests/ | tips in `fct_order` equal source tips ($6,587.50), never the line-grain $12,702.50 |

All 35 tests passed on the first build and again after the SCD Type 2 change.

---

## 6. Dashboard

Power BI project: `dashboard/MetroEats_Fulfillment_Dashboard.pbip`. It is saved in the
Power BI Project format (text files for the report and the model), so every page, visual
and measure is readable and versioned in Git.

It connects to BigQuery in Import mode and loads **only** the eight tables in
`metroeats_dw` (two facts, six dimensions). No raw or 3NF table is loaded. The model has
11 relationships, each one dimension row to many fact rows, single direction, on the
surrogate keys. The two facts never join each other; they share dimensions, so tip stays
at order grain and is never double counted.

![Power BI model view](dashboard/screenshots/pbi_model.png)

The dashboard tells one story in four pages. Each page states its business question in
the header and ends with a "So what / Next" line that hands off to the next page.
Slicers are dimension attributes, chosen for each page's question:

| Page | Business question | Slicers | Main visuals |
|---|---|---|---|
| 1. Business health | How much delivered revenue does MetroEats make, and is it growing? | Year, City | KPI cards (delivered net revenue $81,739.56, delivered orders 2,303, average order value $35.49, cancellation rate 11.4%, tips $6,587.50); monthly delivered revenue and cancellation rate, with the partial February 2025 left out through `is_partial_month` |
| 2. Where revenue comes from | Which cuisines and restaurants drive delivered revenue within each city? | City, Cuisine | revenue by cuisine (Salads first); restaurants ranked inside their city with share of city revenue (Spice Route #4 holds 41.1% of Chicago); revenue by item category |
| 3. Driver network | Which region is most exposed on driver capacity? | Year, City | delivered orders by the driver region valid on the order date (SCD Type 2, North keeps 229); share of deliveries by drivers inactive today (West 45.6%, Central 41.9%); workload per active driver |
| 4. Loyalty | Do loyalty tiers bring customers back faster? | City, Driver region | average and median days between delivered orders by tier; revenue per customer by tier; takeaway and recommended action |
| 5. Data checks | Does the dashboard match the totals the dbt tests protect? | none | $81,739.56, 2,303, $6,587.50 and 62 coded lines |

![Page 1](dashboard/screenshots/page1_business_health.png)
![Page 4](dashboard/screenshots/page4_loyalty.png)

**Highlighted insight.** Gold members wait the longest between delivered orders
(32.8 days on average, median 24) against Silver (31.0, 21) and Bronze (30.1, 22), and
they do not spend more per customer than Silver ($402.84 against $423.09). Revenue is
flat month to month, so growth has to come from order frequency, and the tiers are not
producing it. **Recommended action:** test a Gold perk that rewards frequency, and add
active drivers in West before pushing more demand.

**Measures** (in the `_Measures` table) are built from additive parts, so ratios stay
correct under any slicer: Delivered Net Revenue, Delivered Orders, Avg Order Value,
Cancellation Rate, Total Tips, Share of City Revenue, Share by Drivers Inactive Today,
Active Drivers Today, Delivered Orders per Active Driver, Customers Ordering, Revenue per
Customer, and Avg and Median Days Between Orders. Days between orders comes from a
calculated column on `fct_order` that finds each customer's previous delivered order, the
DAX version of the LAG query in Milestone 3.

All page screenshots are in `dashboard/screenshots`.

---

## 7. Assumptions and limitations

Each item names the weakness and what it does to the numbers.

1. **Driver history before the first snapshot cannot be rebuilt.** The source had already
   overwritten it. The 10 drivers who are Inactive today have one version that says
   Inactive for their whole past, so "share of deliveries by inactive drivers" on page 3
   measures today's status, not status at the time of the order. Type 2 protects the
   future, not the past.
2. **New versions start when the snapshot saw the change, not when it happened.** The
   feed has no change date, so a transfer is dated to the next snapshot run, recorded in
   UTC (the demo version started 2026-12-09 although I ran it on the evening of
   December 8 in Boston). Orders between the real move and the snapshot are credited to
   the old region.
3. **The first version is back-dated to the earliest evidence.** This is an assumption,
   not a fact. If a driver's first order before their hire date is a data error, those
   orders are still credited to that driver.
4. **The 62 lines coded `quantity = 99` have NULL revenue.** Delivered revenue
   ($81,739.56) is therefore a floor: the real figure is higher by an unknown amount, and
   categories with more coded lines (Dessert most of all) are understated the most.
   `is_quantity_missing` keeps the lines countable.
5. **Customer, restaurant and item attributes are Type 1.** Loyalty tier on page 4 is
   today's tier, not the tier when the customer ordered, and 122 of 200 customers ordered
   before their `signup_date`. The tier comparison is directional, not causal.
   The 11 inactive restaurants still carry 705 orders under their current flag.
6. **Customer 5's city.** One line said Round Rock and 17 said Austin under the same zip;
   the 3NF step keeps the majority city, so that one order reports as Austin.
7. **February 2025 has only 4 days of data.** It is flagged with `is_partial_month`; any
   month-over-month view that ignores the flag shows a fake drop of about 92%.
8. **Surrogate keys come from `ROW_NUMBER()`.** They are stable for this full-rebuild
   design, but if new natural keys arrived out of order a rebuild could renumber Type 1
   dimension keys. Hashed keys would remove that risk.
9. **Full rebuild on every run.** Fine for 5,008 lines, too slow and costly for a real
   marketplace; `fct_order_line` would need to become incremental.
10. **Import-mode dashboard.** Power BI holds a copy of the star; it must be refreshed
    after each `dbt build` or it shows stale numbers.
11. **No delivery timestamps or reasons for cancellation.** Delivery speed and why
    orders are cancelled cannot be analyzed from this export.

---

## 8. Setup: run the project from scratch

About 30 minutes the first time. Commands are for Windows PowerShell; on macOS or Linux
use `source venv/bin/activate` instead of `Activate.ps1`.

### 8.1 Prerequisites

* A Google Cloud project with BigQuery and **billing enabled**. The setup script uses
  `INSERT` and `ALTER TABLE`, which the free sandbox does not allow. This data is a few
  megabytes, well inside the free query tier.
* Python 3.13 (dbt does not support 3.14 yet) and Git.
* Power BI Desktop (Windows) to open the dashboard.

### 8.2 Clone and install dbt

```powershell
git clone https://github.com/cherylpanashemushangwe-code/metroeats-dbt-star-schema.git
cd metroeats-dbt-star-schema
py -3.13 -m venv venv
.\venv\Scripts\Activate.ps1
python -m pip install "dbt-core==1.12.8" "dbt-bigquery==1.12.5"
dbt --version
```

If PowerShell blocks the activate script, run
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once and activate again.

### 8.3 Load the raw data into BigQuery

1. In the BigQuery console, create a dataset named `metroeats` and note its location
   (for example `us-central1`).
2. For each file in `setup/data`, choose **Create table > Upload > CSV**, give the table
   name below, choose **Schema > Edit as text** and paste the JSON from the matching file
   in `setup/schemas`. Under **Advanced options** set **Header rows to skip = 1**.
   Do not use auto-detect: it reads zip codes such as `02108` as numbers.

   | File | Table | Schema file |
   |---|---|---|
   | `fp_orders.csv` | `orders` | `orders_schema.json` |
   | `fp_customers.csv` | `customers` | `customers_schema.json` |
   | `fp_restaurants.csv` | `restaurants` | `restaurants_schema.json` |
   | `fp_menu_items.csv` | `menu_items` | `menu_items_schema.json` |
   | `fp_drivers.csv` | `drivers` | `drivers_schema.json` |

3. Open `setup/02_build_3nf_tables.sql` in the console and run it top to bottom. The last
   query should show `orders_3nf` 2,600 and `order_lines_3nf` 5,008.
4. Run `setup/03_create_drivers_feed.sql`. It should return 30.

### 8.4 Connect dbt to BigQuery

1. In Google Cloud, **IAM & Admin > Service Accounts > Create service account**
   (for example `dbt-runner`) with the roles **BigQuery Data Editor** and
   **BigQuery Job User**. Under **Keys > Add key > JSON**, download the key.
2. Create the folder `~/.dbt` (Windows: `C:\Users\<you>\.dbt`) and move the key there as
   `metroeats-dbt-key.json`. Never put it inside the repo; `.gitignore` blocks `*.json`
   as a second safety net.
3. Copy `setup/profiles_template.yml` to `~/.dbt/profiles.yml` and edit `project`,
   `keyfile` and `location` (it must match the `metroeats` dataset).
4. Check the connection. The last line must be `All checks passed!`

```powershell
dbt debug
```

### 8.5 Build and test the star

```powershell
dbt build
```

`dbt build` runs staging, the snapshot, the intermediate models and the marts in DAG
order and runs every test after the model it covers. Expected result: 16 models, 1
snapshot and 35 tests, all passing. To run the steps one at a time instead:

```powershell
dbt run --select staging
dbt snapshot
dbt run
dbt test
```

Check the star against the Milestone 2 totals with the last query in
`sql/02_analytical_queries.sql`: **2,303 delivered orders and $81,739.56**.

### 8.6 Lineage graph and documentation

```powershell
dbt docs generate
dbt docs serve
```

Click the lineage button in the lower right corner of the page. Press Ctrl+C to stop.

### 8.7 Optional: replay the SCD Type 2 demo

Follow the steps at the top of `sql/03_scd2_change_demo.sql` (update driver 22 in
`drivers_feed`, then `dbt snapshot`, `dbt run`, `dbt test`). `dim_driver` goes from 30 to
31 rows and North keeps 229 delivered orders. The dashboard screenshots were taken after
this demo.

### 8.8 Open the dashboard

1. Open `dashboard/MetroEats_Fulfillment_Dashboard.pbip` in Power BI Desktop (keep the
   `.Report` and `.SemanticModel` folders next to it).
2. If your Google Cloud project is not `normalization-lab`: **Transform data > Advanced
   editor** on each table and change the project name in the `Source` step.
3. Sign in with a Google account that can read `metroeats_dw` when asked, then click
   **Refresh**. Page 5 should show $81,739.56, 2,303, $6,587.50 and 62 with no slicers set.

### Troubleshooting

| Symptom | Fix |
|---|---|
| `dbt debug` fails on location | `location` in `profiles.yml` must match the `metroeats` dataset exactly |
| `Not found: Table ...orders_3nf` | run `setup/02_build_3nf_tables.sql` first |
| `ALTER TABLE ... primary key already exists` when re-running setup | skip that one line; the key is already there |
| `DML not supported in sandbox` | enable billing on the project |
| `not_null` on `driver_key` fails | the snapshot ran before staging existed; run `dbt run --select staging` then `dbt snapshot` again |

---

## 9. Repository layout

```
metroeats-dbt-star-schema/
  dbt_project.yml          project config, layer materializations
  models/
    staging/               6 views + sources and tests (staging.yml)
    intermediate/          2 views (business rules, driver versions)
    marts/                 6 dimensions + 2 facts and tests (marts.yml)
  snapshots/snap_drivers.sql   SCD Type 2 engine
  tests/                   3 singular tests
  sql/
    01_star_schema_ddl.sql     declared DDL for the star (dataset metroeats_star)
    02_analytical_queries.sql  window-function queries + reconciliation check
    03_scd2_change_demo.sql    driver 22 transfer, before and after
  setup/
    data/                  the five raw CSVs
    schemas/               BigQuery table schemas (JSON) for the console upload
    02_build_3nf_tables.sql    builds the 3NF tables the dbt sources read
    03_create_drivers_feed.sql copy of drivers used as the HR feed
    profiles_template.yml  dbt connection template
  docs/                    ERD (PNG and drawio) and dbt lineage graph
  dashboard/               Power BI project (.pbip, report and model folders) and page screenshots
```

## References

dbt Labs. (n.d.). *Add snapshots to your DAG*. https://docs.getdbt.com/docs/build/snapshots

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to
dimensional modeling* (3rd ed.). Wiley.
