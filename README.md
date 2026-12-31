<p align="center">
  <img src="assets/banner.png" alt="Xary — one Xray core, two operating systems" width="100%">
</p>

<p align="center">
  <a href="https://github.com/lvsun080403/xary/releases"><img alt="release" src="https://img.shields.io/github/v/release/lvsun080403/xary?color=5eead4"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/lvsun080403/xary?color=60a5fa"></a>
  <img alt="platform" src="https://img.shields.io/badge/platform-macOS%2013%2B%20%7C%20Windows%2010%2F11-fbbf24">
  <a href="https://github.com/lvsun080403/xary/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/lvsun080403/xary?style=flat"></a>
</p>

<p align="center">
  <b>English</b> · <a href="README.zh-CN.md">简体中文</a>
</p>

---

Most proxy clients are a GUI wrapped around a vendored core: nodes, rules, DNS, and version
pinning all live in one opaque blob, so changing a rule means clicking through a settings tree,
and changing OS means learning a second program.

**Xary is the opposite bet.** One core, two thin shells, and the routing table kept as a plain
file you can read, diff, and commit:

- **macOS** — a real AppKit app (`XaryNative.app`) with a menu-bar item and a local control panel on `:2080`. It starts the core, waits for `/api/status`, then opens the panel. An **opt-in local ChatGPT Relay** (2.0.0) lets apps that bypass the system proxy reach the local core without installing a certificate. For the allowed WebSocket node, the generator can test Cloudflare edge candidates instead of trusting the first DNS answer. **Connection recovery** (2.2.0) reacts to a failing WebSocket edge in seconds, tries a fresh entrance for the same node first, and reports what happened to work traffic after a switch.
- **Windows** — a portable folder with **one unified entry**: `一键部署.cmd` validates runtime/config/ports, starts the routes and relays, and writes only marked `hosts` lines and the system proxy. Preview with `部署前检查.cmd`, inspect with `连接检查.cmd`, measure both directions with `双向传输检查.cmd`, re-test the Cloudflare backup edge with `刷新CF入口.cmd`, undo with `一键还原.cmd`. No installer, MSI, TUN adapter or .NET runtime.
- **Both** — the same node JSON shape, the same origin-based routing table, the same `socks5 :10809 / http :10810` ports.

No account. No subscription URL. No telemetry. No bundled endpoint — you point it at your own server.

<p align="center"><img src="assets/panel.png" alt="the macOS panel: connection state, node list with per-node latency, routing toggles, rule counters, live log" width="100%"></p>
<p align="center"><sub>Panel layout as of 1.5.0 — per-node handshake latency, auto-route state, rule hit counters. Rendered from placeholder data.</sub></p>

## Why it exists

I run one node for myself across a laptop and a desktop. Every client I tried made the *routing
table* the least portable part: it was either expressed in a GUI-only format, or regenerated on
every core upgrade, or impossible to review before it silently sent traffic somewhere. So the
rules became a first-class artifact (`rules/rules.yaml` for humans, `policies/v2rayn-routing.json` for
v2rayN import, `routing-source.json` for the macOS panel) and the program became replaceable.

The second reason is debugging. When a handshake fails on one machine and not another, you need
the core's stdout, the resolved rule, and the timings — not a spinner. This repo carries the
troubleshooting record from the day it was built: [`docs/session-log.zh-CN.md`](docs/session-log.zh-CN.md)
(13 documented Xray 26.11 pitfalls, and a case where the failure was the ISP, not the software).

## What's in the box

| | macOS | Windows |
|---|---|---|
| Shell | Swift/AppKit app, menu-bar item, WKWebView panel; optional ChatGPT Relay (2.0.0) | portable PowerShell 5.1 unified setup + `.cmd`/`.bat` entries |
| Control surface | local panel `http://127.0.0.1:2080` | same panel, served by the bundled runtime |
| Core | Xray 26.11.9 (arm64) | Xray 26.11.9 (x64) |
| Extra GUI | — | optional v2rayN 7.25.6 in the maintainer's private build; the public template ships only the pinned Xray runtime |
| Node source | `runtime/node.json`, `nodes.json` | `win/scripts/node.example.json` → your local `node.json` |
| Rules | `runtime/routing-source.json` → generated `config.json` | `rules/rules.yaml` + `rules.json` |
| Auto-route | `auto_route_tick()` in the panel: 15 s normally, 5 s retries while unhealthy, burst-triggered re-check (2.2.0) | `scripts/auto-switch.ps1`: 60 s health rounds plus upload/download-aware switching (2.2.0) |
| Latency | TCP handshake ×3 per node, served from a background cache | same probe, `-Status` |
| Boot at login | `mac/system/com.xary.app.plist` (LaunchAgent) | startup-folder shortcut created only by the unified setup |
| Session env sync | `XaryProxySync` LaunchAgent: proxy vars for the ChatGPT desktop app (`docs/chatgpt-env-sync.md`) | — |
| Voice network (1.7.0) | — | loopback HTTPS relay + four exact `hosts` entries + PKI rule (`docs/win-voice-network.md`) |
| Codex relay (1.9.0) | read-only reconnect diagnostic: `mac/Mac-Codex-check.sh` | watchdog-supervised loopback relays for two Codex backend names (`docs/codex-relay.md`) |
| Unified Windows setup (2.0.0+) | — | one plan/check/status/undo flow for seven configs, four kernel roles, nine loopback listeners (`docs/win-unified-setup.md`) |
| Adaptive Cloudflare edge (2.1.0) | optional: probe cached/DNS/seed edge IPs, verify TLS+WS, keep the fastest working one for the WS preset | parallel candidate probing, full-route validation in small batches, cache/DNS fallback and refresh on network change or one click (`docs/cf-edge.md`) |
| Connection recovery (2.2.0) | burst fast re-check, same-node re-entry first, verified backups ordered by a one-shot synthetic upload, 90 s post-switch work check from local log counts (`docs/connection-recovery.md`) | ~30-minute synthetic 279 KiB upload / 512 KiB download checks, two slow rounds before evaluation, verified failover with rollback and post-switch audit |
| ChatGPT Relay (2.0.0) | opt-in, locally signed Apple-silicon relay for `chatgpt.com:443`; separate pause/resume/uninstall (`docs/xary-relay.md`) | — |
| Server-side BBR (1.8.0) | optional, Linux only — rollback kit in `mac/system/linux/` (`docs/network-2026-12-19.zh-CN.md`) | same |
| Binaries in git | no — Release asset | no — Release asset |

