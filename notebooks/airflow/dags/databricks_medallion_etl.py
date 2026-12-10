"""
garden_shop_databricks_etl.py

Airflow DAG: triggers the Databricks Job that wraps your Lakeflow pipeline
(bronze -> silver -> gold), then runs a row-count sanity check on the gold layer.

Setup (in your WSL Airflow environment):
  pip install apache-airflow-providers-databricks

  Airflow connection  (Admin -> Connections):
    Conn Id   : **********
    Conn Type : Databricks
    Host      : https://********.cloud.databricks.com
    Password  : <your Databricks personal access token>

In Databricks:
    Jobs & Pipelines -> Create -> Job with three SQL file tasks
    (bronze -> silver -> gold). Save, then copy the Job ID into
    DATABRICKS_JOB_ID below. Copy your SQL warehouse's HTTP path
    (SQL Warehouses -> Connection details) into SQL_WAREHOUSE_HTTP_PATH below.
"""
from datetime import datetime, timedelta

from airflow import DAG
from airflow.providers.databricks.operators.databricks import DatabricksRunNowOperator
from airflow.providers.databricks.operators.databricks_sql import DatabricksSqlOperator

DATABRICKS_JOB_ID = 12134567  # <-- replace with your Job ID   
SQL_WAREHOUSE_HTTP_PATH = "/sql/1.0/warehouses/4567879"  # <-- replace

default_args = {
    "owner": "muja",
    "retries": 1,
    "retry_delay": timedelta(minutes=2),
}

with DAG(
    dag_id="garden_shop_databricks_etl",
    description="Run the Databricks medallion pipeline for the garden-shop dataset",
    start_date=datetime(2026, 12, 1),
    schedule=None,  # trigger manually first; later use "@daily"
    catchup=False,
    default_args=default_args,
    tags=["databricks", "medallion", "garden_shop"],
) as dag:

    run_pipeline = DatabricksRunNowOperator(
        task_id="run_medallion_pipeline",
        databricks_conn_id="databricks_default",
        job_id=DATABRICKS_JOB_ID,
    )

    gold_row_counts = DatabricksSqlOperator(
        task_id="check_gold_row_counts",
        databricks_conn_id="databricks_default",
        http_path=SQL_WAREHOUSE_HTTP_PATH,
        sql="""
            SELECT 'fact_order_items' AS tbl, COUNT(*) AS row_count FROM workspace.gs_gold.fact_order_items
            UNION ALL SELECT 'dim_customer', COUNT(*) FROM workspace.gs_gold.dim_customer
            UNION ALL SELECT 'dim_product',  COUNT(*) FROM workspace.gs_gold.dim_product
        """,
    )

    run_pipeline >> gold_row_counts
