/*
  01_create_database.sql
  Creates the OlistDW database if it does not exist yet.
  Safe to re-run: an existing database is left as it is.
*/
USE master;
GO

IF DB_ID('OlistDW') IS NULL
    CREATE DATABASE OlistDW;
GO