## Quick start

### macOS

```bash
# 1. grab the sanitized bundle from Releases, unzip, move the app
xattr -dr com.apple.quarantine ~/Applications/XaryNative.app
chmod +x ~/Applications/XaryNative.app/Contents/Resources/runtime/xray

# 2. describe your node (placeholders are TEST-NET / example.com by design)
$EDITOR ~/Applications/XaryNative.app/Contents/Resources/runtime/node.json
python3 ~/Applications/XaryNative.app/Contents/Resources/runtime/make-config.py

# 3. open it
open ~/Applications/XaryNative.app
```

The shell starts the core, polls `GET /api/status` until it answers, then opens the panel.
Panel buttons: **start / restart / stop core**, **system proxy on/off**, toggles for ad blocking
and direct-CN. Menu-bar items mirror the same operations, plus **restart core** and **quit**
(which turns the proxy off before it exits — no orphaned `xray` process holding `10809`).

The system-proxy state is written to `settings.json` on every flip and re-applied when the panel
starts. Without that, restarting the app silently dropped the browser back to a direct connection
while the core kept running — the kind of failure that looks like "the proxy is broken" until you
check `networksetup -getwebproxy`. The same file holds the toggles, so the panel always comes back
to the state you left it in.

#### Optional: ChatGPT desktop env sync (macOS)

The original ChatGPT desktop app does not read the macOS system proxy; it only sees the proxy
environment it was started with. `XaryProxySync` (1.6.0+) is a user-level LaunchAgent that mirrors
Xary's real state — system proxy on and the bundled `xray` owning `127.0.0.1:10810` — into the GUI
login session (`HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY`, `NODE_USE_ENV_PROXY`), and unsets only the
values it set when Xary's proxy goes off:

```bash
bash system/install-sync.sh       # run inside the extracted macOS release
system/check-gpt.command          # read-only: env vars, running ChatGPT env, last-10-min retry counts
# fully quit ChatGPT (⌘Q), then reopen it from the original icon
system/rollback-sync.command      # uninstall and archive the service
```

It never overwrites a variable that was already set, never touches Xary's system proxy or routing,
and does not modify ChatGPT. State machine, limits and the one measured session:
[`docs/chatgpt-env-sync.md`](docs/chatgpt-env-sync.md).

### Windows

