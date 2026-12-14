# Troubleshooting

Everything below was produced by running the failing config, reading the error, changing one
field, and repeating until `xray run -test` said `Configuration OK`. No item here is a guess from
documentation.

## Xray 26.11.9 field traps

| Symptom | Wrong | Right |
|---|---|---|
| `unknown config id` at startup | `"protocol": "hysteria2"` | `"protocol": "hysteria"` + `"settings": {"version": 2}` |
| hy2 auth rejected / no handshake | `settings.password` | `streamSettings.hysteriaSettings.auth` |
| hy2 handshake dies after ClientHello | `hysteriaSettings.obfs` | `streamSettings.finalmask.udp: [{"type":"salamander","settings":{"password":"…"}}]` |
| Certificate pin never matches | `allowInsecure`, base64, or an array | `tlsSettings.pinnedPeerCertSha256: "<one hex string>"` |
| Deprecation warning + no Host header | `wsSettings.headers.Host` | `wsSettings.host` |
| REALITY works, WS does not | `flow: "xtls-rprx-vision"` on a WS node | `flow: ""` — Vision only applies to TCP/REALITY |
| `-test` passes, traffic silently hangs | `security: "reality"` on a WS node | `security: "tls"`, TLS terminated at the edge |
| Panel shows old HTML after an edit | WKWebView web cache | `Cache-Control: no-store` on `/` and `/index.html` (now set by `server.py`) |
| App refuses to start: "requires macOS 28.0" | `swiftc` with no `-target` → `LC_BUILD_VERSION minos` = SDK version | `swiftc -target arm64-apple-macosx13.0`, then `otool -l … \| grep minos` |
| Window keeps the old size after a layout change | `NSWindow Frame XaryMain` in defaults | `defaults delete local.xary.native "NSWindow Frame XaryMain"` |

The generated `config.json` encodes all of these. They are listed here because the *next* person
hand-editing a config will hit them in the same order.

Note on the last-but-two: after moving `Host` out of `headers`, the "host is deprecated" warning
disappears, but Xray 26.11.9 still prints *"The feature WebSocket transport … is deprecated"* on
every WS config. That one is the core asking you to move to XHTTP — `-test` still says
`Configuration OK`, and it is not a config error.

## The probe lies: HTTP/2 does not `Upgrade`

```bash
curl -s -o /dev/null -w '%{http_code}\n' https://sub.example.com/ws   # 400
curl --http1.1 -s -o /dev/null -w '%{http_code}\n' https://sub.example.com/ws  # 101
```

A WS endpoint needs an `Upgrade` handshake. HTTP/2 has no Upgrade; curl negotiates h2 via ALPN
and the server answers `400`. Testing a WebSocket path without `--http1.1` produces a convincing
false negative.

Same class of trap: a tunnel that serves one path returns `404` on `/`. A `404` at the root is
**expected** and says nothing about health. Probe with the real path and the right protocol
version, or probe through the proxy (`generate_204`), not against the ingress.

## Failure that is the carrier, not the client

A Mac on CMNET resolved, completed TCP, then died after `TLS ClientHello`. `xray` debug output
stopped after:

```
XtlsFilterTls found tls client hello! 325
XtlsPadding 325 720 0
```

Diagnosis order that actually resolved it:

| Hypothesis | Test | Result |
|---|---|---|
| Proxy software corrupting the measurement | `scutil --proxy` all zero, no listeners, re-measure | numbers got **worse** → hypothesis dead |
| MTU black hole | en0 at 1500 / 1280 / 1200 | 1280 gave one `204` in 3.02 s; 1200 made hysteria fail `message too long` (QUIC sends 1252 bytes). Rolled back to 1500 |
| Client implementation | hysteria v2.14 vs Xray 26.11.9 | identical timeouts on 443 and 8443 |
| Wrong REALITY params | inspect debug log | TCP connects; TLS goes silent — a wrong key would fall back to the real site with a cert error |
| Local Wi-Fi | same AP to Cloudflare | 0–5 % loss |
| **Carrier** | compare exit ASN of both machines | Windows/telecom stable; Mac/CMNET suppresses large packets to 443 and 2053 |

