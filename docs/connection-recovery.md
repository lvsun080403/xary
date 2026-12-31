# Connection recovery and work-traffic checks (Xary 2.2.0)

A tunnel can be technically up while the path behind it is resetting, slow in one direction, or
usable for ordinary websites but not for the work backend. Xary 2.2.0 makes the watchdog's
decisions reflect that difference on both platforms.

This page describes the code shipped in 2.2.0. It is a design and operations reference, not a
claim that a particular network or account will be faster.

## macOS: recover a usable connection sooner

The watchdog lives in `mac/runtime/panel/server.py`; the configuration generator is
`mac/runtime/make-config.py`. A standard tick still probes through the local proxy, normally every
15 seconds. The existing safety rules remain: three consecutive unhealthy rounds before evaluating
alternatives, a 120-second cooldown after a switch, and a manual pin that is never cleared
automatically.

### 1. A reset burst buys an earlier re-check, not a direct switch

When the active outbound is WebSocket, the watchdog follows newly appended lines of Xary's own
log. Six or more `connection reset by peer` failures for that outbound's address and port, within a
fresh five-second window and spread across at least two distinct seconds, indicate a burst.
Repeated copies of one old error do not count, unrelated destinations do not count, and a restart
or rotated log resets the window.

A burst only makes the next probe due sooner. It never skips a health round, never overrides a
pin, does not run in direct mode, and respects the switch cooldown. While the route is failing,
the first two retries are scheduled about five seconds apart instead of waiting the full normal
interval. A gap caused by sleep is treated as a new observation window, not as a long outage.

### 2. Same node first, then a small verified shortlist

If the current node is WebSocket, `_find_replacement()` first asks the edge selector for a fresh
entrance for **the same node**. The current primary `chatgpt-remote`, muxed `chatgpt-cf` and
regular work-sync outbounds are kept. Only if that candidate does not pass does the watchdog
consider other nodes.

At most two backups are prepared per batch. Each is launched in isolation on a temporary loopback
port and must pass two health rounds. The live core is not stopped for these trials. Immediately
before a swap, the current line is probed again: if it recovered, nothing changes. Candidate
configurations, settings, pins and process identity are checked for concurrent edits before commit.
A failed stop/start during commit triggers restoration of the previous files and a fresh start.

Health is deliberately more than a ping to three generic sites. Besides `gstatic.com`,
`cp.cloudflare.com` and `api.openai.com`, a response from the Codex Work backend can keep the
current route marked usable. That endpoint is added when the local listening port is not the
regular inbound, or after at least two consecutive rounds have already failed, so it is a fallback
signal rather than a replacement for the ordinary checks.

### 3. Upload timing ranks already-qualified backups

When two or more backups pass health checks, each one is asked to send **one** 64 KiB block of
zeros to `speed.cloudflare.com` through its own temporary probe port. The measured upload time is
recorded as a score and influences which qualified backup is chosen. The probe does not use user
files, credentials or chat content, and it does not run on the live route during healthy periodic
operation.

Treat the score as a coarse discriminator for an upstream path, not a download speed test, not a
model-latency predictor and not a guaranteed throughput improvement. The synthetic request and its
destination are visible to the upstream in the same way as any other HTTPS upload.

### 4. After a switch, report work traffic separately

A successful automatic switch records `route_check: "isolated-v2"` and a `work_health` object in
`/api/status`. For roughly 90 seconds the panel:

- periodically probes the public Work backend through Xary's local HTTP inbound and records whether
  it answers;
- follows only newly appended bytes of the day's local Codex desktop log files under
  `~/Library/Logs/com.openai.codex/`, counting event classes rather than storing raw lines:
  transport connection/disconnection, history responses, request timeouts and heartbeat timeouts.

Public endpoint reachability and a real synchronized conversation are **different signals**. The
audit does not request message content, preload a conversation, mark anything as read, reset the
app or choose a Wi-Fi network. A zero history-response count may simply mean no session was opened
during those 90 seconds. The counts are diagnostics, not a success guarantee.

### Rollback

Upstream v14 keeps the previous panel and its tests alongside the application:

