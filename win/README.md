# Windows — portable launcher

No installer, no registry writes outside `HKCU\...\Internet Settings`, no .NET runtime
requirement for the batch path. Unzip, fill one JSON, double-click.

```
Xary\
├─ app\
│  ├─ xray.exe                 Xray 26.11.9 x64
│  ├─ geoip.dat
│  └─ geosite.dat
├─ v2rayN\                     optional GUI (7.25.6)
│  ├─ v2rayN.exe               101.9 MB, self-contained
│  └─ bin\                     xray / sing-box / mihomo kernels
├─ rules\
│  ├─ rules.yaml               human-readable, annotated
│  ├─ rules.json               machine form for make-config.ps1
│  └─ routing-full.json        every group, for v2rayN import
├─ presets\
│  ├─ client-tcp443.json       REALITY/TCP on port 443 (1.7.0)
│  ├─ client-tcp.json          REALITY/TCP on port 2053
│  └─ client-cf.json           VLESS/WS behind Cloudflare Tunnel
└─ scripts\
   ├─ 1-连接.bat                start core + system proxy on
   ├─ 2-断开.bat                system proxy off, core keeps running
   ├─ 3-关闭节点.bat            taskkill + proxy off
   ├─ 4-查看规则.bat            open rules.yaml in notepad
   ├─ 5-自动切换.bat            ChatGPT-first failover loop
   ├─ 6-节点状态.bat            node table: TCP latency + current exit IP
   ├─ 生成配置.bat              first run: node.json then config.json
   ├─ make-config.ps1           node.json + rules.json → config.json (+ xray -test)
   ├─ switch-proxy.ps1          HKCU proxy on/off with wininet refresh
   ├─ auto-switch.ps1           failover, -Pin / -Unpin, voice + Codex relay supervisor in -Watch
   ├─ auto-nodes.json           candidate list: id, name, config, rank
   ├─ voice-pki.ps1             PKI routing rule in the presets (add / -Undo)
   ├─ voice-setup.ps1           loopback HTTPS relay for ChatGPT voice (add / -Undo)
   ├─ voice-hosts.ps1           marked blocks in hosts (elevates, backs up)
   ├─ skydive-relay.json        six dokodemo-door inbounds → local HTTP inbound
   ├─ 启用语音网络.cmd          1.7.0: install voice relay + hosts + PKI rule
   ├─ 还原语音网络.cmd          undo both halves in the safe order
   ├─ codex-executor-relay.json 1.9.0: 127.79.17.6:443 → local HTTP 10810
   ├─ durable-relay.json        reference: older 127.79.17.5 backend relay (not installed)
   ├─ sync-setup.ps1            portable executor relay: -TestOnly / enable / -Undo
   ├─ sync-hosts.ps1            elevated helper: backs up hosts, one marked line
   ├─ 启用同步转发.cmd          1.9.0: start relay, map executor name, verify HTTPS
   ├─ 还原同步转发.cmd          remove that mapping, stop only the executor relay
   └─ node.example.json         template
```

The `.bat` files are **GBK** so `cmd.exe` renders the Chinese labels correctly. If you edit them,
keep the encoding — a UTF-8 copy shows mojibake in the console window and looks broken.

## First run

1. Double-click `生成配置.bat`. No `node.json` yet → it copies `node.example.json`, opens
   Notepad, and exits.
2. Fill in the node:

| Field | Value |
|---|---|
| `address` | server IP or hostname |
| `port` | usually `443` |
| `uuid` | client UUID from your panel |
| `publicKey` | REALITY public key |
| `shortId` | one of the short IDs |
| `serverName` | must match the server's REALITY target, e.g. `www.cloudflare.com` |
| `spiderX` | SpiderX from the panel |
| `socksPort` / `httpPort` | local ports, default `10809` / `10810` |

3. Run `生成配置.bat` again. It writes `config.json` and validates it with
   `xray run -test -c config.json`. Look for `Configuration OK.`
