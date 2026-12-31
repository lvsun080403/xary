# Windows unified setup (Xary 2.0.0+, extended through 2.2.0)

Xary's Windows bundle is portable: PowerShell 5.1, bundled `xray.exe` and Windows' own `curl.exe`
and CIM. Version 2.0.0 put ordinary installation, read-only checks and rollback behind one
PowerShell entry and double-click files. 2.1.0 added adaptive Cloudflare edge selection and a
refresh launcher. **2.2.0 makes the same watchdog transfer-aware**: once a healthy connection
starts moving data slowly in one direction, it may measure qualified backups and switch, with
post-switch verification and rollback. There is still no MSI, always-running Windows service, TUN
driver or .NET installation.

For the macOS recovery logic and the meaning of the measurements, see the companion
[`connection-recovery.md`](connection-recovery.md).

## Public sanitized bundle

The GitHub Release is a **review/template bundle**. `deploy.json` marks it `installable: false`,
and `xary-setup.ps1` pins the digest of the original manifest bytes and of its trusted helpers.
Read-only checks may validate the shipped engine and configs; an install attempt deliberately
refuses to modify the machine. Editing only a node credential in a sanitized copy is not enough:
a full self-use package is rebuilt by its maintainer with private inputs and freshly generated
pins. Never upload or share that full package.

The repository is organized by component (`win/scripts`, `win/presets`, `win/launchers`,
`win/rules`, `win/policies`). The Release zip keeps seven launchers at the archive root and places
the runtime flat under `win\`, which is the layout those launchers expect. Extract the whole zip
into a fixed folder; do not copy one `.cmd` alone or flatten `win\` into the root. Older flat
archives are not the 2.2.0 layout.

The public zip is curated from the sanitized tree: it omits the optional v2rayN GUI, GUI logs/config state, the stale duplicate `app/` runtime, `auto-pin.json` and local runtime artifacts. It retains the raw pinned `win\v2rayN\bin\xray\xray.exe`, `win\geoip.dat` / `win\geosite.dat`, rules and every payload referenced by `deploy.json`, so hashes describe the same bytes as the full build.

## Seven root entry points

| Entry | Behavior |
|---|---|
| `部署前检查.cmd` | Read-only preflight: manifest/raw hashes, `xray run -test`, running roles, selected ports and managed hosts mappings |
| `一键部署.cmd` | Validate, save a deployment plan, stage files and start roles, verify listeners, add marked hosts lines and enable the system proxy |
| `连接检查.cmd` | Read-only status: system proxy, exit IP and Cloudflare colo, node response codes and warnings |
| `刷新CF入口.cmd` | Ask the watchdog to re-test Cloudflare candidates and refresh the verified backup runtime; never switches a healthy primary |
| `双向传输检查.cmd` | Run the synthetic upload+download measurement once on the current route; reports both timings and **does not switch** |
| `上传检查.cmd` | Compatibility alias for the same two-direction measurement |
| `一键还原.cmd` | Reverse only what this deployment recorded as its own; move removed payloads to a backup instead of hard-deleting them |

For the first deployment of a private full build: sign out of other proxy front ends, run preflight,
then install and accept the UAC prompt for the elevated hosts helper. Do not force-overwrite a
file, pin, mapping or running role you do not recognize. `xary-setup.ps1` supports explicit
Install / Check / Status / Undo / Refresh / Upload modes; legacy voice/sync wrappers delegate to
it rather than keeping separate install state.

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
| watchdog | `auto-switch.ps1` | single-instance supervision, ChatGPT-first failover, transfer checks and relay health |
| startup | `Xary守护.lnk` | startup-folder shortcut only for the verified watchdog |

All relays are plain TCP forwarders through Xary's local inbound. They perform **no TLS
interception, certificate substitution or app-data reset**. `hosts` is a system-wide mapping:
while a marked entry exists, other programs resolving that name through Windows may also depend
on the matching relay.

## What changes on the machine

Before making changes the setup saves a plan in `%APPDATA%\dsh-proxy\xary-unified-31b.json`:
payload digests, recognized previous startup units, whether the proxy was enabled and its prior
bypass values. It refuses unknown custom files or roles instead of overwriting them. Already
trusted older watchdog copies may be archived as a recognized upgrade path. 2.2.0 keeps the
previous plan format but uses a new version tag and route-state filename; upgrading reloads only
the old watchdog it can identify and reuses already healthy routes/relays.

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

## What 2.2.0 adds to the running watchdog

The watchdog still acts as a supervisor for the loopback relays. Its failover policy now makes a
distinction between "reachable" and "moving traffic acceptably".

### Reachability is still the first gate

Each round asks the applicable targets through Xary's local HTTP inbound: ChatGPT
`robots.txt`, the Work backend, and — when Work is silent — the cloud-environment endpoint. HTTP
reachability codes (`200`, `204`, `401`, `403`, `404`, `405`, `429`) count as an answer for this
check; timeout/cannot-connect do not. An answer taking at least 8 s (`-FailTT`) is treated as
silent. Pin mode stops automatic changes; there is no switch merely because a single round is slow.
If the proxy process is gone, the watchdog restarts the last good route (CF is the initial
preference) or the other protocol family as a fallback.

When ordinary reachability is lost for the needed consecutive rounds, the existing alternate
evaluation runs. **For a failed CF candidate, `cf-edge.ps1`'s adaptive edge selection participates
in the test.** Each trial runs the alternative in isolation on a temporary loopback port with its
own input config, then checks reachability, a real small download, synthetic upload, and exit-IP
attribution before promotion. The live route stays in place while trials run. Immediately before
commit the candidate snapshot is rechecked for concurrent file/config/pin/process changes. A switch
that does not pass formal verification restores the previous route when safe.

### Transfer-aware failover during a reachable-but-slow state

On a healthy route, about every 30 minutes (`1800 s`) the watchdog performs a synthetic
**bidirectional** check through the local inbound on `127.0.0.1:10809`:

| Direction | Probe | "Slow" observation |
|---|---|---|
| upload | POST 285,696 zero bytes (279 KiB) to `speed.cloudflare.com/__up` | takes ≥ 8 s |
| download | GET 524,288 bytes (512 KiB) from `speed.cloudflare.com/__down` | takes ≥ 8 s **and** `https://chatgpt.com/` takes ≥ 9 s |

