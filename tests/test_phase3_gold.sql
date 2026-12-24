/*
  test_phase3_gold.sql
  Loads gold twice, then prints one PASS / FAIL row per test.
  Silver must be loaded first (phase 2).
*/
USE OlistDW;
GO
SET NOCOUNT ON;

DECLARE @run_1 UNIQUEIDENTIFIER = NEWID(),
        @run_2 UNIQUEIDENTIFIER = NEWID();

EXEC gold.load_gold @run_id = @run_1;
SELECT customer_key, customer_unique_id INTO #keys_run_1 FROM gold.dim_customer;
EXEC gold.load_gold @run_id = @run_2;

DECLARE @results TABLE (
    test_no  INT IDENTITY(1,1),
    test     VARCHAR(100),
    expected DECIMAL(18,2),
    actual   DECIMAL(18,2)
);

INSERT INTO @results (test, expected, actual)
SELECT 'fact_sales rows = silver.order_items rows', (SELECT COUNT(*) FROM silver.order_items), (SELECT COUNT(*) FROM gold.fact_sales) UNION ALL
SELECT 'fact_orders rows = silver.orders rows',     (SELECT COUNT(*) FROM silver.orders),      (SELECT COUNT(*) FROM gold.fact_orders) UNION ALL
SELECT 'SUM(price) gold = silver',                  (SELECT SUM(price) FROM silver.order_items), (SELECT SUM(price) FROM gold.fact_sales) UNION ALL
SELECT 'dim_customer rows = distinct people',       (SELECT COUNT(DISTINCT customer_unique_id) FROM silver.customers), (SELECT COUNT(*) FROM gold.dim_customer) UNION ALL
SELECT 'SUM(item_count) = fact_sales rows',         (SELECT COUNT(*) FROM gold.fact_sales), (SELECT SUM(item_count) FROM gold.fact_orders) UNION ALL
SELECT 'sales dates missing in dim_date',    0, (SELECT COUNT(*) FROM gold.fact_sales f  WHERE NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.order_date_key)) UNION ALL
SELECT 'purchase dates missing in dim_date', 0, (SELECT COUNT(*) FROM gold.fact_orders f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.purchase_date_key)) UNION ALL
SELECT 'delivered orders without is_late',   0, (SELECT COUNT(*) FROM gold.fact_orders WHERE is_delivered = 1 AND is_late IS NULL) UNION ALL
SELECT 'undelivered orders with is_late',    0, (SELECT COUNT(*) FROM gold.fact_orders WHERE is_delivered = 0 AND is_late IS NOT NULL) UNION ALL
SELECT 'smallest customer_key',              1, (SELECT MIN(customer_key) FROM gold.dim_customer) UNION ALL
SELECT 'customer keys changed in run 2',     0, (SELECT COUNT(*) FROM #keys_run_1 k WHERE NOT EXISTS
                                                    (SELECT 1 FROM gold.dim_customer c WHERE c.customer_key = k.customer_key AND c.customer_unique_id = k.customer_unique_id)) UNION ALL
SELECT 'Success log rows, run 1', 6, (SELECT COUNT(*) FROM etl.load_log WHERE run_id = @run_1 AND status = 'Success') UNION ALL
SELECT 'tables with the same count in both runs', 6, (SELECT COUNT(*) FROM etl.load_log a JOIN etl.load_log b
                                                          ON b.table_name = a.table_name AND b.rows_loaded = a.rows_loaded
                                                      WHERE a.run_id = @run_1 AND b.run_id = @run_2);

SELECT test_no, test, expected, actual,
       CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result
FROM @results
ORDER BY test_no;

SELECT table_name, rows_loaded, DATEDIFF(SECOND, start_time, end_time) AS seconds
FROM etl.load_log WHERE run_id = @run_2 ORDER BY log_id;
GO