4. Double-click `1-连接.bat`.

`1-连接.bat` checks `tasklist` for `xray.exe` before starting, so double-clicking twice does not
spawn two cores fighting over `10809`.

## Editing rules

`rules.yaml` is where you read; `rules.json` is where Xray reads from. One entry:

```json
{ "type": "field", "domain": ["domain:example.com"], "outboundTag": "proxy" }
```

`outboundTag` ∈ `proxy` / `direct` / `block`. Domain prefixes: `domain:` suffix match, `full:`
exact, `keyword:`, `regexp:`. After any edit, run `生成配置.bat` — the rules are spliced into
`config.json` and the result is syntax-checked before the core ever sees it. The catch-all
`tcp,udp → proxy` is appended by the script, so do not write it in `rules.json`.

Since 1.4.0 the table judges by origin instead of by suffix:

```json
{ "domain": ["geosite:cn", "regexp:\\.cn$", "domain:libtv.com"], "outboundTag": "direct" },
{ "ip": ["geoip:cn"], "outboundTag": "direct" }
```

Two consequences worth knowing before you edit:

- `geosite:` / `geoip:` are tags into `app\geosite.dat` and `app\geoip.dat`. Delete either file
  and the core fails at startup with an error that reads like broken JSON. They are not in git;
  they come with the release archive. Refresh quarterly from
  [Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat).
- `regexp:\\.cn$` is safe because CNNIC requires real-name registration, so foreign services do
  not use the TLD. Doing the same with `\\.com$` would switch the proxy off for google.com and
  chatgpt.com — the mistake this table was rewritten to fix.

## Auto-route

`5-自动切换.bat` (or `auto-switch.ps1 -Watch`) keeps a candidate list in
`scripts/auto-nodes.json` — `id`, `name`, `config`, `rank` — and switches only when the failure
survives a second look. Since 1.7.0 the probe is **ChatGPT through the running core**:
`chatgpt.com/robots.txt`, then `codex-cloud-backend.chatgpt.com/`, with an 8 s threshold
(`-FailTT`). A round is lost only when both targets are silent:

```powershell
.\scripts\auto-switch.ps1 -Status        # node table: TCP latency + current exit IP
.\scripts\auto-switch.ps1 -Once          # one check, switch if unhealthy
.\scripts\auto-switch.ps1 -Watch         # resident loop, 60 s tick
.\scripts\auto-switch.ps1 -Force cf      # switch now, no probe
.\scripts\auto-switch.ps1 -Pin cf        # pin cf in auto-pin.json; auto-route skips while pinned
.\scripts\auto-switch.ps1 -Unpin         # release the pin
```

How a tick works:

- one lost round is ignored; after **two consecutive** lost rounds the script waits out a
  **180 s** cooldown since the last switch;
- every other candidate is first started on its own temporary loopback port and must pass
  **both** probe targets before the live core is touched (`独立端口探测未通过，未动主进程`);
- the current line is probed again right before the swap; if it came back, the swap is abandoned;
- after a successful swap the new line is probed once more; if that fails the old node is started
  again;
- when no candidate passes, the running core stays in place (`没有通过验证的备用线路，保留原进程`).

Candidate order is the `rank` in `auto-nodes.json`: `tcp443` (REALITY/TCP on port 443, rank 5) →
`tcp` (REALITY/TCP on 2053, rank 10) → `cf` (VLESS/WS behind Cloudflare Tunnel, rank 40). A
successful switch sets the system proxy to that candidate's HTTP port. If the core is not running
when a tick starts, the script starts the pinned node if there is one, else `cf`, else the lowest
`rank`. Decisions append to `auto.log`, e.g. `两个目标均无响应 tcp 第 1 轮` →
`备用 tcp443 两项均通过，原线路仍无响应，开始切换` → `已切换到 reality-tcp443，1.24s`.

