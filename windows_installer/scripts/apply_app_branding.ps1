param(
    [Parameter(Mandatory = $true)]
    [string]$AppDir,
    [string]$AppName = "",
    [string]$LogoPath = ""
)

$ErrorActionPreference = "Stop"

$DesktopDir = Join-Path $AppDir "desktop_app"
New-Item -ItemType Directory -Force -Path $DesktopDir | Out-Null

$ConfigPath = Join-Path $DesktopDir "app_config.json"
$TargetPng = Join-Path $DesktopDir "app_logo.png"
$TargetIco = Join-Path $DesktopDir "app_icon.ico"

function Get-SafeFileName {
    param([string]$Name)
    $clean = ($Name -replace '[\\/:*?"<>|]', ' ').Trim().TrimEnd('.').Trim()
    if (-not $clean) { return "Medi Royal ERP" }
    return $clean
}

$CleanAppName = if ($AppName) { $AppName.Trim() } else { "" }
if (-not $CleanAppName -and (Test-Path $ConfigPath)) {
    try {
        $existingCfg = Get-Content -Path $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($existingCfg.app_name) {
            $CleanAppName = ([string]$existingCfg.app_name).Trim()
        }
    } catch {}
}

while (-not $CleanAppName) {
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        throw "Desktop Application Name (-AppName) is required."
    }
    try {
        $CleanAppName = (Read-Host "  Enter Desktop Application Name (Required)").Trim()
    } catch {
        throw "Desktop Application Name (-AppName) is required."
    }
    if (-not $CleanAppName -or $CleanAppName.Contains('"')) {
        Write-Host "  [ERROR] Enter a valid Application Name without double quotes." -ForegroundColor Red
        $CleanAppName = ""
    }
}

$CleanLogoPath = if ($LogoPath) { $LogoPath.Trim().Trim('"') } else { "" }
if (-not $CleanLogoPath) {
    if (-not ((Test-Path $TargetPng) -and (Test-Path $TargetIco))) {
        while (-not $CleanLogoPath) {
            if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
                throw "Desktop Application Logo (-LogoPath) is required."
            }
            try {
                $cand = (Read-Host "  Enter full path to Desktop Application Logo (.png/.jpg/.ico/.bmp) (Required)").Trim().Trim('"')
            } catch {
                throw "Desktop Application Logo (-LogoPath) is required."
            }
            if ($cand -and (Test-Path $cand -PathType Leaf)) {
                $CleanLogoPath = $cand
            } else {
                Write-Host "  [ERROR] Logo file not found. Enter a valid image path." -ForegroundColor Red
            }
        }
    }
} elseif (-not (Test-Path $CleanLogoPath -PathType Leaf)) {
    throw "Selected Desktop Application Logo file was not found: $CleanLogoPath"
}

