<#
.SYNOPSIS
Single verification entry point for OneBridge (Hub Python, Flutter Mobile, Android JUnit, and Electron Desktop).
Fails immediately if the Flutter SDK, PUB_CACHE, or GRADLE_USER_HOME points inside OneDrive.
#>
param(
    [switch]$SkipAndroidGradle,
    [switch]$BuildApk
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Assert-ExitZero([string]$Label) {
    if ($LASTEXITCODE -ne 0) {
        throw "$Label failed with exit code $LASTEXITCODE"
    }
}

Write-Host "=== 1. Environment & OneDrive Guard ===" -ForegroundColor Cyan
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutterCmd) {
    throw "flutter CLI not found on PATH. Run .\scripts\relocate_flutter_sdk.ps1 first."
}
if ($flutterCmd.Source -match "OneDrive") {
    throw "Flutter CLI resolves inside OneDrive ($($flutterCmd.Source)). Move SDK to C:\src\flutter using .\scripts\relocate_flutter_sdk.ps1."
}

$localProps = Join-Path $RepoRoot "onebridge_mobile\android\local.properties"
if (Test-Path $localProps) {
    $sdkLine = (Get-Content $localProps | Where-Object { $_ -match '^\s*flutter\.sdk=' } | Select-Object -First 1)
    if ($sdkLine -and ($sdkLine -match "OneDrive")) {
        throw "onebridge_mobile\android\local.properties points inside OneDrive ($sdkLine). Run .\scripts\relocate_flutter_sdk.ps1."
    }
}

if ($env:PUB_CACHE -and ($env:PUB_CACHE -match "OneDrive")) {
    throw "PUB_CACHE points inside OneDrive ($($env:PUB_CACHE))."
}
if ($env:GRADLE_USER_HOME -and ($env:GRADLE_USER_HOME -match "OneDrive")) {
    throw "GRADLE_USER_HOME points inside OneDrive ($($env:GRADLE_USER_HOME))."
}

Write-Host "Flutter CLI: $($flutterCmd.Source)" -ForegroundColor Green

if (-not $env:JAVA_HOME -or -not (Test-Path $env:JAVA_HOME)) {
    $studioJbr = "C:\Program Files\Android\Android Studio\jbr"
    if (Test-Path (Join-Path $studioJbr "bin\java.exe")) {
        $env:JAVA_HOME = $studioJbr
        $env:Path = "$(Join-Path $studioJbr 'bin');$env:Path"
        Write-Host "JAVA_HOME defaulted to Android Studio JBR: $studioJbr" -ForegroundColor Green
    }
}

Write-Host "=== 2. Hub Python Lint & Tests ===" -ForegroundColor Cyan
$pythonExe = Join-Path $RepoRoot ".venv\Scripts\python.exe"
if (-not (Test-Path $pythonExe)) {
    $pythonExe = "python"
}

Push-Location $RepoRoot
try {
    & $pythonExe -m ruff check hub/ tests/ migrations/
    Assert-ExitZero "ruff check"

    & $pythonExe -m flake8 hub/ tests/ migrations/ --select=E9,F63,F7,F82 --exclude=.git,.venv,.venv-1,__pycache__,build,dist,node_modules --show-source --statistics
    Assert-ExitZero "flake8 critical check"

    & $pythonExe -m pytest tests/ -q
    Assert-ExitZero "pytest"
} finally {
    Pop-Location
}

Write-Host "=== 3. Flutter Analyze, Widget Tests & Android JUnit ===" -ForegroundColor Cyan
Push-Location (Join-Path $RepoRoot "onebridge_mobile")
try {
    & flutter analyze --no-pub
    Assert-ExitZero "flutter analyze"

    & flutter test --no-pub
    Assert-ExitZero "flutter test"

    if ($BuildApk) {
        & flutter build apk --debug
        Assert-ExitZero "flutter build apk --debug"
    }
} finally {
    Pop-Location
}

if (-not $SkipAndroidGradle) {
    $appResultsDir = Join-Path $RepoRoot "onebridge_mobile\build\app\test-results\testDebugUnitTest\binary"
    if (Test-Path $appResultsDir) {
        cmd /c "rmdir /s /q `"$appResultsDir`"" | Out-Null
    }
    Push-Location (Join-Path $RepoRoot "onebridge_mobile\android")
    try {
        & .\gradlew.bat :app:testDebugUnitTest --no-daemon
        Assert-ExitZero "Android JUnit :app:testDebugUnitTest"
    } finally {
        Pop-Location
    }
}

Write-Host "=== 4. Desktop JS Syntax & Unit Tests ===" -ForegroundColor Cyan
$jsFiles = Get-ChildItem -Path (Join-Path $RepoRoot "onebridge_desktop") -Filter "*.js" -Recurse |
    Where-Object { $_.FullName -notmatch '\\(node_modules|dist|build)\\' }
foreach ($file in $jsFiles) {
    & node --check $file.FullName
    Assert-ExitZero "node --check $($file.Name)"
}

Push-Location (Join-Path $RepoRoot "onebridge_desktop")
try {
    & npm test
    Assert-ExitZero "Desktop npm test"
} finally {
    Pop-Location
}

Write-Host "ALL VERIFICATION CHECKS PASSED!" -ForegroundColor Green