A pin lives in `auto-pin.json` next to the configs (`{"id":"cf","at":"…"}`); the repo ships
`scripts/auto-pin.json` pinned to `cf` because the stock layout is used from behind a Cloudflare
tunnel. Remove the file or run `-Unpin` to let auto-switch choose again.

`6-节点状态.bat` prints the same table without touching the running core.

## Voice network (1.7.0)

The ChatGPT desktop app opens plain HTTPS to `chatgpt.com` and `ab.chatgpt.com` for its realtime
voice network. Behind this tunnel those names can resolve to addresses the app cannot reach. The
voice setup adds four loopback listeners and four `hosts` entries — a TCP relay, **not** a TLS
interception, with no certificate replacement:

| Loopback | Name | Through |
|---|---|---|
| `127.79.17.1:443` | `chatgpt.com` | local HTTP inbound → proxy |
| `127.79.17.2:443` | `ab.chatgpt.com` | local HTTP inbound → proxy |
| `127.79.17.3:80/443` | `c.pki.goog` | local HTTP inbound → proxy |
| `127.79.17.4:80/443` | `i.pki.goog` | local HTTP inbound → proxy |

The last two are Google's certificate-status services. `voice-pki.ps1` puts
`full:c.pki.goog` and `full:i.pki.goog` at the top of the routing rules of
`presets/client-tcp443.json`, `client-tcp.json` and `client-cf.json`, so Windows can fetch the
CRL/OCSP answer before trusting a new certificate.

Double-click `启用语音网络.cmd` while Xary is running: it adds the PKI rule (with a backup),
starts `skydive-relay.json`, installs the marked `hosts` blocks (elevates once) and verifies
`chatgpt.com/robots.txt` and `ab.chatgpt.com/` through the loopback addresses. Then quit and
reopen the ChatGPT app. `还原语音网络.cmd` removes the `hosts` blocks and stops the relay first,
then removes the PKI rule — do that before you stop or uninstall Xary.

`auto-switch.ps1 -Watch` keeps the relay alive while the hosts block is present. Details,
manual commands and limits: [../docs/win-voice-network.md](../docs/win-voice-network.md).

## Codex backend relays (1.9.0)

The Codex side of the desktop client opens two more names directly. They are separate from the
voice relay above. Since 1.9.0 `auto-switch.ps1 -Watch` supervises both loopback relays in
`$CodexRelays`, before the voice check and the health tick of each ~60 s round:

| Loopback | Name | Config | Applies to |
|---|---|---|---|
| `127.79.17.5:443` | `codex-cloud-backend.chatgpt.com` | `durable-relay.json` | reference copy of the earlier background relay; supervised if mapped, never installed here |
| `127.79.17.6:443` | `codex-cloud-environments.chatgpt.com` | `codex-executor-relay.json` | new executor relay; installed and removed by `sync-setup.ps1` |

Both configs are Xray `dokodemo-door` listeners with one HTTP outbound to `127.0.0.1:10810` —
the repository's local HTTP inbound, not the SOCKS port. They forward TCP only: no TLS
interception, no certificate replacement, no app-data reset and no routing-table edit. The
watchdog starts the bundled `app\xray.exe` with a relay config only if the exact hosts mapping
is present, the loopback port is not already listening, and the config file matches its SHA-256
pin (`153B6031…` executor, `1D0CDBEF…` durable, full hashes in `auto-switch.ps1`). An edited
config is never auto-launched. A relay that is already listening is left alone. Removing the
mapping stops future auto-starts; an already running executor relay stays up until
`sync-setup.ps1 -Undo`, the relay process exits, or the core is restarted. `-Undo` never stops
the older backend relay, which keeps running until it exits or the core is restarted. Existing voice supervision, the single-instance
mutex and the selected node are untouched.

Requirements: an extracted release with `app\xray.exe` and the 1.9.0 watchdog loaded. Restart
an older resident `-Watch` once after upgrading, connect Xary (`1-连接.bat`), then:

