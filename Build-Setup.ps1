#Requires -Version 5.1
<#
    Builds dist\DeathlyLauncher-Setup.exe, the one file to share with players.

    Three steps, all with tools that come with Windows:
      1. Assets\DeathlyLogo.png            -> Assets\DeathlyLauncher.ico
      2. Launcher\DeathlyLauncher.cs       -> DeathlyLauncher.exe
      3. Setup\DeathlyLauncherSetup.cs     -> dist\DeathlyLauncher-Setup.exe,
         with DeathlyLauncher.exe, DeathlyLauncher.ps1, the logo and the icon
         embedded inside it.

    Double-clicked, the setup shows a small window and installs DeathlyLauncher
    in %LOCALAPPDATA%\Programs\DeathlyLauncher for the current Windows user.
    Nothing personal goes into it: no config.json, no accounts.

    Run this again after changing the launcher, the script or the logo.

    -Version 1.0.1 first writes that number into DeathlyLauncher.ps1
    ($LauncherVersion), so the build knows what it is. Releasing is then a
    GitHub release tagged v1.0.1 with dist\DeathlyLauncher-Setup.exe attached:
    installed copies older than that offer an Update button. Without -Version
    the number already in DeathlyLauncher.ps1 is kept.
#>
param(
    [string]$Version
)

$ErrorActionPreference = 'Stop'

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogoPath    = Join-Path $ScriptDir 'Assets\DeathlyLogo.png'
$IconPath    = Join-Path $ScriptDir 'Assets\DeathlyLauncher.ico'
$LauncherCs  = Join-Path $ScriptDir 'Launcher\DeathlyLauncher.cs'
$LauncherExe = Join-Path $ScriptDir 'DeathlyLauncher.exe'
$ScriptPath  = Join-Path $ScriptDir 'DeathlyLauncher.ps1'
$SetupCs     = Join-Path $ScriptDir 'Setup\DeathlyLauncherSetup.cs'
$SetupExe    = Join-Path $ScriptDir 'dist\DeathlyLauncher-Setup.exe'

# Icon sizes Windows asks for (title bar, taskbar, Explorer views).
$IconSizes = @(16, 24, 32, 48, 64, 256)

Add-Type -AssemblyName System.Drawing

