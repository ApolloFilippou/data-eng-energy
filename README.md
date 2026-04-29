# EuroGrid-Sync

A portfolio-grade data engineering project showcasing a **modern local-first data stack** built with:

- **Dagster** (orchestration / assets)
- **dlt** (schema-driven ingestion + incremental loads)
- **DuckDB** (local data warehouse)
- **dbt** (transformations + testing)
- **Postgres (Docker)** (OLTP config source)
- **Streamlit** (consumption / dashboard)

> The goal is to demonstrate a full data lifecycle: **Source → Ingest → Transform → Serve**.

---

## 🧁 What This Project Does

This project pulls real-time European power grid data from the **ENTSO-E Transparency Platform** (generation + day-ahead prices) and joins it with local configuration (countries to track, carbon thresholds) stored in **Postgres**.

**Full data pipeline:**

1. **Ingest** (dlt) → extract ENTSO-E generation (total + by fuel type) and prices, plus Postgres config
2. **Load** (dlt) → raw tables land in DuckDB
3. **Transform** (dbt) → Bronze (raw) → Silver (cleaned) → Gold (marts)
   - **Carbon Intensity Model** computes grams of CO₂/kWh for each country + timestamp based on generation mix
4. **Orchestrate** (Dagster) → daily schedule + sensor-driven runs
5. **Serve** (Streamlit) → dashboard showing carbon intensity trends, price correlations, alerts

---

## 🚀 What You Can Build With This Repo

This project ingests real-time European power grid data from the **ENTSO-E Transparency Platform** (generation + day-ahead prices) and joins it with a local, user-driven configuration store in **Postgres**.

Your pipeline then:

1. Loads raw data into DuckDB (Bronze)
2. Cleans and models it with dbt (Silver / Gold)
3. Computes **carbon intensity** based on generation mix (Coal, Gas, Nuclear, Wind, Solar, Hydro)
4. Orchestrates everything with Dagster (including lineage + schedules + sensors)
5. Serves insights via a simple Streamlit dashboard

---

## ✅ Quick Start

There are **two ways** to run this project:

| | **Docker** | **Local (no Docker)** |
|---|---|---|
| **Postgres** | Auto-provisioned via `docker compose` | Optional — pipeline falls back to hardcoded watchlist |
| **Dagster** | Runs in containers | Runs natively on your machine |
| **Setup** | `docker compose up -d` | `.\scripts\setup_local.ps1` (Windows) or `bash scripts/setup_local.sh` |

---

### Option A: Docker Setup

#### 1) Clone the repo

```bash
cd ~/somewhere
git clone <repo-url> eurogrid-sync
cd eurogrid-sync
```

#### 2) Install dependencies & set up secrets

Create a Python virtual environment and install the required packages:

```bash
python -m venv .venv
source .venv/Scripts/activate  # Windows
# OR: source .venv/bin/activate  # macOS / Linux
pip install -r requirements.txt
```

Copy the example environment file and fill in your values:

```bash
cp .env.example .env
# Edit .env and set ENTSOE_API_KEY
```

⚠️ You need an ENTSO‑E API key (free, requires email confirmation).

#### 3) Start the stack (Postgres + Dagster)

```bash
docker compose up -d
```

- Postgres will be available at `localhost:5432`
- Dagit (Dagster UI) will be available at http://localhost:3000

#### 4) Run the pipeline (first ingestion)

From your host terminal (outside Docker):

```bash
python -m dlt.run_pipeline
```

⚠️ This will pull data from ENTSO‑E (requires `ENTSOE_API_KEY`) and store it in `duckdb/warehouse.duckdb`.

#### 5) Run dbt transformations

```bash
cd dbt
export DBT_PROFILES_DIR=$(pwd)
dbt deps
dbt run
dbt test
```

#### 6) Launch the dashboard

```bash
streamlit run streamlit_app/app.py
```

Then open http://localhost:8501 in your browser.

---

### Option B: Local Setup (No Docker)

If you cannot install Docker (e.g. corporate restrictions), you can run everything natively. **No PostgreSQL installation is required** — the ingestion pipeline automatically falls back to a hardcoded watchlist (DE, FR, ES) when Postgres is unavailable.

#### Prerequisites

- Python 3.12+
- (Optional) PostgreSQL 15+ — only if you want to manage the watchlist via a database

#### 1) Clone the repo

```bash
git clone <repo-url> eurogrid-sync
cd eurogrid-sync
```

#### 2) Run the setup script

**Windows (PowerShell):**
```powershell
.\scripts\setup_local.ps1
```

**macOS / Linux:**
```bash
bash scripts/setup_local.sh
```

This will:
- Create a `.venv` virtual environment
- Install all Python dependencies (including `dbt-duckdb` and `dagster-webserver`)
- Prepare the local `dagster_home/` directory
- Copy `.env.example` → `.env` if `.env` doesn't exist yet

#### 3) Configure your API key

Edit `.env` and set your ENTSO-E API key:

```
ENTSOE_API_KEY=your-key-here
```

Or use `ENTSOE_API_KEY=__DUMMY__` to run with sample data (no API key needed).

#### 4a) Start all services (Dagster + Streamlit)

**Windows (PowerShell):**
```powershell
.\scripts\run_local.ps1
```

**macOS / Linux:**
```bash
bash scripts/run_local.sh
```

This starts:
- **Dagster webserver** at http://localhost:3000
- **Dagster daemon** (schedules + sensors) in the background
- **Streamlit dashboard** at http://localhost:8501

To stop all services:
```powershell
.\scripts\run_local.ps1 -StopAll          # Windows
bash scripts/run_local.sh stop             # macOS / Linux
```

