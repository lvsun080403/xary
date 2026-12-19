# Xary 代理会话归档（2026-12-07 → 2026-12-08）

> 会话目标：把一条 VLESS/REALITY 链接在 macOS 上配好、做成可双击运行的 `.app`，并在链路劣化后完成排障、换协议、最终切到 Cloudflare Tunnel 跑通。
> 全部时间均为 Asia/Shanghai。服务器 203.0.113.10（VPS，3x-ui 面板 30502）。

---

## 0. 最终状态（一句话）

Mac 端 `XaryNative.app` 正在运行，当前节点 `LA-CF-WS`（`sub.example.com:443`，VLESS + WS + TLS，经 Cloudflare Tunnel 回源），出口 IP `203.0.113.10`，位置 US/LAX，延迟 ~70 ms，实测下行 34 Mbps，系统代理已指向 `127.0.0.1:10810`。

---

## 1. 起点：一条 REALITY 链接

用户给出的原始节点：

```
vless://00000000-0000-4000-8000-000000000000@203.0.113.10:443
  ?encryption=none&flow=xtls-rprx-vision&fp=chrome
  &pbk=PUBLIC_KEY_BASE64URL_44CHARS_PLACEHOLDER000
  &security=reality&sid=000000&sni=www.cloudflare.com
  &spx=/SPX_PLACEHOLDER&type=tcp#LA-REALITY
```

### Xray 26.11.9 的坑（逐个踩过）

| 项 | 错误写法 | 正确写法 |
|---|---|---|
| 协议名 | `protocol: "hysteria2"` → `unknown config id` | `protocol: "hysteria"` + `settings.version: 2` |
| hy2 认证 | `settings.password` | `streamSettings.hysteriaSettings.auth` |
| hy2 混淆 | `hysteriaSettings.obfs` | `streamSettings.finalmask.udp: [{type:"salamander", settings:{password}}]` |
| 证书固定 | `allowInsecure` / 数组 / base64 | `tlsSettings.pinnedPeerCertSha256: "<单条 hex 字符串>"` |
| WS Host | `wsSettings.headers.Host`（26.x 已废弃告警） | `wsSettings.host` |

实测：以上每条都是先跑 `xray run -c` 报错、再改、直到 `Configuration OK` 收敛出来的，不是猜的。

---

## 2. 交付的 Mac 应用

`~/Applications/XaryNative.app`（Swift/AppKit 外壳 + Python 标准库面板 + Xray 内核）：

```
Contents/Resources/runtime/
  xray  geoip.dat  geosite.dat        内核 26.11.9 arm64
  node.json  nodes.json               当前节点 / 节点列表
  routing-source.json                 v2rayN 格式规则（13 条，改这里）
  rules-active.json                   转换产物（面板展示）
  make-config.py                      node.json + routing-source.json → config.json
  panel/server.py  panel/index.html   控制面板（127.0.0.1:2080）
  settings.json  mode.txt             开关状态 / 路由模式（rule|global|direct）
```

- 端口：面板 `2080`、socks5 `10809`、http `10810`、gRPC stats `10085`
- 面板 API：`/api/status` `/api/log` `/api/latency` `/api/core` `/api/proxy` `/api/mode` `/api/node` `/api/settings` `/api/quit` `/api/node/delete`
- 注意：`/api/proxy` 的开关字段是 `{"action":"on"}`，不是 `{"on":true}`
- 开机自启：launchd `com.xary.app`；系统代理走 `networksetup`，服务名 `Wi-Fi`

### 13 条分流规则（面板可见）

阻断 udp443（block） · 拦截广告域名 62（block） · Telegram+流媒体解锁强制代理 32（proxy） · AI 站点强制代理 24（proxy） · 代理 Google 1（proxy） · 绕过局域网 IP/域名（direct） · 绕过中国公共 DNS IP 35 / 域名 5（direct） · 国内流媒体直连 33 · 游戏平台/下载直连 26 · 绕过中国 IP/域名（direct）

---

## 3. 排障时间线（关键证据）

