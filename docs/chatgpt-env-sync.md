# macOS: sync the user session proxy environment (XaryProxySync)

Some desktop apps do not read the macOS system proxy settings at all. The original ChatGPT desktop
app is one of them: its process keeps its own connection state and opens model WebSockets from a
network stack that only looks at **environment variables**. On 2026-12-19 its own logs showed
direct-connection timeouts, model-output retries and a fallback to plain HTTP even though Xary's
system proxy and rules were working for browsers.

`XaryProxySync` is a small user-level LaunchAgent that closes that gap. It watches Xary's real
state (system proxy on and the bundled `xray` process owning `127.0.0.1:10810`), and then writes
the proxy variables into the **GUI login session** with `launchctl setenv`. Apps started afterwards
— from the Dock, Finder or the original ChatGPT icon — inherit them. When Xary's system proxy goes
off, it unsets exactly the variables it set.

It does not change the system proxy, routing rules, DNS, node order or any installed app.

## Variables

| Name | Value |
|---|---|
| `HTTP_PROXY` | `http://127.0.0.1:10810` |
| `HTTPS_PROXY` | `http://127.0.0.1:10810` |
| `NO_PROXY` | `localhost,127.0.0.1,::1,[::1],.local,169.254.0.0/16,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16` |
| `NODE_USE_ENV_PROXY` | `1` (Node 24+ honours proxy env for `fetch`; ChatGPT's desktop shell is Node-based) |

The variable set is the one the 2026-12-19 measurement used; see `docs/session-log.zh-CN.md`.

## Installation

From an extracted Release folder (Apple silicon, macOS 13+):

```bash
# Xary must already be in ~/Applications and running
bash system/install-sync.sh
# wait a few seconds, then
system/check-gpt.command
```

`install-sync.sh`:

1. If the same binary is already installed **and** the plist exists, keeps both and skips the copy.
   If anything different or half-installed is there, it stops without touching it (roll back first).
2. Runs `XaryProxySync --selftest` — checks the four-field proxy-state matcher (`HTTPEnable`,
   `HTTPSEnable`, port 10810, host `127.0.0.1`) against positive and negative dictionaries.
3. Installs the binary to `~/Library/Application Support/XaryProxySync/XaryProxySync` (mode 700),
   copies the LaunchAgent to `~/Library/LaunchAgents/local.xary.proxy-sync.plist`, rewrites the
   binary path to the current home directory, lints the plist, and bootstraps it into `gui/$UID`.
   The agent is `RunAtLoad`, `KeepAlive`, `ThrottleInterval 20`, `ProcessType Background`.
4. Waits for the status file and runs `XaryProxySync --check` (prints the four variables as
   `OK` / `absent or different` plus the Xray pid and listener state).

## What "active" means

Every ~4 s the watcher evaluates `activePID()`:

1. `SCDynamicStoreCopyProxies` reports **both** HTTP and HTTPS enabled, host `127.0.0.1`, port
   `10810`.
2. `runtime/xray.pid` names a live process (pid > 1) whose executable path, via `proc_pidpath`,
   **equals** `~/Applications/XaryNative.app/Contents/Resources/runtime/xray`.
3. `lsof -nP -iTCP:10810 -sTCP:LISTEN -Fp` lists that pid and only that pid.

Every 60 s (and whenever the pid changes) the listener check is repeated, so a stale pid file or a
foreign process on 10810 cannot keep the variables switched on. The result is written to
`~/Library/Application Support/XaryProxySync/status` only when it changes:

| status | meaning |
|---|---|
| `active` | variables set by this service and present with the expected values |
| `inactive` | Xary state is off and no managed variables remain |
| `existing-<VAR>` | a variable (or lowercase `http_proxy` / `https_proxy` / `no_proxy` / `ALL_PROXY` / `all_proxy`) was already set by something else — **nothing is overwritten, nothing is set** |
| `set-failed-<VAR>` | `launchctl setenv` failed — what was set is undone |
| `unset-failed` | an unset failed; next round retries |
| `state-error` | could not write the ownership marker |

Ownership: the service writes a marker file `managed` before setting anything, and on deactivation
only unsets a variable whose current value **equals** the value the service set. A value the user
changed by hand is left alone. It never exits with a broken environment.

`--check` prints the same four variables plus `Xary: <pid> listener: true|false`.

## ChatGPT side: check, restart, verify

Session environment is inherited at process start. A ChatGPT window that was already open keeps
its old environment — **fully quit it with ⌘Q and open it again from the original icon** after the
variables are `OK`. Toggling Xary's system proxy later needs the same restart.

`system/check-gpt.command` is read-only and prints:

1. `XaryProxySync --check` (the four variables + Xray pid/listener).
2. Whether the running ChatGPT processes (`ps -axo pid=,comm=`, path ending
   `/Applications/ChatGPT.app/Contents/MacOS/ChatGPT`) carry `HTTPS_PROXY=…` and
   `NODE_USE_ENV_PROXY=1` in `ps eww`.
3. For the last up-to-10 minutes of that process's lifetime, counts from the local Codex logs:
   - `~/.codex/logs_2.sqlite` (opened read-only): model WebSocket connect attempts
     (`codex_api::endpoint::responses_websocket`), model-output retries
     (`codex_core::responses_retry` / `retrying response stream`), HTTP fallback
     (`codex_core::client` / `falling back to HTTP`);
   - `~/Library/Logs/com.openai.codex/*/*/*/codex-desktop-*.log`: cloud long-connection error
     transitions and `initialized=true` records.

The script says so itself: these counters include every task on the machine, and **zero retries in
an idle window proves nothing** — send a message in a new chat and check the wait time and the
counters again.

## Rollback / uninstall

```bash
system/rollback-sync.command      # or double-click it in Finder
```

It boots the LaunchAgent out, waits until launchd reports it gone, runs
`XaryProxySync --remove` (unsets only the variables it owns), moves the plist into the service
folder and renames the folder to `XaryProxySync.disabled-<timestamp>`. Xary's own system proxy and
rules are untouched. Apps that had inherited the variables keep their environment until quit and
reopened.

## What it does not do

- No network connections of its own; it only reads the proxy dictionary, a pid file, `lsof` output
  and sets/unsets session variables.
- No persistence beyond the user's own `~/Library/LaunchAgents` entry; no root, no daemon, no
  SIP changes, no modification of `/Applications/ChatGPT.app`.
- No macOS system-proxy management, no node switching, no DNS changes — that is Xary's job.
- Values that are already present in the login session are never overwritten.

## Source and build

- `mac/source/Sync.swift` — full source (~4.6 KB, Foundation + SystemConfiguration + Darwin).
  Switches: `--watch` (run the loop), `--check` (print state), `--remove` (release owned
  variables), `--selftest` (unit check of the proxy-state matcher).
- `mac/system/install-sync.sh`, `rollback-sync.command`, `check-gpt.command`,
  `local.xary.proxy-sync.plist` — user-level installer, rollback, diagnostics, LaunchAgent.
- Build: `mac/build-app.sh` compiles `main.swift` → `XaryNative.app` and `Sync.swift` →
  `XaryProxySync`, then runs `--selftest`. The binary is not committed; the Release asset carries a
  prebuilt arm64 copy under `system/XaryProxySync`.

## Measured once (2026-12-19)

After installing the service and relaunching the original ChatGPT app from its icon, the desktop
cloud connection initialised through the local proxy in about **1.68 s**, and during the first
~5 minutes of logs there were **zero** model-output retries, HTTP fallbacks and cloud-connection
errors. That is one short session on one network, not a guarantee — ordinary WebSockets from
other apps were still seen timing out on the direct path that day
(`docs/session-log.zh-CN.md`).
