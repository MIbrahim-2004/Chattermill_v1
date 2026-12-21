$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ChromaExe = Join-Path $RepoRoot ".venv\Scripts\chroma.exe"
$PersistDir = Join-Path $RepoRoot "data\chroma"

if (-not (Test-Path $ChromaExe)) {
    Write-Error "chroma.exe not found in .venv. Install dependencies first."
    exit 1
}

$env:ANONYMIZED_TELEMETRY = "FALSE"
New-Item -ItemType Directory -Force -Path $PersistDir | Out-Null
Write-Host "Starting native ChromaDB HTTP server on 127.0.0.1:8001 (path: $PersistDir)..."
& $ChromaExe run --path $PersistDir --host 127.0.0.1 --port 8001
