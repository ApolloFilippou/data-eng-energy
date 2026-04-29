<#
.SYNOPSIS
    Set up the local development environment for EuroGrid-Sync (no Docker required).

.DESCRIPTION
    Creates a Python virtual environment, installs all dependencies, and prepares
    the local Dagster home directory. Run this once after cloning the repo.

.EXAMPLE
    .\scripts\setup_local.ps1
#>

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

Write-Host "=== EuroGrid-Sync: Local Setup ===" -ForegroundColor Cyan

# 1. Create virtual environment
$VenvPath = Join-Path $RepoRoot ".venv"
if (-not (Test-Path $VenvPath)) {
    Write-Host "[1/4] Creating Python virtual environment..." -ForegroundColor Yellow
    python -m venv $VenvPath
} else {
    Write-Host "[1/4] Virtual environment already exists, skipping." -ForegroundColor Green
}

# 2. Activate venv and install dependencies
Write-Host "[2/4] Installing dependencies..." -ForegroundColor Yellow
$ActivateScript = Join-Path $VenvPath "Scripts\Activate.ps1"
& $ActivateScript

pip install --upgrade pip | Out-Null
pip install -r (Join-Path $RepoRoot "requirements.txt")

# 3. Prepare local Dagster home
$DagsterHome = Join-Path $RepoRoot "dagster_home"
if (-not (Test-Path $DagsterHome)) {
    Write-Host "[3/4] Creating dagster_home directory..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Path $DagsterHome -Force | Out-Null
}
# Ensure the storage subdirectory exists (Dagster writes run logs here)
$StorageDir = Join-Path $DagsterHome "storage"
if (-not (Test-Path $StorageDir)) {
    New-Item -ItemType Directory -Path $StorageDir -Force | Out-Null
}
Write-Host "[3/4] Dagster home ready at $DagsterHome" -ForegroundColor Green

# 4. Create .env from .env.example if it doesn't exist
$EnvFile = Join-Path $RepoRoot ".env"
$EnvExample = Join-Path $RepoRoot ".env.example"
if (-not (Test-Path $EnvFile)) {
    if (Test-Path $EnvExample) {
        Write-Host "[4/4] Creating .env from .env.example..." -ForegroundColor Yellow
        Copy-Item $EnvExample $EnvFile
        Write-Host "      Edit .env and set ENTSOE_API_KEY (or use __DUMMY__ for sample data)." -ForegroundColor Yellow
    } else {
        Write-Host "[4/4] No .env.example found, skipping .env creation." -ForegroundColor Yellow
    }
} else {
    Write-Host "[4/4] .env already exists, skipping." -ForegroundColor Green
}

Write-Host ""
Write-Host "Setup complete! Next steps:" -ForegroundColor Cyan
Write-Host "  1. Edit .env and set ENTSOE_API_KEY (or use __DUMMY__ for sample mode)"
Write-Host "  2. Run the full stack:  .\scripts\run_local.ps1"
Write-Host "  3. Or run a one-shot pipeline:  .\scripts\run_pipeline_local.ps1"
Write-Host ""
