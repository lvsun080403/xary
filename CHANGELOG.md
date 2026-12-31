# Changelog

## 2.2.0 — 2026-12-31

### Added — faster macOS recovery
- Panel watchdog follows newly appended WebSocket reset errors for the active outbound. A fresh
  burst (at least six `connection reset by peer` rows, logger address/port matched, spanning two
  distinct seconds within five seconds) schedules an early health probe. It never switches by
  itself, ignores stale or replayed rows, respects pins/direct mode and the 120 s cooldown. While
  unhealthy, the first two retries run about 5 s apart; normal cadence remains 15 s.
- `_find_replacement()` tries the current WebSocket node with a fresh adaptive Cloudflare entrance
  first. If that still fails, candidates are checked in small isolated batches of at most two for
  two health rounds on temporary loopback ports. The live core keeps running during trials.
- Qualified backups are ranked by a single synthetic 64 KiB zero-byte upload to
  `speed.cloudflare.com` through each probe port. The score is a coarse upload tie-breaker only;
  it cannot qualify an unhealthy candidate or reject the only one.
- Work backend responsiveness keeps the current route alive in addition to the regular probe
  targets. A sleep gap resets observation; commit revalidates process/config snapshots and
  restores prior files on stop/start failure. Latency refreshes move to a background cache shared
  with manual refreshes to keep probes and UI responsive.
- After a real switch, `/api/status` exposes `route_check: "isolated-v2"` and a 90 s `work_health`
  audit: public Work endpoint reachability plus counts of newly appended local Codex desktop log
  events (connected/disconnected, history responses, request and heartbeat timeouts). It reads
  counters, not chat content, does not mark conversations read and does not modify the network.
- `mac/source/route-test.py`: offline route-recovery scenarios (fast probe, reset-burst window,
  cooldown, pin/direct suppression, same-node re-entry, commit rollback, score ranking, Work
  health and log-event filtering). Previous panels are archived under
  `mac/system/rollback/v12/` and `v13/`; `mac/system/rollback/v14/` is not needed for this release.

### Added — transfer-aware Windows recovery
- `auto-switch.ps1` on a reachable route runs a fixed bidirectional sample about every 30 minutes:
  279 KiB (285,696 zero bytes) upload to `speed.cloudflare.com/__up`; 512 KiB download from
  `/__down`. Upload at ≥ 8 s is slow; download at ≥ 8 s is slow only when the ChatGPT homepage is
  also ≥ 9 s. Two consecutive slow rounds in the same direction start evaluation; a direction
  change or healthy sample resets the counter. Normal estimated traffic is about 37 MiB/day.
- On slow-transfer evaluation, candidates are tried in order another CF entrance → REALITY/TCP
  2053 → REALITY/TCP 443. Each must pass two isolated health/throughput rounds, still be about
  30% better than the observed delay (limit `min(6 s, 0.70 × delay)`) on a repeat slow-direction
  measurement, and remain fresh at commit. Post-switch throughput/exit validation restores the
  previous route when acceptance fails. Cooldown is 300 s; pins remain authoritative.
- Manual `双向传输检查.cmd` / compatibility `上传检查.cmd` run `auto-switch.ps1 -UploadCheck`,
  print both directions and never switch. New root launchers bring the archive to seven entries.
  `xary-setup.ps1` state moves to `xary-unified-31b.json` and the watchdog state to
  `auto-route-31b.json`; the setup manifest and trusted pins are refreshed, and existing managed
  deployments upgrade in place.
- `docs/connection-recovery.md` (both platforms) and rewritten Windows guides document mechanisms,
  privacy, operation and limits. Upstream sanitized Windows notes are archived as
  `docs/windows-duplex-2026-12-31-b.zh-CN.md`.

### Changed / packaging
- macOS runtime panel, sanitized runtime metadata and v12/v13 rollback copies updated from the v14
  sanitized snapshot. The only local source change for cross-platform testing guards `os.fchmod`
  on Windows; POSIX behavior is unchanged.
- Windows scripts, policies, rules and presets synced from the 2026-12-31-b sanitized build;
  manifest raw bytes and watchdog self-checks remain exact. Public bundles stay sanitized and
  Windows `installable: false` still refuses to modify a machine.
