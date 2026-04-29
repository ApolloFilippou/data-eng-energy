"""dlt pipeline for EuroGrid-Sync.

This pipeline ingests:
- Watchlist / configuration from Postgres
- Generation + day-ahead price time series from ENTSO-E

It writes the raw data into DuckDB for downstream dbt modeling.

To run:
    python -m ingestion.run_pipeline

If you do not have an ENTSO-E API key yet, set `ENTSOE_API_KEY=__DUMMY__` to run in sample mode.
"""

import json
import os
from datetime import datetime, timedelta, timezone
from pathlib import Path

import certifi
import duckdb
import pandas as pd
import psycopg2
import truststore
from dotenv import load_dotenv

import dlt
from dlt import resource, pipeline

try:
    from entsoe import EntsoePandasClient
except ImportError:  # pragma: no cover
    EntsoePandasClient = None


ENV_PATH = Path(__file__).resolve().parents[1] / ".env"


def _load_env() -> None:
    if ENV_PATH.exists():
        load_dotenv(dotenv_path=ENV_PATH)
    # Use the OS native certificate store for SSL verification (needed for
    # corporate proxies / Windows Store Python where certifi lacks the CA).
    truststore.inject_into_ssl()


def _postgres_conn_params() -> dict:
    return {
        "host": os.getenv("POSTGRES_HOST", "localhost"),
        "port": int(os.getenv("POSTGRES_PORT", "5432")),
        "user": os.getenv("POSTGRES_USER", "eurogrid"),
        "password": os.getenv("POSTGRES_PASSWORD", "eurogrid"),
        "dbname": os.getenv("POSTGRES_DB", "eurogrid"),
        "connect_timeout": 5,
    }


def _duckdb_path() -> str:
    return os.getenv("DUCKDB_PATH", "duckdb/warehouse.duckdb")


def _state_path() -> Path:
    return Path(__file__).resolve().parents[1] / "dlt_state.json"


def _read_state() -> dict:
    path = _state_path()
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text())
    except Exception:
        return {}


def _write_state(state: dict) -> None:
    _state_path().write_text(json.dumps(state, indent=2))


def _get_country_zone(country_code: str) -> str:
    """Maps ISO-2 countries to ENTSO-E bidding zones.

    This is a small, opinionated mapping that works for a handful of common zones.
    If you want more coverage, extend this mapping.
    """

    mapping = {
        "DE": "10Y1001A1001A83F",  # Germany
        "FR": "10YFR-RTE------C",  # France
        "ES": "10YES-REE------0",  # Spain
        # Add more here as needed.
    }
    return mapping.get(country_code.upper(), country_code)


@resource
def watchlist() -> dict:
    """Load the list of countries to track from Postgres."""

    try:
        conn = psycopg2.connect(**_postgres_conn_params())
        cur = conn.cursor()
        cur.execute(
            "SELECT country_code, country_name, min_carbon_intensity, max_carbon_intensity FROM watchlisted_countries"
        )
        rows = cur.fetchall()
        cur.close()
        conn.close()
    except Exception:
        # Fallback when Postgres is not available (e.g. Docker not running).
        rows = [
            ("DE", "Germany", 0, 250),
            ("FR", "France", 0, 150),
            ("ES", "Spain", 0, 150),
        ]

    for country_code, country_name, min_ci, max_ci in rows:
        yield {
            "country_code": country_code,
            "country_name": country_name,
            "min_carbon_intensity": min_ci,
            "max_carbon_intensity": max_ci,
            "bidding_zone": _get_country_zone(country_code),
        }


@resource
def entsoe_generation(watchlist: list[dict]) -> dict:
    """Fetch total generation for each watchlisted country."""

    api_key = os.getenv("ENTSOE_API_KEY", "__DUMMY__")
    if api_key in (None, "", "__DUMMY__") or EntsoePandasClient is None:
        # Sample mode: yield a tiny fixed dataset for local testing.
        now = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0)
        yield {
            "country_code": "DE",
            "timestamp": now.isoformat(),
            "generation_mw": 46000,
            "source": "sample",
        }
        return

    client = EntsoePandasClient(api_key=api_key)

    state = _read_state().get("entsoe_generation", {})
    now = datetime.now(timezone.utc)
    default_start = now - timedelta(days=1)

    for config in watchlist:
        zone = config["bidding_zone"]
        last = state.get(zone)
        start = datetime.fromisoformat(last) if last else default_start
        end = now

        # ENTSO-E restricts max one month per call; keep it small.
        start_ts = pd.Timestamp(start)
        end_ts = pd.Timestamp(end)
        try:
            df = client.query_generation(zone, start=start_ts, end=end_ts)
        except Exception:
            continue
        if df is None or df.empty:
            continue

        # Convert the pandas Series / DataFrame to iterable dicts.
        total_gen = df.sum(axis=1)  # Sum across fuel types for total generation
        for ts, value in total_gen.items():
            yield {
                "country_code": config["country_code"],
                "timestamp": ts.isoformat() if hasattr(ts, 'isoformat') else str(ts),
                "generation_mw": float(value),
                "bidding_zone": zone,
            }

        state[zone] = df.index.max()
        if isinstance(state[zone], tuple):
            state[zone] = state[zone][0]
        if hasattr(state[zone], 'isoformat'):
            state[zone] = state[zone].isoformat()

    full_state = _read_state()
    full_state["entsoe_generation"] = state
    _write_state(full_state)


