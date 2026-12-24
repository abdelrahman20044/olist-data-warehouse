/*
  views_reports.sql
  Four views that answer the three business questions.
  Sales views exclude canceled and unavailable orders. Revenue = SUM(price); freight is separate.
*/
USE OlistDW;
GO

-- 1. Monthly sales. avg_order_value = revenue per order that has items.
CREATE OR ALTER VIEW gold.vw_monthly_sales AS
SELECT d.year_month,
       COUNT(DISTINCT f.order_id) AS orders,
       COUNT(*)                   AS items,
       SUM(f.price)               AS revenue,
       SUM(f.freight_value)       AS freight,
       CAST(SUM(f.price) / COUNT(DISTINCT f.order_id) AS DECIMAL(10,2)) AS avg_order_value
FROM gold.fact_sales f
JOIN gold.dim_date d ON d.date_key = f.order_date_key
WHERE f.order_status NOT IN ('canceled', 'unavailable')
GROUP BY d.year_month;
GO

-- 2. Top product categories
CREATE OR ALTER VIEW gold.vw_top_categories AS
SELECT p.category_name_en,
       COUNT(DISTINCT f.order_id) AS orders,
       COUNT(*)                   AS items,
       SUM(f.price)               AS revenue,
       DENSE_RANK() OVER (ORDER BY SUM(f.price) DESC) AS revenue_rank
FROM gold.fact_sales f
JOIN gold.dim_product p ON p.product_key = f.product_key
WHERE f.order_status NOT IN ('canceled', 'unavailable')
GROUP BY p.category_name_en;
GO

-- 3. Top sellers
CREATE OR ALTER VIEW gold.vw_top_sellers AS
SELECT s.seller_id,
       s.state                    AS seller_state,
       COUNT(DISTINCT f.order_id) AS orders,
       COUNT(*)                   AS items,
       SUM(f.price)               AS revenue,
       DENSE_RANK() OVER (ORDER BY SUM(f.price) DESC) AS revenue_rank
FROM gold.fact_sales f
JOIN gold.dim_seller s ON s.seller_key = f.seller_key
WHERE f.order_status NOT IN ('canceled', 'unavailable')
GROUP BY s.seller_id, s.state;
GO

-- 4. Late deliveries by customer state.
--    Reads fact_orders (one row per order), so an order is never counted twice.
CREATE OR ALTER VIEW gold.vw_late_deliveries_by_state AS
SELECT c.state,
       COUNT(*) AS delivered_orders,
       SUM(CASE WHEN f.is_late = 1 THEN 1 ELSE 0 END) AS late_orders,
       CAST(100.0 * SUM(CASE WHEN f.is_late = 1 THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS late_rate_pct,
       CAST(AVG(CASE WHEN f.is_late = 1 THEN 1.0 * f.delay_days END) AS DECIMAL(6,2)) AS avg_delay_days_when_late
FROM gold.fact_orders f
JOIN gold.dim_customer c ON c.customer_key = f.customer_key
WHERE f.is_delivered = 1
GROUP BY c.state;
GO
