$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$PytestExe = Join-Path $RepoRoot ".venv\Scripts\pytest.exe"
$ChromaExe = Join-Path $RepoRoot ".venv\Scripts\chroma.exe"
$PersistDir = Join-Path $RepoRoot "data\chroma"
$BackendDir = Join-Path $RepoRoot "backend"

$env:ANONYMIZED_TELEMETRY = "FALSE"
$chromaStartedByScript = $false
$chromaProc = $null

function Test-ChromaAlive {
    try {
        $resp = Invoke-WebRequest -Uri "http://127.0.0.1:8001/api/v2/heartbeat" -UseBasicParsing -TimeoutSec 2
        return ($resp.StatusCode -eq 200)
    } catch {
        try {
            $resp1 = Invoke-WebRequest -Uri "http://127.0.0.1:8001/api/v1/heartbeat" -UseBasicParsing -TimeoutSec 2
            return ($resp1.StatusCode -eq 200)
        } catch {
            return $false
        }
    }
}

if (-not (Test-ChromaAlive)) {
    New-Item -ItemType Directory -Force -Path $PersistDir | Out-Null
    Write-Host "Starting local ChromaDB HTTP server for test run..."
    $chromaProc = Start-Process -FilePath $ChromaExe -ArgumentList "run","--path",$PersistDir,"--host","127.0.0.1","--port","8001" -PassThru -WindowStyle Hidden
    $chromaStartedByScript = $true
    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-ChromaAlive) { $ready = $true; break }
    }
    if (-not $ready) {
        if ($chromaProc -and -not $chromaProc.HasExited) { Stop-Process -Id $chromaProc.Id -Force }
        Write-Error "ChromaDB failed to become ready on 127.0.0.1:8001"
        exit 1
    }
}

Push-Location $BackendDir
$exitCode = 1
try {
    & $PytestExe -v @args
    $exitCode = $LASTEXITCODE
} finally {
    Pop-Location
    if ($chromaStartedByScript -and $chromaProc) {
        try {
            if (-not $chromaProc.HasExited) {
                & taskkill /PID $chromaProc.Id /T /F 2>$null | Out-Null
            }
        } catch {
            # Ignore cleanup errors if process already terminated
        }
    }
}
exit $exitCode