@resource
def entsoe_generation_by_fuel(watchlist: list[dict]) -> dict:
    """Fetch generation by fuel type for carbon intensity calculation."""

    api_key = os.getenv("ENTSOE_API_KEY", "__DUMMY__")
    if api_key in (None, "", "__DUMMY__") or EntsoePandasClient is None:
        # Sample mode: yield generation mix.
        now = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0)
        for fuel_type in ["Coal", "Gas", "Wind", "Solar", "Nuclear", "Hydro"]:
            yield {
                "country_code": "DE",
                "timestamp": now.isoformat(),
                "fuel_type": fuel_type,
                "generation_mw": 5000 + hash(fuel_type) % 5000,
                "source": "sample",
            }
        return

    client = EntsoePandasClient(api_key=api_key)

    state = _read_state().get("entsoe_generation_by_fuel", {})
    now = datetime.now(timezone.utc)
    default_start = now - timedelta(days=1)

    for config in watchlist:
        zone = config["bidding_zone"]
        last = state.get(zone)
        start = datetime.fromisoformat(last) if last else default_start
        end = now

        # ENTSO-E restricts max one month per call; keep it small.
        start_ts = pd.Timestamp(start)
        end_ts = pd.Timestamp(end)
        try:
            df = client.query_generation(zone, start=start_ts, end=end_ts)
        except Exception:
            continue
        if df is None or df.empty:
            continue

        for col in df.columns:
            fuel_type = col[0] if isinstance(col, tuple) else col
            series = df[col]
            for ts, value in series.items():
                yield {
                    "country_code": config["country_code"],
                    "timestamp": ts.isoformat() if hasattr(ts, 'isoformat') else str(ts),
                    "fuel_type": str(fuel_type),
                    "generation_mw": float(value) if not pd.isna(value) else 0.0,
                    "bidding_zone": zone,
                }

        state[zone] = now.isoformat()

    full_state = _read_state()
    full_state["entsoe_generation_by_fuel"] = state
    _write_state(full_state)


@resource
def entsoe_prices(watchlist: list[dict]) -> dict:
    """Fetch day-ahead prices for each watchlisted country."""

    api_key = os.getenv("ENTSOE_API_KEY", "__DUMMY__")
    if api_key in (None, "", "__DUMMY__") or EntsoePandasClient is None:
        now = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0)
        yield {
            "country_code": "DE",
            "timestamp": now.isoformat(),
            "price_eur_mwh": 43.1,
            "source": "sample",
        }
        return

    client = EntsoePandasClient(api_key=api_key)

    state = _read_state().get("entsoe_prices", {})
    now = datetime.now(timezone.utc)
    default_start = now - timedelta(days=1)

    for config in watchlist:
        zone = config["bidding_zone"]
        last = state.get(zone)
        start = datetime.fromisoformat(last) if last else default_start
        end = now + timedelta(days=2)  # Day-ahead prices for next 2 days

        try:
            df = client.query_day_ahead_prices(zone, start=pd.Timestamp(start), end=pd.Timestamp(end))
        except Exception:
            continue
        if df is None or df.empty:
            continue

        for ts, value in df.items():
            if isinstance(ts, tuple):
                ts = ts[0]
            value = value.iloc[0] if hasattr(value, 'iloc') else value
            yield {
                "country_code": config["country_code"],
                "timestamp": ts.isoformat() if hasattr(ts, 'isoformat') else str(ts),
                "price_eur_mwh": float(value),
                "bidding_zone": zone,
            }

        state[zone] = df.index.max()
        if isinstance(state[zone], tuple):
            state[zone] = state[zone][0]
        if hasattr(state[zone], 'isoformat'):
            state[zone] = state[zone].isoformat()

    full_state = _read_state()
    full_state["entsoe_prices"] = state
    _write_state(full_state)


def run() -> None:
    """Run the full pipeline and write to DuckDB."""

    _load_env()
    duckdb_path = _duckdb_path()
    Path(duckdb_path).parent.mkdir(parents=True, exist_ok=True)

    # Set DuckDB credentials
    os.environ["DESTINATION__DUCKDB__CREDENTIALS"] = duckdb_path

    # Pull the watchlist first so the other resources can be driven from it.
    watchlist_data = list(watchlist())

    pl = pipeline(
        pipeline_name="eurogrid",
        destination="duckdb",
        dataset_name="raw",
        dev_mode=False,
    )

    # Clear tables to avoid duplicates on re-runs
    try:
        conn = duckdb.connect(duckdb_path)
        conn.execute("DELETE FROM raw.watchlist")
        conn.execute("DELETE FROM raw.entsoe_generation")
        conn.execute("DELETE FROM raw.entsoe_prices")
        conn.execute("DELETE FROM raw.entsoe_generation_by_fuel")
        conn.close()
    except Exception:
        pass

    pl.run(watchlist)
    pl.run(entsoe_generation(watchlist_data))
    pl.run(entsoe_generation_by_fuel(watchlist_data))
    pl.run(entsoe_prices(watchlist_data))


if __name__ == "__main__":
    run()