Published so the next person with a "my node is slow" report has a comparison: a healthy
handshake is 70 ms, and 1.2 s `TTFB` on a 34 Mbps link is a **path** problem, not a config problem.

## `curl` returns `000` and it is not the routing

On Windows, curl is built against schannel, which performs certificate revocation checks. Once the
request goes through the proxy, the CRL endpoints are usually unreachable and the request dies
before a byte of HTTP is sent:

```text
curl: (35) schannel: next InitializeSecurityContext failed:
CRYPT_E_REVOCATION_OFFLINE (0x80092013)
```

`000` in `%{http_code}` therefore means *no HTTP happened*, not *the rule table is broken*. Add
`--ssl-no-revoke` and the same command gives you a real status line:

```powershell
curl.exe -s --ssl-no-revoke -o NUL -w "%{http_code} %{time_total}s" -x http://127.0.0.1:10809 https://www.gstatic.com/generate_204
```

This one costs an afternoon if you meet it while rewriting the rules, because every symptom points
at the routing table and nothing points at TLS.

## Diagnostics that give a straight answer

```bash
# is the tunnel even a tunnel? (101 = WS accepted, 404 = wrong path, 400 = h2 without Upgrade)
curl --http1.1 -s -o /dev/null -w '%{http_code} %{time_total}\n' https://sub.example.com/ws

# what does the world see, through the proxy
curl -s -x http://127.0.0.1:10810 https://www.cloudflare.com/cdn-cgi/trace | grep -E '^(ip|loc|colo)='

# does the core load the config at all
./xray run -test -c config.json

# which rule matched (needs loglevel debug)
tail -f xray.log | grep -E '\[proxy\]|\[direct\]|\[block\]'

# port actually listening on 10809?
nc -z 127.0.0.1 10809 && echo up
```

`pathcheck.py` in [`mac/source`](../mac/source/pathcheck.py) automates the first three decision
points with explicit thresholds: **loss < 2 % and TCP/TLS both complete → healthy**; **loss < 8 %
→ QUIC-only path, force TCP**; otherwise change the exit IP or put the node behind a CDN.

## Windows specifics

| Symptom | Cause | Fix |
|---|---|---|
| connected, pages hang | v2rayN and `1-连接.bat` both wrote WinINet keys | run one front end |
| panel times out with proxy on | `ProxyOverride` is `<local>` only | add the server IP / panel host, or use `.local` names |
| `REALITY authentication failed` in v2rayN | kernel switched to mihomo or sing-box | settings → core → Xray |
| double-click starts nothing | console flashes: `config.json` missing | run `生成配置.bat` first |
| `curl` prints `000`, browser works | schannel revocation check over the proxy | add `--ssl-no-revoke` |
| bypass list resets itself | v2rayN rewrites `ProxyOverride` on every system-proxy change | run one front end — routing is decided by xray, not by WinINet |
| mojibake in a `.bat` window | file re-saved as UTF-8 | keep GBK, or use the ASCII-named `build-config.bat` / `connect.bat` aliases |

### `1-连接.bat` says the proxy is on but every site fails

The launcher used to enable the system proxy immediately after starting `xray` in the background.
If the core was slow (first start after a config rebuild) or died, the registry still pointed at a
port nobody was listening on — and Windows shows that as a plain connection failure, not as "proxy
is down".

Since 1.4.2 `switch-proxy.ps1 on` blocks until the port answers:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\switch-proxy.ps1 on -WaitSec 30
```

Exit code `2` means the port never opened; the script has already turned the proxy back off and
printed both the log path and the command to test the config. Run that command first — a bad
`config.json` is the usual reason the core refuses to start.

## Inbound dies but the server is healthy

One ISP, one address, every other network fine: that is an address-level filter,
not a config problem. Measurement recipe and ticket template: [ip-filtered.md](ip-filtered.md).
