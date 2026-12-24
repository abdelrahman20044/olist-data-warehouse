/*
  test_phase1_bronze.sql
  Loads bronze twice, then prints one PASS / FAIL row per test.
  Change @data_path if the CSVs are not in the default folder.
*/
USE OlistDW;
GO
SET NOCOUNT ON;

DECLARE @data_path NVARCHAR(260) = 'C:\olist-warehouse\data\';
DECLARE @run_1 UNIQUEIDENTIFIER = NEWID(),
        @run_2 UNIQUEIDENTIFIER = NEWID();

-- Two loads in a row: the second must give the same counts as the first.
EXEC bronze.load_bronze @data_path = @data_path, @run_id = @run_1;
EXEC bronze.load_bronze @data_path = @data_path, @run_id = @run_2;

DECLARE @results TABLE (
    test_no  INT IDENTITY(1,1),
    test     VARCHAR(100),
    expected INT,
    actual   INT
);

-- 1. Row counts match the source files
INSERT INTO @results (test, expected, actual)
SELECT 'row count bronze.orders',               99441,  COUNT(*) FROM bronze.orders      UNION ALL
SELECT 'row count bronze.order_items',          112650, COUNT(*) FROM bronze.order_items UNION ALL
SELECT 'row count bronze.customers',            99441,  COUNT(*) FROM bronze.customers   UNION ALL
SELECT 'row count bronze.products',             32951,  COUNT(*) FROM bronze.products    UNION ALL
SELECT 'row count bronze.sellers',              3095,   COUNT(*) FROM bronze.sellers     UNION ALL
SELECT 'row count bronze.category_translation', 71,     COUNT(*) FROM bronze.category_translation;

-- 2. The header line was not loaded as data
INSERT INTO @results (test, expected, actual)
SELECT 'header rows in bronze.orders',               0, COUNT(*) FROM bronze.orders      WHERE order_id    = 'order_id'    UNION ALL
SELECT 'header rows in bronze.order_items',          0, COUNT(*) FROM bronze.order_items WHERE order_id    = 'order_id'    UNION ALL
SELECT 'header rows in bronze.customers',            0, COUNT(*) FROM bronze.customers   WHERE customer_id = 'customer_id' UNION ALL
SELECT 'header rows in bronze.products',             0, COUNT(*) FROM bronze.products    WHERE product_id  = 'product_id'  UNION ALL
SELECT 'header rows in bronze.sellers',              0, COUNT(*) FROM bronze.sellers     WHERE seller_id   = 'seller_id'   UNION ALL
SELECT 'header rows in bronze.category_translation', 0, COUNT(*) FROM bronze.category_translation
                                                        WHERE product_category_name_english = 'product_category_name_english';

-- 3. No carriage return left at the end of the last column of orders
INSERT INTO @results (test, expected, actual)
SELECT 'trailing CHAR(13) in bronze.orders', 0, COUNT(*)
FROM bronze.orders
WHERE order_estimated_delivery_date LIKE '%' + CHAR(13);

-- 4. No broken UTF-8 in city names. NCHAR(195) is the capital A with tilde that
--    appears when UTF-8 is read with the wrong code page; NCHAR(65533) is the
--    "unknown character" sign. The binary collation makes the match exact.
INSERT INTO @results (test, expected, actual)
SELECT 'broken characters in customer_city', 0, COUNT(*)
FROM bronze.customers
WHERE customer_city COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(195) + N'%'
   OR customer_city COLLATE Latin1_General_BIN2 LIKE N'%' + NCHAR(65533) + N'%';

-- 5. Each run logged 6 Success rows, and both runs loaded the same counts
INSERT INTO @results (test, expected, actual)
SELECT 'Success log rows, run 1', 6, COUNT(*) FROM etl.load_log WHERE run_id = @run_1 AND status = 'Success' UNION ALL
SELECT 'Success log rows, run 2', 6, COUNT(*) FROM etl.load_log WHERE run_id = @run_2 AND status = 'Success' UNION ALL
SELECT 'tables with the same count in both runs', 6, COUNT(*)
FROM etl.load_log a
JOIN etl.load_log b ON b.table_name = a.table_name AND b.rows_loaded = a.rows_loaded
WHERE a.run_id = @run_1 AND b.run_id = @run_2;

SELECT test_no, test, expected, actual,
       CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result
FROM @results
ORDER BY test_no;

-- For information: files with Windows line endings keep a CHAR(13) in their last
-- column. Bronze stores it as it is; etl.clean_text removes it in silver.
SELECT 'order_items' AS table_name, COUNT(*) AS rows_ending_in_cr FROM bronze.order_items WHERE freight_value LIKE '%' + CHAR(13) UNION ALL
SELECT 'customers',            COUNT(*) FROM bronze.customers            WHERE customer_state   LIKE '%' + CHAR(13) UNION ALL
SELECT 'products',             COUNT(*) FROM bronze.products             WHERE product_width_cm LIKE '%' + CHAR(13) UNION ALL
SELECT 'sellers',              COUNT(*) FROM bronze.sellers              WHERE seller_state     LIKE '%' + CHAR(13) UNION ALL
SELECT 'category_translation', COUNT(*) FROM bronze.category_translation WHERE product_category_name_english LIKE '%' + CHAR(13);

-- For information: look at the accented names by eye. NCHAR(227) is a with tilde.
SELECT TOP 20 customer_city
FROM bronze.customers
WHERE customer_city LIKE N'%' + NCHAR(227) + N'%';
GO
