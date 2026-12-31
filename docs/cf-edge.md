# Adaptive Cloudflare edge (Xary 2.1.0)

The WebSocket route is the backup that should still work when the primary addresses are unhappy.
That only holds if the Cloudflare edge in front of the WebSocket host is reachable from the
network currently in use. A cached DNS answer can be stale, and the first answer is not always
the best path. Xary 2.1.0 therefore treats the edge as something to **measure**, not assume.

This changes only the `LA-CF-WS` WebSocket preset. REALITY, TCP-443 and hysteria2 nodes keep
their existing configs and behaviour.

## What gets generated

`make-config.py` on macOS and the unified Windows runtime both read the usual WebSocket proxy
template: hostname, SNI and `/ws` path stay intact. When an edge address is selected, the
generated config has three proxy-derived roles sharing that edge:

| Outbound | Used for | Connection style |
|---|---|---|
| `chatgpt-remote` | main `chatgpt.com` | its own connection, mux off |
| `proxy` (original) | Codex backend + executor names, and the `ws` subdomain | regular proxy, unchanged |
| `chatgpt-cf` | other `chatgpt.com` subdomains | mux enabled, concurrency 4, XUDP concurrency −1 |

The three new rules go before the original proxy-domain rule, in this order: remote full host,
the three sync/backend names, then the remaining `chatgpt.com` domains. Everything else in the
routing table keeps its order. The measured exit is still the one the routing table chooses.

## How a candidate earns its place

### macOS generator

`mac/runtime/make-config.py` exposes `_pick_cf_edge(...)` and `_ws_probe(...)` as small functions
with injected DNS and probe hooks, so the selection logic can be tested without network access.

- Candidates are the cached entry for this host (if any), current DNS A answers and optional
  seeds, filtered to public IPv4 and deduplicated. A cache from another host is ignored.
- Each probe opens TCP + TLS with certificate verification and SNI, then sends a WebSocket
  upgrade and requires HTTP `101`, a token-aware `Upgrade`/`Connection`, and the expected
  `Sec-WebSocket-Accept` derived from the client nonce. Certificate checking is not disabled.
- Probes run concurrently. The fastest successful candidate is preferred; a failed or timed-out
  probe is just a failed candidate. The cache stores metadata only
  (`host`, `ip`, `latency`, `tested`, `ok`, `ts`) and is replaced atomically after a success.
- If nothing passes, selection keeps the previous cache and falls back to the address family
  the old generator would have used. Direct mode and non-WS nodes never trigger probing.

Windows shares the strategy but adds end-to-end acceptance because a successful handshake does
not prove that the tunnel can carry real responses.

### Windows `cf-edge.ps1`

- Candidate pool: previous verified cache, DNS answers and `cf-seeds.json`, only public IPv4,
  deduplicated, capped at 14. The seeds are hints, not overrides: the fastest working address
  wins regardless of which OS found it.
- Handshake stage: up to eight parallel runspaces check TCP, TLS hostname/certificate and
  WebSocket `101`/accept reply (bounded connect, TLS and read timers).
- Route stage: handshake winners are ordered by latency and evaluated in batches of at most
  three, each with its own temporary loopback port and the real bundled engine. No new batch is
  started after the 70 s budget. The checks cover the ChatGPT home page (must finish with a
  complete HTTP 200 download), small API/Codex endpoints and egress. Unauthenticated `401/403/404`
  on a working API only shows HTTP reachability; it is not treated as a substitute for the page
  download. Edge addresses are probed with normal TLS validation and the original host/SNI.
- Acceptance: the first candidate that passes the full checks becomes `proxyVerified: true` in
  `cf-edge.json`; the generated config is written to `cf-runtime\client-cf.json`, with template
  and config SHA-256 recorded in the cache. If all pinned candidates fail, the ordinary DNS form
  is tried through the same route checks. If that also fails, the last verified files are left
  untouched. A fast handshake alone never overwrites a working runtime.

`cf-runtime\client-cf.json` is the verified working copy. `client-cf.json` stays the read-only
template. On first install the setup imports a shipped runtime only when its cache is under six
hours old, verified against its pins, and no local cache exists yet; older entries are re-tested
locally.

## Refresh, failover and rollback