| 时间 | 现象 | 定位 |
|---|---|---|
| 12-07 18:52 | 出口 203.0.113.10、306 ms、上下行 199/133 KB、下载 ~7 Mbps | 正常 |
| 12-07 20:31 | 面板开始「出口 IP — / 延迟 超时」 | 首次熔断 |
| 12-07 22:00 | TLS 0/5，hy2 443/8443 握手超时 | 服务端 `tx: 0` |
| 12-07 22:31 | 全局失效 | 服务端删了 obfs，客户端仍带 salamander |
| 12-07 23:11 | ICMP 15% → 20% → 40% | 链路劣化 |
| 12-08 08:59 | Windows 全站超时 | 校园网掐 UDP |
| 12-08 09:06 | 切 TCP REALITY 恢复 | 验证 UDP 受限、TCP 可用 |
| 12-08 09:19 | CF 回源被拒 | Error 1034 Edge IP Restricted（AS36352） |
| 12-08 09:29 | `sub.example.com` → 101 | Tunnel 打通 |
| 12-08 09:38 | Mac 接入 LA-CF-WS，34 Mbps | 收工 |

### 排查中被证伪的几个假设

1. **不是代理软件问题**：彻底退出全部代理（`scutil --proxy` 四项全 0、无监听端口）后重测，数字更差，排除测法污染。
2. **不是 MTU 黑洞**：en0 在 1500 / 1280 / 1200 间反复试。1280 时偶现一次 `204 / 3.02s`；1200 时 hysteria 直接 `message too long`（QUIC 固定发 1252 字节）。MTU 不是唯一变量，最终回滚 1500。
3. **不是客户端实现**：官方 hysteria v2.14 与 Xray 26.11.9 表现一致（443/8443 均握手超时）。
4. **不是 REALITY 参数**：参数错会回落真实站点并报证书错误；实际是 TCP 连上、TLS 之后静默超时。xray debug 日志停在
   `XtlsFilterTls found tls client hello! 325` → `XtlsPadding 325 720 0` 之后无任何回包。
5. **不是单机 Wi-Fi**：同一时刻同一条 Wi-Fi 打 Cloudflare 仅 0–5% 丢包。
6. **真正的差异在运营商**：Windows 出口 `198.51.100.61`（电信）稳定，Mac 出口 `198.51.100.62`（移动 CMNET，traceroute 前 12 跳全是 `198.51.100.x`）对同 IP 的 443/2053 大包抑制明显。

---

## 4. 中间产物：Hysteria2 接入

服务端 hysteria 配置（443 带 salamander、8443 为测试实例），协议参数：

```
hysteria2://HY2_PASSWORD_PLACEHOLDER@203.0.113.10:443/?sni=www.bing.com&insecure=1
  &obfs=salamander&obfs-password=OBFS_PASSWORD_PLACEHOLDER
```

Mac 侧节点 JSON 形态（`type: hysteria2`）：

```json
{"address":"203.0.113.10","port":443,"type":"hysteria2",
 "auth":"HY2_PASSWORD_PLACEHOLDER","serverName":"www.bing.com",
 "obfsPassword":"OBFS_PASSWORD_PLACEHOLDER","socksPort":10809,"httpPort":10810}
```

服务端故障处理记录：`config.yaml` 曾因两次 `sed` 插入产生重复键导致 systemd 启动失败，`awk '!seen[$0]++'` 去重后 active；`ignoreClientBandwidth: true` 是 `tx: 0` 的标准处置。

---

## 5. 最终方案：Cloudflare Tunnel

链路：`Mac → CF 边缘(443) → Tunnel → 服务器 cloudflared → localhost:8080 → 3x-ui VLESS-WS 入站 → 出口`

节点（Mac 端唯一在用）：

```
vless://00000000-0000-4000-8000-000000000000@sub.example.com:443
  ?encryption=none&security=tls&sni=sub.example.com&fp=chrome
  &type=ws&host=sub.example.com&path=%2Fws#LA-CF-WS
```

对应 `make-config.py` 分支（`transport: ws`）：

```json
"streamSettings": {
  "network": "ws",
  "security": "tls",
  "tlsSettings": {"serverName": "sub.example.com", "fingerprint": "chrome", "allowInsecure": false},
  "wsSettings": {"path": "/ws", "host": "sub.example.com"}
}
```

`flow` 必须为空——WS 不支持 `xtls-rprx-vision`。

### 验收数据（2026-12-08 09:38，校园网）

| 项 | 结果 |
|---|---|
| DNS `sub.example.com` | 198.51.100.20 / 198.51.100.21 |
| 根路径 | 404（隧道活着） |
| WS 升级 | `HTTP/1.1 101 Switching Protocols` |
| 出口 IP | 203.0.113.10（US/LAX，colo=LAX） |
| 生成 204 ×3 | 1.22 / 1.26 / 1.40 s |
| 10 MB 下载 | 2.34 s ≈ 34 Mbps（后一轮 4.28 MB/s） |
| 系统代理 | Enabled: Yes 127.0.0.1:10810 |
| Safari 实际流量 | 面板下行计数器 +0.9 MB，确认走代理 |

