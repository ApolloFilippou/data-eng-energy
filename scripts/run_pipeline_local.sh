#!/usr/bin/env bash
#
# Run the EuroGrid-Sync pipeline once (ingestion + dbt) without Dagster.
# Manually triggers a single pipeline run: dlt ingestion followed by dbt
# transformations. Useful for testing or one-off runs.
#
# Usage:
#   bash scripts/run_pipeline_local.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ── Environment ──────────────────────────────────────────────────────────────
VENV_PATH="$REPO_ROOT/.venv"
if [ ! -d "$VENV_PATH" ]; then
    echo "Virtual environment not found. Run: bash scripts/setup_local.sh"
    exit 1
fi

# shellcheck disable=SC1091
source "$VENV_PATH/bin/activate"

# Load .env if present (before explicit overrides so script values win)
if [ -f "$REPO_ROOT/.env" ]; then
    set -a
    # shellcheck disable=SC1091
    source "$REPO_ROOT/.env"
    set +a
fi

# Explicit overrides (take precedence over .env)
export PYTHONPATH="$REPO_ROOT"
export DBT_PROFILES_DIR="$REPO_ROOT/dbt"

echo "=== EuroGrid-Sync: Manual Pipeline Run ==="

# ── Step 1: dlt ingestion ────────────────────────────────────────────────────
echo ""
echo "[1/2] Running dlt ingestion pipeline..."
cd "$REPO_ROOT"
python -m ingestion.run_pipeline
echo "[1/2] Ingestion complete."

# ── Step 2: dbt transformations ──────────────────────────────────────────────
echo ""
echo "[2/2] Running dbt transformations..."
cd "$REPO_ROOT/dbt"
dbt clean
dbt deps
dbt run
dbt test
cd "$REPO_ROOT"
echo "[2/2] dbt transformations complete."

echo ""
echo "Pipeline run finished successfully!"
echo "  DuckDB warehouse: duckdb/warehouse.duckdb"
echo "  View results:     streamlit run streamlit_app/app.py"
echo ""