- `刷新CF入口.cmd` asks the running watchdog to re-test now. It updates the backup runtime; it
  does not switch away from a healthy main node.
- `auto-switch.ps1` keeps watching the primary as before. Before failing over to the CF backup
  it checks that route is usable; if CF is persistently failing it tries to choose a new edge
  first.
- Every ~60 s the watchdog compares the active IPv4 address, default gateway and interface
  combination in memory only. No Wi-Fi name is stored. A change, or recovery after a detected
  outage, schedules a re-test. The change detector has a 180 s cooldown and retries a failed
  test after 15 minutes.
- Seamless roaming with the same address/gateway may not trigger the detector; use the manual
  refresh. Xary does not choose or take over your Wi-Fi connection.
- The deployment plan is `%APPDATA%\dsh-proxy\xary-unified-30c.json`. Undo restores the previous
  watchdog, keeps its dated backups and leaves unrelated voice/sync state alone. Refresh backs up
  the old cache/runtime beside them before replacement. For a multi-version rollback, undo in
  reverse version order.
- To undo only the macOS generator change, work in a separate full extracted copy, replace
  `runtime/make-config.py` with `system/rollback/v11/make-config.py`, move
  `runtime/cf-edge.json` out of that copy, regenerate, run `xray run -test`, then rebuild.
  Older networks may again fail to connect; the original v12 package stays untouched.

## Evidence and limits

The upstream field record is [`windows-cf-2026-12-30-c.zh-CN.md`](windows-cf-2026-12-30-c.zh-CN.md).
It reports, on the maintainer's full private build:

- one Windows PowerShell 5.1 round checked 14 candidates, six passed the handshake, and the
  selected edge completed the home page with HTTP 200 (handshake 2.172 s, first byte 2.176 s,
  full page 3.127 s);
- seven config sets passed engine validation, the original REALITY 2053 primary stayed selected,
  and five consecutive full-page downloads through local `10809` returned 200 in
  2.441 / 2.598 / 2.718 / 2.198 / 1.807 s;
- isolated simulations covered upgrade from the previous version, repeated deployment, denied
  authorization, config conflicts, undo, cached-value validation, simulated network change and
  recovery, failure without overwrite, and DNS fallback.

Those are short field observations on one network, not an availability guarantee or a speed
promise for model generation, voice or remote-session media. Real Wi-Fi roaming, OS reinstall,
microphone use and unopened remote sessions were not exercised. Cloudflare and the WebSocket
endpoint are third-party services and can change or rate-limit any address at any time.

This repository's checks are narrower and reproducible: the macOS selector has injected unit
tests and syntax checks, PowerShell scripts are parsed, shipping hashes are compared, and the
sanitized bundle must refuse installation. The sanitized seeds use documentation addresses and
are filtered out by the public-IPv4 guard by design; the sanitized cache is a template, not a
measurement. No live macOS or Windows tunnel acceptance is claimed here.

## Sanitized template notes

`cf-seeds.json`, `cf-edge.json` and `cf-runtime/client-cf.json` keep the same review layout as
the rest of the public bundle. Addresses are reserved documentation ranges, `latency`/`ts` are
empty/zero, and credentials remain placeholders. `deploy.json` is `installable: false`, so the
setup will validate and report but refuse to modify the machine. A self-use build replaces
these values with its own node inputs, regenerates manifests/pins and is never uploaded.

## Relationship to 2.2.0 transfer recovery

The edge selector described here remains the candidate-discovery and verification library for CF
routes. In 2.2.0 it gains two callers beyond a manual `刷新CF入口.cmd` / `-RefreshEdge`:

- on macOS, a failed WebSocket node first asks for a fresh entrance for the same node before
  considering other nodes; that trial still requires two health rounds and passes the same
  pre-commit snapshot checks;
- on Windows, transfer-triggered failover tries another CF entrance first and requires the
  isolated candidate to pass both health rounds and the slow-direction throughput bar. A failed
  publish restores the previous verified cache. The existing healthy primary is never replaced by
  a refresh.

The 2.2.0 performance evidence and transfer thresholds belong to
[`connection-recovery.md`](connection-recovery.md) and [`win-unified-setup.md`](win-unified-setup.md);
the field observations above are from the earlier 2.1.0 round and are not relabeled as 2.2.0
results.
