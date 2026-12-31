# Testing and Acceptance Guide

> **Purpose.** This document defines how to verify that `Test-FreeSstpServers v16.9.0` and any port behave correctly. The checks below are the acceptance plan. The normative behavior is in [SPECIFICATION.md](SPECIFICATION.md).

## Automated checks (v16.9.0)

The repository ships Pester tests in `tests/IpQuality.Tests.ps1` that extract
the pure quality/leak/selection helper functions from the main script AST and
run them against inline fixtures without any network call (45 tests,
including selection CSV validation). The GitHub Actions workflow
`.github/workflows/ci.yml` runs on `windows-latest`:

```powershell
Invoke-ScriptAnalyzer -Path ./Test-FreeSstpServers.ps1 -Severity Error
Invoke-ScriptAnalyzer -Path ./Test-FreeSstpServers_v16_1.ps1 -Severity Error
Invoke-ScriptAnalyzer -Path ./tests -Recurse -Severity Error
Invoke-ScriptAnalyzer -Path ./tools -Recurse -Severity Error
Invoke-Pester -Path ./tests
dotnet build ./gui/TestFreeSstpServers.Gui.csproj -c Release
dotnet publish ./gui/TestFreeSstpServers.Gui.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o ./artifacts/gui
```

The WPF GUI in `gui/` is compiled and published as a self-contained single-file
executable by CI on `windows-latest` with the .NET 8 SDK. The GUI is not
launched by CI and its VPN workflows are not automated; build it locally with
`dotnet build -c Release` in `gui/` (or publish it with the command in
`gui/README.md`) and treat the first interactive run as a smoke test. The
manual checks below remain the acceptance plan for full end-to-end behavior.

---

## 1. Test strategy

```text
                 ┌─────────────────────────┐
                 │  E2E on real Windows    │  few, slow, critical
                 └───────────▲─────────────┘
              ┌──────────────┴──────────────┐
              │  Integration with mocks     │  medium
              └──────────────▲──────────────┘
        ┌────────────────────┴────────────────────┐
        │              Unit tests                 │  many, fast
        │  parser / scorer / validator / state    │
        └─────────────────────────────────────────┘
```

- **Unit tests** need no VPN and no Administrator rights.
- **Integration tests** use mocked `rasdial`/`curl` or a disposable Windows VM.
- **End-to-end tests** run on a real Windows machine with Administrator rights and a working network.

Never run destructive tests on a production workstation. Use a VM snapshot for scenarios that change RAS state.

---

## 2. Unit tests

| Module | Cases |
|---|---|
| `AddressParser` | FQDN, IPv4, bracketed and bare IPv6, port 443/non-443, invalid port, empty host, trailing dot, `host:0`, `host:65536`. |
| `HostValidator` | Valid/invalid FQDN, IPv4 with an octet above 255, IPv6, length above 253, forbidden characters. |
| `PingParser` | `36 ms`, `36.5 ms`, `-`, `Ping: 9 ms`, `999 ms`, `ms` with no number, arbitrary text. |
| `UptimeParser` | `2 days`, `1 month 3 days`, `5h`, `30 mins`, `1.5 hours`, combined units, missing unit. |
| `ServerListParser` | HTML table, copied text, VPN Gate HTML/text, plain list, incomplete row, duplicates. |
| `CsvLoader` | Full columns, empty `Source`, textual `PingMs`, port mismatch, invalid port, empty row, empty file. |
| `Merger` | Lower PING wins, null PING, filling `Country`/`Uptime`, ordering. |
| `Scorer` | Fixed vectors, single server, all equal, null values, clamping. |
| `Validator` | `V1`–`V12`, message order. |
| `CsvWriter` | Column order, null, bool, quoting, CRLF, invariant culture. |
| `StatusMachine` | All transitions in Section 8 of the specification. |
| `RetentionRanking` | Speed descending; latency ascending with null last; name tie-break; no-speed records unranked. |
| `RetentionSelection` | Empty/`ALL`; `TOP N`; case-insensitive; extra spaces; `TOP 0`; `TOP -1`; `TOP`; non-numeric; `N >= rankedCount`. |

