# runtime — 运行态

这个目录是 `.app` 的 `Contents/Resources/runtime/`，也是被它复制出来的权威副本。
面板（`:2080`）和 CLI 脚本都以这里为根，`config.json` 是**生成物**，不要手改。

```
node.json             当前节点（占位符）
nodes.example.json    多节点清单模板：vless+reality / vless+ws / hysteria2 各一例
routing-source.json   分流源（v2rayN RoutingItem，13 条），改这里
rules-active.json     过滤后的规则摘要，面板展示用（生成）
make-config.py        node + 规则 + settings + mode → config.json（生成）
panel/server.py       面板后端，仅标准库，127.0.0.1:2080
panel/index.html      面板前端
settings.json         {"ads": true, "cn_direct": true}
mode.txt              rule | global | direct
start.sh stop.sh status.sh service.sh   CLI：无面板也能起停
```

## 三步

```bash
cp node.example.json node.json      # 填 address/port/uuid/publicKey/shortId/serverName
python3 make-config.py              # → config.json + rules-active.json
./start.sh                          # 或 open XaryNative.app 走面板
```

`make-config.py` 不吃任何参数，按字段分派 outbound：

| node.json 里的字段 | 生成的 outbound |
|---|---|
| `type: "hysteria2"` | `hysteria` + `version: 2` + `hysteriaSettings.auth`（+ `finalmask.udp` salamander） |
| `transport: "ws"`（或 `network: "ws"`） | `vless` + `ws` + `tls`，`flow` 强制为空 |
| 其它 | `vless` + `tcp` + `reality` |

`mode.txt` 写成 `global` / `direct` 时只生成一条兜底规则；`settings.json` 的两个布尔值
按 `Remarks` 关键字（`广告` / `中国`、`国内`）过滤规则 —— 所以规则里的中文标签是接口，不是注释。

## 生成的 config 长什么样

- inbounds：`dokodemo-door :10085`（stats API）、`socks :10809`、`http :10810`，三条都开 sniffing
- outbounds：`proxy`（按上表分派）、`direct`（freedom）、`block`（blackhole + http 204）
- routing：`domainStrategy: IPIfNonMatch`，首条 `inboundTag: [api] → api`，末尾兜底 `tcp,udp → proxy`
