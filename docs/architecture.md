# Architecture

Three pieces, one contract each. The point of the split is that you can replace any one of them
without touching the other two.

```
┌─ shell ──────────────┐   ┌─ panel (HTTP) ────────┐   ┌─ core ───────────────┐
│ Swift/AppKit (macOS) │──▶│ python3 stdlib :2080  │──▶│ xray run -c config   │
│ bat + ps1 (Windows)  │   │ status/core/proxy/…   │   │ socks 10809 http 10810│
└──────────────────────┘   └───────────────────────┘   └──────────────────────┘
             │                        │                          ▲
             └──── node.json ─────────┴── make-config.py ────────┘
                       routing-source.json
                       settings.json  mode.txt
```

## Process lifecycle (macOS)

1. `XaryNative.app` starts `panel/server.py` with `XARY_HOME` pointing at
   `Contents/Resources/runtime`, stdout/stderr into `panel.log`.
2. The shell polls `GET /api/status` until the panel answers.
3. The shell `POST /api/core {"action":"start"}` and loads `http://127.0.0.1:2080` in a WKWebView.
4. `start_core()`: run `make-config.py` → `xray run -test -c config.json` → require the literal
   string `Configuration OK` → `Popen([xray, "run", "-c", config], start_new_session=True)` →
   write `xray.pid` → poll `nc -z 127.0.0.1 10809` for up to 9 s.
5. On quit: `POST /api/proxy {"action":"off"}` then `POST /api/core {"action":"stop"}` then
   `os._exit`. The panel exits last, so the proxy is never left pointing at a dead port.

`start_new_session=True` is deliberate: the core must survive the panel restarting, and must not
inherit a controlling terminal that dies with the shell. The cost is orphan risk on a hard kill —
which is why the pid file exists and `core_pid()` probes with `os.kill(pid, 0)` instead of
trusting the file.

## State files

| File | Owner | Written by | Notes |
|---|---|---|---|
| `node.json` | user | you, or `POST /api/node` | active node |
| `nodes.json` | user | panel, on link import | list; switching rewrites `node.json` |
| `routing-source.json` | repo | — | v2rayN `RoutingItem` array, 7 items |
| `rules-active.json` | generated | `make-config.py` | what the panel lists: `{remark, tag, count}` |
| `settings.json` | user | panel | `ads`, `cn_direct`, `auto_route`, `skip_hysteria`, `system_proxy` |
| `mode.txt` | user | panel | `rule` / `global` / `direct` |
| `config.json` | generated | `make-config.py` | never hand-edited; rebuilt on every core call |
| `xray.pid`, `xray.log`, `panel.log` | runtime | core/panel | log rotates at 5 MB on start |
| `node.json` → `pinned` | user | panel | manual node pick; watched, auto-cleared after 3 failed probes |

`system_proxy` closes the one gap the other entries open: the toggles survived a restart but the
system proxy did not, so the core came back up with nothing pointed at it. The panel now re-applies
`proxy_set()` on start, which is why `settings.json` owns that key instead of `mode.txt`.

`config.json` being a build artifact is the load-bearing decision: it means the panel can change
mode, node, or rule toggles and be *certain* the running core matches the UI, because it rebuilds
and re-validates before every start.

## Auto-route

A background thread (`_auto_worker`, every `AUTO_INTERVAL = 15 s`) runs `auto_route_tick()`:

1. Skip when `settings.auto_route` is off or the core is not running. A node carrying
   `pinned` is not skipped — it is *watched*: probed once per round, and after three consecutive
   failures (`_AUTO["pin_fail"]`) the pin is cleared in `node.json` and control falls through to
   normal failover. A manual pick should not be able to make the machine unreachable.
2. `probe_proxy()` — `curl -x http://127.0.0.1:10810 https://www.google.com/generate_204`,
   returning `time_total` or `None`. Probing *through* the proxy is the whole point: a live
   process with a dead tunnel must not read as healthy.
