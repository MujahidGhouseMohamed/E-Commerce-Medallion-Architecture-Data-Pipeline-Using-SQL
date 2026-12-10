-- 02_silver.sql  (pipeline source file)
-- Silver Layer: cleaned, typed and validated data (one silver table per bronze table, no joins yet)
-- Fixes: 'null' text -> real NULL, '-' dates -> NULL, text -> proper types, standardised casing,
--        plus data-quality expectations (same pattern as your trainer's silver_liver_patients)

-- ---------- CATEGORIES ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.categories (
  CONSTRAINT valid_category_id EXPECT (category_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_category_name EXPECT (category_name IS NOT NULL AND category_name <> '') ON VIOLATION DROP ROW
)
COMMENT "Silver: cleaned categories"
AS
SELECT
  CAST(category_id AS INT) AS category_id,
  TRIM(category_name)      AS category_name,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.categories);

-- ---------- CUSTOMERS ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.customers (
  CONSTRAINT valid_customer_id EXPECT (customer_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_email EXPECT (email LIKE '%@%') ON VIOLATION DROP ROW,
  CONSTRAINT valid_signup_date EXPECT (signup_date IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT phone_present EXPECT (phone IS NOT NULL)          -- warn only: just logs the count
)
COMMENT "Silver: cleaned customers"
AS
SELECT
  CAST(customer_id AS INT)                                        AS customer_id,
  INITCAP(TRIM(first_name))                                       AS first_name,
  INITCAP(TRIM(last_name))                                        AS last_name,
  CONCAT(INITCAP(TRIM(first_name)), ' ', INITCAP(TRIM(last_name))) AS full_name,
  LOWER(TRIM(email))                                              AS email,
  NULLIF(NULLIF(TRIM(CAST(phone AS STRING)), 'null'), '')         AS phone,
  TRIM(city)                                                      AS city,
  UPPER(TRIM(state))                                              AS state,
  TRY_CAST(signup_date AS DATE)                                   AS signup_date,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.customers);

-- ---------- SUPPLIERS ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.suppliers (
  CONSTRAINT valid_supplier_id EXPECT (supplier_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT email_present EXPECT (contact_email IS NOT NULL)   -- warn only
)
COMMENT "Silver: cleaned suppliers"
AS
SELECT
  CAST(supplier_id AS INT)                                         AS supplier_id,
  TRIM(supplier_name)                                              AS supplier_name,
  NULLIF(NULLIF(TRIM(CAST(contact_email AS STRING)), 'null'), '')  AS contact_email,
  UPPER(TRIM(state))                                               AS state,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.suppliers);

-- ---------- PRODUCTS ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.products (
  CONSTRAINT valid_product_id EXPECT (product_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT positive_price EXPECT (price > 0) ON VIOLATION DROP ROW,
  CONSTRAINT non_negative_cost EXPECT (cost >= 0) ON VIOLATION DROP ROW,
  CONSTRAINT non_negative_stock EXPECT (quantity_on_hand >= 0) ON VIOLATION DROP ROW,
  CONSTRAINT price_above_cost EXPECT (price >= cost)            -- warn only
)
COMMENT "Silver: cleaned products with margin and stock flags"
AS
SELECT
  CAST(product_id AS INT)            AS product_id,
  TRIM(product_name)                 AS product_name,
  CAST(category_id AS INT)           AS category_id,
  CAST(supplier_id AS INT)           AS supplier_id,
  CAST(price AS DECIMAL(10,2))       AS price,
  CAST(cost AS DECIMAL(10,2))        AS cost,
  CAST(price AS DECIMAL(10,2)) - CAST(cost AS DECIMAL(10,2)) AS unit_margin,
  CAST(quantity_on_hand AS INT)      AS quantity_on_hand,
  CAST(reorder_level AS INT)         AS reorder_level,
  CAST(quantity_on_hand AS INT) <= CAST(reorder_level AS INT) AS needs_reorder,
  LOWER(CAST(discontinued AS STRING)) = 'true'                AS is_discontinued,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.products);

-- ---------- ORDERS ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.orders (
  CONSTRAINT valid_order_id EXPECT (order_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_customer_id EXPECT (customer_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_order_date EXPECT (order_date IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_status EXPECT (status IN ('pending','processing','shipped','cancelled')) ON VIOLATION DROP ROW,
  CONSTRAINT ship_after_order EXPECT (shipped_date IS NULL OR shipped_date >= order_date),   -- warn only
  CONSTRAINT shipped_has_date EXPECT (status <> 'shipped' OR shipped_date IS NOT NULL)       -- warn only
)
COMMENT "Silver: cleaned orders ('-' shipped dates become NULL)"
AS
SELECT
  CAST(order_id AS INT)          AS order_id,
  CAST(customer_id AS INT)       AS customer_id,
  TRY_CAST(order_date AS DATE)   AS order_date,
  TRY_CAST(NULLIF(NULLIF(TRIM(CAST(shipped_date AS STRING)), '-'), 'null') AS DATE) AS shipped_date,
  LOWER(TRIM(status))            AS status,
  NULLIF(NULLIF(TRIM(CAST(coupon_code AS STRING)), 'null'), '') AS coupon_code,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.orders);

-- ---------- ORDER ITEMS ----------
CREATE OR REFRESH STREAMING TABLE workspace.gs_silver.order_items (
  CONSTRAINT valid_item_id EXPECT (order_item_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_order_id EXPECT (order_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_product_id EXPECT (product_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT positive_quantity EXPECT (quantity > 0) ON VIOLATION DROP ROW,
  CONSTRAINT positive_unit_price EXPECT (unit_price > 0) ON VIOLATION DROP ROW
)
COMMENT "Silver: cleaned order items with line_total"
AS
SELECT
  CAST(order_item_id AS INT)         AS order_item_id,
  CAST(order_id AS INT)              AS order_id,
  CAST(product_id AS INT)            AS product_id,
  CAST(quantity AS INT)              AS quantity,
  CAST(unit_price AS DECIMAL(10,2))  AS unit_price,
  CAST(quantity AS INT) * CAST(unit_price AS DECIMAL(10,2)) AS line_total,
  ingestion_timestamp
FROM STREAM(workspace.gs_bronze.order_items);
