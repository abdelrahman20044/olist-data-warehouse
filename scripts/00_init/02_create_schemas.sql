/*
  02_create_schemas.sql
  One schema per layer, plus etl for logging and orchestration.
  CREATE SCHEMA must be the first statement in its batch, so it is wrapped
  in EXEC to allow the IF check in front of it.
*/
USE OlistDW;
GO

IF SCHEMA_ID('bronze') IS NULL EXEC ('CREATE SCHEMA bronze');
IF SCHEMA_ID('silver') IS NULL EXEC ('CREATE SCHEMA silver');
IF SCHEMA_ID('gold')   IS NULL EXEC ('CREATE SCHEMA gold');
IF SCHEMA_ID('etl')    IS NULL EXEC ('CREATE SCHEMA etl');
GO
