# Test-FreeSstpServers v16.9.0

> **Authorship.** I designed and tested this program; AI wrote the code under my direction. The behavior contract is documented in [the specification](docs/SPECIFICATION.md), and the [porting guide](docs/PORTING.md) plus the [AI porting prompt](docs/PORTING-PROMPT.md) explain how to reimplement it in other programming languages.

A safety-first PowerShell tool for Windows that discovers free SSTP VPN servers, proves that they actually carry traffic, measures real tunnel latency and download speed, and installs the best working endpoints as Windows VPN profiles. It can also audit and clean up existing SSTP profiles without guessing.

Version 16.9.0 builds on the combined v16.8.0 release (optional exit-IP
quality evaluation, optional IPv6/DNS leak checks, and an optional WPF
graphical interface over the same engine) and adds a two-phase GUI selection
flow: **Test new servers** now tests without installing anything, the table
shows only installable rows by default, and you choose servers with
checkboxes or **Select top N** before clicking **Install selected**. The new
opt-in `-InstallSelectionCsv` mode validates the chosen rows and adds only
those profiles. The IP-quality check remains off by default: nothing is sent
to a reputation provider unless you enable `-IpQualityCheck` (or answer yes
to the launcher prompt), and only the VPN exit IP — never your real baseline
IP — is sent. CLI ranking, the save-count prompt, and existing-profile
deletion safety rules are unchanged.

![Test-FreeSstpServers WPF GUI showing sample results](docs/images/gui-main-v16.9.0.png)

*The optional WPF GUI, shown with synthetic sample results loaded from a CSV.
Only eligible rows are shown by default; check rows manually or click
**Select top N**, then **Install selected**. The GUI runs the same PowerShell
engine; it never answers deletion prompts.*

