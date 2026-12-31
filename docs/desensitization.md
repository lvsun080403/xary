# Desensitization

This repository ships **no usable endpoint**. Every address below is either a reserved
documentation range or an explicit placeholder. The rule is simple: a value that could let someone
else connect to a server does not enter the repo, the Release asset, or a commit message.

## Substitution table

| Real value | Placeholder | Why this one |
|---|---|---|
| server IPv4 | `203.0.113.10` | TEST-NET-3 (RFC 5737), never routable |
| domain | `sub.example.com`, `example.com` | RFC 2606 reserved |
| UUID | `00000000-0000-4000-8000-000000000000` | valid v4 UUID shape, all-zero body |
| REALITY public key | `PUBLIC_KEY_BASE64URL_44CHARS_PLACEHOLDER000` | keeps the 44-char base64url shape |
| shortId | `000000` / `0000` | hex, correct length for both variants |
| SpiderX | `/` | path only |
| hysteria2 auth | `HY2_PASSWORD_PLACEHOLDER` | — |
| hysteria2 obfs | `OBFS_PASSWORD_PLACEHOLDER` | — |
| home directory | `/Users/USER`, `%USERPROFILE%` | kills username leakage in paths and logs |
| panel / SSH credentials | `*_PLACEHOLDER` | — |
| Cloudflare Tunnel ID / token | `*_PLACEHOLDER` | — |
| local DNS resolvers | `198.51.100.20/21` | TEST-NET-2 |
| second node / CF edge | `198.51.100.20:443` | a WS node and a TCP node must not share one literal |
| exit IP in screenshots | `203.0.113.10` | same TEST-NET-3 value as the node, so the panel reads consistently |
| panel screenshot | `assets/panel.png` | **synthesized** by `assets/gen_panel.py`, not a retouched photo |

## Verification, not intention

After substitution the tree is scanned for anything that looks like a real identifier:

```bash
# IPv4 outside the reserved ranges
grep -rEn '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' . \
  | grep -vE '203\.0\.113\.|198\.51\.100\.|192\.0\.2\.|127\.0\.0\.1|0\.0\.0\.0|255\.255'

# UUIDs that are not the placeholder
grep -rEon '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' . \
  | grep -v '00000000-0000-4000-8000-000000000000'

# real hostnames
grep -rEn '\b([a-z0-9-]+\.)+(com|net|org|io|dev|xyz|top)\b' . | grep -vE 'example\.com'

# machine-specific paths
grep -rEn 'C:\\\\Users\\\\[A-Za-z0-9]+|/Users/[A-Za-z0-9]+' . | grep -vE '/Users/USER'
```

Screenshots get the same treatment as configs. `assets/panel.png` is *generated* from
`assets/gen_panel.py` — a panel-shaped drawing with placeholder nodes, placeholder traffic numbers
and placeholder log lines — because pixel-patching a real screenshot failed twice: the sampled
background, the CJK font metrics and the badge geometry never lined up, and a half-scrubbed image
is worse than none. A drawing cannot leak what was never drawn.

The last check is the one that catches the most: absolute paths in a `.ps1` log line leak a
username long after the endpoint has been rotated.

Deliberate exceptions, both harmless and documented:

- **Pinned certificate hash** in `mac/runtime/nodes.example.json` — a SHA-256 of a *public* leaf
  certificate. It identifies a certificate, not a credential, and it is already discoverable by
  connecting to the host.
- **AS numbers / ISP names / city-level geo** in `docs/session-log.zh-CN.md` — required for the
  debugging narrative to mean anything. No IP, no hostname, no account.
- **Node display names** (`LA-REALITY-2053`, `LA-CF-WS`) and **rule remarks** (`阻断 udp443`,
  `AI 站点强制代理`) — labels and port numbers, no host, no credential. They are in the panel
  drawing on purpose: a table with `node-1 / node-2` would not show what the UI actually looks
  like.
