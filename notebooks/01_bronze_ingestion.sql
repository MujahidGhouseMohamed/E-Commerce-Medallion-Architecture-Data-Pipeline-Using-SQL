-- 01_bronze.sql  (pipeline source file)
-- Bronze Layer: raw ingestion, minimal transformation
-- Source: workspace.gs_raw.<table>  (the six uploaded CSV tables)
-- Purpose: copy raw data as-is + add an ingestion timestamp. No cleaning here.

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.categories
COMMENT "Bronze: raw categories"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.categories);

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.customers
COMMENT "Bronze: raw customers"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.customers);

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.suppliers
COMMENT "Bronze: raw suppliers"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.suppliers);

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.products
COMMENT "Bronze: raw products"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.products);

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.orders
COMMENT "Bronze: raw orders"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.orders);

CREATE OR REFRESH STREAMING TABLE workspace.gs_bronze.order_items
COMMENT "Bronze: raw order items"
AS SELECT *, current_timestamp() AS ingestion_timestamp
FROM STREAM(workspace.gs_raw.order_items);