- README/README.zh-CN, macOS and Windows docs, repository roadmap and `VERSION` updated for 2.2.0.
  Windows repository layout is now represented by `win/launchers`, `win/scripts`, `win/presets`,
  `win/rules` and `win/policies`; Release archives keep the flat runnable `win\` beside launchers.

### Evidence boundary
- Repository validation is offline/static: macOS route scenarios on temporary copies, Python
  compile/syntax and JSON checks, PowerShell AST parsing, shell syntax and packaging/hash audits.
  No live tunnel, UAC prompt, reboot, Wi-Fi roam, voice session or authenticated chat was exercised
  while preparing the public repository. Upstream full-build reports describe the field behavior
  and simulated scenarios; see the two recovery documents for specific observations and caveats.
  Recovery is not a guarantee of lower model latency or restored media in every third-party app.

## 2.1.0 — 2026-12-30

### Added — adaptive Cloudflare edge (Windows + macOS generator)
- Windows `cf-edge.ps1`: public-IPv4 candidate pool from verified cache, DNS and twelve seeds
  (deduplicated, max 14); parallel TCP/TLS/WebSocket handshake checks with normal certificate
  validation; real-engine route acceptance in latency order, three candidates per batch within a
  70 s budget. A complete ChatGPT page download is required; API error codes alone do not pass.
- `cf-edge.json` stores measured metadata and template/config SHA-256; the verified generated
  config lives in `cf-runtime/client-cf.json`. Exhausted candidates try DNS through the same
  acceptance checks; total failure preserves the last verified runtime. Cache from another host,
  wrong template or edited runtime is rejected.
- Generated runtime adds an unmuxed `chatgpt-remote` outbound for the main domain and muxed
  `chatgpt-cf` (concurrency 4) for other subdomains, keeping backend/executor/`ws` on the regular
  proxy. Other routes and REALITY are unchanged.
- Windows watchdog re-tests after an in-memory interface/address/gateway change (180 s cooldown,
  15 min retry after failure) and supports `刷新CF入口.cmd` on demand. Healthy primary nodes are
  not replaced by a refresh.

### Changed
- `win/scripts/xary-setup.ps1`: seven configurations, updated pinned payload manifest, fifth root
  launcher `刷新CF入口.cmd`, plan file `xary-unified-30c.json`, compatible upgrade/rollback.
- Windows package uses the canonical nested layout: five launchers at root and the runtime under
  `win\`. Repository copies live in `win/scripts`, `win/presets` and `win/launchers`.
- `mac/runtime/make-config.py`: optional WS edge selection with injectable DNS/WS probes, atomic
  metadata cache, verified TLS handshake, fastest-passing address, old DNS fallback on failure.
  Regular REALITY/hysteria2 nodes, direct mode and routing toggles keep existing behaviour.
- `mac/system/rollback/v11/make-config.py` (and the earlier rollback copy) are kept for a
  standalone generator rollback in a separate extracted copy; see `docs/cf-edge.md`.
- New `tests/test_make_config.py`; CI also runs the unittest suite. Docs `cf-edge.md`, routing,
  Windows setup and sanitization notes updated; `VERSION` = `2.1.0`.

### Evidence boundary
- Repository checks: injected unit tests, PowerShell AST parsing, manifest/hash and packaging
  verification. No live tunnel was run here. Upstream reports one bounded Windows field round
  (14 candidates, six handshakes, selected edge 2.172 s handshake and complete HTTP 200 page
  3.127 s) and isolated refresh/rollback simulations; see `docs/cf-edge.md` for numbers and
  limits. Public bundles remain sanitized and `installable: false`.

## 2.0.0 — 2026-12-30

Two platform-level updates plus a companion project: an opt-in local ChatGPT Relay for macOS,
and a planned, reversible unified Windows setup. The app's core routing model and server-side
BBR kit are unchanged. The public packages remain sanitized; the Windows bundle explicitly
refuses installation until rebuilt with private inputs.

### Added — macOS ChatGPT Relay (opt-in component 1.0.0)
- `mac/system/relay/` — source, build script, README, component CHANGELOG and manifest for
  Xary ChatGPT Relay: temporary host-scoped resolution for `chatgpt.com` → loopback TCP worker →
  Xary's local HTTP inbound. Apple silicon, macOS 14+; no TLS interception, certificate install,
  packet capture or hosts edit. Subdomains remain on ordinary DNS.
- Five explicit operator actions: `01-Install.command`, `02-Check.command`, `03-Pause.command`,
  `04-Resume.command`, `05-Uninstall.command`. Installation is an administrator-authorized
  system LaunchDaemon; deleting the zip does not remove it. Pause restores ordinary resolution;
  uninstall removes the service and scoped configuration. The C worker drops privileges.
- `docs/xary-relay.md` — data path, requirements, operator commands, state interpretation,
  system-wide scope and evidence limits. Upstream reports functional/privacy checks on macOS
  27.3; these are not an independent speed benchmark or a remote-session fix.

### Added — Windows unified setup
- `win/scripts/xary-setup.ps1` + `xary-hosts.ps1`, root `一键部署.cmd`, `部署前检查.cmd`,
  `连接检查.cmd`, `一键还原.cmd`. Flat, portable layout for PowerShell 5.1; no MSI, service,
  TUN or .NET runtime.
- One saved deployment plan distinguishes created resources from existing ones. Validate all
  six configs with `xray run -test`, account for the primary route and three relay roles,
  verify nine local listener owners/ports, then enable the system proxy. Failure stops the
  plan; first-install rollback restores captured settings. Undo preserves unrelated entries
  and moves managed payloads to a dated backup.
- Hosts edits are limited to uniquely marked blocks with backup, expected-hash recheck,
  conflict/duplicate/partial-line refusal and rollback on write failure.
- `%APPDATA%\dsh-proxy\xary-unified-30b.json` records original startup/proxy state and plan.
  Older voice/sync entry points become compatibility wrappers over the unified entry.
- `docs/win-unified-setup.md` — layout, role matrix, reversible surface, sanitization and test
  boundary. Public `deploy.json` has `installable: false`; the setup pins raw manifest/helper
  digests (including CRLF-sensitive `deploy.json` and `durable-relay.json`) and refuses install.

### Changed
- Windows watchdog `auto-switch.ps1` now supervises voice/durable/executor relays from the
  unified layout, with pin/mapping/port guards and strengthened automatic-route behavior.
  Client presets refreshed under `win/presets/`: `client-tcp.json`, `client-tcp443.json`,
  `client-cf.json`, `skydive-relay.json`, `durable-relay.json`, `codex-executor-relay.json`.
- `mac/runtime/make-config.py` — optional v11 ChatGPT edge routing for the existing `LA-CF-WS`
  node only: prefer `198.51.100.21` when present in DNS, add a Mux outbound + Work sync TCP
  rules, keep root remote streams unmuxed; direct mode, other nodes and regular proxy path
  unchanged. `mac/source/pathcheck.py` follows the sanitized `203.0.113.11` example.
- `.gitattributes` protects byte-exact Windows manifest/relay payloads; `.gitignore` excludes
  locally built relay binaries under `mac/system/relay/bin/`.
- READMEs, macOS guide, changelog and desensitization notes updated; `VERSION` = `2.0.0`.
- Companion repository [`lvsun080403/dot-codex-local`](https://github.com/lvsun080403/dot-codex-local):
  portable codex-local delivery skill, official Windows Codex CLI queue with local receipts.

### Verified and not claimed
- Repository/static checks only for this publication: original macOS release manifest verified
  by the upstream packer; curated Windows asset built from the sanitized tree only; hashes,
  file modes and secrets scanned before upload. No live macOS relay or Windows UAC/reboot/live
  tunnel acceptance was rerun here. Upstream report covers functionality on its test machines;
  speed, voice/session quality and service availability are not guaranteed.

## 1.9.0 — 2026-12-30

Windows: the desktop Codex client's two backend names get loopback relays, and the watchdog
keeps the new executor relay alive. The macOS app/runtime, the server and the routing table are
unchanged.

### Added
- `win/scripts/codex-executor-relay.json` — one `dokodemo-door` inbound on `127.79.17.6:443`
  for `codex-cloud-environments.chatgpt.com`, forwarded through Xary's local HTTP inbound on
  `127.0.0.1:10810`. Plain TCP relay: no TLS interception, no certificate replacement, no app
  data reset. The upstream package used HTTP `10809`; this copy matches the repository presets.
- `win/scripts/durable-relay.json` — reference copy of the older backend relay on
  `127.79.17.5:443` (`codex-cloud-backend.chatgpt.com`). Kept for inspection and optional
  supervision; `sync-setup.ps1` never creates or removes its mapping.
- `win/scripts/sync-hosts.ps1` — elevated helper that backs up `hosts` (`hosts.bak-YYYY-MM-DD[-n]`)
  and adds or removes only the line marked `Xary-Codex-Executor-20261230`; refuses duplicates,
  conflicts and hand-edited managed lines.
- `win/scripts/sync-setup.ps1` — portable `-TestOnly` / enable / `-Undo`: pinned-config hash and
  `xray run -test`, starts the executor relay if absent, probes HTTPS through loopback with
  `curl --resolve`, installs the marked hosts line, then re-probes through normal resolution.
  Undo removes only that line and stops the executor relay; durable relay, voice mapping and
  hosts backups stay untouched.
- `win/scripts/启用同步转发.cmd`, `还原同步转发.cmd` — double-click entry points.
- `mac/Mac-Codex-check.sh` — optional read-only diagnostic: aggregate counts of seven recent
  client-log failure signatures plus direct-versus-Xary HTTPS timings for `chatgpt.com` and the
  two backend names. Prints no raw logs, chat text, host IDs or credentials; syntax-checked with
  `bash -n`, not runtime-tested on macOS.
- `docs/codex-relay.md` — architecture, supervision rules, install/undo, measured results and
  limits. `docs/codex-sync-2026-12-30.zh-CN.md` keeps the original Chinese field record.

### Changed
- `win/scripts/auto-switch.ps1` — `-Watch` calls `Start-CodexRelays` each round before the voice
  relay check and health tick. A relay starts only if its exact hosts mapping is present, its
  loopback port is not already listening, and its config matches the SHA-256 pin
  (`153B6031…` executor, `1D0CDBEF…` durable). Edited configs are not auto-launched. The
  single-instance mutex and existing voice supervision are unchanged.
- README / Windows guides / desensitization notes updated for 1.9.0.

### Verified and not claimed
- Upstream full-package field notes: both relays listening with established connections;
  `chatgpt.com` returned 200, exit IP and Cloudflare `LAX, US` unchanged; executor root
  returned 404 (reachability only). Two backend instances re-established around 00:14 local
  time; the executor connected at 00:19:25 on attempt 845; no new retries of either class were
  seen until 00:25. Hosts-helper round-trip/duplicate/conflict checks and six simulated setup
  checks passed. No destructive disconnect or full-machine rollback was run on live sessions.
- Not proved: Windows as a client still logged `Remote environment is offline`; on the Mac the
  title appeared but the body stayed very slow or blank — **two-way acceptance did not pass**.
  This is a reachability repair, not a promise that remote sessions, models or voice become
  instant.
- Repository build checks: both normalised relay configs pass `xray.exe run -test` with the
  bundled 26.11.9 binary; all three PowerShell scripts parse under Windows PowerShell 5.1;
  `sync-setup.ps1 -TestOnly` passes; the Mac script passes `bash -n`. No live relay traffic was
  sent from this sanitized repository.

## 1.8.0 — 2026-12-19

Server-side BBR tuning and the benchmark that justified it; the macOS app, the Windows scripts
and the routing table are unchanged.

### Added
- `mac/system/linux/` — BBR drop-in configs for Debian 12 (`modules-load.d/90-xary-bbr.conf`,
  `sysctl.d/90-xary-bbr.conf`), the original CUBIC setting (`original.conf`), `revert.sh`, and a
  README covering read-only checks, equal-environment migration and rollback.
- `docs/network-2026-12-19.zh-CN.md` — interleaved CUBIC / BBR runs on one Mac and one node:
  ChatGPT home HTML 4.40 s → 2.81 s (−36.2%), 256 KiB download 7.28 s → 2.84 s (−61.0%),
  Google home 2.05 s → 2.08 s (+1.7%); TTFB 1.22 → 1.41 s. Per-port Google retest: REALITY 2053
  kept (new connection 1.53 s vs 2.27 s on 443). Full sample lists included.
- `docs/xary-session.md` — v10 session record.

### Notes
- The app never touches the server. BBR applies to new connections only (existing ones may stay
  on CUBIC); `fq_codel` is kept; no reboot was performed; boot-time persistence was written and
  reviewed but not tested by reboot.
- Windows voice-network docs from 1.7.0 carry over unchanged.

## 1.7.0 — 2026-12-19

Windows: the ChatGPT desktop app's realtime voice path gets a loopback relay, auto-route probes
ChatGPT itself and gains a REALITY/TCP-443 fallback. macOS side is unchanged.

### Added
- `win/scripts/skydive-relay.json` — six `dokodemo-door` inbounds on loopback
  (`127.79.17.1:443` → `chatgpt.com`, `127.79.17.2:443` → `ab.chatgpt.com`, `127.79.17.3/.4`
  `:80/:443` → `c.pki.goog` / `i.pki.goog`), one HTTP outbound to `127.0.0.1:10810`. Plain TCP
  forwarding, no TLS interception, no certificate replacement.
- `win/scripts/voice-hosts.ps1` — adds / removes two marked blocks in `hosts`
  (`# Xary Voice PKI 20261219 begin`, `# Xary Skydive 20261219 begin`) for the four exact
  names, with conflict + duplicate checks and a `hosts.bak-yyyy-MM-dd` backup; refuses to apply
  while the loopback addresses are not owned by `xray.exe`.
