# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
semantic versioning for its public releases.

## [16.9.0] - 2026-12-31

Two-phase selection and validated selected-server installation. The CLI
default behavior and the 42-parameter baseline are preserved.

### Added

- New standalone opt-in mode `-InstallSelectionCsv <path>`: installs only
  the rows in a selection CSV without fetching or testing any server. Before
  adding any profile, every row is validated: `Host`, `Port`, `Status` and
  `DownloadMbps` must be present, Status must be
  `WORKING_TUNNEL_AND_INTERNET`, DownloadMbps must be a usable positive
  number, and `-MinPurityScore` is enforced when above 0. Any invalid row
  aborts the whole batch; duplicate host:port rows are merged and existing
  Windows profiles are skipped. Profile naming, credentials and verification
  match the normal install path.
- GUI two-phase selection flow: **Test new servers** now tests only
  (`-AddBestVpnCount 0`). The results bar adds **Only installable** (checked
  by default), **Select top N**, **Clear selection**, **Install selected**,
  and a selection counter. Only rows with confirmed status and a usable
  download are eligible; ineligible rows are dimmed, disabled, filtered out
  by default, and explain why in the tooltip/details. `Select top N` follows
  the current rank mode and Auto-select N, matching the CLI order
  (download descending; `SelectionScore` descending in `Clean` /
  `BalancedClean`). Rows can also be ticked manually.
- Four new Pester tests for selection CSV validation (confirmed row
  normalization, non-confirmed rejection, missing download rejection,
  MinPurityScore and duplicate handling), for 45 tests total.

### Changed

- The GUI label "Save best N profiles" is now **Auto-select top N eligible**;
  it drives the Select top N button instead of installing during the test.
- The reference script now has 50 parameters (49 in v16.8.0); `-Help` reports
  version v16.9.0.
- The portable package is now `Test-FreeSstpServers-v16.9.0-win-x64.zip`.

## [16.8.0] - 2026-12-31

Combined release: exit-IP quality evaluation, leak checks, and an optional
graphical interface. The default behavior is unchanged — every new network
check is opt-in.

### Added

- Optional exit-IP quality (purity) evaluation for confirmed servers,
  shown before the save-count choice: `-IpQualityCheck`,
  `-IpQualityProvider Basic|IPQS`, `-IpQualityTopN` (default 10),
  `-MinPurityScore`, `-IpQualityCacheHours` (default 24), and
  `-PromptIpQuality` for the launchers. Only the VPN exit IP is sent to the
  selected reputation provider; the real baseline IP never is. The `Basic`
  provider needs no key and is labeled a basic estimate; `IPQS` uses the
  user's own IPQualityScore key from the `SSTP_IPQS_API_KEY` environment
  variable, which is never written to CSV or logs.
- Purity score 0–100 (higher is cleaner) with grade (`A+`–`F`), country,
  ASN, organization, network type, proxy/VPN/Tor/hosting flags, fraud score
  (IPQS), provider name, and evidence. Insufficient evidence is
  `INCONCLUSIVE`, never silently safe.
- `-RankMode Clean` and `-RankMode BalancedClean` (50% speed, 20% latency,
  30% purity). Existing rank modes are unchanged.
- Optional `-LeakCheck`: IPv6 and DNS leak status measured while each
  tunnel is connected, in both the new-server and existing-profile phases.
  WebRTC is out of scope for PowerShell.
- Optional WPF graphical interface in `gui/` over the same engine and
  safety rules. The command line and launchers keep working unchanged.
- Pester tests in `tests/` (AST-extracted pure helpers, mocked provider
  fixtures, no network) and GitHub Actions CI running PSScriptAnalyzer and
  Pester on `windows-latest`, plus a Windows GUI build and self-contained
  single-file publish.
- Portable release asset `Test-FreeSstpServers-v16.8.0-win-x64.zip`: the
  self-contained single-file GUI (no .NET Runtime installation needed), the
  PowerShell engine, the compatibility shim, the launchers, and the docs.
  A real GUI screenshot is included in the README and GUI documentation.

### Changed

- The reference implementation is now `Test-FreeSstpServers.ps1`
  (version-neutral). The old `Test-FreeSstpServers_v16_1.ps1` name remains
  as a forwarding compatibility shim, so existing shortcuts, scripts, and
  launchers keep working.
- The GUI loads the newest matching results CSV on startup, selects its
  first row, and falls back to script discovery when a saved script path no
  longer exists.
- `tools/Package-Release.ps1` builds the portable release ZIP locally
  (self-contained GUI publish plus script, shim, launchers, and docs);
  `artifacts/` is ignored.

