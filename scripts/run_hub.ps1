# Run OneBridge Hub with LAN Binding and Firewall Guidance

$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "    ONEBRIDGE HUB - LAN RUNTIME LAUNCHER  " -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

# 1. Check if port 8000 is already occupied by a stale process
try {
    $existingConn = Get-NetTCPConnection -LocalPort 8000 -ErrorAction SilentlyContinue
    if ($existingConn) {
        $busyPid = ($existingConn | Select-Object -First 1).OwningProcess
        if ($busyPid -and $busyPid -ne $PID) {
            Write-Host "[INFO] Port 8000 is occupied by PID $busyPid. Terminating stale process..." -ForegroundColor Yellow
            Stop-Process -Id $busyPid -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        }
    }
} catch {}

# 2. Discover active physical LAN IPv4 addresses
$lanIps = @()
try {
    $dnsIps = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
        Where-Object {
            $_.AddressFamily -eq 'InterNetwork' -and
            $_.IPAddressToString -notlike '127.*' -and
            $_.IPAddressToString -notlike '169.254.*' -and
            $_.IPAddressToString -notlike '192.168.236.*' -and
            $_.IPAddressToString -notlike '192.168.245.*'
        } | ForEach-Object { $_.IPAddressToString }
    if ($dnsIps) { $lanIps += $dnsIps }
} catch {}

try {
    $netIps = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.InterfaceAlias -notmatch "Loopback|vEthernet|WSL|Tailscale|Virtual|VMware" -and
            $_.IPAddress -notlike "127.*" -and
            $_.IPAddress -notlike "169.254.*" -and
            $_.IPAddress -notlike "192.168.236.*" -and
            $_.IPAddress -notlike "192.168.245.*"
        } | Select-Object -ExpandProperty IPAddress
    if ($netIps) { $lanIps += $netIps }
} catch {}

$lanIps = $lanIps | Select-Object -Unique
$primaryIp = if ($lanIps) { $lanIps[0] } else { "127.0.0.1" }

Write-Host ""
Write-Host "Active LAN IP Address(es) detected:" -ForegroundColor Green
foreach ($ip in $lanIps) {
    Write-Host "  -> http://$($ip):8000" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Configure your Phone & PC OneBridge apps with:" -ForegroundColor White
Write-Host "  Hub URL: http://$($primaryIp):8000" -ForegroundColor Cyan -NoNewline
Write-Host " (primary Wi-Fi address)" -ForegroundColor Gray

Write-Host ""
Write-Host "--------------------------------------------------------" -ForegroundColor DarkGray
Write-Host "Windows Firewall Rule (Run once in Admin PowerShell):" -ForegroundColor Magenta
Write-Host '  New-NetFirewallRule -DisplayName "OneBridge Hub" -Direction Inbound -LocalPort 8000 -Protocol TCP -Action Allow -Profile Private' -ForegroundColor White
Write-Host "--------------------------------------------------------" -ForegroundColor DarkGray
Write-Host ""

# 3. Prefer Python 3.12/3.11 venv for local Whisper compatibility
$repoRoot = Split-Path -Parent $PSScriptRoot
$candidateVenvs = @(
    (Join-Path $repoRoot ".venv312\Scripts\python.exe"),
    (Join-Path $repoRoot ".venv311\Scripts\python.exe"),
    (Join-Path $repoRoot ".venv\Scripts\python.exe")
)

$pythonCommand = $null
foreach ($candidate in $candidateVenvs) {
    if (Test-Path $candidate) {
        $pythonCommand = $candidate
        break
    }
}
if (-not $pythonCommand) { $pythonCommand = "python" }

$pyVersion = & $pythonCommand -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}')"
Write-Host "Using Python: $pythonCommand" -ForegroundColor Green
Write-Host "Python version: $pyVersion" -ForegroundColor Green

# 4. STT dependency preflight
& $pythonCommand -c "import importlib.util; import sys; fw=importlib.util.find_spec('faster_whisper'); gem=importlib.util.find_spec('google'); print('faster_whisper=', bool(fw))"
$hasFasterWhisper = $LASTEXITCODE -eq 0

try {
    $sttCheck = & $pythonCommand -c @"
import importlib.util
print('faster_whisper', bool(importlib.util.find_spec('faster_whisper')))
print('ctranslate2', bool(importlib.util.find_spec('ctranslate2')))
"@
    Write-Host ($sttCheck -join "`n") -ForegroundColor DarkCyan
    if (($sttCheck -join "`n") -notmatch "faster_whisper True") {
        Write-Host "[WARN] faster-whisper not available in this Python env." -ForegroundColor Yellow
        Write-Host "       Voice needs either:" -ForegroundColor Yellow
        Write-Host "       1) Python 3.11/3.12 venv + pip install faster-whisper silero-vad" -ForegroundColor Yellow
        Write-Host "       2) ONEBRIDGE_GEMINI_API_KEY for Gemini STT fallback" -ForegroundColor Yellow
    }
} catch {
    Write-Host "[WARN] Could not preflight STT packages." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Starting Uvicorn Hub on 0.0.0.0:8000..." -ForegroundColor Green
Set-Location $repoRoot
& $pythonCommand -m uvicorn hub.main:app --host 0.0.0.0 --port 8000 --reload