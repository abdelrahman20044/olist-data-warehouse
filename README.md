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

## Results

These numbers come from the four views in the `gold` schema. Revenue is the sum of item prices in Brazilian reais (R$). It leaves out freight, and orders that were canceled or unavailable.

**Overall:** R$ 13,494,400.74 in revenue from 98,199 orders, and 6.77% of delivered orders arrived late.

### 1. Monthly sales (`gold.vw_monthly_sales`)

November 2017 was the best month, with 7,421 orders and just over R$ 1 million in revenue. The first and last months hold only a few orders because the dataset starts and ends there.

| Month | Orders | Items | Revenue | Freight | Average order value |
|---|---:|---:|---:|---:|---:|
| 2016-09 | 2 | 5 | 207.86 | 71.83 | 103.93 |
| 2016-10 | 290 | 342 | 44507.30 | 6847.22 | 153.47 |
| 2016-12 | 1 | 1 | 10.90 | 8.72 | 10.90 |
| 2017-01 | 787 | 953 | 120098.27 | 16845.19 | 152.60 |
| 2017-02 | 1718 | 1936 | 244959.35 | 38602.34 | 142.58 |
| 2017-03 | 2617 | 2975 | 368341.32 | 57276.64 | 140.75 |
| 2017-04 | 2377 | 2660 | 353842.98 | 52005.63 | 148.86 |
| 2017-05 | 3640 | 4106 | 503159.19 | 79551.64 | 138.23 |
| 2017-06 | 3205 | 3571 | 429916.61 | 69735.63 | 134.14 |
| 2017-07 | 3946 | 4493 | 492287.30 | 86466.43 | 124.76 |
| 2017-08 | 4272 | 4882 | 568245.79 | 93657.73 | 133.02 |
| 2017-09 | 4227 | 4815 | 621415.91 | 95686.81 | 147.01 |
| 2017-10 | 4547 | 5300 | 660179.62 | 104576.41 | 145.19 |
| 2017-11 | 7421 | 8626 | 1003862.14 | 168329.54 | 135.27 |
| 2017-12 | 5618 | 6300 | 742183.79 | 119342.98 | 132.11 |
| 2018-01 | 7187 | 8173 | 945456.29 | 156463.72 | 131.55 |
| 2018-02 | 6624 | 7597 | 837895.43 | 141590.73 | 126.49 |
| 2018-03 | 7168 | 8195 | 981051.06 | 171605.93 | 136.87 |
| 2018-04 | 6919 | 7957 | 993592.98 | 162655.91 | 143.60 |
| 2018-05 | 6833 | 7898 | 992871.75 | 152814.71 | 145.31 |
| 2018-06 | 6145 | 7060 | 863265.53 | 157116.37 | 140.48 |
| 2018-07 | 6233 | 7039 | 878044.27 | 161739.31 | 140.87 |
| 2018-08 | 6421 | 7216 | 848860.10 | 148113.41 | 132.20 |
| 2018-09 | 1 | 1 | 145.00 | 21.46 | 145.00 |

### 2. Top product categories (`gold.vw_top_categories`)

| Rank | Category | Orders | Items | Revenue |
|---:|---|---:|---:|---:|
| 1 | health_beauty | 8800 | 9634 | 1255695.13 |
| 2 | watches_gifts | 5604 | 5970 | 1198185.21 |
| 3 | bed_bath_table | 9399 | 11097 | 1035964.06 |
| 4 | sports_leisure | 7673 | 8590 | 979740.92 |
| 5 | computers_accessories | 6654 | 7781 | 904322.02 |

### 3. Top sellers (`gold.vw_top_sellers`)

| Rank | Seller | State | Orders | Items | Revenue |
|---:|---|---|---:|---:|---:|
| 1 | `4869f7a5dfa277a7dca6462dcf3b52b2` | SP | 1131 | 1155 | 229237.63 |
| 2 | `53243585a1d6dc2643021fd1853d8905` | BA | 358 | 410 | 222776.05 |
| 3 | `4a3ca9315b744ce9f8e9374361493884` | SP | 1804 | 1985 | 200326.12 |
| 4 | `fa1c13f2614d7b5c4749cbc52fecda94` | SP | 584 | 585 | 192842.13 |
| 5 | `7c67e1448b00f6e969d365cea6b010ab` | SP | 982 | 1364 | 187923.89 |

### 4. Late deliveries by state (`gold.vw_late_deliveries_by_state`)

The five states with the highest late rate:

| State | Delivered orders | Late orders | Late rate | Average days late |
|---|---:|---:|---:|---:|
| AL | 397 | 85 | 21.41% | 9.54 |
| MA | 720 | 125 | 17.36% | 10.50 |
| SE | 336 | 51 | 15.18% | 16.20 |
| PI | 476 | 66 | 13.87% | 13.35 |
| CE | 1281 | 176 | 13.74% | 15.18 |

## Data quality

Every run has one `run_id`. It links the load log (rows, status and error for each table) to 29 quality checks. `ERROR` checks mean the warehouse is wrong; `WARN` checks describe the source data.

On the real data, all 20 `ERROR` checks pass. Two of the 9 `WARN` checks report something:

- 13 products belong to a category with no English translation, so they keep the Portuguese name.
- 775 orders have no items.

The scripts in `tests/` check each phase and print one PASS or FAIL row per test. The first three reload their layer. Set `@data_path` at the top of the phase 1 test if your files are in another folder, and run `etl.run_all` before the phase 4 test.

## Known limitations

- A customer has only their latest address, so "late deliveries by state" uses the latest state (SCD type 1).
- Every run reloads everything, so surrogate keys could change if the source data changed.
- Failed quality checks are recorded but do not stop the run.
- Payments, reviews and geolocation are not loaded.
- There is no schedule; the pipeline is run by hand.
