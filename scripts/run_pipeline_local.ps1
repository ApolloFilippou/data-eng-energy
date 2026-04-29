<#
.SYNOPSIS
    Run the EuroGrid-Sync pipeline once (ingestion + dbt) without Dagster.

.DESCRIPTION
    Manually triggers a single pipeline run: dlt ingestion followed by dbt
    transformations. Useful for testing or one-off runs without needing
    Dagster webserver/daemon running.

.EXAMPLE
    .\scripts\run_pipeline_local.ps1
#>

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

# ── Environment ──────────────────────────────────────────────────────────────
$VenvPath = Join-Path $RepoRoot ".venv"
if (-not (Test-Path $VenvPath)) {
    Write-Host "Virtual environment not found. Run .\scripts\setup_local.ps1 first." -ForegroundColor Red
    exit 1
}

$ActivateScript = Join-Path $VenvPath "Scripts\Activate.ps1"
& $ActivateScript

# Load .env if present (before explicit overrides so script values win)
$EnvFile = Join-Path $RepoRoot ".env"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        if ($_ -match '^\s*([^#][^=]+)=(.*)$') {
            [Environment]::SetEnvironmentVariable($Matches[1].Trim(), $Matches[2].Trim(), "Process")
        }
    }
}

# Explicit overrides (take precedence over .env)
$env:PYTHONPATH = $RepoRoot
$env:DBT_PROFILES_DIR = Join-Path $RepoRoot "dbt"

Write-Host "=== EuroGrid-Sync: Manual Pipeline Run ===" -ForegroundColor Cyan

# ── Step 1: dlt ingestion ────────────────────────────────────────────────────
Write-Host ""
Write-Host "[1/2] Running dlt ingestion pipeline..." -ForegroundColor Yellow
Set-Location $RepoRoot
python -m ingestion.run_pipeline
Write-Host "[1/2] Ingestion complete." -ForegroundColor Green

# ── Step 2: dbt transformations ──────────────────────────────────────────────
Write-Host ""
Write-Host "[2/2] Running dbt transformations..." -ForegroundColor Yellow
Set-Location (Join-Path $RepoRoot "dbt")
dbt clean
dbt deps
dbt run
dbt test
Set-Location $RepoRoot
Write-Host "[2/2] dbt transformations complete." -ForegroundColor Green

Write-Host ""
Write-Host "Pipeline run finished successfully!" -ForegroundColor Cyan
Write-Host "  DuckDB warehouse: duckdb\warehouse.duckdb"
Write-Host "  View results:     streamlit run streamlit_app\app.py"
Write-Host ""
