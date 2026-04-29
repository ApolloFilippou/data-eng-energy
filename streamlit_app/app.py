import os
from datetime import datetime

import duckdb
import pandas as pd
import streamlit as st
from dotenv import load_dotenv


@st.cache_data(ttl=60)
def load_data(duckdb_path: str) -> pd.DataFrame | None:
    con = duckdb.connect(duckdb_path, read_only=True)
    try:
        # Read the gold model produced by dbt
        df = con.execute("select * from raw.price_vs_generation").df()
    except duckdb.CatalogException:
        return None
    finally:
        con.close()
    return df


@st.cache_data(ttl=60)
def load_watchlist(duckdb_path: str) -> pd.DataFrame | None:
    con = duckdb.connect(duckdb_path, read_only=True)
    try:
        df = con.execute("select * from raw.watchlist").df()
    except duckdb.CatalogException:
        return None
    finally:
        con.close()
    return df


def main() -> None:
    load_dotenv()
    duckdb_path = os.getenv("DUCKDB_PATH", "duckdb/warehouse.duckdb")

    st.set_page_config(page_title="EuroGrid-Sync", layout="wide")
    st.title("EuroGrid‑Sync: European Grid Analytics")

    if not os.path.exists(duckdb_path):
        st.error(
            "DuckDB warehouse not found. Run the ingestion pipeline first:\n\n"
            "  `.\\scripts\\run_pipeline_local.ps1`  (Windows)\n\n"
            "  `bash scripts/run_pipeline_local.sh`  (macOS / Linux)"
        )
        return

    watchlist = load_watchlist(duckdb_path)
    if watchlist is None:
        st.warning(
            "Watchlist table not found. The ingestion pipeline has not run yet.\n\n"
            "Run `.\\scripts\\run_pipeline_local.ps1` (Windows) or "
            "`bash scripts/run_pipeline_local.sh` first."
        )
        return

    df = load_data(duckdb_path)
    if df is None:
        st.warning(
            "Gold-layer table `price_vs_generation` not found. "
            "dbt transformations have not run yet.\n\n"
            "Run `.\\scripts\\run_pipeline_local.ps1` (Windows) or "
            "`bash scripts/run_pipeline_local.sh` to ingest data and run dbt."
        )
        return

    st.sidebar.header("Watchlist")
    countries = watchlist["country_code"].sort_values().unique().tolist()
    selected = st.sidebar.multiselect("Countries", countries, default=countries)

    st.sidebar.header("Date range")
    if not df.empty:
        min_date = df["day"].dt.date.min()
        max_date = df["day"].dt.date.max()
    else:
        min_date, max_date = datetime.utcnow().date(), datetime.utcnow().date()

    date_range = st.sidebar.date_input("Date range", [min_date, max_date])

    if len(date_range) != 2:
        st.warning("Please select a start and end date.")
        return

    start_date, end_date = date_range

    filtered = df.query(
        "country_code in @selected and day.dt.date >= @start_date and day.dt.date <= @end_date"
    ).copy()

    if filtered.empty:
        st.info("No data available for the selected filters. Run ingestion and/or dbt again.")
        return

    st.metric("Countries in watchlist", len(countries))

    st.subheader("Latest aggregated metrics")
    latest = filtered.sort_values(["country_code", "day"]).groupby("country_code").tail(1)
    st.dataframe(latest["country_code avg_generation_mw avg_price_eur_mwh price_per_mw".split()].set_index("country_code"))

    st.subheader("Trends")
    st.line_chart(
        filtered.set_index("day")[ ["avg_generation_mw", "avg_price_eur_mwh"] ].groupby(level=0).mean()
    )

    st.subheader("Watchlist configuration")
    st.dataframe(watchlist.set_index("country_code"))


if __name__ == "__main__":
    main()
