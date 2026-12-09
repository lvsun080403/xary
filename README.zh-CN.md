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
macOS 用原生 AppKit 外壳带一块本地面板，Windows 用六个 `.bat` 加三个 `.ps1`。
换系统不用重新学一套配置，改一条规则不用重装整个客户端。

- 没有账号，没有订阅链接，没有遥测，仓库里没有任何一个可用节点。
- 面板只监听 `127.0.0.1:2080`，`config.json` 由 `node.json + 分流源` 生成，不手改。
- 内核二进制、`geoip.dat`、`geosite.dat`、整个 `v2rayN/` 不进 git（`v2rayN.exe` 单文件 101.9 MB），走 Release 附件。

<p align="center"><img src="assets/panel.png" alt="macOS 面板：连接状态、带延迟徽标的节点列表、分流开关、规则命中计数、实时日志" width="100%"></p>
<p align="center"><sub>1.1.0 的面板：每节点握手延迟、自动选路日志、规则命中计数。图为占位数据合成。</sub></p>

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
| 节点 | `runtime/node.json`、`nodes.json` | `scripts/node.json`、`scripts/auto-nodes.json` |
| 分流 | `runtime/routing-source.json` → 生成 `config.json` | `rules/rules.yaml` + `rules.json` |
| 自动选路 | 面板内 `auto_route_tick()`，15 s 一轮 | `scripts/auto-switch.ps1`，60 s 一轮 |
| 延迟 | 每节点 TCP 握手 ×3，缓存 20 s | 同一套探测，`-Status` 直接看 |
| 开机自启 | `mac/system/com.xary.app.plist`（LaunchAgent） | 启动文件夹快捷方式 |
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
├─ presets\client-tcp.json      自动切换的两个候选（REALITY/TCP 与 VLESS/WS，占位符待替换）
├─ presets\client-cf.json
├─ rules\rules.yaml             规则（可读版）
├─ scripts\生成配置.bat          第一次：生成 node.json，再合成 config.json
├─ scripts\1-连接.bat            起内核 + 开系统代理
├─ scripts\2-断开.bat            只关代理，保留进程
├─ scripts\3-关闭节点.bat        杀内核 + 关代理
├─ scripts\5-自动切换.bat        健康检查循环，持续不健康才换节点
├─ scripts\6-节点状态.bat        节点表：TCP 延迟 + 当前出口 IP
└─ v2rayN\v2rayN.exe            可选图形界面
```

双击 `生成配置.bat` → 记事本里填 `node.json` → 再双击一次 → 看到 `Configuration OK.` →
双击 `1-连接.bat`。`3-关闭节点.bat` 用 `taskkill /f /im xray.exe`，所以**只用一个前端**：
`v2rayN` 和 `1-连接.bat` 都会写 `HKCU\...\Internet Settings`，同时开会互相覆盖，表现为「连上了但网页打不开」。

想要窗口而不是 `.bat`？[docs/v2rayn.md](docs/v2rayn.md) 写了完整图形界面路线：用哪个 v2rayN 版本、
为什么只有它的 Xray 内核能跑 REALITY、以及把 `win/policies/v2rayn-routing.json` 导进去让 GUI
执行同一套分流策略。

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
| POST | `/api/settings` | `{"ads":true,"cn_direct":true,"autostart":true,"auto_route":true}`；`auto_route` 打开会顺手解掉手动锁 |
| POST | `/api/node/delete` | `{"index":n}` |
| POST | `/api/quit` | 停内核 + 关代理 + 进程退出 |

流量数字来自 `xray api statsquery --server=127.0.0.1:10085`，出口信息来自
`curl -x http://127.0.0.1:10810 https://www.cloudflare.com/cdn-cgi/trace`（结果缓存 20 s）。

## 自动选路

隧道"起着"不等于"能用"。两边都不看进程列表，而是**经代理本身**打一次
`GET /generate_204`：只有失败扛过第二次复核才换节点。

```mermaid
stateDiagram-v2
    [*] --> 健康
    健康 --> 可疑: 探测 > 2.8 s 或超时
    可疑 --> 健康: 5 s 后复探正常
    可疑 --> 切换: 复探仍不正常
    切换 --> 健康: 候选可用，解除锁定
    切换 --> 健康: 全都不行，保持原节点，稍后再试
    健康 --> 已锁定: 手动点了某个节点
    已锁定 --> 健康: 重新打开自动选路（自动解锁）
```

| | macOS 面板 | Windows `auto-switch.ps1` |
|---|---|---|
| 探测间隔 | 15 s（`AUTO_INTERVAL`） | 60 s（`-Interval`） |
| 不健康阈值 | 2.8 s（`AUTO_FAIL_TT`） | 8 s（`-FailTT`，REALITY 握手本身 5–6 s） |
| 抖动抑制 | 5 s 后复探一次 | 同 |
| 切换冷却 | 120 s | 120 s |
| 候选顺序 | `_rank()`：tcp:2053 → tcp:443 → tcp:22 → ws → hysteria2 | `auto-nodes.json` 里的 `rank` |
| 手动指定 | 写 `node.json` 的 `pinned: true` | `-Pin tcp` / `-Unpin` |
| 锁定看门狗 | 连续 3 次探测失败（≈45 s）自动解锁 | 无（`-Pin` 需手动解除） |
| 死协议跳过 | `settings.skip_hysteria`：候选剔除 hy2 | `auto-nodes.json` 的 `rank` |
| 审计 | 面板显示最近 6 行 + `panel.log` | `auto.log`，每个决策一行 |

