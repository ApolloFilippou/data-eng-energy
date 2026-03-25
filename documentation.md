# EuroGrid-Sync — Full Project Documentation

> A learning guide that explains every component of this data engineering project, how they connect, and the concepts behind them.

---

## Table of Contents

1. [What This Project Does](#1-what-this-project-does)
2. [The Tech Stack (and Why Each Tool Was Chosen)](#2-the-tech-stack-and-why-each-tool-was-chosen)
3. [Architecture Overview](#3-architecture-overview)
4. [The Medallion Architecture (Bronze → Silver → Gold)](#4-the-medallion-architecture-bronze--silver--gold)
5. [File-by-File Walkthrough](#5-file-by-file-walkthrough)
   - [Infrastructure](#51-infrastructure)
   - [Data Ingestion (dlt)](#52-data-ingestion-dlt)
   - [Data Transformation (dbt)](#53-data-transformation-dbt)
   - [Orchestration (Dagster)](#54-orchestration-dagster)
   - [Visualization (Streamlit)](#55-visualization-streamlit)
   - [CI/CD](#56-cicd)
6. [How Data Flows End-to-End](#6-how-data-flows-end-to-end)
7. [Key Engineering Patterns Explained](#7-key-engineering-patterns-explained)
8. [How to Run the Project](#8-how-to-run-the-project)
9. [Glossary](#9-glossary)

---

## 1. What This Project Does

EuroGrid-Sync is a **data engineering pipeline** that:

1. **Ingests** real-time European power grid data (electricity generation and day-ahead prices) from the [ENTSO-E Transparency Platform](https://transparency.entsoe.eu/) API.
2. **Stores** configuration data (which countries to track) in a Postgres database.
3. **Loads** all raw data into a **DuckDB** analytical warehouse.
4. **Transforms** the raw data through a layered "medallion" architecture using **dbt** (Bronze → Silver → Gold).
5. **Orchestrates** the entire process automatically with **Dagster** (scheduling, sensors, monitoring).
6. **Visualizes** the final analytics on an interactive **Streamlit** dashboard.

**In plain English:** The pipeline watches European countries you care about, grabs their electricity data daily, cleans and aggregates it, and shows you charts of generation trends and energy prices.

---

## 2. The Tech Stack (and Why Each Tool Was Chosen)

| Tool | Role | Why This Tool? |
|------|------|----------------|
| **dlt** (data load tool) | Data ingestion | Lightweight Python-native ingestion library. No heavy infrastructure needed — just write Python generators and dlt handles schema detection, incremental loading, and writing to the warehouse. |
| **DuckDB** | Analytical warehouse | An embedded (file-based) analytical database. No server to manage — it's just a `.duckdb` file on disk. Perfect for local development and learning. Think of it as "SQLite for analytics." |
| **dbt** (data build tool) | Data transformation | The industry standard for SQL-based transformations. You write SQL `SELECT` statements and dbt handles creating tables/views, dependency ordering, and testing. |
| **Dagster** | Orchestration | A modern orchestrator that schedules your pipelines, monitors runs, detects failures, and provides a web UI for observability. It's the "conductor" of the whole process. |
| **Postgres** | Configuration database | Stores the "watchlist" — which countries to track. Demonstrates a common pattern where pipeline config lives in a database, not hardcoded. |
| **Streamlit** | Dashboard / visualization | A Python library that creates interactive web dashboards with just a few lines of code. No frontend development needed. |
| **Docker Compose** | Container orchestration | Packages Postgres and Dagster into containers so you can spin up the infrastructure with one command. |

### How These Tools Relate to the "Modern Data Stack"

The **Modern Data Stack (MDS)** is a set of principles popular in data engineering:

- **ELT over ETL**: Load raw data first (Extract-Load), then Transform inside the warehouse — instead of transforming before loading. This project follows ELT: dlt loads raw data into DuckDB, then dbt transforms it.
- **SQL-first transformations**: dbt lets analysts and engineers write SQL instead of complex Python scripts for transformations.
- **Separation of concerns**: Each tool does one thing well (ingestion ≠ transformation ≠ orchestration ≠ visualization).
- **Declarative pipelines**: You declare *what* you want (a SQL model, a schedule), and the tools figure out *how* to execute it.

---

## 3. Architecture Overview

Here's how all the pieces connect:

```
                    ┌──────────────────────────┐
                    │    ENTSO-E API            │
                    │  (European energy data)   │
                    └────────────┬─────────────┘
                                 │
                                 ▼
┌──────────────┐      ┌──────────────────────┐
│  Postgres    │─────▶│   dlt Ingestion       │
│  (watchlist  │      │   (run_pipeline.py)   │
│   config)    │      └──────────┬────────────┘
└──────────────┘                 │
       ▲                         │ writes raw data
       │                         ▼
  infra/init.sql        ┌──────────────────┐
  (seed data)           │     DuckDB        │
                        │  warehouse.duckdb │
                        └────────┬──────────┘
                                 │
                                 ▼
                        ┌──────────────────┐
                        │   dbt Models      │
                        │                   │
                        │  Bronze (staging) │
                        │     ▼             │
                        │  Silver (cleaned) │
                        │     ▼             │
                        │  Gold  (marts)    │
                        └────────┬──────────┘
                                 │
                                 ▼
                        ┌──────────────────┐
                        │   Streamlit App   │
                        │  (dashboard UI)   │
                        │  localhost:8501   │
                        └──────────────────┘

    ┌───────────────────────────────────────────┐
    │         Dagster (Orchestrator)             │
    │  Schedules & monitors the entire flow     │
    │  UI available at localhost:3000            │
    │                                           │
    │  1. Triggers dlt ingestion                │
    │  2. Triggers dbt transformations          │
    │  3. Runs daily at 06:00 UTC               │
    │  4. Sensor detects new data → triggers    │
    └───────────────────────────────────────────┘
```

---

## 4. The Medallion Architecture (Bronze → Silver → Gold)

The **Medallion Architecture** is a data design pattern (popularized by Databricks) that organizes data into three layers of increasing quality:

### Bronze Layer (Raw Staging)
- **What it is:** A 1-to-1 copy of the raw source data.
- **Why it exists:** You always want to keep the original data untouched. If you make a mistake in transformation, you can always go back to Bronze and re-derive everything.
- **In this project:** `stg_generation.sql`, `stg_prices.sql`, `stg_watchlist.sql` — these are simple `SELECT * FROM source_table` views.

### Silver Layer (Cleaned & Joined)
- **What it is:** Data that has been cleaned, validated, and joined together.
- **Why it exists:** Business logic starts here — you combine datasets, fix data types, handle nulls, rename columns to consistent names.
- **In this project:** `silver_energy.sql` — joins generation data with price data on `country_code` and `timestamp`, so you have one unified dataset.

### Gold Layer (Business-Ready Aggregations)
- **What it is:** Pre-computed metrics and aggregations ready for consumption by dashboards, reports, or ML models.
- **Why it exists:** End users (analysts, dashboards) shouldn't have to write complex SQL. Gold tables are simple to query.
- **In this project:**
  - `price_vs_generation.sql` — daily averages of generation and price per country.
  - `carbon_intensity.sql` — carbon intensity (g CO₂/kWh) calculated from fuel mix.

### Why Not Just Transform Everything in One Step?

Layering gives you:
- **Debuggability**: You can inspect data at each layer to find where issues arise.
- **Reusability**: The Silver layer can feed multiple Gold models without duplicating cleaning logic.
- **Resilience**: If a Gold model breaks, Bronze and Silver are unaffected.

---

## 5. File-by-File Walkthrough

### 5.1 Infrastructure

#### `docker-compose.yml` — Container Definitions

This file defines two services that run in Docker containers:

```yaml
services:
  postgres:       # The configuration database
  dagster:        # The orchestrator UI (Dagit)
  dagster-daemon: # Background process for schedules/sensors
```

**Postgres service:**
- Runs Postgres 15 with user `eurogrid`, password `eurogrid`, database `eurogrid`.
- On first startup, it runs `infra/init.sql` to create and seed the watchlist table.
- Accessible at `localhost:5432`.

**Dagster service:**
- Runs the Dagster web UI (called "Dagit") at `localhost:3000`.
- Mounts the entire project folder so it can find `dagster_repository.py`.

**Dagster-daemon service:**
- A background worker that executes schedules and sensors.
- Without this, the daily schedule and data sensor wouldn't actually trigger.

**Key concept — Docker volumes:**
```yaml
volumes:
  - ./infra/init.sql:/docker-entrypoint-initdb.d/init.sql:ro
```
This line maps your local `infra/init.sql` file into the container's special init directory. Postgres automatically runs any SQL files it finds there on first boot. The `:ro` means read-only.

---

#### `infra/init.sql` — Database Seed Script

```sql
CREATE TABLE IF NOT EXISTS watchlisted_countries (
  country_code TEXT PRIMARY KEY,
  country_name TEXT NOT NULL,
  min_carbon_intensity NUMERIC DEFAULT 0,
  max_carbon_intensity NUMERIC
);

INSERT INTO watchlisted_countries (country_code, country_name, ...)
VALUES ('DE', 'Germany', 0, 250), ('FR', 'France', 0, 150), ('ES', 'Spain', 0, 150)
ON CONFLICT (country_code) DO NOTHING;
```

**What it does:**
1. Creates a `watchlisted_countries` table if it doesn't exist.
2. Inserts three countries: Germany, France, Spain.
3. `ON CONFLICT DO NOTHING` makes it **idempotent** — running it twice won't cause errors or duplicate rows.

**Why a watchlist table?**
Instead of hardcoding which countries to track in Python, the pipeline reads from this table. This is a **config-driven** pattern: to add a new country, you just insert a row — no code changes needed.

---

#### `requirements.txt` — Python Dependencies

Key dependencies and what they're for:

| Package | Purpose |
|---------|---------|
| `dagster>=2.0.0` | Orchestration framework |
| `dagster-dbt>=0.13.0` | Dagster integration with dbt |
| `dlt>=1.1.0` | Data ingestion library |
| `entsoe-py>=0.6.0` | Python client for the ENTSO-E API |
| `psycopg2-binary>=2.9.0` | PostgreSQL driver for Python |
| `duckdb>=0.8.3` | Embedded analytical database |
| `pandas>=2.0.0` | Data manipulation (used by entsoe-py) |
| `python-dotenv>=1.0.0` | Loads `.env` files into environment variables |
| `streamlit>=1.25.0` | Dashboard framework |
| `ruff>=0.1.0` | Python linter (code quality) |
| `pytest>=7.0.0` | Testing framework |

---

### 5.2 Data Ingestion (dlt)

#### `dlt/__init__.py` — Package Marker

A single comment line. Its only purpose is to tell Python that the `dlt/` folder is a package, so you can run `python -m dlt.run_pipeline`.

---

#### `dlt/run_pipeline.py` — The Ingestion Pipeline (The Heart of the Project)

This is the most important file. Let's break it down section by section.

##### Environment & Configuration Helpers

```python
ENV_PATH = Path(__file__).resolve().parents[1] / ".env"

def _load_env() -> None:
    if ENV_PATH.exists():
        load_dotenv(dotenv_path=ENV_PATH)
```

Loads environment variables from a `.env` file at the project root. This keeps secrets (like API keys) out of your code.

```python
def _postgres_conn_params() -> dict:
    return {
        "host": os.getenv("POSTGRES_HOST", "localhost"),
        "port": int(os.getenv("POSTGRES_PORT", "5432")),
        ...
    }
```

Builds Postgres connection parameters from environment variables, with sensible defaults. This means you can run locally with defaults or override in production.

##### State Management (Incremental Loading)

```python
def _read_state() -> dict:
    path = _state_path()
    if not path.exists():
        return {}
    return json.loads(path.read_text())

def _write_state(state: dict) -> None:
    _state_path().write_text(json.dumps(state, indent=2))
```

**What is "state"?** When you run the pipeline, it remembers where it left off — specifically, the latest timestamp it successfully fetched. Next time it runs, it only fetches data *after* that timestamp. This is called **incremental loading**.

**Why is this important?** Without state, every run would re-download all historical data. With state, you only fetch what's new — saving time and API quota.

The state is stored in `dlt_state.json` at the project root (git-ignored so it stays local).

##### Country-to-Zone Mapping

```python
def _get_country_zone(country_code: str) -> str:
    mapping = {
        "DE": "10Y1001A1001A83F",  # Germany
        "FR": "10YFR-RTE------C",  # France
        "ES": "10YES-REE------0",  # Spain
    }
    return mapping.get(country_code.upper(), country_code)
```

ENTSO-E doesn't use simple country codes like "DE" or "FR". Instead, it uses **bidding zone codes** (long alphanumeric identifiers). This function translates between the two.

##### dlt Resources (Data Sources)

In dlt, a **resource** is a Python generator function decorated with `@dlt.resource`. Each resource produces rows of data that dlt writes to the destination (DuckDB).

**Resource 1: `watchlist()`**
```python
@dlt.resource
def watchlist() -> dict:
    conn = psycopg2.connect(**_postgres_conn_params())
    cur = conn.cursor()
    cur.execute("SELECT ... FROM watchlisted_countries")
    for row in cur.fetchall():
        yield { "country_code": ..., "country_name": ..., ... }
```

- Connects to Postgres and reads the watchlist configuration.
- Uses `yield` to produce one dict per country. This is a Python **generator** — it produces data lazily, one row at a time, instead of building a list in memory.
- The yielded dicts become rows in the `raw.watchlist` table in DuckDB.

**Resource 2: `entsoe_generation(watchlist)`**
```python
@dlt.resource
def entsoe_generation(watchlist: list[dict]) -> dict:
    # If no API key, yield sample data for testing
    if api_key == "__DUMMY__":
        yield {"country_code": "DE", "timestamp": ..., "generation_mw": 46000}
        return

    # Otherwise, fetch real data from ENTSO-E
    client = EntsoePandasClient(api_key=api_key)
    for config in watchlist:
        df = client.query_generation(zone, start=start, end=end)
        for ts, value in df.iteritems():
            yield {"country_code": ..., "timestamp": ..., "generation_mw": ...}
```

- Takes the watchlist as input (so it only fetches data for configured countries).
- Has a **sample mode**: if you don't have an API key, it yields fake data so you can still test the pipeline end-to-end.
- Uses **incremental loading**: it reads the last-fetched timestamp from state, and only queries data after that point.
- Writes to `raw.entsoe_generation` in DuckDB.

**Resource 3: `entsoe_generation_by_fuel(watchlist)`**
- Similar to `entsoe_generation`, but fetches generation broken down by fuel type (Coal, Gas, Wind, Solar, etc.).
- This data powers the carbon intensity calculation in the Gold layer.
- Writes to `raw.entsoe_generation_by_fuel` in DuckDB.

**Resource 4: `entsoe_prices(watchlist)`**
- Fetches day-ahead electricity prices per country.
- Also uses incremental loading.
- Writes to `raw.entsoe_prices` in DuckDB.

##### The `run()` Function — Putting It All Together

```python
def run() -> None:
    _load_env()
    duckdb_path = _duckdb_path()
    Path(duckdb_path).parent.mkdir(parents=True, exist_ok=True)

    # Pull watchlist first (it drives the other resources)
    watchlist_data = list(watchlist())

    pipeline = dlt.pipeline(
        pipeline_name="eurogrid",
        destination="duckdb",
        destination_path=duckdb_path,
        dataset_name="raw",       # All tables go under the "raw" schema
        full_refresh=False,        # Incremental mode (don't wipe existing data)
    )

    pipeline.run(
        watchlist_data,
        entsoe_generation(watchlist_data),
        entsoe_generation_by_fuel(watchlist_data),
        entsoe_prices(watchlist_data),
    )
```

Step by step:
1. Load environment variables.
2. Ensure the `duckdb/` directory exists.
3. Fetch the watchlist from Postgres — this must happen first because the other resources need it.
4. Create a dlt pipeline targeting DuckDB with `dataset_name="raw"` (creates tables like `raw.watchlist`, `raw.entsoe_generation`, etc.).
5. Run all four resources. dlt auto-detects the schema from the yielded dicts and creates/updates the tables.

---

### 5.3 Data Transformation (dbt)

#### `dbt/dbt_project.yml` — dbt Project Configuration

```yaml
name: "eurogrid_dbt"
profile: "eurogrid"

models:
  eurogrid_dbt:
    +materialized: view      # Default: all models are views
    bronze:
      +materialized: view    # Bronze layer: views
    silver:
      +materialized: view    # Silver layer: views
    gold:
      +materialized: table   # Gold layer: tables (persisted for performance)
```

**Views vs Tables:**
- A **view** is a saved SQL query — it doesn't store data, it runs the query every time you read from it. Cheap to create, always up-to-date.
- A **table** stores the query results physically. Faster to read, but takes up space and needs to be refreshed.
- The Gold layer uses tables because dashboards need fast reads. Bronze and Silver use views because they're intermediate steps.

---

#### `dbt/profiles.yml` — Database Connection

```yaml
eurogrid:
  target: dev
  outputs:
    dev:
      type: duckdb
      path: ../duckdb/warehouse.duckdb
```

Tells dbt to connect to the DuckDB warehouse file. The `path` is relative to the dbt project directory.

---

#### `dbt/models/schema.yml` — Source Definitions & Tests

```yaml
sources:
  - name: raw
    tables:
      - name: watchlist
      - name: entsoe_generation
      - name: entsoe_prices
```

**Sources** tell dbt about tables that already exist (created by dlt). You reference them in SQL with `{{ source('raw', 'entsoe_generation') }}`.

```yaml
models:
  - name: stg_watchlist
    tests:
      - unique:
          column_name: country_code
      - not_null:
          column_name: country_code
```

**Tests** are data quality checks that dbt runs after building models:
- `unique`: Asserts no duplicate values in a column.
- `not_null`: Asserts no NULL values in a column.

If a test fails, dbt reports an error — this is your **data quality safety net**.

---

#### Bronze Models

**`dbt/models/bronze/stg_generation.sql`**
```sql
{{ config(materialized="view") }}
select * from {{ source('raw', 'entsoe_generation') }}
```

This is the simplest possible dbt model: a view that mirrors the raw table. The `{{ source(...) }}` syntax is a **Jinja template** — dbt replaces it with the actual table name at build time.

**Why not just use the raw table directly?**
- It creates a clean dependency chain that dbt can track.
- If the raw table name changes, you only update `schema.yml` — all downstream models still reference `stg_generation`.
- You could add column renames, type casts, or filters here without touching downstream models.

The same pattern applies to `stg_prices.sql` and `stg_watchlist.sql`.

---

#### Silver Model

**`dbt/models/silver/silver_energy.sql`**
```sql
with generation as (
  select country_code, timestamp, generation_mw
  from {{ ref('stg_generation') }}
),
prices as (
  select country_code, timestamp, price_eur_mwh
  from {{ ref('stg_prices') }}
)
select
  gen.country_code, gen.timestamp, gen.generation_mw, prices.price_eur_mwh
from generation gen
left join prices using (country_code, timestamp)
```

**What's happening:**
1. Two CTEs (Common Table Expressions) select from the Bronze staging models.
2. They are `LEFT JOIN`ed on `country_code` and `timestamp`.
3. Result: A unified dataset with both generation and price for every timestamp and country.

**`{{ ref('stg_generation') }}`** is dbt's way of referencing another model. dbt uses these references to build a **DAG (Directed Acyclic Graph)** — it knows `silver_energy` depends on `stg_generation` and `stg_prices`, so it builds those first.

**Why a LEFT JOIN?** We want all generation records even if there's no matching price (prices may have gaps). A left join keeps all rows from the left table (`generation`) and fills in `NULL` where no price exists.

---

#### Gold Models

**`dbt/models/gold/price_vs_generation.sql`**
```sql
select
  country_code,
  date_trunc('day', timestamp) as day,
  avg(generation_mw)   as avg_generation_mw,
  avg(price_eur_mwh)   as avg_price_eur_mwh,
  case
    when avg(generation_mw) > 0 then avg(price_eur_mwh) / avg(generation_mw)
    else null
  end as price_per_mw
from {{ ref('silver_energy') }}
group by country_code, day
```

**What's happening:**
1. `date_trunc('day', timestamp)` — Truncates timestamps to the day level (groups hourly data into daily).
2. `avg(generation_mw)` — Computes daily average generation.
3. `avg(price_eur_mwh)` — Computes daily average price.
4. `price_per_mw` — A derived metric: how much does each MW of generation cost? Protected by a `CASE` to avoid division by zero.
5. `GROUP BY country_code, day` — One row per country per day.

This table is what the Streamlit dashboard reads.

---

**`dbt/models/gold/carbon_intensity.sql`**

This is a more complex model that calculates **carbon intensity** (grams of CO₂ per kilowatt-hour):

1. **Assigns emission factors** to each fuel type based on [IPCC values](https://www.ipcc.ch/):
   - Coal: 820 g CO₂/kWh (very dirty)
   - Gas: 490
   - Oil: 650
   - Nuclear: 12 (very clean)
   - Wind: 11
   - Solar: 48
   - Hydro: 24

2. **Computes the fuel share** — what fraction of total generation each fuel type represents.

3. **Multiplies share × emission factor** to get each fuel's carbon contribution.

4. **Sums up** to get overall carbon intensity for that country and timestamp.

5. **Also outputs** the individual fuel shares (coal_share, gas_share, etc.) for analysis.

This model reads from a separate source (`raw.entsoe_generation_by_fuel`) that has fuel-type breakdown data.

---

### 5.4 Orchestration (Dagster)

#### `dagster/workspace.yaml` — Dagster Entry Point

```yaml
load_from:
  - python_file: ../dagster_repository.py
```

Tells Dagster which Python file contains the pipeline definitions. This is the first file Dagster looks for when starting up.

---

#### `dagster_repository.py` — The Orchestration Brain

This file defines everything Dagster needs to manage the pipeline.

##### Operations (Ops)

Dagster **ops** are individual units of work (like functions in a pipeline):

**Op 1: `run_dlt_pipeline`**
```python
@op(description="Run the dlt ingestion pipeline to get raw data into DuckDB.")
def run_dlt_pipeline(context):
    from dlt.run_pipeline import run as run_dlt
    run_dlt()
    context.log.info("dlt pipeline completed")
```
- Imports and runs the dlt pipeline.
- `context.log.info(...)` writes to Dagster's log system (visible in the UI).

**Op 2: `run_dbt`**
```python
@op(description="Run dbt models using the local DuckDB warehouse.")
def run_dbt(context):
    subprocess.run(["dbt", "deps"], cwd=dbt_dir, check=True, env=env)
    subprocess.run(["dbt", "run"], cwd=dbt_dir, check=True, env=env)
    subprocess.run(["dbt", "test"], cwd=dbt_dir, check=True, env=env)
```
- Runs three dbt commands in sequence:
  1. `dbt deps` — Install dbt packages/dependencies.
  2. `dbt run` — Build all models (creates views and tables in DuckDB).
  3. `dbt test` — Run data quality tests.
- `check=True` means if any command fails, the whole op fails (and Dagster reports the error).

##### Job

```python
@job
def etl_job():
    run_dbt(run_dlt_pipeline())
```

A **job** chains ops together. Here, `run_dlt_pipeline` runs first, then its output is passed to `run_dbt`. This creates a dependency: dbt only runs after dlt succeeds.

##### Schedule

```python
@schedule(job=etl_job, cron_schedule="0 6 * * *")
def daily_etl_schedule(context):
    return {}
```

Runs the `etl_job` every day at 06:00 UTC. Cron syntax: `0 6 * * *` means "minute 0 of hour 6, every day of every month, every day of the week."

**Why 06:00 UTC?** ENTSO-E typically publishes day-ahead prices around this time, so running after publication ensures you get the latest data.

##### Sensor

```python
@sensor(job=etl_job)
def duckdb_new_data_sensor(context):
    latest = _get_latest_price_timestamp()
    if latest and latest > cursor_value:
        return RunRequest()
    else:
        return SkipReason(f"No new data since {cursor_value}")
```

A **sensor** is like a "watcher" that polls for conditions and triggers runs:
1. It queries DuckDB for the latest price timestamp.
2. It compares against a **cursor** (persistent bookmark of the last value it saw).
3. If new data exists → trigger a run.
4. If no new data → skip.

This is useful for event-driven pipelines where you don't want to wait for a schedule.

##### Repository

```python
@repository
def eurogrid_repository():
    return [etl_job, daily_etl_schedule, duckdb_new_data_sensor]
```

A **repository** is Dagster's way of grouping related jobs, schedules, and sensors. Dagster loads this to discover what's available.

---

### 5.5 Visualization (Streamlit)

#### `streamlit_app/app.py` — The Dashboard

```python
@st.cache_data
def load_data(duckdb_path: str) -> pd.DataFrame:
    con = duckdb.connect(duckdb_path)
    df = con.execute("select * from price_vs_generation").df()
    return df
```

- Connects to DuckDB and reads the Gold-layer `price_vs_generation` table.
- `@st.cache_data` is a decorator that **caches** the result — the query only runs once, and subsequent renders reuse the cached DataFrame. This makes the dashboard fast.

**The main function builds the UI:**

1. **Sidebar filters:**
   - Country multiselect (populated from the watchlist)
   - Date range picker

2. **Main content:**
   - A metric card showing the number of tracked countries.
   - A table with the latest daily aggregated metrics (generation, price, efficiency).
   - A line chart showing generation and price trends over time.
   - A table displaying the full watchlist configuration.

3. **Error handling:**
   - If DuckDB doesn't exist → shows an error asking you to run the pipeline first.
   - If no data matches the filters → shows an info message.

---

### 5.6 CI/CD

#### `.github/workflows/ci.yml` (if present)

The GitHub Actions workflow validates code quality on every push/PR:

1. **Ruff** — Lints Python code for style and common errors.
2. **dbt parse / test** — Validates SQL syntax and runs data quality tests.
3. **Dagster import** — Verifies the repository module loads without errors.
4. **pytest** — Runs any unit tests.

This is a **CI (Continuous Integration)** pipeline — it catches issues before they reach the main branch.

---

## 6. How Data Flows End-to-End

Here's the complete data journey, step by step:

### Step 1: Postgres Has the Configuration
When you run `docker compose up`, Postgres starts and runs `infra/init.sql`, creating the `watchlisted_countries` table with Germany, France, and Spain.

### Step 2: dlt Reads Configuration + Fetches Data
When the pipeline runs (manually or via Dagster):

1. `watchlist()` resource connects to Postgres, reads the three countries.
2. For each country, `entsoe_generation()` fetches electricity generation data from ENTSO-E.
3. `entsoe_generation_by_fuel()` fetches generation broken down by fuel type.
4. `entsoe_prices()` fetches day-ahead electricity prices.
5. All data is written to DuckDB under the `raw` schema:
   - `raw.watchlist`
   - `raw.entsoe_generation`
   - `raw.entsoe_generation_by_fuel`
   - `raw.entsoe_prices`

### Step 3: dbt Transforms Raw → Bronze → Silver → Gold
When `dbt run` executes:

1. **Bronze:** Creates views that mirror raw tables (`stg_generation`, `stg_prices`, `stg_watchlist`).
2. **Silver:** Creates `silver_energy` by joining generation + prices on country and timestamp.
3. **Gold:** Creates two tables:
   - `price_vs_generation` — Daily aggregated metrics.
   - `carbon_intensity` — CO₂ intensity from fuel mix.

dbt automatically determines the correct build order from `{{ ref() }}` and `{{ source() }}` references.

### Step 4: Streamlit Reads Gold Tables
The dashboard queries `price_vs_generation` and `watchlist` from DuckDB, displays filters, metrics, and charts.

### Step 5: Dagster Keeps Everything Running
- The daily schedule triggers Step 2 + Step 3 at 06:00 UTC.
- The sensor can also trigger if it detects new data was loaded.
- The Dagster UI shows run history, logs, and pipeline status.

---

## 7. Key Engineering Patterns Explained

### Idempotency
**Definition:** Running an operation multiple times produces the same result as running it once.

**Where it's used:**
- `infra/init.sql` uses `CREATE TABLE IF NOT EXISTS` and `ON CONFLICT DO NOTHING`.
- dlt's `full_refresh=False` appends only new data — re-running doesn't duplicate rows.
- dbt models are rebuilt from scratch on every `dbt run` — always consistent.

**Why it matters:** In production, pipelines crash and get retried. Idempotent operations are safe to retry without corrupting data.

### Incremental Loading
**Definition:** Only processing new or changed data since the last run.

**Where it's used:** The `_read_state()` / `_write_state()` functions in `run_pipeline.py` track the last-fetched timestamp per country/resource. On the next run, only data after that timestamp is fetched.

**Why it matters:** Without this, you'd re-download all historical data on every run — slow and wasteful.

### Config-Driven Pipelines
**Definition:** Pipeline behavior is controlled by configuration (database tables, YAML files, environment variables) rather than hardcoded values.

**Where it's used:**
- The watchlist in Postgres controls which countries are tracked.
- `.env` files control database connections and API keys.
- `dbt_project.yml` and `profiles.yml` configure dbt behavior.

**Why it matters:** You can change behavior (add a country, switch databases) without modifying code.

### Separation of Concerns
**Definition:** Each component handles one responsibility.

| Component | Responsibility |
|-----------|----------------|
| dlt | Getting data from sources into the warehouse |
| DuckDB | Storing and querying data |
| dbt | Transforming data (SQL logic) |
| Dagster | Scheduling, monitoring, error handling |
| Streamlit | Displaying results |

**Why it matters:** You can swap any component (e.g., replace DuckDB with Snowflake) without rewriting the others.

### ELT (Extract-Load-Transform)
**Definition:** Load raw data first, then transform inside the warehouse.

**How this project does it:**
1. **Extract + Load** (dlt): Pull data from APIs/Postgres → write to DuckDB raw tables.
2. **Transform** (dbt): Run SQL inside DuckDB to reshape raw data into analytics-ready tables.

**Why not ETL?** In ETL, you transform before loading, which means raw data is lost. With ELT, you always have the raw data in Bronze and can re-derive any transformation.

---

## 8. How to Run the Project

### Prerequisites
- Python 3.10+
- Docker Desktop (for Postgres and Dagster)
- (Optional) An ENTSO-E API key — [register here](https://transparency.entsoe.eu/) (free, email required)

### Step-by-Step

```bash
# 1. Clone and enter the project
cd data-eng-energy

# 2. Create a virtual environment
python -m venv .venv

# On Windows:
.venv\Scripts\activate

# On macOS/Linux:
source .venv/bin/activate

# 3. Install Python dependencies
pip install -r requirements.txt

# 4. Install dbt-duckdb adapter (if not already installed)
pip install dbt-duckdb

# 5. Set up environment variables
# Copy the example and fill in your ENTSO-E API key (or leave as __DUMMY__ for sample mode)
copy .env.example .env        # Windows
# cp .env.example .env        # macOS/Linux

# 6. Start Docker services (Postgres + Dagster)
docker compose up -d

# 7. Run the ingestion pipeline
python -m dlt.run_pipeline

# 8. Run dbt transformations
cd dbt
set DBT_PROFILES_DIR=%cd%     # Windows
# export DBT_PROFILES_DIR=$(pwd)  # macOS/Linux
dbt run
dbt test
cd ..

# 9. Launch the Streamlit dashboard
streamlit run streamlit_app/app.py
# Opens at http://localhost:8501

# 10. (Optional) Open Dagster UI
# Already running at http://localhost:3000 from step 6
```

### Running in Sample Mode (No API Key)
If you don't have an ENTSO-E API key, the pipeline works in **sample mode** — it generates fake data so you can test the entire flow. Just set `ENTSOE_API_KEY=__DUMMY__` in your `.env` file (or leave it empty).

### Useful Commands

| Command | What it does |
|---------|-------------|
| `python -m dlt.run_pipeline` | Run data ingestion |
| `dbt run` | Build all dbt models |
| `dbt test` | Run data quality tests |
| `dbt run --select gold` | Build only Gold layer models |
| `streamlit run streamlit_app/app.py` | Start the dashboard |
| `docker compose up -d` | Start Postgres + Dagster |
| `docker compose down` | Stop all containers |
| `docker compose logs postgres` | View Postgres logs |
| `ruff check .` | Lint Python code |

---

## 9. Glossary

| Term | Definition |
|------|-----------|
| **API** | Application Programming Interface — a way for programs to communicate. ENTSO-E provides an API for accessing energy data. |
| **Bidding Zone** | A region in the European electricity market where a single price applies. Countries may have one or multiple zones. |
| **CTE** | Common Table Expression — a `WITH ... AS (...)` clause in SQL that creates a temporary named result set. |
| **DAG** | Directed Acyclic Graph — a structure where operations have dependencies that flow in one direction (no loops). dbt and Dagster both build DAGs. |
| **dbt** | Data Build Tool — transforms data using SQL inside your warehouse. |
| **dlt** | Data Load Tool — a Python library for extracting and loading data. |
| **DuckDB** | An embedded analytical database (like SQLite but optimized for analytics). |
| **ELT** | Extract, Load, Transform — a pattern where raw data is loaded first, then transformed in the warehouse. |
| **ENTSO-E** | European Network of Transmission System Operators for Electricity — provides the Transparency Platform API for European energy data. |
| **Generator** | A Python function using `yield` to produce values one at a time, without loading everything into memory. |
| **Idempotent** | An operation that produces the same result whether you run it once or many times. |
| **Incremental Loading** | Only fetching/processing data that is new since the last pipeline run. |
| **Jinja** | A Python templating language. dbt uses it in SQL files for `{{ ref() }}`, `{{ source() }}`, `{{ config() }}`. |
| **Materialization** | How dbt creates a model — as a `view` (saved query) or `table` (stored data). |
| **Medallion Architecture** | A layered data design: Bronze (raw) → Silver (cleaned) → Gold (aggregated). |
| **Op** | A Dagster operation — a single unit of work in a pipeline. |
| **Resource (dlt)** | A decorated Python generator that produces rows of data for dlt to load. |
| **Sensor** | A Dagster component that watches for conditions and triggers pipeline runs. |
| **Schema** | A namespace in a database (like `raw.*`). Groups related tables together. |
