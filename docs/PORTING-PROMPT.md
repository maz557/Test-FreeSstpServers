# AI Porting Prompt

> **Purpose.** This file is a ready-to-use brief for an AI coding assistant that will reimplement `Test-FreeSstpServers v16.9.0` in another programming language. It does not replace the normative specification; it tells the assistant how to read and apply it. The result must behave like v16.9.0, not merely compile.

---

## 1. How to use this file

1. Open the repository in an AI coding tool that can read local files.
2. Copy the prompt in [Section 3](#3-copy-paste-prompt).
3. Replace every `<PLACEHOLDER>` with your choices.
4. Attach or open the four reference files listed in the prompt.
5. Ask the assistant to work phase by phase and to stop after each phase for review.

The prompt assumes the assistant can read the repository. If your tool cannot read files, paste the relevant sections of `docs/SPECIFICATION.md` into the conversation instead.

---

## 2. What the assistant must know first

- The tool is **Windows-only** because it uses `VpnClient`, `rasdial.exe`, the RAS phonebook, and Windows public-IP behavior. A non-Windows port can reuse the parsers, scorer, CSV writer, and CLI, but cannot provide the VPN workflows without a Windows host or a Windows VM.
- `docs/SPECIFICATION.md` is the **normative contract**. If the reference script and the specification ever disagree, stop and report the conflict; do not guess.
- The reference script is **behavior to match**, not code to translate line by line. A port may use different modules, classes, or idioms.
- Appendix E of `docs/SPECIFICATION.md` is normative for v16.8.0: optional exit-IP quality checks, `Clean` / `BalancedClean` ranking, `-MinPurityScore`, `-LeakCheck`, the 18 appended CSV columns, and the GUI safety rules. Appendix F is normative for v16.9.0: the standalone `-InstallSelectionCsv` mode and the GUI two-phase selection flow. These additions are opt-in; without them, behavior and ranking must match the v16.5.1 baseline described below.
- The published engine accepts a download sample when curl receives **real bytes over HTTP 2xx**, even if the full requested transfer is cut short. `DownloadComplete=False` must not reject the server.
- Clipboard input may be an HTML table, VPN Gate text, or a plain newline-separated `host[:port]` list with optional `#` comments and `=== Country ===` sections. A valid clipboard list is authoritative and skips every network source.
- If the clipboard is empty or unusable, the normal launchers try the primary source, then the VPN Gate supplementary source, then the final plain host list, stopping at the first source that yields servers. The interactive `V` / `C` / `H` / `Q` source prompt appears only after all of those sources fail.
- The normal launchers pass `-AddBestVpnCount -1` and do not ask before the test. After the confirmed servers are displayed sorted by `DownloadMbps` descending (or `SelectionScore` descending in `Clean` / `BalancedClean`), the engine asks for the save count: empty input means the default (`3`, or all confirmed servers when fewer), valid values are `0`-`20`, `0` adds nothing, and invalid input falls back to the default. Direct runs that pass `0`-`20` do not prompt. The normal launcher also passes `-PromptIpQuality`; when the operator answers yes, the opt-in exit-IP quality check runs before the save-count prompt (Appendix E).
- The baseline uses the robust multi-service public-IP lookup. If no public IP is readable, the engine checks the IPv4 default route, can restore a missing physical route or remove a stale route owned by a dead virtual adapter, verifies the direct path, and rolls back unsuccessful changes. A working non-RAS tunnel is reported by adapter and route before the operator chooses to re-check or continue. Without a baseline, no server can become `WORKING_TUNNEL_AND_INTERNET`.
- Existing-profile deletion is a destructive operation. It requires an exact uppercase `YES`, and `-ReportOnly` must never delete.
- With `-VerifyExisting -KeepBestExisting`, only `ACCEPT` profiles with a real `DownloadMbps` value are ranked. Pressing Enter at the retention prompt keeps the three fastest (`TOP 3`) by default; `ALL` keeps every working profile, and `TOP N` keeps a different count. `INCONCLUSIVE`, `SKIPPED`, non-SSTP, and no-speed profiles are always kept, even when the operator chooses `TOP N`.
- Existing-profile dialing tries the stored Windows credentials first. On RAS 645/691/649 it retries once with the configured `Username`/`Password`; RAS 645 is an internal authentication error and must not end the test while a fallback is still possible.
- When the final fallback source is the only source and all of its entries use port 443, the script asks before overriding `-PortMode Non443` to `All`. Declining must stop without testing anything.

---

## 3. Copy-paste prompt

```text
You are implementing a behavior-compatible port of Test-FreeSstpServers v16.9.0.

Target language: <TARGET_LANGUAGE>
Target runtime and OS: <TARGET_RUNTIME_AND_OS>
Packaging/distribution: <PACKAGING>
Repository path: <REPOSITORY_PATH>
Preferred UI: <CONSOLE_OR_GUI>
Anything else: <EXTRA_CONSTRAINTS>

Read these files completely before writing code:
1. docs/SPECIFICATION.md — the normative behavior contract. It wins over every other source.
2. Test-FreeSstpServers.ps1 — the reference implementation. Match its observable behavior.
3. docs/PORTING.md — language guidance, Windows API mapping, and migration phases.
4. docs/TESTING.md — unit, integration, fault-injection, and golden-CSV tests.

Your task:
- Implement the same observable behavior in <TARGET_LANGUAGE>.
- Keep the tool Windows-only unless I explicitly ask for a non-Windows variant.
- Work in phases P0 through P6. After each phase, run the relevant tests and report:
  what is complete, what is not, what differs from the reference, and what you need from me.
- Do not change the public behavior to make the implementation easier.
- Do not modify the reference PowerShell script.
- Do not invent new parameters, statuses, CSV columns, or messages.

Non-negotiable contract:
- All 42 parameters, their aliases, defaults, and ranges. The alias `PortFilter` must work.
- Validation rules V1 through V12, in the same order, with the same messages.
- Exact status, verdict, planned-action, and action-taken strings. Do not translate or rename them.
- CSV schemas and column order: 43 columns for new-server results, 45 for existing-profile checks, 8 for snapshots, 7 for inventory. Use invariant culture, CRLF, and True/False booleans.
- Partial downloads count when curl receives real bytes over HTTP 2xx, even when DownloadComplete=False. Do not require the full requested byte count.
- Existing profiles are removed only after a summary and an exact uppercase YES. -ReportOnly never deletes. INCONCLUSIVE always maps to KEEP.
- -KeepBestExisting ranks only ACCEPT profiles with a real DownloadMbps value. No-speed, INCONCLUSIVE, SKIPPED, and non-SSTP profiles are always kept. A not-retained working profile uses PlannedAction=REMOVE_BY_CHOICE and still requires the final exact YES.
- Only one VPN connection may be active at a time. Clean up temporary profiles in a finally block. Pause later dials after an uncertain RAS state.
- Install only WORKING_TUNNEL_AND_INTERNET servers. Deduplicate by host:port. Never overwrite an existing profile.
- Name new profiles "<country> - <host>", use "Unknown" when the country is empty, and append "-p<port>" for non-443 endpoints.
- Never write credentials to CSV files or logs. Sanitize profile names. Use argument arrays, not shell string concatenation.
- -Help must work before the Administrator check. Every other mode requires the documented environment checks.

Phases:
- P0: domain model, parsers, merger, scorer, CSV writers, and unit tests. No VPN required.
- P1: CLI, V1-V12 validation, mode precedence, and console reporting. -Help and -ListExisting must work.
- P2: TCP probe, temporary profile creation and verification, rasdial, and cleanup.
- P3: route verification, latency, download, status classification, and ranking.
- P4: existing-profile inventory, verification, report-only, controlled removal, and speed-ranked retention.
- P5: top-N installation, credential storage, and duplicate detection.
- P6: parity tests, packaging, and user documentation.

Definition of done:
- The project builds and starts on the target runtime.
- Unit tests cover parsers, host validation, ping/uptime parsing, merging, scoring, V1-V12, CSV serialization, the state machine, speed ranking, the post-results save-count parser, and the default `TOP 3` / `ALL` / `TOP N` parser.
- CSV headers match the reference exactly. A header mismatch is a hard failure.
- The safety tests pass: -ReportOnly never deletes; Enter at the final confirmation, yes, Yes, and Y never delete; only YES deletes; INCONCLUSIVE is kept; a partial download is accepted; no-speed and SKIPPED profiles are never selected by TOP N.
- The golden CSV comparison passes for the same input snapshot and parameters.
- Packaging and usage instructions are complete for the target platform.

Start with P0 only. Show me the proposed project structure and the test plan before writing production code.
```

---

## 4. Phase prompts

If you prefer to review each phase separately, send these follow-ups after the main prompt.

| Phase | Follow-up prompt |
|---|---|
| P0 | "Implement P0 only: domain model, parsers, merger, scorer, CSV writers, and unit tests. Do not call Windows APIs yet. Show the test results." |
| P1 | "Implement P1: CLI, V1-V12 validation, mode precedence, and console reporting. `-Help` must work without Administrator rights. Do not dial yet." |
| P2 | "Implement P2: TCP probe, temporary profile creation and verification, `rasdial`, and cleanup. Use mocks for tests; do not require a real VPN in CI." |
| P3 | "Implement P3: route verification, latency, download, status classification, and ranking. Preserve the partial-download rule." |
| P4 | "Implement P4: existing-profile inventory, verification, report-only, controlled removal, and speed-ranked retention. Preserve the exact-YES rule, scope fidelity, and the REMOVE_BY_CHOICE exclusions." |
| P5 | "Implement P5: top-N installation, `RasSetCredentials`, duplicate detection, and profile naming. Never overwrite an existing profile." |
| P6 | "Implement P6: golden CSV comparison, safety tests, packaging, and documentation. Produce the release checklist." |

---

## 5. Non-negotiable checklist

Use this list during review. Every item must be confirmed by a test or a code review.

### 5.1. CLI and validation

- [ ] 42 parameters, exact names, aliases, defaults, and ranges.
- [ ] `-PortFilter` alias for `-PortMode`.
- [ ] Final-fallback confirmation when a 443-only list conflicts with `-PortMode Non443`.
- [ ] `-Help` before the Administrator check.
- [ ] `V1`–`V12` in the documented order, with the documented messages.
- [ ] Mode precedence: Help → validation → environment → ListExisting → Verify/Prune → normal.
- [ ] `-ListExisting` and `-ListOnly` still pass the environment checks.

### 5.2. Data and reports

- [ ] New-server CSV: 43 columns in the exact order.
- [ ] Existing-profile CSV: 45 columns in the exact order.
- [ ] Snapshot CSV: 8 columns.
- [ ] Inventory CSV: 7 columns.
- [ ] `$null` becomes an empty field; booleans are `True`/`False`; decimals use a dot; lines end with CRLF.
- [ ] Sorting: results by `DownloadMbps` descending, null last, independent of `RankMode`.
- [ ] Scores: speed normalized to the fastest, latency normalized to the lowest, `Balanced = 0.7 * Speed + 0.3 * Latency`.

### 5.3. New-server workflow

- [ ] TCP probe, temporary profile, stored host/port verification.
- [ ] RAS 633 retry, 638 classification, network timeout, and other dial failures.
- [ ] Robust baseline lookup; bounded, verified, reversible default-route repair; no-baseline runs can only reach `CONNECTED_IP_UNKNOWN`/`CONNECTED_NO_DOWNLOAD`.
- [ ] Route check, tunnel latency, and partial-download acceptance.
- [ ] Cleanup in `finally`; pause later dials after an uncertain RAS state.
- [ ] Only `WORKING_TUNNEL_AND_INTERNET` servers are eligible for installation.
- [ ] New profile names combine the country and host (`<country> - <host>`), use `Unknown` when the country is empty, and append `-p<port>` for non-443 endpoints.
- [ ] The normal launchers pass `-AddBestVpnCount -1`; after the confirmed servers are shown sorted by `DownloadMbps` descending, the engine asks for the count. Enter accepts the default (`3`, or all available when fewer), `0`-`20` is valid, invalid input falls back to the default without being executed, and direct runs that pass `0`-`20` do not prompt.

### 5.4. Existing-profile workflow

- [ ] Inventory both phonebooks; detect name collisions and split tunneling.
- [ ] Skip non-SSTP profiles with `NOT_SSTP_SKIPPED`.
- [ ] Multi-attempt TCP, stored-credential dial, fallback credentials, and transient retries.
- [ ] Clipboard parsing accepts HTML tables, VPN Gate text, and plain `host[:port]` lists with `#` comments and `=== Country ===` sections.
- [ ] A valid clipboard list is authoritative and skips every network source.
- [ ] An unusable clipboard falls back to the primary source, then VPN Gate, then the final plain host list; the `V` / `C` / `H` / `Q` prompt appears only when all sources fail.
- [ ] `ACCEPT` → `KEEP` (or `REMOVE_BY_CHOICE` only when `-KeepBestExisting` selected it), `REJECT` → `DELETE`, `INCONCLUSIVE` → `KEEP`.
- [ ] `-ReportOnly` never deletes.
- [ ] Only exact uppercase `YES` deletes.
- [ ] Remove only the tested scope; verify removal afterward.
- [ ] `-KeepBestExisting` ranks only `ACCEPT` records with a real `DownloadMbps`; tie-break by latency ascending (null last), then name.
- [ ] Empty input at the retention prompt keeps `TOP 3` when more than three profiles are rankable; with three or fewer it keeps all.
- [ ] `ALL`, and `TOP N` with `N >= ranked count`, keep every working profile.
- [ ] `INCONCLUSIVE`, `SKIPPED`, non-SSTP, and no-speed profiles are never offered for removal.
- [ ] Retention is disabled after an uncertain-RAS pause; only rejected profiles remain removable.

### 5.5. Safety and privacy

- [ ] One VPN connection at a time.
- [ ] No credentials in CSV or logs.
- [ ] Profile names sanitized.
- [ ] Argument arrays, not shell strings.
- [ ] No command execution from source content.
- [ ] Timeouts on every external operation.

---

## 6. Definition of done

A port is ready for review only when all of the following are true:

1. The build is reproducible from a clean checkout.
2. Unit tests pass without a VPN or Administrator rights.
3. CSV headers are byte-for-byte identical to the reference for all four schemas.
4. The golden CSV comparison passes for at least one saved snapshot.
5. The safety tests pass:
   - `-VerifyExisting -ReportOnly` makes no changes.
   - Enter, `yes`, `Yes`, and `Y` keep every profile.
   - Exact `YES` removes only rejected profiles and explicitly not-retained working profiles in the tested scope.
   - `INCONCLUSIVE` is always kept.
   - A partial download with real bytes is accepted.
   - `TOP N` never selects `INCONCLUSIVE`, `SKIPPED`, non-SSTP, or no-speed profiles.
   - Declining the final confirmation leaves every removal candidate in place.
6. `-Help` works without elevation.
7. Packaging and usage instructions are complete.
8. Known differences are documented; there are no silent differences.

---

## 7. Common mistakes to reject

| Mistake | Why it is wrong |
|---|---|
| Requiring a complete download | Violates the v16 rule: real partial bytes are accepted. |
| Translating status strings or CSV headers | Breaks compatibility and golden tests. |
| Treating `INCONCLUSIVE` as removable | Violates the safety contract. |
| Removing a no-speed working profile with `TOP N` | Only `ACCEPT` records with a real `DownloadMbps` are rankable. |
| Retention default assumed to be `ALL` | The v16.3.0 default is `TOP 3`; only an explicit `ALL` keeps every working profile. |
| Clipboard treated as HTML-only | Plain newline-separated `host[:port]` lists must parse; do not require table markup. |
| Fetching network sources despite a valid clipboard list | A valid clipboard list is authoritative; skip the primary, supplementary, and final sources. |
| Showing the source prompt before trying the fallback sources | Try primary, then VPN Gate, then the final plain host list; show `V` / `C` / `H` / `Q` only when all of them fail. |
| Prompting for the save count before the test | Show the confirmed servers sorted by `DownloadMbps` descending, then prompt; `-AddBestVpnCount -1` selects the interactive engine mode, while direct runs that pass `0`-`20` stay non-interactive. |
| Assuming `Get-VpnConnection` sees every tunnel | SoftEther, WARP, WireGuard, OpenVPN, sing-box, Amnezia, and Hiddify adapters can own the default route without a RAS profile. |
| Repairing routes without verification and rollback | Repair only when no public IP is readable; verify the direct path and restore every change if it still fails. |
| Expecting green results without a baseline | Without a baseline, connected servers can only be `CONNECTED_IP_UNKNOWN` or `CONNECTED_NO_DOWNLOAD`. |
| Accepting `yes`, `Yes`, or `Y` for deletion | Only exact uppercase `YES` is allowed. |
| Deleting from the other phonebook scope | The tested scope is the only valid scope. |
| Running VPN dials in parallel | Corrupts public-IP and RAS results. |
| Writing credentials to CSV or logs | A privacy and security defect. |
| Naming profiles after the host only | The naming rule combines the country and the host. |
| Replacing argument arrays with shell strings | Increases injection risk. |
| Skipping `finally` cleanup | Leaves temporary profiles and uncertain RAS state. |
| "Improving" behavior without a version bump | Breaks behavioral parity. |

---

## 8. Suggested first message to the assistant

If you want a short start instead of the full prompt, send this first:

```text
Read docs/SPECIFICATION.md, docs/PORTING.md, docs/TESTING.md, and
Test-FreeSstpServers.ps1 completely. Then propose a project structure
and a P0 test plan for a <TARGET_LANGUAGE> port. Do not write production code
yet. Treat the specification as normative and preserve all 42 parameters,
V1-V12, status strings, CSV schemas, and safety rules.
```

After the assistant responds, send the full prompt in [Section 3](#3-copy-paste-prompt) with your choices filled in.

---

## 9. Hand-off checklist

- [ ] Target language, runtime, and packaging are recorded.
- [ ] The four reference files were read completely.
- [ ] Phase plan is agreed.
- [ ] Unit tests exist before Windows integration.
- [ ] CSV header comparison is automated.
- [ ] Safety tests are automated or documented as manual VM tests.
- [ ] Known differences are listed in the port's README.
- [ ] The port's documentation states that it is based on v16.9.0 behavior.
- [ ] The port does not claim to be an official release unless the maintainer says so.

---

*This prompt is a tool for implementers. It does not grant permission to change the v16.9.0 behavior contract.*