- `win/scripts/voice-pki.ps1` — inserts the rule
  `{"type":"field","domain":["full:c.pki.goog","full:i.pki.goog"],"outboundTag":"proxy"}` at the
  top of `presets/client-tcp443.json`, `client-tcp.json` and `client-cf.json`, preflights each
  config with `xray run -test -c stdin:`, keeps `.bak-yyyy-MM-dd`, restarts the running primary
  core, rolls back on failure; `-Undo` removes the exact rule.
- `win/scripts/voice-setup.ps1` — starts the relay, installs the hosts block (elevates once),
  verifies `chatgpt.com/robots.txt` and `ab.chatgpt.com/` through the loopback addresses with
  `curl --resolve`; `-TestOnly`, `-Undo`.
- `win/scripts/启用语音网络.cmd` / `还原语音网络.cmd` — GBK double-click entry points for the two
  halves, in the safe order (undo removes hosts and stops the relay before touching the rules).
- `win/presets/client-tcp443.json` — REALITY/TCP on port 443 as a hand-written preset.
- `win/rules/rules.yaml` records the PKI rule as the first section; `win/rules/rules.json` carries
  it as the first rule.
- `docs/win-voice-network.md` — relay diagram, files, install / remove, auto-route interaction,
  limits and the 2026-12-19 measurements (STUN 3/3, TCP 5/5, `robots.txt` 200, `ab` 403,
  `/realtime/sd` 405, TLS pass).

