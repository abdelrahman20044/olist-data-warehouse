/*
  Loads the 6 Olist CSVs into bronze (full refresh).

  Run it:  EXEC bronze.load_bronze;
           EXEC bronze.load_bronze @data_path = 'D:\somewhere\data\';
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @data_path NVARCHAR(260)    = 'C:\olist-warehouse\data\',
    @run_id    UNIQUEIDENTIFIER = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @run_id IS NULL SET @run_id = NEWID();

    -- add the last backslash if missing
    IF RIGHT(@data_path, 1) <> '\' SET @data_path = @data_path + '\';

    DECLARE @files TABLE (
        file_no    INT PRIMARY KEY,
        table_name VARCHAR(100),
        file_name  NVARCHAR(100)
    );
    INSERT INTO @files (file_no, table_name, file_name)
    VALUES (1, 'bronze.orders',               'olist_orders_dataset.csv'),
           (2, 'bronze.order_items',          'olist_order_items_dataset.csv'),
           (3, 'bronze.customers',            'olist_customers_dataset.csv'),
           (4, 'bronze.products',             'olist_products_dataset.csv'),
           (5, 'bronze.sellers',              'olist_sellers_dataset.csv'),
           (6, 'bronze.category_translation', 'product_category_name_translation.csv');

    DECLARE @file_no    INT = 1,
            @table_name VARCHAR(100),
            @file_path  NVARCHAR(400),
            @sql        NVARCHAR(MAX),
            @rows       INT,
            @log_id     INT;

    WHILE @file_no <= 6
    BEGIN
        SELECT @table_name = table_name,
               @file_path  = @data_path + file_name
        FROM @files
        WHERE file_no = @file_no;

        -- log before the transaction, so a rollback doesn't remove it
        INSERT INTO etl.load_log (run_id, layer, table_name, source_file, start_time, status)
        VALUES (@run_id, 'bronze', @table_name, @file_path, SYSDATETIME(), 'Running');
        SET @log_id = SCOPE_IDENTITY();

        BEGIN TRY
            -- if the load fails, the table keeps its old rows
            BEGIN TRAN;

            -- dynamic SQL because BULK INSERT can't take a variable path
            SET @sql = N'TRUNCATE TABLE ' + @table_name + N';
                BULK INSERT ' + @table_name + N'
                FROM ''' + REPLACE(@file_path, '''', '''''') + N'''
                WITH (
                    FORMAT          = ''CSV'',
                    FIRSTROW        = 2,
                    FIELDQUOTE      = ''"'',
                    FIELDTERMINATOR = '','',
                    ROWTERMINATOR   = ''0x0a'',
                    CODEPAGE        = ''65001'',  -- UTF-8
                    MAXERRORS       = 0,          -- default 10 skips bad rows silently
                    TABLOCK
                );';
            EXEC sys.sp_executesql @sql;

            SET @sql = N'SELECT @n = COUNT(*) FROM ' + @table_name + N';';
            EXEC sys.sp_executesql @sql, N'@n INT OUTPUT', @n = @rows OUTPUT;

            COMMIT;

            UPDATE etl.load_log
            SET status = 'Success', end_time = SYSDATETIME(), rows_loaded = @rows
            WHERE log_id = @log_id;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;

            UPDATE etl.load_log
            SET status = 'Failed', end_time = SYSDATETIME(), error_message = ERROR_MESSAGE()
            WHERE log_id = @log_id;

            THROW;
        END CATCH;

        SET @file_no += 1;
    END;
END;
GO