锁定是一种网络不一定会兑现的承诺。被锁的节点每轮仍会探一次，连续三次失败就自动解锁，
而不是让一个已经死掉的端点拖住整台机器。故障切换默认还会跳过 hysteria2（`settings.skip_hysteria`）：
它的 TCP 端口在 QUIC 数据面被限成 0 字节时照样能握手，正是"探测会说谎、切换会白等几分钟"的那类情况。

每次决策都落一行原因——"它自己换了节点"是网络里最难查的一句话：

```
2026-12-08 14:03:15  [auto] 不健康 cf（3.41s，连续 1 次）
2026-12-08 14:03:20  [auto] 二次探测恢复 1.34s，不切换
2026-12-08 14:41:02  [auto] 二次探测仍不健康（超时）
2026-12-08 14:41:04  [auto] 已切换到 reality-tcp，1.22s
```

每节点握手延迟也是同一套探测（TCP connect ×3 取最小，缓存 20 s），节点卡片上直接显示：
450 ms 以下绿、750 ms 以下黄、其余红；hysteria2 显示 `UDP`，因为用 TCP 去测 QUIC 端口是自欺欺人。

Windows 侧用法：

```powershell
.\scripts\auto-switch.ps1 -Status        # 节点表：TCP 延迟 + 当前出口 IP
.\scripts\auto-switch.ps1 -Once          # 跑一轮，不健康就切
.\scripts\auto-switch.ps1 -Watch         # 常驻，60 s 一轮
.\scripts\auto-switch.ps1 -Force cf      # 立刻切到 cf
.\scripts\auto-switch.ps1 -Pin cf        # 锁定，自动切换跳过
```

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
> Windows 出口电信 `198.51.100.61` 稳定；Mac 出口移动 CMNET `198.51.100.62`
> 对 443、2053 的大包有抑制。

只贴跑得好的那次，下一个人遇到烂线路就没有对照组。

## 仓库结构

```
xary/
├─ mac/
│  ├─ source/        main.swift · pathcheck.py · bench_node.py
│  ├─ runtime/       make-config.py · panel/{server.py,index.html} · *.json · *.sh
│  ├─ system/        com.xary.app.plist · com.yg.rule-server.plist（LaunchAgent）
│  └─ build-app.sh   用 source + runtime 组装 XaryNative.app
├─ win/
│  ├─ scripts/       *.bat（GBK）· make-config.ps1 · switch-proxy.ps1 · auto-switch.ps1 · auto-nodes.json
│  ├─ presets/       client-tcp.json · client-cf.json —— 自动切换轮换的候选
│  ├─ policies/      routing-direct.json · deepseek-proxyoverride.reg —— 「让这个应用不走隧道」
│  └─ rules/         rules.yaml · rules.json · routing-full.json
├─ docs/
│  ├─ architecture.md
│  ├─ routing.md
│  ├─ troubleshooting.md
│  ├─ desensitization.md
│  └─ session-log.zh-CN.md
└─ assets/           banner.png · panel.png · routing.png · gen_banner.py · gen_panel.py
```

## 这玩意儿不是什么

- 不是订阅管理器。一次一个分享链接（`POST /api/node {"link":"vless://…"}`），没有节点池、没有规则自动更新、没有远端配置。
- 不是开箱安装包。macOS 应用未签名，quarantine 要自己清；Windows 解压即用但不写注册表，也就没有「开机自启」以外的系统集成。
- 不是跑分选手。上面的数字是一条线路、一天、一种网络，而且写清楚了。
- 不是故障转移集群。自动选路只体检**本机**这几份配置，不监控机群，也不会凭空造出一个你没写过的节点。\n- 没做完。`make-config.ps1` 仍然硬编码 `tcp + reality`，VLESS-WS 节点走 `presets/client-cf.json` 这条手工路径。这些都列在路线图里，而不是藏起来。

仓库里全部是占位数据（`203.0.113.10`、`sub.example.com`、`00000000-0000-4000-8000-000000000000`），
没有任何可用端点或凭据。替换表和「命中数 = 0」的核对过程见
[`docs/desensitization.md`](docs/desensitization.md)。

## 路线图

- [x] 两个系统共用一套节点结构与生成式 `config.json`
- [x] 面板 API + 菜单栏外壳 + 干净退出
- [x] 13 组分流表与内核解耦
- [x] 自动选路：抖动抑制、冷却、审计日志（面板 + `auto-switch.ps1`）
- [x] 每节点握手延迟，UDP 节点单独标注
- [x] `switch-proxy.ps1` 默认绕过服务器 IP 与面板域名
- [x] 预编译 app 指定 `macosx13.0`，不再被更高 SDK 的 `minos` 拦住
- [ ] 单一规则生成器：`rules.yaml` → `rules.json` + `routing-source.json` + v2rayN 导出
- [ ] `make-config.ps1` 补 VLESS-WS / hysteria2 分支
- [ ] 两端共用同一个 `auto-nodes.json` 结构
- [ ] macOS 通用二进制（现在 `xray` 只有 arm64）
- [ ] Homebrew cask + 签名公证
- [ ] 延迟页改成最近 100 次探测的曲线，而不是一个数

## License

MIT © 2026 lvsun080403 — 见 [LICENSE](LICENSE)。
