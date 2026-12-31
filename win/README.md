# Xary for Windows — unified, portable, reversible

This folder is the Windows half of Xary. It runs the same Xray core as the macOS app, with one
watchdog that can move between a Cloudflare WebSocket route and two REALITY/TCP routes when the
current path stops answering **or stops moving traffic acceptably**.

Version 2.2.0 keeps the planned, reversible deployment from 2.0/2.1 and adds bidirectional
transfer checks to the watchdog. It is portable: PowerShell 5.1, the bundled `xray.exe`, Windows'
`curl.exe`, and CIM are enough. No MSI, Windows service, TUN adapter, Python, Git, .NET SDK or
PowerShell 7 is needed.

> **Read this first — the public download is a review template.** The sanitized Release zip sets
> `installable: false` and pins its own manifest bytes. It cannot route traffic and deliberately
> refuses to modify your system. To actually use Xary, build a private self-use package with your
> own node credentials and regenerate its pins as described in
> [`docs/desensitization.md`](../docs/desensitization.md); never publish that build. See
> [Public sanitized bundle](#public-sanitized-bundle).

## Quick start with a private full build

1. Extract the whole release zip to a fixed folder, for example `D:\Xary-2.2.0`. Keep the seven
   `.cmd` launchers beside `win\`; do not copy a launcher out on its own.
2. Sign out of other proxy front ends (v2rayN and similar) and make sure no old Xary watchdog is
   still holding the routes. An existing managed deployment can be upgraded in place by the same
   installer.
3. Double-click `部署前检查.cmd` — read-only environment, manifest, engine/config and port checks.
4. Double-click `一键部署.cmd`. Approve the UAC prompt for the narrowly scoped `hosts` helper.
5. When deployment finishes, use ChatGPT through the system proxy. Keep the Mac and Windows
   clients on the same account when testing cross-device work.
6. `连接检查.cmd` shows status and exit information at any time. `一键还原.cmd` reverses only what
   this version installed and preserves unrelated startup entries, proxy settings and hosts lines.

Command-line equivalents, from the extracted folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Check
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Install
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Status
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Refresh
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Upload
powershell -NoProfile -ExecutionPolicy Bypass -File .\win\xary-setup.ps1 -Mode Undo
```

## The seven root launchers

| Double-click | PowerShell mode | What it does |
|---|---|---|
| `部署前检查.cmd` | `Check` | validates hashes, tests the core configs, inspects existing roles/ports/mappings; changes nothing |
| `一键部署.cmd` | `Install` | saves a plan, stages files, starts the managed roles, verifies listeners, adds marked hosts entries and enables the system proxy |
| `连接检查.cmd` | `Status` | read-only proxy/node/exit-IP/HTTP reachability report and warnings |
| `刷新CF入口.cmd` | `Refresh` | asks the watchdog to re-test Cloudflare candidates and refresh its verified backup runtime; never moves a healthy primary |
| `双向传输检查.cmd` | `Upload` | one synthetic 279 KiB upload + 512 KiB download through the current route; prints both timings, never switches |
| `上传检查.cmd` | `Upload` | compatibility alias for the same bidirectional check |
| `一键还原.cmd` | `Undo` | restores the recorded pre-deployment state; only acts on a plan written by this version |

Older voice/sync `.cmd` and `.bat` names remain as forwarding aliases. They do not keep separate
install state. Manual hosts edits and copied single files are outside the managed plan.

## What gets installed

Everything lives under the current user except the narrowly scoped elevated hosts edit:

- `%APPDATA%\dsh-proxy\` — watchdog, client route configs, Xray engine, rules/geodata and state;
- `%LOCALAPPDATA%\CodexDurableRelay\` — the older durable backend relay when its mapping exists;
- a Startup-folder shortcut for the single verified watchdog;
- the current user's WinINet proxy (`127.0.0.1:10809`, with loopback/LAN/node bypasses);
- exact marked blocks in the Windows `hosts` file when voice/PKI/Codex mappings are requested.

One plan covers three route candidates, the verified Cloudflare runtime copy and three loopback
relay configurations: seven configs in all, four core roles and nine expected loopback listeners.
See [docs/win-unified-setup.md](../docs/win-unified-setup.md) for the role table, hosts names,
upgrade/rollback guarantees and evidence boundaries.

## 2.2.0: recovery when a reachable path moves data slowly

Ordinary health rounds still run about every 60 s and decide whether ChatGPT/the Work backend
answer. Answering a health probe is not enough to call the path healthy for actual work. 2.2.0
also runs, about every 30 minutes on a reachable route, a fixed synthetic transfer check:

- **upload:** 285,696 zero bytes (279 KiB) POSTed through the local proxy to
  `speed.cloudflare.com/__up`; ≥ 8 s is recorded as a slow upload;
- **download:** 524,288 bytes (512 KiB) fetched from `speed.cloudflare.com/__down`; ≥ 8 s counts as
  a slow download only when ChatGPT's homepage also takes ≥ 9 s;
- **two rounds in the same direction** are required before evaluating backups; a healthy check or a
  change of slow direction resets the counter;
- candidates are tried in the order **another Cloudflare entrance → REALITY/TCP 2053 →
  REALITY/TCP 443**. Each runs in isolation on a temporary loopback port for two rounds and must
  be materially better in the slow direction (target under 6 s and at least about 30% below the
  observed delay). The live route is not stopped for trials;
- before commit the watchdog checks that the route, settings, pin and process ownership have not
  changed; after switching it verifies ordinary access plus both transfer directions and restores
  the previous route if that acceptance fails;
- a manual pin disables automatic movement; a 300 s cooldown applies. The full route state is in
  `%APPDATA%\dsh-proxy\auto-route-31b.json`; the setup plan is `xary-unified-31b.json`;
- only fixed synthetic payloads are used. No local files, chat text, cookies or credentials are
  uploaded, and the measured content is not stored. At the normal cadence, upstream estimates
  about 37 MiB/day for both directions combined.

`双向传输检查.cmd` is the manual version: it measures the current route and reports both numbers
without switching anything. A slow fixed-size probe is a hint about that moment and path, not a
guarantee of model speed or a fix for every remote-session problem.

## What is in this folder

```text
Xary-2.2.0\
├─ 部署前检查.cmd  ·  一键部署.cmd  ·  连接检查.cmd  ·  刷新CF入口.cmd
├─ 双向传输检查.cmd  ·  上传检查.cmd  ·  一键还原.cmd
├─ README.md  ·  CHANGELOG.md  ·  VERSION
├─ win\
│  ├─ xary-setup.ps1        plan / check / status / undo / refresh / upload
│  ├─ xary-hosts.ps1        exact marked hosts blocks with backup and rollback
│  ├─ auto-switch.ps1       watchdog, failover, adaptive CF trials, transfer checks
│  ├─ cf-edge.ps1           Cloudflare edge candidates, TLS/WS validation, cache
│  ├─ start-proxy.ps1 · switch-proxy.ps1 · make-config.ps1
│  ├─ deploy.json           manifest of raw payload hashes + installable flag
│  ├─ client-tcp.json · client-tcp443.json · client-cf.json
│  ├─ skydive-relay.json · codex-executor-relay.json · durable-relay.json
│  ├─ rules\  policies\  v2rayN\  geoip.dat  geosite.dat
└─ docs\                    operator notes, sanitization notes and upstream field records
```

In the source repository, the same files are grouped by purpose: `win/scripts`, `win/presets`,
`win/launchers`, `win/rules`, `win/policies`. The Release archive keeps the ready-to-run flat
layout above. The optional v2rayN GUI, GUI logs/config state, `auto-pin.json` and other local
runtime files are not shipped.

## Public sanitized bundle

`win\deploy.json` ships with `"installable": false`, and the installer pins the original manifest
bytes as well as trusted helper/watchdog digests. That is intentional:

- read-only engine/config validation remains useful for reviewing a release;
- installation stops before changing the machine, because the sanitized nodes (`203.0.113.10`,
  `sub.example.com`, zero UUID) cannot connect;
- changing only a credential string in the sanitized copy is not sufficient. The manifest and
  hardcoded pins must be regenerated by the maintainer from private inputs. See
  [`docs/desensitization.md`](../docs/desensitization.md) for what is replaced in the public
  snapshot.

A sanitized bundle is for safe inspection, forking and learning the structure. For daily use of a
private full build, share credentials privately only with people you trust to use your server —
never attach the full zip to a public issue, release or commit.

## Troubleshooting and honest limits

- `Check` refusing a sanitized package or `installable` error: expected; rebuild a private full
  build or ask the maintainer for a deployment made for you.
- Port occupied or mapping conflict: preflight stops. Remove stale mappings or stop the other
  program; the installer does not force-overwrite unknown state.
- Security software warns about a downloaded PowerShell script: inspect the source and unblock
  only if you trust the build. The scripts are plain text and every network helper is local.
- An old watchdog may continue running old code until reloaded; the 2.2.0 installer replaces only
  the verified managed copy and reuses an already healthy relay where safe.
- No claim is made that a recovered route speeds up model generation, fixes every remote-session
  media problem, or bypasses TLS validation. Live UAC, reboot, Wi-Fi roaming and upstream field
  numbers belong to the maintainer's private build; the public repository only rechecks static
  packaging, syntax and tests. Read [`docs/connection-recovery.md`](../docs/connection-recovery.md) for macOS
  and [`docs/win-unified-setup.md`](../docs/win-unified-setup.md) for Windows.

For earlier per-feature background see [`../docs/win-voice-network.md`](../docs/win-voice-network.md),
[`../docs/codex-relay.md`](../docs/codex-relay.md), [`../docs/cf-edge.md`](../docs/cf-edge.md), and the raw
upstream notes under [`../docs/`](../docs/).