### 2.1. Scorer test vector

Three records:

| Record | DownloadMbps | MeasuredLatencyMs |
|---|---:|---:|
| A | 100 | 10 |
| B | 50 | 20 |
| C | null | null |

With `maxSpeed=100`, `minLatency=10`, `maxLatency=20`:

| Record | SpeedScore | LatencyScore | Balanced | Speed | Latency |
|---|---:|---:|---:|---:|---:|
| A | 100 | 100 | 100 | 100 | 100 |
| B | 50 | 0 | 35 | 50 | 0 |
| C | 0 | 0 | 0 | 0 | 0 |

Single-server case: if only A is measured, `LatencyScore=100`, not 0.

---

## 3. Parser fixtures

Keep fixtures in `tests/fixtures/`:

- `ipspeed_table.html` — a real table with `# | LOCATION | HOSTNAME | UPTIME | PING`.
- `ipspeed_copied.txt` — text copied from a browser.
- `vpngate.html` — rows containing `SSTP Hostname`.
- `vpngate_copied.txt`.
- `sstp_hosts.txt` — a plain list with comments and section headers.
- `snapshot_v16.csv` — a valid v16 snapshot.
- `snapshot_old.csv` — an old snapshot without `Source`/`PingMs`.
- `snapshot_invalid_port.csv`.

**Pass criterion:** record count, host/port, `Country`, `PingMs`, `UptimeText`, and `UptimeMinutes` all match the expected values.

---

## 4. State-machine tests with mocks

Put dependencies behind interfaces:

```csharp
interface ITcpProbe { TcpResult Probe(string host, int port, int timeoutMs); }
interface IRasDialer {
    DialResult Dial(string profile, string? user, string? pass, int timeoutSec);
    DialResult Disconnect(string profile);
}
interface IVpnProfileStore { /* ... */ }
interface IPublicIpProvider { string Get(string family); }
interface IDownloadProbe { DownloadResult Measure(/* ... */); }
interface IClock { /* ... */ }
```

Scenarios:

