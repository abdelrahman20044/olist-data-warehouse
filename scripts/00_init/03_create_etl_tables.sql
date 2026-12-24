/*
  03_create_etl_tables.sql
  Creates the log table, the quality-check table and the text-cleaning function.
  WARNING: re-running this script drops both tables, so the run history is lost.
*/
USE OlistDW;
GO

-- One row per table load (or per whole run).
DROP TABLE IF EXISTS etl.load_log;
CREATE TABLE etl.load_log (
    log_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_load_log PRIMARY KEY,
    run_id        UNIQUEIDENTIFIER  NOT NULL,  -- same id for every row of one run
    layer         VARCHAR(10)       NOT NULL,  -- bronze / silver / gold / run
    table_name    VARCHAR(100)      NOT NULL,  -- e.g. bronze.orders
    source_file   NVARCHAR(260)     NULL,      -- CSV path (bronze only)
    start_time    DATETIME2(0)      NOT NULL,
    end_time      DATETIME2(0)      NULL,
    rows_loaded   INT               NULL,
    status        VARCHAR(10)       NOT NULL,  -- Running / Success / Failed
    error_message NVARCHAR(4000)    NULL
);
GO

-- One row per quality check per run (filled in phase 4).
DROP TABLE IF EXISTS etl.dq_results;
CREATE TABLE etl.dq_results (
    dq_id       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dq_results PRIMARY KEY,
    run_id      UNIQUEIDENTIFIER  NOT NULL,
    check_name  VARCHAR(100)      NOT NULL,
    layer       VARCHAR(10)       NOT NULL,
    severity    VARCHAR(10)       NOT NULL,    -- ERROR / WARN
    failed_rows INT               NOT NULL,    -- 0 means the rule holds
    status      VARCHAR(4)        NOT NULL,    -- PASS / FAIL
    checked_at  DATETIME2(0)      NOT NULL
);
GO

-- Removes carriage returns and line feeds, then trims spaces.
-- TRIM alone would leave the CHAR(13) of a Windows line ending in place.
-- A single RETURN expression lets SQL Server 2019+ inline it into the query.
CREATE OR ALTER FUNCTION etl.clean_text (@x NVARCHAR(4000))
RETURNS NVARCHAR(4000)
AS
BEGIN
    RETURN TRIM(REPLACE(REPLACE(@x, CHAR(13), ''), CHAR(10), ''));
END;
GO
