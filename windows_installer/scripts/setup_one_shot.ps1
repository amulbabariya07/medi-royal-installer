param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir,
    [string]$LanMode = "static",
    [string]$RepoToken = "",
    [string]$AppName = "",
    [string]$LogoPath = ""
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$TotalWatch = [System.Diagnostics.Stopwatch]::StartNew()
$StepTimings = @()

$OdooRepoUrl = "https://github.com/odoo/odoo.git"
$OdooBranch = "19.0"
$MediRoyalRepoUrl = "https://github.com/amulbabariya07/medi-royal-erp.git"
$MediRoyalBranch = "main"

$CacheDir = Join-Path $AppDir "cache"
$LogDir = Join-Path $AppDir "logs"
$ToolsDir = Join-Path $AppDir "tools"
$PythonDir = Join-Path $AppDir "python"
$PythonExe = Join-Path $PythonDir "python.exe"
$PgDir = Join-Path $AppDir "pgsql"
$PgBinDir = Join-Path $PgDir "bin"
$PgDataDir = Join-Path $AppDir "pgdata"
$WkHtmlDir = Join-Path $AppDir "wkhtmltopdf"
$WkHtmlBin = Join-Path $WkHtmlDir "bin"
$MinGitDir = Join-Path $AppDir "mingit"
$OdooDir = Join-Path $AppDir "odoo"
$AddonsDir = Join-Path $AppDir "addons"
$DataDir = Join-Path $AppDir "data_dir"
$OdooConf = Join-Path $AppDir "odoo.conf"
$InitDbDir = Join-Path $AppDir "initial_db"
$ReqsFile = Join-Path $AppDir "scripts\requirements_win.txt"
$DesktopUrlFile = Join-Path $AppDir "desktop_app\server_url.txt"
$NssmExe = Join-Path $ToolsDir "nssm.exe"

$DbName = "medi_royal_erp"
$DbUser = "odoo"
$DbPass = "Odoo@123"
$MasterPass = "admin@121"

if (Test-Path $LogDir) {
    & cmd.exe /c "rmdir /s /q `"$LogDir`"" 2>$null
}
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogFile = Join-Path $LogDir "install.log"
Start-Transcript -Path $LogFile -Force | Out-Null

function Run-TimedStep {
    param([int]$Num, [int]$Total, [string]$Title, [scriptblock]$Action)
    $ts = Get-Date -Format "HH:mm:ss"
    Write-Host ""
    Write-Host "[$ts] [Step $Num/$Total] $Title" -ForegroundColor Cyan
    Write-Host ("-" * 72) -ForegroundColor DarkGray
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $Action
    } finally {
        $ErrorActionPreference = $prevPref
    }
    $sw.Stop()
    $sec = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    Write-Host "[OK] Finished Step $Num/$Total in ${sec}s" -ForegroundColor Green
    $script:StepTimings += [PSCustomObject]@{ Step = "$Num. $Title"; Seconds = $sec }
}

function Download-Cached {
    param([string[]]$Urls, [string]$FileName, [string]$Label)
    $OutFile = Join-Path $CacheDir $FileName
    if ((Test-Path $OutFile) -and ((Get-Item $OutFile).Length -gt 10240)) {
        Write-Host "  [Cache Hit] Using $OutFile" -ForegroundColor DarkGreen
        return $OutFile
    }
    foreach ($u in $Urls) {
        try {
            Write-Host "  Downloading $Label..." -ForegroundColor Yellow
            Write-Host "    URL: $u" -ForegroundColor DarkGray
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $u -OutFile $OutFile -UseBasicParsing
            $ProgressPreference = 'Continue'
            if ((Test-Path $OutFile) -and ((Get-Item $OutFile).Length -gt 10240)) {
                $mb = [math]::Round((Get-Item $OutFile).Length / 1MB, 1)
                Write-Host "  [Downloaded] $Label ($mb MB)" -ForegroundColor Green
                return $OutFile
            }
        } catch {
            Write-Warning "  Download failed from $u : $_"
            if (Test-Path $OutFile) { Remove-Item -Force $OutFile }
        }
    }
    throw "Failed to download $Label"
}

function Expand-ZipFast {
    param([string]$ZipPath, [string]$DestDir, [string[]]$ExtraArgs = @())
    New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($tar) {
        $allArgs = @("-xf", $ZipPath, "-C", $DestDir) + $ExtraArgs
        & $tar.Source @allArgs
        if ($LASTEXITCODE -eq 0) { return }
        Write-Warning "tar.exe exited with $LASTEXITCODE, falling back to ZipFile..."
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $DestDir)
}

function Remove-DirFast {
    param([string]$TargetDir, [string]$Label)
    if (Test-Path $TargetDir) {
        Write-Host "  Deleting old $Label ($TargetDir)..." -ForegroundColor Yellow
        # cmd rmdir handles deep node_modules/git paths reliably
        & cmd.exe /c "rmdir /s /q `"$TargetDir`"" 2>$null
        if (Test-Path $TargetDir) {
            Remove-Item -Recurse -Force $TargetDir -ErrorAction SilentlyContinue
        }
    }
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Text)
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding $false))
}