| Scenario | Mock behavior | Expected result |
|---|---|---|
| TCP refused | `Reachable=false`, `Error="refused"` | `TCP_UNREACHABLE` |
| TCP timeout with switch | `Error="TCP timeout"` | Dial is attempted |
| TCP timeout without switch | `Error="TCP timeout"` | `TCP_UNREACHABLE` |
| Profile port mismatch | Store returns a different port | `PROFILE_PORT_MISMATCH`; no dial |
| RAS code without matching text | Exit 645, text has no `Remote Access error` | `Get-RasErrorCode` returns 645 |
| Dial 633 once, then success | Sequence | Retry, then connect |
| Dial 633 repeatedly | Always 633 | `LOCAL_RAS_ERROR_633_AFTER_RETRY` and stop |
| Recovery disconnect timeout | `TimedOut` | `RAS_RECOVERY_TIMEOUT_STATE_UNCERTAIN` |
| Dial timeout | `TimedOut=true` | `VPN_CONNECT_TIMEOUT_RAS_STATE_UNCERTAIN` |
| RAS 638 | Exit 638 | `SSTP_RAS_TIMEOUT_638` |
| Network timeout | Exit `-2147014836` | `NETWORK_CONNECT_TIMEOUT` |
| Other failure | Exit 1 | `VPN_CONNECT_FAILED` |
| Connected + IP changed + download | Yes | `WORKING_TUNNEL_AND_INTERNET` |
| Connected + IP unchanged + download | No | `CONNECTED_ROUTE_UNCONFIRMED` |
| Connected + IP unknown + download | Unknown | `CONNECTED_IP_UNKNOWN` |
| Connected + no download | Null | `CONNECTED_NO_DOWNLOAD` |
| Baseline ipify blocked, alternate echo works | `Get-PublicIp` empty, robust echo returns an address | Robust lookup accepts the alternate address |
| Baseline empty + missing physical default route | No physical `0.0.0.0/0`, DHCP gateway present | `Repair-DirectPath` adds the route, direct IP becomes readable, repair kept |
| Baseline empty + stale virtual default route | Virtual adapter owns the default route | Route is removed, direct IP becomes readable, repair kept |
| Baseline empty + on-link virtual route | `NextHop=0.0.0.0` on the virtual adapter | Route is detected and removed; rollback can restore it |
| Baseline empty + stale RAS route | Windows VPN profile is disconnected but its on-link default route remains | The alias matches the VPN profile name; the route is treated as a tunnel and removed by the repair |
| Repair does not restore the direct path | Route change succeeds, verification fails | Every added/removed route is restored with its original next hop and metric; warning names the failure |
| No physical adapter or DHCP gateway | Repair cannot act | `Attempted=false`; no route changes; manual prompt remains |
| Working non-RAS VPN still active | Baseline readable through SoftEther/WARP/WireGuard | Warning names the adapter and route; Enter re-checks, exact `YES` continues |
| No baseline after exact `YES` | Both baseline reads empty | Connected profiles can only reach `CONNECTED_IP_UNKNOWN`, never `WORKING_TUNNEL_AND_INTERNET` |
| Cleanup still connected | `Removed=false`, `StillConnected=true` | `RAS_CLEANUP_INCOMPLETE` and stop |
| Existing duplicate name | Collision | `DUPLICATE_NAME_ACROSS_PHONEBOOKS` |
| Existing split tunneling | True | `SPLIT_TUNNELING_PROFILE_SKIPPED` |
| Existing 691 twice | Sequence | `CREDENTIALS_REJECTED` |
| Existing 645 then success | Sequence | Fallback with configured credentials; connect and measure download |
| Existing 645 twice | Sequence | `VPN_CONNECT_FAILED`; profile kept |
| Existing 628 twice | Sequence | Fallback, then `VPN_CONNECT_REMOTE_TERMINATED` |
| Existing no internet + same IP | Probe false | Balanced rejects / Conservative keeps |
| Existing post-test disconnect failure | Disconnect false | `PostTestDisconnectFailed=true`, `INCONCLUSIVE` |
| Existing duplicate name across phonebooks | Same name in both | Kept and skipped |
| Speed-ranked TOP N | 4 ACCEPT records with speeds 30/20/10/5 | Keep N fastest; rest `PlannedAction=REMOVE_BY_CHOICE` |
| Speed-ranked default with 5 ranked | Empty input | Keep TOP 3; the 2 slowest are `REMOVE_BY_CHOICE` |
| Speed-ranked default with 3 ranked | Empty input | Keep all 3; no `REMOVE_BY_CHOICE` |
| Speed-ranked default with 2 ranked | Empty input | Keep all 2; no `REMOVE_BY_CHOICE` |
| Speed-ranked tie | Equal speed, different latency | Lower latency ranks first; null latency last |
| Speed-ranked no-speed ACCEPT | `DownloadMbps=null` | Kept automatically; never `REMOVE_BY_CHOICE` |
| Speed-ranked INCONCLUSIVE | `Verdict=INCONCLUSIVE` | Always `KEEP`; never `REMOVE_BY_CHOICE` |
| Speed-ranked paused run | `stopFurtherChecks=true` | Retention disabled; only rejected profiles can be removed |
| Speed-ranked decline | `TOP N` then Enter at final prompt | All candidates `NOT_REMOVED_BY_USER_CHOICE`; no deletion |
| Clipboard plain host list | Delta-Kronecker `sstp_hosts.txt` copied to the clipboard | All published servers parsed (103 at the time of writing); `#` comments and `=== Country ===` headers handled; a usable clipboard list is authoritative and no primary/extra/final fetch occurs |
| Normal-launcher source fallback | Empty or unrelated clipboard, then block the primary source, then block VPN Gate | The next source is tried automatically; the interactive `V` / `C` / `H` / `Q` prompt appears only after the final fallback also fails |
| Clipboard HTML table | Browser-copied ipspeed.info table | Existing table parser still wins; plain-list fallback does not add navigation links |
| Normal launcher count prompt | Press Enter at the post-results save-count prompt | The confirmed table is sorted by `DownloadMbps` descending; `-AddBestVpnCount -1` is passed; the default 3 fastest confirmed servers are eligible for installation |
| Save-count empty input | `-AddBestVpnCount -1`, empty input | Default count is `min(3, confirmed.Count)` |
| Save-count valid input | `-AddBestVpnCount -1`, input `5` | Count is 5; at most 5 confirmed servers are added |
| Save-count zero | `-AddBestVpnCount -1`, input `0` | No profiles are added; the CSV remains |
| Save-count invalid input | `-AddBestVpnCount -1`, input `21`, `abc`, or `5&calc` | Warning; default count; input is not executed |

