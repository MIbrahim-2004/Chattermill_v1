$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$UvicornExe = Join-Path $RepoRoot ".venv\Scripts\uvicorn.exe"
$BackendDir = Join-Path $RepoRoot "backend"

if (-not (Test-Path $UvicornExe)) {
    Write-Error "uvicorn.exe not found in .venv."
    exit 1
}

Push-Location $BackendDir
try {
    Write-Host "Starting FastAPI server on http://127.0.0.1:8000..."
    & $UvicornExe app.main:app --host 127.0.0.1 --port 8000 --reload
} finally {
    Pop-Location
}