function Test-PortInUse($Port) {
    try {
        $conns = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
        if ($conns) { return $true }
    } catch {}
    try {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $Port)
        $listener.Start()
        $listener.Stop()
        return $false
    } catch {
        return $true
    }
}

try {
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host "  MEDI ROYAL ERP - ONE-SHOT FRESH WINDOWS INSTALLER" -ForegroundColor Cyan
    Write-Host "  Target Folder : $AppDir" -ForegroundColor White
    Write-Host "  Odoo Repo     : $OdooRepoUrl ($OdooBranch)" -ForegroundColor White
    Write-Host "  ERP Repo      : $MediRoyalRepoUrl ($MediRoyalBranch)" -ForegroundColor White
    Write-Host "========================================================================" -ForegroundColor Cyan

    $CleanToken = if ($RepoToken) { $RepoToken.Trim() } else { "" }
    $RepoToken = $null
    while (-not $CleanToken) {
        if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
            throw "GitHub Access Token (-RepoToken) is required to install Medi Royal ERP."
        }
        try {
            $secTok = Read-Host "  Enter GitHub Token for medi-royal-erp (Required)" -AsSecureString
        } catch {
            throw "GitHub Access Token is required to install Medi Royal ERP."
        }
        if ($secTok -and $secTok.Length -gt 0) {
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secTok)
            try {
                $CleanToken = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim()
            } finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
            }
        }
        if (-not $CleanToken) {
            Write-Host "  [ERROR] GitHub Access Token is required and cannot be empty." -ForegroundColor Red
        }
    }

    $BrandingScript = Join-Path $PSScriptRoot "apply_app_branding.ps1"
    if (Test-Path $BrandingScript) {
        & $BrandingScript -AppDir $AppDir -AppName $AppName -LogoPath $LogoPath
    }

    Run-TimedStep 1 12 "Clean Reset (Stopping old services/processes & deleting old setup)" {
        foreach ($svc in @("MediRoyalOdoo", "MediRoyalPGSQL")) {
            $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if ($s) {
                Write-Host "  Stopping & removing existing service '$svc'..." -ForegroundColor Yellow
                Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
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
                    Write-Host "  Removing existing $tName startup task..." -ForegroundColor Yellow
                    Stop-ScheduledTask -TaskName $tName -ErrorAction SilentlyContinue
                    Unregister-ScheduledTask -TaskName $tName -Confirm:$false -ErrorAction SilentlyContinue
                }
            } catch {}
        }

        # Cleanly stop previous PostgreSQL cluster if present
        $OldPgCtl = Join-Path $PgBinDir "pg_ctl.exe"
        if ((Test-Path $OldPgCtl) -and (Test-Path (Join-Path $PgDataDir "postmaster.pid"))) {
            Write-Host "  Stopping previous PostgreSQL cluster..." -ForegroundColor Yellow
            & $OldPgCtl stop -D "$PgDataDir" -m immediate 2>$null | Out-Null
            Start-Sleep -Seconds 1
        }

        # Kill processes locked inside $AppDir or Desktop App
        Get-Process -Name "MediRoyalERP" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -like "$AppDir*" } | ForEach-Object {
            Write-Host "  Stopping old process $($_.Name) (PID $($_.Id))..." -ForegroundColor Yellow
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 1

        # Clean uninstall of previous wkhtmltopdf inside $AppDir so Programs & Features stays clean
        $OldWkUninst = Join-Path $WkHtmlDir "uninstall.exe"
        if (Test-Path $OldWkUninst) {
            Write-Host "  Removing previous wkhtmltopdf installation..." -ForegroundColor Yellow
            Start-Process -FilePath $OldWkUninst -ArgumentList "/S" -Wait -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
        }

        # 100% Full Clean Wipe of EVERYTHING old before fresh setup
        Remove-DirFast $CacheDir "Download Cache"
        Remove-DirFast $ToolsDir "Tools"
        Remove-DirFast $MinGitDir "MinGit"
        Remove-DirFast $PythonDir "Python & Libraries"
        Remove-DirFast $PgDataDir "PostgreSQL Data"
        Remove-DirFast $PgDir "PostgreSQL Binaries"
        Remove-DirFast $OdooDir "Odoo 19 Source"
        Remove-DirFast $AddonsDir "Medi Royal Addons"
        Remove-DirFast $DataDir "Filestore & Sessions"
        Remove-DirFast $WkHtmlDir "wkhtmltopdf"
        Remove-DirFast (Join-Path $AppDir "desktop_app\webview_cache") "Desktop App Cache"
        if (Test-Path $OdooConf) { Remove-Item -Force $OdooConf }
        New-Item -ItemType Directory -Force -Path $CacheDir, $ToolsDir, $DataDir | Out-Null

        Write-Host "  Adding Windows Defender exclusion on $AppDir (prevents slowdowns)..."
        try { Add-MpPreference -ExclusionPath $AppDir -ErrorAction Stop } catch { Write-Warning "  Skipped Defender exclusion: $_" }
        & icacls "$AppDir" /grant "SYSTEM:(OI)(CI)F" /grant "Administrators:(OI)(CI)F" /T /Q | Out-Null
    }

    Run-TimedStep 2 12 "Installing VC++ Redistributable & Edge WebView2" {
        $VcReg = "HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64"
        if ((Test-Path $VcReg) -and ((Get-ItemProperty $VcReg -ErrorAction SilentlyContinue).Installed -eq 1)) {
            Write-Host "  [OK] VC++ 2015-2022 x64 already installed." -ForegroundColor Green
        } else {
            $VcExe = Download-Cached @("https://aka.ms/vs/17/release/vc_redist.x64.exe") "vc_redist.x64.exe" "VC++ 2015-2022 x64"
            Write-Host "  Installing VC++ Redistributable..."
            $p = Start-Process -FilePath $VcExe -ArgumentList "/install /quiet /norestart" -Wait -PassThru
            Write-Host "  VC++ exit code: $($p.ExitCode)"
        }

        $WvReg = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
        if (Test-Path $WvReg) {
            Write-Host "  [OK] Edge WebView2 Runtime already installed." -ForegroundColor Green
        } else {
            $WvExe = Download-Cached @("https://go.microsoft.com/fwlink/p/?LinkId=2124703") "MicrosoftEdgeWebview2Setup.exe" "Edge WebView2"
            Write-Host "  Checking/installing Edge WebView2 Runtime..."
            Start-Process -FilePath $WvExe -ArgumentList "/silent /install" -Wait | Out-Null
        }
    }

    $GitExe = $null
    Run-TimedStep 3 12 "Setting up Git, NSSM Service Manager & wkhtmltopdf" {
        $g = Get-Command git.exe -ErrorAction SilentlyContinue
        if ($g) {
            $script:GitExe = $g.Source
            Write-Host "  Using system Git: $script:GitExe"
        } else {
            Remove-DirFast $MinGitDir "old MinGit"
            $MinGitUrl = "https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/MinGit-2.47.1-64-bit.zip"
            try {
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/git-for-windows/git/releases/latest" -UseBasicParsing
                $asset = $rel.assets | Where-Object { $_.name -match "^MinGit-.*-64-bit\.zip$" } | Select-Object -First 1
                if ($asset) { $MinGitUrl = $asset.browser_download_url }
            } catch {}
            $MinGitZip = Download-Cached @($MinGitUrl) "MinGit-64-bit.zip" "Portable MinGit"
            Write-Host "  Extracting MinGit..."
            Expand-ZipFast -ZipPath $MinGitZip -DestDir $MinGitDir
            $script:GitExe = Join-Path $MinGitDir "cmd\git.exe"
            Write-Host "  Using portable MinGit: $script:GitExe"
        }
        try {
            & $script:GitExe config --system --add safe.directory "*" 2>$null | Out-Null
        } catch {}

        if (-not (Test-Path $NssmExe)) {
            $LocalNssmZip = "C:\medi-royal-erp\windows_installer\downloads\nssm-2.24.zip"
            $NssmZipPath = Join-Path $CacheDir "nssm-2.24.zip"
            if ((-not (Test-Path $NssmZipPath)) -and (Test-Path $LocalNssmZip)) {
                Copy-Item $LocalNssmZip $NssmZipPath -Force
            }
            try {
                $NssmZip = Download-Cached @("https://nssm.cc/release/nssm-2.24.zip") "nssm-2.24.zip" "NSSM 2.24"
                $NssmTmp = Join-Path $env:TEMP "mr_nssm_tmp"
                Remove-DirFast $NssmTmp "temp NSSM"
                Expand-ZipFast -ZipPath $NssmZip -DestDir $NssmTmp
                $found = Get-ChildItem -Path $NssmTmp -Filter "nssm.exe" -Recurse | Where-Object { $_.FullName -match "win64" } | Select-Object -First 1
                if ($found) { Copy-Item $found.FullName $NssmExe -Force }
                Remove-DirFast $NssmTmp "temp NSSM"
            } catch {
                Write-Warning "  NSSM download unavailable ($($_.Exception.Message)). Will use Windows native Scheduled Task (SYSTEM) instead."
            }
        }
        if (Test-Path $NssmExe) {
            Write-Host "  [OK] NSSM ready at $NssmExe"
        }

        $WkSetup = Download-Cached @("https://github.com/wkhtmltopdf/packaging/releases/download/0.12.6-1/wkhtmltox-0.12.6-1.msvc2015-win64.exe") "wkhtmltox-0.12.6-1.exe" "wkhtmltopdf"
        Write-Host "  Installing wkhtmltopdf into $WkHtmlDir..."
        Start-Process -FilePath $WkSetup -ArgumentList "/S /D=$WkHtmlDir" -Wait | Out-Null
    }

    Run-TimedStep 4 12 "Setting up Isolated Portable Python 3.12 ($PythonDir)" {
        $PyZip = Download-Cached @("https://www.python.org/ftp/python/3.12.8/python-3.12.8-embed-amd64.zip") "python-3.12.8-embed-amd64.zip" "Portable Python 3.12.8"
        $GetPip = Download-Cached @("https://bootstrap.pypa.io/get-pip.py") "get-pip.py" "get-pip.py"

        Write-Host "  Extracting Portable Python 3.12..."
        Expand-ZipFast -ZipPath $PyZip -DestDir $PythonDir
        $PthFile = Join-Path $PythonDir "python312._pth"
        Write-Utf8NoBom -Path $PthFile -Text @"
python312.zip
.
..\odoo
$OdooDir
Lib\site-packages
import site
"@

        Write-Host "  Bootstrapping pip..."
        & $PythonExe $GetPip --no-warn-script-location
        if ($LASTEXITCODE -ne 0) { throw "get-pip.py failed with exit $LASTEXITCODE" }
    }

    Run-TimedStep 5 12 "Installing ALL Odoo 19 & Medi Royal ERP Python Libraries" {
        if (-not (Test-Path $ReqsFile)) { throw "Missing $ReqsFile" }
        Write-Host "  Installing setuptools & wheel..."
        & $PythonExe -m pip install --no-warn-script-location setuptools wheel
        if ($LASTEXITCODE -ne 0) { throw "setuptools/wheel install failed with exit $LASTEXITCODE" }

        Write-Host "  Running pip install from $ReqsFile..."
        & $PythonExe -m pip install --no-warn-script-location --no-build-isolation -r $ReqsFile
        if ($LASTEXITCODE -ne 0) { throw "pip install failed with exit $LASTEXITCODE" }

        $PyWin32SysDir = Join-Path $PythonDir "Lib\site-packages\pywin32_system32"
        if (Test-Path $PyWin32SysDir) {
            Copy-Item (Join-Path $PyWin32SysDir "*.dll") $PythonDir -Force
        }

        Write-Host "  Verifying core Python imports..."
        & $PythonExe -c "import psycopg2, lxml, PIL, cryptography, reportlab, sass, dropbox, boto3, xlsxwriter, werkzeug, jinja2, babel, num2words, openpyxl, paramiko, webdav3, azure.storage.blob, google.cloud.storage, nextcloud, nextcloud_client, qrcode, zeep, polib, passlib, pytz, dateutil, xlrd, xlwt, vobject; print('ALL PYTHON IMPORTS VERIFIED OK')"
        if ($LASTEXITCODE -ne 0) { throw "Python dependency verification failed." }
    }

    $PgPort = 5432
    $PgIsService = $true
    Run-TimedStep 6 12 "Setting up Portable PostgreSQL 16 & Initializing Cluster" {
        $PgUrls = @(
            "https://get.enterprisedb.com/postgresql/postgresql-16.8-1-windows-x64-binaries.zip",
            "https://get.enterprisedb.com/postgresql/postgresql-16.6-1-windows-x64-binaries.zip",
            "https://get.enterprisedb.com/postgresql/postgresql-16.4-1-windows-x64-binaries.zip"
        )
        $ExistingCachedPg = Get-ChildItem -Path $CacheDir -Filter "postgresql-*-windows-x64-binaries.zip" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($ExistingCachedPg) {
            $PgZip = $ExistingCachedPg.FullName
            Write-Host "  [Cache Hit] Using $PgZip"
        } else {
            $PgZip = Download-Cached $PgUrls "postgresql-16-windows-x64-binaries.zip" "PostgreSQL 16 Portable"
        }

        Write-Host "  Extracting PostgreSQL binaries (excluding pgAdmin/doc/symbols for speed)..."
        Expand-ZipFast -ZipPath $PgZip -DestDir $AppDir -ExtraArgs @("--exclude=*pgAdmin*", "--exclude=pgsql/doc*", "--exclude=pgsql/symbols*")

        while (Test-PortInUse $script:PgPort) {
            $script:PgPort++
        }
        Write-Host "  Selected free PostgreSQL port: $script:PgPort"

        New-Item -ItemType Directory -Force -Path $PgDataDir | Out-Null
        $PwFile = Join-Path $env:TEMP "mr_pg_pw.txt"
        [System.IO.File]::WriteAllText($PwFile, $DbPass)
        try {
            $InitDbExe = Join-Path $PgBinDir "initdb.exe"
            Write-Host "  Running initdb (UTF8, locale=C)..."
            & $InitDbExe -D "$PgDataDir" -U "$DbUser" --auth=scram-sha-256 --pwfile="$PwFile" -E UTF8 --locale=C
            if ($LASTEXITCODE -ne 0) { throw "PostgreSQL initdb failed." }
        } finally {
            if (Test-Path $PwFile) { Remove-Item -Force $PwFile }
        }

        $PgConfPath = Join-Path $PgDataDir "postgresql.conf"
        $pgConfContent = [System.IO.File]::ReadAllText($PgConfPath)
        $pgConfContent = $pgConfContent -replace "(?m)^#?listen_addresses\s*=.*$", "listen_addresses = '127.0.0.1'"
        $pgConfContent = $pgConfContent -replace "(?m)^#?port\s*=.*$", "port = $script:PgPort"
        Write-Utf8NoBom -Path $PgConfPath -Text $pgConfContent

        $PgCtlExe = Join-Path $PgBinDir "pg_ctl.exe"
        Write-Host "  Registering & starting MediRoyalPGSQL Windows Service..."
        & $PgCtlExe register -N "MediRoyalPGSQL" -D "$PgDataDir" -S auto
        Start-Sleep -Seconds 1
        try {
            Start-Service -Name "MediRoyalPGSQL" -ErrorAction Stop
        } catch {
            Write-Warning "  Windows Service MediRoyalPGSQL failed to start ($($_.Exception.Message)). Checking PostgreSQL event log / starting via pg_ctl..."
            try {
                Get-EventLog -LogName Application -Source "PostgreSQL" -Newest 5 -ErrorAction SilentlyContinue | ForEach-Object { Write-Warning "  PG Event: $($_.Message)" }
            } catch {}
            & sc.exe delete "MediRoyalPGSQL" 2>$null | Out-Null
            $PgLog = Join-Path $LogDir "pgsql.log"
            & $PgCtlExe start -D "$PgDataDir" -l "$PgLog" -w
            if ($LASTEXITCODE -ne 0) {
                if (Test-Path $PgLog) { Get-Content $PgLog -Tail 30 | Write-Host }
                throw "PostgreSQL failed to start even via pg_ctl."
            }
            # Also register AtStartup Scheduled Task as SYSTEM if SCM service couldn't start
            $pgAction = New-ScheduledTaskAction -Execute $PgCtlExe -Argument "start -D `"$PgDataDir`" -l `"$PgLog`" -w"
            $pgTrigger = New-ScheduledTaskTrigger -AtStartup
            $pgPrincipal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
            $pgSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
            Register-ScheduledTask -TaskName "MediRoyalPGSQL" -Action $pgAction -Trigger $pgTrigger -Principal $pgPrincipal -Settings $pgSettings -Force | Out-Null
            $script:PgIsService = $false
        }

        $PgIsReady = Join-Path $PgBinDir "pg_isready.exe"
        $ready = $false
        for ($i = 0; $i -lt 30; $i++) {
            & $PgIsReady -h 127.0.0.1 -p $script:PgPort -U $DbUser | Out-Null
            if ($LASTEXITCODE -eq 0) { $ready = $true; break }
            Start-Sleep -Seconds 1
        }
        if (-not $ready) { throw "PostgreSQL did not become ready on port $script:PgPort." }
        Write-Host "  [OK] PostgreSQL is ready on 127.0.0.1:$script:PgPort"
    }

    Run-TimedStep 7 12 "Cloning Odoo 19.0 (depth 1) & Medi Royal ERP (main) from GitHub" {
        Write-Host "  Cloning Odoo $OdooBranch (--depth 1)..."
        & $GitExe clone --progress --depth 1 --branch $OdooBranch --single-branch $OdooRepoUrl "$OdooDir"
        if ($LASTEXITCODE -ne 0) { throw "Git clone of Odoo 19.0 failed." }

        if (-not $CleanToken) {
            throw "GitHub Access Token is required to clone medi-royal-erp."
        }

        Write-Host "  Cloning Medi Royal ERP ($MediRoyalBranch)..."
        $env:GIT_TERMINAL_PROMPT = "0"
        $rawAuth = [System.Text.Encoding]::UTF8.GetBytes("x-access-token:$CleanToken")
        $b64Auth = [Convert]::ToBase64String($rawAuth)
        $CleanToken = $null
        & $GitExe -c "http.https://github.com/.extraheader=Authorization: basic $b64Auth" clone --progress --depth 1 --branch $MediRoyalBranch --single-branch $MediRoyalRepoUrl "$AddonsDir"
        $b64Auth = $null
        if ($LASTEXITCODE -ne 0) { throw "Git clone of Medi Royal ERP failed (verify GitHub token for private repo)." }
    }

    $HttpPort = 8069
    Run-TimedStep 8 12 "Writing odoo.conf & Updating System PATH" {
        while (Test-PortInUse $script:HttpPort) {
            $script:HttpPort++
        }
        Write-Host "  Selected free HTTP port: $script:HttpPort"

        $OdooAddons = Join-Path $OdooDir "addons"
        $OdooLog = Join-Path $LogDir "odoo.log"
        $ConfText = @"
[options]
admin_passwd = $MasterPass
db_host = 127.0.0.1
db_port = $PgPort
db_user = $DbUser
db_password = $DbPass
pg_path = $PgBinDir
bin_path = $WkHtmlBin
addons_path = $OdooAddons,$AddonsDir
data_dir = $DataDir
http_interface = 0.0.0.0
http_port = $script:HttpPort
logfile = $OdooLog
"@
        Write-Utf8NoBom -Path $OdooConf -Text $ConfText

        $MinGitBin = Join-Path $MinGitDir "cmd"
        $ExtraPaths = @($WkHtmlBin, $PgBinDir)
        if (Test-Path $MinGitBin) { $ExtraPaths += $MinGitBin }
        $env:PATH = ($ExtraPaths -join ";") + ";$env:PATH"
        $MachinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
        foreach ($pEntry in $ExtraPaths) {
            if ($MachinePath -notlike "*$pEntry*") {
                $MachinePath = "$pEntry;$MachinePath"
            }
        }
        [Environment]::SetEnvironmentVariable("Path", $MachinePath, "Machine")
        Write-Host "  [OK] Saved $OdooConf"
    }

    Run-TimedStep 9 12 "Creating Database '$DbName' & Installing All Medi Royal Modules" {
        $env:PGPASSWORD = $DbPass
        $PsqlExe = Join-Path $PgBinDir "psql.exe"
        $CreateDbExe = Join-Path $PgBinDir "createdb.exe"
        $PgRestoreExe = Join-Path $PgBinDir "pg_restore.exe"

        $ZipBackup = Get-ChildItem -Path $InitDbDir -Filter "*.zip" -ErrorAction SilentlyContinue | Select-Object -First 1
        $DumpBackup = Get-ChildItem -Path $InitDbDir -Filter "*.dump" -ErrorAction SilentlyContinue | Select-Object -First 1

        if ($ZipBackup) {
            Write-Host "  Restoring pre-built Odoo ZIP backup: $($ZipBackup.Name)..."
            $TmpExtract = Join-Path $env:TEMP "mr_db_restore"
            Remove-DirFast $TmpExtract "temp DB extract"
            Expand-ZipFast -ZipPath $ZipBackup.FullName -DestDir $TmpExtract
            & $CreateDbExe -h 127.0.0.1 -p $PgPort -U $DbUser -E UTF8 -T template0 $DbName
            & $PsqlExe -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName -f (Join-Path $TmpExtract "dump.sql")
            $ZipFilestore = Join-Path $TmpExtract "filestore"
            if (Test-Path $ZipFilestore) {
                $TargetFilestore = Join-Path $DataDir "filestore\$DbName"
                New-Item -ItemType Directory -Force -Path $TargetFilestore | Out-Null
                Copy-Item -Path (Join-Path $ZipFilestore "*") -Destination $TargetFilestore -Recurse -Force
            }
            Remove-DirFast $TmpExtract "temp DB extract"
        } elseif ($DumpBackup) {
            Write-Host "  Restoring PostgreSQL dump: $($DumpBackup.Name)..."
            & $CreateDbExe -h 127.0.0.1 -p $PgPort -U $DbUser -E UTF8 -T template0 $DbName
            & $PgRestoreExe -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName --no-owner "$($DumpBackup.FullName)"
        } else {
            $OdooBin = Join-Path $OdooDir "odoo-bin"
            Write-Host "  Stage 1: Installing medi_royal_base & medi_royal_approval..."
            & $PythonExe $OdooBin -c "$OdooConf" -d $DbName --without-demo=True -i medi_royal_base,medi_royal_approval --stop-after-init --no-http
            if ($LASTEXITCODE -ne 0) { throw "Odoo Stage 1 module install failed. Check $OdooLog" }

            Write-Host "  Stage 2: Installing remaining 20 Medi Royal ERP modules..."
            $Stage2Modules = "auditlog,auto_database_backup,login_as_any_user,medi_royal_account,medi_royal_attendance,medi_royal_contact,medi_royal_currency,medi_royal_dashboard,medi_royal_expense,medi_royal_inventory,medi_royal_purchase,medi_royal_sales,medi_royal_shop,muk_web_appsbar,muk_web_chatter,muk_web_colors,muk_web_dialog,muk_web_group,muk_web_refresh,muk_web_theme"
            & $PythonExe $OdooBin -c "$OdooConf" -d $DbName --without-demo=True -i $Stage2Modules --stop-after-init --no-http
            if ($LASTEXITCODE -ne 0) { throw "Odoo Stage 2 module install failed. Check $OdooLog" }
        }
    }

    Run-TimedStep 10 12 "Registering MediRoyalOdoo Auto-Start & Firewall ($HttpPort)" {
        $OdooBin = Join-Path $OdooDir "odoo-bin"
        if (Test-Path $NssmExe) {
            Write-Host "  Registering NSSM Windows Service MediRoyalOdoo..."
            Start-Process -FilePath $NssmExe -ArgumentList "install MediRoyalOdoo `"$PythonExe`"" -NoNewWindow -Wait | Out-Null
            & $NssmExe set MediRoyalOdoo AppParameters "`"$OdooBin`" -c `"$OdooConf`""
            & $NssmExe set MediRoyalOdoo DisplayName "Medi Royal ERP Server"
            & $NssmExe set MediRoyalOdoo Description "Odoo 19.0 & Medi Royal ERP Background Server"
            & $NssmExe set MediRoyalOdoo AppDirectory "$OdooDir"
            if ($script:PgIsService) {
                & $NssmExe set MediRoyalOdoo DependOnService MediRoyalPGSQL
            }
            & $NssmExe set MediRoyalOdoo Start SERVICE_AUTO_START
            & $NssmExe set MediRoyalOdoo AppStdout (Join-Path $LogDir "service_stdout.log")
            & $NssmExe set MediRoyalOdoo AppStderr (Join-Path $LogDir "service_stderr.log")
            $MinGitBin = Join-Path $MinGitDir "cmd"
            $SvcExtra = if (Test-Path $MinGitBin) { "$WkHtmlBin;$PgBinDir;$MinGitBin;" } else { "$WkHtmlBin;$PgBinDir;" }
            $ServicePath = $SvcExtra + [Environment]::GetEnvironmentVariable("Path", "Machine")
            & $NssmExe set MediRoyalOdoo AppEnvironmentExtra "PATH=$ServicePath"
            Write-Host "  Starting MediRoyalOdoo Windows Service..."
            Start-Service -Name "MediRoyalOdoo"
        } else {
            Write-Host "  Registering Native Windows Startup Task MediRoyalOdoo (SYSTEM)..."
            $Action = New-ScheduledTaskAction -Execute $PythonExe -Argument "`"$OdooBin`" -c `"$OdooConf`"" -WorkingDirectory $OdooDir
            $Trigger = New-ScheduledTaskTrigger -AtStartup
            $Principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
            $Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds 0) -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
            Register-ScheduledTask -TaskName "MediRoyalOdoo" -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Force | Out-Null
            Write-Host "  Starting MediRoyalOdoo Background Task..."
            Start-ScheduledTask -TaskName "MediRoyalOdoo"
        }

        try {
            # Configure Dedicated Office LAN Static IP (192.168.10.1) on wired Ethernet (language-independent)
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
                if (($LanMode -eq 'static') -or (-not $hasNonLinkIp)) {
                    Write-Host "  Configuring LAN Ethernet '$($TargetEth.Name)' -> Static IP 192.168.10.1..." -ForegroundColor Cyan
                    Set-NetIPInterface -InterfaceIndex $TargetEth.ifIndex -AddressFamily IPv4 -Dhcp Disabled -ErrorAction SilentlyContinue
                    $existingIp | ForEach-Object { Remove-NetIPAddress -InterfaceIndex $TargetEth.ifIndex -IPAddress $_.IPAddress -Confirm:$false -ErrorAction SilentlyContinue }
                    try {
                        New-NetIPAddress -InterfaceIndex $TargetEth.ifIndex -AddressFamily IPv4 -IPAddress "192.168.10.1" -PrefixLength 24 -ErrorAction Stop | Out-Null
                    } catch {
                        & netsh interface ipv4 set address name="$($TargetEth.Name)" static 192.168.10.1 255.255.255.0 | Out-Null
                    }
                }
                Set-NetConnectionProfile -InterfaceIndex $TargetEth.ifIndex -NetworkCategory Private -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Warning "  Skipped Direct LAN IP auto-config: $_"
        }

        try {
            Remove-NetFirewallRule -DisplayName "Medi Royal ERP (8069)" -ErrorAction SilentlyContinue
            Remove-NetFirewallRule -DisplayName "Medi Royal ERP (HTTP)" -ErrorAction SilentlyContinue
            New-NetFirewallRule -DisplayName "Medi Royal ERP (HTTP)" -Direction Inbound -Protocol TCP -LocalPort $HttpPort -Action Allow -Profile Any | Out-Null
            New-NetFirewallRule -DisplayName "Medi Royal ERP (Python)" -Direction Inbound -Program $PythonExe -Action Allow -Profile Any -ErrorAction SilentlyContinue | Out-Null
        } catch {
            Write-Warning "  Skipped Firewall rule: $_"
        }
    }

    Run-TimedStep 11 12 "Waiting for Odoo HTTP Server & Warming Up Assets (http://127.0.0.1:$HttpPort)..." {
        $AppUrl = "http://127.0.0.1:$HttpPort"
        Write-Utf8NoBom -Path $DesktopUrlFile -Text "$AppUrl`n"
        $httpOk = $false
        for ($i = 1; $i -le 45; $i++) {
            try {
                $resp = Invoke-WebRequest -Uri "$AppUrl/web/health" -UseBasicParsing -TimeoutSec 5
                if ($resp.StatusCode -lt 500) {
                    $httpOk = $true
                    Write-Host "  [OK] Server health check passed after ${i}s!" -ForegroundColor Green
                    break
                }
            } catch {
                Start-Sleep -Seconds 1
            }
        }
        if ($httpOk) {
            Write-Host "  Warming up login page & assets so Desktop App opens instantly..."
            try {
                Invoke-WebRequest -Uri "$AppUrl/web/login" -UseBasicParsing -TimeoutSec 60 | Out-Null
                Write-Host "  [OK] Login page ready!" -ForegroundColor Green
            } catch {
                Write-Warning "  Asset warmup timed out (still loading in background)."
            }
        } else {
            Write-Warning "  Server is still warming up; MediRoyalERP.exe will wait automatically."
        }
    }

    Run-TimedStep 12 12 "Setup Timing Summary" {
        $StepTimings | Format-Table -AutoSize
        $totalSec = [math]::Round($TotalWatch.Elapsed.TotalSeconds, 1)
        $AllIps = @()
        try {
            $AllIps = @(
                Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.IPAddress -notlike "127.*" -and $_.PrefixOrigin -ne "WellKnown" } |
                Sort-Object @{Expression = { if ($_.IPAddress -like "169.254.*") { 1 } else { 0 } }}, @{Expression = { if ($_.InterfaceAlias -match "Ethernet") { 0 } else { 1 } }}
            )
        } catch {}

        $PrimaryIp = if ($AllIps.Count -gt 0) { $AllIps[0].IPAddress } else { "127.0.0.1" }
        $ChildAddr = "${PrimaryIp}:$HttpPort"
        $ChildUrl = "http://${PrimaryIp}:$HttpPort"

        $InfoText = @"