- **Loopback relay endpoints** (`127.79.17.1`–`127.79.17.6`, `127.0.0.1:10809/10810`) and the
  public service names they forward — these are the implementation of 1.7.0 voice and 1.9.0
  Codex relays, not a server address. The relay configs contain no upstream endpoint, account
  or secret: only the local listener, the public name and the local proxy port.

## What a Release asset contains

`xary-mac-<ver>.zip` and `xary-win-<ver>.zip` are the *sanitized* bundles: runnable binaries plus
placeholder configs. They do **not** contain any node, key, or panel credential — including
`presets/client-tcp.json` and `presets/client-cf.json`, which ship with the same placeholders the
repo uses, and `scripts/auto-nodes.json`, which only names files.

The private "complete" backups are a different artifact entirely — real IP, UUID, public key,
domain, SSH password — and are not published, not linked, and not referenced by any script here.
If you fork this and rebuild the zips, run the four greps above before uploading; the failure mode
is a single leftover `node.json` and it is not visible in a diff of a binary blob.

## If you fork

1. `node.example.json` / `nodes.example.json` are templates — keep them as templates.
2. Never commit `node.json`, `nodes.json`, `config.json`, `xray.pid`, `*.log`; `.gitignore` covers
   them, but a `git add -f` defeats that.
3. Treat `docs/session-log.zh-CN.md` as history, not as a template: it documents a real incident
   with values already replaced.

## Session archive

`docs/session-log.zh-CN.md` is a real debugging timeline, so it needs the same treatment as a
config file: server addresses become `203.0.113.10`, the Cloudflare node becomes `sub.example.com`,
UUIDs and keys are placeholders, and **carrier-side IPs from traceroute output are rewritten too**
(`198.51.100.61/.62`) — an ISP address says which city and which access network the author was on.
Local paths (`~/Documents/...`) are replaced with repository-relative ones.

The v10 server snapshot (`mac/system/linux/`) is parameters and scripts only — kernel module name,
sysctl values, the original CUBIC line, and a rollback shell script. It contains no login
credentials, no client configuration and no private keys.

## Codex relay notes (1.9.0)

`docs/codex-relay.md` and the original Chinese field record `docs/codex-sync-2026-12-30.zh-CN.md`
name only public service domains (`chatgpt.com`, the two `codex-cloud-*.chatgpt.com` backends),
loopback endpoints, local ports and generic environment-variable paths such as `%APPDATA%`.
They carry no account ID, host ID, token, chat text, private path or exit address. The raw
record's references to the maintainer's resident watchdog, its backup and HTTP port `10809`
describe that installed edition and are marked as such at the top of the file; shipped configs
here use `127.0.0.1:10810`, so their SHA-256 pins are repository-specific.

`mac/Mac-Codex-check.sh` is designed to print only counts and timings. It matches seven fixed
failure signatures in local logs and never echoes the matching lines, host IDs, proxy
credentials or conversation content. `sync-setup.ps1 -TestOnly` operates on an in-memory
sample string and never reads or writes the real `hosts` file.

## macOS relay and unified Windows setup (2.0.0)

The optional macOS relay under `mac/system/relay/` ships source and documentation only in git;
its locally ad-hoc-signed binaries are included in the macOS Release asset (not notarized).
Its rules mention public service names (`chatgpt.com`, `ab.chatgpt.com`, `c.pki.goog`,
`i.pki.goog`, the two Codex backend names) and loopback addresses only. No certificate private
key, account cookie, chat text or remote endpoint is part of the component. It does not install a
root certificate or decrypt payloads.

The 2.0.0 Windows bundle is the upstream sanitized tree: real server addresses use
`203.0.113.10`/`203.0.113.11`, the WS edge and preferred DNS records use
`198.51.100.20`/`198.51.100.21`, the node domain is `sub.example.com`, UUIDs are all-zero
placeholders and keys/passwords are explicit placeholders. The sanitized `deploy.json` is not
installable: its raw-file digest is intentional review metadata, not a deployment credential.
`win/scripts/deploy.json` and `win/presets/durable-relay.json` are marked binary in
`.gitattributes` (`-text`) because their exact raw bytes and CRLF endings are covered by those
pins. Scripts that print only status, hashes or counts are preferred over copying raw logs.