3. `tt <= AUTO_FAIL_TT (2.8 s)` → reset the failure counter, log a recovery line if it had been
   failing.
4. Otherwise increment; on the first failure re-probe after 5 s. A single bad sample is a network
   hiccup, not a reason to drop a working session.
5. Build the candidate list, dropping hysteria2 when `settings.skip_hysteria` is true (the
   default) and logging how many were dropped. A hy2 endpoint handshakes over TCP even when its
   QUIC data path is throttled to zero bytes, so keeping it in the list costs 3–5 minutes of
   pointless switching before the truth shows up.
6. Sort candidates by `_rank()` (ws at 40, tcp ports 2053/443/22 at 10/20/30), then for each:
   `set_active()` + restart the core, `probe_proxy()`
   again after 2 s, stop at the first candidate that answers. A 120 s cooldown prevents flapping.

Log lines carry a reason (`不健康 …`, `二次探测恢复 …`, `已切换到 …`), land in `panel.log`, and the
last 6 are exposed as `_AUTO["log"]` for the panel footer. `measure_nodes()` reuses the same
`ThreadPoolExecutor(8)` shape for the per-node latency badges, skipping hysteria2 because a TCP
connect against a QUIC port measures nothing.

## Panel API

Loopback only, no authentication — the trust boundary is "a process on this machine". Methods and
bodies are listed in [`mac/README.md`](../mac/README.md#panel-contract); the contract that matters
for scripted use:

```bash
curl -s http://127.0.0.1:2080/api/status
curl -s -X POST -d '{"action":"restart"}' http://127.0.0.1:2080/api/core
curl -s -X POST -d '{"action":"on"}'      http://127.0.0.1:2080/api/proxy
curl -s -X POST -d '{"mode":"global"}'    http://127.0.0.1:2080/api/mode
```

Mutating endpoints return `{"ok": bool, "msg": str, "status": {...}}` — `msg` carries the tail of
`xray -test` output on failure, which is the reason the panel is a separate process and not a
Swift-coded supervisor: the error text arrives intact instead of being swallowed by a UI layer.

## Traffic accounting

Xray's own gRPC stats API is enabled (`dokodemo-door` on `10085`, `StatsService` +
`HandlerService` + `LoggerService`), and the panel sums `inbound>>>*>>>uplink|downlink` via
`xray api statsquery`. No counters live in the panel; restarting the panel does not reset
accounting, and restarting the core does.

Exit identity comes from `curl -x http://127.0.0.1:10810 https://www.cloudflare.com/cdn-cgi/trace`,
cached 20 s. That request also proves the proxy path end-to-end, so a stale `—` in the panel is a
real signal, not a missing field.

## Failure modes designed for

| Failure | What happens | Why this way |
|---|---|---|
| bad `node.json` | `xray -test` fails, `msg` returns the parse error, pid file untouched | the previous core keeps running |
| port 10809 already taken | core starts, readiness poll times out, UI says `started (port not ready)` | a supervisor that hides this is worse than one that reports it |
| panel killed | core survives (own session), proxy still points at a live port | worse to drop connectivity than to leak a process |
| app killed hard | pid file goes stale, next launch detects it via `kill(pid, 0)` | one code path for both cases |
| config drift | impossible: rebuilt from sources before every start | single source of truth |

## Windows, same contract, thinner shell

`make-config.ps1` is the same merge (`node.json` + `rules.json` → `config.json`, then
`xray run -test`). `switch-proxy.ps1` writes `ProxyEnable` / `ProxyServer` / `ProxyOverride`
under `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings` and then calls
`InternetSetOption(39)` + `(37)` — without those two calls the registry change is invisible to
running browsers until the next settings dialog is opened.

There is no panel on Windows; the `.bat` files are the control surface (`5-自动切换.bat` runs the same state machine via `auto-switch.ps1 -Watch`). That is a deliberate
reduction: a batch file cannot show traffic counters, but it also cannot fail to start because a
Python interpreter moved.