---

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Modes](#modes)
- [How it works](#how-it-works)
- [Safety model](#safety-model)
- [Output files](#output-files)
- [Common commands](#common-commands)
- [Important parameters](#important-parameters)
- [Limitations and privacy](#limitations-and-privacy)
- [Repository layout](#repository-layout)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [License](#license)

---

## Features

- Fetches free SSTP endpoints from the ipspeed.info table, a VPN Gate mirror, a local HTML capture, the clipboard (including plain `host[:port]` lists), a saved CSV snapshot, or a plain host list.
- In the normal launchers, tries the clipboard first, then the primary list, the VPN Gate source, and the final plain host list before showing the interactive source prompt.
- Parses FQDN, IPv4, and bracketed IPv6 endpoints with optional non-443 ports.
- Merges duplicate endpoints, keeping the entry with the lower published PING.
- Filters by port (`All`, `443`, `Non443`) and shortlists by the source PING, then by uptime.
- If the last-resort fallback list is the only source and contains only port-443 endpoints, asks for explicit confirmation before continuing when `-PortMode Non443` would discard every entry.
- Creates a temporary per-user SSTP profile for each candidate and verifies that Windows stored the expected host and port before dialing.
- Dials with `rasdial`, verifies that the public IP actually changed, measures ICMP/TCP latency through the tunnel, and measures download speed through the tunnel.
- Reads the baseline through several public-IP services, diagnoses a missing or tunnel-owned IPv4 default route (including stale routes left by a Windows VPN profile), restores the direct path when possible, and rolls back unsuccessful route changes.
- Ranks results with normalized speed and latency scores (`Speed`, `Balanced`, or `Latency`), plus optional purity-aware modes (`Clean`, `BalancedClean`).
- Optionally evaluates the exit-IP quality (purity) of confirmed servers before you choose which to keep: country, ASN, organization, network type, proxy/VPN/Tor/hosting flags, and a 0–100 purity score with grade and evidence. The `Basic` provider needs no key; the `IPQS` provider uses your own IPQualityScore API key from the `SSTP_IPQS_API_KEY` environment variable. Results are cached locally (`-IpQualityCacheHours`, default 24). A high purity score does **not** make a free VPN operator trustworthy.
- Optionally checks for IPv6 and DNS leaks while each tunnel is connected (`-LeakCheck`). WebRTC leaks happen inside the browser and cannot be measured reliably from PowerShell.
- Ships an optional WPF graphical interface (see `gui/`) over the same engine and safety rules; the command line and launchers keep working unchanged. The GUI tests new servers in phase one (`-AddBestVpnCount 0`), filters to installable rows by default, lets you select rows manually or auto-select the top N with the current rank mode, and installs only your selection in phase two through the validated `-InstallSelectionCsv` mode.
- Shows the confirmed servers sorted by measured download speed, fastest first (or by `SelectionScore` in `Clean` / `BalancedClean` modes), then adds the top N to Windows as SSTP profiles named `<country> - <server host>` (non-443 endpoints keep a `-p<port>` suffix) and stores the username/password in the RAS phonebook. The normal launchers ask for N after the results (Enter = 3, valid 0-20, 0 adds nothing).
- Inventories existing per-user and AllUser VPN profiles, including duplicate-name and split-tunneling detection.
- Tests existing SSTP profiles with the same route, latency, and speed measurements, then produces an `ACCEPT` / `REJECT` / `INCONCLUSIVE` verdict.
- Retries an existing-profile dial once with the configured username and password when Windows returns RAS 645/691/649 on the stored credentials, instead of ending the test before the speed measurement.
- With `-VerifyExisting -KeepBestExisting`, ranks working profiles by measured download speed; press Enter to keep the three fastest, or type `ALL` / `TOP N`. Profiles without a usable speed sample, `INCONCLUSIVE` profiles, and skipped profiles are always kept.
- Removes rejected existing profiles, and any working profiles you explicitly choose not to retain, only after a summary table and an explicit uppercase `YES`; `-ReportOnly` never removes anything.
- Writes machine-readable CSV reports for every phase.

## Requirements

| Requirement | Details |
|---|---|
| Operating system | Windows 10 or Windows 11 |
| Shell | PowerShell 7 or newer (`pwsh.exe`) |
| Privileges | Administrator session (the script changes VPN profiles and RAS state) |
| Windows component | `VpnClient` PowerShell module (inbox) |
| Windows tools | `rasdial.exe` and `curl.exe` |
| Network | Access to the configured server-list sources and public-IP services |

`-Help` is the only mode that works without Administrator rights.

## Quick start

### Ready-to-run GUI package

Download `Test-FreeSstpServers-v16.9.0-win-x64.zip` from the
[latest GitHub Release](https://github.com/maz557/Test-FreeSstpServers/releases/latest),
extract it, and run `TestFreeSstpServers.Gui.exe` (the release also
publishes a `.sha256` checksum file next to the ZIP). The package is
self-contained for the GUI (no .NET Runtime installation is needed) and
includes the PowerShell engine, the legacy-name compatibility shim, the
launchers, and the documentation. The engine still requires **PowerShell 7**
and Administrator rights for operations that change VPN/RAS state.

The reference script uses the version-neutral name
`Test-FreeSstpServers.ps1`. A compatibility shim at the old
`Test-FreeSstpServers_v16_1.ps1` name forwards all arguments, so existing
shortcuts and scripts keep working.

### From the repository

```powershell
# 1. Open PowerShell 7 as Administrator and go to the repository folder.
cd C:\path\to\Test-FreeSstpServers

# 2. Read the full built-in help.
.\Test-FreeSstpServers.ps1 -Help

# 3. Inventory existing VPN profiles. Nothing is dialed or changed.
.\Test-FreeSstpServers.ps1 -ListExisting

# 4. Safest first maintenance run: test existing SSTP profiles, delete nothing.
.\Test-FreeSstpServers.ps1 -VerifyExisting -ReportOnly

# 5. Normal test: use the server list copied to the clipboard.
#    Plain host lists such as Delta-Kronecker sstp_hosts.txt are supported.
#    If the clipboard is empty or unusable, the primary list, VPN Gate, and
#    final plain host list are tried in order before the source prompt.
#    Non-443 ports only, at most 30 servers, install the best 3.
.\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 30 -AddBestVpnCount 3
```

On a fresh machine without a list to copy, the normal launcher falls back automatically. You can also run the script directly without `-UseClipboard`; it fetches the primary list immediately:

```powershell
.\Test-FreeSstpServers.ps1 -PortMode Non443 -MaxServers 10
```

The repository also includes double-click launchers that request elevation automatically:

| Launcher | What it does |
|---|---|
| `Run-Normal.cmd` | Clipboard list first (plain host lists supported); if it is unusable, tries the primary, VPN Gate, and final fallback sources in order; `Non443`, 30 servers; after the results, offers the optional exit-IP quality check (`-PromptIpQuality`), then asks for the top count (Enter = 3, valid 0-20) and installs those profiles directly (CLI flow) |
| `Run-ListExisting.cmd` | Inventory only; no dial, no change |
| `Run-ReportOnly.cmd` | Existing-profile test with `-ReportOnly` |
| `Run-ApplyRemovals.cmd` | Existing-profile test with speed-ranked `ALL` / `TOP N` retention (default `TOP 3`) and controlled removal after `YES` |

The normal launcher asks for the save count only after the test. It first shows the confirmed servers sorted by measured download speed, fastest first (or by `SelectionScore` in `Clean` / `BalancedClean` modes). Because it passes `-PromptIpQuality`, it also asks whether to run the opt-in exit-IP quality check before the save-count prompt; Enter means no. Press Enter at the count prompt to keep the default `3`, or enter a whole number from 0 through 20; `0` adds no profiles. An invalid value falls back to the default. The launcher passes `-AddBestVpnCount -1` to request this prompt. Direct script runs that pass `-AddBestVpnCount 0`-`20` do not prompt, so scheduled and other non-interactive runs keep their existing behavior.

The normal launcher also uses a fixed source fallback order. A valid clipboard list is authoritative and no network list is fetched. If the clipboard is empty or unusable, the script tries the primary `-Url` source, then the supplementary VPN Gate source, then the final plain host list, stopping at the first source that returns servers. The interactive `V` / `C` / `H` / `Q` prompt appears only if all of those sources fail.

## Modes

| Mode | Key parameters | What happens | Output |
|---|---|---|---|
| Help | `-Help` | Prints help and exits before environment checks | Console |
| Inventory | `-ListExisting` | Lists per-user and AllUser profiles; no dial | `sstp_existing_profiles_<ts>.csv` |
| Verify dry-run | `-VerifyExisting -ReportOnly` | Tests existing SSTP profiles; never deletes | `sstp_existing_profile_check_<ts>.csv` |
| Verify apply | `-VerifyExisting` | Tests, shows summary, asks for `YES`, removes rejected | CSV + removals |
| Verify + best | `-VerifyExisting -KeepBestExisting` | Tests, ranks working profiles by speed, keeps `TOP 3` by default (`ALL` / `TOP N` available), then asks for `YES` | CSV + removals |
| Prune + normal | `-PruneFirst` | Existing-profile phase, then the normal new-server run | Two CSVs |
| Prune dry-run | `-PruneFirst -ReportOnly` | Existing-profile phase without deletion, then normal run | Two CSVs |
| List only | `-ListOnly` | Fetch, filter, sort, save snapshot, exit | `sstp_server_list_<ts>.csv` |
| Snapshot test | `-ServerListCsv <path>` | Test a saved snapshot; no web fetch | Results CSV |
| Selection install | `-InstallSelectionCsv <path>` | Validate selected confirmed rows from a results CSV and add only those profiles; no test is run | Console |
| Clipboard | `-UseClipboard` | Clipboard (HTML, VPN Gate text, or plain host list); primary/extra/final only if the clipboard is unusable | Results CSV |
| Extra only | `-ExtraSourceOnly` | VPN Gate source only | Results CSV |
| Final only | `-FinalFallbackOnly` | Plain host list only | Results CSV |
| Normal | no special mode | Primary + supplementary sources | Results CSV + new profiles |

Mode precedence is fixed:

1. `-Help`
2. Parameter-combination validation
3. Environment checks
4. `-ListExisting`
5. `-VerifyExisting` or `-PruneFirst`
6. Normal new-server run

## How it works

```text
Sources (HTTP / HTML / clipboard / CSV / plain list)
        |
        v
Parse and normalize  ->  merge by host:port  ->  port filter
        |
        v
Sort by source PING (ascending, unknown last), then uptime (descending)
        |
        v
PriorityServer  ->  save snapshot  ->  MaxServers
        |
        v
For each server (strictly one VPN at a time):
  TCP probe -> temporary SSTP profile -> verify stored host/port
  -> rasdial -> public-IP comparison -> tunnel latency
  -> tunnel download -> classify -> remove temporary profile
        |
        v
Score -> results CSV -> download-sorted table -> save-count prompt -> add top N profiles
```

Every candidate is tested serially. Parallel VPN dials would make public-IP comparisons meaningless and could corrupt shared Windows RAS state.

## Safety model

The tool changes Windows VPN configuration, so the following rules are non-negotiable:

- **Explicit consent for deletion.** Existing profiles are removed only after the summary table and an exact uppercase `YES`. Pressing Enter, `yes`, `Yes`, or `Y` keeps every profile.
- **Working-profile retention is explicit.** With `-KeepBestExisting`, only `ACCEPT` profiles with a real download-speed sample are ranked. `INCONCLUSIVE`, skipped, non-SSTP, and no-speed profiles are always kept. Removing a working profile requires selecting `TOP N` (or pressing Enter for the default `TOP 3`) and then typing the final exact `YES`.
- **Report-only never deletes.** `-ReportOnly` is the recommended first maintenance run.
- **Uncertain means keep.** Any `INCONCLUSIVE` verdict maps to `KEEP`. Local RAS errors, credential rejections, split tunneling, duplicate names, and unparseable addresses are never grounds for deletion.
- **Scope fidelity.** A profile is removed only from the phonebook scope that was tested (`User` or `AllUser`). The tool never falls back to the other scope.
- **Disconnect before delete.** A connected profile is never removed. The tool first disconnects it and confirms the state.
- **Temporary profiles are cleaned up in `finally`.** If cleanup cannot confirm disconnection, later VPN dials are paused to avoid contaminating results.
- **Route repair is bounded and reversible.** Automatic route changes run only when no public IP is readable. The tool verifies the direct path afterward and restores the previous route layout if the repair still fails. Route repair never deletes a VPN profile.
- **Only confirmed servers are installed.** New profiles are added only for `WORKING_TUNNEL_AND_INTERNET` results.
- **No silent success.** After adding a profile, the tool verifies the stored address, port, tunnel type, and `RememberCredential` flag.

## Output files

All files are written next to the script unless `-OutputCsv` is supplied. Timestamps use `yyyyMMdd_HHmmss`.

| File | Columns | When |
|---|---:|---|
| `sstp_server_list_<ts>.csv` | 8 | Normal run, after port filter/sort/Priority, before `MaxServers` |
| `sstp_test_results_<ts>.csv` | 61 | End of the new-server run |
| `sstp_existing_profile_check_<ts>.csv` | 63 | End of the existing-profile phase |
| `sstp_existing_profiles_<ts>.csv` | 7 | `-ListExisting` |

The exact column names and order are part of the compatibility contract. In
v16.8.0 the 18 exit-IP quality and leak columns (`ExitIp` through `DnsLeakStatus`) are appended after the previous columns, so existing
column positions do not move. Selection CSVs use the same 61-column new-server
schema (a filtered copy of a results CSV). See [docs/SPECIFICATION.md](docs/SPECIFICATION.md#9-ranking-profile-creation-and-csv-schemas).

New Windows profiles are named `<country> - <server host>`; non-443 endpoints keep the `-p<port>` suffix. If the source provides no country, the prefix is `Unknown`.

> The CSV files can contain public IP addresses observed during testing. Review them before sharing.

## Common commands

```powershell
# Fetch and save a snapshot without testing anything.
.\Test-FreeSstpServers.ps1 -UseClipboard -ListOnly

# Re-test a saved snapshot without downloading the list again.
.\Test-FreeSstpServers.ps1 -ServerListCsv .\sstp_server_list_20261105_065304.csv -MaxServers 5 -AddBestVpnCount 0

# Test only VPN Gate endpoints.
.\Test-FreeSstpServers.ps1 -ExtraSourceOnly -PortMode Non443 -MaxServers 30

# Test only the plain Delta-Kronecker host list.
.\Test-FreeSstpServers.ps1 -FinalFallbackOnly -PortMode All -MaxServers 30

# Longer run: three download samples, speed-first ranking, add five profiles.
.\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 10 -RankMode Speed -SpeedSamples 3 -AddBestVpnCount 5

# Try SSTP even when the TCP probe times out (but not when it is refused).
.\Test-FreeSstpServers.ps1 -UseClipboard -TrySstpAfterTcpTimeout -MaxServers 10

# Existing-profile maintenance with the conservative removal policy.
.\Test-FreeSstpServers.ps1 -VerifyExisting -ExistingRemovalMode Conservative

# Rank working profiles by measured speed; press Enter for TOP 3 or type ALL/TOP N.
.\Test-FreeSstpServers.ps1 -VerifyExisting -KeepBestExisting

# Also evaluate exit-IP purity (Basic provider, no key) and rank by speed + purity.
.\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 30 -IpQualityCheck -RankMode BalancedClean

# IPQS provider with your own key, plus IPv6/DNS leak checks.
$env:SSTP_IPQS_API_KEY = '<your key>'
.\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 30 -IpQualityCheck -IpQualityProvider IPQS -LeakCheck

# Two-phase install: test first, then install only the selected confirmed rows.
.\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 30 -AddBestVpnCount 0
.\Test-FreeSstpServers.ps1 -InstallSelectionCsv .\my-selection.csv
```

> The default final fallback list publishes only port-443 endpoints. If `-PortMode Non443` would discard all of them, the script asks for confirmation before continuing with port 443 for that last-resort run.

## Important parameters

| Parameter | Default | Purpose |
|---|---|---|
| `-Url` | `https://ipspeed.info/free-sstp.php` | Primary list page |
| `-ExtraSourceUrl` | VPN Gate mirror | One or more supplementary sources |
| `-UseClipboard` | off | Read the list from the clipboard; supports HTML tables, VPN Gate text, and plain `host[:port]` lists. A usable list is authoritative; otherwise the primary, supplementary, and final sources are tried in order, stopping at the first success. |
| `-ServerListCsv` | empty | Reuse a saved snapshot; no web fetch |
| `-InstallSelectionCsv` | empty | Standalone install mode: add only the selected confirmed rows from a selection CSV (each must have Status `WORKING_TUNNEL_AND_INTERNET` and a usable DownloadMbps; `-MinPurityScore` is enforced when set). Invalid rows abort the whole batch before any profile is added. |
| `-PortMode` / `-PortFilter` | `All` | `All`, `443`, or `Non443` |
| `-MaxServers` | `0` (all) | Test only the first N candidates after sorting |
| `-PriorityServer` | empty | Move one `host[:port]` to the front |
| `-ConnectTimeoutSec` | `150` | Maximum time for one SSTP dial |
| `-SpeedSamples` | `1` | Download samples per server (1–5) |
| `-SpeedDownloadBytes` | `10000000` | Bytes requested per sample |
| `-RankMode` | `Balanced` | `Speed`, `Balanced` (70/30), `Latency`, `Clean` (purity only), or `BalancedClean` (50% speed, 20% latency, 30% purity) |
| `-IpQualityCheck` | off | Evaluate exit-IP purity for confirmed servers; opt-in only |
| `-IpQualityProvider` | `Basic` | `Basic` (no key) or `IPQS` (your own key in `SSTP_IPQS_API_KEY`) |
| `-IpQualityTopN` | `10` | Check only the top N confirmed servers |
| `-MinPurityScore` | `0` | Warn/filter below this purity score at final selection; `0` disables |
| `-LeakCheck` | off | Check IPv6 and DNS leaks while each tunnel is connected |
| `-IpQualityCacheHours` | `24` | Local cache lifetime for exit-IP quality results |
| `-PromptIpQuality` | off | Ask after the results whether to run the IP-quality check (used by launchers) |
| `-AddBestVpnCount` | `3` | Number of fastest confirmed servers to install; `0` disables, `-1` asks after the download results. The normal launchers use `-1`. |
| `-VerifyExisting` | off | Standalone existing-profile verification |
| `-KeepBestExisting` | off | With `-VerifyExisting`, rank working profiles by speed and keep `TOP 3` by default (`ALL` / `TOP N` available) |
| `-PruneFirst` | off | Verify existing profiles, then run normally |
| `-ReportOnly` | off | Never delete during the existing-profile phase |
| `-ListExisting` | off | Inventory only |
| `-ExistingRemovalMode` | `Balanced` | `Balanced` or `Conservative` |
| `-Help` | off | Show help and exit |

All 50 parameters, their ranges, defaults, and validation rules are documented in [docs/SPECIFICATION.md](docs/SPECIFICATION.md#5-command-line-interface).

## Limitations and privacy

- **Windows only.** The tool depends on the Windows `VpnClient` module, `rasdial.exe`, and the RAS phonebook.
- **Free servers are untrusted.** A working tunnel does not make the operator trustworthy. Do not send sensitive traffic through a free VPN.
- **Measurements are point-in-time.** Speed and latency are observed during this run, not guaranteed long-term values. A single sample can be noisy; use `-SpeedSamples 2` or `3` when speed-ranked retention will decide which profiles to keep.
- **One VPN at a time.** Do not run two instances of the tool concurrently.
- **Default credentials.** `-Username` and `-Password` default to `vpn` / `vpn`, the public test credentials used by VPN Gate. Change them if your provider requires different credentials. Credentials are stored in the per-user RAS phonebook for profiles the tool creates; they are never written to CSV files.
- **Network endpoints contacted.** The tool may contact the configured server-list sources, `r.jina.ai` (readable-text mirror), `api.ipify.org`, `checkip.amazonaws.com`, `icanhazip.com`, `ifconfig.me`, `ident.me`, `api64.ipify.org`, `speed.cloudflare.com`, Google connectivity endpoints, Microsoft connectivity endpoints, and `example.com`. Only with `-IpQualityCheck` (or an explicit yes to `-PromptIpQuality`) does it also contact the selected reputation provider (`Basic`: ip-api.com over HTTP; `IPQS`: IPQualityScore over HTTPS) with the VPN **exit** IP address — never your real baseline IP. See [SECURITY.md](SECURITY.md).
- **Purity is relative.** Most free SSTP exits are known VPN/datacenter addresses, so low purity scores are common. The score helps compare servers; it is not a safety guarantee and never, by itself, deletes an existing profile. Insufficient evidence is reported as `INCONCLUSIVE`, not as safe.
- **Leak statuses are observations, not guarantees.** DNS status compares the configured IPv4 resolvers seen at baseline with those visible while the tunnel is connected; a shared address is reported as `DNS_LEAK_SUSPECTED` even when traffic may still use the tunnel, and a missing resolver list is `UNKNOWN`. `NO_BASELINE_IPV6` and `NO_BASELINE_RESOLVER_SEEN` do not prove the absence of a leak, and WebRTC leaks are outside the scope of a PowerShell test.
- **No warranty.** Use at your own risk and only with authorization on the machine you are testing.

## Repository layout

```text
.
├── Test-FreeSstpServers.ps1         Reference implementation (version-neutral name)
├── Test-FreeSstpServers_v16_1.ps1   Legacy-name compatibility shim
├── gui/                             Optional WPF graphical interface
├── tests/                           Pester tests (pure helpers, mocked providers)
├── tools/Package-Release.ps1        Builds the portable release ZIP locally
├── .github/workflows/ci.yml         PSScriptAnalyzer + Pester + GUI build/publish on Windows
├── Run-Normal.cmd                   Elevated normal-run launcher
├── Run-ListExisting.cmd             Elevated inventory launcher
├── Run-ReportOnly.cmd               Elevated report-only launcher
├── Run-ApplyRemovals.cmd            Elevated removal + top-N retention launcher
├── docs/
│   ├── images/gui-main-v16.9.0.png  GUI screenshot (synthetic sample data)
│   ├── SPECIFICATION.md             Normative reimplementation specification
│   ├── PORTING.md                   Porting guide and API mapping
│   ├── PORTING-PROMPT.md            Ready-to-use AI prompt for ports
│   └── TESTING.md                   Test strategy and acceptance criteria
├── CONTRIBUTING.md
├── SECURITY.md
├── CHANGELOG.md
├── LICENSE
└── README.md
```

## Documentation

- [Specification](docs/SPECIFICATION.md) — behavior contract, status matrices, CSV schemas, safety rules.
- [Porting guide](docs/PORTING.md) — C#, Go, Rust, and Python options; PowerShell-to-Win32 mapping.
- [AI porting prompt](docs/PORTING-PROMPT.md) — copy-paste brief and phase plan for generating a port in another language.
- [Testing guide](docs/TESTING.md) — unit, integration, fault-injection, and golden-CSV tests.
- [Security policy](SECURITY.md) — reporting and operational risks.
- [Changelog](CHANGELOG.md) — release history.

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Changes that alter status strings, CSV columns, safety rules, or default behavior need an explicit compatibility discussion. Please do not include real credentials, public IP addresses, or personal profile names in issues or test fixtures.

## License

MIT. See [LICENSE](LICENSE).

---

**Disclaimer:** This project is not affiliated with ipspeed.info, VPN Gate, Cloudflare, or any VPN provider. It is an automation and measurement tool, not a VPN service. Respect the terms of service of every source you query and every network you use.
