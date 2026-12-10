-- 03_gold.sql  (pipeline source file)
-- Gold Layer: dimensional model (snowflake schema) + business marts
--
--   dim_category --\
--                   >-- dim_product --\
--   dim_supplier --/                   \
--                                       >-- fact_order_items --<-- dim_date
--                       dim_customer --/
--
-- Grain of the fact table: ONE ROW PER ORDER LINE (order_item_id).
-- Snowflake = dim_product points to dim_category and dim_supplier.
-- For a pure STAR schema, flatten them with the optional view at the bottom of the dimensions section.

-- =====================================================================
-- DIMENSIONS
-- =====================================================================

-- ---------- dim_date (generated, not sourced) ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_date
COMMENT "Gold: calendar dimension 2022-2025"
AS
SELECT
  CAST(date_format(d, 'yyyyMMdd') AS INT) AS date_key,
  d                                       AS full_date,
  year(d)                                 AS year,
  quarter(d)                              AS quarter,
  month(d)                                AS month,
  date_format(d, 'MMMM')                  AS month_name,
  day(d)                                  AS day_of_month,
  weekofyear(d)                           AS week_of_year,
  date_format(d, 'EEEE')                  AS day_name,
  dayofweek(d) IN (1, 7)                  AS is_weekend
FROM (SELECT explode(sequence(DATE'2022-01-01', DATE'2025-12-31', INTERVAL 1 DAY)) AS d);

-- ---------- dim_customer ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_customer
COMMENT "Gold: customer dimension with US region"
AS
SELECT
  customer_id,
  full_name,
  first_name,
  last_name,
  email,
  phone,
  city,
  state,
  CASE
    WHEN state IN ('PA')             THEN 'Northeast'
    WHEN state IN ('OH')             THEN 'Midwest'
    WHEN state IN ('FL', 'TX')       THEN 'South'
    WHEN state IN ('CA', 'OR', 'WA') THEN 'West'
    ELSE 'Other'
  END AS region,
  signup_date,
  year(signup_date) AS signup_year
FROM workspace.gs_silver.customers;

-- ---------- dim_category (snowflaked out of product) ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_category
COMMENT "Gold: product category dimension"
AS
SELECT category_id, category_name
FROM workspace.gs_silver.categories;

-- ---------- dim_supplier (snowflaked out of product) ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_supplier
COMMENT "Gold: supplier dimension"
AS
SELECT supplier_id, supplier_name, contact_email, state AS supplier_state
FROM workspace.gs_silver.suppliers;

-- ---------- dim_product ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_product
COMMENT "Gold: product dimension (FKs to dim_category and dim_supplier)"
AS
SELECT
  product_id,
  product_name,
  category_id,
  supplier_id,
  price,
  cost,
  unit_margin,
  ROUND(unit_margin / price * 100, 1) AS margin_pct,
  CASE
    WHEN price < 10 THEN 'Budget'
    WHEN price < 20 THEN 'Mid'
    ELSE 'Premium'
  END AS price_tier,
  quantity_on_hand,
  reorder_level,
  needs_reorder,
  is_discontinued
FROM workspace.gs_silver.products;

-- ---------- OPTIONAL: flattened star version of the product dimension ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.dim_product_star
COMMENT "Gold: denormalised product dimension for a pure star schema"
AS
SELECT
  p.product_id, p.product_name, p.price, p.cost, p.price_tier, p.is_discontinued,
  c.category_id, c.category_name,
  s.supplier_id, s.supplier_name, s.supplier_state
FROM workspace.gs_gold.dim_product p
JOIN workspace.gs_gold.dim_category c ON p.category_id = c.category_id
LEFT JOIN workspace.gs_gold.dim_supplier s ON p.supplier_id = s.supplier_id;

-- =====================================================================
-- FACT TABLE
-- =====================================================================
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.fact_order_items
COMMENT "Gold fact: one row per order line, with revenue, cost and profit measures"
AS
SELECT
  oi.order_item_id,
  oi.order_id,                                              -- degenerate dimension
  o.customer_id,
  oi.product_id,
  CAST(date_format(o.order_date,   'yyyyMMdd') AS INT) AS order_date_key,
  CAST(date_format(o.shipped_date, 'yyyyMMdd') AS INT) AS shipped_date_key,
  o.order_date,
  o.shipped_date,
  o.status,
  o.status = 'cancelled'            AS is_cancelled,
  o.coupon_code,
  o.coupon_code IS NOT NULL         AS has_coupon,
  oi.quantity,
  oi.unit_price,
  p.cost                            AS unit_cost,
  oi.line_total,
  oi.quantity * p.cost              AS line_cost,
  oi.line_total - oi.quantity * p.cost AS line_profit,
  DATEDIFF(o.shipped_date, o.order_date) AS days_to_ship
