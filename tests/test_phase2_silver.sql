/*
  test_phase2_silver.sql
  Loads silver twice, then prints one PASS / FAIL row per test.
  Bronze must be loaded first (phase 1).
*/
USE OlistDW;
GO
SET NOCOUNT ON;

DECLARE @run_1 UNIQUEIDENTIFIER = NEWID(),
        @run_2 UNIQUEIDENTIFIER = NEWID();

-- The primary keys prove uniqueness: a duplicate would make these loads fail.
EXEC silver.load_silver @run_id = @run_1;
EXEC silver.load_silver @run_id = @run_2;

DECLARE @results TABLE (
    test_no  INT IDENTITY(1,1),
    test     VARCHAR(100),
    expected INT,
    actual   INT
);

-- Row counts, bronze against silver
DECLARE @counts TABLE (table_name VARCHAR(50), bronze_rows INT, silver_rows INT);
INSERT INTO @counts
SELECT 'orders',               (SELECT COUNT(*) FROM bronze.orders),               (SELECT COUNT(*) FROM silver.orders)      UNION ALL
SELECT 'order_items',          (SELECT COUNT(*) FROM bronze.order_items),          (SELECT COUNT(*) FROM silver.order_items) UNION ALL
SELECT 'customers',            (SELECT COUNT(*) FROM bronze.customers),            (SELECT COUNT(*) FROM silver.customers)   UNION ALL
SELECT 'products',             (SELECT COUNT(*) FROM bronze.products),             (SELECT COUNT(*) FROM silver.products)    UNION ALL
SELECT 'sellers',              (SELECT COUNT(*) FROM bronze.sellers),              (SELECT COUNT(*) FROM silver.sellers)     UNION ALL
SELECT 'category_translation', (SELECT COUNT(*) FROM bronze.category_translation), (SELECT COUNT(*) FROM silver.category_translation);

-- 1. Silver never has more rows than bronze, and is never empty
INSERT INTO @results (test, expected, actual)
SELECT 'tables with more rows in silver than bronze', 0, COUNT(*) FROM @counts WHERE silver_rows > bronze_rows UNION ALL
SELECT 'empty silver tables',                         0, COUNT(*) FROM @counts WHERE silver_rows = 0;

-- 2. Required values are present
INSERT INTO @results (test, expected, actual)
SELECT 'orders without purchase timestamp', 0, COUNT(*) FROM silver.orders   WHERE order_purchase_timestamp IS NULL UNION ALL
SELECT 'products without English category', 0, COUNT(*) FROM silver.products WHERE product_category_name_en IS NULL;

-- 3. Raw values that had text but became NULL (a failed conversion).
--    Each bronze row is matched to its silver row, then column by column:
--    raw value not empty + silver value NULL = lost value.
INSERT INTO @results (test, expected, actual)
SELECT 'orders: dates lost in conversion', 0, COUNT(*)
FROM bronze.orders b
JOIN silver.orders s ON s.order_id = CAST(etl.clean_text(b.order_id) AS VARCHAR(32))
CROSS APPLY (VALUES (b.order_purchase_timestamp,      s.order_purchase_timestamp),
                    (b.order_approved_at,             s.order_approved_at),
                    (b.order_delivered_carrier_date,  s.order_delivered_carrier_date),
                    (b.order_delivered_customer_date, s.order_delivered_customer_date),
                    (b.order_estimated_delivery_date, s.order_estimated_delivery_date)) v (raw_value, silver_value)
WHERE etl.clean_text(v.raw_value) <> '' AND v.silver_value IS NULL;

INSERT INTO @results (test, expected, actual)
SELECT 'order_items: dates lost in conversion', 0, COUNT(*)
FROM bronze.order_items b
JOIN silver.order_items s ON  s.order_id      = CAST(etl.clean_text(b.order_id) AS VARCHAR(32))
                          AND s.order_item_id = TRY_CAST(etl.clean_text(b.order_item_id) AS INT)
WHERE etl.clean_text(b.shipping_limit_date) <> '' AND s.shipping_limit_date IS NULL;

INSERT INTO @results (test, expected, actual)
SELECT 'products: numbers lost in conversion', 0, COUNT(*)
FROM bronze.products b
JOIN silver.products s ON s.product_id = CAST(etl.clean_text(b.product_id) AS VARCHAR(32))
CROSS APPLY (VALUES (b.product_name_lenght,        s.product_name_length),
                    (b.product_description_lenght, s.product_description_length),
                    (b.product_photos_qty,         s.product_photos_qty),
                    (b.product_weight_g,           s.product_weight_g),
                    (b.product_length_cm,          s.product_length_cm),
                    (b.product_height_cm,          s.product_height_cm),
                    (b.product_width_cm,           s.product_width_cm)) v (raw_value, silver_value)
WHERE etl.clean_text(v.raw_value) <> '' AND v.silver_value IS NULL;

-- 4. Category names: translation was used wherever one exists, and no hidden CHAR(13)
INSERT INTO @results (test, expected, actual)
SELECT 'products that ignored an existing translation', 0, COUNT(*)
FROM silver.products p
JOIN silver.category_translation t ON t.product_category_name = p.product_category_name
WHERE p.product_category_name_en <> t.product_category_name_english
UNION ALL
SELECT 'English names with CHAR(13)', 0, COUNT(*)
FROM silver.category_translation
WHERE product_category_name_english LIKE '%' + CHAR(13) + '%';

-- 5. Zip prefixes are 5 characters, states are 27 two-letter codes
INSERT INTO @results (test, expected, actual)
SELECT 'shortest customer zip prefix', 5, MIN(LEN(customer_zip_code_prefix)) FROM silver.customers UNION ALL
SELECT 'longest customer zip prefix',  5, MAX(LEN(customer_zip_code_prefix)) FROM silver.customers UNION ALL
SELECT 'distinct customer states',    27, COUNT(DISTINCT customer_state)     FROM silver.customers UNION ALL
SELECT 'states that are not two letters', 0, COUNT(*) FROM silver.customers WHERE customer_state NOT LIKE '[A-Z][A-Z]';

-- 6. Both runs logged 6 Success rows with the same counts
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

-- For information: rows removed per table (duplicates or missing keys)
SELECT table_name, bronze_rows, silver_rows, bronze_rows - silver_rows AS removed
FROM @counts;

-- For information: categories with no English translation (they keep the Portuguese name)
SELECT p.product_category_name, COUNT(*) AS products
FROM silver.products p
WHERE p.product_category_name IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM silver.category_translation t
                  WHERE t.product_category_name = p.product_category_name)
GROUP BY p.product_category_name;

-- For information: products with no category at all (shown as 'unknown')
SELECT COUNT(*) AS products_unknown
FROM silver.products
WHERE product_category_name_en = 'unknown';
GO