---

## 5. Integration tests on real Windows

Run these on a VM or a disposable test machine with Administrator access.

| # | Scenario | Expected result |
|---|---|---|
| I1 | `-Help` without Administrator | Help is shown; exit code 0 |
| I2 | `-ListExisting` | Table and CSV only; no dial and no change |
| I3 | `-VerifyExisting -ReportOnly` | No deletion; rejected profiles show `REPORT_ONLY_NOT_REMOVED` |
| I4 | `-VerifyExisting` + Enter | No deletion; `NOT_REMOVED_BY_USER_CHOICE` |
| I5 | `-VerifyExisting` + `YES` | Rejected profiles removed; `REMOVED` |
| I6 | `-VerifyExisting` + `yes` | No deletion (case-sensitive) |
| I7 | `-PruneFirst -ReportOnly` | Existing phase without deletion, then the new-server test |
| I8 | `-ListOnly -MaxServers 1` | Snapshot contains all servers, not only one |
| I9 | `-ServerListCsv` | No web request; snapshot used as-is |
| I10 | `-ExtraSourceOnly` | VPN Gate only |
| I11 | `-FinalFallbackOnly` | Plain list only |
| I12 | `-UseClipboard` with an empty clipboard | Fallback to the primary source |
| I13 | `-PortMode 443` | Port 443 only |
| I14 | `-PortMode Non443` | Non-443 only |
| I15 | `-PriorityServer` valid | That server is first |
| I16 | `-PriorityServer` invalid | Warning; PING order |
| I17 | `-MaxServers 3` | Exactly 3 servers tested |
| I18 | `-AddBestVpnCount 0` | No profile added |
| I19 | Existing profile with a duplicate name | `DUPLICATE_NAME_ACROSS_PHONEBOOKS` |
| I20 | Existing split-tunneling profile | `SPLIT_TUNNELING_PROFILE_SKIPPED` |
| I21 | Non-SSTP profile | `NOT_SSTP_SKIPPED` |
| I22 | Profile with an invalid address | `PROFILE_ADDRESS_UNPARSEABLE` |
| I23 | Simulated RAS 633 | `LOCAL_RAS_ERROR_633_AFTER_RETRY` and stop |
| I24 | Temporary profile left behind | `RAS_CLEANUP_INCOMPLETE` and stop |
| I25 | Slow server with a partial download | `WORKING_TUNNEL_AND_INTERNET` with `DownloadComplete=False` |
| I26 | `-FinalFallbackOnly -PortMode Non443 -ListOnly` | 443-only fallback → prompt; `Q` stops, `Y` continues with effective `All` |
| I27 | `-VerifyExisting -KeepBestExisting` + `ALL` | No working profile is removed; rejected profiles still require `YES` |
| I28 | `-VerifyExisting -KeepBestExisting` + `TOP 1` + Enter | Ranked table shown; not-retained working profiles show `REMOVE_BY_CHOICE` and `NOT_REMOVED_BY_USER_CHOICE`; no deletion |
| I29 | `-VerifyExisting -KeepBestExisting` + `TOP 1` + `YES` | Fastest working profile kept; other working profiles removed; rejected profiles removed; CSV remains 45 columns |
| I30 | `-VerifyExisting -KeepBestExisting` with a no-speed ACCEPT profile | No-speed profile is kept automatically and is not offered for removal |
| I31 | `-VerifyExisting -KeepBestExisting` after a RAS pause | Retention is disabled; only already-rejected profiles are offered for removal |
| I32 | `-KeepBestExisting -ReportOnly` | Validation V12 error; no test starts |
| I33 | `-KeepBestExisting` without `-VerifyExisting` | Validation V11 error; no test starts |
| I34 | Existing profile returns RAS 645 for the stored credentials | One immediate fallback with `-Username`/`-Password`; if it connects, route/latency/download tests run and the profile is not `VPN_CONNECT_FAILED` |
| I35 | Existing profile returns RAS 645 for both credential sources | `VPN_CONNECT_FAILED` / `INCONCLUSIVE`; profile kept; error states that both sources were tried |
| I36 | `-VerifyExisting -KeepBestExisting` + Enter at the retention prompt + Enter at the final prompt | `TOP 3` selected; removal plan shown; no deletion; every candidate `NOT_REMOVED_BY_USER_CHOICE` |
| I37 | `-VerifyExisting -KeepBestExisting` + Enter at the retention prompt + `YES` | `TOP 3` kept; other working profiles removed; rejected profiles removed; CSV remains 45 columns |
| I38 | `-VerifyExisting -KeepBestExisting` with fewer than 3 ranked profiles + Enter | Default behaves as `ALL`; no working profile is offered for removal |
| I39 | Copy the Delta-Kronecker `sstp_hosts.txt` list, then run the normal launcher | All published servers parsed from the clipboard; the primary and VPN Gate sources are not contacted; the launcher's configured port mode (`Non443` in both repository launchers) tests the copied list |
| I40 | `-UseClipboard -NoExtraSource -ListOnly` with a plain host list in the clipboard | Snapshot CSV contains the clipboard endpoints; no HTTP request is made to the primary or VPN Gate source |
| I41 | `-UseClipboard -NoExtraSource` with an empty or unrelated clipboard | Warning; the primary URL is tried as a fallback; VPN Gate is skipped |
| I42 | Run `Run-Normal.cmd` or `Run-v16_1-NORMAL-RUN.cmd` and press Enter at the post-results count prompt | No count prompt appears before the test; the launcher passes `-AddBestVpnCount -1`; the confirmed table is sorted by `DownloadMbps` descending; the default 3 fastest confirmed servers are eligible for installation |
| I43 | Run a normal launcher and enter `5` at the post-results count prompt | The 5 fastest confirmed servers, in the displayed download order, are eligible for installation |
| I44 | Run a normal launcher and enter `0` at the post-results count prompt | The profile-installation phase is disabled; the CSV report remains |
| I45 | Run a normal launcher and enter an invalid value (`21`, `abc`, `TOP 5`, or `5&calc`) at the post-results count prompt | Warning is printed, the value falls back to the default (3, or all available when fewer), no prompt loop starts, and no command embedded in the input is executed |
| I46 | Run the script directly with `-AddBestVpnCount 5` | No prompt appears; the explicit value is used |
| I47 | Normal launcher with an empty/unrelated clipboard and a reachable primary source | Primary list is fetched and used; VPN Gate and the final source are not contacted; the `V` / `C` / `H` / `Q` source prompt does not appear |
| I48 | Normal launcher with an empty clipboard, an unreachable primary, and a reachable VPN Gate source | VPN Gate list is used; the source prompt does not appear |
| I49 | Normal launcher with an empty clipboard, primary and VPN Gate unreachable, and a reachable final host list | Final host list is used; the source prompt does not appear; `-PortMode Non443` asks the documented port-443 confirmation |
| I50 | Normal launcher with every source unreachable | The `V` / `C` / `H` / `Q` source prompt appears; `Q` exits without starting VPN tests |
| I51 | Normal launcher with a valid copied host list | No HTTP request is made to the primary, VPN Gate, or final source; the copied list is tested |
| I52 | Run the script directly without `-AddBestVpnCount` | No prompt appears; the default 3 is used |
| I53 | Run the script directly with `-AddBestVpnCount -1` | The confirmed table is shown sorted by `DownloadMbps` descending, then the post-results count prompt appears |
| I54 | On a test VM, delete the physical IPv4 default route while a dead virtual adapter still owns a default route, then start a normal run | The baseline reports no IP, the repair restores the physical route or removes the stale virtual route, the direct IP becomes readable, and the run continues with a real baseline |
| I55 | Install a WireGuard/SoftEther-style adapter with an on-link (`0.0.0.0`) default route, disconnect it without removing the adapter, then start a run | `Get-DefaultRouteOwner` reports the virtual adapter; the repair removes the on-link route and the direct path is restored |
| I56 | Force the repair verification to fail (for example, block the public-IP services after the route change) | The warning says the repair failed; comparing `Get-NetRoute` before and after shows the original added/removed routes restored |
| I57 | Keep a working SoftEther/WARP/WireGuard tunnel active, then start a run | Baseline is readable, the warning names the adapter and route, Enter re-checks, and only exact `YES` continues |
| I58 | Block every public-IP service, run, and type exact `YES` at the no-baseline prompt | Connected servers are reported as `CONNECTED_IP_UNKNOWN` (or `CONNECTED_NO_DOWNLOAD`), never `WORKING_TUNNEL_AND_INTERNET`; the warning says so |
| I59 | Block `api.ipify.org` but leave another echo service reachable, then test a working server | The robust lookup still reads both baseline and tunnel IPs; a changed IP plus a download can produce `WORKING_TUNNEL_AND_INTERNET` |
| I60 | Disconnect a Windows SSTP profile but leave its on-link `0.0.0.0` default route in place (or use a saved route table snapshot), then start a run | The route alias matches the VPN profile name, `Get-DefaultRouteOwner` marks it virtual, and the repair removes the stale route |
| I61 | Keep a working SoftEther/WARP/WireGuard tunnel active, then start `-VerifyExistingProfiles` | The baseline is readable, the same adapter/route warning appears, Enter re-checks, and only exact `YES` continues |

