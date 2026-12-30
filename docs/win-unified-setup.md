# Windows unified setup (Xary 2.0.0+, extended in 2.1.0)

Xary's Windows bundle is portable: PowerShell 5.1, bundled `xray.exe` and Windows' own `curl.exe`
and CIM. Version 2.0.0 puts ordinary installation, read-only checks and rollback behind one
PowerShell entry and double-click files. Xary 2.1.0 adds the Cloudflare edge selector and a fifth
root launcher for refreshing the backup path; the plan model is unchanged. No MSI,
always-running Windows service, TUN driver or .NET installation is required.

## Public sanitized bundle

The GitHub Release is a **review/template bundle**. `deploy.json` marks it `installable: false`,
and `xary-setup.ps1` pins the digest of the original manifest bytes and of its trusted helpers.
Read-only checks may validate the shipped engine and configs; an install attempt deliberately
refuses to modify the machine. Editing only a node credential in a sanitized copy is not enough:
a full self-use package is rebuilt by its maintainer with private inputs and freshly generated
pins. Never upload or share that full package.

The repository is organized by component (`win/scripts`, `win/presets`, `win/launchers`,
`win/rules`, `win/policies`). The Release zip keeps five launchers at the archive root and places
the runtime flat under `win\`, which is the layout those launchers expect. Extract the whole zip
into a fixed folder; do not copy one `.cmd` alone or flatten `win\` into the root. The 2.0.0
archive was flat and is not the 2.1.0 layout.

The public zip is curated from the sanitized tree: it omits the optional v2rayN GUI, GUI logs/config state, the stale duplicate `app/` runtime and `auto-pin.json`. It retains the raw pinned `win\v2rayN\bin\xray\xray.exe`, `win\geoip.dat` / `win\geosite.dat`, rules and every payload referenced by `deploy.json`, so hashes describe the same bytes as the full build.

## Five entry points

| Entry | Behavior |
|---|---|
| `部署前检查.cmd` | Read-only preflight: manifest/raw hashes, `xray run -test`, running roles, selected ports and managed hosts mappings |
| `一键部署.cmd` | Validate, save a deployment plan, stage files and start roles, verify listeners/connectivity, add marked hosts lines and enable the system proxy |
| `连接检查.cmd` | Read-only status after preflight: system proxy, exit IP and Cloudflare colo, node response codes and warnings |
| `刷新CF入口.cmd` | Ask the watchdog to re-test Cloudflare candidates and refresh the verified backup runtime; never switches a healthy primary |
| `一键还原.cmd` | Reverse only what this deployment recorded as its own; move removed payloads to a backup instead of hard-deleting them |

For the first deployment of a private full build: sign out of other proxy front ends, run preflight,
then install and accept the UAC prompt for the elevated hosts helper. Do not force-overwrite a
file, pin, mapping or running role you do not recognize. `xary-setup.ps1` supports explicit
Install / Check / Status / Undo modes; wrappers and the older voice/sync entry points delegate to
it rather than maintaining separate install state.

## One plan, several roles

The setup validates seven configurations: the three primary route candidates, the verified
Cloudflare runtime copy and three loopback relay configurations. It then manages one user-mode
Xary watchdog plus the routes and relays it needs. Nine loopback listeners are accounted for: the local HTTP inbound on `127.0.0.1:10809`
(or the equivalent probe port), four voice/PKI/Codex endpoints on `127.79.17.1/2/3/4`, and the two
Codex endpoints on `127.79.17.5/6`. The real port is checked against the selected preset; the
unit test is process ownership of each expected listener, not merely "something answers".

| Role | Config / entry | Purpose |
|---|---|---|
| primary route | `client-tcp443.json` / `client-tcp.json` / `client-cf.json` | selected Xary core route; the WS preset can be regenerated from a measured edge |
| Cloudflare edge | `cf-edge.ps1` · `cf-edge.json` · `cf-seeds.json` · `cf-runtime\client-cf.json` | test handshake and real route, cache verified backup copy (`cf-edge.md`) |
| system proxy | local HTTP inbound | `127.0.0.1` proxy with loopback/LAN/node/special-domain bypasses; restores previous Internet Settings on undo |
| voice / PKI | `skydive-relay.json` | loopback TCP relay for voice network and certificate-status lookups |
| durable Codex backend | `durable-relay.json` | older background relay under `%LOCALAPPDATA%\CodexDurableRelay` when its mapping already exists |
| executor Codex backend | `codex-executor-relay.json` | loopback relay for the Codex executor backend |
| watchdog | `auto-switch.ps1` | single-instance supervision, ChatGPT-first failover and relay health |
| startup | `Xary守护.lnk` | startup-folder shortcut only for the verified watchdog |

All relays are plain TCP forwarders through Xary's local inbound. They perform **no TLS
interception, certificate substitution or app-data reset**. `hosts` is a system-wide mapping:
while a marked entry exists, other programs resolving that name through Windows may also depend
on the matching relay.

## What changes on the machine

Before making changes the setup saves a plan in `%APPDATA%\dsh-proxy\xary-unified-30c.json`:
payload digests, recognized previous startup units, whether the proxy was enabled and its prior
bypass values. It refuses unknown custom files or roles instead of overwriting them. Already
trusted older watchdog copies may be archived as a recognized upgrade path.

- **Proxy:** writes only the owner's WinINet settings and refreshes them; undo restores captured
  values rather than blindly turning everything off.
- **Hosts:** `xary-hosts.ps1` runs elevated and edits only exact, uniquely marked blocks. It
  records which groups were added, creates a dated `hosts.bak-…` backup, rechecks the digest and
  restores on write failure. Conflicts, duplicates, partial or hand-edited managed lines are
  refused. Six public names are involved: `chatgpt.com`, `ab.chatgpt.com`, `c.pki.goog`,
  `i.pki.goog`, `codex-cloud-backend.chatgpt.com`, `codex-cloud-environments.chatgpt.com`.
- **Loopback relays:** started only for a service whose exact mapping is present, port free and
  configuration hash matches its pin. Editing a config makes it ineligible for automatic launch.
  Shipped relays target the local Xary inbound; no relay config contains a remote endpoint or
  secret.
- **Files and startup:** payload is copied into the user profile; undo moves managed files to a
  dated backup and removes only the recorded startup shortcut. Unrelated startup entries and
  custom files are preserved and reported.
- **Failure:** errors from validation, authorization denial, port conflicts, config tests or
  readiness checks stop the plan. A first-install failure restores the saved original state;
  undo never stops a process it did not start or cannot attribute.

## Evidence and limits

Upstream's full-package field reports say the Windows PowerShell 5.1 checks identified a working
exit through Los Angeles (`LAX`, US) with ChatGPT HTTP 200, and that isolated tests covered
preflight/status, upgrade and redeployment, preserved pins, rollback, denied UAC, unknown-watchdog
refusal, mapping conflicts, and the 2.1.0 edge refresh scenarios. They also report four kernel
roles and nine listeners. These are maintainer reports for the private full build; this repository
did not rerun live UAC, real Wi-Fi roaming or reboot on a Windows machine. The sanitized bundle's
refusal to deploy is intentional and is not evidence of a working end-to-end tunnel.

See [`cf-edge.md`](cf-edge.md) for the 2.1.0 edge selector, cache contract, network-change trigger
and the boundary between upstream field observations and static checks.

This setup is not a guarantee of model generation speed, voice quality, remote-session media, or
reachability of an unhealthy server. It does not bypass TLS validation or reset application data.
It does not replace the historical voice/Codex protocol documents:
[`win-voice-network.md`](win-voice-network.md), [`codex-relay.md`](codex-relay.md). For the raw
upstream Chinese field records, see [`windows-cf-2026-12-30-c.zh-CN.md`](windows-cf-2026-12-30-c.zh-CN.md);
repository substitutions are listed in [`desensitization.md`](desensitization.md).