---

## 6. 复用命令

### 6.1 探活（注意 HTTP/2 陷阱）

```bash
dig +short A sub.example.com
curl -s -o /dev/null -w "%{http_code}\n" https://sub.example.com/          # 期望 404
curl -s -i --http1.1 -H "Connection: Upgrade" -H "Upgrade: websocket" \
  -H "Sec-WebSocket-Version: 13" -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
  https://sub.example.com/ws | head -1                                     # 期望 101
curl -x http://127.0.0.1:10810 https://api.ipify.org                    # 期望 203.0.113.10
```

> HTTP/2 不支持 `Upgrade` 头，不加 `--http1.1` 会得到 `HTTP/2 400`，容易误判隧道挂了。

### 6.2 链路体检脚本

`source/pathcheck.py`（仓库内）

```bash
python3 pathcheck.py 203.0.113.10 443
# 输出：ICMP 丢包率 / TCP 建连成功率与 P50 / TLS 握手成功率，最后给 verdict
```

判定线：丢包 <2% 且 TCP、TLS 全通 → 链路健康；丢包 <8% → 只能用 QUIC；其余 → 换 IP 或套 CDN。

### 6.3 面板/内核操作

```bash
curl -s -X POST http://127.0.0.1:2080/api/core  -d '{"action":"restart"}' -H 'Content-Type: application/json'
curl -s -X POST http://127.0.0.1:2080/api/proxy -d '{"action":"on"}'      -H 'Content-Type: application/json'
curl -s -X POST http://127.0.0.1:2080/api/node  -d '{"index":5}'
```

> 若 `api/status` 返回空、JSON 解析报 `Expecting value`，通常是上一轮 `/api/quit` 与 `open -a` 撞了 2080：
> `pkill -f "MacOS/Xary"` 后重新 `open -a ~/Applications/XaryNative.app`，等 8 秒再查。

---

## 7. 节点清单（`nodes.json`）

| 名称 | 地址:端口 | 协议 | 用途 |
|---|---|---|---|
| `LA-CF-WS` | sub.example.com:443 | VLESS + WS + TLS | **当前在用**，校园网/移动网首选 |
| `LA-REALITY-2053` | 203.0.113.10:2053 | VLESS + REALITY | TCP 直连备份，sid `000000000000` |
| `LA-REALITY` | 203.0.113.10:443 | VLESS + REALITY | 原始节点，sid `000000` |
| `LA-REALITY-22` | 203.0.113.10:22 | VLESS + REALITY | 端口绕行实验（22 端口曾被限速较低） |
| `LA-HY2-443` / `LA-HY2-8443` | 203.0.113.10:443/8443 | Hysteria2 | UDP 受限时作废，家宽可用 |

---

## 8. 明日可做

1. 给 `make-config.py` 加 XHTTP/H2 分支，规避 Xray 对 WS 的 `deprecated` 提示（当前已用顶层 `host` 消掉 header 告警）。
2. 面板节点列表支持按传输协议打标（WS/HY2/REALITY 已有 HY2 标记，可补齐 WS）。
3. 校园网若启用 IPv6，需在客户端加「禁用 IPv6」或在 `config.json` 关 `domainStrategy` 的 IPv6 优先，避免绕过代理。
4. Cloudflare Tunnel 的 `cloudflared` 建议加 `--protocol quic` 或 `http2` 显式指定，弱网下切换更平滑。

---

*归档生成时间：2026-12-08 09:41 (Asia/Shanghai)*

## 2026-12-15 更新：迁到新机 + 正式 Cloudflare 隧道

- 新机：`203.0.113.10`（RackNerd，Debian 12，root 口令已换，SSH key `~/.ssh/xary_vps`）。
- VPS 上：Xray 26.11.9（`/usr/local/bin/xray`，systemd `xray`），配置 `/usr/local/etc/xray/config.json`：
  - REALITY `0.0.0.0:443` 与 `0.0.0.0:2053`（x25519 新密钥、shortId `0000000000000000`、dest `www.cloudflare.com:443`、sni `www.cloudflare.com`）；
  - VLESS+WS `127.0.0.1:8080`，path `/ws`，供 cloudflared 回源。
