param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir
)

$ErrorActionPreference = "Continue"
$NssmExe = Join-Path $AppDir "tools\nssm.exe"

Write-Host "=== Medi Royal ERP - Complete Uninstall Cleanup ===" -ForegroundColor Cyan

# 1. Stop Desktop App if running
Write-Host "[1/6] Stopping Medi Royal ERP Desktop App..."
Get-Process -Name "MediRoyalERP" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# 2. Stop & Remove Windows Services and Scheduled Tasks
Write-Host "[2/6] Removing Windows Services & Startup Tasks..."
foreach ($svc in @("MediRoyalOdoo", "MediRoyalPGSQL")) {
    $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
    if ($s) {
        if ($s.Status -ne "Stopped") {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
        }
        if ($svc -eq "MediRoyalOdoo" -and (Test-Path $NssmExe)) {
            & $NssmExe remove $svc confirm 2>$null | Out-Null
        } else {
            & sc.exe delete $svc 2>$null | Out-Null
        }
        for ($w = 0; $w -lt 15; $w++) {
            if (-not (Get-Service -Name $svc -ErrorAction SilentlyContinue)) { break }
            Start-Sleep -Seconds 1
        }
    }
}

foreach ($tName in @("MediRoyalOdoo", "MediRoyalPGSQL")) {
    try {
        $t = Get-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
        if ($t) {
            Stop-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $tName -Confirm:$false -ErrorAction SilentlyContinue
        }
    } catch {}
}

# 3. Terminate any leftover processes inside $AppDir
Write-Host "[3/6] Stopping any leftover processes in $AppDir..."
Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -like "$AppDir*" } | ForEach-Object {
    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 1

# 4. Uninstall wkhtmltopdf silently so its Programs & Features entry is also removed
Write-Host "[4/6] Removing wkhtmltopdf..."
$WkUninst = Join-Path $AppDir "wkhtmltopdf\uninstall.exe"
if (Test-Path $WkUninst) {
    Start-Process -FilePath $WkUninst -ArgumentList "/S" -Wait -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
}

# 5. Remove Firewall rule, Defender exclusion, and Machine PATH entries
Write-Host "[5/6] Cleaning Firewall rule, Defender exclusion & System PATH..."
try {
    Remove-NetFirewallRule -DisplayName "Medi Royal ERP (8069)" -ErrorAction SilentlyContinue
    Remove-NetFirewallRule -DisplayName "Medi Royal ERP (HTTP)" -ErrorAction SilentlyContinue
} catch {}

try {
    Remove-MpPreference -ExclusionPath $AppDir -ErrorAction SilentlyContinue
} catch {}

try {
    $WkBin = Join-Path $AppDir "wkhtmltopdf\bin"
    $PgBin = Join-Path $AppDir "pgsql\bin"
    $MachinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    if ($MachinePath) {
        $parts = $MachinePath -split ";" | Where-Object {
            $_ -and ($_.TrimEnd("\") -ine $WkBin.TrimEnd("\")) -and ($_.TrimEnd("\") -ine $PgBin.TrimEnd("\"))
        }
        [Environment]::SetEnvironmentVariable("Path", ($parts -join ";"), "Machine")
    }
} catch {}

# 6. Delete ALL runtime, libraries, database cluster, Odoo, addons, cache, logs
Write-Host "[6/6] Deleting Python, Libraries, PostgreSQL, DB Data, Odoo & Addons..."
foreach ($sub in @(
    "python",
    "pgsql",
    "pgdata",
    "odoo",
    "addons",
    "data_dir",
    "wkhtmltopdf",
    "mingit",
    "cache",
    "tools",
    "logs",
    "initial_db",
    "desktop_app\webview_cache"
)) {
    $target = Join-Path $AppDir $sub
    if (Test-Path $target) {
        Write-Host "  Removing $target..."
        & cmd.exe /c "rmdir /s /q `"$target`"" 2>$null
        if (Test-Path $target) {
            Remove-Item -Recurse -Force $target -ErrorAction SilentlyContinue
        }
    }
}

$OdooConf = Join-Path $AppDir "odoo.conf"
if (Test-Path $OdooConf) {
    Remove-Item -Force $OdooConf -ErrorAction SilentlyContinue
}
$InfoFile = Join-Path $AppDir "Child_PC_Connection_Info.txt"
if (Test-Path $InfoFile) {
    Remove-Item -Force $InfoFile -ErrorAction SilentlyContinue
}
try {
    $CommonDesktop = [Environment]::GetFolderPath("CommonDesktopDirectory")
    if ($CommonDesktop) {
        $DesktopInfo = Join-Path $CommonDesktop "MediRoyal_Child_PC_Info.txt"
        if (Test-Path $DesktopInfo) { Remove-Item -Force $DesktopInfo -ErrorAction SilentlyContinue }
    }
} catch {}

Write-Host "[OK] Complete cleanup finished!" -ForegroundColor Green
