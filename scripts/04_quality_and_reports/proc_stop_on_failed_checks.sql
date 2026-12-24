/*
  Raises an error if any ERROR check of this run and layer failed.
  WARN checks never stop the run.
*/
USE OlistDW;
GO

CREATE OR ALTER PROCEDURE etl.stop_on_failed_checks
    @run_id UNIQUEIDENTIFIER,
    @layer  VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @failed NVARCHAR(2000), @message NVARCHAR(2048);

    SELECT @failed = STRING_AGG(check_name, ', ') WITHIN GROUP (ORDER BY dq_id)
    FROM etl.dq_results
    WHERE run_id = @run_id AND layer = @layer AND severity = 'ERROR' AND status = 'FAIL';

    IF @failed IS NOT NULL
    BEGIN
        SET @message = N'Quality check failed: ' + @failed;
        THROW 50001, @message, 1;
    END;
END;
GO