Only a fixed synthetic payload is used. No chat text, local file, cookie or credential is sent,
and no response content is stored. If upload is slow the direction is `up`; otherwise a qualifying
slow download sets `down`. When the direction changes or both directions are healthy the slow
counter resets. A single slow sample is only recorded. **The same direction must be slow for two
consecutive checks before any backup evaluation starts.**

The check cadence can also be brought forward after a network change, a gap in watchdog rounds,
a route change, or when a slow route is already under observation. At the normal cadence the
upstream field note estimates roughly 37 MiB/day for both directions combined. This is diagnostic
traffic sent through the user's own proxy, not a speed promise.

### How a slow-direction backup qualifies

The cooldown is 300 s. Candidates are tried in this order: another Cloudflare entrance, then
`REALITY/TCP 2053`, then `REALITY/TCP 443`. For transfer-triggered evaluation the limit for the
slow direction is `min(6.0 s, 0.70 × the observed delay)`. The candidate must:

1. pass a two-round isolated health trial on a temporary port in which homepage HTML, download and
   upload are measured and exit IP must match the configured node address;
2. be still fresh and unchanged when the watchdog is ready to commit;
3. on a second measurement of the slow direction, still be at least 8 s slow itself but about 30%
   better than the limit (`again * 0.70 < limit`; for the download path it also rechecks that the
   homepage is still ≥ 9 s). A merely different but equally slow path is not promoted.

After promotion the watchdog verifies the real route again with `Test-PrimaryRoute` and
`Verify-Throughput`. If that fails and the user has not pinned another route or changed the
selection, it restores the previous configuration and restarts it. The CF trial uses the existing
cache contract: only a fully verified edge is published, and a rejected publish restores prior
cache files. `auto-route-31b.json` holds only the watchdog's own counters/timestamps and never
contains message contents or credentials.

### Manual measurements and interpretation

`双向传输检查.cmd` (and `上传检查.cmd`) invoke `auto-switch.ps1 -UploadCheck`. They print
`up279KiB=<seconds> down512KiB=<seconds>` and return; they do not change the route, pin, hosts or
state. A timeout with a partial download is reported as invalid rather than a speed. A slow
synthetic transfer is evidence about that moment and path, not proof that every interactive page
is slow or that model output will be faster after a switch.

## Evidence and limits

Upstream's full-package notes for this build report that the isolated logic suite passed 30
scenarios including stop/recovery, slow-state counters, same-direction gating, pin preservation,
cooldown, verified switching and rollback. Their field note also says a PowerShell 5.1 read-only
check found the seven configs, nine listeners, six mapped names and an exit through Los Angeles
(`LAX`, US) with the expected page codes; and that manual synthetic checks reported upload around
2.70 s and download around 2.77 s. These are **upstream maintainer claims for the private full
build**, not measurements reproduced by this repository while publishing the docs.

Changes here were checked statically: PowerShell 5.1 AST parse of the shipped scripts, JSON shape
and raw byte pins, and repository packaging. The sanitized bundle's refusal to deploy is
intentional and is not evidence of a working end-to-end tunnel. A real upgrade still requires the
private full package. Live UAC, reboot, Wi-Fi roaming, actual voice rooms and model-visible reply
latency were not verified here. In particular, a responsive public endpoint or a successful
synthetic transfer does not guarantee that an existing remote session has recovered its media or
that every direction of a third-party app is fixed. See `docs/win-unified-setup` history in
`CHANGELOG.md` and the raw upstream record for this build.

See [`cf-edge.md`](cf-edge.md) for the 2.1.0 edge selector, cache contract, network-change trigger
and the boundary between upstream field observations and static checks. The raw upstream record
for this 2.2.0 Windows update is [`windows-duplex-2026-12-31-b.zh-CN.md`](windows-duplex-2026-12-31-b.zh-CN.md);
substitutions are listed in [`desensitization.md`](desensitization.md). Earlier upstream reports
remain under [`windows-cf-2026-12-30-c.zh-CN.md`](windows-cf-2026-12-30-c.zh-CN.md),
[`win-voice-network.md`](win-voice-network.md) and [`codex-relay.md`](codex-relay.md).

This setup is not a guarantee of model generation speed, voice quality, remote-session media,
or reachability of an unhealthy server. It does not bypass TLS validation or reset application
data.
