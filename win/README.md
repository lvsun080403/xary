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
└─ scripts\
   ├─ 1-连接.bat                start core + system proxy on
   ├─ 2-断开.bat                system proxy off, core keeps running
   ├─ 3-关闭节点.bat            taskkill + proxy off
   ├─ 4-查看规则.bat            open rules.yaml in notepad
   ├─ 生成配置.bat              first run: node.json then config.json
   ├─ make-config.ps1           node.json + rules.json → config.json (+ xray -test)
   ├─ switch-proxy.ps1          HKCU proxy on/off with wininet refresh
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
survives a second look:

```powershell
.\scripts\auto-switch.ps1 -Status        # node table: TCP latency + current exit IP
.\scripts\auto-switch.ps1 -Once          # one check, switch if unhealthy
.\scripts\auto-switch.ps1 -Watch         # resident loop, 60 s tick
.\scripts\auto-switch.ps1 -Force cf      # switch now, no probe
.\scripts\auto-switch.ps1 -Pin cf        # pin cf in auto-pin.json; auto-route skips while pinned
.\scripts\auto-switch.ps1 -Unpin         # release the pin
```

The probe is `curl -x http://127.0.0.1:10810 https://www.google.com/generate_204` — through the
proxy, not at the ingress — with an 8 s threshold (`-FailTT`), a re-probe 5 s later, and a 120 s
cooldown after any switch. If the core is not running when a tick starts, the script starts the
`cf` node (Cloudflare tunnel) rather than the lowest-rank node, and falls back to the lowest `rank`
only when no node with id `cf` exists. Decisions append to `auto.log` with a reason, e.g.
`[auto] 不健康 cf（超时，连续 1 次）` → `[auto] 二次探测仍不健康` → `[auto] 已切换到 tcp，1.19s`.

A pin lives in `auto-pin.json` next to the configs (`{"id":"cf","at":"…"}`); the repo ships
`scripts/auto-pin.json` pinned to `cf` because the stock layout is used from behind a Cloudflare
tunnel. Remove the file or run `-Unpin` to let auto-switch choose again.

`6-节点状态.bat` prints the same table without touching the running core.

## Two front ends, pick one

`v2rayN` and `1-连接.bat` both write the same WinINet proxy keys. Running both means the second
one overwrites the first, and the symptom is "connected but pages hang".

If you use v2rayN: **keep the Xray kernel.** mihomo and sing-box both reject this REALITY
handshake (`REALITY authentication failed`), and the failure looks like a wrong key.

Full GUI walkthrough, including importing `policies/v2rayn-routing.json` so the window and the
scripts enforce the same rules: [../docs/v2rayn.md](../docs/v2rayn.md).

## Presets and policies

`presets/client-tcp.json` (REALITY/TCP, port 2053) and `presets/client-cf.json` (VLESS/WS behind
Cloudflare Tunnel) are complete, `xray run -test`-clean configs with placeholder endpoints — they
are the candidates auto-route rotates through, and a working starting point for `make-config.ps1`
not covering your transport yet.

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