### Fixed

- Hidden GUI runs (Test new servers, Report only, List existing) no longer
  hang on the script's interactive `Read-Host` prompts after the server list
  is fetched. These actions set `SSTP_NON_INTERACTIVE=1`; the script now
  continues from the baseline confirmation with safe defaults or stops fast
  with a clear log message when a person must act (for example, an active VPN
  connection or an unreadable baseline). The IPQS key, optional quality, and
  save-count prompts are skipped with their safe defaults, and deletion is
  never auto-confirmed. This also fixes Report only in the GUI.
- The GUI now prefers `Test-FreeSstpServers.ps1` when saved settings still
  point at the legacy `Test-FreeSstpServers_v16_1.ps1` compatibility shim.

### Compatibility

- 7 new parameters; the script now has 49 parameters (42 before this
  release). Without the new switches, no reputation request is made and
  ranking is unchanged.
- The 18 exit-IP quality and leak columns are appended after the existing
  CSV columns: new-server results grow from 43 to 61 columns and the
  existing-profile check from 45 to 63. Snapshot (8) and inventory (7)
  schemas are unchanged, and no existing column moves.
- A low purity score never deletes an existing profile by itself; all
  deletion safety rules, including the exact uppercase `YES`, are unchanged.

## [16.5.1] - 2026-12-11

### Fixed

- The baseline phase no longer fails silently when a VPN adapter that Windows
  RAS cannot see still owns the default route. The script now reads the public
  IP through the robust multi-service lookup, diagnoses the IPv4 default route,
  restores a missing physical route from the DHCP lease, or removes a stale
  route owned by a dead virtual adapter (SoftEther, WARP, WireGuard, OpenVPN,
  sing-box, Amnezia, Hiddify, and similar).
- Automatic route changes run only when no public IP is readable. The direct
  path is verified afterward, and the previous route layout is restored when the
  repair does not work.
- A working but still-active non-RAS tunnel is reported with its adapter and
  route details before the user chooses to re-check or continue.
- New-server route checks now use the same robust public-IP lookup as the
  existing-profile phase, so one blocked echo service no longer turns every
  usable tunnel into `CONNECTED_IP_UNKNOWN`.
- If the baseline remains unavailable, the warning now correctly says that
  connected profiles will be reported as `CONNECTED_IP_UNKNOWN`.
- Default-route detection includes on-link routes (`NextHop 0.0.0.0`), which
  VPN adapters commonly install, and recognizes renamed virtual adapters. A
  stale RAS route named after a Windows VPN profile is treated as a tunnel even
  when the profile no longer reports `Connected`.

## [16.5.0] - 2026-12-03

### Changed

- The normal launchers no longer ask for the save count before the test. After
  the confirmed servers are displayed, sorted by measured download speed
  (fastest first), the script asks how many to add. Pressing Enter accepts the
  default `3`; whole numbers from `0` through `20` are accepted, and `0` adds no
  profiles.
- The confirmed-server table and the profiles added to Windows now follow
  download speed descending, so the "top N" choice matches the displayed order.
  `SelectionScore` from `-RankMode` remains available in the table and the CSV.
- `-AddBestVpnCount` now accepts `-1`, meaning "ask after the results". The
  normal launchers pass `-1`. The default remains `3`, and direct runs that pass
  `0`-`20` stay non-interactive.

### Compatibility

- No new parameters; the script still has 42 parameters.
- CSV schemas, status strings, retention behavior, and deletion safety rules are
  unchanged.
- Invalid input at the new prompt falls back to the default (3, or all available
  when fewer than three servers are confirmed).

## [16.4.1] - 2026-12-03

### Fixed

- The normal launchers no longer show the interactive source prompt before
  trying their network sources. A usable clipboard list is still authoritative.
  If the clipboard is empty or unrecognized, the script now tries the primary
  `Url`, then the VPN Gate supplementary source, then the final plain host list,
  and only then shows the `V` / `C` / `H` / `Q` prompt. The launchers no longer
  pass `-NoExtraSource`, which had disabled the supplementary and final
  fallbacks.
- The launcher count validation no longer pipes the raw value through
  `findstr`. A `pwsh` regular-expression check rejects shell metacharacters such
  as `&`, `|`, and `>` without executing them, which matters because the
  launcher runs elevated.

### Changed

- `-UseClipboard` now follows strict fallback semantics. A valid clipboard list
  skips all network sources; an unusable clipboard tries the primary, then the
  supplementary source, then the final fallback, and stops at the first source
  that yields servers. Previously a direct `-UseClipboard` run could merge the
  supplementary source even when the clipboard or primary list was usable.
