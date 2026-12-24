/*
  Writes one row per check into etl.dq_results.
  ERROR = problem in the warehouse, WARN = issue in the source data.
  @layer = 'silver' or 'gold' records one layer only; NULL records all checks.
  etl.stop_on_failed_checks decides if a failed check stops the run.

  There are no NULL key, duplicate key or orphan key checks on gold and silver tables:
  the primary keys, UNIQUE constraints and foreign keys already make those impossible.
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

    -- Unexpected values
    INSERT INTO @checks
    SELECT 'silver.orders unknown order_status', 'silver', 'ERROR', COUNT(*)
    FROM silver.orders
    WHERE order_status NOT IN ('delivered', 'shipped', 'canceled', 'unavailable', 'invoiced', 'processing', 'created', 'approved') UNION ALL
    SELECT 'silver.orders purchase date out of range', 'silver', 'ERROR', COUNT(*)
    FROM silver.orders WHERE order_purchase_timestamp < '20160101' OR order_purchase_timestamp > SYSDATETIME() UNION ALL
    SELECT 'silver.customers bad state', 'silver', 'ERROR', COUNT(*)
    FROM silver.customers
    WHERE customer_state IS NULL
       OR customer_state COLLATE Latin1_General_BIN NOT LIKE '[A-Z][A-Z]';  -- BIN: plain capital letters only

    -- Rows that gold would drop in its joins (silver has no foreign keys)
    INSERT INTO @checks
    SELECT 'silver.orders customer not in customers',    'silver', 'ERROR', COUNT(*) FROM silver.orders o      WHERE NOT EXISTS (SELECT 1 FROM silver.customers c WHERE c.customer_id = o.customer_id) UNION ALL
    SELECT 'silver.order_items order not in orders',     'silver', 'ERROR', COUNT(*) FROM silver.order_items i WHERE NOT EXISTS (SELECT 1 FROM silver.orders o WHERE o.order_id = i.order_id)          UNION ALL
    SELECT 'silver.order_items product not in products', 'silver', 'ERROR', COUNT(*) FROM silver.order_items i WHERE NOT EXISTS (SELECT 1 FROM silver.products p WHERE p.product_id = i.product_id)    UNION ALL
    SELECT 'silver.order_items seller not in sellers',   'silver', 'ERROR', COUNT(*) FROM silver.order_items i WHERE NOT EXISTS (SELECT 1 FROM silver.sellers s WHERE s.seller_id = i.seller_id);

    -- Gold vs silver (CEILING so a few cents still count as a difference)
    INSERT INTO @checks
    SELECT 'gold.fact_sales rows vs silver',  'gold', 'ERROR', ABS((SELECT COUNT(*) FROM gold.fact_sales)  - (SELECT COUNT(*) FROM silver.order_items)) UNION ALL
    SELECT 'gold.fact_orders rows vs silver', 'gold', 'ERROR', ABS((SELECT COUNT(*) FROM gold.fact_orders) - (SELECT COUNT(*) FROM silver.orders))      UNION ALL
    SELECT 'gold.fact_sales SUM(price) vs silver', 'gold', 'ERROR',
           CAST(CEILING(ABS(ISNULL((SELECT SUM(price) FROM gold.fact_sales), 0) - ISNULL((SELECT SUM(price) FROM silver.order_items), 0))) AS INT) UNION ALL
    SELECT 'gold.fact_sales SUM(freight) vs silver', 'gold', 'ERROR',
           CAST(CEILING(ABS(ISNULL((SELECT SUM(freight_value) FROM gold.fact_sales), 0) - ISNULL((SELECT SUM(freight_value) FROM silver.order_items), 0))) AS INT) UNION ALL
    SELECT 'gold.dim_customer rows vs distinct people', 'gold', 'ERROR',
           ABS((SELECT COUNT(*) FROM gold.dim_customer) - (SELECT COUNT(DISTINCT customer_unique_id) FROM silver.customers));

    -- Inside gold
    INSERT INTO @checks
    SELECT 'gold.fact_orders item_count vs fact_sales', 'gold', 'ERROR',
           ABS(ISNULL((SELECT SUM(item_count) FROM gold.fact_orders), 0) - (SELECT COUNT(*) FROM gold.fact_sales)) UNION ALL
    SELECT 'gold.fact_orders is_late inconsistent', 'gold', 'ERROR', COUNT(*)
    FROM gold.fact_orders
    WHERE (is_delivered = 1 AND is_late IS NULL) OR (is_delivered = 0 AND is_late IS NOT NULL);

    INSERT INTO @checks
    SELECT 'gold.fact_orders orders with no items', 'gold', 'WARN', COUNT(*) FROM gold.fact_orders WHERE item_count = 0;

    INSERT INTO etl.dq_results (run_id, check_name, layer, severity, failed_rows, status, checked_at)
    SELECT @run_id, check_name, layer, severity, failed_rows,
           CASE WHEN failed_rows = 0 THEN 'PASS' ELSE 'FAIL' END, SYSDATETIME()
    FROM @checks
    WHERE @layer IS NULL OR layer = @layer;
END;
GO
