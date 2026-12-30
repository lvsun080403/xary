# Codex relay on Windows (1.9.0)

The ChatGPT/Codex desktop client talks to more than `chatgpt.com`. On Windows a session can sit
at "reconnecting" or fail to reopen a cloud task while ordinary browsing through Xary is fine:
the client is waiting on two additional backend names that were never part of the SDK proxy
variables or the voice relay.

| Loopback endpoint | Name the client resolves | Shipped config | Role |
|---|---|---|---|
| `127.79.17.5:443` | `codex-cloud-backend.chatgpt.com` | `win/presets/durable-relay.json` | reference copy of an earlier background relay; **not installed** by `sync-setup.ps1` |
| `127.79.17.6:443` | `codex-cloud-environments.chatgpt.com` | `win/presets/codex-executor-relay.json` | executor relay added in 1.9.0; managed by `sync-setup.ps1` |

Both are Xray `dokodemo-door` listeners on loopback. They turn the accepted TCP stream around
through the local **HTTP** inbound on `127.0.0.1:10810` and let the existing routing table
choose the outbound. The repository presets listen on SOCKS `10809` and HTTP `10810`; the
upstream build pointed these relays at `10809`, and the packaged configs here were normalised
to `10810` to match `presets/client-*.json`.

There is **no TLS interception, no certificate replacement, no database reset, no device
re-registration and no change to the core routing table**. The desktop app still verifies the
public certificates itself. These relays only change how a TCP connection reaches the tunnel.

## What ships in 1.9.0

| File | Purpose |
|---|---|
| `win/scripts/auto-switch.ps1` | `-Watch` now calls `Start-CodexRelays` before `Start-SkydiveRelay` and the health `Tick`. The single-instance mutex is unchanged. |
| `win/presets/codex-executor-relay.json` | Executor relay, `127.79.17.6:443` → local HTTP `10810`. SHA-256 `153B6031…6A645692C43`. |
| `win/presets/durable-relay.json` | Reference config for the older backend relay, `127.79.17.5:443`. SHA-256 `1D0CDBEF…2EEE689B0`. |
| `win/scripts/sync-hosts.ps1` | Elevated hosts helper: backs up the file, then adds or removes only the block carrying marker `Xary-Codex-Executor-20261230`. |
| `win/scripts/sync-setup.ps1` | Portable installer / `-Undo` / `-TestOnly` for the executor relay. |
| `win/scripts/启用同步转发.cmd`, `还原同步转发.cmd` | Double-click wrappers for install and undo. Keep them beside `sync-setup.ps1`. |
| `mac/Mac-Codex-check.sh` | Optional **read-only** macOS diagnostic: counts recent client-log events and times direct versus Xary HTTPS probes. It changes no network setting. |

## How the watchdog decides to start a relay

`auto-switch.ps1 -Watch` wakes about once a minute. For each entry in `$CodexRelays` it starts
the bundled `app\xray.exe` with that relay's config only when **all three** conditions hold:

1. the hosts file contains the exact mapping `127.79.17.x <backend name>` (an exact name, not a
   wildcard; comments and trailing whitespace are tolerated);
2. nothing is already listening on `127.79.17.x:443`;
3. `durable-relay.json` / `codex-executor-relay.json` beside the script is byte-identical to the
   shipped file — its SHA-256 matches the pin in `$CodexRelays`.

The config is looked up beside the running script (`$PSScriptRoot`) or in the package root
(`$Root`), so both the nested `scripts\` copy and the flat package root work. An edited config
is never auto-launched; run it by hand or update the pin deliberately. A relay that is already
listening is left alone. The watchdog only starts processes; removing the mapping stops future
auto-starts, but an already running executor relay stays up until `sync-setup.ps1 -Undo`, the
relay process exits, or the core is restarted. The older `127.79.17.5` entry is inspected too,
but `sync-setup.ps1` never creates or removes that mapping and never stops that relay: it keeps
running until it exits or the core is restarted.

## Enable, verify, roll back

Start Xary first (`1-连接.bat`) and keep the 1.9.0 watchdog running (`5-自动切换.bat` or
`auto-switch.ps1 -Watch`). If a watchdog from an older release is still running in memory,
restart it once so it loads the new supervision code. Then, from an extracted release:

```powershell
.\scripts\sync-setup.ps1 -TestOnly   # pure hosts-text checks; touches nothing
.\scripts\sync-setup.ps1             # or double-click 启用同步转发.cmd
.\scripts\sync-setup.ps1 -Undo       # or double-click 还原同步转发.cmd
```

`-TestOnly` dot-sources only the pure `Update-HostsText` function from `sync-hosts.ps1` and
checks round-trip, duplicate-name, loopback-conflict and edited-entry handling.

Enable runs these steps in order:

1. Verify `app\xray.exe` and the executor config exist and the config matches the pinned hash;
   run `xray.exe run -test -c codex-executor-relay.json` (expected: `Configuration OK.`).
2. If the executor relay is not already running, start it hidden and confirm it stays alive.
3. Probe `https://codex-cloud-environments.chatgpt.com/` with `curl --resolve` pinned to
   `127.79.17.6`, bypassing any system proxy. HTTP status `2xx–4xx` with `remote_ip` equal to
   the loopback address proves the TLS path through the relay works; the root normally answers
   `404`, which is enough here.
