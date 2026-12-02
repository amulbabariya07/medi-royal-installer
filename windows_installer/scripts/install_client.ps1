param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir,
    [Parameter(Mandatory = $true)]
    [string]$ServerIp,
    [string]$ClientStaticIp = "",
    [string]$AppName = "",
    [string]$LogoPath = ""
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$BrandingScript = Join-Path $PSScriptRoot "apply_app_branding.ps1"
if (Test-Path $BrandingScript) {
    & $BrandingScript -AppDir $AppDir -AppName $AppName -LogoPath $LogoPath
}

$DesktopUrlFile = Join-Path $AppDir "desktop_app\server_url.txt"

# Configure Dedicated LAN Static IP (192.168.10.2 / .3 / .4) on wired Ethernet (language-independent)
try {
    $EthAdapters = @(
        Get-NetAdapter -ErrorAction SilentlyContinue |
        Where-Object {
            $_.HardwareInterface -eq $true -and
            $_.MediaType -eq '802.3' -and
            $_.Name -notmatch 'Wi-Fi|WiFi|Wireless|WLAN|Bluetooth|Virtual|Loopback' -and
            $_.InterfaceDescription -notmatch 'Wi-Fi|WiFi|Wireless|802\.11|Bluetooth|Virtual|Hyper-V|VMware|VirtualBox|TAP|VPN|Loopback'
        } |
        Sort-Object @{Expression = { if ($_.Status -eq 'Up') { 0 } else { 1 } }}
    )
    $TargetEth = $EthAdapters | Select-Object -First 1
    if ($TargetEth) {
        $existingIp = Get-NetIPAddress -InterfaceIndex $TargetEth.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
        $hasNonLinkIp = $existingIp | Where-Object { $_.IPAddress -notlike '169.254.*' -and $_.IPAddress -notlike '127.*' }
        $AssignIp = $ClientStaticIp.Trim()
        if (-not $AssignIp -and -not $hasNonLinkIp) {
            $AssignIp = "192.168.10.2"
            foreach ($oct in 2..20) {
                $cand = "192.168.10.$oct"
                if (-not (Test-Connection -ComputerName $cand -Count 1 -Quiet -ErrorAction SilentlyContinue)) {
                    $AssignIp = $cand
                    break
                }
            }
        }
        if ($AssignIp) {
            Write-Host "Configuring LAN Ethernet '$($TargetEth.Name)' -> Static IP $AssignIp..." -ForegroundColor Cyan
            Set-NetIPInterface -InterfaceIndex $TargetEth.ifIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction SilentlyContinue
            $existingIp | ForEach-Object { Remove-NetIPAddress -InterfaceIndex $TargetEth.ifIndex -IPAddress $_.IPAddress -Confirm:$false -ErrorAction SilentlyContinue }
            try {
                New-NetIPAddress -InterfaceIndex $TargetEth.ifIndex -AddressFamily IPv4 -IPAddress $AssignIp -PrefixLength 24 -ErrorAction Stop | Out-Null
            } catch {
                & netsh interface ipv4 set address name="$($TargetEth.Name)" static $AssignIp 255.255.255.0 | Out-Null
            }
        }
        Set-NetConnectionProfile -InterfaceIndex $TargetEth.ifIndex -NetworkCategory Private -ErrorAction SilentlyContinue
    }
} catch {}

$WvReg = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
if (-not (Test-Path $WvReg)) {
    try {
        $WvSetup = Join-Path $env:TEMP "MicrosoftEdgeWebview2Setup.exe"
        Invoke-WebRequest -Uri "https://go.microsoft.com/fwlink/p/?LinkId=2124703" -OutFile $WvSetup -UseBasicParsing
        Start-Process -FilePath $WvSetup -ArgumentList "/silent /install" -Wait | Out-Null
        Remove-Item -Force $WvSetup -ErrorAction SilentlyContinue
    } catch {}
}

$CleanIp = $ServerIp.Trim()
if ($CleanIp -notmatch "^https?://") {
    if ($CleanIp -match ":") {
        $ServerUrl = "http://$CleanIp"
    } else {
        $ServerUrl = "http://${CleanIp}:8069"
    }
} else {
    $ServerUrl = $CleanIp.TrimEnd("/")
}

[System.IO.File]::WriteAllText($DesktopUrlFile, "$ServerUrl`n", (New-Object System.Text.UTF8Encoding $false))
Write-Host "Client configured to connect to $ServerUrl" -ForegroundColor Green
