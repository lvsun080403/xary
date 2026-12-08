# Routing

The table is the part of a proxy client people actually customize, and the part most clients make
least portable. Here it is a file.

## Shape

A v2rayN `RoutingItem` array, converted field-by-field into Xray `routing.rules`:

| v2rayN key | Xray key |
|---|---|
| `OutboundTag` | `outboundTag` |
| `Domain` | `domain` |
| `Ip` | `ip` |
| `Port` | `port` |
| `Network` | `network` |
| `Protocol` | `protocol` |
| `Process` | `process` |
| `InboundTag` | `inboundTag` |
| `SourcePort` | `sourcePort` |
| `Source` | `source` |

`Enabled: false` items are skipped. Items whose `OutboundTag` is not one of `proxy` / `direct` /
`block` are skipped — a typo cannot silently create an outbound that does not exist.

Generated `routing` for the three modes:

```jsonc
// mode=rule
{ "domainStrategy": "IPIfNonMatch",
  "rules": [ { "type": "field", "inboundTag": ["api"], "outboundTag": "api" } ]
          + <converted rules> +
           [ { "type": "field", "network": "tcp,udp", "outboundTag": "proxy" } ] }

// mode=global → one rule: tcp,udp → proxy
// mode=direct → one rule: tcp,udp → direct
```

`IPIfNonMatch` rather than `IPOnDemand`: a domain rule that misses still gets one DNS resolution,
so the `geoip:cn` group can decide, and only then does traffic fall through to the proxy. It costs
one lookup per unmatched domain and saves a round trip through Los Angeles for every domestic site
that resolves to a CN IP.

## Order, and why the first rule is a block

| # | Rule (`Remarks`) | Tag | Entries |
|---|---|---|---|
| 1 | 阻断udp443 | `block` | 1 (`udp:443`) |
| 2 | 拦截广告域名 | `block` | 62 |
| 3 | Telegram+流媒体解锁强制代理 | `proxy` | 32 |
| 4 | AI站点强制代理 | `proxy` | 24 |
| 5 | 代理Google | `proxy` | 1 |
| 6 | 绕过局域网IP / 域名 | `direct` | 2 |
| 7 | 绕过中国公共DNS IP / 域名 | `direct` | 35 + 5 |
| 8 | 国内流媒体直连 | `direct` | 33 |
| 9 | 游戏平台/下载直连 | `direct` | 26 |
| 10 | 绕过中国IP / 域名 | `direct` | 2 (`geoip:cn`, `geosite:cn`) |

Rule 1 exists because QUIC over a lossy path fails *quietly*. The browser picks HTTP/3, the
handshake stalls, the page never paints, and the user concludes the proxy is broken. Blocking
`udp:443` removes the branch; the browser falls back to TCP and everything works. It also means
`hysteria2` nodes (UDP-only) need this rule adjusted if you route through them from the same
config — documented, not hidden.

Rules 2, 3 and 4 are explicit lists rather than `geosite:` references because they are the ones
that change weekly: a new AI product, a service that starts blocking datacenter IPs, a streaming
site that stops accepting the proxy's region. Keeping them as literal domains means a fix is a
one-line diff, not a `geosite.dat` rebuild.

Rule 10 comes last on purpose. `geoip:cn` is the blunt instrument; putting it after the explicit
CN streaming and game CDN lists means those get the direct path even if a CDN edge resolves
outside China.

## Two switches, one mechanism

The panel's `ads` and `cn_direct` toggles do not edit rules — they filter by `Remarks` substring:

```python
if not settings["ads"] and "广告" in remark:        skip
if not settings["cn_direct"] and ("中国" in remark or "国内" in remark): skip
```

So the Chinese labels in `Remarks` are load-bearing API. Rename a rule to `Block ads` and the
toggle silently stops working. `make-config.py` writes `rules-active.json` after filtering, and the
panel renders *that* — so the UI always shows what the core is actually running, including the
counts (62 ad domains, 24 AI sites), which is the cheapest possible sanity check after an edit.

## Known mess, stated plainly

Four files describe the same table:

- `win/rules/rules.yaml` — annotated, for humans
- `win/rules/rules.json` — spliced into `config.json` by `make-config.ps1`
- `win/rules/routing-full.json` — 13 items, for v2rayN import
- `mac/runtime/routing-source.json` — same idea, consumed by `make-config.py`

`rules.json` is missing `geosite:private` and the `udp:443` block that the other two carry. There
is no generator tying them together, so they can drift, and they already have.

The fix is a single `rules.yaml` that emits all three outputs, with a CI check that the generated
files match. That is [roadmap item 1](../README.md#roadmap) and it is the first thing that should
land after this release — not because it is a nice idea, but because four sources of truth for a
security-relevant table is a defect.