#### 4b) Or: run the pipeline once (without Dagster)

If you just want to test the pipeline without Dagster orchestration:

**Windows (PowerShell):**
```powershell
.\scripts\run_pipeline_local.ps1
```

**macOS / Linux:**
```bash
bash scripts/run_pipeline_local.sh
```

This runs `dlt ingestion` → `dbt run` → `dbt test` sequentially, then exits.

#### 5) (Optional) Local PostgreSQL

If you want full parity with the Docker setup (managing the watchlist via Postgres):

1. Install PostgreSQL 15+ locally
2. Create a database and user:
   ```sql
   CREATE USER eurogrid WITH PASSWORD 'eurogrid';
   CREATE DATABASE eurogrid OWNER eurogrid;
   ```
3. Run the seed script:
   ```bash
   psql -U eurogrid -d eurogrid -f infra/init.sql
   ```
4. The default env vars in `.env.example` already point to `localhost:5432`

---

## 🧭 Project Structure

- `docker-compose.yml` – spins up Postgres + Dagster environment (Docker path).
- `scripts/` – setup and run scripts for local development (no Docker).
- `infra/init.sql` – creates the local watchlist configuration table in Postgres.
- `ingestion/` – dlt pipeline for ingesting ENTSO‑E + Postgres data into DuckDB.
- `dbt/` – transformations (Bronze → Silver → Gold) + tests.
- `dagster/` – workspace configuration for the Dagster code server.
- `dagster_repository.py` – Dagster job, schedule, and sensor definitions.
- `dagster_home/` – local Dagster instance config (SQLite-backed, created by setup script).
- `streamlit_app/` – lightweight dashboard that reads from DuckDB.

---

## 🧠 Key Engineering Stories (What Recruiters Look For)

✅ **Idempotency:** Running the ingestion twice should not create duplicates.

✅ **Incremental loads:** The pipeline only fetches data newer than the latest record.

✅ **Schema evolution:** New fields from the ENTSO‑E API are automatically accepted by dlt.

✅ **Config-driven behavior:** The pipeline only fetches data for countries configured in Postgres.

✅ **Observability:** Dagster gives you lineage, run history, and failure visibility.

✅ **Automated scheduling:** Daily runs at 06:00 UTC (when ENTSO-E publishes day-ahead prices).

✅ **Sensor-driven triggering:** Automatic reruns when new data arrives in DuckDB.

✅ **Carbon accounting:** Computes electricity grid carbon intensity based on real generation mix (g CO₂/kWh).

✅ **CI/CD pipeline:** GitHub Actions validates dbt models, runs tests, and lints code on every push.

---

## 📊 New Features (v2)

### Carbon Intensity Computation

The **gold-layer model** `carbon_intensity.sql` computes real-time grid carbon intensity:

- Ingests generation **by fuel type** (Coal, Gas, Oil, Nuclear, Wind, Solar, Hydro)
- Applies emission factors (IPCC standard values)
- Outputs: Carbon intensity (g CO₂/kWh) + fuel mix breakdown per country/timestamp
- Useful for: dashboards, alerts, investment decisions

### Dagster Automation

- **Daily schedule:** `daily_etl_schedule` runs at 06:00 UTC (aligns with ENTSO-E day-ahead publication)
- **Data sensor:** `duckdb_new_data_sensor` triggers ETL when new data lands in DuckDB
- Both defined in `dagster_repository.py`

### GitHub Actions CI

The `.github/workflows/ci.yml` workflow runs on every push:

- Validates dbt syntax + runs data quality tests
- Lints Python code (ruff)
- Validates Dagster repository
- Runs pytest (if tests exist)
- Uploads coverage reports to Codecov

---

## 🔧 Helpful Commands

### Docker

| Purpose | Command |
|--------|--------|
| Start services | `docker compose up -d` |
| Stop services | `docker compose down` |
| Re-run ingestion | `python -m ingestion.run_pipeline` |
| Run dbt models | `cd dbt && (export DBT_PROFILES_DIR=$(pwd) && dbt run)` |
| Run dbt tests | `cd dbt && (export DBT_PROFILES_DIR=$(pwd) && dbt test)` |
| Run dashboard | `streamlit run streamlit_app/app.py` |

### Local (no Docker)

| Purpose | Command (Windows) | Command (macOS/Linux) |
|--------|-------------------|----------------------|
| First-time setup | `.\scripts\setup_local.ps1` | `bash scripts/setup_local.sh` |
| Start all services | `.\scripts\run_local.ps1` | `bash scripts/run_local.sh` |
| Stop all services | `.\scripts\run_local.ps1 -StopAll` | `bash scripts/run_local.sh stop` |
| One-shot pipeline run | `.\scripts\run_pipeline_local.ps1` | `bash scripts/run_pipeline_local.sh` |

---

## 📌 Notes

- If you don’t have an ENTSO‑E API key yet, the pipeline can still run in “dry mode” by setting `ENTSOE_API_KEY=__DUMMY__` in `.env` (it will load a small sample dataset).
- All persistence is local: DuckDB is stored at `duckdb/warehouse.duckdb`.

---

## 🧩 Next Enhancements (Optional)

- ✅ **Carbon intensity computation** (DONE)
- ✅ **Dagster schedule + sensor** (DONE)
- ✅ **GitHub Actions CI** (DONE)
- ✅ **Docker-free local development** (DONE)
- Add Slack alerting when carbon intensity crosses thresholds
- Add a feature store (cache daily aggregates for faster serving)
- Implement a more sophisticated carbon accounting model (account for transmission losses, demand patterns)
- Build an API layer (FastAPI) for real-time carbon intensity queries

---

Happy building! 🎉
