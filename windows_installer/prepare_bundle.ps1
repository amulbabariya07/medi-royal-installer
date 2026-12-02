param(
    [string]$PythonExe = "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

$InstallerDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $InstallerDir
$DownloadsDir = Join-Path $InstallerDir "downloads"
$BundleDir = Join-Path $InstallerDir "bundle"
$OutputDir = Join-Path $InstallerDir "Output"
$DesktopBundleDir = Join-Path $BundleDir "desktop_app"
$InitDbSource = Join-Path $InstallerDir "initial_db"
$InitDbBundle = Join-Path $BundleDir "initial_db"
$DesktopSrcDir = Join-Path $RepoRoot "desktop_app"

Write-Host "=== Medi Royal ERP - Clean Fresh Installer Builder (~15 sec) ===" -ForegroundColor Cyan

foreach ($cleanPath in @(
    $BundleDir,
    $DownloadsDir,
    $OutputDir,
    (Join-Path $DesktopSrcDir "dist"),
    (Join-Path $DesktopSrcDir "build")
)) {
    if (Test-Path $cleanPath) {
        Write-Host "Cleaning old folder: $cleanPath" -ForegroundColor Yellow
        Remove-Item -Recurse -Force $cleanPath
    }
}
Get-ChildItem -Path $DesktopSrcDir -Filter "*.spec" -ErrorAction SilentlyContinue | Remove-Item -Force
New-Item -ItemType Directory -Force -Path $DownloadsDir, $BundleDir, $DesktopBundleDir, $InitDbBundle | Out-Null

# Locate or auto-install Python 3.12 on dev PC (used only to compile MediRoyalERP.exe)
$ResolvedPy = $null
foreach ($cand in @(
    $PythonExe,
    "C:\Program Files\Python312\python.exe",
    "C:\Python312\python.exe"
)) {
    if ($cand -and (Test-Path $cand)) { $ResolvedPy = $cand; break }
}
if (-not $ResolvedPy) {
    try {
        $ver = & py -3.12 -c "import sys; print(sys.executable)" 2>$null
        if ($ver -and (Test-Path $ver.Trim())) { $ResolvedPy = $ver.Trim() }
    } catch {}
}
if (-not $ResolvedPy) {
    $PySetup = Join-Path $DownloadsDir "python-3.12.8-amd64.exe"
    if (-not (Test-Path $PySetup)) {
        Write-Host "[1/3] Downloading Python 3.12.8 to build Desktop App..." -ForegroundColor Yellow
        Invoke-WebRequest -Uri "https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe" -OutFile $PySetup -UseBasicParsing
    }
    $p = Start-Process -FilePath $PySetup -ArgumentList "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0" -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "Python 3.12 install failed (exit $($p.ExitCode))." }
    $ResolvedPy = "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
}
$PythonExe = $ResolvedPy
Write-Host "[OK] Build Python: $PythonExe" -ForegroundColor Green

# Build MediRoyalERP.exe (~12 MB)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
Write-Host "[2/3] Building MediRoyalERP.exe Desktop App..." -ForegroundColor Yellow
& $PythonExe -m pip install --quiet --upgrade pywebview pyinstaller
Push-Location $DesktopSrcDir
try {
    & $PythonExe -m PyInstaller --noconfirm --onefile --windowed --name MediRoyalERP medi_royal_app.py
    if ($LASTEXITCODE -ne 0) { throw "PyInstaller build failed." }
    Copy-Item (Join-Path $DesktopSrcDir "dist\MediRoyalERP.exe") (Join-Path $DesktopBundleDir "MediRoyalERP.exe")
    Copy-Item (Join-Path $DesktopSrcDir "server_url.txt") (Join-Path $DesktopBundleDir "server_url.txt")
} finally {
    Pop-Location
}
Write-Host ("[OK] MediRoyalERP.exe built in {0:n1}s" -f $sw.Elapsed.TotalSeconds) -ForegroundColor Green

# Optional initial_db backup copy
Write-Host "[3/3] Checking optional initial_db backup..." -ForegroundColor Yellow
if (Test-Path $InitDbSource) {
    Copy-Item -Path (Join-Path $InitDbSource "*") -Destination $InitDbBundle -Recurse -Force
}

Write-Host ""
Write-Host ("=== Fast Bundle Ready in {0:n1}s! ===" -f $swTotal.Elapsed.TotalSeconds) -ForegroundColor Green
