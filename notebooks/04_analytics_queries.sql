-- 04_analytics_queries.sql  (run in SQL Editor AFTER the pipeline has run; NOT part of the pipeline)
-- Every query is tagged with the SQL concept it practises.

-- 1. MULTI-TABLE INNER JOIN (star schema): revenue by category and customer region
SELECT cat.category_name, c.region,
       SUM(f.line_total) AS revenue, SUM(f.line_profit) AS profit
FROM workspace.gs_gold.fact_order_items f
JOIN workspace.gs_gold.dim_product  p   ON f.product_id  = p.product_id
JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
JOIN workspace.gs_gold.dim_customer c   ON f.customer_id = c.customer_id
WHERE NOT f.is_cancelled
GROUP BY cat.category_name, c.region
ORDER BY revenue DESC;

-- 2a. LEFT JOIN ANTI-PATTERN: customers who never ordered
SELECT c.customer_id, c.full_name, c.city
FROM workspace.gs_gold.dim_customer c
LEFT JOIN workspace.gs_gold.fact_order_items f ON c.customer_id = f.customer_id
WHERE f.order_item_id IS NULL;

-- 2b. Same result with NOT EXISTS (correlated subquery)
SELECT c.customer_id, c.full_name
FROM workspace.gs_gold.dim_customer c
WHERE NOT EXISTS (
  SELECT 1 FROM workspace.gs_gold.fact_order_items f WHERE f.customer_id = c.customer_id
);

-- 3. SCALAR SUBQUERY: products priced above the overall average
SELECT product_name, price
FROM workspace.gs_gold.dim_product
WHERE price > (SELECT AVG(price) FROM workspace.gs_gold.dim_product)
ORDER BY price DESC;

-- 4. CORRELATED SUBQUERY: products priced above the average of their OWN category
SELECT p.product_name, p.category_id, p.price
FROM workspace.gs_gold.dim_product p
WHERE p.price > (
  SELECT AVG(p2.price) FROM workspace.gs_gold.dim_product p2
  WHERE p2.category_id = p.category_id
);

-- 5. IN SUBQUERY: customers who bought at least one Houseplant
SELECT customer_id, full_name
FROM workspace.gs_gold.dim_customer
WHERE customer_id IN (
  SELECT f.customer_id
  FROM workspace.gs_gold.fact_order_items f
  JOIN workspace.gs_gold.dim_product p   ON f.product_id = p.product_id
  JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
  WHERE cat.category_name = 'Houseplants'
);

-- 6. EXISTS: suppliers that have at least one product needing reorder
SELECT s.supplier_name
FROM workspace.gs_gold.dim_supplier s
WHERE EXISTS (
  SELECT 1 FROM workspace.gs_gold.dim_product p
  WHERE p.supplier_id = s.supplier_id AND p.needs_reorder
);

-- 7. CTE + ROW_NUMBER: top-revenue product in each category
WITH product_revenue AS (
  SELECT p.product_name, cat.category_name, SUM(f.line_total) AS revenue
  FROM workspace.gs_gold.fact_order_items f
  JOIN workspace.gs_gold.dim_product  p   ON f.product_id = p.product_id
  JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
  WHERE NOT f.is_cancelled
  GROUP BY p.product_name, cat.category_name
),
ranked AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY category_name ORDER BY revenue DESC) AS rn
  FROM product_revenue
)
SELECT category_name, product_name, revenue FROM ranked WHERE rn = 1;

-- 8. WINDOW LAG: days between a customer's consecutive orders
WITH customer_orders AS (
  SELECT DISTINCT customer_id, order_id, order_date
  FROM workspace.gs_gold.fact_order_items
  WHERE NOT is_cancelled
)
SELECT customer_id, order_id, order_date,
       LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date) AS previous_order_date,
       DATEDIFF(order_date,
                LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date)) AS days_since_previous
FROM customer_orders
ORDER BY customer_id, order_date;

-- 9. RUNNING TOTAL: cumulative daily revenue
WITH daily AS (
  SELECT order_date, SUM(line_total) AS revenue
  FROM workspace.gs_gold.fact_order_items
  WHERE NOT is_cancelled
  GROUP BY order_date
)
SELECT order_date, revenue,
       SUM(revenue) OVER (ORDER BY order_date) AS running_revenue
FROM daily;

