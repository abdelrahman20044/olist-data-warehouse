/*
  Proves that each check added in v1.1 can fail: plant one bad row, run the checks, roll back.
  Nothing is kept. Run etl.run_all first.
*/
USE OlistDW;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @run_id UNIQUEIDENTIFIER;

-- a table variable keeps its rows after ROLLBACK
DECLARE @results TABLE (test_no INT IDENTITY(1,1), check_name VARCHAR(100), failed_rows INT, status VARCHAR(4));

-- 1. Unknown status
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.orders SET order_status = 'lost';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.orders unknown order_status';
ROLLBACK;

-- 2. Purchase date in the future
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.orders SET order_purchase_timestamp = DATEADD(DAY, 2, SYSDATETIME());
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.orders purchase date out of range';
ROLLBACK;

-- 3. Order without its customer
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.orders SET customer_id = 'missing';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.orders customer not in customers';
ROLLBACK;

-- 4. Item without its order
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.order_items SET order_id = 'missing';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.order_items order not in orders';
ROLLBACK;

-- 5. Item without its product
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.order_items SET product_id = 'missing';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.order_items product not in products';
ROLLBACK;

-- 6. Item without its seller
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.order_items SET seller_id = 'missing';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.order_items seller not in sellers';
ROLLBACK;

-- 7. State that is not two letters
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) silver.customers SET customer_state = 'S1';
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'silver';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'silver.customers bad state';
ROLLBACK;

-- 8. One customer too many
SET @run_id = NEWID();
BEGIN TRAN;
INSERT INTO gold.dim_customer (customer_unique_id) VALUES ('missing');
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'gold';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'gold.dim_customer rows vs distinct people';
ROLLBACK;

-- 9. Wrong item count
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) gold.fact_orders SET item_count = item_count + 1;
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'gold';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'gold.fact_orders item_count vs fact_sales';
ROLLBACK;

-- 10. Delivered order without is_late
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) gold.fact_orders SET is_late = NULL WHERE is_delivered = 1;
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'gold';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'gold.fact_orders is_late inconsistent';
ROLLBACK;

-- 11. Freight off by one cent
SET @run_id = NEWID();
BEGIN TRAN;
UPDATE TOP (1) gold.fact_sales SET freight_value = freight_value + 0.01;
EXEC etl.run_quality_checks @run_id = @run_id, @layer = 'gold';
INSERT INTO @results (check_name, failed_rows, status)
SELECT check_name, failed_rows, status FROM etl.dq_results
WHERE run_id = @run_id AND check_name = 'gold.fact_sales SUM(freight) vs silver';
ROLLBACK;

SELECT test_no, check_name, 'FAIL, 1 or more rows' AS expected, failed_rows, status AS check_status,
       CASE WHEN status = 'FAIL' AND failed_rows >= 1 THEN 'PASS' ELSE 'FAIL' END AS result
FROM @results
ORDER BY test_no;
GO
