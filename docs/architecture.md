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
| `node.json` → `pinned` | user | panel | manual node pick; still probed and logged, never auto-cleared |

`system_proxy` closes the one gap the other entries open: the toggles survived a restart but the
system proxy did not, so the core came back up with nothing pointed at it. The panel now re-applies
`proxy_set()` on start, which is why `settings.json` owns that key instead of `mode.txt`.

`config.json` being a build artifact is the load-bearing decision: it means the panel can change
mode, node, or rule toggles and be *certain* the running core matches the UI, because it rebuilds
and re-validates before every start.

## Auto-route

A background thread (`_auto_worker`, every `AUTO_INTERVAL = 15 s`) runs `auto_route_tick()`:

1. Skip when `settings.auto_route` is off or the core is not running. If the active node carries
   `pinned`, it is still probed every round, and a failure is logged
   (`锁定节点 … 探测不健康 … 保持锁定不切换`), but the panel **never** clears `pinned` and never
   switches away on its own — a manual choice is honoured until the user picks another node.
   (Up to 1.4.x three failed rounds cleared the pin; that was removed after 2026-12-15, when it
   moved a Mac off its pinned WS node during an ISP stall. See
   `docs/server-migration-2026-12-15.zh-CN.md`.)
2. `probe_targets()` — three `curl -x http://127.0.0.1:10810` calls in parallel:
   `gstatic.com/generate_204` → 204, `cp.cloudflare.com/generate_204` → 204,
   `api.openai.com/v1/models` → 401. Returns `(ok_count, best_seconds, detail)`. Probing *through*
   the proxy is the whole point: a live process with a dead tunnel must not read as healthy.
3. `healthy_enough()`: at least 2 targets answered, or exactly 1 answered in ≤ 2.5 s. Unhealthy
   rounds increment `_AUTO["fail"]` up to `AUTO_FAIL_N = 3`; a healthy round resets it and logs a
   recovery line if it had been failing.
4. At `fail == 3` and 120 s after the last switch, build the candidate list: drop hysteria2 when
   `settings.skip_hysteria` is true (default), drop nodes blacklisted in `panel/bad.json` for 10
   minutes (`mark_bad()`), and log how many were dropped. If the bad list would empty the candidate
   set, it is cleared — a stale blacklist must not lock the machine out. hysteria2 is dropped
   because its TCP port handshakes even while the QUIC data path is throttled to zero.
5. Sort candidates by `_rank()`: ws = 10, tcp ports 2053/443/22 = 20/30/40, hysteria2 = 90+. For
   each candidate: `set_active()` + restart the core, then `verify()` — two rounds 1.6 s apart that
   must both pass `healthy_enough()`. First candidate that passes is kept
   (`auto_selected: true`). A candidate failing verification twice (across rounds) is blacklisted
   for 10 minutes via `mark_bad()`.
6. If every candidate fails, `switch_to(prev)` restores the previous node and the 120 s cooldown
   starts; the machine is never left on the last node that happened to be tried.

Log lines carry a reason (`不健康 …`, `拉黑 … 10 分钟`, `开始切换，按优先级尝试 N 个候选`,
`切换到 … 验证通过 …`, `候选全部不可用，已回滚到 …`), land in `panel.log`, and the last 40 are
exposed as `_AUTO["log"]` for `/api/status`. `measure_nodes()` reuses the same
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