FROM workspace.gs_silver.order_items oi
JOIN workspace.gs_silver.orders   o ON oi.order_id   = o.order_id
JOIN workspace.gs_silver.products p ON oi.product_id = p.product_id;

-- =====================================================================
-- BUSINESS MARTS (built on the star schema)
-- =====================================================================

-- ---------- Sales by category and month ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.mart_sales_by_category_month
COMMENT "Gold mart: monthly revenue, profit and margin per category (cancelled orders excluded)"
AS
SELECT
  d.year,
  d.month,
  d.month_name,
  cat.category_name,
  COUNT(DISTINCT f.order_id)                          AS orders,
  SUM(f.quantity)                                     AS units_sold,
  SUM(f.line_total)                                   AS revenue,
  SUM(f.line_profit)                                  AS profit,
  ROUND(SUM(f.line_profit) / SUM(f.line_total) * 100, 1) AS margin_pct
FROM workspace.gs_gold.fact_order_items f
JOIN workspace.gs_gold.dim_date     d   ON f.order_date_key = d.date_key
JOIN workspace.gs_gold.dim_product  p   ON f.product_id = p.product_id
JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
WHERE NOT f.is_cancelled
GROUP BY ALL;

-- ---------- Customer 360 (CTE + LEFT JOIN + window function) ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.mart_customer_360
COMMENT "Gold mart: lifetime value, segment and rank per customer (includes never-purchased customers)"
AS
WITH order_totals AS (
  SELECT
    customer_id,
    COUNT(DISTINCT order_id) AS total_orders,
    SUM(line_total)          AS lifetime_revenue,
    MIN(order_date)          AS first_order_date,
    MAX(order_date)          AS last_order_date
  FROM workspace.gs_gold.fact_order_items
  WHERE NOT is_cancelled
  GROUP BY customer_id
)
SELECT
  c.customer_id,
  c.full_name,
  c.city,
  c.state,
  c.region,
  c.signup_date,
  COALESCE(t.total_orders, 0)     AS total_orders,
  COALESCE(t.lifetime_revenue, 0) AS lifetime_revenue,
  t.first_order_date,
  t.last_order_date,
  CASE
    WHEN t.customer_id IS NULL THEN 'Never purchased'
    WHEN t.total_orders = 1    THEN 'One-time'
    ELSE 'Repeat'
  END AS customer_segment,
  RANK() OVER (ORDER BY COALESCE(t.lifetime_revenue, 0) DESC) AS revenue_rank
FROM workspace.gs_gold.dim_customer c
LEFT JOIN order_totals t ON c.customer_id = t.customer_id;

-- ---------- Inventory status (derived-table subquery) ----------
CREATE OR REFRESH MATERIALIZED VIEW workspace.gs_gold.mart_inventory_status
COMMENT "Gold mart: stock position, units sold and reorder status per product"
AS
SELECT
  p.product_id,
  p.product_name,
  cat.category_name,
  s.supplier_name,
  p.quantity_on_hand,
  p.reorder_level,
  COALESCE(sold.units_sold, 0) AS units_sold,
  CASE
    WHEN p.is_discontinued                  THEN 'Discontinued'
    WHEN p.quantity_on_hand = 0             THEN 'Out of stock'
    WHEN p.quantity_on_hand <= p.reorder_level THEN 'Reorder now'
    ELSE 'OK'
  END AS stock_status
FROM workspace.gs_gold.dim_product p
JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
LEFT JOIN workspace.gs_gold.dim_supplier s ON p.supplier_id = s.supplier_id
LEFT JOIN (
  SELECT product_id, SUM(quantity) AS units_sold
  FROM workspace.gs_gold.fact_order_items
  WHERE NOT is_cancelled
  GROUP BY product_id
) sold ON p.product_id = sold.product_id;
