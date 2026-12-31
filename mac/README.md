# macOS — XaryNative.app

Swift/AppKit shell + a stdlib-only Python panel. The app is the *only* thing you double-click;
everything it needs lives inside `Contents/Resources/runtime/`.

```
XaryNative.app/Contents/
├─ MacOS/Xary                 compiled Swift shell (main.swift)
XaryProxySync                 user-level session env sync helper (source/Sync.swift; system/)
├─ Resources/AppIcon.icns
└─ Resources/runtime/
   ├─ xray                    Xray 26.11.9, arm64
   ├─ geoip.dat geosite.dat
   ├─ node.json nodes.json    node(s)
   ├─ routing-source.json     routing source (v2rayN RoutingItem shape)
   ├─ rules-active.json       converted rules, what the panel lists
   ├─ make-config.py          node + rules + settings + mode → config.json
   ├─ panel/server.py         panel backend :2080 (stdlib only)
   ├─ panel/index.html        panel UI
   ├─ settings.json mode.txt  toggles / routing mode
   └─ start.sh stop.sh status.sh service.sh
```

## Install

```bash
xattr -dr com.apple.quarantine ~/Applications/XaryNative.app
chmod +x ~/Applications/XaryNative.app/Contents/Resources/runtime/xray
open ~/Applications/XaryNative.app
```

Gatekeeper blocks an unsigned bundle whose `xray` lost its execute bit during unzip. Both
commands above are consequences of that, not optional polish.

## Node formats

`node.json` is a single node. `make-config.py` picks the outbound branch by fields, not by a flag:

| Node | Required fields | Generated outbound |
|---|---|---|
| VLESS + REALITY | `address port uuid publicKey shortId serverName` (+ `flow fingerprint spiderX`) | `vless` / `tcp` / `reality` |
| VLESS + WS + TLS | `address port uuid serverName`, `transport:"ws"`, `path`, `host` — **`flow` must be empty** | `vless` / `ws` / `tls` |
| Hysteria2 | `address port auth`, `type:"hysteria2"` (+ `obfsPassword`, `certSha256`) | `hysteria` / `version:2` / `tls` |

```json
{
  "type": "vless", "name": "LA-REALITY",
  "address": "203.0.113.10", "port": 443,
  "uuid": "00000000-0000-4000-8000-000000000000",
  "publicKey": "PUBLIC_KEY_BASE64URL_44CHARS_PLACEHOLDER000",
  "shortId": "000000", "serverName": "www.cloudflare.com",
  "spiderX": "/", "fingerprint": "chrome", "flow": "xtls-rprx-vision",
  "socksPort": 10809, "httpPort": 10810
}
```

`nodes.json` is a list of the same objects; the panel switches between them and re-runs
`make-config.py` on every switch. `POST /api/node {"link":"vless://…"}` appends one by parsing a
share link (`vless://` and `hysteria2://` / `hy2://` are understood).

## Regenerate by hand

```bash
cd ~/Applications/XaryNative.app/Contents/Resources/runtime
python3 make-config.py                       # writes config.json + rules-active.json
./xray run -test -c config.json              # expect: Configuration OK.
```

`config.json` is a build artifact. Editing it is how you lose a change on the next toggle — edit
`node.json` / `routing-source.json` / `settings.json` / `mode.txt` instead.

| Input | Effect |
|---|---|
| `settings.json {"ads":false}` | drop rules whose `Remarks` contains `广告` |
| `settings.json {"cn_direct":false}` | drop rules whose `Remarks` contains `中国` or `国内` |
| `mode.txt` = `rule` | 13-group table, `domainStrategy: IPIfNonMatch`, fallback `tcp,udp → proxy` |
| `mode.txt` = `global` | one rule: everything → `proxy` |
| `mode.txt` = `direct` | one rule: everything → `direct` |

## Panel contract

`http://127.0.0.1:2080`, loopback only, no auth.

```
GET  /api/status          pid, ports, proxy state, uplink/downlink, exit ip/loc,
                          node.type/transport/label, latencies{}, auto{enabled,pinned,fail,log,last_tt}
GET  /api/log?n=60        tail of xray.log
GET  /api/latency         per-node TCP handshake x3 (20 s cache); null for hysteria2
POST /api/core            {"action":"start"|"stop"|"restart"}
POST /api/proxy           {"action":"on"|"off"}
POST /api/mode            {"mode":"rule"|"global"|"direct"}
POST /api/node            {"link":"vless://…"} or {"index":1}
POST /api/settings        {"ads":bool,"cn_direct":bool,"autostart":bool,"auto_route":bool}
                          auto_route:true clears the pinned flag in node.json
                          (the auto-route thread itself never clears it — see below)
POST /api/node/delete     {"index":1}
POST /api/quit            stop core, proxy off, exit panel
```