- `cloudflared` 2026.12.0 以正式 tunnel token 安装为 systemd 服务，token 存在 `/etc/cloudflared/token`（600 root:root）；Public Hostname `sub.example.com → http://localhost:8080`；协议保持默认 QUIC（4 条 Registered tunnel connection），试过 http2 只有 1/8 成功已回退。
- Mac `nodes.json`：LA-REALITY(:443)、LA-REALITY-2053(:2053)、LA-CF-WS(sub.example.com:443, WS/TLS)；当前手动锁定在 LA-CF-WS。
- 手动锁定的节点不再会被自动选路自动解锁（`panel/server.py` 改动）。
- 说明：新机 REALITY 直连首包十几秒，校园网到 CF 也时好时坏（8/8 到 3/6 波动）；所以保持 pin，等 2053 连续稳定再比较。

## 2026-12-15 补充：新服务器切换记录

迁机与三端改动的完整记录见 [`server-migration-2026-12-15.zh-CN.md`](server-migration-2026-12-15.zh-CN.md)。

## 2026-12-16 更新：解除锁定，活跃节点改为 LA-REALITY-2053

- 状态更新，无代码改动：`nodes.json`、`settings.json`、面板与 v7 相同。
- 活跃节点从 `LA-CF-WS` 改为 `LA-REALITY-2053`（`203.0.113.10:2053`，REALITY，flow `xtls-rprx-vision`，
  SNI `www.cloudflare.com`）；`node.json` 与 `config.json` 同步更新，`pinned` 字段已清除。
- 原因：校园网 / 192.168.2.x 环境下 CF-WS 隧道超时；自动选路保持开启，REALITY-2053 实测延迟
  1.0–1.2 s，GPT TTFB 约 1.2–1.5 s。
- `mac/runtime/node.example.json` 模板随之改为 `LA-REALITY-2053` 且不再带 `pinned`；1.5.1 发布包
  的 `runtime/node.json` 由该模板生成。

## 2026-12-19 更新：XaryProxySync —— 让原版 ChatGPT 桌面端走 Xary

- 现象：Xary 的规则分流与 `LA-REALITY-2053` 正常，浏览器可代理；原版 ChatGPT 桌面端仍偶发直连超时，
  单轮日志出现 5 次模型输出重试后回退到 HTTP。原因是 ChatGPT 桌面端不读 macOS 系统代理，只看进程
  启动时的环境变量（Node 系 `fetch` 需 `NODE_USE_ENV_PROXY=1`）。
- 新增用户级 LaunchAgent `local.xary.proxy-sync`（`source/Sync.swift` → `XaryProxySync`）：每约 4 s 检查
  HTTP/HTTPS 系统代理为 `127.0.0.1:10810`、`xray.pid` 存活且可执行路径等于包内 `runtime/xray`、并且
  `lsof` 显示 10810 只有该 pid 监听；满足则 `launchctl setenv` 写入 `HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY`、
  `NODE_USE_ENV_PROXY=1`，不满足只撤销自己写过的值。已有同名变量不改写（`existing-<VAR>`）；
  每 60 s 复查监听者。
- 安装/检查/撤销：`system/install-sync.sh`（同版本复用、异版本停止）、`system/check-gpt.command`
  （只读，读 `~/.codex/logs_2.sqlite` 与 `~/Library/Logs/com.openai.codex` 最近 10 分钟统计）、
  `system/rollback-sync.command`（bootout + `--remove` + 归档到 `XaryProxySync.disabled-<时间>`）。
- 实测（一次短会话）：安装后 ⌘Q 退出 ChatGPT，从原图标重新打开，云端连接约 1.68 s 完成初始化；
  最初约 5 分钟日志里模型重试、HTTP 回退、云端连接错误均为 0。其它应用的普通 WebSocket 当天仍出现过
  直连超时。空闲窗口 0 重试不代表模型连接一定正常，需发消息后复查计数。
- 保留 v8 的规则分流、自动选路与当前节点 `LA-REALITY-2053`；未改服务器、未改 ChatGPT 本体、未改已装
  Xary 核心。


## 2026-12-19 更新：Windows 语音网络 —— 回环转发 + hosts + 证书状态规则

- 现象：ChatGPT 桌面端语音网络直连 `chatgpt.com` / `ab.chatgpt.com` 走不通；Windows 信任新证书前
  查 `c.pki.goog` / `i.pki.goog`，代理环境里直连拿到的是 HTML 页而不是 CRL，吊销检查静默失败。