Since 2.2.0 the Windows package keeps seven launchers at the root and a self-contained `win\`
runtime beside them. Extract the whole archive; do not pull one `.cmd` out of the folder or
flatten `win\` into the root.

```text
Xary-2.2.0\
├─ 部署前检查.cmd      read-only preflight: payload, engine, configs, roles, listeners, hosts
├─ 一键部署.cmd        install / repair: validate, save a plan, start, verify, enable proxy
├─ 连接检查.cmd        read-only status: proxy, exit IP/colo and node health
├─ 双向传输检查.cmd     synthetic bidirectional transfer check (279 KiB up, 512 KiB down)
├─ 上传检查.cmd        compatibility alias for the same bidirectional check
├─ 刷新CF入口.cmd      re-test Cloudflare candidates on demand; update the backup runtime
├─ 一键还原.cmd        undo what this deployment created; keep unrelated settings
├─ win\
│  ├─ xary-setup.ps1 · xary-hosts.ps1 · cf-edge.ps1 · auto-switch.ps1   implementation + watchdog
│  ├─ client-tcp443.json · client-tcp.json · client-cf.json              route candidates
│  ├─ cf-runtime\client-cf.json · cf-edge.json · cf-seeds.json           verified copy, cache, seeds
│  ├─ skydive-relay.json · durable-relay.json · codex-executor-relay.json
│  ├─ geoip.dat · geosite.dat · rules\ · v2rayN\bin\xray\xray.exe       pin data, engine only
│  └─ deploy.json · make-config.ps1 · node.example.json · *.ps1 · *.cmd  implementation and payload
├─ docs\ · assets\ · README.md · README.zh-CN.md · LICENSE · CHANGELOG.md · VERSION
```

**Public Release assets are sanitized review bundles, not ready-to-run installers.** The Windows
`deploy.json` says `installable: false`; `xary-setup.ps1` pins the raw manifest digest and refuses
to deploy. To build your own full package, supply your own node credentials and regenerate the
manifest and pins for your build. Never upload that full package.

The public Windows zip keeps the scripts, pinned engine and rule data needed to review the layout. It omits the optional v2rayN GUI, GUI runtime state, the stale `app/` duplicate and `auto-pin.json`; the private full build remains the only installable package. The repository organizes the same scripts under `win/scripts`, presets under `win/presets` and launchers under `win/launchers`; inside the Release archive they sit flat in `win\` where the launchers expect them.

On a private full build, sign out of other proxies and pick one front end. For a first deployment,
double-click `部署前检查.cmd`, then `一键部署.cmd` (accept the UAC prompt for the marked `hosts`
entries). Use `连接检查.cmd` for status and `双向传输检查.cmd` to measure a synthetic upload and
download through the local proxy. Use `一键还原.cmd` to roll back the first deployment of this
version. `刷新CF入口.cmd` only re-tests the Cloudflare backup and does not switch a healthy
primary. The older voice, sync and per-function entries remain compatibility aliases; they do
not bypass the unified plan.

> Pick **one** front end. `v2rayN` and `1-连接.bat` both write `HKCU\...\Internet Settings`;
> running both produces the classic "connected but pages don't load".

The machine changed address — VPS migration, reinstall, a new `/29`? [docs/rotate-ip.md](docs/rotate-ip.md)

The address still answers but inbound traffic dies from one ISP? [docs/ip-filtered.md](docs/ip-filtered.md)
has the measurement recipe and the ticket that gets the IP replaced.
is the ordered checklist: DNS, then the server certificate, then the clients, and the five files that
still carry the old IP.

Prefer a window to a `.bat` file? [docs/v2rayn.md](docs/v2rayn.md) covers the GUI path end to end:
which v2rayN version, why only its Xray core can speak REALITY, and how to import
`win/policies/v2rayn-routing.json` so the GUI enforces the same routing policy as the scripts.

## Auto-route

A tunnel that is up is not a tunnel that works. The macOS panel probes **through the proxy**
against three independent targets in parallel — `gstatic.com/generate_204`,
`cp.cloudflare.com/generate_204`, and `api.openai.com/v1/models` (a 401 means the request got
through) — and calls a node healthy when at least two answer, or when the only one that answers does
so in ≤ 2.5 s. A candidate is only kept after two more verification rounds pass; if every candidate
fails, the previous node is restored and each failed candidate is blacklisted for 10 minutes.

Version 2.2.0 shortens the feedback loop without lowering that bar. The panel also treats a
reachable Work backend as evidence that the current route is still carrying real work traffic, so a
partial outage does not replace a usable connection.

- **React in seconds, not after another full wait.** A burst of at least six
  `websocket: failed to dial … connection reset by peer` lines for the active WS address, in the
  newest five seconds of the log and spread over at least two distinct seconds, triggers an early
  re-check. Log bursts alone never switch a line: three consecutive unhealthy rounds are still
  required, pins still win, direct mode is untouched and the switch cooldown remains 120 s. While
  failing, the first two retries come after about 5 s instead of 15 s; a sleeping Mac resets the
  failure streak rather than counting the gap as an outage.
- **Try a fresh entrance for the same node first.** If the WS node itself is still the best path,
  the generator re-selects its Cloudflare edge and the panel tests that candidate on an isolated
  loopback port before touching the live core. The existing mux/full-domain split stays in place.
  Only then are other nodes considered. At most two backups are prepared in parallel; each must
  pass two independent health rounds, and the current line is re-probed immediately before the
  swap. If it recovered, nothing changes.
- **Rank backups by something they actually carried.** Only while choosing between verified
  backups, each is asked to send one synthetic 64 KiB block of zeros to Cloudflare's speed
  endpoint through its temporary probe port. Upload time breaks ties in the choice. It is a coarse
  upload-path signal, not a download benchmark or a promised throughput; normal operation performs
  no periodic Mac uploads.
- **Look at what happened after the switch.** `status` now reports `route_check: "isolated-v2"` and
  a `work_health` summary. For about 90 s after an automatic switch, the panel summarizes only the
  newly appended tail of local Codex desktop logs by event class — remote connections established
  or lost, history responses, request timeouts, heartbeat timeouts — and probes the public Work
  endpoint separately through Xary. No chat text is read into the summary, no request is made for
  conversation content, and nothing is marked read or opened automatically. "No history response"
  can simply mean no conversation was opened during the window.

The complete contract, rollback copies and evidence limits are in
[`docs/connection-recovery.md`](docs/connection-recovery.md).

```mermaid
stateDiagram-v2
    [*] --> Healthy
    Healthy --> Suspect: fewer than 2 targets answer
    Suspect --> Healthy: next round passes
    Suspect --> Switching: 3 bad rounds in a row
    Switching --> Healthy: candidate passes 2 verification rounds
    Switching --> Healthy: all candidates fail — previous node restored
    Healthy --> Pinned: user picks a node manually
    Pinned --> Pinned: probed and logged, never auto-cleared
