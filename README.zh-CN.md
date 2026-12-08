<p align="center">
  <img src="assets/banner.png" alt="Xary — 一个内核，两个系统" width="100%">
</p>

<p align="center">
  <a href="https://github.com/lvsun080403/xary/releases"><img alt="release" src="https://img.shields.io/github/v/release/lvsun080403/xary?color=5eead4"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/lvsun080403/xary?color=60a5fa"></a>
  <img alt="platform" src="https://img.shields.io/badge/platform-macOS%2013%2B%20%7C%20Windows%2010%2F11-fbbf24">
</p>

<p align="center">
  <a href="README.md">English</a> · <b>简体中文</b>
</p>

---

**Xary 把「内核、外壳、分流表」拆成三件互不绑定的东西。**

同一份节点描述、同一张 13 组分流表、同一组本地端口（socks5 `10809` / http `10810`），
macOS 用原生 AppKit 外壳带一块本地面板，Windows 用四个 `.bat` 加两个 `.ps1`。
换系统不用重新学一套配置，改一条规则不用重装整个客户端。

- 没有账号，没有订阅链接，没有遥测，仓库里没有任何一个可用节点。
- 面板只监听 `127.0.0.1:2080`，`config.json` 由 `node.json + 分流源` 生成，不手改。
- 内核二进制、`geoip.dat`、`geosite.dat`、整个 `v2rayN/` 不进 git（`v2rayN.exe` 单文件 101.9 MB），走 Release 附件。

## 为什么会有这个项目

我自己一台笔记本一台台式机共用一个节点。试过的客户端都把**分流表**做成了最不可移植的部分：
存在 GUI 里、升级内核就重生成、发出去之前没法 review。于是把规则提成一等公民：

| 文件 | 谁读它 | 作用 |
|---|---|---|
| [`win/rules/rules.yaml`](win/rules/rules.yaml) | 人 | 带注释的规则源 |
| [`win/rules/rules.json`](win/rules/rules.json) | `make-config.ps1` | 机器版，拼进 `config.json` |
| [`win/rules/routing-full.json`](win/rules/routing-full.json) | v2rayN 导入 | 完整 13 条 `RoutingItem` |
| [`mac/runtime/routing-source.json`](mac/runtime/routing-source.json) | `make-config.py` | macOS 侧同构规则 |

另一个原因是排障。握手在一台机器上通、另一台上不通时，你要的是内核 stdout、命中的规则、三段耗时，
而不是一个转圈动画。所以这个仓库把搭建当天的排障记录原样带上了：
[`docs/session-log.zh-CN.md`](docs/session-log.zh-CN.md) —— 13 个 Xray 26.11 的坑，
以及一次「问题根本不在软件，在运营商」的定位过程。

## 两个系统

| | macOS | Windows |
|---|---|---|
| 外壳 | Swift/AppKit 应用 + 菜单栏项 + WKWebView 面板 | `.bat` 启动器 + PowerShell 助手 |
| 控制面 | 本地面板 `http://127.0.0.1:2080` | 同一个面板（由包内 runtime 提供） |
| 内核 | Xray 26.11.9（arm64） | Xray 26.11.9（x64） |
| 附带 GUI | — | v2rayN 7.25.6（含 Xray / sing-box / mihomo 三内核） |
| 节点 | `runtime/node.json`、`nodes.json` | `scripts/node.json` |
| 分流 | `runtime/routing-source.json` → 生成 `config.json` | `rules/rules.yaml` + `rules.json` |
| 安装 | 拖进 `~/Applications`，清一次 quarantine | 解压即用，不写注册表 |

## 快速开始

### macOS

```bash
# 1. 从 Release 取去敏包，解压后放好
xattr -dr com.apple.quarantine ~/Applications/XaryNative.app
chmod +x ~/Applications/XaryNative.app/Contents/Resources/runtime/xray

# 2. 填节点（占位符是 TEST-NET / example.com，替换成你自己的）
$EDITOR ~/Applications/XaryNative.app/Contents/Resources/runtime/node.json
python3 ~/Applications/XaryNative.app/Contents/Resources/runtime/make-config.py

# 3. 打开
open ~/Applications/XaryNative.app
```