Every `core` / `mode` / `node` / `settings` call re-runs `make-config.py` first, then
`xray run -test`, then starts the process, then waits up to 9 s for `10809` via `nc -z`.
`/api/latency` measures a **TCP handshake**, so a REALITY node that handshakes but rejects
still looks fast — it is a reachability probe, not a health check. That is exactly why auto-route
does not use it: `auto_route_tick()` probes three targets in parallel **through**
`127.0.0.1:10810` every 15 s (two must answer, or one in ≤ 2.5 s), needs `AUTO_FAIL_N = 3`
consecutive bad rounds, verifies every candidate for two rounds before keeping it, blacklists a
twice-failed candidate in `panel/bad.json` for 10 minutes, rolls back to the previous node if all
candidates fail, and cools down 120 s between switches. The first half of that is the same probe
one level up: `probe_targets()` returns `(ok_count, best_seconds, detail)` where `detail` looks
like `gstatic=1.22s cp.cloudflare.com=- api.openai.com=-`.

`node.json` `"pinned": true` is a hard stop for the auto-route thread: the pinned node is still
probed each round and any failure is appended to the log
(`锁定节点 … 探测不健康 … 保持锁定不切换`), but `pinned` is never cleared and the active node is
never switched away automatically — only picking another node (or toggling auto-route in the
panel, which rewrites `settings.json`) changes it. Up to 1.4.x three failed rounds dropped the pin;
that was removed on 2026-12-15 after it moved a Mac off the pinned WS node during an ISP stall
(`docs/server-migration-2026-12-15.zh-CN.md`). `settings.json` also accepts
`"skip_hysteria": true` (default) to keep hysteria2 out of the failover list: such an endpoint can
complete a TCP handshake while its QUIC path delivers zero bytes, which is the exact shape of a
probe that lies.

### Faster recovery and work-traffic audit (2.2.0)

The 15 s interval above is still the healthy cadence. 2.2.0 changes what happens when the path
breaks, without lowering the failover gate:

- **Reset burst → earlier probe.** Newly appended WebSocket `connection reset by peer` lines for
  the active outbound's own address and port can schedule the next health round early. The burst
  must contain at least six fresh failures across two distinct seconds inside a five-second window;
  replaying old lines at the end of the log does not trigger it. A burst never switches directly,
  never bypasses a pin, does not act in direct mode and still respects the cooldown. While
  unhealthy, the first two retries run about 5 s apart.
- **Same node, new entrance first.** For a WebSocket node, `_find_replacement()` asks the adaptive
  CF edge path for a fresh entrance for the current node before trying another node. Its other
  work-sync outbounds remain in place. Sleep gaps reset the observation window instead of counting
  as failure time.
- **Small verified shortlist.** At most two backup candidates run in isolation on temporary
  loopback ports and must pass the health check for two rounds; the live core keeps serving during
  that trial. The current line is re-probed right before commit, concurrent settings/config edits
  invalidate the candidate snapshot, and a failed stop/start during commit restores the old files.
  Three healthy targets are still `gstatic.com`, `cp.cloudflare.com` and `api.openai.com`; a Work
  backend response is an additional keep-alive signal, not a replacement for them.
- **Upload timing as a tie-breaker.** Only after backups pass health, each is timed on a single
  synthetic 64 KiB zero-byte upload to `speed.cloudflare.com` through its probe port. The score
  ranks qualified backups; it is not a download benchmark or a promise of lower model latency.
- **90 s post-switch audit.** A switched route reports `work_health` in `/api/status`. It combines
  periodic public Work endpoint reachability through the local HTTP inbound with counts of newly
  appended local Codex desktop log events (transport, history responses, request/heartbeat
  timeouts). It stores counters, not message text, does not send chat messages or mark anything
  read, and does not change Wi-Fi. Public reachability and a synchronized conversation are not the
  same signal; see [`docs/connection-recovery.md`](../docs/connection-recovery.md).

The route tests (`source/route-test.py`) cover burst thresholds, cooldown, same-node re-entry,
health rollback, upload ranking and the Work-alive signal offline. On Windows the same source is
tested with a compatibility guard for `os.fchmod`. Upstream v14's previous panel snapshots are
archived for rollback under `system/rollback/v13/` and `system/rollback/v12/`.

## CLI instead of the app

```bash
./start.sh      # core only, no panel, no system proxy
./stop.sh
./status.sh     # pid, ports, last 20 log lines
./service.sh    # usage: service.sh start|stop|restart|status
```

These are the same operations the panel performs, minus the HTTP layer — useful over SSH or when
the panel itself is the thing that is broken.

## Optional local ChatGPT Relay (2.0.0)

`system/relay/` contains the opt-in Xary ChatGPT Relay 1.0.0 for Apple-silicon macOS 14+. Use it
when an app still bypasses the system proxy and needs the main `chatgpt.com:443` connection
steered to loopback. It is a plain TCP relay through Xary's local HTTP inbound; it does not
terminate TLS, install certificates, capture packets or edit hosts. Installation is an
administrator-authorized system LaunchDaemon, separate from the app's LaunchAgent, and must be
removed explicitly.

