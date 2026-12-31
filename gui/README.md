# Test-FreeSstpServers GUI (WPF)

A Windows desktop front-end for the existing PowerShell engine
(`Test-FreeSstpServers_v16_1.ps1`). The GUI does not reimplement any network
logic: it collects settings, launches the script with PowerShell 7, streams
its output into a log pane, and loads the newest results CSV into a sortable
table. The command line and the `.cmd` launchers keep working unchanged.

> **Status:** verified to build with the .NET 8 SDK (Release, 0 warnings,
> 0 errors) and smoke-tested (launched, responsive window, clean exit with
> code 0). CI builds the GUI on Windows; it does not run interactive GUI
> workflows. Full end-to-end VPN actions still need manual testing on a
> Windows VM as described in `docs/TESTING.md`.

## Requirements

- Windows 10/11 x64
- .NET 8 SDK (to build) / .NET 8 Desktop Runtime (to run a framework-dependent build)
- PowerShell 7 (`pwsh.exe`) — the script's own requirement
- Administrator rights for operations that change VPN/RAS state (the GUI
  starts unelevated and offers to relaunch itself elevated when needed)

## Build

```powershell
cd gui
dotnet build -c Release
```

Self-contained single-file publish (no runtime install needed on the target):

```powershell
dotnet publish -c Release -r win-x64 --self-contained true `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true
```

The `System.Security.Cryptography.ProtectedData` package (DPAPI) is restored
from NuGet during build.

## Run

Place the GUI executable next to `Test-FreeSstpServers_v16_1.ps1` (or one/two
folders below it), or set the script path under **Advanced**. PowerShell 7 is
auto-detected in `Program Files\PowerShell\7`; override under **Advanced** if
needed.

## What it does

- Four actions: test new servers, verify existing profiles, report only
  (never deletes), list existing profiles.
- Common settings as a form: source, port mode, max servers, rank mode
  (including `Clean` / `BalancedClean`), save count, optional exit-IP quality
  check with provider selection, optional IPv6/DNS leak check.
- Advanced expander: script/PowerShell paths, IP-quality top-N and minimum
  purity, speed samples, connect timeout, extra script arguments.
- Live log, cancel (terminates the script process tree), and a results table
  loaded from the newest `sstp_test_results_*.csv` /
  `sstp_existing_profile_check_*.csv` / `sstp_existing_profiles_*.csv`,
  with sortable download, latency, exit IP, purity score/grade, network type,
  flags and leak-status columns, row checkboxes, and a detail pane showing
  every CSV field of the selected row.
- English-only UI.
- Settings persist in `%LOCALAPPDATA%\TestFreeSstpServers\gui-settings.json`.
  The IPQS API key is stored separately, encrypted with Windows DPAPI for the
  current user, and is passed to the script only via the
  `SSTP_IPQS_API_KEY` environment variable — never on the command line, in
  the log, or in CSV files.

## Safety model

- The GUI **never answers the script's deletion confirmation**. The
  removal-capable "verify existing" workflow first requires typing `YES` in
  a GUI dialog, then runs in a visible console window where the script shows
  its summary and the user types `YES` themselves. Nothing is deleted by the
  GUI.
- "Report only" is a separate action and maps to `-VerifyExisting -ReportOnly`.
- IP-quality checking is opt-in and off by default; only confirmed servers'
  exit IPs are sent to the selected provider, never the user's real IP.

## Integration assumptions

- Script parameters `-IpQualityCheck`, `-IpQualityProvider`, `-IpQualityTopN`,
  `-MinPurityScore`, `-LeakCheck` and rank modes `Clean` / `BalancedClean`
  are the v16.8.0 script options. Against an older script, enabling those
  options (or choosing those rank modes) makes PowerShell report an unknown
  parameter in the log; everything else works.
- Results are read from CSV files written next to the script (the script's
  current behavior) or the GUI's working directory.
- Elevation relaunches the GUI itself as Administrator so stdout/stderr can
  still be captured; the removal workflow deliberately uses a separate
  visible console instead of redirected output.