启动流程是确定的：外壳拉起 `panel/server.py`（`/usr/bin/python3`，仅标准库）→ 轮询
`GET /api/status` → 就绪后 `POST /api/core {"action":"start"}` → 打开面板。
面板启动内核前会先跑一次 `xray run -test`，看到 `Configuration OK` 才起进程，然后 `nc -z` 等 `10809` 就绪。

菜单栏项：显示面板 / 启动系统代理 / 关闭系统代理 / 重启内核 / 打开日志 / 退出。
**退出时会先 `POST /api/proxy off` 再 `POST /api/core stop`**，不会留下占着 `10809` 的孤儿进程。

系统代理走 `networksetup`，同时写 web / secure-web / socks 三项，并设置
`-setproxybypassdomains 127.0.0.1 localhost *.local 169.254/16 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12`。

### Windows

```
Xary\
├─ app\xray.exe                 内核
├─ rules\rules.yaml             规则（可读版）
├─ scripts\生成配置.bat          第一次：生成 node.json，再合成 config.json
├─ scripts\1-连接.bat            起内核 + 开系统代理
├─ scripts\2-断开.bat            只关代理，保留进程
├─ scripts\3-关闭节点.bat        杀内核 + 关代理
└─ v2rayN\v2rayN.exe            可选图形界面
```

双击 `生成配置.bat` → 记事本里填 `node.json` → 再双击一次 → 看到 `Configuration OK.` →
双击 `1-连接.bat`。`3-关闭节点.bat` 用 `taskkill /f /im xray.exe`，所以**只用一个前端**：
`v2rayN` 和 `1-连接.bat` 都会写 `HKCU\...\Internet Settings`，同时开会互相覆盖，表现为「连上了但网页打不开」。

### 面板

只监听回环地址，无鉴权（本机可用即信任边界）：

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/status` | 内核 PID、端口、系统代理状态、上下行累计、出口 IP/地区 |
| GET | `/api/log?n=60` | 尾部日志行 |
| GET | `/api/latency` | 对 `node.json` 的地址做 3 次 TCP 握手，取最小值（ms） |
| POST | `/api/core` | `{"action":"start"\|"stop"\|"restart"}`，起之前自动重建 config 并 `-test` |
| POST | `/api/proxy` | `{"action":"on"\|"off"}` |
| POST | `/api/mode` | `rule` / `global` / `direct`，写完重启内核 |
| POST | `/api/node` | `{"link":"vless://…"}` 追加，或 `{"index":n}` 切换；切换即重启 |
| POST | `/api/settings` | `{"ads":true,"cn_direct":true,"autostart":true}` |
| POST | `/api/node/delete` | `{"index":n}` |
| POST | `/api/quit` | 停内核 + 关代理 + 进程退出 |

流量数字来自 `xray api statsquery --server=127.0.0.1:10085`，出口信息来自
`curl -x http://127.0.0.1:10810 https://www.cloudflare.com/cdn-cgi/trace`（结果缓存 20 s）。

## 分流表

<p align="center"><img src="assets/routing.png" alt="一次请求的三个出口" width="100%"></p>

13 组，自上而下首条命中优先，兜底 `tcp,udp → proxy`：

| # | 组 | 去向 | 条数 |
|---|---|---|---|
| 1 | 阻断 UDP/443 | `block` | 1 |
| 2 | 广告域名 | `block` | 62 |
| 3 | Telegram + 流媒体解锁 | `proxy` | 32 |
| 4 | AI 站点（OpenAI / Claude / Gemini / Cursor…） | `proxy` | 24 |
| 5 | Google | `proxy` | 1 |
| 6 | 局域网 IP / 域名 | `direct` | 2 |
| 7 | 中国公共 DNS（IP / 域名） | `direct` | 40 |
| 8 | 国内流媒体（B 站 / 爱奇艺 / 优酷 / 抖音…） | `direct` | 33 |
| 9 | 游戏平台 + 下载 CDN | `direct` | 26 |
| 10 | 其余国内（geoip + geosite 双判定） | `direct` | 2 |

**为什么第一条就断 UDP/443**：QUIC 在丢包链路上失败是静默的 —— 浏览器选了 HTTP/3，
页面就是打不开，而 TCP 本来能通。先断掉，逼它回落到 TCP。
这一条在移动网络的 443 抑制场景里救过一次现场，见 session log。