### Changed
- `win/scripts/auto-switch.ps1` — the probe is now ChatGPT through the running core:
  `https://chatgpt.com/robots.txt`, then `https://codex-cloud-backend.chatgpt.com/` (statuses
  200/204/401/403/404/405/429 within `-FailTT`). One lost round is ignored; two consecutive lost
  rounds open a 180 s cooldown after the last switch. Every alternate candidate is proven on its
  own temporary loopback port (HTTP inbound only, two probe targets) before the live core is
  touched; the current line is re-probed right before the swap and abandoned if it came back;
  the new line is re-probed after the swap and the old node restored on failure. If the core is
  not running a tick starts the pinned node, else `cf`, else the lowest rank. `-Watch` also
  supervises `skydive-relay.json` while the voice hosts block is present.
- `win/scripts/auto-nodes.json` / built-in defaults — three candidates by `rank`: `tcp443`
  (REALITY/TCP 443, rank 5) → `tcp` (REALITY/TCP 2053, rank 10) → `cf` (VLESS/WS, rank 40).
- `win/presets/client-tcp.json` and `client-cf.json` — PKI rule at the front of the routing table.
- `win/README.md`, `win/scripts/README.md`, `README.md`, `README.zh-CN.md`,
  `docs/session-log.zh-CN.md`.

### Unchanged
- macOS app, panel, `XaryProxySync`, LaunchAgents and runtime; `make-config.ps1`,
  `switch-proxy.ps1`, `v2rayN/` and the `rules.json` sections below the PKI rule.
- `ProxyOverride` stays a fixed list; node IPs are still not appended automatically.

## 1.6.0 — 2026-12-19

macOS: new user-level `XaryProxySync` LaunchAgent so the original ChatGPT desktop app — which only
reads proxy environment variables — can use Xary when launched from its own icon. Windows side is
unchanged.

### Added
- `mac/source/Sync.swift` → `XaryProxySync` (arm64, ~105 KB): `--watch` loop (every ~4 s, listener
  re-checked every 60 s) that turns Xary's real state — system HTTP/HTTPS proxy at
  `127.0.0.1:10810`, `xray.pid` alive with the exact `runtime/xray` executable path, and that pid
  as the only listener on 10810 — into `launchctl setenv` session variables `HTTP_PROXY`,
  `HTTPS_PROXY`, `NO_PROXY`, `NODE_USE_ENV_PROXY=1`; unset on deactivate; never overwrites values
  already present (`existing-<VAR>`); ownership marker + value-match guard on unset.
- `mac/system/install-sync.sh` (idempotent, version-guarded, rewrites plist path to the current
  home, lints and bootstraps `local.xary.proxy-sync.plist`), `check-gpt.command` (read-only: env
  check, running ChatGPT process env, last-10-min retry/fallback counts from local Codex logs),
  `rollback-sync.command` (bootout, `--remove`, archive to `XaryProxySync.disabled-<ts>`),
  `local.xary.proxy-sync.plist`.
- `docs/chatgpt-env-sync.md` — state table, install/check/rollback, limits, build, and the single
  2026-12-19 measurement (cloud connection initialised ≈1.68 s after relaunch, zero retries /
  fallbacks in the first ~5 minutes).
- `mac/build-app.sh` now also compiles `Sync.swift` and runs `--selftest`.
- README (EN / 中文), `mac/README.md`, `docs/session-log.zh-CN.md` (2026-12-19 entry).

