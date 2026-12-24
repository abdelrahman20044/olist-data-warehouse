/*
  Writes one row per check into etl.dq_results.
  ERROR = problem in the warehouse, WARN = issue in the source data.
  @layer = 'silver' or 'gold' records one layer only; NULL records all checks.
  etl.stop_on_failed_checks decides if a failed check stops the run.
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE etl.run_quality_checks
    @run_id UNIQUEIDENTIFIER = NULL,
    @layer  VARCHAR(10)      = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @run_id IS NULL SET @run_id = NEWID();

    DECLARE @checks TABLE (check_name VARCHAR(100), layer VARCHAR(10), severity VARCHAR(10), failed_rows INT);

    -- Rows removed between bronze and silver
    INSERT INTO @checks
    SELECT 'silver.orders rows removed',               'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.orders)               - (SELECT COUNT(*) FROM silver.orders))      UNION ALL
    SELECT 'silver.order_items rows removed',          'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.order_items)          - (SELECT COUNT(*) FROM silver.order_items)) UNION ALL
    SELECT 'silver.customers rows removed',            'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.customers)            - (SELECT COUNT(*) FROM silver.customers))   UNION ALL
    SELECT 'silver.products rows removed',             'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.products)             - (SELECT COUNT(*) FROM silver.products))    UNION ALL
    SELECT 'silver.sellers rows removed',              'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.sellers)              - (SELECT COUNT(*) FROM silver.sellers))     UNION ALL
    SELECT 'silver.category_translation rows removed', 'silver', 'WARN', ABS((SELECT COUNT(*) FROM bronze.category_translation) - (SELECT COUNT(*) FROM silver.category_translation));

    -- Empty business keys
    INSERT INTO @checks
    SELECT 'silver.orders NULL key',               'silver', 'ERROR', COUNT(*) FROM silver.orders      WHERE NULLIF(order_id, '') IS NULL    UNION ALL
    SELECT 'silver.order_items NULL key',          'silver', 'ERROR', COUNT(*) FROM silver.order_items WHERE NULLIF(order_id, '') IS NULL OR order_item_id IS NULL UNION ALL
    SELECT 'silver.customers NULL key',            'silver', 'ERROR', COUNT(*) FROM silver.customers   WHERE NULLIF(customer_id, '') IS NULL UNION ALL
    SELECT 'silver.products NULL key',             'silver', 'ERROR', COUNT(*) FROM silver.products    WHERE NULLIF(product_id, '') IS NULL  UNION ALL
    SELECT 'silver.sellers NULL key',              'silver', 'ERROR', COUNT(*) FROM silver.sellers     WHERE NULLIF(seller_id, '') IS NULL   UNION ALL
    SELECT 'silver.category_translation NULL key', 'silver', 'ERROR', COUNT(*) FROM silver.category_translation WHERE NULLIF(product_category_name, '') IS NULL;

    -- Bad values and missing translations
    INSERT INTO @checks
    SELECT 'silver.orders delivered before purchase', 'silver', 'WARN', COUNT(*)
    FROM silver.orders WHERE order_delivered_customer_date < order_purchase_timestamp UNION ALL
    SELECT 'silver.order_items negative price or freight', 'silver', 'ERROR', COUNT(*)
    FROM silver.order_items WHERE price < 0 OR freight_value < 0 UNION ALL
    SELECT 'silver.products category without translation', 'silver', 'WARN', COUNT(*)
    FROM silver.products p
    WHERE p.product_category_name IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM silver.category_translation t WHERE t.product_category_name = p.product_category_name);

    -- Duplicate business keys in the dimensions
    INSERT INTO @checks
    SELECT 'gold.dim_customer duplicate key', 'gold', 'ERROR', COUNT(*) - COUNT(DISTINCT customer_unique_id) FROM gold.dim_customer UNION ALL
    SELECT 'gold.dim_seller duplicate key',   'gold', 'ERROR', COUNT(*) - COUNT(DISTINCT seller_id)          FROM gold.dim_seller   UNION ALL
    SELECT 'gold.dim_product duplicate key',  'gold', 'ERROR', COUNT(*) - COUNT(DISTINCT product_id)         FROM gold.dim_product  UNION ALL
    SELECT 'gold.dim_date duplicate key',     'gold', 'ERROR', COUNT(*) - COUNT(DISTINCT full_date)          FROM gold.dim_date;

    -- Gold vs silver (CEILING so a few cents still count as a difference)
    INSERT INTO @checks
    SELECT 'gold.fact_sales rows vs silver',  'gold', 'ERROR', ABS((SELECT COUNT(*) FROM gold.fact_sales)  - (SELECT COUNT(*) FROM silver.order_items)) UNION ALL
    SELECT 'gold.fact_orders rows vs silver', 'gold', 'ERROR', ABS((SELECT COUNT(*) FROM gold.fact_orders) - (SELECT COUNT(*) FROM silver.orders))      UNION ALL
    SELECT 'gold.fact_sales SUM(price) vs silver', 'gold', 'ERROR',
           CAST(CEILING(ABS(ISNULL((SELECT SUM(price) FROM gold.fact_sales), 0) - ISNULL((SELECT SUM(price) FROM silver.order_items), 0))) AS INT);

    -- Orphan keys
    INSERT INTO @checks
    SELECT 'gold.fact_sales orphan customer_key', 'gold', 'ERROR', COUNT(*) FROM gold.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_customer d WHERE d.customer_key = f.customer_key) UNION ALL
    SELECT 'gold.fact_sales orphan product_key',  'gold', 'ERROR', COUNT(*) FROM gold.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_product d WHERE d.product_key = f.product_key)    UNION ALL
    SELECT 'gold.fact_sales orphan seller_key',   'gold', 'ERROR', COUNT(*) FROM gold.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_seller d WHERE d.seller_key = f.seller_key)       UNION ALL
    SELECT 'gold.fact_sales orphan date key',     'gold', 'ERROR', COUNT(*) FROM gold.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.order_date_key)       UNION ALL
    SELECT 'gold.fact_orders orphan customer_key', 'gold', 'ERROR', COUNT(*) FROM gold.fact_orders f WHERE NOT EXISTS (SELECT 1 FROM gold.dim_customer d WHERE d.customer_key = f.customer_key) UNION ALL
    SELECT 'gold.fact_orders orphan date key',    'gold', 'ERROR', COUNT(*) FROM gold.fact_orders f
    WHERE NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.purchase_date_key)
       OR (f.delivered_date_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.delivered_date_key))
       OR (f.estimated_date_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM gold.dim_date d WHERE d.date_key = f.estimated_date_key));

    INSERT INTO @checks
    SELECT 'gold.fact_orders orders with no items', 'gold', 'WARN', COUNT(*) FROM gold.fact_orders WHERE item_count = 0;

    INSERT INTO etl.dq_results (run_id, check_name, layer, severity, failed_rows, status, checked_at)
    SELECT @run_id, check_name, layer, severity, failed_rows,
           CASE WHEN failed_rows = 0 THEN 'PASS' ELSE 'FAIL' END, SYSDATETIME()
    FROM @checks
    WHERE @layer IS NULL OR layer = @layer;
END;
GO
