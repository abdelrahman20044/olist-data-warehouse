/*
  Creates the log table, the quality-check table and the text-cleaning function.
  Re-running this drops the run history.
*/
USE OlistDW;
GO

DROP TABLE IF EXISTS etl.load_log;
CREATE TABLE etl.load_log (
    log_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_load_log PRIMARY KEY,
    run_id        UNIQUEIDENTIFIER  NOT NULL,  -- one per run
    layer         VARCHAR(10)       NOT NULL,  -- bronze / silver / gold / run
    table_name    VARCHAR(100)      NOT NULL,  -- e.g. bronze.orders
    source_file   NVARCHAR(260)     NULL,
    start_time    DATETIME2(0)      NOT NULL,
    end_time      DATETIME2(0)      NULL,
    rows_loaded   INT               NULL,
    status        VARCHAR(10)       NOT NULL,  -- Running / Success / Failed
    error_message NVARCHAR(4000)    NULL
);
GO

DROP TABLE IF EXISTS etl.dq_results;
CREATE TABLE etl.dq_results (
    dq_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dq_results PRIMARY KEY,
    run_id      UNIQUEIDENTIFIER  NOT NULL,
    check_name  VARCHAR(100)      NOT NULL,
    layer       VARCHAR(10)       NOT NULL,
    severity    VARCHAR(10)       NOT NULL,    -- ERROR / WARN
    failed_rows INT               NOT NULL,    -- 0 = pass
    status      VARCHAR(4)        NOT NULL,    -- PASS / FAIL
    checked_at  DATETIME2(0)      NOT NULL
);
GO

-- TRIM alone doesn't remove CR / LF.
CREATE OR ALTER FUNCTION etl.clean_text (@x NVARCHAR(4000))
RETURNS NVARCHAR(4000)
AS
BEGIN
    RETURN TRIM(REPLACE(REPLACE(@x, CHAR(13), ''), CHAR(10), ''));
END;
GO