- Help text and examples describe the fallback order.

### Compatibility

- No new parameters; the script still has 42 parameters.
- `-NoExtraSource` still disables the supplementary and final sources when used
  explicitly. The normal launchers simply no longer use it.
- CSV schemas, status strings, ranking, retention behavior, and deletion safety
  rules are unchanged.

## [16.4.0] - 2026-12-03

### Added

- `Run-Normal.cmd` and the root `Run-v16_1-NORMAL-RUN.cmd` now ask how many
  top confirmed servers to add after elevation. Pressing Enter accepts the
  default `3`; whole numbers from `0` through `20` are accepted, and an invalid
  value falls back to `3` with a warning.

### Changed

- The prompt lives in the launchers, not in the engine. Direct script runs and
  existing `-AddBestVpnCount` command lines do not prompt, so scheduled and
  other non-interactive runs keep their previous behavior.

### Compatibility

- No new parameters; the script still has 42 parameters.
- The script default for `-AddBestVpnCount` remains `3`, and `0` still disables
  profile installation.
- CSV schemas, status strings, ranking, clipboard parsing, retention behavior,
  and deletion safety rules are unchanged.

## [16.3.1] - 2026-11-21

### Fixed

- `-UseClipboard` now recognizes plain newline-separated host lists
  (`host` or `host:port`, optional `#` comments and `=== Country ===`
  section headers), including the Delta-Kronecker `sstp_hosts.txt` file.
  Previously only HTML tables and VPN Gate text were parsed, so this list
  produced zero rows and the script fell back to the primary source.

### Changed

- `Run-Normal.cmd` and the root normal launcher now pass `-NoExtraSource`,
  so a valid clipboard list is used as the only source. If the clipboard is
  empty or unrecognized, the primary URL is still tried; VPN Gate is skipped.
- Web-page parsing is unchanged: the permissive plain-list parser is enabled
  only for clipboard content, so navigation links are not treated as servers.

### Compatibility

- No new parameters; the script still has 42 parameters.
- CSV schemas, status strings, ranking, and deletion safety rules are
  unchanged.
- The default `TOP 3` retention from v16.3.0 is unchanged.

## [16.3.0] - 2026-11-21

### Changed

- `-KeepBestExisting` now treats `TOP 3` as the default retention selection.
  Pressing Enter at the retention prompt keeps the three fastest working
  profiles; type `ALL` to keep every working profile or `TOP N` for a
  different count.
- The final removal plan still requires the exact uppercase `YES`. Pressing
  Enter at that prompt keeps every candidate, so the default selection never
  deletes anything by itself.
- If fewer than three profiles are rankable, the default behaves as `ALL`.

### Compatibility

- No new parameters; the script still has 42 parameters with the same names,
  aliases, defaults, and ranges.
- CSV schemas are unchanged: 43 / 45 / 8 / 7 columns.
- Status strings, ranking formulas, profile naming, duplicate detection, and
  deletion safety rules are unchanged.
- Without `-KeepBestExisting`, existing-profile behavior is unchanged.
- The default selection is a deliberate behavior change: scripts that relied
  on Enter meaning `ALL` must now type `ALL`.

## [16.2.1] - 2026-11-19

### Fixed

- Existing-profile verification now retries the dial once with the configured
  `-Username`/`-Password` when Windows returns RAS 645 (`internal
  authentication error`) on the stored credentials. Previously only 691/649
  triggered the fallback, so profiles without usable saved credentials ended
  as `VPN_CONNECT_FAILED` / `INCONCLUSIVE` and no download-speed sample was
  measured.
- If both credential sources fail with 645, the profile is still kept as
  `INCONCLUSIVE` and the report states that both sources were tried.

### Compatibility

- No new parameters; the script still has 42 parameters with the same names,
  aliases, defaults, and ranges.
- CSV schemas are unchanged: 43 / 45 / 8 / 7 columns.
- Status strings, ranking formulas, profile naming, duplicate detection, and
  deletion safety rules are unchanged.

## [16.2.0] - 2026-11-19

### Added

- `-KeepBestExisting` for `-VerifyExisting`: after testing, working profiles
  are ranked by measured download speed. The operator can keep every working
  profile (`ALL`, default) or only the fastest N (`TOP N`).
- `Run-ApplyRemovals.cmd` now enables `-KeepBestExisting`, so the apply workflow
  offers speed-ranked retention before the final removal confirmation.
