$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$PythonExe = Join-Path $RepoRoot ".venv\Scripts\python.exe"
$MigrateScript = Join-Path $RepoRoot "backend\scripts\migrate.py"

if (-not (Test-Path $PythonExe)) {
    Write-Error ".venv Python interpreter not found."
    exit 1
}

Write-Host "Running idempotent Supabase PostgreSQL migrations..."
& $PythonExe $MigrateScript @args
exit $LASTEXITCODE