> I47-I51 can be checked without dialing by running the equivalent command with `-ListOnly` (for example, `pwsh -NoProfile -File .\Test-FreeSstpServers.ps1 -UseClipboard -PortMode Non443 -MaxServers 30 -ListOnly`) and by blocking individual hosts in the test environment. The launcher itself does not pass `-ListOnly`.

> **Important:** I25 encodes the v16.1.1 partial-download rule. A partial download that produced real bytes is accepted. Do not require the full requested transfer.

Use VM snapshots for I23 and I24; they change real RAS state.

---

## 6. Golden CSV comparison

For each reference run and each port run:

1. Use the same input snapshot and the same parameters.
2. Compare both CSVs with a script:
   - headers are byte-for-byte identical;
   - row counts are equal;
   - key columns (`Server`, `Status`, `Verdict`, `PlannedAction`, `ActionTaken`) are equal;
   - numeric speed/latency values match within 0.01.
3. Allowed differences:
   - measured times and speeds (network-dependent);
   - `WindowsStoredServerAddress` when Windows versions differ;
   - exact curl/RAS error text.

**A header mismatch is a hard failure.**

### 6.1. Required headers

| File | Columns |
|---|---|
| New-server results | 43 |
| Existing-profile check | 45 |
| Server snapshot | 8 |
| Profile inventory | 7 |