```

| | macOS panel | Windows `auto-switch.ps1` |
|---|---|---|
| Probe interval | 15 s normally (`AUTO_INTERVAL`); about 5 s for the first two retries while failing; burst-triggered fast re-check (2.2.0) | 60 s (`-Interval`) |
| Health check | 3 targets in parallel; 2 must answer, or 1 in ≤ 2.5 s; a responsive Work backend also keeps the current route (2.2.0) | ChatGPT through the proxy: `chatgpt.com/robots.txt`, the Work backend, then the cloud-environment name when Work is silent; a round is lost only when the applicable names are silent, threshold 8 s (`-FailTT`) |
| Unhealthy threshold | 3 consecutive rounds (`AUTO_FAIL_N`) | 2 consecutive rounds |
| Switch cooldown | 120 s | 180 s |
| Candidate order | `_rank()`: ws → tcp:2053 → tcp:443 → tcp:22 → hysteria2; for a failing WS node, a fresh entrance for the same node is tried first (2.2.0) | CF edge → tcp:2053 → tcp:443 when evaluating backups; independent-health mode still permits recovery when the test service itself is unreachable (2.2.0) |
| Candidate verification | At most two backups at a time, 2 rounds each; verified backups ranked by a one-shot synthetic upload; failures blacklisted for 10 min | Backup runs alone on a temporary loopback port for complete rounds; current line re-probed before swap; transfer-speed failover requires the backup under 6 s and at least ~30% better in the slow direction |
| Transfer checks | None periodic; upload timing only during backup comparison | About every 30 min: synthetic 279 KiB upload and 512 KiB download through Xary. Upload ≥ 8 s flags upload; download ≥ 8 s also needs home page ≥ 9 s. Two slow rounds in the same direction start evaluation (~37 MiB/day at normal cadence) |
| Manual pick | sets `pinned: true` in `node.json` | `-Pin cf` / `-Unpin` |
| Pinned node | still probed and logged; **never auto-unpinned, never switched away** | `-Watch` skips while pinned |
| Dead-protocol skip | `settings.skip_hysteria`: hy2 dropped from candidates | the Windows candidate set contains only CF/WS and REALITY/TCP; hysteria2 is not a failover target |
| Audit trail | last 40 lines in `/api/status` + `panel.log` | `auto.log`, one line per decision |

A pin stays a pin. The pinned node is still probed every round and a failure is written to the log
(`锁定节点 … 探测不健康 … 保持锁定不切换`), but the panel will not clear `pinned` or switch away
on its own — only choosing another node does that. Up to 1.4.x the pin was cleared after three bad
rounds; on 2026-12-15 that behaviour moved a Mac off the pinned WS node while a REALITY fallback was
stalled by the ISP, and the machine lost its exit for several minutes
([docs/server-migration-2026-12-15.zh-CN.md](docs/server-migration-2026-12-15.zh-CN.md)).
Failover candidates still skip hysteria2 by default (`settings.skip_hysteria`): its TCP port accepts
a handshake even when the QUIC path is being throttled to zero, which is exactly the case where a
probe lies and a switch wastes minutes.

Every decision is written down with a reason, because "it switched by itself" is the least
debuggable sentence in networking:

```
2026-12-15 16:20:41 [auto] 不健康 LA-REALITY（gstatic=4.20s cp.cloudflare.com=4.61s api.openai.com=4.85s，连续 3/3）
2026-12-15 16:20:41 [auto] 过滤掉 1 个候选（hysteria2 / 10 分钟内拉黑过）
2026-12-15 16:20:42 [auto] 开始切换，按优先级尝试 2 个候选
2026-12-15 16:20:46 [auto]   切换到 LA-CF-WS（sub.example.com:443）验证通过 gstatic=1.22s cp.cloudflare.com=1.31s api.openai.com=1.40s
```

(Example lines; the `[auto] …` format and wording match `server.py`.)

Per-node handshake latency is measured the same way (TCP connect ×3, best of three, cached 20 s)
and shown as a badge next to each node — green under 450 ms, amber under 750 ms, red above.
hysteria2 shows `UDP`, because a TCP probe against a QUIC endpoint is a lie.

## Voice network on Windows

The ChatGPT desktop app opens plain HTTPS to `chatgpt.com` and `ab.chatgpt.com` for its realtime
voice network, and Windows checks certificate status at `c.pki.goog` / `i.pki.goog` before trusting
a new certificate. Behind this tunnel those names can resolve to addresses the app cannot reach.

`启用语音网络.cmd` adds two routing rules (`full:c.pki.goog`, `full:i.pki.goog` → `proxy`) at the
top of all three client presets, starts `skydive-relay.json` — four loopback listeners that
forward the four names' TCP connections through Xary's local HTTP inbound — and writes four exact
`hosts` entries. It is a TCP relay: **no TLS interception, no certificate replacement, no browser
setting**. `还原语音网络.cmd` removes the `hosts` entries and stops the relay first, then removes
the rules; run it before stopping Xary. `auto-switch.ps1 -Watch` keeps the relay alive while the
hosts block is present. Details and limits: [docs/win-voice-network.md](docs/win-voice-network.md).

## Codex relay on Windows (1.9.0)

The ChatGPT/Codex desktop client also opens `codex-cloud-backend.chatgpt.com` and
`codex-cloud-environments.chatgpt.com` directly. Behind this tunnel those connections can stall
while browsing works. Since 1.9.0 the Windows watchdog supervises two plain TCP relays on
loopback; both forward through Xary's local HTTP inbound on `127.0.0.1:10810` with **no TLS
interception, no certificate replacement and no app-data reset**.

| Loopback | Backend name | Config | Managed by `sync-setup.ps1` |
|---|---|---|---|
| `127.79.17.5:443` | `codex-cloud-backend.chatgpt.com` | `durable-relay.json` | no — reference copy of an earlier relay |
| `127.79.17.6:443` | `codex-cloud-environments.chatgpt.com` | `codex-executor-relay.json` | yes — the new executor relay |

Every `auto-switch.ps1 -Watch` round checks both entries and starts the bundled core only when
the exact `hosts` mapping exists, the loopback port is free and the config still matches its
SHA-256 pin. With Xary connected and the watchdog running, double-click `启用同步转发.cmd`
(or run `.\scripts\sync-setup.ps1`): it validates the config with `xray run -test`, starts the
relay, proves HTTPS through loopback with `curl --resolve`, adds one marked `hosts` line
(elevated, with backup) and re-probes through normal resolution. `还原同步转发.cmd` removes
that line first, then stops the executor relay; the older backend relay, voice relay and
backups are untouched. `sync-setup.ps1 -TestOnly` checks the hosts text logic without touching
the machine. On macOS, `bash Mac-Codex-check.sh` only counts recent client-log events and times
direct-versus-Xary probes; it changes nothing.

What the maintainer saw on the full Windows installation: both relays listened, the client
regained backend connections and the executor connected at 00:19:25 after 845 attempts, with no
new retries of those two classes until 00:25. What is **not** proved: Windows as a client still
logged `Remote environment is offline`, and the Mac showed the title while the body stayed very
slow or blank. This is a reachability repair, not a guarantee for remote sessions, model speed
or voice. Architecture, commands and the full evidence table: [docs/codex-relay.md](docs/codex-relay.md)
(original Chinese field record: [docs/codex-sync-2026-12-30.zh-CN.md](docs/codex-sync-2026-12-30.zh-CN.md)).

## Windows unified setup (2.0.0, extended through 2.2.0)

Version 2.0.0 replaced the loose collection of launch scripts with a single planned deployment;
2.1.0 added Cloudflare edge selection and on-demand refresh; 2.2.0 adds transfer-aware failover
and the bidirectional check to the same plan. It still needs no
installer service: PowerShell 5.1, bundled `xray.exe`, `curl.exe` and CIM are enough. The setup
records a plan in `%APPDATA%\dsh-proxy\xary-unified-31b.json` before changing anything, so undo
can distinguish what it created from what was already there.

- **One core, several jobs.** It starts the selected Xary route, plus the existing voice, durable
  Codex and executor loopback relays. Each is started only if its exact mapping, port and pinned
  SHA-256 match. Seven client configurations pass `xray run -test` before launch.
- **Small, reversible surface.** The system proxy points at `127.0.0.1:10809` with explicit
  loopback/LAN bypasses. `hosts` changes are confined to uniquely marked lines with a dated backup;
  unrelated entries and startup items are preserved; protected existing settings are refused
  rather than overwritten.
- **Read-only diagnostics.** Preflight and status do not change the machine. Check verifies the
  manifest against the shipped raw files, then reports proxy, exit-IP/Cloudflare colo and node
  health. Health success is not a promise about model speed or remote-session media.
- **Safe failure.** Missing administrator consent, stale/unknown pins, mapping conflicts or a
  failed readiness check stop the plan; the first-install failure path restores the recorded
  previous state. The watchdog instance uses a named mutex instead of killing unrelated kernels.

The public bundle is sanitized and deliberately refuses installation. Architecture, the full
file/role table, rollback contract and what was — and was not — tested are in
[`docs/win-unified-setup.md`](docs/win-unified-setup.md). The older protocol walkthroughs remain
useful background for their individual relays.

## Adaptive Cloudflare edge on Windows (2.1.0)

A WebSocket backup is only useful if its edge actually answers from the network you are on now.
The `LA-CF-WS` preset previously used whichever Cloudflare address DNS returned first. 2.1.0
keeps the other routes unchanged and makes only that preset test its edges:

1. Build a deduplicated, public-IPv4-only candidate list: last verified cache entry, current DNS
   answers, then the shipped seed addresses (at most 14).
2. Probe TCP, TLS certificate/hostname and a WebSocket `101 Switching Protocols` with the
   expected `Sec-WebSocket-Accept` — in parallel, without disabling certificate validation.
3. Handshake winners are tried in ascending latency by the real bundled engine, at most three
   candidates per batch and only while the bounded time budget lasts. A candidate must carry a
   complete ChatGPT home-page download plus the small API and egress checks; a bare handshake or
   an error-page status is not enough.
4. Persist the first fully verified entry in `cf-edge.json` and the generated runtime in
   `cf-runtime\client-cf.json`; keep the previous verified pair if every candidate fails.
   If no pinned candidate passes, the selector tries ordinary DNS through the same full checks.

The generated runtime keeps the original host, SNI and path and adds three outbound roles:
main `chatgpt.com` uses an unmuxed connection, its backend/executor/`ws` names use the regular
`proxy`, and the remaining ChatGPT subdomains use `chatgpt-cf` with mux concurrency 4. The
watchdog re-tests on a network-interface/address/gateway change (in memory only, 180 s cooldown,
15 min retry after failure), and `刷新CF入口.cmd` forces it by hand. A healthy primary is never
replaced just because refresh ran.

Details, rollback, the sanitized-cache rule and the difference between field reports and checks
run in this repository: [`docs/cf-edge.md`](docs/cf-edge.md) ·
[`docs/windows-cf-2026-12-30-c.zh-CN.md`](docs/windows-cf-2026-12-30-c.zh-CN.md).

## ChatGPT Relay on macOS (2.0.0, opt-in)

Some desktop apps ignore the system proxy. `XaryProxySync` handles environment variables; the new
optional **Xary ChatGPT Relay 1.0.0** handles the remaining plain HTTPS path to `chatgpt.com:443`.
It is a local TCP relay with a temporary, domain-scoped DNS answer that steers only that hostname
to loopback. Subdomains keep normal DNS; there is **no TLS interception, no certificate
installation, no packet capture and no hosts edit**. The application's own TLS verification stays
in force, and the relay forwards through your local Xary HTTP inbound so your routing table still
decides the real exit.

The relay lives in [`mac/system/relay/`](mac/system/relay/README.md) and ships only for Apple
silicon macOS 14+ in the macOS asset. Its C worker drops privileges; a small Objective-C supervisor
owns the scoped resolution while active. The binaries are locally ad-hoc signed and not notarized.
This is an administrator-authorized optional component: read
[`docs/xary-relay.md`](docs/xary-relay.md) before installing.

```bash
cd ~/Downloads/Xary-mac-2.2.0                       # extracted release
cd system/relay
shasum -a 256 -c relay-manifest.txt                 # verify included components
01-Install.command   # follow authorization; installs a system LaunchDaemon
02-Check.command     # read-only: core, system proxy, scoped resolution and relay status
03-Pause.command     # temporarily restore ordinary chatgpt.com resolution
04-Resume.command    # re-enable the relay
05-Uninstall.command # stop and remove the relay; deleting the zip does not uninstall it
```

**Scope and evidence.** Relay activation affects every process on that Mac that resolves
`chatgpt.com` through the system resolver while Xary is on. It depends on the Xary core and
system HTTP/HTTPS proxy being up; removing those dependencies yields an explicit inactive state.
The upstream build report is a functional and privacy check on macOS 27.3, not a controlled speed
benchmark. It does not establish that remote-session streaming or model latency is fixed. See the
[`docs/xary-relay.md`](docs/xary-relay.md) status table and limits.

## Companion: `dot-codex-local`

The separate [`dot-codex-local`](https://github.com/lvsun080403/dot-codex-local) skill lets an AI
agent on your laptop hand an explicitly authorized, ready-to-send instruction to the official
Codex desktop CLI on a Windows host you control. It never changes proxy settings, accounts or
lock state, writes receipts locally, and refuses to guess when a queue result is ambiguous.

## Server tuning — BBR (2026-12-19)

The macOS app and the routing table are unchanged; this is server-side. On the Los Angeles VPS, TCP
BBR was enabled for new connections (`fq_codel` kept), then measured with interleaved CUBIC / BBR
runs on the same Mac and the same node (LA-REALITY-2053, rule mode).

| Test | CUBIC median | BBR median | Change | TTFB |
|---|---:|---:|---:|---:|
| ChatGPT home HTML | 4.40 s | 2.81 s | −36.2% | 1.22 → 1.41 s |
| Google home HTML | 2.05 s | 2.08 s | +1.7% | 1.23 → 1.43 s |
| 256 KiB download | 7.28 s | 2.84 s | −61.0% | 1.41 → 1.52 s |

Connect-heavy transfers gain; TTFB-bound small responses change little, and the numbers say nothing
about model generation speed. A per-port Google retest kept REALITY 2053 (new connection 1.53 s vs
2.27 s on 443). No reboot was performed; boot-time persistence was written and verified by reading,
not by rebooting. Rollback kit and the full sample lists:
[`mac/system/linux/`](mac/system/linux/README.md) ·
[`docs/network-2026-12-19.zh-CN.md`](docs/network-2026-12-19.zh-CN.md). The app never touches the server.

## The routing table

<p align="center"><img src="assets/routing.png" alt="request fan-out: direct, proxy, block" width="100%"></p>

Seven rules, ordered, first match wins, fallback `tcp,udp → proxy`:

| # | Match | Outbound | Why |
|---|---|---|---|
| 1 | `port: 443` + `network: udp` | `block` | QUIC fails silently on lossy paths |
| 2 | `geosite:category-ads-all` | `block` | tracker domains, one library lookup |
| 3 | `geoip:private` / `geosite:private` | `direct` | router, NAS, printer — never leave the LAN |
| 4 | `deepseek.com` / `.ai` / `deepseeksvc.com` | `direct` | the API is faster and happier without a tunnel |
| 5 | `geosite:cn` + `regexp:\.cn$` + libtv/liblib | `direct` | domestic by origin, not by suffix |
| 6 | `geoip:cn` | `direct` | for sites the domain library never heard of |
| 7 | everything else | `proxy` | |

### Suffix is not origin

Until 1.3.0 "domestic" meant a hand-written list: 117 domains plus `regexp:\.cn$`. That has a
hole with a memorable shape. `libtv.com` resolves to Alibaba Cloud Beijing (AS37963) — a domestic
site, a `.com` address, in nobody's list. A 428 MB installer took the Los Angeles detour at
12.8 KB/s. Same request after the switch: **0.65 s**, direct.

The two halves are not symmetric, which is why `\.cn$` survives as a rule:

- `.cn` is administered by CNNIC and requires real-name registration, so foreign services
  essentially never use it — matching the whole TLD is safe.
- `.com` is global. `google.com`, `chatgpt.com`, `openai.com` are all `.com`. Matching by suffix
  there does not misroute a few sites, it switches the proxy off.

So the criterion became origin: `geosite:cn` for names, `geoip:cn` for addresses, with
`domainStrategy: IPIfNonMatch` paying for one DNS resolution only when no domain rule matched.

### The data files are part of the config

`geosite.dat` (11.2 MB) and `geoip.dat` (16.0 MB) are the libraries those two tags read. They are
not in git and not optional: copy a `client-*.json` to a fresh machine without them and the core
refuses to start, with an error that reads exactly like a JSON syntax mistake. Refresh them
quarterly from [Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat).

Four files, one meaning — for now:

| File | Read by | Role |
|---|---|---|
| [`win/rules/rules.yaml`](win/rules/rules.yaml) | humans | annotated source of truth, with the failure story above |
| [`win/rules/rules.json`](win/rules/rules.json) | `make-config.ps1` | machine form spliced into `config.json`; the catch-all is appended by the script |
| [`win/policies/v2rayn-routing.json`](win/policies/v2rayn-routing.json) | v2rayN import | the same table as a complete `routing` object |
| [`mac/runtime/routing-source.json`](mac/runtime/routing-source.json) | `make-config.py` | same idea on the macOS side, plus the panel's ads / CN toggles |

Unifying these into one generator is [roadmap item 1](#roadmap) — it is the honest weak point of
the current layout and it is written down instead of hidden.

## Architecture

```mermaid
flowchart LR
    A[browser / CLI] -->|socks 10809 · http 10810| B[xray core]
    B -->|rule match| C{outbound}
    C -->|proxy| D[your server<br/>REALITY · VLESS-WS · hysteria2]
    C -->|direct| E[domestic site]
    C -->|block| F[blackhole]
    G[XaryNative.app<br/>menu bar] -.->|HTTP /api/*| B
    H[panel :2080] --- B
    I[node.json + routing-source.json] -->|make-config.py| J[config.json]
    J --> B
```

| Port | Purpose |
|---|---|
| `10809` | SOCKS5 inbound |
| `10810` | HTTP inbound — the auto-route probe goes through this one |
| `2080` | control panel — `GET /api/status /api/log /api/latency`, `POST /api/core /api/proxy /api/mode /api/node /api/settings /api/quit` |
| `10085` | Xray gRPC stats API (`StatsService`) |

`config.json` is generated, never hand-edited: `node.json` (one node) or `nodes.json` (a short
list you switch between) plus the routing source, merged by `make-config.py`. That is why a node
change never requires touching the core or the rules.

## Measured, not claimed

Campus network, laptop → Los Angeles node via Cloudflare Tunnel, 2026-12-08 09:38:

| Check | Result |
|---|---|
| DNS resolution | `198.51.100.20/21`, 2 resolvers |
| Root path | `404` (expected — the tunnel serves one path) |
| WS upgrade | `101 Switching Protocols` |
| Exit | US / LAX, ~70 ms RTT |
| `generate_204` ×3 | 1.22 s / 1.26 s / 1.40 s |
| 10 MB download | 2.34 s ≈ 34 Mbps |
| Second pass | 4.28 MB/s |

Those latency numbers are **bad**, and they are published on purpose: the same config from a
Windows box on a different ISP held a stable 70 ms, so the variable was the carrier, not Xary.
The full differential is in the session log:

> 非软件 / 非 MTU / 非客户端实现 / 非 REALITY 参数 —— 差异在运营商。
> Windows 出口电信稳定；Mac 出口移动 CMNET 对 443、2053 大包抑制。

If you only ever publish the good run, the next person with a broken path has nothing to compare against.

## Repository layout

```
xary/
├─ mac/
│  ├─ source/        main.swift · Sync.swift · pathcheck.py · bench_node.py · bench_gpt.py
│  ├─ runtime/       make-config.py (optional WS edge selection) · panel/{server.py,index.html} · *.json · *.sh
│  ├─ system/        com.xary.app.plist · com.yg.rule-server.plist · local.xary.proxy-sync.plist (LaunchAgents)
│  │                 install-sync.sh · check-gpt.command · rollback-sync.command
│  │                 linux/ — BBR drop-ins · original.conf · revert.sh (server-side, optional)
│  │                 rollback/ — v10–v13 files kept for standalone config/panel rollback
│  ├─ Mac-Codex-check.sh   read-only client-log / HTTPS diagnostic for macOS
│  └─ build-app.sh   assemble XaryNative.app from source + runtime
├─ win/
│  ├─ scripts/       xary-setup.ps1 · xary-hosts.ps1 · cf-edge.ps1 · auto-switch.ps1 · make-config.ps1
│  │                 switch-proxy.ps1 · start-proxy.ps1 · voice-*.ps1 · sync-*.ps1 · *.cmd / *.bat
│  ├─ presets/       client-tcp443.json · client-tcp.json · client-cf.json — candidates the switcher rotates through
│  │                 cf-seeds.json · cf-edge.json · cf-runtime/client-cf.json — edge pool, cache, verified copy
│  │                 skydive-relay.json · durable-relay.json · codex-executor-relay.json
│  ├─ launchers/     部署前检查.cmd · 一键部署.cmd · 连接检查.cmd · 双向传输检查.cmd · 上传检查.cmd · 刷新CF入口.cmd · 一键还原.cmd
│  ├─ policies/      routing-direct.json · deepseek-proxyoverride.reg — "keep this app off the tunnel"
│  └─ rules/         rules.yaml · rules.json   (policies/ for the v2rayN form)
├─ tests/            unittest suite for the macOS generator's edge selection (injected probes, no network)
├─ docs/
│  ├─ architecture.md · connection-recovery.md
│  ├─ routing.md
│  ├─ troubleshooting.md
│  ├─ rotate-ip.md
│  ├─ ip-filtered.md
│  ├─ desensitization.md
│  ├─ chatgpt-env-sync.md
│  ├─ win-voice-network.md
│  ├─ codex-relay.md · codex-sync-2026-12-30.zh-CN.md · cf-edge.md · windows-cf-2026-12-30-c.zh-CN.md · windows-duplex-2026-12-31-b.zh-CN.md
│  ├─ network-2026-12-19.zh-CN.md
│  ├─ xary-session.md
│  └─ session-log.zh-CN.md
└─ assets/           banner.png · panel.png · routing.png · gen_banner.py · gen_panel.py
```

Core binaries, `geoip.dat`, `geosite.dat`, the `.app` bundle and the whole `v2rayN/` tree are
**not** in git — `v2rayN.exe` alone is 101.9 MB. They ship in the Release assets instead.

## What this is not

- Not a subscription manager. One share link at a time (`POST /api/node {"link":"vless://…"}`), no
  node pool, no rule auto-update, no remote profile.
- Not a consumer installer. The macOS app is unsigned; you clear the quarantine bit yourself.
- Not a benchmark leader. The published numbers are one link, one day, and they say so.
- Not a failover cluster. Auto-route health-checks the configs on *this* machine — it does not
  monitor a fleet, and it never invents a node you did not write down.
- Not finished: `make-config.ps1` still hardcodes `tcp + reality`, so a VLESS-WS node is edited
  in `config.json` by hand. See roadmap.

Everything in this repository is placeholder data (`203.0.113.10`, `sub.example.com`,
`00000000-0000-4000-8000-000000000000`). There is no endpoint, credential, or account in it —
[`docs/desensitization.md`](docs/desensitization.md) lists the substitution table and the check
that produced zero hits.

## Roadmap

- [x] One node schema across both OSes; generated `config.json`
- [x] Panel API + menu-bar shell with clean shutdown
- [x] routing table separated from the core
- [x] origin-based criteria (`geosite:cn` + `geoip:cn`) instead of a hand-written list
- [x] Auto-route with debounce, cooldown and an audit log (panel + `auto-switch.ps1`)
- [x] Per-node handshake latency in the panel, UDP-aware
- [x] `switch-proxy.ps1`: bypass the server IP and the panel host by default
- [x] Prebuilt app targets `macosx13.0`, so it launches on the SDK it was built with
- [ ] Single rules generator: `rules.yaml` → `rules.json` + `routing-source.json` + v2rayN export
- [ ] `make-config.ps1`: VLESS-WS / hysteria2 branches (currently `tcp + reality` only;
      `presets/client-cf.json` is the hand-written way around it)
- [ ] One `auto-nodes.json` schema shared by both platforms
- [ ] Universal macOS binary (`xray` is arm64 only today)
- [ ] `brew install --cask` tap, and a signed + notarized `.app`
- [x] macOS: user-session proxy env sync (`XaryProxySync`) so the ChatGPT desktop app started from its
      own icon uses the local proxy (`docs/chatgpt-env-sync.md`)
- [x] Windows: ChatGPT-first failover, REALITY/TCP-443 candidate, and the voice-network loopback
      relay (`docs/win-voice-network.md`)
- [x] Server-side BBR experiment, interleaved A/B numbers and a rollback kit
      (`mac/system/linux/`, `docs/network-2026-12-19.zh-CN.md`)
- [x] Windows: watchdog-supervised Codex backend relays and a read-only Mac reconnect check
      (`docs/codex-relay.md`, `mac/Mac-Codex-check.sh`)
- [x] Adaptive Cloudflare edge for the WebSocket backup: TLS/WS probing, full-route acceptance,
      cached verified runtime, DNS fallback and one-click refresh (`docs/cf-edge.md`)
- [x] Connection recovery: burst fast re-check, same-node re-entry, verified backup ranking and
      post-switch work-traffic audit on macOS; bidirectional transfer-aware failover on Windows
      (`docs/connection-recovery.md`, `docs/win-unified-setup.md`)
- [ ] Latency tab that graphs the last 100 probes instead of a single number

## License

MIT © 2026 lvsun080403 — see [LICENSE](LICENSE).