```powershell
.\scripts\sync-setup.ps1 -TestOnly   # pure hosts-text checks only
.\scripts\sync-setup.ps1             # or double-click 启用同步转发.cmd
.\scripts\sync-setup.ps1 -Undo       # or double-click 还原同步转发.cmd
```

Enable checks the config hash and `xray run -test`, starts the executor relay hidden if needed,
probes `https://codex-cloud-environments.chatgpt.com/` through `127.79.17.6:443` with
`curl --resolve`, then asks `sync-hosts.ps1` (elevated, with `hosts.bak-YYYY-MM-DD[-n]`) to add
exactly one line:

```
127.79.17.6 codex-cloud-environments.chatgpt.com # Xary-Codex-Executor-20261230
```

and probes again using normal resolution. The root path answers 404; an HTTPS status only
shows reachability, not a signed-in session. `sync-hosts.ps1` refuses duplicates, a conflicting
mapping or a hand-edited managed line. Undo removes only that marked line and stops only the
executor relay launched from this extracted folder; the older backend relay, voice mapping,
their backups and all app data are left alone. Run undo before stopping Xary. The hosts entry
is machine-wide, so other apps on this PC also depend on Xary while it is present. The
installer does not restart ChatGPT/Codex; an already-open connection may linger.

Unlike the maintainer's full installation, the repository copy of `auto-switch.ps1` already
contains the new supervision and there is no older watchdog backup to restore. Results from
the maintainer's machine, limits and what remains unproven (two-way acceptance did not pass;
Mac bodies stayed slow even after the Windows relays connected) are in
[../docs/codex-relay.md](../docs/codex-relay.md). On macOS the companion
[`mac/Mac-Codex-check.sh`](../mac/Mac-Codex-check.sh) is read-only: recent log-signature
counts and direct-versus-Xary HTTPS timings only. It has been syntax-checked, not run on macOS
by the maintainer.

## Two front ends, pick one

`v2rayN` and `1-连接.bat` both write the same WinINet proxy keys. Running both means the second
one overwrites the first, and the symptom is "connected but pages hang".

If you use v2rayN: **keep the Xray kernel.** mihomo and sing-box both reject this REALITY
handshake (`REALITY authentication failed`), and the failure looks like a wrong key.

Full GUI walkthrough, including importing `policies/v2rayn-routing.json` so the window and the
scripts enforce the same rules: [../docs/v2rayn.md](../docs/v2rayn.md).

## Presets and policies

`presets/client-tcp443.json` (REALITY/TCP, port 443), `presets/client-tcp.json` (REALITY/TCP,
port 2053) and `presets/client-cf.json` (VLESS/WS behind Cloudflare Tunnel) are complete,
`xray run -test`-clean configs with placeholder endpoints — they are the candidates auto-route
rotates through, and a working starting point for `make-config.ps1` not covering your transport
yet. All three carry the two PKI rules at the top of their routing table.

`policies/routing-direct.json` merges into the `routing` section to send AI/CDN domains direct;
`policies/deepseek-proxyoverride.reg` does the Windows-proxy half of the same job. Both are
opt-in — nothing here is applied by default.

## Known limitations

- `make-config.ps1` hardcodes `network: tcp` + `security: reality`. A VLESS-WS node (Cloudflare
  Tunnel style) needs `ws` + `tls` + empty `flow`; today that means editing `config.json` by hand
  or using the macOS path / v2rayN. Fix is [roadmap item 2](../README.md#roadmap).
- `make-config.ps1` still has no `hysteria2` branch; `presets/` is where hand-written hy2/WS
  configs live today.
- `switch-proxy.ps1` bypasses the node address from the active preset in `ProxyOverride`, but a
  *second* address (a second node, a management UI on another host) needs
  `policies/deepseek-proxyoverride.reg` or a manual `ProxyOverride` edit.
- `3-关闭节点.bat` kills **every** `xray.exe` on the machine, including v2rayN's.