```bash
cd system/relay
shasum -a 256 -c relay-manifest.txt
bash ./01-Install.command     # inspect first; authorize at the macOS prompt
bash ./02-Check.command       # read-only state and connectivity report
bash ./03-Pause.command       # pause and restore ordinary resolution
bash ./04-Resume.command
bash ./05-Uninstall.command
```

The component keeps its binaries under `bin/` (not committed to git; present in the macOS
Release asset; `Source/build.sh` rebuilds them). While active, the scoped DNS answer applies to
every process resolving `chatgpt.com` through the system resolver on that Mac. The complete
operator guide, status table, privacy boundaries and checks are in
[`system/relay/README.md`](system/relay/README.md); repository-level notes and upstream evidence
caveats are in [`docs/xary-relay.md`](../docs/xary-relay.md).

The v11 runtime also offers optional ChatGPT edge routing for the existing `LA-CF-WS` node in
`runtime/make-config.py`: only in rule mode, only when `sub.example.com` currently resolves to
the configured test edge `198.51.100.21`, it adds a dedicated Mux outbound and separate rules
for the ChatGPT/Codex Work sync names. Other nodes, direct mode and root remote streams bypass
that path. Replace the TEST-NET edge with an address your own DNS actually returns; never add a
literal edge without checking it.

## Reconnect diagnostic (read-only)

1.9.0 adds no Mac relay and changes no app, LaunchAgent or routing code. Windows received the
Codex backend relays; on macOS the companion is `Mac-Codex-check.sh` beside this README. Run it
from Terminal after reproducing a slow load:

```bash
bash Mac-Codex-check.sh
```

It is optional and read-only. After checking that it is on Darwin, it prints process counts and
the enabled system-proxy summary, then aggregates the last ~20 minutes of client logs in
`~/Library/Logs/{Codex,ChatGPT}` into counts and latest UTC timestamps for seven signatures
(offline remote environment, unknown stream, sequence gap/replay timeout, opening handshake
timeout, thread load/resume failures, durable-host errors, executor rendezvous unavailable)
plus remote-control connections. It also times HTTPS to `chatgpt.com` and the two Codex backend
names directly and, when `127.0.0.1:10810` is listening, through Xary's HTTP proxy. Output is
limited to aggregates and timings — no raw log lines, chat text, host IDs or credentials.

Counts are hints, not proof: one fault can be logged many times and zero new events does not
mean the session is healthy. 401/403/404 proves an HTTPS response only. The script changes no
network setting and fixes nothing by itself. It passed `bash -n`; it has not been run on macOS
by the maintainer. What Windows observed, and why two-way acceptance is still open, is in
[`docs/codex-relay.md`](../docs/codex-relay.md).

## Server-side BBR (optional, Linux only)

The macOS app never modifies the server. The Los Angeles VPS had TCP BBR enabled for new
connections (queue stays `fq_codel`) and was measured on the same Mac, node and rule mode:
ChatGPT home HTML median 4.40 s → 2.81 s, 256 KiB download 7.28 s → 2.84 s, Google home
2.05 s → 2.08 s, TTFB 1.22 → 1.41 s. Drop-in configs, the original CUBIC setting, `revert.sh` and
the migration/rollback steps are archived in [`system/linux/`](system/linux/README.md); full
samples and caveats are in [`docs/network-2026-12-19.zh-CN.md`](../docs/network-2026-12-19.zh-CN.md).
Run those shell commands on the Debian server, never on the Mac.

## Build from source

```bash
./build-app.sh            # swiftc main.swift → XaryNative.app; Sync.swift → XaryProxySync (--selftest)
```

`build-app.sh` compiles `source/main.swift`, writes `Info.plist`, copies `runtime/`, compiles
`source/Sync.swift` to `build/XaryProxySync` and runs its `--selftest`, then ad-hoc signs
(`codesign --force --deep --sign -`). It reproduces the shipped structure; the shipped
bundle was built this way on Apple silicon. Intel is untested — the bundled `xray` is arm64 only.

## Start at login

`system/com.xary.app.plist` is a LaunchAgent that lives in `~/Library/LaunchAgents`:

```bash
cp system/com.xary.app.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.xary.app.plist
```

`system/com.yg.rule-server.plist` does the same for a rule server on `:6099` if you run one. The
in-app "start at login" toggle writes the same plist, so the two paths do not fight.

## What breaks, and why

`docs/troubleshooting.md` has the full table. The three that cost the most time:

1. `protocol: "hysteria2"` → *unknown config id*. Xray 26.11 calls it `hysteria` with `settings.version: 2`.
2. WebSocket + REALITY → handshake fails. WS nodes need `security: tls` and an **empty `flow`**.
3. `curl` against the tunnel without `--http1.1` → `400`. HTTP/2 does not do `Upgrade`, so the probe lies.
