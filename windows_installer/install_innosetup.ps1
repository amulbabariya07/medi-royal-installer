$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Url = "https://github.com/jrsoftware/issrc/releases/download/is-6_7_3/innosetup-6.7.3.exe"
try {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/jrsoftware/issrc/releases/latest" -UseBasicParsing
    $asset = $rel.assets | Where-Object { $_.name -match "^innosetup-6\..*\.exe$" -and $_.name -notmatch "arm64" } | Select-Object -First 1
    if ($asset) {
        $Url = $asset.browser_download_url
    }
} catch {}

$OutExe = Join-Path $env:TEMP "innosetup-6.exe"
Write-Host "Downloading Inno Setup 6 from $Url ..." -ForegroundColor Yellow
$ProgressPreference = 'SilentlyContinue'
Invoke-WebRequest -Uri $Url -OutFile $OutExe -UseBasicParsing
$ProgressPreference = 'Continue'

Write-Host "Installing Inno Setup 6 silently..." -ForegroundColor Yellow
$p = Start-Process -FilePath $OutExe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /ALLUSERS" -Wait -PassThru
Remove-Item -Force $OutExe -ErrorAction SilentlyContinue
if ($p.ExitCode -ne 0) {
    throw "Inno Setup install failed with exit code $($p.ExitCode)"
}
Write-Host "[OK] Inno Setup 6 installed." -ForegroundColor Green