- `PlannedAction=REMOVE_BY_CHOICE` records a working profile that was not
  retained. The health verdict remains `ACCEPT`; the profile is removed only
  after the final exact uppercase `YES`.

### Safety

- `INCONCLUSIVE`, skipped, non-SSTP, and `ACCEPT` profiles without a usable
  download-speed sample are always kept.
- `-KeepBestExisting` cannot be combined with `-ReportOnly` or `-PruneFirst`.
  `-ReportOnly` continues to never delete.
- Speed-ranked retention is disabled when verification pauses on an uncertain
  RAS state; only already-rejected profiles remain eligible for removal.
- The existing-profile CSV keeps its 45 columns; only the `PlannedAction`
  value set grows.

### Documentation

- Updated the specification, README, testing guide, porting guide, and AI
  porting prompt for speed-ranked retention.

## [16.1.2] - 2026-11-12

### Fixed

- When the final fallback source is the only source and every entry uses
  port 443, `-PortMode Non443` no longer fails with the generic
  `No servers matched` error. The script explains the conflict and asks for
  explicit confirmation before continuing with the port-443 entries.
  Declining exits without testing anything.

### Documentation

- Updated the specification, README, and testing guide for the final-fallback
  port confirmation.

## [16.1.1] - 2026-11-09

### Changed

- New Windows VPN profiles are named `<country> - <host>` instead of using the
  host alone. Non-443 endpoints keep the `-p<port>` suffix. If the source has
  no country, the prefix is `Unknown`.
- Existing profiles with a host-only name are still recognized by the
  `host:port` duplicate check, so the naming change does not create duplicates.

### Documentation

- Updated the specification, README, testing guide, porting guide, and AI
  porting prompt for the new naming rule.
- Removed remaining internal version-comparison wording from the script help.

## [16.1.0] - 2026-11-05

### Added

- Existing-profile maintenance phase:
  - `-ListExisting` inventory of per-user and AllUser VPN profiles.
  - `-VerifyExisting` standalone verification of existing SSTP profiles.
  - `-PruneFirst` verification followed by the normal new-server run.
  - `-ReportOnly` dry-run mode that never deletes.
  - `-ExistingRemovalMode Balanced|Conservative`.
  - `-ExistingTcpAttempts` and `-ExistingTcpRetryDelaySec`.
- Controlled removal after a summary table and an exact uppercase `YES`.
- `RasSetCredentials` integration for storing credentials in the per-user
  RAS phonebook.
- Existing-profile CSV report with 45 columns.
- Connectivity fallback probes (Google, Microsoft, example.com) when the
  download endpoint is unavailable.
- Public-IP fallback services for existing-profile verification.

### Changed

- Existing-profile verification uses the v16 speed-test engine: a sample with
  real bytes over HTTP 2xx is accepted even when the full requested download
  does not finish before the timeout.
- All temporary profiles are removed in a `finally` block, after confirming
  disconnection.
- Later VPN dials are paused when RAS state is uncertain.

### Fixed

- The Windows-stored profile address is parsed and compared with the intended
  host and port before dialing, preventing tests against the wrong endpoint.
- `-ListOnly` saves the snapshot before `-MaxServers` truncation, so the saved
  list is complete.
- CSV column order matches the actual PowerShell 7.6.9 serialization order.

### Documentation

- Added an authorship note: the maintainer designed and tested the program;
  AI wrote the code under the maintainer's direction.
- Added `docs/PORTING-PROMPT.md`, a copy-paste brief for generating a
  behavior-compatible port in another programming language.
- Linked the porting prompt from the README, specification, and porting guide.

### Known limitations

- Windows 10/11 only.
- Free servers are untrusted and can disappear at any time.
- Speed and latency measurements are point-in-time observations.
- The default `vpn` / `vpn` credentials are public VPN Gate test credentials;
  they are not suitable for private providers.

## [16.0.0] - 2026-11-03

- Proven v16 server-testing engine: primary list plus VPN Gate supplementary
  source, merge by host:port, source-PING shortlist, real tunnel latency,
  partial-download speed samples, ranking, and top-N profile installation.

[16.8.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.8.0
[16.5.1]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.5.1
[16.5.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.5.0
[16.4.1]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.4.1
[16.4.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.4.0
[16.3.1]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.3.1
[16.3.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.3.0
[16.2.1]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.2.1
[16.2.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.2.0
[16.1.2]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.1.2
[16.1.1]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.1.1
[16.1.0]: https://github.com/maz557/Test-FreeSstpServers/releases/tag/v16.1.0