The exact column names and order are listed in Section 9 of [SPECIFICATION.md](SPECIFICATION.md). Compare them literally, including case.

### 6.2. Serialization checks

- `$null` is an empty field.
- Booleans are `True`/`False`.
- Decimal separators are dots.
- Lines end with CRLF.
- Fields containing commas, quotes, or newlines are quoted with `"` and internal quotes doubled.

---

## 7. Fault injection

| Injection | Method | Expected result |
|---|---|---|
| HTTP 403/503 | Mock server | Fallback to the next source |
| Cloudflare challenge | HTML containing `Just a moment` | Warning and fallback |
| Empty CSV | Empty file | Clear error |
| CSV missing a column | Remove `Host` | Error or row rejection matching the reference |
| curl timeout | Mock curl | `DownloadError`; corresponding status |
| curl zero bytes | Mock | Failed sample |
| DNS failure | Nonexistent host | `TCP_UNREACHABLE` |
| RAS 633 | Mock rasdial | Local status |
| Process kill | Mock timeout | Uncertain-state status |
| Empty clipboard | Mock | Fallback |

---

## 8. Acceptance criteria

- [ ] All parameters and defaults from the specification are implemented.
- [ ] All `V1`–`V12` validations run with the same messages.
- [ ] `-Help` works without Administrator rights.
- [ ] `-ListExisting` makes no changes.
- [ ] `-VerifyExisting -ReportOnly` never deletes.
- [ ] Deletion happens only after an exact uppercase `YES`.
- [ ] Every documented status can be produced.
- [ ] All CSVs have the exact columns and column order.
- [ ] `DownloadComplete=False` does not prevent acceptance.
- [ ] `INCONCLUSIVE` always maps to `KEEP`.
- [ ] `-KeepBestExisting` ranks only ACCEPT records with a real `DownloadMbps`; no-speed, INCONCLUSIVE, SKIPPED, and non-SSTP records are always kept.
- [ ] `PlannedAction=REMOVE_BY_CHOICE` appears only on ACCEPT records selected by `TOP N`.
- [ ] Declining the final `YES` leaves every removal candidate in place.
- [ ] `PostTestDisconnectFailed` stops checks and keeps the profile.
- [ ] RAS 633, 638, and network timeouts are distinguished correctly.
- [ ] Only one VPN is tested at a time.
- [ ] Duplicate profiles are not created.
- [ ] New profile names combine the country and host, with `Unknown` as the country fallback and `-p<port>` for non-443 endpoints.
- [ ] A port-443-only final fallback list asks before overriding `-PortMode Non443`.
- [ ] The normal launchers pass `-AddBestVpnCount -1`; after the confirmed servers are displayed sorted by `DownloadMbps` descending, the engine prompts for the count (Enter = `3` or all available, valid `0`-`20`); invalid input falls back to the default, and direct script runs that pass `0`-`20` do not prompt.
- [ ] The normal launchers try the clipboard, primary, VPN Gate, and final source in order before showing the interactive source prompt; a valid clipboard list skips every network source.
- [ ] The baseline uses the robust public-IP lookup, and new-server tunnel checks accept an alternate echo service when ipify is blocked.
- [ ] A missing physical default route or a stale virtual default route is diagnosed; automatic repairs run only when no public IP is readable, are verified, and are rolled back on failure.
- [ ] A working non-RAS tunnel is reported with its adapter and route before the user chooses to re-check or continue.
- [ ] Without a baseline, exact `YES` can only produce `CONNECTED_IP_UNKNOWN` or `CONNECTED_NO_DOWNLOAD`, never `WORKING_TUNNEL_AND_INTERNET`.
- [ ] Credentials never appear in CSV output or logs.
- [ ] Unit and integration tests pass.
- [ ] CSV headers match the reference.
- [ ] Installation, usage, and troubleshooting documentation is complete.

