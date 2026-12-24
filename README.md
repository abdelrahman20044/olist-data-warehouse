# Olist E-commerce Data Warehouse

A SQL Server data warehouse built in T-SQL only. It loads the public [Olist Brazilian E-commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) from CSV files into a star schema that answers three questions:

1. How do sales change month by month?
2. Which product categories and sellers earn the most?
3. In which states do deliveries arrive late?

## Architecture

```mermaid
flowchart LR
    CSV[6 CSV files] -->|BULK INSERT| B[bronze<br/>raw text]
    B -->|clean, type, deduplicate| S[silver<br/>typed tables]
    S -->|surrogate keys| G[gold<br/>4 dimensions, 2 facts]
    G --> V[4 reporting views]
    R[etl.run_all] -.runs.-> B & S & G
    R -.writes.-> L[(etl.load_log<br/>etl.dq_results)]
```

The star schema diagram is in [docs/data_model.md](docs/data_model.md). The reasons behind each design choice are in [DECISIONS.md](DECISIONS.md).

## How to run

You need SQL Server 2017 or later.

1. Download the dataset and put the CSV files in `C:\olist-warehouse\data\` (or any folder SQL Server can read).
2. Run the scripts in this order: everything in `scripts/00_init`, then `scripts/01_bronze`, `02_silver` and `03_gold` (the `ddl_` file first in each), then `04_quality_and_reports`.
3. Run the pipeline:

```sql
EXEC etl.run_all @data_path = 'C:\olist-warehouse\data\';
```

Only one run can be active at a time. If a run is cancelled, the next one marks its unfinished log rows as `Failed`.

## Results

These numbers come from the four views in the `gold` schema. Revenue is the sum of item prices in Brazilian reais (R$). It leaves out freight, and orders that were canceled or unavailable.

**Overall:** R$ 13,494,400.74 in revenue from 98,199 orders, and 6.77% of delivered orders arrived late.

### 1. Monthly sales (`gold.vw_monthly_sales`)

November 2017 was the best month, with 7,421 orders and just over R$ 1 million in revenue. The first and last months hold only a few orders because the dataset starts and ends there.

| Month | Orders | Items | Revenue | Freight | Average order value |
|---|---:|---:|---:|---:|---:|
| 2016-09 | 2 | 5 | 207.86 | 71.83 | 103.93 |
| 2016-10 | 290 | 342 | 44,507.30 | 6,847.22 | 153.47 |
| 2016-12 | 1 | 1 | 10.90 | 8.72 | 10.90 |
| 2017-01 | 787 | 953 | 120,098.27 | 16,845.19 | 152.60 |
| 2017-02 | 1,718 | 1,936 | 244,959.35 | 38,602.34 | 142.58 |
| 2017-03 | 2,617 | 2,975 | 368,341.32 | 57,276.64 | 140.75 |
| 2017-04 | 2,377 | 2,660 | 353,842.98 | 52,005.63 | 148.86 |
| 2017-05 | 3,640 | 4,106 | 503,159.19 | 79,551.64 | 138.23 |
| 2017-06 | 3,205 | 3,571 | 429,916.61 | 69,735.63 | 134.14 |
| 2017-07 | 3,946 | 4,493 | 492,287.30 | 86,466.43 | 124.76 |
| 2017-08 | 4,272 | 4,882 | 568,245.79 | 93,657.73 | 133.02 |
| 2017-09 | 4,227 | 4,815 | 621,415.91 | 95,686.81 | 147.01 |
| 2017-10 | 4,547 | 5,300 | 660,179.62 | 104,576.41 | 145.19 |
| 2017-11 | 7,421 | 8,626 | 1,003,862.14 | 168,329.54 | 135.27 |
| 2017-12 | 5,618 | 6,300 | 742,183.79 | 119,342.98 | 132.11 |
| 2018-01 | 7,187 | 8,173 | 945,456.29 | 156,463.72 | 131.55 |
| 2018-02 | 6,624 | 7,597 | 837,895.43 | 141,590.73 | 126.49 |
| 2018-03 | 7,168 | 8,195 | 981,051.06 | 171,605.93 | 136.87 |
| 2018-04 | 6,919 | 7,957 | 993,592.98 | 162,655.91 | 143.60 |
| 2018-05 | 6,833 | 7,898 | 992,871.75 | 152,814.71 | 145.31 |
| 2018-06 | 6,145 | 7,060 | 863,265.53 | 157,116.37 | 140.48 |
| 2018-07 | 6,233 | 7,039 | 878,044.27 | 161,739.31 | 140.87 |
| 2018-08 | 6,421 | 7,216 | 848,860.10 | 148,113.41 | 132.20 |
| 2018-09 | 1 | 1 | 145.00 | 21.46 | 145.00 |

### 2. Top product categories (`gold.vw_top_categories`)

| Rank | Category | Orders | Items | Revenue |
|---:|---|---:|---:|---:|
| 1 | health_beauty | 8,800 | 9,634 | 1,255,695.13 |
| 2 | watches_gifts | 5,604 | 5,970 | 1,198,185.21 |
| 3 | bed_bath_table | 9,399 | 11,097 | 1,035,964.06 |
| 4 | sports_leisure | 7,673 | 8,590 | 979,740.92 |
| 5 | computers_accessories | 6,654 | 7,781 | 904,322.02 |

### 3. Top sellers (`gold.vw_top_sellers`)

| Rank | Seller | State | Orders | Items | Revenue |
|---:|---|---|---:|---:|---:|
| 1 | `4869f7a5dfa277a7dca6462dcf3b52b2` | SP | 1,131 | 1,155 | 229,237.63 |
| 2 | `53243585a1d6dc2643021fd1853d8905` | BA | 358 | 410 | 222,776.05 |
| 3 | `4a3ca9315b744ce9f8e9374361493884` | SP | 1,804 | 1,985 | 200,326.12 |
| 4 | `fa1c13f2614d7b5c4749cbc52fecda94` | SP | 584 | 585 | 192,842.13 |
| 5 | `7c67e1448b00f6e969d365cea6b010ab` | SP | 982 | 1,364 | 187,923.89 |

### 4. Late deliveries by state (`gold.vw_late_deliveries_by_state`)

The five states with the highest late rate:

| State | Delivered orders | Late orders | Late rate | Average days late |
|---|---:|---:|---:|---:|
| AL | 397 | 85 | 21.41% | 9.54 |
| MA | 720 | 125 | 17.36% | 10.50 |
| SE | 336 | 51 | 15.18% | 16.20 |
| PI | 476 | 66 | 13.87% | 13.35 |
| CE | 1,281 | 176 | 13.74% | 15.18 |

## Data quality

Every run has one `run_id`. It links the load log (rows, status and error for each table) to 24 quality checks. `ERROR` checks mean the warehouse is wrong; `WARN` checks describe the source data.

A failed `ERROR` check ends the run as `Failed`. The silver checks run before gold loads, so bad silver data never reaches gold or the reports. `WARN` checks never stop a run.

On the real data, all 15 `ERROR` checks pass. Two of the 9 `WARN` checks report something:

- 13 products belong to a category with no English translation, so they keep the Portuguese name.
- 775 orders have no items.

The scripts in `tests/` check each layer and print one PASS or FAIL row per test. `test_bronze.sql`, `test_silver.sql` and `test_gold.sql` reload their layer. Set `@data_path` at the top of `test_bronze.sql` if your files are in another folder, and run `etl.run_all` before `test_reports.sql`. `test_v1_1_checks.sql` plants one bad row for each newer check, confirms the check catches it, and rolls back.

## Known limitations

- A customer has only their latest address, so "late deliveries by state" uses the latest state (SCD type 1).
- Every run reloads everything, so surrogate keys could change if the source data changed.
- The gold checks run after gold has committed. If one fails, the run ends as `Failed`, but gold already holds the new data.
- A bad value in a required silver column stops the run. There is no reject table.
- Payments, reviews and geolocation are not loaded.
- There is no schedule; the pipeline is run by hand.
