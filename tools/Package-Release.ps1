#requires -Version 7.0
<#
.SYNOPSIS
Builds the portable Windows release package for Test-FreeSstpServers.

.DESCRIPTION
Publishes the WPF GUI as a self-contained single-file executable (no .NET
Runtime installation needed on the target machine) and puts it next to the
PowerShell engine, the legacy-name compatibility shim, the .cmd launchers, and
the documentation. The script engine still requires PowerShell 7 and
Administrator rights for VPN/RAS changes.

.PARAMETER Version
Version label placed in the zip file name. Defaults to 16.9.0.

.PARAMETER OutputDirectory
Directory that receives the staging folder and the zip. Defaults to artifacts
next to the repository root.

.PARAMETER SkipPublish
Reuse the executable already present in the staging folder instead of running
dotnet publish again (useful for offline rebuilds of the zip).

.EXAMPLE
pwsh -NoProfile -File .\tools\Package-Release.ps1
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[0-9]+(\.[0-9]+){1,3}$')]
    [string]$Version = '16.9.0',

    [string]$OutputDirectory = '',

    [switch]$SkipPublish
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $repoRoot 'artifacts'
}
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
$stageName = "Test-FreeSstpServers-v$Version-win-x64"
$stage = Join-Path $OutputDirectory $stageName
$zipPath = Join-Path $OutputDirectory "$stageName.zip"
$exeName = 'TestFreeSstpServers.Gui.exe'

$rootFiles = @(
    'Test-FreeSstpServers.ps1'
    'Test-FreeSstpServers_v16_1.ps1'
    'Run-Normal.cmd'
    'Run-ListExisting.cmd'
    'Run-ReportOnly.cmd'
    'Run-ApplyRemovals.cmd'
    'README.md'
    'CHANGELOG.md'
    'SECURITY.md'
    'LICENSE'
)
foreach ($name in $rootFiles) {
    $path = Join-Path $repoRoot $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required release file is missing: $name"
    }
}

New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

if (-not $SkipPublish) {
    if (Test-Path -LiteralPath $stage) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
    if (-not $dotnet) {
        $defaultDotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
        if (Test-Path -LiteralPath $defaultDotnet) { $dotnet = Get-Item -LiteralPath $defaultDotnet }
        else { throw 'The .NET 8 SDK (dotnet) was not found. Install it or pass -SkipPublish with an existing build.' }
    }
    $dotnetPath = if ($dotnet.Source) { $dotnet.Source } else { $dotnet.FullName }
    $project = Join-Path $repoRoot 'gui\TestFreeSstpServers.Gui.csproj'
    & $dotnetPath publish $project -c Release -r win-x64 --self-contained true `
        -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
        -p:EnableCompressionInSingleFile=true -p:DebugType=None -p:DebugSymbols=false `
        -o $stage --nologo
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet publish failed with exit code $LASTEXITCODE"
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $stage $exeName) -PathType Leaf)) {
    throw "$exeName is missing from the staging folder. Run without -SkipPublish."
}
New-Item -ItemType Directory -Path $stage -Force | Out-Null

# Keep only the published executable at the package root (a prior publish
# could have left stale files); the extra files are copied below.
Get-ChildItem -LiteralPath $stage -File | Where-Object { $_.Name -ne $exeName } |
    Remove-Item -Force

foreach ($name in $rootFiles) {
    Copy-Item -LiteralPath (Join-Path $repoRoot $name) -Destination (Join-Path $stage $name) -Force
}
foreach ($dir in @('docs', 'gui')) {
    $target = Join-Path $stage $dir
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $repoRoot $dir) -Recurse -File |
        Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | ForEach-Object {
            $relative = $_.FullName.Substring((Join-Path $repoRoot $dir).Length + 1)
            $destination = Join-Path $target $relative
            $parent = Split-Path -Parent $destination
            if (-not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            Copy-Item -LiteralPath $_.FullName -Destination $destination -Force
        }
}

$packageText = @"
Test-FreeSstpServers v$Version - portable Windows package
=========================================================

Run:  $exeName

The GUI is self-contained: no .NET Runtime installation is needed.
The engine still requires PowerShell 7 (pwsh.exe) and Administrator rights
for operations that change Windows VPN/RAS state.

Test-FreeSstpServers.ps1 is the reference script. The old file name
Test-FreeSstpServers_v16_1.ps1 is a compatibility shim that forwards all
arguments, so existing shortcuts keep working.

Command line (PowerShell 7 as Administrator):
  .\Test-FreeSstpServers.ps1 -Help
  .\Run-Normal.cmd
  .\Run-ListExisting.cmd
  .\Run-ReportOnly.cmd
  .\Run-ApplyRemovals.cmd

Nothing is deleted without typing the exact uppercase YES in the console.
See README.md and docs/ for details.
"@
Set-Content -LiteralPath (Join-Path $stage 'PACKAGE.txt') -Value $packageText -Encoding utf8NoBOM

# Build the ZIP so that every entry carries its own mtime and the archive is
# deterministic for the same inputs (Compress-Archive on PowerShell 7 does not
# keep a stable entry timestamp).
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stageFull = (Resolve-Path -LiteralPath $stage).Path
$files = Get-ChildItem -LiteralPath $stage -Recurse -File | Sort-Object FullName
$archive = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($stageFull.Length + 1).Replace('\', '/')
        $entry = $archive.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
        $entry.LastWriteTime = [DateTimeOffset]$file.LastWriteTime
        $from = [System.IO.File]::OpenRead($file.FullName)
        $to = $entry.Open()
        try { $from.CopyTo($to) } finally { $to.Dispose(); $from.Dispose() }
    }
} finally {
    $archive.Dispose()
}
if (-not (Test-Path -LiteralPath $zipPath)) {
    throw "Failed to create $zipPath"
}
$zip = Get-Item -LiteralPath $zipPath
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
$shaPath = "$zipPath.sha256"
Set-Content -LiteralPath $shaPath -Value ("{0}  {1}" -f $hash, $zip.Name) -Encoding ascii
Write-Host ("PACKAGE_CREATED={0}" -f $zip.FullName)
Write-Host ("PACKAGE_BYTES={0}" -f $zip.Length)
Write-Host ("PACKAGE_SHA256={0}" -f $hash)
Write-Host ("PACKAGE_SHA256_FILE={0}" -f $shaPath)