4. If the marked line is absent, re-launch the hosts helper elevated. It writes one line:

   ```
   127.79.17.6 codex-cloud-environments.chatgpt.com # Xary-Codex-Executor-20261230
   ```

   The helper backs up `hosts` first (`hosts.bak-YYYY-MM-DD[-n]`) and refuses duplicates or a
   hand-edited managed line. If installation fails before the mapping exists, a relay started
   by this run is stopped again.
5. Repeat the HTTPS probe without `--resolve`, so the name now goes through normal resolution
   and the new mapping.

`-Undo` removes only the marked line (through the same backed-up hosts helper) and then stops
the executor relay. It does not stop Xary, change the proxy, touch the voice mapping or its
skydive relay, stop the older backend relay, delete hosts backups, or reset any app data. Run
`-Undo` before stopping Xary. The hosts entry is machine-wide: while it exists, any process on
that Windows machine resolving the executor name depends on Xary too. A currently open app
may keep an existing connection; the installer does not restart it.

Unlike the maintainer's full installation, the repository version of `auto-switch.ps1` is
already the current watchdog. `sync-setup.ps1` therefore neither replaces that script nor
restores a previous backup; undo stops only the new executor relay it manages.

## macOS: read-only diagnostic

```bash
bash Mac-Codex-check.sh        # from the mac/ directory, or drag the file after "bash "
```

The script refuses to run off Darwin, then prints only aggregates:

- process counts for ChatGPT/Codex and the enabled system-proxy summary from `scutil --proxy`;
- counts and latest UTC timestamps for seven failure signatures over the last ~20 minutes
  (`remote environment is offline`, stream unknown, sequence gap/replay timeout, opening
  handshake timeout, thread load/resume failures, durable host errors, executor rendezvous
  unavailable) plus `remote-control … next=connected`;
- HTTPS timings (`TCP`, `TLS`, first byte, total, status) to `chatgpt.com` and both backend
  names, directly and — if `127.0.0.1:10810` is listening — through Xary's HTTP proxy.

It never prints raw log lines, chat text, host IDs or proxy credentials. Event counts are not
proof of connectivity: the same failure can be logged repeatedly, and zero new events only
means exactly that. `401/403/404` proves an HTTPS response, not a logged-in session or a
hydrated conversation. This script received a Bash syntax check only; it has not been run on
macOS by the maintainer. It is a measuring tool, not a fix.

## What was measured, and what is not claimed

The figures below come from the maintainer's 2026-12-30 update notes for the full Windows
installation. They are observations on one account and one network, not a controlled trial.

| Check | Result |
|---|---|
| `xray.exe run -test -c codex-executor-relay.json` | passed |
| Hosts helper round-trip / duplicate / conflict; six simulated setup checks in the full package | passed |
| Relay listeners and established connections (`Get-NetTCPConnection`) | original proxy, both relays, two backend connections and one executor connection present; system proxy on, bypass list intact, watchdog single-instance |
| Local proxy probes | `chatgpt.com` 200; `api.ipify.org` matched the original exit; Cloudflare trace `LAX, US`; executor root returned 404 (reachability only) |
| ~00:14 local time | two backend instances re-established |
| 00:19:25 local time | executor connected on attempt 845 |
| until 00:25 | no new retries of either failure class observed |
| Windows as controlled host | three writes appeared, but as a client it still logged `Remote environment is offline` |
| Mac feedback | title visible, body still very slow or blank; **two-way acceptance did not pass** |
| Destructive disconnect / full machine rollback on live restored sessions | not tested |

So 1.9.0 is a **reachability repair for the Windows client**, not a guarantee that remote
sessions, models or voice become instant. Identity and online state of the target device,
account/workspace, remote-connection switch and the final time-to-body on the same old
conversation all still matter. The Mac script helps line up its `latest_utc` events with the
Windows host log. Neither the application binaries nor the server changed in this release.

## Desensitization

Only loopback addresses (`127.79.17.5/.6`), local ports and public service hostnames were
added. No credential, token, private hostname or machine path enters the shipped scripts.
The repository configs differ from the upstream package in outbound port and formatting, so
their pinned hashes differ from the upstream ones. The raw Chinese field record is kept at
[`codex-sync-2026-12-30.zh-CN.md`](codex-sync-2026-12-30.zh-CN.md); the sanitized release is
for reading and self-hosting with your own config, never for installation on a production
machine as-is.
