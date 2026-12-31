# Test-FreeSstpServers GUI (WPF)

![Test-FreeSstpServers WPF GUI showing sample results](../docs/images/gui-main-v16.9.0.png)

A Windows desktop front-end for the existing PowerShell engine
(`Test-FreeSstpServers.ps1`). The GUI does not reimplement any network
logic: it collects settings, launches the script with PowerShell 7, streams
its output into a log pane, and loads the newest results CSV into a sortable
table. New-server testing is two-phase: **Test new servers** tests without
installing anything, then you choose eligible rows with checkboxes or
**Select top N** and click **Install selected**. The command line and the
`.cmd` launchers keep working unchanged.

> **Status:** verified to build with the .NET 8 SDK (Release, 0 warnings,
> 0 errors), published as a self-contained single-file executable, and
> smoke-tested (launched, responsive window, clean exit with code 0; the
> selection bar was exercised with UI Automation: "3 selected of 7 eligible"
> and the install button enabled). CI builds and publishes the GUI on
> Windows; it does not run interactive GUI workflows. Full end-to-end VPN
> actions still need manual testing on a Windows VM as described in
> `docs/TESTING.md`.

## Requirements

- Windows 10/11 x64
- Self-contained release package: no .NET installation needed
- Repository build: .NET 8 SDK to build/publish; .NET 8 Desktop Runtime to
  run a framework-dependent build
- PowerShell 7 (`pwsh.exe`) - the script's own requirement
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
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
  -p:EnableCompressionInSingleFile=true -p:DebugType=None -p:DebugSymbols=false `
  -o ..\artifacts\gui
```

Or build the whole portable package (GUI executable, script, shim, launchers,
and docs) from the repository root:

```powershell
pwsh -NoProfile -File .\tools\Package-Release.ps1
```

The resulting ZIP is written to `artifacts/Test-FreeSstpServers-v16.9.0-win-x64.zip`.

The `System.Security.Cryptography.ProtectedData` package (DPAPI) is restored
from NuGet during build. The portable release package
`Test-FreeSstpServers-v16.9.0-win-x64.zip` puts this executable next to
`Test-FreeSstpServers.ps1`, the compatibility shim, the launchers, and the
documentation.

## Run

Place the GUI executable next to `Test-FreeSstpServers.ps1` (or one/two
folders below it), or set the script path under **Advanced**. PowerShell 7 is
auto-detected in `Program Files\PowerShell\7`; override under **Advanced** if
needed.

## What it does

- Actions: **Test new servers** (tests only, `-AddBestVpnCount 0`),
  **Verify existing profiles**, **Report only (never deletes)**,
  **List existing profiles**, and **Install selected** in the results bar.
- Common settings as a form: source, port mode, max servers, rank mode
  (including `Clean` / `BalancedClean`), **Auto-select top N eligible**
  (0-20), optional exit-IP quality check with provider selection, optional
  IPv6/DNS leak check.
- Advanced expander: script/PowerShell paths, IP-quality top-N and minimum
  purity, speed samples, connect timeout, extra script arguments.
- On startup, the newest matching results CSV in the script folder or
  working directory is loaded automatically, with the first row selected.
- Live log, cancel (terminates the script process tree), and a results table
  loaded from the newest `sstp_test_results_*.csv` /
  `sstp_existing_profile_check_*.csv` / `sstp_existing_profiles_*.csv`,
  with sortable download, latency, exit IP, purity score/grade, network type,
  flags and leak-status columns, and a detail pane showing the eligibility
  reason and every CSV field of the selected row.
- **Selection flow:** **Only installable** is checked by default, hiding
  failed or unconfirmed rows while keeping them in the CSV/log. A row is
  installable only when it is a new-server result with Status
  `WORKING_TUNNEL_AND_INTERNET` and a usable `DownloadMbps` (and meets the
  current `MinPurityScore` when the quality check is enabled). Ineligible
  rows are dimmed, their **Pick** checkbox is disabled, and the tooltip shows
  the reason. **Select top N** clears the selection and ticks the top N
  eligible rows using the current rank mode and Auto-select N (download
  descending; `SelectionScore` descending in `Clean` / `BalancedClean`,
  matching the CLI order). You can also tick or untick individual rows.
  **Clear selection** resets the picks. **Install selected** writes a
  temporary selection CSV and runs `-InstallSelectionCsv`; the script
  revalidates every row before adding profiles.
- Hidden runs (Test new servers, Report only, List existing, Install selected)
  set `SSTP_NON_INTERACTIVE=1` so the script never waits on an invisible
  `Read-Host`: it uses safe defaults or stops with a clear message in the log
  (for example, disconnect active VPNs or fix the internet connection before
  retrying). The removal-capable Verify existing action keeps its visible
  console for interactive confirmations.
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
- **Install selected** only passes eligible selected rows to the script. The
  script independently validates the selection CSV (confirmed status,
  usable download, optional purity threshold); any invalid row aborts the
  whole batch before a profile is added, and existing duplicate profiles are
  skipped.

## Integration assumptions

- Script parameters `-IpQualityCheck`, `-IpQualityProvider`, `-IpQualityTopN`,
  `-MinPurityScore`, `-LeakCheck`, `-InstallSelectionCsv` and rank modes
  `Clean` / `BalancedClean` are the v16.9.0 script options. Against an
  older script, using those options (or choosing those rank modes) makes
  PowerShell report an unknown parameter in the log; testing/verification
  without them still works.
- Results are read from CSV files written next to the script (the script's
  current behavior) or the GUI's working directory.
- Elevation relaunches the GUI itself as Administrator so stdout/stderr can
  still be captured; the removal workflow deliberately uses a separate
  visible console instead of redirected output.
