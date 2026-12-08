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

- **macOS** — a real AppKit app (`XaryNative.app`) with a menu-bar item and a local control panel on `:2080`. It starts the core, waits for `/api/status`, then opens the panel.
- **Windows** — a portable folder: `xray.exe` + four `.bat` files + two `.ps1` scripts. No installer, no registry, no .NET runtime.
- **Both** — the same node JSON shape, the same 13-group routing table, the same `socks5 :10809 / http :10810` ports.

No account. No subscription URL. No telemetry. No bundled endpoint — you point it at your own server.

## Why it exists

I run one node for myself across a laptop and a desktop. Every client I tried made the *routing
table* the least portable part: it was either expressed in a GUI-only format, or regenerated on
every core upgrade, or impossible to review before it silently sent traffic somewhere. So the
rules became a first-class artifact (`rules/rules.yaml` for humans, `routing-full.json` for
v2rayN import, `routing-source.json` for the macOS panel) and the program became replaceable.

The second reason is debugging. When a handshake fails on one machine and not another, you need
the core's stdout, the resolved rule, and the timings — not a spinner. This repo carries the
troubleshooting record from the day it was built: [`docs/session-log.zh-CN.md`](docs/session-log.zh-CN.md)
(13 documented Xray 26.11 pitfalls, and a case where the failure was the ISP, not the software).

## What's in the box

| | macOS | Windows |
|---|---|---|
| Shell | Swift/AppKit app, menu-bar item, WKWebView panel | `.bat` launchers + PowerShell helpers |
| Control surface | local panel `http://127.0.0.1:2080` | same panel, served by the bundled runtime |
| Core | Xray 26.11.9 (arm64) | Xray 26.11.9 (x64) |
| Extra GUI | — | v2rayN 7.25.6, with Xray / sing-box / mihomo kernels |
| Node source | `runtime/node.json`, `nodes.json` | `scripts/node.json` |
| Rules | `runtime/routing-source.json` → generated `config.json` | `rules/rules.yaml` + `rules.json` |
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

### Windows

```
Xary\
├─ app\xray.exe                 core
├─ rules\rules.yaml             the table, human-readable
├─ scripts\生成配置.bat          first run: create node.json, then build config.json
├─ scripts\1-连接.bat            start core + system proxy on
├─ scripts\2-断开.bat            proxy off, keep core
├─ scripts\3-关闭节点.bat        kill core + proxy off
└─ v2rayN\v2rayN.exe            optional GUI
```

Double-click `生成配置.bat` → fill `node.json` → double-click it again → look for
`Configuration OK.` → double-click `1-连接.bat`.

> Pick **one** front end. `v2rayN` and `1-连接.bat` both write `HKCU\...\Internet Settings`;
> running both produces the classic "connected but pages don't load".

## The routing table

<p align="center"><img src="assets/routing.png" alt="request fan-out: direct, proxy, block" width="100%"></p>

13 groups, ordered, first match wins, fallback `tcp,udp → proxy`:

| # | Group | Outbound | Entries |
|---|---|---|---|
| 1 | Block UDP/443 | `block` | 1 |
| 2 | Ad domains | `block` | 62 |
| 3 | Telegram + streaming unlock | `proxy` | 32 |
| 4 | AI sites (OpenAI, Claude, Gemini, Cursor…) | `proxy` | 24 |
| 5 | Google | `proxy` | 1 |
| 6 | LAN IPs / domains | `direct` | 2 |
| 7 | CN public DNS (IP / domain) | `direct` | 40 |
| 8 | CN streaming (Bilibili, iQiyi, Youku, Douyin…) | `direct` | 33 |
| 9 | Game platforms + CDN downloads | `direct` | 26 |
| 10 | Rest of CN (geoip + geosite) | `direct` | 2 |

Why UDP/443 is blocked first: QUIC fails *silently* on lossy paths, so a browser that picks
HTTP/3 looks broken while TCP would have worked. Blocking it forces a clean TCP fallback.

Three files, one meaning — for now:

| File | Read by | Role |
|---|---|---|
| [`win/rules/rules.yaml`](win/rules/rules.yaml) | humans | annotated source of truth |
| [`win/rules/rules.json`](win/rules/rules.json) | `make-config.ps1` | machine form spliced into `config.json` |
| [`win/rules/routing-full.json`](win/rules/routing-full.json) | v2rayN import | full 13-item `RoutingItem` set |
| [`mac/runtime/routing-source.json`](mac/runtime/routing-source.json) | `make-config.py` | same idea, macOS side |

Unifying these four into one generator is [roadmap item 1](#roadmap) — it is the honest weak
point of the current layout and it is written down instead of hidden.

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
| `10810` | HTTP inbound |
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
│  ├─ source/        main.swift · pathcheck.py · bench_node.py
│  ├─ runtime/       make-config.py · panel/{server.py,index.html} · *.json · *.sh
│  └─ build-app.sh   assemble XaryNative.app from source + runtime
├─ win/
│  ├─ scripts/       *.bat (GBK) · make-config.ps1 · switch-proxy.ps1 · node.example.json
│  └─ rules/         rules.yaml · rules.json · routing-full.json
├─ docs/
│  ├─ architecture.md
│  ├─ routing.md
│  ├─ troubleshooting.md
│  ├─ desensitization.md
│  └─ session-log.zh-CN.md
└─ assets/           banner.png · routing.png · gen_banner.py
```

Core binaries, `geoip.dat`, `geosite.dat`, the `.app` bundle and the whole `v2rayN/` tree are
**not** in git — `v2rayN.exe` alone is 101.9 MB. They ship in the Release assets instead.

## What this is not

- Not a subscription manager. One share link at a time (`POST /api/node {"link":"vless://…"}`), no
  node pool, no rule auto-update, no remote profile.
- Not a consumer installer. The macOS app is unsigned; you clear the quarantine bit yourself.
- Not a benchmark leader. The published numbers are one link, one day, and they say so.
- Not finished: `make-config.ps1` still hardcodes `tcp + reality`, so a VLESS-WS node is edited
  in `config.json` by hand. See roadmap.

Everything in this repository is placeholder data (`203.0.113.10`, `sub.example.com`,
`00000000-0000-4000-8000-000000000000`). There is no endpoint, credential, or account in it —
[`docs/desensitization.md`](docs/desensitization.md) lists the substitution table and the check
that produced zero hits.

## Roadmap

- [x] One node schema across both OSes; generated `config.json`
- [x] Panel API + menu-bar shell with clean shutdown
- [x] 13-group routing table separated from the core
- [ ] Single rules generator: `rules.yaml` → `rules.json` + `routing-source.json` + v2rayN export
- [ ] `make-config.ps1`: VLESS-WS / hysteria2 branches (currently `tcp + reality` only)
- [ ] `switch-proxy.ps1`: bypass the server IP and panel host by default (panel times out under system proxy)
- [ ] Universal macOS binary (`xray` is arm64 only today)
- [ ] `brew install --cask` tap, and a signed + notarized `.app`
- [ ] Latency tab that graphs the last 100 probes instead of a single number

## License

MIT © 2026 lvsun080403 — see [LICENSE](LICENSE).