- 新增 `win/scripts/skydive-relay.json`：六个 `dokodemo-door` 入站监听 `127.79.17.1:443`
  （chatgpt.com）、`127.79.17.2:443`（ab.chatgpt.com）、`127.79.17.3/.4` 的 80/443
  （c.pki.goog / i.pki.goog），经本机 HTTP 入站 `127.0.0.1:10810` 转发。纯 TCP 转发，不解密 TLS、
  不替换证书、不改浏览器设置。
- 新增 `voice-hosts.ps1`（提权写 hosts，两个标记块 `# Xary Voice PKI 20261219 begin` /
  `# Xary Skydive 20261219 begin`，冲突与重复检查、`hosts.bak-yyyy-MM-dd` 备份、监听者不是
  xray.exe 时拒绝写入）、`voice-pki.ps1`（把 `full:c.pki.goog`、`full:i.pki.goog` 走代理的规则放到
  三份 client 配置规则表第一位，`xray run -test -c stdin:` 预检，改前备份，重启主进程失败回滚，
  `-Undo` 撤销）、`voice-setup.ps1`（起转发、装 hosts、`curl --resolve` 经回环验证 HTTPS，
  `-TestOnly` / `-Undo`），以及 GBK 入口 `启用语音网络.cmd` / `还原语音网络.cmd`（撤销时先删 hosts、
  停转发，再撤规则）。
- `voice-pki.ps1` 的规则 `{"type":"field","domain":["full:c.pki.goog","full:i.pki.goog"],"outboundTag":"proxy"}`
  同时写进 `win/rules/rules.json` 首位与 `rules.yaml` 的 `proxy_cert` 节。
- 新增预置 `win/presets/client-tcp443.json`（REALITY/TCP 443）；`auto-nodes.json` 三个候选按 rank：
  tcp443(5) → tcp(10) → cf(40)。
- `auto-switch.ps1` 重写为以 ChatGPT 为探针：`chatgpt.com/robots.txt` 后接
  `codex-cloud-backend.chatgpt.com/`；两个都沉默才算输一轮，连输两轮进入切换，冷却 180 s；
  备用候选先在自己临时回环端口单独起内核验证两个目标；切前复测当前线路、切后再测新线路；
  全不过保留原进程。`-Watch` 在 hosts 块存在时保持转发进程。
- 实测（维护者 12-19 网络）：STUN 3/3、TCP 建立 5/5、`robots.txt` 200、`ab.chatgpt.com` 403、
  `/realtime/sd` 405、TLS 校验通过。macOS 侧未改动，仍为 1.6.0 的 `XaryProxySync` 方案。
- 去敏占位符：203.0.113.10、sub.example.com、UUID 全零、公钥/密码占位；本地测试后未改服务器与
  ChatGPT 本体。


## 2026-12-19 晚间：服务器 BBR —— 交替 A/B 与回滚归档

- 洛杉矶 VPS 为新连接启用 TCP BBR，队列保持 `fq_codel`，未重启 Xray、隧道或系统，未改动 v9 客户端、
  分流规则与历史包。启动配置写入并复核，未做重启验证。
- 同一 Mac、同一线路、同一节点（LA-REALITY-2053，规则分流）按 CUBIC、BBR、CUBIC、BBR 交替，
  每组串行三次，每种算法每项 6 个样本，只取成功样本中位数：ChatGPT 首页 HTML 4.40 s → 2.81 s
  （−36.2%），Google 首页 2.05 s → 2.08 s（+1.7%），256 KiB（Cloudflare）7.28 s → 2.84 s
  （−61.0%，完成数 5/6 → 6/6）；首字节中位 1.22 → 1.41 s。
- 分段检查：本机到 Wi-Fi 网关 15/15 有响应，平均 2.67 ms；国内镜像 1 MiB 经直连约 0.52–0.53 s；
  VPS 本机请求 Google / ChatGPT 首页约 0.14 / 0.24 s；VPS 到客户端部分连接存在重传，样本往返约 230 ms。
- BBR 后 Google 首页端口复测（每端口 4 次，新连接后复用同连接）：REALITY 443 新连接 2.27 s、
  复用 0.61 s；REALITY 2053 新连接 1.53 s、复用 0.54 s —— 维持 2053。
- 归档：`mac/system/linux/` 收录 `modules-load.d/90-xary-bbr.conf`、`sysctl.d/90-xary-bbr.conf`、
  `original.conf`（`net.ipv4.tcp_congestion_control = cubic`）与 `revert.sh`；服务器备份目录沿用
  部署时的 `/root/xary-tcp-v9-20261219/`。回滚脚本会把默认算法切回 CUBIC，并只移走仍与备份内容
  一致的两份启动配置。数据不代表模型生成速度。