- `mac/system/rollback/v13/server.py` and `route-test.py` replace the panel and its test file in a
  separate extracted working copy; rebuild as documented in `mac/README.md`. This restores the
  v13 selection code without deleting the current runtime.
- `mac/system/rollback/v12/server.py` goes one step further back to the v12 panel. Older rollback
  generators remain under `system/rollback/`.

Rollback copies are reference snapshots, not files the running app silently loads.

### What was checked here

`python3 -IB source/route-test.py` runs entirely on temporary copies and mocks. It exercises slow
probe rejection, sleep reset, all-failed rounds, cooldown, recovered-current retention, commit
rollback and promotion, manual pin/direct-mode suppression, reset-window thresholds, same-node
WebSocket re-entry, upload-assisted backup ranking, Work-alive retention and event filtering. It
passed on the maintainer's macOS snapshot and against this repository's copy with a small Windows
compatibility guard around `os.fchmod`. These tests prove the state-machine logic, not live
network behavior. No live tunnel or real ChatGPT account was exercised while preparing this
repository.

If a stale or custom-built app is in use, replace it with a rebuild from the release template and
your own node credentials; the sanitized downloads are for review and cannot connect as shipped.

## Windows: a reachable path can still be a slow one

The Windows watchdog, `win/scripts/auto-switch.ps1`, keeps its ordinary health round: about every
60 seconds it asks whether ChatGPT and the Work backend answer through the current route. A
2.2.0 addition covers a different failure: the probes succeed, but an upload or download takes
far too long. The first manual check is available even without waiting for the watchdog.

- **A small, fixed sample.** About every 30 minutes on a reachable route, the watchdog sends
  285,696 zero bytes (279 KiB) to `speed.cloudflare.com/__up` and fetches 524,288 bytes (512 KiB)
  from `/__down`, both through Xary. Upload at 8 seconds or longer is recorded as slow. A slow
  download also needs ChatGPT's home page to take 9 seconds or longer, so a slow speed-test
  endpoint alone is not enough to act. At the normal cadence the upstream estimate is roughly
  37 MiB per day across both directions.
- **Two slow rounds in the same direction.** One bad sample does not move the route. A healthy
  round or a change of slow direction resets the counter; only the second consecutive slow round
  starts evaluation. A manual pin remains authoritative, and a 300-second cooldown limits churn.
- **Isolated trials, then acceptance.** Candidates are considered in the order another Cloudflare
  entrance, REALITY/TCP on 2053, then REALITY/TCP on 443. Each is tried on a temporary loopback
  port for two rounds and must stay well below the observed slowdown: the target is under
  6 seconds and at least about 30% below the measured delay (`min(6 s, 0.70 × delay)`). The live
  route keeps serving during trials. Before commit the watchdog checks that the route, pin,
  configuration and process ownership have not changed; after switching it checks ordinary
  access, both transfer directions and the exit address. A failed acceptance restores the
  previous route.
- **Manual measurement never switches.** `双向传输检查.cmd` runs the same synthetic upload and
  download against the current route and prints both times. `上传检查.cmd` is a compatibility
  alias for the same bidirectional check despite its shorter name. Neither command evaluates
  candidates or changes the active node.

Only fixed synthetic payloads are used: no local files, chat text, cookies or credentials are
uploaded, and only timings are stored. The Windows setup plan is
`%APPDATA%\dsh-proxy\xary-unified-31b.json`; the watchdog's route state is
`%APPDATA%\dsh-proxy\auto-route-31b.json`. An existing managed 2.0/2.1 deployment can upgrade in
place. See [`win-unified-setup.md`](win-unified-setup.md) for the installer and
[`windows-duplex-2026-12-31-b.zh-CN.md`](windows-duplex-2026-12-31-b.zh-CN.md) for the upstream
field record behind this snapshot.

These thresholds are heuristics about a moment and a path. They do not promise model speed,
repair application-level media failures, or replace TLS validation. The public repository checks
the Windows scripts statically (PowerShell parsing, manifest hashes and packaging); a live
watchdog trial needs a private full build and was not rerun here.