---

## 9. Behavioral parity checklist

Use this checklist when reviewing a port. Mark the port column only after a test or code review confirms the item.

| # | Feature | Reference | Port | Verified |
|---:|---|---|---|---|
| 1 | Parameter names | Yes | | |
| 2 | Defaults | Yes | | |
| 3 | `ValidateRange` bounds | Yes | | |
| 4 | `PortFilter` alias | Yes | | |
| 5 | `V1`–`V12` | Yes | | |
| 6 | Mode precedence | Yes | | |
| 7 | Help without Administrator | Yes | | |
| 8 | Environment checks | Yes | | |
| 9 | General table parser | Yes | | |
| 10 | VPN Gate parser | Yes | | |
| 11 | Plain-list parser | Yes | | |
| 12 | CSV loader | Yes | | |
| 13 | Merge and dedupe | Yes | | |
| 14 | PING/uptime sort | Yes | | |
| 15 | `PriorityServer` | Yes | | |
| 16 | ListOnly before Max | Yes | | |
| 17 | TCP probe | Yes | | |
| 18 | Temporary profile creation | Yes | | |
| 19 | Profile port verification | Yes | | |
| 20 | RAS 633 retry | Yes | | |
| 21 | New-server dial classification | Yes | | |
| 22 | New-server route check | Yes | | |
| 23 | ICMP/TCP latency | Yes | | |
| 24 | Partial download acceptance | Yes | | |
| 25 | Temporary profile cleanup | Yes | | |
| 26 | New-server statuses | Yes | | |
| 27 | Existing-profile inventory | Yes | | |
| 28 | Existing-profile guards | Yes | | |
| 29 | Existing-profile dial and fallback | Yes | | |
| 30 | Existing-profile route check | Yes | | |
| 31 | Connectivity probe | Yes | | |
| 32 | Existing-profile verdicts | Yes | | |
| 33 | Safe removal | Yes | | |
| 34 | `-ReportOnly` | Yes | | |
| 35 | Exact `YES` | Yes | | |
| 36 | Stop conditions | Yes | | |
| 37 | Scorer | Yes | | |
| 38 | CSV sort | Yes | | |
| 39 | Top N and dedupe | Yes | | |
| 40 | Profile naming (country + host) | Yes | | |
| 41 | Credential storage | Yes | | |
| 42 | New CSV header (43) | Yes | | |
| 43 | Existing CSV header (45) | Yes | | |
| 44 | Snapshot header (8) | Yes | | |
| 45 | Key messages | Yes | | |
| 46 | Final-fallback port confirmation | Yes | | |
| 47 | Speed-ranked retention (`ALL`/`TOP N`) | Yes | | |
| 48 | `REMOVE_BY_CHOICE` safety exclusions | Yes | | |
| 49 | Retention final confirmation | Yes | | |
| 50 | Clipboard/source fallback order | Yes | | |
| 51 | Robust public-IP lookup | Yes | | |
| 52 | Direct-path diagnosis and repair | Yes | | |
| 53 | Virtual-tunnel warning and on-link route detection | Yes | | |