### Changed
- `mac/runtime/node.example.json` carries `"auto_selected": true`, matching the v9 runtime snapshot;
  the active node stays `LA-REALITY-2053`, auto-route on, no pin. `nodes.json`, `settings.json`,
  panel, routing rules, shell app and the Windows tree are unchanged from 1.5.1.

## 1.5.1 — 2026-12-16

State-only update, no code changes. The 12-16 macOS snapshot unpinned the node and moved the active
exit to `LA-REALITY-2053`; this release makes the shipped template and package runtime agree with it.

### Changed
- `mac/runtime/node.example.json` is now the REALITY node `LA-REALITY-2053` (`:2053`, `www.cloudflare.com`,
  `xtls-rprx-vision`) with no `pinned` flag — i.e. a plain auto-routed node. 1.5.0 shipped the WS
  node template with `pinned: true`.
- Release packages regenerate `runtime/node.json` (and the copy inside `XaryNative.app`) from
  `node.example.json`, so a fresh extract starts on `LA-REALITY-2053` instead of the 1.5.0
  auto-selected WS node.
- `docs/session-log.zh-CN.md`: 2026-12-16 entry — on campus Wi-Fi the CF-WS tunnel timed out, the
  manual pin was cleared, and REALITY-2053 was measured at 1.0–1.2 s latency with ~1.2–1.5 s GPT TTFB;
  `nodes.json`, `settings.json` and the panel are unchanged from v7.

## 1.5.0 — 2026-12-15

A pin stays a pin, and the example configs match the new server layout (REALITY 443/2053 + VLESS-WS
behind a named Cloudflare Tunnel).

### Changed
- **macOS panel: a manually pinned node is never auto-unpinned or switched away.** It is still
  probed every 15 s and unhealthy rounds are logged (`锁定节点 … 探测不健康 … 保持锁定不切换`), but
  the auto-route thread no longer clears `pinned` after three bad rounds. On 2026-12-15 the old
  watchdog moved a Mac off the pinned WS node while the REALITY fallback was stalled by the ISP,
  leaving the machine without an exit for several minutes.
- Windows `auto-switch.ps1`: when the core is not running, the fallback starts the `cf` node
  (Cloudflare tunnel) instead of the lowest-rank node (`tcp`); it falls back to lowest `rank` only
  when no `cf` entry exists.
- Windows: new `scripts/auto-pin.json`, shipped pinned to `cf`. `win/auto-pin.json` is runtime
  state and is ignored in git.
- `mac/runtime/nodes.example.json` reduced to the three-node layout: `LA-REALITY` (:443),
  `LA-REALITY-2053` (:2053), `LA-CF-WS` (VLESS-WS through the tunnel). The two hysteria2 nodes and
  `LA-REALITY-22` are gone; `node.example.json` is the WS node with `pinned: true`.
- README (EN / 中文) and `docs/architecture.md`, `mac/README.md`, `win/README.md`: auto-route
  sections rewritten to the actual 1.4.3+ algorithm (three-target parallel probe, 2-round candidate
  verification, 10-minute `bad.json` blacklist, rollback to the previous node) and the new pin
  semantics.
- New `docs/server-migration-2026-12-15.zh-CN.md`: the 12-15 server move — Xray 26.11.9, REALITY
  on 443/2053, VLESS-WS on 127.0.0.1:8080, named Cloudflare Tunnel over QUIC (http2 tried and
  reverted), and the Mac / Windows / mobile changes. `docs/session-log.zh-CN.md` gains the
  2026-12-15 entry.

### Fixed
- `git grep` no longer finds a mixed set of example addresses: every placeholder node in the repo
  uses `203.0.113.10`.

### Upgrading
- Replace `mac/runtime/panel/server.py` (restart the panel) and `win/scripts/auto-switch.ps1`.
  Existing `node.json` / `auto-pin.json` pins keep working unchanged.

## 1.4.6 — 2026-12-14

### Windows — watchdog hardening: one instance, bypass list kept

Two small holes in `win/scripts/auto-switch.ps1` let a working install quietly go bad.

- **Two `-Watch` watchdogs could run at the same time.** The startup folder is easy to
  double-fill — copy the shortcut and both copies point at the same script, each with its
  own timer, each free to start nodes and switch by its own reckoning. `-Watch` now takes
  a named mutex (`Local\XaryAutoSwitchWatch`); the second instance logs
  `已有守护实例在运行，本实例退出` and exits.
- **`Enable-SysProxy` left `ProxyOverride` alone.** Whatever list was already there stayed,
  so if another client had rewritten it (v2rayN does this on every start), the local
  bypass entries were gone and the next start silently proxied sites that should connect
  directly. `Enable-SysProxy` now writes a standard local bypass list
  (`localhost;127.*;10.*;172.16.*;192.168.*;<local>`) before notifying WinINET. A
  deployment that needs more entries (its own management panel, for instance) edits the
  list after the watchdog starts or uses `start-proxy.ps1`.
## 1.4.5 — 2026-12-14

### Windows — auto-switch could do nothing at all, and silently

The watchdog on Windows (`win/scripts/auto-switch.ps1`) had one bad minute of state
handling that disabled the whole feature, and a node start that never told Windows
about the proxy it had just brought up.

- **`Read-State` returned `$null` on an empty or truncated `auto-state.json`.** The next line,
  `$st.lastTT = $tt`, then threw `The property 'lastTT' cannot be found on this object` on every
  tick. The `-Watch` loop caught it, logged it, and slept — so the log filled with the same
  exception every 60 s while no node was ever probed or switched. State is now built from a
  default object and each field is copied only if it exists; a corrupt file yields `fail=0`.
- **`Save-State` was not atomic.** A process kill mid-write leaves a 0-byte file, which is
  exactly the input that broke `Read-State`. It now writes `auto-state.json.tmp` and moves it
  into place.
