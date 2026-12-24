/*
  ddl_bronze.sql
  Six raw tables, one per CSV. Every column is NVARCHAR(255) NULL, so a bad
  value never breaks the load; typing and cleaning are silver's job.
  Column names and order match the CSV headers exactly (including the
  misspelled "lenght"), because BULK INSERT maps columns by position.
*/
USE OlistDW;
GO

DROP TABLE IF EXISTS bronze.orders;
CREATE TABLE bronze.orders (
    order_id                      NVARCHAR(255) NULL,
    customer_id                   NVARCHAR(255) NULL,
    order_status                  NVARCHAR(255) NULL,
    order_purchase_timestamp      NVARCHAR(255) NULL,
    order_approved_at             NVARCHAR(255) NULL,
    order_delivered_carrier_date  NVARCHAR(255) NULL,
    order_delivered_customer_date NVARCHAR(255) NULL,
    order_estimated_delivery_date NVARCHAR(255) NULL
);
GO

DROP TABLE IF EXISTS bronze.order_items;
CREATE TABLE bronze.order_items (
    order_id            NVARCHAR(255) NULL,
    order_item_id       NVARCHAR(255) NULL,
    product_id          NVARCHAR(255) NULL,
    seller_id           NVARCHAR(255) NULL,
    shipping_limit_date NVARCHAR(255) NULL,
    price               NVARCHAR(255) NULL,
    freight_value       NVARCHAR(255) NULL
);
GO

DROP TABLE IF EXISTS bronze.customers;
CREATE TABLE bronze.customers (
    customer_id              NVARCHAR(255) NULL,
    customer_unique_id       NVARCHAR(255) NULL,
    customer_zip_code_prefix NVARCHAR(255) NULL,
    customer_city            NVARCHAR(255) NULL,
    customer_state           NVARCHAR(255) NULL
);
GO

DROP TABLE IF EXISTS bronze.products;
CREATE TABLE bronze.products (
    product_id                 NVARCHAR(255) NULL,
    product_category_name      NVARCHAR(255) NULL,
    product_name_lenght        NVARCHAR(255) NULL,
    product_description_lenght NVARCHAR(255) NULL,
    product_photos_qty         NVARCHAR(255) NULL,
    product_weight_g           NVARCHAR(255) NULL,
    product_length_cm          NVARCHAR(255) NULL,
    product_height_cm          NVARCHAR(255) NULL,
    product_width_cm           NVARCHAR(255) NULL
);
GO

DROP TABLE IF EXISTS bronze.sellers;
CREATE TABLE bronze.sellers (
    seller_id              NVARCHAR(255) NULL,
    seller_zip_code_prefix NVARCHAR(255) NULL,
    seller_city            NVARCHAR(255) NULL,
    seller_state           NVARCHAR(255) NULL
);
GO

DROP TABLE IF EXISTS bronze.category_translation;
CREATE TABLE bronze.category_translation (
    product_category_name         NVARCHAR(255) NULL,
    product_category_name_english NVARCHAR(255) NULL
);
GO