---

## 10. Manual smoke test (reference script)

Run these in order on a test machine. Stop at the first failure.

```powershell
# 1. Help must work in a normal shell (no elevation required).
.\Test-FreeSstpServers.ps1 -Help

# 1b. Normal launcher prompt: run either normal .cmd launcher with a copied list.
#     Confirm it does not ask for a count before the test. After the confirmed
#     servers are displayed sorted by download speed, press Enter for the
#     default 3 or enter 0-20. Confirm the added profiles follow that order.
#     With an empty clipboard, confirm the primary, VPN Gate, and final sources
#     are tried in order before the V/C/H/Q source prompt appears.

# 2. Inventory only: no dial, no changes.
.\Test-FreeSstpServers.ps1 -ListExisting

# 3. Verify without deletion.
.\Test-FreeSstpServers.ps1 -VerifyExisting -ReportOnly

# 3b. Speed-ranked retention preview: choose TOP 1, then press Enter at the final prompt.
.\Test-FreeSstpServers.ps1 -VerifyExisting -KeepBestExisting

# 4. Small new-server run with no profile installation.
.\Test-FreeSstpServers.ps1 -MaxServers 1 -AddBestVpnCount 0 -SpeedSamples 1

# 5. Verify the generated CSV headers (43 and 45 columns).
Import-Csv .\sstp_test_results_*.csv | Select-Object -First 1 |
    ForEach-Object { $_.PSObject.Properties.Name.Count }

Import-Csv .\sstp_existing_profile_check_*.csv | Select-Object -First 1 |
    ForEach-Object { $_.PSObject.Properties.Name.Count }

# 6. Optional: install one confirmed server and check the new profile name.
.\Test-FreeSstpServers.ps1 -MaxServers 1 -AddBestVpnCount 1
Get-VpnConnection | Select-Object Name, ServerAddress

# 7. Final-fallback port confirmation: answer Q to stop, or Y to continue with 443.
.\Test-FreeSstpServers.ps1 -FinalFallbackOnly -PortMode Non443 -ListOnly
```

For step 5, compare the headers with the specification, not only the count. A correct count with wrong names is still a failure.

For step 6, the new profile name must follow `<country> - <host>` and keep the `-p<port>` suffix for non-443 endpoints.

For step 7, the script must explain that the fallback list contains only port-443 endpoints. `Q` must exit without testing; `Y` must continue with effective port mode `All` and save the snapshot.

> **Never** run `-VerifyExisting` with `YES` on a machine whose profiles you are not prepared to lose. Test removal only on a VM or with profiles you created for testing.