- **`Start-Node` now enables the system proxy** (`ProxyEnable=1`, `ProxyServer=127.0.0.1:<http port>`)
  and notifies WinINET, so a node brought up by the watchdog or `-Force` is actually used by
  browsers. Previously only `start-proxy.ps1` touched the registry; if the proxy had been
  switched off, a running core sat there serving nobody.
- **Health probes pass `--ssl-no-revoke`.** On machines where Schannel's revocation check cannot
  reach the CA (`CRYPT_E_REVOCATION_OFFLINE`), `curl` exited 35 and every healthy node looked dead.

## 1.4.4 — 2026-12-14

### Docs — the day the address stopped working

An address can stay up for weeks and then lose inbound traffic from one ISP while every other
network still pulls full speed. That looks exactly like a broken config, so the first hour is
usually wasted reinstalling things that were never wrong.

- **`docs/ip-filtered.md`** — how to separate server health from path filtering in five minutes
  (console, load, listeners, outbound), the four numbers that characterise the fault (ICMP loss,
  TCP handshake success per port, TLS completion rate, throughput), how to read WinMTR without
  being fooled by mid-path ICMP deprioritisation, and the control test on a second network that
  ends the argument.
- **A ticket template that asks for the right thing** — new primary IPv4, explicit question about
  data preservation if a re-provision is required, and the numbers support actually checks against
  their looking glass.
- **Where the evidence goes** — the WinMTR screenshot carries the real address and the backbone
  hops; it belongs in the ticket, not in a repository. The text version with placeholders is the
  part that gets published, and `docs/rotate-ip.md` picks up from the moment the new address lands.
- Cross-linked from `README`, `README.zh-CN` and `docs/troubleshooting.md`.

## 1.4.3 — 2026-12-13

### Panel — auto-route rebuilt around a vote, not a stopwatch

`1.4.0` decided with one `curl` to `generate_204` and a 2.8 s deadline. One slow DNS answer was
enough to switch away from a node that was fine, and once it had switched there was no way back
except a human reading the log.

- **Three probes per round, majority rules.** `probe_targets()` asks `gstatic/generate_204`,
  `cp.cloudflare.com/generate_204` and `api.openai.com/v1/models` (401 counts as a pass — the point is
  that TLS completed) in parallel. Two answers, or one answer under 2.5 s, is healthy.
- **Three rounds before acting.** `AUTO_FAIL_N = 3` at a 15 s interval means a switch costs ~45 s of
  evidence. The old "probe, sleep 5, probe again" path is gone.
- **Verify before keeping.** Every candidate is started and then probed twice, ~3 s apart. A candidate
  that fails twice lands in `bad.json` for 10 minutes, so a dead node is not re-tried every round. If
  the entire candidate list is blacklisted, the list is cleared instead of leaving the machine pinned
  to a corpse.
- **Roll back to the node you left.** If every candidate fails, the panel returns to the original node
  rather than staying on the last one it tried — the previous loop could abandon a working node for a
  worse one.
- **`set_active(node, pin=False)`** clears `pinned` / `auto_selected` on automatic switches; only an
  explicit selection writes the pin.
- **`/api/status` cannot return an empty body.** Reading state during a core restart used to raise and
  the panel drew an empty frame; it now degrades to a minimal payload with `degraded: true`.
- **`skip_hysteria` is settable from the API**, not only by editing `settings.json`.

### Routing

- **Rule table doubled.** 13 groups instead of 7: explicit ad domains on top of
  `geosite:category-ads-all` (62), Telegram and streaming unlocks (32), AI endpoints (24), domestic
  streaming (35), game platforms and downloads (26), and 35 public Chinese DNS addresses routed direct
  so resolver traffic never enters the tunnel.
- **`make-config.py` forces IPv4 for the WS outbound** (`_v4()` plus `sockopt.domainStrategy =
  "UseIPv4"`). Cloudflare publishes A and AAAA; on a machine whose IPv6 exit is half-broken the AAAA
  dial fails with EOF and the node looks dead while the A record is fine.

### Tooling and docs

- `mac/source/bench_gpt.py` — per-node ChatGPT path timing (TLS p50/p90, TTFB, jitter, HTTP codes).
- [`docs/rotate-ip.md`](docs/rotate-ip.md) — the checklist for a VPS that changed address: DNS first,
  certificate second, clients third, plus the five places a hard-coded IP hides.

## 1.4.2 — 2026-12-10

### Windows launcher

- **`switch-proxy.ps1 on` waits for the core before touching the registry.** `1-连接.bat` starts
  `xray` in the background and flipped the system proxy on the next line, which is a race: for the
  first second or two every request went to a port nothing was listening on, and if the core failed
  to start, the machine stayed pointed at a dead proxy with no message. The switch now polls the
  HTTP port (`node.json.httpPort`, default 10810) for up to `-WaitSec` seconds (15 by default), and
  on timeout it *disables* the proxy, prints the log path and the `xray run -test` command, then
  exits 2. `1-连接.bat` turns that exit code into a readable line instead of claiming success.

Both failure modes are the same bug seen from two sides: the script reported intent ("proxy on")
instead of state ("something is listening").

## 1.4.1 — 2026-12-10

### Panel

- **System proxy survives a restart.** The switch writes `settings.json` on every flip, and
  `restore_proxy()` re-applies it when the panel starts. Before this, relaunching the app left the
  core running with the browser pointed straight at the internet — easy to misread as a broken
  tunnel, only visible in `networksetup -getwebproxy`.

### Tooling

- `mac/source/bench_gpt.py` — measures what the tunnel is actually for: per-node ChatGPT path, with
  TLS handshake p50/p90/max, TTFB, connection jitter and HTTP code counts over `curl` through
  `10810`. `--all` walks every node (and leaves you on the last one).

