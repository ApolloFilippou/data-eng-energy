"""Dagster repository for EuroGrid-Sync.

This file defines a simple orchestration graph:

1) Run the dlt ingestion pipeline (Postgres + ENTSO-E → DuckDB)
2) Run dbt transformations (Bronze → Silver → Gold)

The Dagster UI (Dagit) can be accessed at http://localhost:3000

Features:
- Daily schedule (06:00 UTC) when ENTSO-E publishes day-ahead prices
- Sensor for detecting new data in DuckDB
"""

import os
import subprocess
from pathlib import Path

import duckdb
from dagster import job, op, repository, schedule, sensor, DefaultSensorStatus
from dagster import In, Nothing, RunRequest, SkipReason


@op(description="Run the dlt ingestion pipeline to get raw data into DuckDB.")
def run_dlt_pipeline(context):
    # Ensure the env file is loaded by the pipeline.
    repo_root = Path(__file__).resolve().parent
    env_file = repo_root / ".env"

    if env_file.exists():
        context.log.info("Loading environment variables from %s", env_file)

    # Import and run the pipeline directly.
    from ingestion.run_pipeline import run as run_dlt

    run_dlt()
    context.log.info("dlt pipeline completed")


@op(
    ins={"after": In(Nothing)},
    description="Run dbt models using the local DuckDB warehouse.",
)
def run_dbt(context):
    repo_root = Path(__file__).resolve().parent
    dbt_dir = repo_root / "dbt"

    # Ensure dbt uses the project-local profiles.yml
    env = os.environ.copy()
    env["DBT_PROFILES_DIR"] = str(dbt_dir)

    context.log.info("Running dbt deps/build/test in %s", dbt_dir)

    subprocess.run(["dbt", "clean"], cwd=dbt_dir, check=True, env=env)
    subprocess.run(["dbt", "deps"], cwd=dbt_dir, check=True, env=env)
    subprocess.run(["dbt", "run"], cwd=dbt_dir, check=True, env=env)
    subprocess.run(["dbt", "test"], cwd=dbt_dir, check=True, env=env)

    context.log.info("dbt run/test completed")


@job(description="Full ETL job: ingest raw data with dlt then run dbt transformations.")
def etl_job():
    run_dbt(run_dlt_pipeline())


@schedule(
    job=etl_job,
    cron_schedule="0 6 * * *",  # 06:00 UTC daily (when ENTSO-E publishes day-ahead)
    description="Daily ETL run at 06:00 UTC",
)
def daily_etl_schedule(context):
    return {}


def _get_latest_price_timestamp() -> str | None:
    """Helper to get the latest timestamp from DuckDB prices table."""
    try:
        duckdb_path = os.getenv("DUCKDB_PATH", "duckdb/warehouse.duckdb")
        if not os.path.exists(duckdb_path):
            return None

        con = duckdb.connect(duckdb_path, read_only=True)
        result = con.execute(
            "SELECT max(timestamp) FROM raw.entsoe_prices"
        ).fetchall()
        con.close()

        if result and result[0][0]:
            return str(result[0][0])
        return None
    except Exception as e:
        # Table might not exist yet
        return None


@sensor(
    job=etl_job,
    description="Triggers ETL when new data arrives in DuckDB",
    default_status=DefaultSensorStatus.RUNNING,
)
def duckdb_new_data_sensor(context):
    """Poll DuckDB for new price data and trigger ETL if found."""

    cursor_value = context.cursor or "1970-01-01T00:00:00"

    latest = _get_latest_price_timestamp()
    if latest and latest > cursor_value:
        context.log.info(f"New data detected: {latest}")
        context.update_cursor(latest)
        return RunRequest()
    else:
        return SkipReason(f"No new data since {cursor_value}")


@repository
def eurogrid_repository():
    return [etl_job, daily_etl_schedule, duckdb_new_data_sensor]
