#requires -Version 7.0
# Compatibility shim for shortcuts, scripts, and launchers written for the
# pre-16.8.0 file name. New code should call Test-FreeSstpServers.ps1 directly.
$target = Join-Path $PSScriptRoot 'Test-FreeSstpServers.ps1'
& $target @args
exit $LASTEXITCODE
