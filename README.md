# 🛒 E-Commerce Medallion Architecture Data Pipeline Using SQL

An end-to-end ETL pipeline built on **Databricks** using **SQL only**, following the **Medallion Architecture** (Bronze → Silver → Gold). Raw garden-shop e-commerce data is ingested as Delta tables, cleaned and conformed in Silver, modelled into a **star schema** in Gold, and the whole flow is triggered and scheduled by **Apache Airflow**.

---

## 📌 Overview

| Component | Tool | Role |
|---|---|---|
| Platform | Databricks Free Edition (serverless) | Compute, notebooks, Unity Catalog |
| Storage | Delta Lake | ACID tables for every layer |
| Transformation | Databricks SQL | All cleaning, joins and modelling |
| Orchestration | Apache Airflow (WSL Ubuntu) | Triggers and schedules the Databricks job |

---

## 🏗️ Architecture

```mermaid
flowchart LR
    A[Raw CSV files] -->|upload| B[(Bronze<br/>raw Delta tables)]
    B -->|clean, dedupe, cast| C[(Silver<br/>cleaned tables)]
    C -->|joins, aggregations| D[(Gold<br/>star schema + KPIs)]
    E[Apache Airflow DAG] -.triggers.-> F[Databricks Job]
    F --> B
    F --> C
    F --> D
```

All tables live in the Unity Catalog catalog **`workspace`**, one schema per layer:

```
workspace
├── bronze   → raw data, as ingested
├── silver   → cleaned and validated data
└── gold     → business-ready star schema and KPI tables
```

---

## 🗂️ Dataset

A garden-shop e-commerce dataset with six related tables:

| Table | Description |
|---|---|
| `customers` | Customer details |
| `orders` | Order headers (customer, date, status) |
| `order_items` | Line items per order (product, quantity, price) |
| `products` | Product catalogue |
| `categories` | Product categories |
| `suppliers` | Supplier details |

---

## 🥉🥈🥇 Medallion Layers

### 🥉 Bronze — Raw ingestion
- The six CSV files are uploaded into `workspace.bronze` as managed **Delta tables**.
- Data is stored as-is so the raw source is always available for reprocessing.

### 🥈 Silver — Cleaned and conformed
- Removes duplicates and rows missing key fields
- Handles nulls (`COALESCE`), trims and standardises text
- Casts columns to correct data types (dates, decimals)
- Filters invalid records (e.g. negative quantity or price)
- Output: one cleaned table per source table in `workspace.silver`

### 🥇 Gold — Business layer (star schema)

| Table | Type | Description |
|---|---|---|
| `fact_sales` | Fact | One row per order line with quantity, price and line revenue |
| `dim_customer` | Dimension | Customer attributes |
| `dim_product` | Dimension | Product with category and supplier |
| `dim_date` | Dimension | Calendar attributes for order dates |
| `category_revenue` | KPI | Revenue and orders per category |
| `monthly_sales` | KPI | Revenue trend by month |
| `top_customers` | KPI | Customers ranked by total spend |

```mermaid
erDiagram
    fact_sales }o--|| dim_customer : customer_id
    fact_sales }o--|| dim_product : product_id
    fact_sales }o--|| dim_date : order_date
```

---

## 🧠 SQL Concepts Used

- `INNER`, `LEFT`, semi and anti joins
- Subqueries and CTEs (`WITH`)
- Aggregations with `GROUP BY` / `HAVING`
- Window functions (`ROW_NUMBER`, `RANK`, running totals)
- `CASE WHEN` logic and data-quality filters
- `CREATE OR REPLACE TABLE ... AS SELECT` (CTAS) on Delta tables

---

## 📁 Project Structure

```
ecommerce-medallion-sql/
├── notebooks/
│   ├── 01_bronze_ingestion.sql
│   ├── 02_silver_transformations.sql
│   └── 03_gold_star_schema.sql
|   └── 04_analytics_queries.sql
├── airflow/
|   └── dags/
|      └── databricks_medallion_etl.py
└── README.md
```

---

## ⚙️ Orchestration with Airflow

Airflow runs locally in **WSL Ubuntu** and triggers a **Databricks Job** that runs the three notebooks in order:

```
bronze_ingestion  >>  silver_transformations  >>  gold_star_schema
```

**Setup**
1. In Databricks, create a Job with the three notebooks as dependent tasks.
2. Generate a Databricks personal access token.
3. Install the provider in the Airflow environment:
   ```bash
   pip install apache-airflow-providers-databricks
   ```
4. Add an Airflow connection `databricks_default` with your workspace URL as host and the token as password.
5. Put `databricks_medallion_etl.py` in `~/airflow/dags/`, enable it in the Airflow UI and trigger it.

> ⚠️ Keep tokens in Airflow connections — never commit them to the repo.

---

## 🚀 How to Run

1. Sign up for **Databricks Free Edition**.
2. Create schemas `bronze`, `silver` and `gold` in the `workspace` catalog.
3. Upload the CSVs from `data/raw/` into `workspace.bronze`.
4. Import the notebooks from `notebooks/` and run them in order (or via the Airflow DAG).
5. Query the Gold tables, for example:
   ```sql
   SELECT * FROM workspace.gold.category_revenue ORDER BY total_revenue DESC;
   ```

---

## ✅ Results

- Fully SQL-based ETL from raw files to an analytics-ready star schema
- Reproducible layered design: any layer can be rebuilt from the one before it
- Automated end-to-end run triggered from Airflow

---

## 🔮 Future Improvements

- Incremental loads with `MERGE INTO` instead of full rebuilds
- Data-quality expectations as a Lakeflow / DLT pipeline
- Databricks SQL dashboard on the Gold layer
- PySpark version of the same pipeline (Project 2 — v2)

---

## 👤 Author

**Mujahid Ghouse Mohamed** — B.Tech AI & Data Science · Aspiring Data Engineer
GitHub: [@MujahidGhouseMohamed](https://github.com/MujahidGhouseMohamed)
