/*
  Rebuilds the star schema from silver (full refresh).

  Run it:  EXEC gold.load_gold;

  One transaction for all tables. Log rows are kept in a table variable
  because it survives a ROLLBACK.
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
    @run_id UNIQUEIDENTIFIER = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @run_id IS NULL SET @run_id = NEWID();

    DECLARE @log TABLE (
        table_name  VARCHAR(100),
        start_time  DATETIME2(0),
        end_time    DATETIME2(0),
        rows_loaded INT
    );
    DECLARE @table_name VARCHAR(100) = 'gold.load_gold',
            @start      DATETIME2(0) = SYSDATETIME(),
            @rows       INT,
            @error      NVARCHAR(4000);

    BEGIN TRY
        BEGIN TRAN;

        -- 1. Empty facts, then dimensions
        TRUNCATE TABLE gold.fact_sales;
        TRUNCATE TABLE gold.fact_orders;

        -- can't TRUNCATE a table referenced by a foreign key
        DELETE FROM gold.dim_customer;
        DELETE FROM gold.dim_seller;
        DELETE FROM gold.dim_product;
        DELETE FROM gold.dim_date;

        -- restart keys at 1 (RESEED 0 on a never-used table would start at 0)
        IF (SELECT last_value FROM sys.identity_columns WHERE object_id = OBJECT_ID('gold.dim_customer')) IS NOT NULL
            DBCC CHECKIDENT ('gold.dim_customer', RESEED, 0) WITH NO_INFOMSGS;
        IF (SELECT last_value FROM sys.identity_columns WHERE object_id = OBJECT_ID('gold.dim_seller')) IS NOT NULL
            DBCC CHECKIDENT ('gold.dim_seller', RESEED, 0) WITH NO_INFOMSGS;
        IF (SELECT last_value FROM sys.identity_columns WHERE object_id = OBJECT_ID('gold.dim_product')) IS NOT NULL
            DBCC CHECKIDENT ('gold.dim_product', RESEED, 0) WITH NO_INFOMSGS;

        -- 2. dim_date
        SELECT @table_name = 'gold.dim_date', @start = SYSDATETIME();

        DECLARE @first DATE, @last DATE;
        SELECT @first = MIN(CAST(v.d AS DATE)), @last = MAX(CAST(v.d AS DATE))
        FROM silver.orders o
        CROSS APPLY (VALUES (o.order_purchase_timestamp), (o.order_approved_at),
                            (o.order_delivered_carrier_date), (o.order_delivered_customer_date),
                            (o.order_estimated_delivery_date)) v (d);

        WITH digits AS (
            SELECT n FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) x (n)
        ),
        numbers AS (
            SELECT a.n + 10 * b.n + 100 * c.n + 1000 * d.n AS n
            FROM digits a CROSS JOIN digits b CROSS JOIN digits c CROSS JOIN digits d
        ),
        days AS (
            SELECT DATEADD(DAY, n, @first) AS d
            FROM numbers
            WHERE n <= DATEDIFF(DAY, @first, @last)
        )
        INSERT INTO gold.dim_date (date_key, full_date, year, quarter, month, month_name,
                                   year_month, day_of_month, day_of_week, day_name, is_weekend)
        SELECT YEAR(d) * 10000 + MONTH(d) * 100 + DAY(d),
               d, YEAR(d), DATEPART(QUARTER, d), MONTH(d), DATENAME(MONTH, d),
               CONVERT(CHAR(7), d, 120), DAY(d),
               -- 1 = Monday for any DATEFIRST
               (DATEPART(WEEKDAY, d) + @@DATEFIRST - 2) % 7 + 1,
               DATENAME(WEEKDAY, d),
               CASE WHEN (DATEPART(WEEKDAY, d) + @@DATEFIRST - 2) % 7 + 1 >= 6 THEN 1 ELSE 0 END
        FROM days;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        -- 3. dim_customer: address from the latest order
        SELECT @table_name = 'gold.dim_customer', @start = SYSDATETIME();

        INSERT INTO gold.dim_customer (customer_unique_id, zip_code_prefix, city, state)
        SELECT customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
        FROM (
            SELECT c.customer_unique_id, c.customer_zip_code_prefix, c.customer_city, c.customer_state,
                   ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                                      ORDER BY o.order_purchase_timestamp DESC,
                                               c.customer_id) AS rn   -- tie-break
            FROM silver.customers c
            LEFT JOIN silver.orders o ON o.customer_id = c.customer_id
        ) latest
        WHERE rn = 1
        ORDER BY customer_unique_id;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        -- 4. dim_seller
        SELECT @table_name = 'gold.dim_seller', @start = SYSDATETIME();

        INSERT INTO gold.dim_seller (seller_id, zip_code_prefix, city, state)
        SELECT seller_id, seller_zip_code_prefix, seller_city, seller_state
        FROM silver.sellers
        ORDER BY seller_id;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        -- 5. dim_product
        SELECT @table_name = 'gold.dim_product', @start = SYSDATETIME();

        INSERT INTO gold.dim_product (product_id, category_name_pt, category_name_en,
                                      photos_qty, weight_g, length_cm, height_cm, width_cm)
        SELECT product_id, product_category_name, product_category_name_en,
               product_photos_qty, product_weight_g, product_length_cm, product_height_cm, product_width_cm
        FROM silver.products
        ORDER BY product_id;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        -- 6. fact_orders: LEFT JOIN keeps orders with no items
        SELECT @table_name = 'gold.fact_orders', @start = SYSDATETIME();

        INSERT INTO gold.fact_orders (
            order_id, customer_key, purchase_date_key, delivered_date_key, estimated_date_key,
            order_status, item_count, items_value, freight_value, order_total,
            delivery_days, delay_days, is_delivered, is_late)
        SELECT o.order_id,
               dc.customer_key,
               YEAR(o.order_purchase_timestamp) * 10000 + MONTH(o.order_purchase_timestamp) * 100 + DAY(o.order_purchase_timestamp),
               YEAR(o.order_delivered_customer_date) * 10000 + MONTH(o.order_delivered_customer_date) * 100 + DAY(o.order_delivered_customer_date),
               YEAR(o.order_estimated_delivery_date) * 10000 + MONTH(o.order_estimated_delivery_date) * 100 + DAY(o.order_estimated_delivery_date),
               o.order_status,
               ISNULL(i.item_count, 0),
               ISNULL(i.items_value, 0),
               ISNULL(i.freight_value, 0),
               ISNULL(i.items_value, 0) + ISNULL(i.freight_value, 0),
               DATEDIFF(DAY, o.order_purchase_timestamp, o.order_delivered_customer_date),
               DATEDIFF(DAY, o.order_estimated_delivery_date, o.order_delivered_customer_date),
               f.is_delivered,
               CASE WHEN f.is_delivered = 0 THEN NULL
                    WHEN CAST(o.order_delivered_customer_date AS DATE) > CAST(o.order_estimated_delivery_date AS DATE) THEN 1
                    ELSE 0 END
        FROM silver.orders o
        JOIN silver.customers c   ON c.customer_id = o.customer_id
        JOIN gold.dim_customer dc ON dc.customer_unique_id = c.customer_unique_id
        LEFT JOIN (
            SELECT order_id, COUNT(*) AS item_count, SUM(price) AS items_value, SUM(freight_value) AS freight_value
            FROM silver.order_items
            GROUP BY order_id
        ) i ON i.order_id = o.order_id
        CROSS APPLY (
            SELECT CASE WHEN o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
                        THEN 1 ELSE 0 END AS is_delivered
        ) f;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        -- 7. fact_sales
        SELECT @table_name = 'gold.fact_sales', @start = SYSDATETIME();

        INSERT INTO gold.fact_sales (
            order_id, order_item_id, customer_key, product_key, seller_key, order_date_key,
            order_status, price, freight_value, item_total)
        SELECT i.order_id, i.order_item_id, dc.customer_key, dp.product_key, ds.seller_key,
               YEAR(o.order_purchase_timestamp) * 10000 + MONTH(o.order_purchase_timestamp) * 100 + DAY(o.order_purchase_timestamp),
               o.order_status, i.price, i.freight_value, i.price + i.freight_value
        FROM silver.order_items i
        JOIN silver.orders o      ON o.order_id = i.order_id
        JOIN silver.customers c   ON c.customer_id = o.customer_id
        JOIN gold.dim_customer dc ON dc.customer_unique_id = c.customer_unique_id
        JOIN gold.dim_product dp  ON dp.product_id = i.product_id
        JOIN gold.dim_seller ds   ON ds.seller_id = i.seller_id;
        SET @rows = @@ROWCOUNT;
        INSERT INTO @log VALUES (@table_name, @start, SYSDATETIME(), @rows);

        COMMIT;

        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, end_time, rows_loaded, status)
        SELECT @run_id, 'gold', table_name, start_time, end_time, rows_loaded, 'Success'
        FROM @log;
    END TRY
    BEGIN CATCH
        SET @error = ERROR_MESSAGE();
        IF @@TRANCOUNT > 0 ROLLBACK;

        -- the whole transaction was rolled back, so every table is Failed
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, end_time, rows_loaded, status, error_message)
        SELECT @run_id, 'gold', table_name, start_time, end_time, 0, 'Failed',
               'Rolled back because ' + @table_name + ' failed'
        FROM @log
        UNION ALL
        SELECT @run_id, 'gold', @table_name, @start, SYSDATETIME(), NULL, 'Failed', @error;

        THROW;
    END CATCH;
END;
GO
