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
so the `geoip:cn` rule can decide, and only then does traffic fall through to the proxy. It costs
one lookup per unmatched domain and saves a round trip through Los Angeles for every domestic site
that resolves to a CN IP.

## Order, and why the first rule is a block

| # | Rule (`Remarks`) | Tag | Entries |
|---|---|---|---|
| 1 | 阻断udp443 | `block` | 1 (`udp:443`) |
| 2 | 拦截广告域名 | `block` | 1 (`geosite:category-ads-all`) |
| 3 | 局域网IP直连 / 局域网域名直连 | `direct` | 2 (`geoip:private`, `geosite:private`) |
| 4 | DeepSeek 直连 | `direct` | 3 |
| 5 | 国内域名直连 | `direct` | 7 (`geosite:cn`, `regexp:\.cn$`, 5 libtv/liblib) |
| 6 | 国内IP直连 | `direct` | 1 (`geoip:cn`) |
| 7 | *(appended)* | `proxy` | `tcp,udp` |

Rule 1 exists because QUIC over a lossy path fails *quietly*. The browser picks HTTP/3, the
handshake stalls, the page never paints, and the user concludes the proxy is broken. Blocking
`udp:443` removes the branch; the browser falls back to TCP and everything works. It also means
`hysteria2` nodes (UDP-only) need this rule adjusted if you route through them from the same
config — documented, not hidden.

Rules 3–6 exist because "domestic" is a property of *origin*, not of the URL suffix. The case that
forced the rewrite: `libtv.com` resolves to Alibaba Cloud Beijing (AS37963), a pure domestic site
behind a `.com` address that was in no hand-written list, so a 428 MB download went to Los Angeles
at 12.8 KB/s. `geosite:cn` plus `geoip:cn` caught it in one rule change: 0.65 s, direct.

Why `regexp:\.cn$` stays and `regexp:\.com$` would be sabotage:

- `.cn` is administered by CNNIC with real-name registration; foreign services effectively never
  use it, so matching the TLD is safe.
- `.com` is global — `google.com`, `chatgpt.com`, `openai.com`. Matching there would not misroute
  a few sites, it would switch the proxy off.

The libtv / liblib entries stay literal even though `geosite:cn` should already contain them:
when a site matters to your own workflow, do not wait for a quarterly `.dat` refresh.

## The data files are load-bearing

`geosite.dat` and `geoip.dat` are what `geosite:` and `geoip:` read. Copy a `client-*.json` to a
fresh machine without them and the core refuses to start — the error looks like a JSON syntax
problem, which is why this is the most expensive trap in the repository. They ship in the release
archives, not in git, and refresh from
[Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat) quarterly.

## Two switches, one mechanism

The panel's `ads` and `cn_direct` toggles do not edit rules — they filter by `Remarks` substring:

```python
if not settings["ads"] and "广告" in remark:        skip
if not settings["cn_direct"] and ("中国" in remark or "国内" in remark): skip
```

So the Chinese labels in `Remarks` are load-bearing API. Rename a rule to `Block ads` and the
toggle silently stops working. `make-config.py` writes `rules-active.json` after filtering, and the
panel renders *that* — so the UI always shows what the core is actually running, including the
counts, which is the cheapest possible sanity check after an edit.

## One preset chooses its own edge

Since 2.1.0 the `LA-CF-WS` WebSocket preset is the one route whose pinned address is a measured
choice rather than a constant. When the generated mode is `rule`, the node is that allowed WS
node and an edge has been selected, `make-config.py` adds `chatgpt-remote`, `chatgpt-cf` and three
rules ahead of the generic proxy-domain rule: full `chatgpt.com` is unmuxed; the Codex
backend/executor and `ws` names stay on the original `proxy`; other ChatGPT subdomains use the
muxed edge. The original rules retain their order after that block. Without an edge (direct mode,
another node, or no successful candidate) the config is the old one with the DNS address.
The probe, acceptance checks and cache are documented in [`cf-edge.md`](cf-edge.md).

## Four files, one table — still

- `win/rules/rules.yaml` — annotated, for humans; the reason each rule exists is in the comments
- `win/rules/rules.json` — spliced into `config.json` by `make-config.ps1` (catch-all appended there)
- `win/policies/v2rayn-routing.json` — the same table as a complete `routing` object, for v2rayN
- `mac/runtime/routing-source.json` — same idea, consumed by `make-config.py`, plus the GUI toggles

Since 1.4.0 the four agree on content; what is still missing is a generator that guarantees it. A
CI job comparing them is [roadmap item 1](../README.md#roadmap) and remains the honest weak point:
four sources of truth for a security-relevant table is a defect, even when they currently match.
