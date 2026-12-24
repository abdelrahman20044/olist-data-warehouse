# Data model

```mermaid
erDiagram
    dim_customer ||--o{ fact_sales : customer_key
    dim_customer ||--o{ fact_orders : customer_key
    dim_product  ||--o{ fact_sales : product_key
    dim_seller   ||--o{ fact_sales : seller_key
    dim_date     ||--o{ fact_sales : order_date_key
    dim_date     ||--o{ fact_orders : purchase_date_key
    dim_date     |o--o{ fact_orders : delivered_date_key
    dim_date     ||--o{ fact_orders : estimated_date_key

    fact_sales {
        varchar order_id PK
        int order_item_id PK
        int customer_key FK
        int product_key FK
        int seller_key FK
        int order_date_key FK
        varchar order_status
        decimal price
        decimal freight_value
        decimal item_total
    }
    fact_orders {
        varchar order_id PK
        int customer_key FK
        int purchase_date_key FK
        int delivered_date_key FK
        int estimated_date_key FK
        varchar order_status
        int item_count
        decimal items_value
        decimal freight_value
        decimal order_total
        int delivery_days
        int delay_days
        bit is_delivered
        bit is_late
    }
    dim_customer {
        int customer_key PK
        varchar customer_unique_id UK
        char zip_code_prefix
        nvarchar city
        char state
    }
    dim_seller {
        int seller_key PK
        varchar seller_id UK
        char zip_code_prefix
        nvarchar city
        char state
    }
    dim_product {
        int product_key PK
        varchar product_id UK
        nvarchar category_name_pt
        nvarchar category_name_en
    }
    dim_date {
        int date_key PK
        date full_date UK
        smallint year
        tinyint month
        char year_month
    }
```

## Grain of each table

| Table | One row per |
|---|---|
| gold.fact_sales | order item (`order_id`, `order_item_id`) |
| gold.fact_orders | order |
| gold.dim_customer | real customer (`customer_unique_id`), latest address (SCD type 1) |
| gold.dim_seller | seller |
| gold.dim_product | product |
| gold.dim_date | calendar date |

Delivery facts live in `fact_orders` because an order has one delivery date. In `fact_sales` that date would repeat for every item and be counted more than once.