The complete private packages, full `win/v2rayN` runtime state/logs if any, `auto-pin.json` and
generated node files are not committed. Before publishing a rebuilt package, run the reserved-IP,
UUID, hostname and username greps above against the intended Release staging tree, and confirm
that no full/private sibling archive is attached.

## Adaptive Cloudflare edge (2.1.0)

The new edge files are sanitized review data. `win/presets/cf-seeds.json` lists twelve reserved
documentation addresses (`198.51.100.30`–`198.51.100.41`), `win/presets/cf-edge.json` is a
template cache (`latency: null`, `ts: 0`, `tested: 0`, `ok: 0`, `proxyVerified: false`), and
`win/presets/cf-runtime/client-cf.json` is the generated runtime using placeholder node values.
The macOS `_pick_cf_edge` cache contains only `host`, `ip`, `latency`, `tested`, `ok`, `ts` and,
on Windows, template/config digests. No Wi-Fi name, BSSID, chat text or account identifier is
stored in either cache; the network-change detector compares interface/address/gateway in memory.
The only UUID-shaped literal in `cf-edge.ps1` is the public RFC 6455 WebSocket GUID, not a node
credential. The new raw inputs are pinned under `-text` in `.gitattributes` so their hashes survive
Git line-ending conversion. Unit tests in `tests/test_make_config.py` use synthetic DNS/probe
results and temporary directories; they never contact a real endpoint.

## Recovery additions (2.2.0)

The macOS v14 snapshot keeps the earlier conventions: REALITY addresses use
`203.0.113.10`/`.11`, the WebSocket domain is `sub.example.com`, Cloudflare candidate/DNS addresses
use documentation ranges such as `198.51.100.20`/`.21`, UUIDs are all zeros and credentials are
removed or explicit placeholders. `mac/runtime/config.json`, `nodes.json`, `node.json` and
`cf-edge.json` are sanitized examples, not a working private profile. Relay/rollback sources contain
only public hostnames, loopback addresses and the public RFC 6455 WebSocket GUID where applicable.

The added recovery diagnostics do not change the secret surface:

- `mac/runtime/panel/server.py` reads Xray's own log for reset rows and event counts, and newly
  appended local Codex desktop logs only as classified counters (`connected`, `disconnected`,
  `history`, `timeout`, `heartbeat`). It stores no chat text, account identifiers or raw log lines;
  the audit endpoint exposes counters/timestamps and the public Work probe result only.
- Synthetic speed probes use zero-filled buffers: 64 KiB on macOS during backup comparison and
  285,696-byte upload / 524,288-byte download on Windows. They do not read user files, cookies or
  credentials. `speed.cloudflare.com`, `chatgpt.com`, `codex-cloud-backend.chatgpt.com` and the
  cloud-environment public name are service endpoints, not private infrastructure addresses.
- Windows `auto-route-31b.json` / `xary-unified-31b.json` and macOS in-memory `_WORK` contain only
  timings, event counters and route/plan metadata. Private Wi-Fi names, BSSIDs and interface
  addresses are not written into public release data.

The Windows update notes `docs/windows-duplex-2026-12-31-b.zh-CN.md` were copied from the upstream
sanitized documentation, with reserved addresses and placeholder node fields already substituted.
The raw `win/scripts/deploy.json`, `win/scripts/auto-switch.ps1` and other pinned payloads match
their sanitized originals exactly; their SHA-256 values are the hashes of those public template
bytes, not credentials. `auto-pin.json`, GUI logs/config state and runtime-generated state are
excluded from the curated Release. No upstream full/private directory or full archive may be
committed or attached.
