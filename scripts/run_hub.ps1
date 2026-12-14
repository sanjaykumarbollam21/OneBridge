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

# 2. Discover active physical LAN IPv4 addresses (prioritizing Wi-Fi/Ethernet over VMware/Virtual)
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
    if ($dnsIps) {
        $lanIps += $dnsIps
    }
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
    if ($netIps) {
        $lanIps += $netIps
    }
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
Write-Host "To remove rule later after testing:" -ForegroundColor DarkGray
Write-Host '  Remove-NetFirewallRule -DisplayName "OneBridge Hub"' -ForegroundColor DarkGray
Write-Host "--------------------------------------------------------" -ForegroundColor DarkGray
Write-Host ""
Write-Host "Starting Uvicorn Hub on 0.0.0.0:8000..." -ForegroundColor Green

$repoRoot = Split-Path -Parent $PSScriptRoot
$venvPython = Join-Path $repoRoot ".venv\Scripts\python.exe"
$pythonCommand = if (Test-Path $venvPython) { $venvPython } else { "python" }

Set-Location $repoRoot
& $pythonCommand -m uvicorn hub.main:app --host 0.0.0.0 --port 8000 --reload
