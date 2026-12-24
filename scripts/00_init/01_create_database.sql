/*
  Creates the OlistDW database if it does not exist yet.
*/
USE master;
GO

IF DB_ID('OlistDW') IS NULL
    CREATE DATABASE OlistDW;
GO

USE OlistDW;
GO

-- no parallel plans: on SQL Server 2022 RTM the gold load hung with its
-- threads waiting for each other (CXSYNC_PORT)
ALTER DATABASE SCOPED CONFIGURATION SET MAXDOP = 1;
GO
