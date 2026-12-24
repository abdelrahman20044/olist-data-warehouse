/*
  ddl_silver.sql
  Six typed tables. The primary key of each one is the business key, so a
  duplicate can never get into silver.
  dwh_load_ts is filled by its default when a row is inserted.
*/
USE OlistDW;
GO

DROP TABLE IF EXISTS silver.category_translation;
CREATE TABLE silver.category_translation (
    product_category_name         NVARCHAR(100) NOT NULL,
    product_category_name_english NVARCHAR(100) NOT NULL,
    dwh_load_ts                   DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_category_translation PRIMARY KEY (product_category_name)
);
GO

DROP TABLE IF EXISTS silver.products;
CREATE TABLE silver.products (
    product_id                 VARCHAR(32)   NOT NULL,
    product_category_name      NVARCHAR(100) NULL,
    product_category_name_en   NVARCHAR(100) NOT NULL,  -- never NULL: see the load procedure
    product_name_length        INT           NULL,      -- "lenght" in the source
    product_description_length INT           NULL,      -- "lenght" in the source
    product_photos_qty         INT           NULL,
    product_weight_g           INT           NULL,
    product_length_cm          INT           NULL,
    product_height_cm          INT           NULL,
    product_width_cm           INT           NULL,
    dwh_load_ts                DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_products PRIMARY KEY (product_id)
);
GO

DROP TABLE IF EXISTS silver.customers;
CREATE TABLE silver.customers (
    customer_id              VARCHAR(32)   NOT NULL,  -- one id per order
    customer_unique_id       VARCHAR(32)   NOT NULL,  -- the real person
    customer_zip_code_prefix CHAR(5)       NULL,      -- a code, not a number
    customer_city            NVARCHAR(100) NULL,
    customer_state           CHAR(2)       NULL,
    dwh_load_ts              DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_customers PRIMARY KEY (customer_id)
);
GO

DROP TABLE IF EXISTS silver.sellers;
CREATE TABLE silver.sellers (
    seller_id              VARCHAR(32)   NOT NULL,
    seller_zip_code_prefix CHAR(5)       NULL,
    seller_city            NVARCHAR(100) NULL,
    seller_state           CHAR(2)       NULL,
    dwh_load_ts            DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_sellers PRIMARY KEY (seller_id)
);
GO

DROP TABLE IF EXISTS silver.orders;
CREATE TABLE silver.orders (
    order_id                      VARCHAR(32)  NOT NULL,
    customer_id                   VARCHAR(32)  NOT NULL,
    order_status                  VARCHAR(20)  NOT NULL,
    order_purchase_timestamp      DATETIME2(0) NOT NULL,
    order_approved_at             DATETIME2(0) NULL,
    order_delivered_carrier_date  DATETIME2(0) NULL,
    order_delivered_customer_date DATETIME2(0) NULL,
    order_estimated_delivery_date DATETIME2(0) NULL,
    dwh_load_ts                   DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_orders PRIMARY KEY (order_id)
);
GO

DROP TABLE IF EXISTS silver.order_items;
CREATE TABLE silver.order_items (
    order_id            VARCHAR(32)   NOT NULL,
    order_item_id       INT           NOT NULL,
    product_id          VARCHAR(32)   NOT NULL,
    seller_id           VARCHAR(32)   NOT NULL,
    shipping_limit_date DATETIME2(0)  NULL,
    price               DECIMAL(10,2) NOT NULL,
    freight_value       DECIMAL(10,2) NOT NULL,
    dwh_load_ts         DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_order_items PRIMARY KEY (order_id, order_item_id)
);
GO
