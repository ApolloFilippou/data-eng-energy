#!/usr/bin/env bash
#
# Set up the local development environment for EuroGrid-Sync (no Docker required).
# Creates a Python virtual environment, installs all dependencies, and prepares
# the local Dagster home directory. Run this once after cloning the repo.
#
# Usage:
#   bash scripts/setup_local.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== EuroGrid-Sync: Local Setup ==="

# 1. Create virtual environment
VENV_PATH="$REPO_ROOT/.venv"
if [ ! -d "$VENV_PATH" ]; then
    echo "[1/4] Creating Python virtual environment..."
    python3 -m venv "$VENV_PATH"
else
    echo "[1/4] Virtual environment already exists, skipping."
fi

# 2. Activate venv and install dependencies
echo "[2/4] Installing dependencies..."
# shellcheck disable=SC1091
source "$VENV_PATH/bin/activate"

pip install --upgrade pip > /dev/null
pip install -r "$REPO_ROOT/requirements.txt"

# 3. Prepare local Dagster home
DAGSTER_HOME_DIR="$REPO_ROOT/dagster_home"
mkdir -p "$DAGSTER_HOME_DIR/storage"
echo "[3/4] Dagster home ready at $DAGSTER_HOME_DIR"

# 4. Create .env from .env.example if it doesn't exist
ENV_FILE="$REPO_ROOT/.env"
ENV_EXAMPLE="$REPO_ROOT/.env.example"
if [ ! -f "$ENV_FILE" ]; then
    if [ -f "$ENV_EXAMPLE" ]; then
        echo "[4/4] Creating .env from .env.example..."
        cp "$ENV_EXAMPLE" "$ENV_FILE"
        echo "      Edit .env and set ENTSOE_API_KEY (or use __DUMMY__ for sample data)."
    else
        echo "[4/4] No .env.example found, skipping .env creation."
    fi
else
    echo "[4/4] .env already exists, skipping."
fi

echo ""
echo "Setup complete! Next steps:"
echo "  1. Edit .env and set ENTSOE_API_KEY (or use __DUMMY__ for sample mode)"
echo "  2. Run the full stack:  bash scripts/run_local.sh"
echo "  3. Or run a one-shot pipeline:  bash scripts/run_pipeline_local.sh"
echo ""
