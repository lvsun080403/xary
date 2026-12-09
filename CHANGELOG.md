# Changelog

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