if (-not ("MediRoyal.IconBuilder" -as [type])) {
    $CSharpCode = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

namespace MediRoyal {
    public static class IconBuilder {
        [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

        public static void RefreshShellIcons() {
            SHChangeNotify(0x08000000, 0x0000, IntPtr.Zero, IntPtr.Zero);
        }

        private static Bitmap ResizeSquare(Image src, int size) {
            var dst = new Bitmap(size, size, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(dst)) {
                g.Clear(Color.Transparent);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.CompositingQuality = CompositingQuality.HighQuality;

                double ratio = Math.Min((double)size / src.Width, (double)size / src.Height);
                int w = Math.Max(1, (int)Math.Round(src.Width * ratio));
                int h = Math.Max(1, (int)Math.Round(src.Height * ratio));
                int x = (size - w) / 2;
                int y = (size - h) / 2;
                g.DrawImage(src, new Rectangle(x, y, w, h));
            }
            return dst;
        }

        private static byte[] BuildDibEntryBytes(Bitmap bmp) {
            int w = bmp.Width;
            int h = bmp.Height;
            var rect = new Rectangle(0, 0, w, h);
            var data = bmp.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            int stride = Math.Abs(data.Stride);
            byte[] topDown = new byte[stride * h];
            Marshal.Copy(data.Scan0, topDown, 0, topDown.Length);
            bmp.UnlockBits(data);

            int andStride = ((w + 31) / 32) * 4;
            int xorBytes = w * h * 4;
            int andBytes = andStride * h;
            byte[] andMask = new byte[andBytes];

            using (var ms = new MemoryStream(40 + xorBytes + andBytes))
            using (var bw = new BinaryWriter(ms)) {
                bw.Write((int)40);
                bw.Write((int)w);
                bw.Write((int)(h * 2));
                bw.Write((short)1);
                bw.Write((short)32);
                bw.Write((int)0);
                bw.Write((int)(xorBytes + andBytes));
                bw.Write((int)0);
                bw.Write((int)0);
                bw.Write((int)0);
                bw.Write((int)0);

                for (int y = h - 1; y >= 0; y--) {
                    int rowOff = y * stride;
                    bw.Write(topDown, rowOff, w * 4);
                    int dstY = (h - 1) - y;
                    for (int x = 0; x < w; x++) {
                        byte alpha = topDown[rowOff + x * 4 + 3];
                        if (alpha == 0) {
                            andMask[dstY * andStride + (x >> 3)] |= (byte)(0x80 >> (x & 7));
                        }
                    }
                }
                bw.Write(andMask);
                return ms.ToArray();
            }
        }

        public static void ConvertToBrandingAssets(string srcPath, string outPngPath, string outIcoPath) {
            string ext = Path.GetExtension(srcPath).ToLowerInvariant();
            Image srcImg = null;
            try {
                if (ext == ".ico") {
                    using (var icoBig = new Icon(srcPath, 256, 256)) {
                        srcImg = icoBig.ToBitmap();
                    }
                    using (var pngBmp = ResizeSquare(srcImg, 256)) {
                        pngBmp.Save(outPngPath, ImageFormat.Png);
                    }
                    if (!string.Equals(Path.GetFullPath(srcPath), Path.GetFullPath(outIcoPath), StringComparison.OrdinalIgnoreCase)) {
                        File.Copy(srcPath, outIcoPath, true);
                    }
                    return;
                }

                srcImg = Image.FromFile(srcPath);
                using (var pngBmp = ResizeSquare(srcImg, 256)) {
                    pngBmp.Save(outPngPath, ImageFormat.Png);
                }

                int[] sizes = new int[] { 16, 32, 48, 64, 128, 256 };
                var entries = new List<byte[]>();
                foreach (int sz in sizes) {
                    using (var bmp = ResizeSquare(srcImg, sz)) {
                        entries.Add(BuildDibEntryBytes(bmp));
                    }
                }

                using (var fs = new FileStream(outIcoPath, FileMode.Create, FileAccess.Write))
                using (var bw = new BinaryWriter(fs)) {
                    bw.Write((ushort)0);
                    bw.Write((ushort)1);
                    bw.Write((ushort)sizes.Length);

                    uint offset = (uint)(6 + 16 * sizes.Length);
                    for (int i = 0; i < sizes.Length; i++) {
                        int sz = sizes[i];
                        byte dim = sz >= 256 ? (byte)0 : (byte)sz;
                        bw.Write(dim);
                        bw.Write(dim);
                        bw.Write((byte)0);
                        bw.Write((byte)0);
                        bw.Write((ushort)1);
                        bw.Write((ushort)32);
                        bw.Write((uint)entries[i].Length);
                        bw.Write(offset);
                        offset += (uint)entries[i].Length;
                    }
                    for (int i = 0; i < entries.Count; i++) {
                        bw.Write(entries[i]);
                    }
                }
            } finally {
                if (srcImg != null) {
                    srcImg.Dispose();
                }
            }
        }
    }
}
"@
    Add-Type -TypeDefinition $CSharpCode -ReferencedAssemblies @("System.Drawing") -ErrorAction Stop
}

if ($CleanLogoPath) {
    [MediRoyal.IconBuilder]::ConvertToBrandingAssets($CleanLogoPath, $TargetPng, $TargetIco)
}

$ConfigJson = @{
    app_name = $CleanAppName
    icon_path = "app_icon.ico"
    logo_path = "app_logo.png"
} | ConvertTo-Json
[System.IO.File]::WriteAllText($ConfigPath, "$ConfigJson`n", (New-Object System.Text.UTF8Encoding $false))

$SafeName = Get-SafeFileName -Name $CleanAppName
$TargetExe = Join-Path $DesktopDir "MediRoyalERP.exe"

try {
    $WshShell = New-Object -ComObject WScript.Shell
    $DesktopDirs = @(
        [Environment]::GetFolderPath("CommonDesktopDirectory"),
        [Environment]::GetFolderPath("DesktopDirectory")
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

    $StartMenuDirs = @(
        (Join-Path ([Environment]::GetFolderPath("CommonPrograms")) "Medi Royal ERP"),
        (Join-Path ([Environment]::GetFolderPath("Programs")) "Medi Royal ERP")
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

    $ShortcutUpdated = $false
    foreach ($dir in ($DesktopDirs + $StartMenuDirs)) {
        $lnkPath = Join-Path $dir "$SafeName.lnk"
        if (Test-Path $lnkPath) {
            $sc = $WshShell.CreateShortcut($lnkPath)
            $sc.TargetPath = $TargetExe
            $sc.WorkingDirectory = $DesktopDir
            $sc.IconLocation = "$TargetIco,0"
            $sc.Save()
            $ShortcutUpdated = $true
        }
        if ($SafeName -ne "Medi Royal ERP") {
            $legacyLnk = Join-Path $dir "Medi Royal ERP.lnk"
            if (Test-Path $legacyLnk) {
                try {
                    $oldSc = $WshShell.CreateShortcut($legacyLnk)
                    if ($oldSc.TargetPath -eq $TargetExe) {
                        Remove-Item -Force $legacyLnk -ErrorAction SilentlyContinue
                    }
                } catch {}
            }
        }
    }

    if (-not $ShortcutUpdated -and $DesktopDirs.Count -gt 0) {
        $fallbackLnk = Join-Path $DesktopDirs[0] "$SafeName.lnk"
        $sc = $WshShell.CreateShortcut($fallbackLnk)
        $sc.TargetPath = $TargetExe
        $sc.WorkingDirectory = $DesktopDir
        $sc.IconLocation = "$TargetIco,0"
        $sc.Save()
    }
    [MediRoyal.IconBuilder]::RefreshShellIcons()
} catch {
    Write-Warning "Could not refresh shortcut icon: $_"
}

Write-Host "  [OK] Applied Desktop Branding: '$CleanAppName'" -ForegroundColor Green