-- 10. ROLLUP: subtotals by region then state
SELECT c.region, c.state, SUM(f.line_total) AS revenue
FROM workspace.gs_gold.fact_order_items f
JOIN workspace.gs_gold.dim_customer c ON f.customer_id = c.customer_id
WHERE NOT f.is_cancelled
GROUP BY ROLLUP (c.region, c.state)
ORDER BY c.region, c.state;

-- 11. PIVOT: revenue per category, one column per month (2024)
SELECT * FROM (
  SELECT cat.category_name, d.month_name, f.line_total
  FROM workspace.gs_gold.fact_order_items f
  JOIN workspace.gs_gold.dim_date     d   ON f.order_date_key = d.date_key
  JOIN workspace.gs_gold.dim_product  p   ON f.product_id = p.product_id
  JOIN workspace.gs_gold.dim_category cat ON p.category_id = cat.category_id
  WHERE NOT f.is_cancelled
)
PIVOT (
  SUM(line_total) FOR month_name IN
    ('January','February','March','April','May','June')
);

-- 12. SET OPERATIONS: INTERSECT / EXCEPT on customers by quarter
-- 12a. Ordered in BOTH Q1 and Q2 (repeat buyers across quarters)
SELECT customer_id FROM workspace.gs_gold.fact_order_items
 WHERE order_date BETWEEN '2024-01-01' AND '2024-03-31'
INTERSECT
SELECT customer_id FROM workspace.gs_gold.fact_order_items
 WHERE order_date BETWEEN '2024-04-01' AND '2024-06-30';

-- 12b. Ordered in Q1 but NOT in Q2 (possible churn)
SELECT customer_id FROM workspace.gs_gold.fact_order_items
 WHERE order_date BETWEEN '2024-01-01' AND '2024-03-31'
EXCEPT
SELECT customer_id FROM workspace.gs_gold.fact_order_items
 WHERE order_date BETWEEN '2024-04-01' AND '2024-06-30';

-- 13. SELF JOIN: pairs of customers living in the same city
SELECT a.full_name AS customer_1, b.full_name AS customer_2, a.city
FROM workspace.gs_gold.dim_customer a
JOIN workspace.gs_gold.dim_customer b
  ON a.city = b.city AND a.customer_id < b.customer_id;

-- 14. HAVING with SUBQUERY: customers spending more than the average customer
SELECT customer_id, SUM(line_total) AS revenue
FROM workspace.gs_gold.fact_order_items
WHERE NOT is_cancelled
GROUP BY customer_id
HAVING SUM(line_total) > (
  SELECT AVG(customer_revenue) FROM (
    SELECT SUM(line_total) AS customer_revenue
    FROM workspace.gs_gold.fact_order_items
    WHERE NOT is_cancelled
    GROUP BY customer_id
  )
);

-- 15. CROSS JOIN: grid of every category x month, to expose months with ZERO sales
SELECT cat.category_name, m.month_name,
       COALESCE(SUM(f.line_total), 0) AS revenue
FROM workspace.gs_gold.dim_category cat
CROSS JOIN (SELECT DISTINCT month, month_name FROM workspace.gs_gold.dim_date
            WHERE year = 2024 AND month <= 6) m
LEFT JOIN workspace.gs_gold.dim_product p ON p.category_id = cat.category_id
LEFT JOIN workspace.gs_gold.fact_order_items f
       ON f.product_id = p.product_id
      AND NOT f.is_cancelled
      AND month(f.order_date) = m.month
      AND year(f.order_date) = 2024
GROUP BY cat.category_name, m.month, m.month_name
ORDER BY cat.category_name, m.month;

-- 16. NTILE: split customers into spend quartiles
SELECT customer_id, full_name, lifetime_revenue,
       NTILE(4) OVER (ORDER BY lifetime_revenue DESC) AS spend_quartile
FROM workspace.gs_gold.mart_customer_360
WHERE total_orders > 0;

-- 17. Data quality audit across layers: rows lost between bronze and silver
SELECT 'orders' AS tbl,
       (SELECT COUNT(*) FROM workspace.gs_bronze.orders) AS bronze_rows,
       (SELECT COUNT(*) FROM workspace.gs_silver.orders) AS silver_rows
UNION ALL
SELECT 'order_items',
       (SELECT COUNT(*) FROM workspace.gs_bronze.order_items),
       (SELECT COUNT(*) FROM workspace.gs_silver.order_items)
UNION ALL
SELECT 'customers',
       (SELECT COUNT(*) FROM workspace.gs_bronze.customers),
       (SELECT COUNT(*) FROM workspace.gs_silver.customers);
