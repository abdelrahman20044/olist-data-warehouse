/*
  Runs the whole pipeline: bronze -> silver -> silver checks -> gold -> gold checks.
  A failed ERROR check stops the run. Bad silver data never reaches gold, but gold
  has already committed when its own checks run.

  Run it:  EXEC etl.run_all @data_path = 'C:\olist-warehouse\data\';
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE etl.run_all
    @data_path NVARCHAR(260) = 'C:\olist-warehouse\data\'
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @run_id UNIQUEIDENTIFIER = NEWID(), @log_id INT;

    INSERT INTO etl.load_log (run_id, layer, table_name, start_time, status)
    VALUES (@run_id, 'run', 'run_all', SYSDATETIME(), 'Running');
    SET @log_id = SCOPE_IDENTITY();

    BEGIN TRY
        EXEC bronze.load_bronze @data_path = @data_path, @run_id = @run_id;

        EXEC silver.load_silver         @run_id = @run_id;
        EXEC etl.run_quality_checks     @run_id = @run_id, @layer = 'silver';
        EXEC etl.stop_on_failed_checks  @run_id = @run_id, @layer = 'silver';

        EXEC gold.load_gold             @run_id = @run_id;
        EXEC etl.run_quality_checks     @run_id = @run_id, @layer = 'gold';
        EXEC etl.stop_on_failed_checks  @run_id = @run_id, @layer = 'gold';

        UPDATE etl.load_log SET status = 'Success', end_time = SYSDATETIME() WHERE log_id = @log_id;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        UPDATE etl.load_log
        SET status = 'Failed', end_time = SYSDATETIME(), error_message = ERROR_MESSAGE()
        WHERE log_id = @log_id;
        THROW;
    END CATCH;

    SELECT layer, table_name, rows_loaded, status
    FROM etl.load_log WHERE run_id = @run_id ORDER BY log_id;

    SELECT severity, COUNT(*) AS checks, SUM(CASE WHEN status = 'FAIL' THEN 1 ELSE 0 END) AS failed_checks
    FROM etl.dq_results WHERE run_id = @run_id GROUP BY severity;
END;
GO