===========================================================
  MEDI ROYAL ERP - CHILD PC CONNECTION INFO
===========================================================
Use this IP & Port when installing on Child PCs (PC-2 / PC-3)
in "Client Workstation Only" mode:

  Child PC Server IP : $ChildAddr
  Browser / URL      : $ChildUrl
  Database           : $DbName
  Superuser Login    : superuser / superuser@121
  Admin Login        : admin / admin
  Master Password    : $MasterPass

Detected Network Interfaces on Main Server PC:
"@
        foreach ($ipObj in $AllIps) {
            $InfoText += "`n  - $($ipObj.InterfaceAlias): $($ipObj.IPAddress):$HttpPort"
        }

        Write-Utf8NoBom -Path (Join-Path $AppDir "Child_PC_Connection_Info.txt") -Text $InfoText
        try {
            $CommonDesktop = [Environment]::GetFolderPath("CommonDesktopDirectory")
            if ($CommonDesktop -and (Test-Path $CommonDesktop)) {
                Write-Utf8NoBom -Path (Join-Path $CommonDesktop "MediRoyal_Child_PC_Info.txt") -Text $InfoText
            }
        } catch {}

        Write-Host "========================================================================" -ForegroundColor Green
        Write-Host "  ALL DONE in ${totalSec}s!" -ForegroundColor Green
        Write-Host "  Local URL  : http://127.0.0.1:$HttpPort" -ForegroundColor White
        Write-Host "  Child PC   : $ChildAddr  (Saved to Desktop -> MediRoyal_Child_PC_Info.txt)" -ForegroundColor Yellow
        Write-Host "  Database   : $DbName" -ForegroundColor White
        Write-Host "  PG Port    : $PgPort" -ForegroundColor White
        Write-Host "  Superuser  : superuser / superuser@121" -ForegroundColor Cyan
        Write-Host "  App Login  : admin / admin" -ForegroundColor White
        Write-Host "  Master Pwd : $MasterPass" -ForegroundColor White
        Write-Host "  Log File   : $LogFile" -ForegroundColor White
        Write-Host "========================================================================" -ForegroundColor Green

        try {
            Add-Type -AssemblyName System.Windows.Forms
            [System.Windows.Forms.MessageBox]::Show(
                "Medi Royal ERP Main Server Installed Successfully!`n`nChild PC (PC-2 / PC-3) ma aa IP & Port nakho:`n  Server IP : $ChildAddr`n  URL       : $ChildUrl`n`nLogin Details:`n  Superuser : superuser / superuser@121`n  Admin     : admin / admin`n`n(Desktop par 'MediRoyal_Child_PC_Info.txt' pan save kri didhu che.)",
                "Medi Royal ERP - Child PC Connection Info",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
        } catch {}
    }
} catch {
    Write-Host ""
    Write-Host "========================================================================" -ForegroundColor Red
    Write-Host "  [SETUP FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "  Check log: $LogFile" -ForegroundColor Yellow
    Write-Host "========================================================================" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkRed
    Read-Host "Press Enter to close..."
    exit 1
} finally {
    Stop-Transcript | Out-Null
}
