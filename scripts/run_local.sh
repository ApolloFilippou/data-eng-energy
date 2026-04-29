#!/usr/bin/env bash
#
# Start all EuroGrid-Sync services locally (no Docker required).
# Starts Dagster webserver, Dagster daemon, and Streamlit as background processes.
#
# Usage:
#   bash scripts/run_local.sh          # Start all services
#   bash scripts/run_local.sh stop     # Stop all services

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PID_DIR="$REPO_ROOT/.pids"

# ── Stop mode ────────────────────────────────────────────────────────────────
if [ "${1:-}" = "stop" ]; then
    echo "Stopping EuroGrid-Sync local services..."
    for pidfile in "$PID_DIR"/*.pid; do
        [ -f "$pidfile" ] || continue
        pid=$(cat "$pidfile")
        name=$(basename "$pidfile" .pid)
        if kill -0 "$pid" 2>/dev/null; then
            kill "$pid" && echo "  Stopped $name (PID $pid)"
        else
            echo "  $name (PID $pid) already stopped"
        fi
        rm -f "$pidfile"
    done
    echo "All services stopped."
    exit 0
fi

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
export DAGSTER_HOME="$REPO_ROOT/dagster_home"
export PYTHONPATH="$REPO_ROOT"
export DBT_PROFILES_DIR="$REPO_ROOT/dbt"

mkdir -p "$PID_DIR"

echo "=== EuroGrid-Sync: Starting Local Services ==="
echo "DAGSTER_HOME = $DAGSTER_HOME"
echo "PYTHONPATH   = $PYTHONPATH"
echo ""

# ── Start Dagster webserver ──────────────────────────────────────────────────
echo "Starting Dagster webserver on http://localhost:3000 ..."
dagster-webserver -h 0.0.0.0 -p 3000 -w "$REPO_ROOT/dagster/workspace.yaml" &
echo $! > "$PID_DIR/dagster-webserver.pid"

# ── Start Dagster daemon ─────────────────────────────────────────────────────
echo "Starting Dagster daemon (schedules + sensors) ..."
dagster-daemon run &
echo $! > "$PID_DIR/dagster-daemon.pid"

# ── Start Streamlit ──────────────────────────────────────────────────────────
echo "Starting Streamlit dashboard on http://localhost:8501 ..."
streamlit run "$REPO_ROOT/streamlit_app/app.py" --server.headless true &
echo $! > "$PID_DIR/streamlit.pid"

echo ""
echo "All services started."
echo ""
echo "  Dagster UI:   http://localhost:3000"
echo "  Streamlit:    http://localhost:8501"
echo ""
echo "To stop all services:  bash scripts/run_local.sh stop"
echo "To view logs:          tail -f dagster_home/logs/*"
echo ""
