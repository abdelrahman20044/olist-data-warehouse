/*
  Checks the last etl.run_all and the views.
  Run etl.run_all first:  EXEC etl.run_all @data_path = '...';
*/
USE OlistDW;
GO
SET NOCOUNT ON;

DECLARE @run_id UNIQUEIDENTIFIER =
    (SELECT TOP 1 run_id FROM etl.load_log WHERE table_name = 'run_all' AND status <> 'Running' ORDER BY log_id DESC);

DECLARE @results TABLE (test_no INT IDENTITY(1,1), test VARCHAR(100), expected DECIMAL(18,2), actual DECIMAL(18,2));

INSERT INTO @results (test, expected, actual)
SELECT 'last run_all is Success', 1, (SELECT COUNT(*) FROM etl.load_log WHERE run_id = @run_id AND table_name = 'run_all' AND status = 'Success') UNION ALL
SELECT 'tables loaded in the last run', 18, (SELECT COUNT(*) FROM etl.load_log WHERE run_id = @run_id AND table_name <> 'run_all' AND status = 'Success') UNION ALL
SELECT 'quality checks recorded', 24, (SELECT COUNT(*) FROM etl.dq_results WHERE run_id = @run_id) UNION ALL
SELECT 'ERROR checks that passed', 15, (SELECT COUNT(*) FROM etl.dq_results WHERE run_id = @run_id AND severity = 'ERROR' AND status = 'PASS') UNION ALL
SELECT 'ERROR checks that failed', 0, (SELECT COUNT(*) FROM etl.dq_results WHERE run_id = @run_id AND severity = 'ERROR' AND status = 'FAIL') UNION ALL
SELECT 'WARN checks that failed', 2, (SELECT COUNT(*) FROM etl.dq_results WHERE run_id = @run_id AND severity = 'WARN' AND status = 'FAIL') UNION ALL
SELECT 'products without a translation', 13, (SELECT failed_rows FROM etl.dq_results WHERE run_id = @run_id AND check_name = 'silver.products category without translation') UNION ALL
SELECT 'orders with no items', 775, (SELECT failed_rows FROM etl.dq_results WHERE run_id = @run_id AND check_name = 'gold.fact_orders orders with no items') UNION ALL
SELECT 'monthly revenue = fact_sales revenue',
       (SELECT SUM(price) FROM gold.fact_sales WHERE order_status NOT IN ('canceled', 'unavailable')),
       (SELECT SUM(revenue) FROM gold.vw_monthly_sales) UNION ALL
SELECT 'states with late > delivered', 0, (SELECT COUNT(*) FROM gold.vw_late_deliveries_by_state WHERE late_orders > delivered_orders) UNION ALL
SELECT 'states over the 27 that exist', 0, (SELECT CASE WHEN COUNT(*) > 27 THEN COUNT(*) - 27 ELSE 0 END FROM gold.vw_late_deliveries_by_state) UNION ALL
-- Numbers published in the README
SELECT 'total revenue', 13494400.74, (SELECT SUM(revenue) FROM gold.vw_monthly_sales) UNION ALL
SELECT 'total orders', 98199, (SELECT SUM(orders) FROM gold.vw_monthly_sales) UNION ALL
SELECT 'overall late rate %', 6.77, (SELECT 100.0 * SUM(late_orders) / SUM(delivered_orders) FROM gold.vw_late_deliveries_by_state) UNION ALL
SELECT 'late rate % in AL', 21.41, (SELECT late_rate_pct FROM gold.vw_late_deliveries_by_state WHERE state = 'AL');

SELECT test_no, test, expected, actual,
       CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result
FROM @results
ORDER BY test_no;

SELECT check_name, severity, failed_rows, status
FROM etl.dq_results WHERE run_id = @run_id AND status = 'FAIL';
GO