# One icon frame: the logo on a rounded square, keeping its cream background.
# The part of the logo used depends on the size, as (left, top, side) fractions:
# 16 and 24 px zoom in on the skull and hat brim, the only detail still readable
# that small; 32 px and up show the whole drawing with the empty margin trimmed.
function New-IconFrame([System.Drawing.Image]$logo, [int]$size) {
    $box = if ($size -le 24) { @(0.20, 0.30, 0.56) } elseif ($size -le 32) { @(0.07, 0.07, 0.86) } else { @(0.04, 0.04, 0.92) }
    $sourceRect = New-Object System.Drawing.Rectangle([int]($logo.Width * $box[0]), [int]($logo.Height * $box[1]), [int]($logo.Width * $box[2]), [int]($logo.Height * $box[2]))

    $scaled = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($scaled)
    try {
        $g.InterpolationMode = 'HighQualityBicubic'
        $g.PixelOffsetMode = 'HighQuality'
        $g.DrawImage($logo, (New-Object System.Drawing.Rectangle(0, 0, $size, $size)), $sourceRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally { $g.Dispose() }

    # Filling a rounded path with the scaled logo gives smooth (anti-aliased)
    # corners, which clipping would not.
    $frame = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($frame)
    $brush = New-Object System.Drawing.TextureBrush($scaled)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    try {
        $g.SmoothingMode = 'AntiAlias'
        $g.Clear([System.Drawing.Color]::Transparent)
        [single]$d = [Math]::Max(4, $size * 0.36)   # corner diameter, ~18% radius
        [single]$far = $size - $d
        $path.AddArc([single]0, [single]0, $d, $d, [single]180, [single]90)
        $path.AddArc($far, [single]0, $d, $d, [single]270, [single]90)
        $path.AddArc($far, $far, $d, $d, [single]0, [single]90)
        $path.AddArc([single]0, $far, $d, $d, [single]90, [single]90)
        $path.CloseFigure()
        $g.FillPath($brush, $path)
    } finally {
        $path.Dispose(); $brush.Dispose(); $g.Dispose(); $scaled.Dispose()
    }
    return $frame
}

# An icon image in the classic BMP layout: 32-bit BGRA rows bottom-up, then an
# all-zero AND mask (transparency comes from the alpha channel).
function Get-DibIconBytes([System.Drawing.Bitmap]$bitmap) {
    $size = $bitmap.Width
    $stream = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter($stream)
    $writer.Write([UInt32]40); $writer.Write([Int32]$size); $writer.Write([Int32]($size * 2))
    $writer.Write([UInt16]1); $writer.Write([UInt16]32); $writer.Write([UInt32]0)
    $writer.Write([UInt32]0); $writer.Write([Int32]0); $writer.Write([Int32]0)
    $writer.Write([UInt32]0); $writer.Write([UInt32]0)

    $rect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
    $data = $bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $row = New-Object byte[] ($size * 4)
        for ($y = $size - 1; $y -ge 0; $y--) {
            [Runtime.InteropServices.Marshal]::Copy([IntPtr]($data.Scan0.ToInt64() + $y * $data.Stride), $row, 0, $size * 4)
            $writer.Write($row)
        }
    } finally { $bitmap.UnlockBits($data) }

    $maskRow = New-Object byte[] ([int][Math]::Ceiling($size / 32.0) * 4)
    for ($y = 0; $y -lt $size; $y++) { $writer.Write($maskRow) }
    $writer.Flush()
    return , $stream.ToArray()
}

function Write-IconFile([System.Drawing.Bitmap[]]$frames, [string]$path) {
    $images = New-Object 'System.Collections.Generic.List[byte[]]'
    foreach ($frame in $frames) {
        if ($frame.Width -ge 256) {
            # Large frames are stored as PNG, which every Windows since Vista reads.
            $png = New-Object IO.MemoryStream
            try { $frame.Save($png, [System.Drawing.Imaging.ImageFormat]::Png); $images.Add($png.ToArray()) } finally { $png.Dispose() }
        } else {
            $images.Add((Get-DibIconBytes $frame))
        }
    }

    $stream = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter($stream)
    $writer.Write([UInt16]0); $writer.Write([UInt16]1); $writer.Write([UInt16]$frames.Count)
    $offset = 6 + 16 * $frames.Count
    for ($i = 0; $i -lt $frames.Count; $i++) {
        $dimension = if ($frames[$i].Width -ge 256) { 0 } else { $frames[$i].Width }
        $writer.Write([byte]$dimension); $writer.Write([byte]$dimension)
        $writer.Write([byte]0); $writer.Write([byte]0)
        $writer.Write([UInt16]1); $writer.Write([UInt16]32)
        $writer.Write([UInt32]$images[$i].Length); $writer.Write([UInt32]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $writer.Write($image) }
    $writer.Flush()
    [IO.File]::WriteAllBytes($path, $stream.ToArray())
}

# The C# compiler that comes with .NET Framework 4.x: the 64-bit copy, or the
# 32-bit one on 32-bit Windows.
$Csc = @('Framework64', 'Framework') |
    ForEach-Object { Join-Path $env:WINDIR "Microsoft.NET\$_\v4.0.30319\csc.exe" } |
    Where-Object { Test-Path $_ } |
    Select-Object -First 1
if (-not $Csc) { throw "The C# compiler that comes with Windows (.NET Framework 4) was not found in $env:WINDIR\Microsoft.NET." }

foreach ($needed in $LogoPath, $LauncherCs, $ScriptPath, $SetupCs) {
    if (-not (Test-Path -LiteralPath $needed)) { throw "Missing file: $needed" }
}

# ---------- 0. Version ----------

# The one line "$LauncherVersion = '1.2.3'" in DeathlyLauncher.ps1.
$VersionLinePattern = "(?m)^\`$LauncherVersion = '([^']*)'"
$scriptText = [IO.File]::ReadAllText($ScriptPath)
if ($scriptText -notmatch $VersionLinePattern) { throw "DeathlyLauncher.ps1 has no `$LauncherVersion = '...' line to write the version into." }
$currentVersion = $Matches[1]
if ($Version) {
    $Version = $Version.Trim() -replace '^[vV]', ''
    if ($Version -notmatch '^\d{1,9}(\.\d{1,9}){0,3}$') { throw "-Version must be a number like 1.0.1, not '$Version'." }
    if ($Version -ne $currentVersion) {
        # Same encoding back (UTF-8 with BOM), which Windows PowerShell 5.1 needs
        # to read the script's non-ASCII characters correctly.
        # "$$" is a literal "$" in a .NET replacement.
        $scriptText = [regex]::Replace($scriptText, $VersionLinePattern, "`$`$LauncherVersion = '$Version'")
        [IO.File]::WriteAllText($ScriptPath, $scriptText, (New-Object Text.UTF8Encoding($true)))
    }
    $currentVersion = $Version
}
Write-Host "Version: $currentVersion"

# ---------- 1. Icon ----------
$logo = [System.Drawing.Image]::FromFile($LogoPath)
try {
    $frames = [System.Drawing.Bitmap[]]@(foreach ($size in $IconSizes) { New-IconFrame $logo $size })
    try {
        Write-IconFile $frames $IconPath
    } finally {
        foreach ($frame in $frames) { $frame.Dispose() }
    }
} finally { $logo.Dispose() }
Write-Host "Icon written: $IconPath ($($IconSizes -join ', ') px)"

# ---------- 2. DeathlyLauncher.exe ----------

& $Csc /nologo /target:winexe /optimize+ /platform:anycpu /reference:System.Windows.Forms.dll "/win32icon:$IconPath" "/out:$LauncherExe" $LauncherCs
if ($LASTEXITCODE -ne 0) { throw "Building DeathlyLauncher.exe failed with exit code $LASTEXITCODE" }
Write-Host "Launcher built: $LauncherExe"

# ---------- 3. dist\DeathlyLauncher-Setup.exe ----------

New-Item -ItemType Directory -Force -Path (Split-Path $SetupExe -Parent) | Out-Null
$resources = @(
    "/resource:$LauncherExe,DeathlyLauncher.exe",
    "/resource:$ScriptPath,DeathlyLauncher.ps1",
    "/resource:$LogoPath,DeathlyLogo.png",
    "/resource:$IconPath,DeathlyLauncher.ico"
)
& $Csc /nologo /target:winexe /optimize+ /platform:anycpu /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    "/win32icon:$IconPath" "/out:$SetupExe" @resources $SetupCs
if ($LASTEXITCODE -ne 0) { throw "Building the setup file failed with exit code $LASTEXITCODE" }
Write-Host "Setup file written: $SetupExe ($([int]((Get-Item $SetupExe).Length / 1KB)) KB, 4 files inside)"
Write-Host "To release it: a GitHub release tagged v$currentVersion with that file attached."
