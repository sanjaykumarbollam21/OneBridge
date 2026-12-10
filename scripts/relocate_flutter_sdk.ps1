<#
.SYNOPSIS
Relocates the Flutter SDK outside OneDrive (default: C:\src\flutter) and updates
PUB_CACHE, GRADLE_USER_HOME, User PATH, and onebridge_mobile\android\local.properties.
#>
param(
    [string]$SourceSdk = "$env:USERPROFILE\OneDrive\Desktop\flutter",
    [string]$TargetSdk = "C:\src\flutter",
    [string]$PubCacheDir = "C:\src\.pub-cache",
    [string]$GradleHomeDir = "C:\src\.gradle",
    [switch]$RemoveSourceAfterVerify
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if (-not (Test-Path $TargetSdk)) {
    if (-not (Test-Path $SourceSdk)) {
        throw "Source Flutter SDK not found at '$SourceSdk'. Install Flutter directly into '$TargetSdk' and re-run."
    }
    New-Item -ItemType Directory -Path (Split-Path $TargetSdk -Parent) -Force | Out-Null
    Write-Host "[OneBridge] Copying Flutter SDK from '$SourceSdk' to '$TargetSdk' (stripping OneDrive reparse attributes)..." -ForegroundColor Cyan
    & robocopy $SourceSdk $TargetSdk /E /COPY:DAT /R:2 /W:1 /NFL /NDL /NP | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "robocopy failed with exit code $LASTEXITCODE"
    }
    # Clear ReadOnly attributes copied from OneDrive and remove stale Gradle build cache inside SDK
    cmd /c "attrib -R `"$TargetSdk\*`" /S /D" | Out-Null
    foreach ($stale in @(
        (Join-Path $TargetSdk "packages\flutter_tools\gradle\build"),
        (Join-Path $TargetSdk "packages\flutter_tools\gradle\.kotlin")
    )) {
        if (Test-Path $stale) {
            cmd /c "rmdir /s /q `"$stale`"" | Out-Null
        }
    }
}

$FlutterBat = Join-Path $TargetSdk "bin\flutter.bat"
if (-not (Test-Path $FlutterBat)) {
    throw "Expected '$FlutterBat' after relocation."
}

New-Item -ItemType Directory -Path $PubCacheDir -Force | Out-Null
New-Item -ItemType Directory -Path $GradleHomeDir -Force | Out-Null

# Persist User environment variables outside OneDrive
[Environment]::SetEnvironmentVariable("PUB_CACHE", $PubCacheDir, "User")
[Environment]::SetEnvironmentVariable("GRADLE_USER_HOME", $GradleHomeDir, "User")
$env:PUB_CACHE = $PubCacheDir
$env:GRADLE_USER_HOME = $GradleHomeDir

$studioJbr = "C:\Program Files\Android\Android Studio\jbr"
if ((-not $env:JAVA_HOME -or -not (Test-Path $env:JAVA_HOME)) -and (Test-Path (Join-Path $studioJbr "bin\java.exe"))) {
    [Environment]::SetEnvironmentVariable("JAVA_HOME", $studioJbr, "User")
    $env:JAVA_HOME = $studioJbr
}

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$pathParts = ($userPath -split ';') | Where-Object {
    $_ -and ($_ -notmatch [regex]::Escape("OneDrive\Desktop\flutter"))
}
$targetBin = Join-Path $TargetSdk "bin"
if ($pathParts -notcontains $targetBin) {
    $pathParts = @($targetBin) + $pathParts
}
[Environment]::SetEnvironmentVariable("Path", ($pathParts -join ';'), "User")
$env:Path = "$targetBin;$env:Path"

# Clear any OneDrive-locked Mobile build directory and update local.properties
$mobileBuildDir = Join-Path $RepoRoot "onebridge_mobile\build"
if (Test-Path $mobileBuildDir) {
    cmd /c "rmdir /s /q `"$mobileBuildDir`"" | Out-Null
}

$localPropsPath = Join-Path $RepoRoot "onebridge_mobile\android\local.properties"
$escapedSdk = $TargetSdk -replace '\\', '\\'
$existingProps = @()
if (Test-Path $localPropsPath) {
    $existingProps = Get-Content $localPropsPath | Where-Object { $_ -notmatch '^\s*flutter\.sdk=' }
}
@("flutter.sdk=$escapedSdk") + $existingProps | Set-Content -Path $localPropsPath -Encoding Ascii

Write-Host "[OneBridge] Configured flutter.sdk=$TargetSdk" -ForegroundColor Green
Write-Host "[OneBridge] Set PUB_CACHE=$PubCacheDir and GRADLE_USER_HOME=$GradleHomeDir" -ForegroundColor Green

Push-Location (Join-Path $RepoRoot "onebridge_mobile")
try {
    & $FlutterBat config --no-analytics
    & $FlutterBat pub get
    & $FlutterBat --version
} finally {
    Pop-Location
}

if ($RemoveSourceAfterVerify -and (Test-Path $SourceSdk) -and ($SourceSdk -ne $TargetSdk)) {
    Write-Host "[OneBridge] Removing old OneDrive SDK folder '$SourceSdk'..." -ForegroundColor Yellow
    cmd /c "rmdir /s /q `"$SourceSdk`"" | Out-Null
}
