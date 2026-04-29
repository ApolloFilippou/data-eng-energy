<#
.SYNOPSIS
    Start all EuroGrid-Sync services locally (no Docker required).

.DESCRIPTION
    Starts Dagster webserver, Dagster daemon, and optionally Streamlit as
    background jobs. Use -StopAll to tear down running services.

.EXAMPLE
    .\scripts\run_local.ps1            # Start all services
    .\scripts\run_local.ps1 -StopAll   # Stop all services
#>

param(
    [switch]$StopAll
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

# ── Stop mode ────────────────────────────────────────────────────────────────
if ($StopAll) {
    Write-Host "Stopping EuroGrid-Sync local services..." -ForegroundColor Yellow
    Get-Job -Name "dagster-webserver", "dagster-daemon", "streamlit" -ErrorAction SilentlyContinue |
        Stop-Job -PassThru | Remove-Job
    Write-Host "All services stopped." -ForegroundColor Green
    exit 0
}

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
$env:DAGSTER_HOME = Join-Path $RepoRoot "dagster_home"
$env:PYTHONPATH = $RepoRoot
$env:DBT_PROFILES_DIR = Join-Path $RepoRoot "dbt"

Write-Host "=== EuroGrid-Sync: Starting Local Services ===" -ForegroundColor Cyan
Write-Host "DAGSTER_HOME = $env:DAGSTER_HOME"
Write-Host "PYTHONPATH   = $env:PYTHONPATH"
Write-Host ""

# ── Start Dagster webserver ──────────────────────────────────────────────────
Write-Host "Starting Dagster webserver on http://localhost:3000 ..." -ForegroundColor Yellow
$webserverJob = Start-Job -Name "dagster-webserver" -ScriptBlock {
    param($root, $dagsterHome, $pythonPath, $dbtDir)
    Set-Location $root
    $env:DAGSTER_HOME = $dagsterHome
    $env:PYTHONPATH = $pythonPath
    $env:DBT_PROFILES_DIR = $dbtDir
    & "$root\.venv\Scripts\dagster-webserver.exe" -h 0.0.0.0 -p 3000 -w "$root\dagster\workspace.yaml"
} -ArgumentList $RepoRoot, $env:DAGSTER_HOME, $env:PYTHONPATH, $env:DBT_PROFILES_DIR

# ── Start Dagster daemon ─────────────────────────────────────────────────────
Write-Host "Starting Dagster daemon (schedules + sensors) ..." -ForegroundColor Yellow
$daemonJob = Start-Job -Name "dagster-daemon" -ScriptBlock {
    param($root, $dagsterHome, $pythonPath, $dbtDir)
    Set-Location $root
    $env:DAGSTER_HOME = $dagsterHome
    $env:PYTHONPATH = $pythonPath
    $env:DBT_PROFILES_DIR = $dbtDir
    & "$root\.venv\Scripts\dagster-daemon.exe" run
} -ArgumentList $RepoRoot, $env:DAGSTER_HOME, $env:PYTHONPATH, $env:DBT_PROFILES_DIR

# ── Start Streamlit ──────────────────────────────────────────────────────────
Write-Host "Starting Streamlit dashboard on http://localhost:8501 ..." -ForegroundColor Yellow
$streamlitJob = Start-Job -Name "streamlit" -ScriptBlock {
    param($root)
    Set-Location $root
    & "$root\.venv\Scripts\streamlit.exe" run "$root\streamlit_app\app.py" --server.headless true
} -ArgumentList $RepoRoot

Write-Host ""
Write-Host "All services started as background jobs." -ForegroundColor Green
Write-Host ""
Write-Host "  Dagster UI:   http://localhost:3000" -ForegroundColor Cyan
Write-Host "  Streamlit:    http://localhost:8501" -ForegroundColor Cyan
Write-Host ""
Write-Host "Useful commands:" -ForegroundColor Yellow
Write-Host "  Get-Job                              # List running jobs"
Write-Host "  Receive-Job -Name dagster-webserver   # View webserver logs"
Write-Host "  Receive-Job -Name dagster-daemon      # View daemon logs"
Write-Host "  Receive-Job -Name streamlit           # View Streamlit logs"
Write-Host "  .\scripts\run_local.ps1 -StopAll      # Stop all services"
Write-Host ""
