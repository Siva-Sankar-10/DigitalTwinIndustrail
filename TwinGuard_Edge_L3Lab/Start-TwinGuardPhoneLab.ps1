$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 8765

function Test-PrivateIPv4([string]$address) {
    return $address -match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)'
}

$defaultRoute = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' |
    Sort-Object RouteMetric, InterfaceMetric |
    Select-Object -First 1
$labAddress = Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $defaultRoute.InterfaceIndex |
    Where-Object { $_.IPAddress -ne '127.0.0.1' -and $_.AddressState -eq 'Preferred' } |
    Select-Object -First 1 -ExpandProperty IPAddress

if (-not $labAddress -or -not (Test-PrivateIPv4 $labAddress)) {
    throw 'No private IPv4 address was found on the default network route. Connect the host to the lab Wi-Fi and try again.'
}

$phoneApiUrl = 'http://{0}:{1}/api/v1' -f $labAddress, $port
$healthUrl = "$phoneApiUrl/auth/status"
try {
    Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2 | Out-Null
    Write-Host "TwinGuard backend is already reachable at $phoneApiUrl"
    exit 0
} catch {
    # Start the backend below when it is not already reachable on the LAN IP.
}

$pythonPath = @(
    (Join-Path $projectRoot '.venv\Scripts\python.exe'),
    (Join-Path $projectRoot 'venv\Scripts\python.exe'),
    (Join-Path $projectRoot 'backend\venv\Scripts\python.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

if (-not $pythonPath) {
    $pythonCommand = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pythonCommand) {
        throw 'Python was not found. Install Python 3.11 or newer, then install requirements.txt once.'
    }
    $pythonPath = $pythonCommand.Source
}

Push-Location $projectRoot
try {
    & $pythonPath -c 'import uvicorn, app.main' 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw 'Backend dependencies are missing. Run: python -m pip install -r requirements.txt'
    }
} finally {
    Pop-Location
}

$logsPath = Join-Path $projectRoot 'logs'
New-Item -ItemType Directory -Path $logsPath -Force | Out-Null
$stdoutPath = Join-Path $logsPath 'phone-backend.log'
$stderrPath = Join-Path $logsPath 'phone-backend-error.log'
$process = Start-Process -FilePath $pythonPath `
    -ArgumentList @('-m', 'uvicorn', 'app.main:app', '--host', $labAddress, '--port', "$port") `
    -WorkingDirectory $projectRoot `
    -WindowStyle Hidden `
    -RedirectStandardOutput $stdoutPath `
    -RedirectStandardError $stderrPath `
    -PassThru

for ($attempt = 0; $attempt -lt 30; $attempt++) {
    Start-Sleep -Seconds 1
    try {
        Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2 | Out-Null
        $apiInfo = Join-Path $logsPath 'phone-connection.txt'
        Set-Content -Path $apiInfo -Value "TwinGuard phone backend: $phoneApiUrl`r`nPhone and host must use the same private Wi-Fi network."
        Write-Host "TwinGuard backend started for your phone: $phoneApiUrl"
        Write-Host 'Enter the base address (without /api/v1) on the app sign-in page.'
        exit 0
    } catch {
        if ($process.HasExited) { break }
    }
}

$tail = if (Test-Path $stderrPath) { Get-Content $stderrPath -Tail 12 } else { @() }
throw "TwinGuard backend did not become ready. Check $stderrPath. $($tail -join ' ')"