## 1.4.0 — 2026-12-10

The routing table stopped guessing from the URL suffix. "Domestic" is now decided by origin:
a domain library for names, an IP library for addresses. Seven rules replace thirteen groups,
and the two data files behind them are documented as part of the config rather than an
assumption.

The case that forced it: `libtv.com` resolves to Alibaba Cloud Beijing (AS37963) — a domestic
site with a `.com` address, in no hand-written list, matching no suffix. A 428 MB installer took
the Los Angeles detour at 12.8 KB/s. After the switch the same request is **0.65 s**, direct.

### Changed

- `win/rules/rules.json` / `.yaml` — 13 groups → 7 rules: `udp:443` block, ad block, LAN,
  DeepSeek, `geosite:cn` + `regexp:\.cn$` + libtv/liblib, `geoip:cn`, catch-all proxy. The
  per-platform forced-proxy lists (Telegram, Netflix, AI sites, Google) are gone because the
  default is proxy now — those rules were only ever compensating for the lists they lived in.
- `mac/runtime/routing-source.json` — same table in v2rayN form, `rules-active.json` and
  `config.json` regenerated. The panel's rule card now reads 7, not 13.
- `win/presets/client-tcp.json` / `client-cf.json` and `win/policies/*.json` — routing replaced;
  both presets still pass `xray run -test` against the shipped 26.11.9 core.
- `win/rules/routing-full.json` — removed. It was the fourth copy of the same table; the v2rayN
  form lives in `win/policies/v2rayn-routing.json`.
- README (both languages), `win/README.md`, `docs/routing.md` — the routing section now leads
  with why suffix ≠ origin, the libtv numbers, and the rule "`.cn` is safe to match, `.com` is
  sabotage".

### Fixed

- `geoip.dat` / `geosite.dat` refreshed (16.0 MB / 11.2 MB, Loyalsoldier). The old pair predated
  several `geosite:cn` entries; more importantly, the repository now says out loud that copying
  a config without them is a startup failure that looks like broken JSON.
- `docs/troubleshooting.md` — `curl` returning `000` on Windows is schannel's revocation check
  (`CRYPT_E_REVOCATION_OFFLINE`), not the routing table; `--ssl-no-revoke` is the fix. And the
  `<local>`-only `ProxyOverride` row gained its cause: v2rayN rewrites that key.

### Verified

- `xray run -test` against `26.11.9` with the new presets: `Configuration OK` (both TCP/REALITY
  and CF/WS), and with the new `.dat` pair so `geosite:cn` / `geoip:cn` actually resolve.
- `make-config.ps1` on a clean tree: 9 `routing.rules` out (api + 7 + catch-all).
- `make-config.py` on the macOS runtime: 9 entries, `rules-active.json` reports 7 groups.


## 1.3.0 — 2026-12-09

The scripts are the interface, and that is the problem for anyone who has never edited a
`vless://` link. This release documents the GUI path properly and ships the routing preset it
needs — no binaries.

### Added

- `docs/v2rayn.md` — using Xary through v2rayN: version pinned (7.25.6), which of its three cores
  can actually speak REALITY (only Xray), the import steps, and the failure mode where both front
  ends fight over `HKCU\...\Internet Settings` and nothing loads.
- `win/policies/v2rayn-routing.json` — the routing policy in v2rayN's own format:
  DeepSeek direct, CN domestic direct (`.cn` plus the usual CDN / short-video / streaming
  domains), everything else proxied, `domainStrategy: IPIfNonMatch`.
- README (both languages) and `win/README.md` now link the GUI path from the Windows section
  instead of mentioning v2rayN in passing.

### Changed

- v2rayN is **not** bundled. It is GPL-3.0 software distributed by its own project; a 347 MB
  copy inside this repository would be a licence obligation and a clone nobody wants. The docs
  point at the upstream release instead.

### Fixed

- Nothing in the runtime changed. `rules.yaml`, `rules.json`, `make-config.ps1`,
  `auto-switch.ps1` and the presets are byte-identical to 1.2.0 — a 12-09 snapshot offered older
  copies of these (pre-auto-route, `wsSettings.headers.Host` instead of `wsSettings.host`);
  they were compared file by file and rejected.

## 1.2.0 — 2026-12-08

Two failure modes that auto-route could not survive: a pinned node that quietly dies, and a
protocol whose TCP port accepts the handshake while its UDP path moves zero bytes.

### Added

- **Pin watchdog.** A manually pinned node used to switch auto-route off entirely — pin a node,
  watch it die, and every subsequent request times out with no recourse. The pinned node is now
  probed once per round; three consecutive failures (≈45 s) clear the pin, log
  `锁定节点连续失败，解除锁定交给自动选路`, and hand control back to failover
  (`_AUTO["pin_fail"]`).
- **`settings.skip_hysteria`** (default `true`). hysteria2 candidates are dropped from the
  failover list, and the reason is logged: `跳过 N 个 hysteria2 候选（settings.skip_hysteria）`.
  The case this exists for: a hy2 endpoint answers on TCP 443, so the probe can pass, while the
  QUIC data plane is rate-limited to nothing — failover would burn 3–5 minutes discovering it.
  Set it to `false` on networks where UDP is intact.
- `docs/session-log.zh-CN.md` — the full build-and-debug archive this project grew out of:
  30 hours across two networks, six falsified hypotheses (MTU black hole, client implementation,
  REALITY parameters, Wi-Fi, …), the field-level Xray 26.11.9 traps table, and the reuse commands.

### Changed

- `settings.json` ships `auto_route` and `skip_hysteria` explicitly, so a fresh install has the
  intended behaviour instead of relying on defaults buried in code.
- The session log replaced an earlier, shorter copy — one document, no duplicates.

### Fixed

