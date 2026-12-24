# DECISIONS.md — Olist Data Warehouse design decisions

2026-12-24 · For each decision: the options, the trade-offs and what was picked.

---

## Q1. How do the CSVs load into bronze?

| Option | Pros | Cons |
|---|---|---|
| **1. BULK INSERT inside a stored procedure** ✅ | Pure T-SQL, re-runnable, in Git, fast, easy to add logging and TRY/CATCH | Needs SQL Server 2017+ for `FORMAT='CSV'`; the file must be readable by the SQL Server service account |
| 2. Import Flat File wizard / SSIS | Fast by mouse, no code | Not repeatable, hard to version, hard to review as code |
| 3. Python (pandas + pyodbc) | Very flexible | Moves logic out of T-SQL; more moving parts |

**Picked:** BULK INSERT in `bronze.load_bronze`.

**Why:** the whole pipeline stays in one language and one tool, and the same procedure carries the load log and error handling.

**Related detail:** bronze columns are all `NVARCHAR` and keep raw values, so a bad value never breaks the load. File name, load time and row count go into `etl.load_log` instead of extra columns on each row, so BULK INSERT maps 1:1 to the CSV.

---

## Q2. How do silver and gold reload on each run?

| Option | Pros | Cons |
|---|---|---|
| **1. Full refresh (TRUNCATE + INSERT)** ✅ | Simplest, same result every run (idempotent), easy to test | Reloads everything; the previous version of the data is gone |
| 2. MERGE in silver (upsert by business key) | Handles updates | Olist data never changes, so there is nothing to update; more code and edge cases |
| 3. Watermark incremental (new orders by date) | Closest to production | Needs fake batches; too much for a first version |

**Picked:** full refresh.

**Why:** the dataset is static and about 100k rows per table, so a full reload is quick and removes a whole class of bugs. With daily new orders, the next step would be a watermark on the purchase timestamp and MERGE on the dimensions.

**Related detail:** TRUNCATE + INSERT sit in one transaction per table, so if a load fails the table keeps its previous data.

---

## Q3. Which fact tables does gold have?

| Option | Pros | Cons |
|---|---|---|
| 1. One fact at order-item grain | One table | Delivery dates repeat per item, so late-delivery counts need `COUNT(DISTINCT order_id)` or they double count |
| **2. fact_sales (order item) + fact_orders (order)** ✅ | Each measure lives at its natural grain; no double counting; shared dimensions | One more table to load |
| 3. One fact at order grain only | Simplest | Loses product and seller, so no top categories or sellers |

**Picked:** two facts.

**Why:** price and freight belong to an item (with a product and a seller). Delivery date, status and lateness belong to an order (one delivery per order).

**Terms:** *grain* (what one row means), *degenerate dimension* (`order_id` kept in the fact with no dimension table), *conformed dimension* (one dim used by several facts).

---

## Q4. Which key does dim_customer use?

| Option | Pros | Cons |
|---|---|---|
| 1. `customer_id` | Easiest join; keeps the address of each order | One row per order (99,441), so "customers" = orders; repeat buyers invisible |
| **2. `customer_unique_id`, SCD type 1** ✅ | One row per real person; correct customer counts and repeat purchases | Only the latest address is kept |
| 3. `customer_unique_id`, SCD type 2 | Full address history, accurate by time | More logic (valid_from / valid_to); too much for v1 |

**Picked:** `customer_unique_id`, SCD type 1. The address is taken from the customer's most recent order.

**Why:** in Olist, `customer_id` is created per order; `customer_unique_id` is the real person.

**Known limitation:** a customer who moved shows only their newest state, so "late deliveries by state" uses the latest state, not the state at order time. SCD type 2 would fix this (a planned improvement).

---

## Q5. Is gold made of views or real tables?

| Option | Pros | Cons |
|---|---|---|
| 1. Views over silver | Less code; always current | Keys from `ROW_NUMBER` can shift; no FKs or indexes; slower queries |
| **2. Tables loaded by a procedure** ✅ | IDENTITY surrogate keys, foreign keys, indexes, real tables to test | One more procedure and load step |

**Picked:** tables loaded by `gold.load_gold`. The 4 business reports are views on top of these tables.

**Why:** the project needs procedures, a load log and quality checks, and FKs give referential integrity for free.

**How the full refresh works with FKs:** dims can't be TRUNCATEd while facts reference them. So the order is: TRUNCATE facts → DELETE dims + `DBCC CHECKIDENT RESEED` → load dims (ordered by business key) → load facts, all in one transaction.

**Note on "stable keys":** surrogate keys are regenerated each run. Because dims are reloaded in business-key order from the same data, the same keys come back, and facts are always reloaded in the same run, so FKs stay consistent. If the data changed, keys could change between runs. That's acceptable for a full-refresh warehouse; loading the dimensions with MERGE would keep keys fixed (a planned improvement).

---

## Q6. How are runs logged, and how are errors and data quality handled?

| Option | Pros | Cons |
|---|---|---|
| 1. TRY/CATCH + PRINT | Least code | Nothing saved after the session ends |
| **2. TRY/CATCH + `etl.load_log` + `etl.dq_results`** ✅ | Every load and every check saved as rows you can query and show | Two small tables and a checks procedure |
| 3. Same as 2, and failed critical checks stop the run | Safest | More code; a planned improvement |

**Picked:** option 2.

**Why:** both a load log and quality checks were in the requirements, and storing them as rows makes the pipeline auditable.

**How it works:** `etl.run_all` creates one `run_id`. Every table load writes a log row (Running → Success/Failed, rows, error message). `etl.run_quality_checks` writes one row per check with severity ERROR or WARN and PASS/FAIL. Checks report but don't stop the run yet.

---

## Smaller decisions (from the design review)

| Decision | Choice | Why |
|---|---|---|
| Type conversion in silver | `TRY_CONVERT` / `TRY_CAST`, never `CAST` | An invalid value becomes NULL and is counted by a check, instead of failing the whole load |
| Deduplication | `ROW_NUMBER()` by business key, keep row 1 with a stated tie-break | A blind `DISTINCT` hides real duplicates and doesn't guarantee one row per key |
| Category names | English from the translation file; fallback to Portuguese; `'unknown'` when empty | Some categories have no translation; reports should never show NULL |
| Zip prefixes | Stored as `CHAR(5)` padded with leading zeros | They are codes, not numbers |
| Misspelled source columns (`_lenght`) | Kept in bronze, renamed in silver | Bronze stays a faithful copy of the source |
| Revenue | `SUM(price)`; freight separate; exclude `canceled` and `unavailable` | Clear, stated rule; other analyses may differ |
| Late order | Delivered date > estimated date (compared as dates), delivered orders only | Estimated date has no time part; undelivered orders can't be judged |
| Dims before facts | Always, inside `gold.load_gold` | Facts need dimension rows for their foreign keys |
| Tools | SQL Server + T-SQL only | Scope: show warehouse fundamentals, not a list of tools |

---

## Known limitations of v1

1. Customer state is the latest one (SCD type 1).
2. Surrogate keys can change if source data changes (full refresh).
3. Failed quality checks are recorded but don't stop the run.
4. Payments, reviews and geolocation are not loaded.
5. No scheduling; the pipeline is run by hand with `EXEC etl.run_all`.

Each one is a possible improvement for a later version.
