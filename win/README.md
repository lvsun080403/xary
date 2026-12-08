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
`config.json` and the result is syntax-checked before the core ever sees it.

## Two front ends, pick one

`v2rayN` and `1-连接.bat` both write the same WinINet proxy keys. Running both means the second
one overwrites the first, and the symptom is "connected but pages hang".

If you use v2rayN: **keep the Xray kernel.** mihomo and sing-box both reject this REALITY
handshake (`REALITY authentication failed`), and the failure looks like a wrong key.

## Known limitations

- `make-config.ps1` hardcodes `network: tcp` + `security: reality`. A VLESS-WS node (Cloudflare
  Tunnel style) needs `ws` + `tls` + empty `flow`; today that means editing `config.json` by hand
  or using the macOS path / v2rayN. Fix is [roadmap item 2](../README.md#roadmap).
- `switch-proxy.ps1` sets `ProxyOverride` to `<local>` only. The panel survives (it is on
  `127.0.0.1`), but the *server* address is not bypassed, so panel-adjacent management UIs on the
  node itself will time out while the proxy is on.
- `3-关闭节点.bat` kills **every** `xray.exe` on the machine, including v2rayN's.
