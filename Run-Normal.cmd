@echo off
rem Normal server test using only the clipboard list (v16 engine).
rem Plain host lists such as Delta-Kronecker sstp_hosts.txt are supported.
rem After elevation, asks how many top confirmed servers to add (0-20, default 3).

setlocal EnableDelayedExpansion

net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Requesting Administrator rights...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

set "BEST_COUNT=3"
set /p "BEST_COUNT=Number of top servers to add to Windows VPN (0-20) [default 3]: "
if not defined BEST_COUNT set "BEST_COUNT=3"
echo(!BEST_COUNT!| findstr /r /x "[0-9] 1[0-9] 20" >nul
if errorlevel 1 (
  echo Invalid count "!BEST_COUNT!". Using the default 3.
  set "BEST_COUNT=3"
)

pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-FreeSstpServers_v16_1.ps1" -UseClipboard -NoExtraSource -PortMode Non443 -MaxServers 30 -AddBestVpnCount !BEST_COUNT!
echo.
pause
