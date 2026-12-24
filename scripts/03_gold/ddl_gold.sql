/*
  ddl_gold.sql
  Star schema: 4 dimensions and 2 facts.
  Facts are dropped first and created last, because their foreign keys
  point to the dimensions.
*/
USE OlistDW;
GO

DROP TABLE IF EXISTS gold.fact_sales;
DROP TABLE IF EXISTS gold.fact_orders;
DROP TABLE IF EXISTS gold.dim_customer;
DROP TABLE IF EXISTS gold.dim_seller;
DROP TABLE IF EXISTS gold.dim_product;
DROP TABLE IF EXISTS gold.dim_date;
GO

-- One row per real customer (SCD type 1: latest address only)
CREATE TABLE gold.dim_customer (
    customer_key       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_customer PRIMARY KEY,
    customer_unique_id VARCHAR(32)       NOT NULL CONSTRAINT UQ_dim_customer UNIQUE,
    zip_code_prefix    CHAR(5)           NULL,
    city               NVARCHAR(100)     NULL,
    state              CHAR(2)           NULL
);

-- One row per seller
CREATE TABLE gold.dim_seller (
    seller_key      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_seller PRIMARY KEY,
    seller_id       VARCHAR(32)       NOT NULL CONSTRAINT UQ_dim_seller UNIQUE,
    zip_code_prefix CHAR(5)           NULL,
    city            NVARCHAR(100)     NULL,
    state           CHAR(2)           NULL
);

-- One row per product
CREATE TABLE gold.dim_product (
    product_key      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_product PRIMARY KEY,
    product_id       VARCHAR(32)       NOT NULL CONSTRAINT UQ_dim_product UNIQUE,
    category_name_pt NVARCHAR(100)     NULL,
    category_name_en NVARCHAR(100)     NOT NULL,
    photos_qty       INT               NULL,
    weight_g         INT               NULL,
    length_cm        INT               NULL,
    height_cm        INT               NULL,
    width_cm         INT               NULL
);

-- One row per calendar date
CREATE TABLE gold.dim_date (
    date_key     INT         NOT NULL CONSTRAINT PK_dim_date PRIMARY KEY,  -- YYYYMMDD
    full_date    DATE        NOT NULL CONSTRAINT UQ_dim_date UNIQUE,
    year         SMALLINT    NOT NULL,
    quarter      TINYINT     NOT NULL,
    month        TINYINT     NOT NULL,
    month_name   VARCHAR(10) NOT NULL,
    year_month   CHAR(7)     NOT NULL,  -- 2018-03
    day_of_month TINYINT     NOT NULL,
    day_of_week  TINYINT     NOT NULL,  -- 1 = Monday
    day_name     VARCHAR(10) NOT NULL,
    is_weekend   BIT         NOT NULL
);
GO

-- Grain: one row per order item
CREATE TABLE gold.fact_sales (
    order_id       VARCHAR(32)   NOT NULL,  -- degenerate dimension
    order_item_id  INT           NOT NULL,  -- degenerate dimension
    customer_key   INT           NOT NULL CONSTRAINT FK_sales_customer FOREIGN KEY REFERENCES gold.dim_customer (customer_key),
    product_key    INT           NOT NULL CONSTRAINT FK_sales_product  FOREIGN KEY REFERENCES gold.dim_product (product_key),
    seller_key     INT           NOT NULL CONSTRAINT FK_sales_seller   FOREIGN KEY REFERENCES gold.dim_seller (seller_key),
    order_date_key INT           NOT NULL CONSTRAINT FK_sales_date     FOREIGN KEY REFERENCES gold.dim_date (date_key),
    order_status   VARCHAR(20)   NOT NULL,
    price          DECIMAL(10,2) NOT NULL,
    freight_value  DECIMAL(10,2) NOT NULL,
    item_total     DECIMAL(11,2) NOT NULL,  -- price + freight_value
    CONSTRAINT PK_fact_sales PRIMARY KEY (order_id, order_item_id)
);

-- Grain: one row per order
CREATE TABLE gold.fact_orders (
    order_id           VARCHAR(32)   NOT NULL CONSTRAINT PK_fact_orders PRIMARY KEY,
    customer_key       INT           NOT NULL CONSTRAINT FK_orders_customer  FOREIGN KEY REFERENCES gold.dim_customer (customer_key),
    purchase_date_key  INT           NOT NULL CONSTRAINT FK_orders_purchase  FOREIGN KEY REFERENCES gold.dim_date (date_key),
    delivered_date_key INT           NULL     CONSTRAINT FK_orders_delivered FOREIGN KEY REFERENCES gold.dim_date (date_key),
    estimated_date_key INT           NULL     CONSTRAINT FK_orders_estimated FOREIGN KEY REFERENCES gold.dim_date (date_key),
    order_status       VARCHAR(20)   NOT NULL,
    item_count         INT           NOT NULL,  -- 0 if the order has no items
    items_value        DECIMAL(12,2) NOT NULL,
    freight_value      DECIMAL(12,2) NOT NULL,
    order_total        DECIMAL(12,2) NOT NULL,
    delivery_days      INT           NULL,      -- purchase to delivered
    delay_days         INT           NULL,      -- estimated to delivered (negative = early)
    is_delivered       BIT           NOT NULL,
    is_late            BIT           NULL       -- NULL when not delivered
);
GO

-- Indexes on the foreign keys the reports join on
CREATE INDEX IX_fact_sales_order_date ON gold.fact_sales (order_date_key);
CREATE INDEX IX_fact_sales_product    ON gold.fact_sales (product_key);
CREATE INDEX IX_fact_sales_seller     ON gold.fact_sales (seller_key);
CREATE INDEX IX_fact_orders_customer  ON gold.fact_orders (customer_key);
GO