面板上的两个开关按 `Remarks` 关键字过滤规则：`广告` 命中第 2 组，
`中国` / `国内` 命中第 6–10 组，所以关掉「国内直连」= 全部走代理。

## 实测（不是宣传数字）

校园网、笔记本 → 洛杉矶节点、Cloudflare Tunnel 链路，2026-12-08 09:38：

| 项目 | 结果 |
|---|---|
| DNS | `198.51.100.20/21`，两个解析器 |
| 根路径 | `404`（正常，Tunnel 只代理一条路径） |
| WS 升级 | `101 Switching Protocols` |
| 出口 | US / LAX，RTT ≈ 70 ms |
| `generate_204` ×3 | 1.22 s / 1.26 s / 1.40 s |
| 10 MB 下载 | 2.34 s ≈ 34 Mbps |
| 第二轮 | 4.28 MB/s |

延迟很难看，而且是故意贴出来的：同一份配置在电信出口的 Windows 上稳定 70 ms，
换到移动 CMNET 出口的 Mac 上就成了上面这组数。差异不在 Xary，也不在 REALITY 参数。

> 非软件 / 非 MTU / 非客户端实现 / 非 REALITY 参数 —— 差异在运营商：
> Windows 出口电信 `218.107.x.x` 稳定；Mac 出口移动 CMNET `112.48.x.x`
> 对 443、2053 的大包有抑制。

只贴跑得好的那次，下一个人遇到烂线路就没有对照组。

## 仓库结构

```
xary/
├─ mac/
│  ├─ source/        main.swift · pathcheck.py · bench_node.py
│  ├─ runtime/       make-config.py · panel/{server.py,index.html} · *.json · *.sh
│  └─ build-app.sh   用 source + runtime 组装 XaryNative.app
├─ win/
│  ├─ scripts/       *.bat（GBK）· make-config.ps1 · switch-proxy.ps1 · node.example.json
│  └─ rules/         rules.yaml · rules.json · routing-full.json
├─ docs/
│  ├─ architecture.md
│  ├─ routing.md
│  ├─ troubleshooting.md
│  ├─ desensitization.md
│  └─ session-log.zh-CN.md
└─ assets/           banner.png · routing.png · gen_banner.py
```

## 这玩意儿不是什么

- 不是订阅管理器。一次一个分享链接（`POST /api/node {"link":"vless://…"}`），没有节点池、没有规则自动更新、没有远端配置。
- 不是开箱安装包。macOS 应用未签名，quarantine 要自己清；Windows 解压即用但不写注册表，也就没有「开机自启」以外的系统集成。
- 不是跑分选手。上面的数字是一条线路、一天、一种网络，而且写清楚了。
- 没做完。`make-config.ps1` 仍然硬编码 `tcp + reality`，VLESS-WS 节点目前得手改 `config.json`；`switch-proxy.ps1` 的 `ProxyOverride` 只有 `<local>`，开系统代理后面板会超时（面板在 `127.0.0.1`，实际不受影响，但服务器 IP 会被绕进代理）。这些都列在路线图里，而不是藏起来。

仓库里全部是占位数据（`203.0.113.10`、`sub.example.com`、`00000000-0000-4000-8000-000000000000`），
没有任何可用端点或凭据。替换表和「命中数 = 0」的核对过程见
[`docs/desensitization.md`](docs/desensitization.md)。

## 路线图

- [x] 两个系统共用一套节点结构与生成式 `config.json`
- [x] 面板 API + 菜单栏外壳 + 干净退出
- [x] 13 组分流表与内核解耦
- [ ] 单一规则生成器：`rules.yaml` → `rules.json` + `routing-source.json` + v2rayN 导出
- [ ] `make-config.ps1` 补 VLESS-WS / hysteria2 分支
- [ ] `switch-proxy.ps1` 默认绕过服务器 IP 与面板域名
- [ ] macOS 通用二进制（现在 `xray` 只有 arm64）
- [ ] Homebrew cask + 签名公证
- [ ] 延迟页改成最近 100 次探测的曲线，而不是一个数

## License

MIT © 2026 lvsun080403 — 见 [LICENSE](LICENSE)。
