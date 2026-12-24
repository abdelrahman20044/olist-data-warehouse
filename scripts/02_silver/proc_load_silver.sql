/*
  proc_load_silver.sql
  Loads the 6 silver tables from bronze (full refresh).

  Run it:  EXEC silver.load_silver;

  Every table follows the same three steps. Read each INSERT from the inside out:
    cleaned : (inner query) remove line endings and spaces, turn '' into NULL, convert types
    ranked  : (middle query) number the rows that share a business key (ROW_NUMBER)
    outer   : keep row 1 of each key; rows without a key were skipped in "ranked"

  Why subqueries and not WITH (CTEs)? SQL Server cannot inline a scalar function
  such as etl.clean_text in a query that has a CTE. It would call the function
  once per value, which made this load several times slower.

  The number of rows skipped or removed = bronze rows - silver rows.

  TRY_CAST / TRY_CONVERT give NULL for a bad value instead of an error.
  If a bad value lands in a NOT NULL column (e.g. price), the INSERT fails:
  the table keeps its old rows and the log shows Failed with the column name.
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
    @run_id UNIQUEIDENTIFIER = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @run_id IS NULL SET @run_id = NEWID();

    DECLARE @log_id INT,   -- log row of the table being loaded right now
            @rows   INT;

    BEGIN TRY

        ------------------------------------------------------------------
        -- 1. category_translation (first: products needs it)
        ------------------------------------------------------------------
        -- The log row goes in BEFORE the transaction, so a rollback cannot remove it.
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.category_translation', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.category_translation;

        INSERT INTO silver.category_translation (product_category_name, product_category_name_english)
        SELECT product_category_name, product_category_name_english
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_category_name
                                         ORDER BY product_category_name_english) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(product_category_name), '')         AS product_category_name,
                       NULLIF(etl.clean_text(product_category_name_english), '') AS product_category_name_english
                FROM bronze.category_translation
            ) AS cleaned
            WHERE product_category_name IS NOT NULL
        ) AS ranked
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;   -- read it at once: the next statement resets it
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

        ------------------------------------------------------------------
        -- 2. products
        ------------------------------------------------------------------
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.products', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.products;

        -- Numbers go text -> DECIMAL -> INT, because '40.0' cannot be cast straight to INT.
        INSERT INTO silver.products (
            product_id, product_category_name, product_category_name_en,
            product_name_length, product_description_length, product_photos_qty,
            product_weight_g, product_length_cm, product_height_cm, product_width_cm)
        SELECT r.product_id,
               r.product_category_name,
               -- English name; else the Portuguese name; else 'unknown'
               COALESCE(t.product_category_name_english, r.product_category_name, 'unknown'),
               r.product_name_length, r.product_description_length, r.product_photos_qty,
               r.product_weight_g, r.product_length_cm, r.product_height_cm, r.product_width_cm
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_id
                                         ORDER BY product_category_name) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(product_id), '')            AS product_id,
                       NULLIF(etl.clean_text(product_category_name), '') AS product_category_name,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_name_lenght), '')        AS DECIMAL(10,2)) AS INT) AS product_name_length,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_description_lenght), '') AS DECIMAL(10,2)) AS INT) AS product_description_length,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_photos_qty), '')         AS DECIMAL(10,2)) AS INT) AS product_photos_qty,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_weight_g), '')           AS DECIMAL(10,2)) AS INT) AS product_weight_g,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_length_cm), '')          AS DECIMAL(10,2)) AS INT) AS product_length_cm,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_height_cm), '')          AS DECIMAL(10,2)) AS INT) AS product_height_cm,
                       TRY_CAST(TRY_CAST(NULLIF(etl.clean_text(product_width_cm), '')           AS DECIMAL(10,2)) AS INT) AS product_width_cm
                FROM bronze.products
            ) AS cleaned
            WHERE product_id IS NOT NULL
        ) AS r
        LEFT JOIN silver.category_translation t   -- LEFT: keep products with no translation
               ON t.product_category_name = r.product_category_name
        WHERE r.rn = 1;
        SET @rows = @@ROWCOUNT;
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

        ------------------------------------------------------------------
        -- 3. customers
        ------------------------------------------------------------------
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.customers', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.customers;

        INSERT INTO silver.customers (
            customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state)
        SELECT customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY customer_id
                                         ORDER BY customer_unique_id) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(customer_id), '')        AS customer_id,
                       NULLIF(etl.clean_text(customer_unique_id), '') AS customer_unique_id,
                       -- pad with zeros: '1409' -> '01409'; an empty zip stays NULL
                       RIGHT('00000' + NULLIF(etl.clean_text(customer_zip_code_prefix), ''), 5) AS customer_zip_code_prefix,
                       NULLIF(etl.clean_text(customer_city), '')         AS customer_city,
                       UPPER(NULLIF(etl.clean_text(customer_state), '')) AS customer_state
                FROM bronze.customers
            ) AS cleaned
            WHERE customer_id IS NOT NULL
        ) AS ranked
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

        ------------------------------------------------------------------
        -- 4. sellers (same rules as customers)
        ------------------------------------------------------------------
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.sellers', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.sellers;

        INSERT INTO silver.sellers (seller_id, seller_zip_code_prefix, seller_city, seller_state)
        SELECT seller_id, seller_zip_code_prefix, seller_city, seller_state
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY seller_id
                                         ORDER BY seller_zip_code_prefix) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(seller_id), '') AS seller_id,
                       RIGHT('00000' + NULLIF(etl.clean_text(seller_zip_code_prefix), ''), 5) AS seller_zip_code_prefix,
                       NULLIF(etl.clean_text(seller_city), '')         AS seller_city,
                       UPPER(NULLIF(etl.clean_text(seller_state), '')) AS seller_state
                FROM bronze.sellers
            ) AS cleaned
            WHERE seller_id IS NOT NULL
        ) AS ranked
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

        ------------------------------------------------------------------
        -- 5. orders
        ------------------------------------------------------------------
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.orders', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.orders;

        -- Style 120 = yyyy-mm-dd hh:mi:ss, so the server language cannot swap day and month.
        INSERT INTO silver.orders (
            order_id, customer_id, order_status, order_purchase_timestamp, order_approved_at,
            order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date)
        SELECT order_id, customer_id, order_status, order_purchase_timestamp, order_approved_at,
               order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY order_id
                                         ORDER BY order_purchase_timestamp DESC) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(order_id), '')            AS order_id,
                       NULLIF(etl.clean_text(customer_id), '')         AS customer_id,
                       LOWER(NULLIF(etl.clean_text(order_status), '')) AS order_status,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(order_purchase_timestamp), ''), 120)      AS order_purchase_timestamp,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(order_approved_at), ''), 120)             AS order_approved_at,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(order_delivered_carrier_date), ''), 120)  AS order_delivered_carrier_date,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(order_delivered_customer_date), ''), 120) AS order_delivered_customer_date,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(order_estimated_delivery_date), ''), 120) AS order_estimated_delivery_date
                FROM bronze.orders
            ) AS cleaned
            WHERE order_id IS NOT NULL
              AND customer_id IS NOT NULL
        ) AS ranked
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

        ------------------------------------------------------------------
        -- 6. order_items
        ------------------------------------------------------------------
        INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
        VALUES (@run_id, 'silver', 'silver.order_items', SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRAN;
        TRUNCATE TABLE silver.order_items;

        INSERT INTO silver.order_items (
            order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value)
        SELECT order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY order_id, order_item_id
                                         ORDER BY shipping_limit_date DESC) AS rn
            FROM (
                SELECT NULLIF(etl.clean_text(order_id), '')                       AS order_id,
                       TRY_CAST(NULLIF(etl.clean_text(order_item_id), '') AS INT) AS order_item_id,
                       NULLIF(etl.clean_text(product_id), '')                     AS product_id,
                       NULLIF(etl.clean_text(seller_id), '')                      AS seller_id,
                       TRY_CONVERT(DATETIME2(0), NULLIF(etl.clean_text(shipping_limit_date), ''), 120) AS shipping_limit_date,
                       TRY_CAST(NULLIF(etl.clean_text(price), '')         AS DECIMAL(10,2)) AS price,
                       TRY_CAST(NULLIF(etl.clean_text(freight_value), '') AS DECIMAL(10,2)) AS freight_value
                FROM bronze.order_items
            ) AS cleaned
            WHERE order_id IS NOT NULL
              AND order_item_id IS NOT NULL
        ) AS ranked
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;
        COMMIT;

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
        WHERE log_id = @log_id;

    END TRY
    BEGIN CATCH
        -- Undo the current table first, then log outside any transaction.
        -- Tables that already committed stay loaded.
        IF @@TRANCOUNT > 0 ROLLBACK;

        UPDATE etl.load_log
        SET status = 'Failed', end_time = SYSDATETIME(), error_message = ERROR_MESSAGE()
        WHERE log_id = @log_id;

        THROW;
    END CATCH;
END;
GO
