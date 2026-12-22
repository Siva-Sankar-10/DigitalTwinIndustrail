$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 8765

function Test-PrivateIPv4([string]$address) {
    return $address -match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)'
}

$networkCandidates = foreach ($network in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
    if ($network.OperationalStatus -ne 'Up' -or $network.NetworkInterfaceType -eq 'Loopback') {
        continue
    }
    $properties = $network.GetIPProperties()
    $hasDefaultGateway = @($properties.GatewayAddresses | Where-Object {
        $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
        $_.Address.ToString() -ne '0.0.0.0'
    }).Count -gt 0
    if (-not $hasDefaultGateway) { continue }

    foreach ($unicast in $properties.UnicastAddresses) {
        $candidate = $unicast.Address.ToString()
        if (Test-PrivateIPv4 $candidate) {
            $priority = if ($network.NetworkInterfaceType -eq 'Wireless80211') { 0 } else { 1 }
            [PSCustomObject]@{ Address = $candidate; PrefixLength = $unicast.PrefixLength; Priority = $priority }
        }
    }
}
$labNetwork = $networkCandidates |
    Sort-Object Priority |
    Select-Object -First 1

$labAddress = $labNetwork.Address
$managementCidr = "$labAddress/$($labNetwork.PrefixLength)"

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

$pythonPath = Join-Path $projectRoot '.venv\Scripts\python.exe'
$uvCommand = Get-Command uv -ErrorAction SilentlyContinue
$systemPython = Get-Command python -ErrorAction SilentlyContinue

Push-Location $projectRoot
try {
    if (-not (Test-Path -LiteralPath $pythonPath)) {
        if ($uvCommand) {
            & $uvCommand.Source --cache-dir (Join-Path $projectRoot '.uv-cache') venv .venv --python 3.12
        } elseif ($systemPython) {
            & $systemPython.Source -m venv .venv
        } else {
            throw 'Python 3.12 or uv is required for the first start.'
        }
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the backend virtual environment.' }
    }

    & $pythonPath -c 'import uvicorn, pydantic_settings' 2>$null
    if ($LASTEXITCODE -ne 0) {
        if ($uvCommand) {
            & $uvCommand.Source --cache-dir (Join-Path $projectRoot '.uv-cache') pip install --python $pythonPath -r requirements.txt
        } else {
            & $pythonPath -m pip install -r requirements.txt
        }
        if ($LASTEXITCODE -ne 0) { throw 'Backend dependency setup failed. Check internet access or the package cache, then run this launcher again.' }
    }
} finally {
    Pop-Location
}

$logsPath = Join-Path $projectRoot 'logs'
New-Item -ItemType Directory -Path $logsPath -Force | Out-Null
$stdoutPath = Join-Path $logsPath 'phone-backend.log'
$stderrPath = Join-Path $logsPath 'phone-backend-error.log'
$previousManagementCidrs = $env:TWINGUARD_MANAGEMENT_CIDRS
$env:TWINGUARD_MANAGEMENT_CIDRS = $managementCidr
try {
    $process = Start-Process -FilePath $pythonPath `
        -ArgumentList @('-m', 'uvicorn', 'app.main:app', '--host', $labAddress, '--port', "$port") `
        -WorkingDirectory $projectRoot `
        -WindowStyle Hidden `
        -RedirectStandardOutput $stdoutPath `
        -RedirectStandardError $stderrPath `
        -PassThru
} finally {
    $env:TWINGUARD_MANAGEMENT_CIDRS = $previousManagementCidrs
}

for ($attempt = 0; $attempt -lt 30; $attempt++) {
    Start-Sleep -Seconds 1
    try {
        Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2 | Out-Null
        $apiInfo = Join-Path $logsPath 'phone-connection.txt'
        Set-Content -Path $apiInfo -Value "TwinGuard phone backend: $phoneApiUrl`r`nPhone and host must use the same private Wi-Fi network."
        Write-Host "TwinGuard backend started for your phone: $phoneApiUrl"
        Write-Host 'Enter the base address (without /api/v1) in More > Settings > Backend connection.'
        exit 0
    } catch {
        if ($process.HasExited) { break }
    }
}

$tail = if (Test-Path $stderrPath) { Get-Content $stderrPath -Tail 12 } else { @() }
throw "TwinGuard backend did not become ready. Check $stderrPath. $($tail -join ' ')"