- `start_core()` still regenerates `config.json` when it is missing, so an install that was copied
  without a generated config boots instead of failing `xray run -test`.

## 1.1.0 — 2026-12-08

Auto-route, per-node latency, and a build that launches on the macOS version it claims.

### Added

- **Auto-route** on both platforms. The panel probes `GET /generate_204` *through* the proxy every
  15 s (`auto_route_tick`, `AUTO_FAIL_TT = 2.8 s`); Windows does the same with
  `win/scripts/auto-switch.ps1 -Watch` at 60 s intervals. Both debounce with a re-probe 5 s later,
  cool down 120 s after a switch, and log every decision with a reason.
- **Per-node latency** in the panel (`measure_nodes`): TCP connect ×3 per node, best of three,
  20 s cache, shown as a coloured badge; hysteria2 shows `UDP` because a TCP probe against QUIC
  measures nothing.
- **Manual pin**: picking a node in the panel writes `pinned: true` into `node.json`; turning
  auto-route back on clears it (`clear_pin`). Windows equivalent: `-Pin` / `-Unpin`.
- `win/scripts/auto-nodes.json` — candidate list (`id`, `name`, `config`, `rank`) the Windows
  switcher rotates through, plus `win/presets/client-tcp.json` and `client-cf.json` as sanitized
  starting points for REALITY/TCP and VLESS/WS.
- `win/policies/` — `routing-direct.json` (route DeepSeek/CDN domains direct, merge into `routing`)
  and `deepseek-proxyoverride.reg` (keep those hosts out of the system proxy).
- `mac/system/` — `com.xary.app.plist` and `com.yg.rule-server.plist`, so "start at login" is
  restorable after a reinstall instead of hand-assembled.
- `assets/panel.png` — the panel as of this release, rendered from placeholder data.

### Fixed

- **macOS 27.3 refused to launch the app** ("requires macOS 28.0"): `swiftc` stamped
  `LC_BUILD_VERSION minos 28.0` because no `-target` was passed. Builds now use
  `-target arm64-apple-macosx13.0` and `otool -l` confirms `minos 13.0`.
- **WS `host` deprecated warning** — `make-config.py` moved `wsSettings.headers.Host` to the
  top-level `wsSettings.host` field. (The transport-level "WebSocket is deprecated" notice from
  Xray 26.11.9 remains; it is a core roadmap item, not a config error.)
- **Panel showed a frozen protocol label** (`VLESS · REALITY` even on a WS or hysteria2 node).
  It now renders `HYSTERIA2 · UDP` / `VLESS · WS · TLS` / `VLESS · REALITY` from
  `/api/status`'s `node.type` / `transport` / `serverName`, and updates on node switch.
- **WKWebView served stale HTML** after a front-end edit: `/` and `/index.html` now answer
  `Cache-Control: no-store, no-cache, must-revalidate`.
- Window grew to 1180×960 for the re-laid-out panel; if an old frame is remembered,
  `defaults delete local.xary.native "NSWindow Frame XaryMain"`.
- `start_core()` regenerates `config.json` via `make-config.py` when the file is missing, instead
  of failing `xray run -test` with "no such file".

### Known issues

- `rules.json` is still missing `geosite:private` and the `udp:443` block that
  `routing-full.json` and the macOS source carry — four rule files, no single generator.
- `make-config.ps1` still hardcodes `tcp + reality`; VLESS-WS goes through `presets/client-cf.json`.
- macOS `runtime/xray` is arm64 only; Intel Macs are untested.
- The app bundle is unsigned; `xattr -dr com.apple.quarantine` is required on first launch.

## 1.0.0 — 2026-12-08

First public release. Sanitized snapshot of a working macOS + Windows setup.

### Added

- `mac/` — AppKit shell source (`main.swift`), stdlib-only panel (`server.py`, `index.html`),
  `make-config.py` with three outbound branches (REALITY / VLESS-WS / hysteria2), routing source,
  node examples, and `start.sh` / `stop.sh` / `status.sh` / `service.sh` for panel-less operation.
- `win/` — `make-config.ps1`, `switch-proxy.ps1`, four `.bat` launchers plus ASCII aliases, and the
  13-group routing table in three forms (`rules.yaml`, `rules.json`, `routing-full.json`).
- `docs/` — architecture, routing rationale, troubleshooting (troubleshooting.md), the
  desensitization contract, and the unedited debugging log that produced all of it.
- `.github/workflows/checks.yml` — Python/JSON/shell/PowerShell syntax, relative-link resolution,
  and an "no non-reserved IPv4 literal" guard.

### Changed from the pre-release zip

- `make-config.ps1` gained `type=hysteria2` and `transport=ws` branches; WS nodes force `flow: ""`
  and `security: "tls"` (previously hardcoded `tcp + reality`, so WS had to be hand-edited).
- `switch-proxy.ps1` now bypasses the node address from `node.json` in `ProxyOverride`, in addition
  to `<local>`. The old value sent traffic for the server itself through the tunnel.
- `make-config.ps1` / `switch-proxy.ps1` resolve `node.json`, `rules/`, `app/` relative to the
  script, so the same files work in the repo layout (`win/scripts/…`) and the flat Release layout.
- Added ASCII launcher aliases (`connect.bat`, `disconnect.bat`, `stop-node.bat`,
  `build-config.bat`, `edit-rules.bat`) for shells and paths where the Chinese filenames are painful.

### Known issues

- `rules.json` is missing `geosite:private` and the `udp:443` block that `routing-full.json` and
  the macOS source carry — four files, no single generator.
- macOS `runtime/xray` is arm64 only; Intel Macs are untested.
- The app bundle is unsigned; `xattr -dr com.apple.quarantine` is required on first launch.
- Release zips are the pre-fix build; `main` is ahead of them. v1.1.0 will re-cut both.
