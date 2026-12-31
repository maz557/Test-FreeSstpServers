@echo off
rem v16.8.0 launcher: normal server test (v16 engine) using the clipboard list.
rem Plain host lists such as Delta-Kronecker sstp_hosts.txt are supported.
rem After the test, the script shows the download results (fastest first) and
rem asks how many top confirmed servers to add (Enter = 3, 0-20; 0 adds none).
rem If the clipboard is invalid, the primary, VPN Gate, and final fallback
rem sources are tried in order, stopping at the first success, before the
rem interactive source prompt.

setlocal

net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Requesting Administrator rights...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-FreeSstpServers_v16_1.ps1" -UseClipboard -PortMode Non443 -MaxServers 30 -AddBestVpnCount -1 -PromptIpQuality
echo.
pause
