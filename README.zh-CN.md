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

同一份节点描述、同一张按归属地判断的分流表、同一组本地端口（socks5 `10809` / http `10810`），
macOS 用原生 AppKit 外壳带一块本地面板，Windows 用一个 PowerShell 5.1 统一部署入口；
WebSocket 备用线路会实测 Cloudflare 入口，而不是拿到哪个 DNS 答案就用哪个。
连接不稳时，macOS 面板会更快复测、优先给同一个节点换一个入口；Windows 守护则同时看上、下行是否变慢。
换系统不用重新学一套配置，改一条规则不用重装整个客户端。

- 没有账号，没有订阅链接，没有遥测，仓库里没有任何一个可用节点。
- 面板只监听 `127.0.0.1:2080`，`config.json` 由 `node.json + 分流源` 生成，不手改。
- 内核二进制、`geoip.dat`、`geosite.dat`、整个 `v2rayN/` 不进 git（`v2rayN.exe` 单文件 101.9 MB），走 Release 附件。

<p align="center"><img src="assets/panel.png" alt="macOS 面板：连接状态、带延迟徽标的节点列表、分流开关、规则命中计数、实时日志" width="100%"></p>
<p align="center"><sub>1.5.0 面板布局：每节点握手延迟、自动选路状态、规则命中计数。图为占位数据合成。</sub></p>

## 为什么会有这个项目

我自己一台笔记本一台台式机共用一个节点。试过的客户端都把**分流表**做成了最不可移植的部分：
存在 GUI 里、升级内核就重生成、发出去之前没法 review。于是把规则提成一等公民：

| 文件 | 谁读它 | 作用 |
|---|---|---|
| [`win/rules/rules.yaml`](win/rules/rules.yaml) | 人 | 带注释的规则源 |
| [`win/rules/rules.json`](win/rules/rules.json) | `make-config.ps1` | 机器版，拼进 `config.json` |
| [`mac/runtime/routing-source.json`](mac/runtime/routing-source.json) | `make-config.py` | macOS 侧同构规则 |

另一个原因是排障。握手在一台机器上通、另一台上不通时，你要的是内核 stdout、命中的规则、三段耗时，
而不是一个转圈动画。所以这个仓库把搭建当天的排障记录原样带上了：
[`docs/session-log.zh-CN.md`](docs/session-log.zh-CN.md) —— 13 个 Xray 26.11 的坑，
以及一次「问题根本不在软件，在运营商」的定位过程。

## 两个系统

| | macOS | Windows |
|---|---|---|
| 外壳 | Swift/AppKit 应用 + 菜单栏项 + WKWebView 面板；可选 ChatGPT Relay（2.0.0） | 便携 PowerShell 5.1 统一部署 + `.cmd`/`.bat` 入口 |
| 控制面 | 本地面板 `http://127.0.0.1:2080` | 同一个面板（由包内 runtime 提供） |
| 内核 | Xray 26.11.9（arm64） | Xray 26.11.9（x64） |
| 附带 GUI | — | 仅维护者私有完整构建附带可选 v2rayN 7.25.6；公开模板只带固定版本的 Xray 内核 |
| 节点 | `runtime/node.json`、`nodes.json` | `win/scripts/node.example.json` → 你本地的 `node.json` |
| 分流 | `runtime/routing-source.json` → 生成 `config.json` | `rules/rules.yaml` + `rules.json` |
| 自动选路 | 面板内 `auto_route_tick()`：平常 15 s 一轮，失败时前两轮约 5 s 重试，连接重置突发可提前复测（2.2.0） | `scripts/auto-switch.ps1`：60 s 健康轮次，加上识别上传/下载变慢的切换（2.2.0） |
| 延迟 | 每节点 TCP 握手 ×3，由后台缓存供面板读取 | 同一套探测，`-Status` 直接看 |
| 开机自启 | `mac/system/com.xary.app.plist`（LaunchAgent） | 仅统一部署创建启动文件夹快捷方式 |
| 登录环境同步 | `XaryProxySync` LaunchAgent：给 ChatGPT 桌面端注入代理变量（`docs/chatgpt-env-sync.md`） | — |
| 本机 ChatGPT Relay（2.0.0） | 可选、本地签名的 Apple silicon 中继，只把 `chatgpt.com:443` 引到回环；独立的暂停/恢复/卸载流程（`docs/xary-relay.md`） | — |
| 语音网络（1.7.0） | — | 回环 HTTPS 转发 + 四条精确 `hosts` + 证书状态分流规则（`docs/win-voice-network.md`） |
| Codex 中继（1.9.0） | 只读重连诊断 `mac/Mac-Codex-check.sh` | 守护看管的两个回环转发，对应 Codex 的两个后端域名（`docs/codex-relay.md`） |
| 统一 Windows 部署（2.0.0，2.2.0 更新） | — | 一个计划/检查/状态/还原流程，管理七份配置、四种内核角色、九个回环监听；2.2.0 增加双向传输感知切换与测速入口（`docs/win-unified-setup.md`） |
| 自适应 Cloudflare 入口（2.1.0） | 可选：为允许的 WS 节点探测缓存/DNS/种子入口，验证 TLS+WS，选最快可用地址 | 并行握手探测、小批真实线路验收、缓存/DNS 回退、网络变化或一键刷新（`docs/cf-edge.md`） |
| 连接恢复（2.2.0） | 重置突发提前复测；同节点先试新入口；合格备选按一次性合成上传耗时排序；换线后约 90 s 从本机日志计数复查工作流量（`docs/connection-recovery.md`） | 约每 30 分钟一组合成 279 KiB 上传 / 512 KiB 下载；同方向连续两轮变慢才评估；验证后切换，失败回退，切后审计 |
| 服务器侧 BBR（1.8.0） | 可选，仅 Linux —— `mac/system/linux/` 回滚套件（`docs/network-2026-12-19.zh-CN.md`） | 同左 |
| 安装（2.0.0） | 拖进 `~/Applications`，清一次 quarantine；中继另走授权安装 | 解压到固定文件夹，统一入口；无需 MSI、服务、TUN 或管理员常驻 |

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

每次开关都会把状态写进 `settings.json`，面板启动时按它恢复。没有这一步时，重启 App 会把浏览器
悄悄切回直连、而内核还在跑 —— 症状是「代理坏了」，直到你去看 `networksetup -getwebproxy`。
同一个文件还存着广告拦截、国内直连、自动选路三个开关，所以面板总是回到你离开时的状态。

#### 可选：让 ChatGPT 桌面端用上 Xary（macOS 登录环境同步）

原版 ChatGPT 桌面端不读 macOS 系统代理，它只看自己启动时的环境变量。`XaryProxySync`（1.6.0 起随 macOS 包提供）
是一个用户级 LaunchAgent：Xary 系统代理开启、且包内 `xray` 正在监听 `127.0.0.1:10810` 时，它用
`launchctl setenv` 把 `HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY`、`NODE_USE_ENV_PROXY` 写进当前 GUI 登录会话；
Xary 系统代理关闭时只撤销它自己设置的值。

```bash
bash system/install-sync.sh       # 在解压的 macOS 包里执行
system/check-gpt.command          # 只读检查：四个变量、ChatGPT 进程环境、最近 10 分钟重试计数
# 用 ⌘Q 完全退出 ChatGPT，再从原图标重新打开
system/rollback-sync.command      # 撤销服务并归档
```

不改写已有的同名变量、不动 Xary 的系统代理和分流、不修改 ChatGPT 本体。原理、状态机与一次实测见
[`docs/chatgpt-env-sync.md`](docs/chatgpt-env-sync.md)。

### Windows

2.2.0 起 Windows 包在根目录保留七个启动器，旁边是自包含的 `win\` 运行时。请整包解压，
不要只拷某一个 `.cmd`，也不要把 `win\` 里的文件摊平到根目录。

```text
Xary-2.2.0\
├─ 部署前检查.cmd     只读预检：原始文件哈希、xray -test、运行角色、端口与 hosts
├─ 一键部署.cmd       校验、保存部署记录、启动内核/中继、检查端口、再开系统代理
├─ 连接检查.cmd       只读状态：系统代理、出口 IP/Cloudflare 节点、节点健康
├─ 双向传输检查.cmd   合成双向测速：279 KiB 上传、512 KiB 下载
├─ 上传检查.cmd       兼容入口，实际执行同一双向检查
├─ 刷新CF入口.cmd     按需重测 Cloudflare 候选，更新已验证的备用运行副本
├─ 一键还原.cmd       只撤销本次统一部署创建的内容，保留无关设置
├─ win\
│  ├─ xary-setup.ps1 · xary-hosts.ps1 · cf-edge.ps1 · auto-switch.ps1   部署实现与守护
│  ├─ client-tcp443.json · client-tcp.json · client-cf.json              主路由候选
│  ├─ cf-runtime\client-cf.json · cf-edge.json · cf-seeds.json           已验证副本、缓存、种子
│  ├─ skydive-relay.json · durable-relay.json · codex-executor-relay.json
│  ├─ geoip.dat · geosite.dat · rules\ · v2rayN\bin\xray\xray.exe       规则数据与固定内核
│  └─ deploy.json · make-config.ps1 · node.example.json · *.ps1 · *.cmd  清单与其余脚本
├─ docs\ · assets\ · README.md · README.zh-CN.md · LICENSE · CHANGELOG.md · VERSION
```

**公开 Release 是去敏审阅包，不是可直接安装的成品。** Windows 的 `deploy.json` 写明
`installable: false`，`xary-setup.ps1` 还钉住清单原始字节的摘要，因此会明确拒绝部署。要自用，
请在自己的私有完整构建里填入节点凭据、重新生成清单和钉值；**不要把完整包上传**。

公开的 Windows 压缩包保留审阅布局所需的脚本、固定版本内核与规则数据；可选的 v2rayN GUI、GUI 运行状态、过时的 `app/` 副本和 `auto-pin.json` 不随包发布，能直接安装的仍只有维护者私有完整构建。仓库按 `win/scripts`、`win/presets`、`win/launchers` 分类；Release 解压后平铺在 `win\`，才是启动器寻找的布局。

自用完整包首次部署：退出别的代理前端，只选一个入口，先双击 `部署前检查.cmd`，再双击
`一键部署.cmd`（在 UAC 中允许它写带标记的 `hosts`）。`连接检查.cmd` 查看状态，
`双向传输检查.cmd` 经本机代理实测一次合成上传和下载；还原用 `一键还原.cmd`。
`刷新CF入口.cmd` 只重测备用 Cloudflare 线路，健康的主节点不会被它换掉。旧的语音、同步转发
入口保留为兼容别名，不能绕过统一计划。部署计划先写入
`%APPDATA%\dsh-proxy\xary-unified-31b.json`：清单拒绝未知或手改文件，失败时恢复记录的旧状态，
还原只处理它管理的对象。细节、测试边界见 [`docs/win-unified-setup.md`](docs/win-unified-setup.md)。

## Windows 统一部署（2.0.0，2.2.0 更新）

一个 PowerShell 5.1 入口替代零散启动脚本，仍然不需要安装器、常驻服务、TUN 或 .NET：
包内 `xray.exe`、系统 `curl.exe` 与 CIM 足够。2.1.0 把 Cloudflare 入口实测与手动刷新加进同一计划；
2.2.0 让守护识别上、下行变慢，并在切换前验证候选、切换后复查和必要时回退。
首次部署先验证七份配置（主路由三份、已验证的 CF 运行副本一份、回环转发三份），
再启动系统代理、语音、Codex 后台与执行器角色；九个本地监听各自核对归属进程。代理绕过项包含
回环、局域网、节点地址与必要服务域；hosts 只增删独特标记行并先备份；既有未知项、冲突映射或
未经授权的更改会被拒绝，不会静默覆盖。守护通过命名互斥量保证单实例，不杀无关内核进程。

2.2.0 的守护行为集中在“什么时候值得换线”：

- 正常约每 30 分钟做一次合成双向传输检查：经本机 HTTP 入站上传 279 KiB、下载 512 KiB。
  正常全天约 37 MiB，额外复测和普通健康探测另计。上传达到 8 秒记上传慢；下载达到 8 秒还要
  首页耗时达到 9 秒才记下载慢；下载已开始但超时按不完整处理。
- 同一方向连续两轮慢才开始评估备用。先在临时端口验证其他 CF 入口，再试 2053 和 443；候选
  必须在变慢方向低于 6 秒且比原来好约 30%，主代理在验证期间不停止。切前确认原线路仍未恢复、
  网络与配置未变、进程与手动锁定未变；切换冷却 300 秒，失败时尝试回退。正式切换仍可能造成
  短时重连，验证备用并不等于无缝切换。
- 守护同时检查 ChatGPT 与 Codex，Work 服务第一次无响应时再试云环境；没有可用网关时暂停
  自动切换。完全失联时走独立健康检查，允许测速服务自身无响应时仍凭其他检查恢复基本访问。
- 根入口新增 `双向传输检查.cmd`，旧 `上传检查.cmd` 执行同一双向检查。安装状态写入
  `xary-unified-31b.json`，线路状态写入 `auto-route-31b.json`；升级旧脚本时只重载守护，
  复用已经健康的进程，保留既有系统代理与绕过项。手动 `刷新CF入口.cmd` 刷新的是磁盘候选，
  不能据此断言当前进程已经换线。

公开包中的 `deploy.json` 是 `installable: false`，所以哈希/引擎/权限/映射/端口静态检查可以通过，
真正写入会被明确拒绝。上游报告验证了预检、状态、隔离升级、重复部署、pin 保留、回滚、UAC 拒绝与
映射冲突等路径；它没有代替你的实机重启、真实登录或正文速度验收。完整说明、角色矩阵和限制：
[`docs/win-unified-setup.md`](docs/win-unified-setup.md)。

## Windows：Cloudflare 备用入口自动选择（2.1.0）

WebSocket 备用线路只有在**当前网络**能到达它的 Cloudflare 入口时才有用。以前 `LA-CF-WS` 直接用
DNS 返回的第一个地址；2.1.0 不碰其他线路，只让这个预设把入口当作待测量对象：

1. 汇总候选：上次验证通过的缓存、当前 DNS 的 A 记录、随包种子；只留公网 IPv4、去重、最多 14 个。
2. 并行验证 TCP、TLS 主机名与证书链、WebSocket 升级 `101 Switching Protocols` 及期望的
   `Sec-WebSocket-Accept`，不关闭证书校验。
3. 握手通过的地址按耗时排序，用包内真实内核成批实测，每批至多 3 个，只在有界时间内开启新批。
   整页 ChatGPT 首页必须完整下载并返回 200；API 的 401/403/404 只能说明 HTTP 可达，不能代替整页验收；
   同时核对出口地址。
4. 第一个全部通过的最快入口写入 `cf-edge.json` 的校验字段与 `cf-runtime\client-cf.json`；
   全部失败则保留上一份有效副本。固定候选都不通时，再用普通 DNS 模式走同一套实际代理验收。

生成的备用运行副本保留原域名、SNI 与路径：主域 `chatgpt.com` 走不复用连接的 `chatgpt-remote`；
Codex 后端、执行器和 `ws` 子域继续走原 `proxy`；其余 ChatGPT 子域走 `chatgpt-cf`（mux 并发 4）。
守护约每 60 秒仅在内存比较活动 IPv4、默认网关和接口组合，变化或掉线恢复后重测（180 秒冷却，
失败 15 分钟重试）；也可以双击 `刷新CF入口.cmd` 立即重测。主节点健康时不会因刷新主动换线。

原理、缓存契约、回退与证据边界见 [docs/cf-edge.md](docs/cf-edge.md) 和上游原始记录
[docs/windows-cf-2026-12-30-c.zh-CN.md](docs/windows-cf-2026-12-30-c.zh-CN.md)。实测记录来自
维护者私有完整构建的单次现场观察与隔离模拟，不是全天稳定性、模型生成速度或远程会话媒体的保证。

## macOS 本机 ChatGPT 中继（2.0.0，可选）

有的桌面端不读系统代理。`XaryProxySync` 解决环境变量；新增的可选 **Xary ChatGPT Relay 1.0.0**
解决仍直连本机的 `chatgpt.com:443`：用临时的分域 DNS 回答只把主域名引到回环，再以普通 TCP
转给本机 Xary HTTP 入站，由你的规则决定真实出口。子域名仍走正常 DNS；**不解密 TLS、不安装或
替换证书、不抓包、不改 hosts**，应用原来的公钥证书验证不变。

中继组件在 [`mac/system/relay/`](mac/system/relay/README.md)，macOS 附件只面向 Apple silicon、
macOS 14+。C 工作进程降权，小型 Objective-C 管理进程负责激活期间的分域解析；二进制本地 ad-hoc
签名、未公证，是需管理员明确授权的可选件。先读 [`docs/xary-relay.md`](docs/xary-relay.md)。

```bash
cd ~/Downloads/Xary-mac-2.2.0/system/relay
shasum -a 256 -c relay-manifest.txt
./01-Install.command     # 按提示授权；安装系统 LaunchDaemon
./02-Check.command       # 只读：内核、系统代理、分域解析、中继状态
./03-Pause.command       # 暂时恢复普通 DNS
./04-Resume.command      # 恢复中继
./05-Uninstall.command   # 停止并移除中继；只删 zip 不会卸载
```

**范围与证据。** 中继激活时，全机通过系统解析器访问 `chatgpt.com` 的程序都会受这个临时答案影响；
它依赖 Xary 核心与系统 HTTP/HTTPS 代理在运行，缺任一项会明确进入非活动状态。上游完整包在
macOS 27.3 做过功能与隐私边界检查；这不是受控速度基准，也不能证明远程会话正文或模型速度已修复。
状态表与限制见 [`docs/xary-relay.md`](docs/xary-relay.md)。

## 配套项目：`dot-codex-local`

独立的 [`dot-codex-local`](https://github.com/lvsun080403/dot-codex-local) 技能让笔记本上的 AI
代理把用户明确授权、已经写好的指令交给自控 Windows 主机上的官方 Codex 桌面 CLI。它不改账号、
代理或锁屏状态，本地保存回执，队列状态存疑时拒绝猜测重发。

机器换了地址——VPS 迁移、重装系统、拿到新的 `/29`？[docs/rotate-ip.md](docs/rotate-ip.md)

地址还在、但某个运营商的入站全断？[docs/ip-filtered.md](docs/ip-filtered.md) 有取证方法和能换来新 IP 的工单。
是按顺序排好的清单：先 DNS，再服务器证书，最后客户端，以及旧 IP 还藏在哪五个文件里。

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

隧道"起着"不等于"能用"。macOS 面板**经代理本身**并行探测三个互不依赖的目标——
`gstatic.com/generate_204`、`cp.cloudflare.com/generate_204`、`api.openai.com/v1/models`
（返回 401 也算通了）——至少两个通、或唯一通的那个 ≤ 2.5 s，才算健康。候选节点还要再连续通过
两轮复核才保留；全部候选都失败就回滚到原节点，并把失败的候选拉黑 10 分钟。

2.2.0 缩短的是发现与恢复的时间，不是降低换线门槛。面板还把 Work 后端能响应视为当前线路
仍在承载工作流量的证据，避免在部分探测不通时换掉一条仍能用的连接。

- **几秒内反应。** 当前 WS 出口的日志在最近 5 秒内出现至少 6 条
  `websocket: failed to dial … connection reset by peer`，且分布在至少两个不同的秒数，才触发
  提前复测。重置记录本身不会直接触发换线：仍要连续三轮不健康；手动锁定仍然优先，直连模式
  不自动换线，切换冷却仍是 120 秒。故障期间前两轮重试约 5 秒后就来，而不是干等 15 秒；
  合盖睡眠造成的时间跳变会清掉失败计数，不把睡眠算成断网。
- **先给同一个节点换入口。** 如果当前 WS 节点仍是最合适的路径，生成器先为它重新选择
  Cloudflare 入口，面板在独立回环端口验证通过后才换到正式内核；原有的主域名、后端和复用
  分流全部保留。之后才考虑其他节点：每批最多并行准备两条备用，每条必须通过两轮独立健康
  检查，正式切换前立刻复测原线路——它恢复了就不切。
- **备选排序用真实传输。** 只在需要比较已通过健康检查的备选时，每条备选经临时端口向
  Cloudflare 测速端点发送一次 64 KiB 全零合成数据，用上传耗时辅助排序。它只是粗略的
  上行路径信号，不是下载跑分或吞吐承诺；macOS 正常运行时不会周期性上传。
- **换线后看工作流量。** `/api/status` 新增 `route_check: "isolated-v2"` 与 `work_health`
  摘要。成功自动切换后约 90 秒内，面板只读取本机 Codex 桌面端日志的新增尾部，按事件类别
  统计远程连接建立/断开、历史响应、请求超时与心跳超时，并另行经 Xary 探测公开的 Work 入口。
  摘要不含聊天正文，不主动请求会话内容，不打开会话或标记已读。“没有历史响应”也可能只是
  这段时间没有打开会话。完整契约、回滚副本与证据边界见
  [`docs/connection-recovery.md`](docs/connection-recovery.md)。

```mermaid
stateDiagram-v2
    [*] --> 健康
    健康 --> 可疑: 不足 2 个目标通
    可疑 --> 健康: 下一轮恢复
    可疑 --> 切换: 连续 3 轮不健康
    切换 --> 健康: 候选通过 2 轮验证
    切换 --> 健康: 全部候选失败，回滚原节点
    健康 --> 已锁定: 手动点了某个节点
    已锁定 --> 已锁定: 照常探测、记日志，永不自动解锁
```

| | macOS 面板 | Windows `auto-switch.ps1` |
|---|---|---|
| 探测间隔 | 平常 15 s（`AUTO_INTERVAL`）；失败时前两轮约 5 s 重试；重置突发可提前复测（2.2.0） | 60 s（`-Interval`） |
| 健康判定 | 三目标并行，2 个通，或 1 个 ≤ 2.5 s；Work 后端可达也算当前线路仍活（2.2.0） | 经代理探 ChatGPT `robots.txt`、Work 后端，Work 首次沉默时再探云环境名；适用目标都沉默才算输一轮，阈值 8 s（`-FailTT`） |
| 不健康阈值 | 连续 3 轮（`AUTO_FAIL_N`） | 连续 2 轮 |
| 切换冷却 | 120 s | 180 s |
| 候选顺序 | `_rank()`：ws → tcp:2053 → tcp:443 → tcp:22 → hysteria2；当前是 WS 且继续用同节点时先试新入口（2.2.0） | 评估备用时 CF 入口 → tcp:2053 → tcp:443；完全失联时独立健康检查，测速服务自身不可达也不妨碍恢复基本访问（2.2.0） |
| 候选验证 | 每批最多两条备用，各两轮；合格的按一次性合成上传耗时排序；失败拉黑 10 分钟 | 备用先在临时回环端口独立通过完整轮次；切前复测当前线路；传输变慢时还要求备用在慢方向低于 6 s 且改善约 30% |
| 传输检查 | 无周期性测速；只在比较备选时测上传 | 约每 30 分钟经 Xary 合成上传 279 KiB、下载 512 KiB；上传 ≥ 8 s 记上传慢，下载 ≥ 8 s 且首页 ≥ 9 s 才记下载慢；同方向连续两轮慢才评估（正常全天约 37 MiB） |
| 手动指定 | 写 `node.json` 的 `pinned: true` | `-Pin cf` / `-Unpin` |
| 锁定节点 | 照常探测、记日志；**永不自动解锁、永不切换** | `-Watch` 在锁定时跳过 |
| 死协议跳过 | `settings.skip_hysteria`：候选剔除 hy2 | Windows 候选集只含 CF/WS 与 REALITY/TCP，不把 hysteria2 当备用目标 |
| 审计 | `/api/status` 最近 40 行 + `panel.log` | `auto.log`，每个决策一行 |

锁定就是锁定。被锁的节点每轮照常探测，失败会写进日志（`锁定节点 … 探测不健康 … 保持锁定不切换`），
但面板不会清掉 `pinned`，也不会自己切走——只有手动选另一个节点才会改。1.4.x 在连续三轮不健康后
会自动解锁；2026-12-15 正是这个行为在 REALITY 备线被运营商卡住时把 Mac 从锁定的 WS 节点上切走，
导致断网好几分钟（[docs/server-migration-2026-12-15.zh-CN.md](docs/server-migration-2026-12-15.zh-CN.md)）。
故障切换默认仍跳过 hysteria2（`settings.skip_hysteria`）：它的 TCP 端口在 QUIC 数据面被限成
0 字节时照样能握手，正是"探测会说谎、切换会白等几分钟"的那类情况。

每次决策都落一行原因——"它自己换了节点"是网络里最难查的一句话：

```
2026-12-15 16:20:41 [auto] 不健康 LA-REALITY（gstatic=4.20s cp.cloudflare.com=4.61s api.openai.com=4.85s，连续 3/3）
2026-12-15 16:20:41 [auto] 过滤掉 1 个候选（hysteria2 / 10 分钟内拉黑过）
2026-12-15 16:20:42 [auto] 开始切换，按优先级尝试 2 个候选
2026-12-15 16:20:46 [auto]   切换到 LA-CF-WS（sub.example.com:443）验证通过 gstatic=1.22s cp.cloudflare.com=1.31s api.openai.com=1.40s
```

（示例日志，格式与措辞取自 `server.py`。）

每节点握手延迟也是同一套探测（TCP connect ×3 取最小，缓存 20 s），节点卡片上直接显示：
450 ms 以下绿、750 ms 以下黄、其余红；hysteria2 显示 `UDP`，因为用 TCP 去测 QUIC 端口是自欺欺人。

Windows 2.2.0 把“还能连”和“传得动”分开看：普通健康轮次仍每约 60 秒确认 ChatGPT 与 Codex
可达，另外约每 30 分钟经本机代理发一次固定合成上传/下载。两轮同方向偏慢才进入评估，备选
在临时回环端口完整验证，切换前确认原线路未恢复、网络配置与进程未变、节点未被手动锁定。
切换后检查失败会尝试回退，两次切换尝试至少间隔 5 分钟；验证期间不停止主代理，但正式切换
仍可能引起短时重连。`-UploadCheck` 可手动跑一次合成测速；根目录的 `双向传输检查.cmd` 也调用
同一路径。这里的判断只描述路径质量，不等于模型输出速度、语音质量或远端会话媒体质量。

Windows 侧用法：

```powershell
.\scripts\auto-switch.ps1 -Status        # 节点表：TCP 延迟 + 当前出口 IP
.\scripts\auto-switch.ps1 -Once          # 跑一轮，不健康就切
.\scripts\auto-switch.ps1 -Watch         # 常驻，60 s 一轮
.\scripts\auto-switch.ps1 -Force cf      # 立刻切到 cf
.\scripts\auto-switch.ps1 -Pin cf        # 锁定，自动切换跳过
.\scripts\auto-switch.ps1 -Unpin         # 解除锁定
```

内核不在运行时，`auto-switch.ps1` 会先拉起 `cf`（Cloudflare 隧道）而不是 `tcp`——
新布局里 WS 隧道在校园网/运营商环境下最稳。

## Windows 语音网络（1.7.0）

ChatGPT 桌面端的语音网络直连 `chatgpt.com` 和 `ab.chatgpt.com`；Windows 信任新证书前还要查
`c.pki.goog` / `i.pki.goog` 的吊销状态。在代理环境里这些名字可能解析到桌面端到不了的地址。

`启用语音网络.cmd` 在三份 client 预置配置的规则表第一位插入两条规则
（`full:c.pki.goog`、`full:i.pki.goog` → `proxy`），启动 `skydive-relay.json` —— 四个回环监听、
把这四个名字的 TCP 连接经 Xary 本机 HTTP 入站转出去 —— 再写入四条精确 `hosts`。它只做 TCP
转发：**不解密 TLS、不替换证书、不改浏览器设置**。`还原语音网络.cmd` 先删 `hosts`、停转发，
再撤规则，要在停掉 Xary 之前运行；`auto-switch.ps1 -Watch` 在 `hosts` 块存在时会保持转发进程。
细节与限制：[docs/win-voice-network.md](docs/win-voice-network.md)。

## Windows Codex 同步转发（1.9.0）

ChatGPT/Codex 桌面端还会直接访问 `codex-cloud-backend.chatgpt.com` 和
`codex-cloud-environments.chatgpt.com`，它们不走 `chatgpt.com` 的语音转发，也可能在主隧道
正常时卡在重连。1.9.0 起，Windows 守护每轮巡检两个回环 TCP 转发；两者都经 Xary 本机 HTTP
入站 `127.0.0.1:10810` 转出（仓库版出站端口与 `presets/client-*.json` 一致）。**不解密 TLS、
不替换证书、不清数据库或应用数据**，桌面端仍自行验证公钥证书。

| 回环入口 | 后端域名 | 仓库配置 | `sync-setup.ps1` 是否管理 |
|---|---|---|---|
| `127.79.17.5:443` | `codex-cloud-backend.chatgpt.com` | `win/presets/durable-relay.json` | 否 —— 较早后台转发的参考副本 |
| `127.79.17.6:443` | `codex-cloud-environments.chatgpt.com` | `win/presets/codex-executor-relay.json` | 是 —— 本次新增的执行器转发 |

`auto-switch.ps1 -Watch` 每轮先跑 `Start-CodexRelays`：只有 `hosts` 里有精确映射、回环端口
没人监听、且配置文件与发布的 SHA-256 钉值一致，才拉起随包内核。手改过的配置不会被自动
启动；映射删掉，转发就失去启动条件。先双击 `1-连接.bat`，并让 1.9.0 守护常驻（旧版守护
若还在内存里运行，需重启一次加载新代码），再双击 `启用同步转发.cmd` 或运行
`.\scripts\sync-setup.ps1`：它核对配置哈希并跑 `xray run -test`，启动执行器转发，用
`curl --resolve` 经回环验 HTTPS，再提权备份 `hosts` 并写入一行
`127.79.17.6 codex-cloud-environments.chatgpt.com # Xary-Codex-Executor-20261230`，最后按
普通解析复验。`sync-setup.ps1 -TestOnly` 只检查 hosts 文本的往返、重复、冲突与手改保护；
`还原同步转发.cmd`（`-Undo`）先删这条标记行，再停执行器转发，不碰旧后台转发、语音转发和
历史备份。`hosts` 是全机生效的：映射存在时，本机其他解析该域名的程序也依赖 Xary。

**实测到哪一步**：上游完整版记录显示，两个后台实例约 00:14 恢复，执行器于 00:19:25 第 845
次尝试连接成功，至 00:25 未再见这两类新重试；但 Windows 作为被控端仍出现 `Remote
environment is offline`，Mac 反馈是标题能看到、正文仍然很慢或空白，**双向验收没有通过**。
这是 Windows 客户端的可达性修复，不保证旧会话正文、模型速度或语音立即恢复，也没有在线上
连接上做破坏性断线或整机回滚测试。macOS 的 `Mac-Codex-check.sh` 只是只读测量：汇总近 20
分钟客户端日志的七类事件计数，并比较直连与经 Xary 的 HTTPS 耗时，不改任何网络设置；仅做过
`bash -n` 语法检查。细节、操作步骤与边界：[docs/codex-relay.md](docs/codex-relay.md)；维护者
原始中文记录：[docs/codex-sync-2026-12-30.zh-CN.md](docs/codex-sync-2026-12-30.zh-CN.md)。

## 服务器调优：BBR（1.8.0）

macOS 应用和分流表没有变化，这一节改的是服务器。洛杉矶 VPS 为新连接启用 TCP BBR（队列保持
`fq_codel`），然后在同一台 Mac、同一条线路、同一个节点（LA-REALITY-2053，规则分流）上按
CUBIC / BBR 交替实测：

| 测试 | CUBIC 中位数 | BBR 中位数 | 变化 | 首字节 |
|---|---:|---:|---:|---:|
| ChatGPT 首页 HTML | 4.40 s | 2.81 s | −36.2% | 1.22 → 1.41 s |
| Google 首页 HTML | 2.05 s | 2.08 s | +1.7% | 1.23 → 1.43 s |
| 256 KiB 下载 | 7.28 s | 2.84 s | −61.0% | 1.41 → 1.52 s |

改善主要在数据传输耗时，首字节受限的小响应变化不大，数据也不代表模型生成速度。之后按端口复测
Google 首页，维持 REALITY 2053（新连接 1.53 s，443 为 2.27 s）。未重启服务器；开机持久化配置
写入并复核，但没有做重启验证。回滚套件与完整样本：
[`mac/system/linux/`](mac/system/linux/README.md) ·
[`docs/network-2026-12-19.zh-CN.md`](docs/network-2026-12-19.zh-CN.md)。应用本身不会修改服务器。

## 分流表
<p align="center"><img src="assets/routing.png" alt="一次请求的三个出口" width="100%"></p>

7 条，自上而下首条命中优先，兜底 `tcp,udp → proxy`：

| # | 判据 | 去向 | 为什么 |
|---|---|---|---|
| 1 | `port: 443` + `network: udp` | `block` | QUIC 在丢包链路上会静默失败 |
| 2 | `geosite:category-ads-all` | `block` | 跟踪域名，一次库查询搞定 |
| 3 | `geoip:private` / `geosite:private` | `direct` | 路由器、NAS、打印机不该出国 |
| 4 | `deepseek.com` / `.ai` / `deepseeksvc.com` | `direct` | API 不走隧道更快也更稳 |
| 5 | `geosite:cn` + `regexp:\.cn$` + libtv/liblib | `direct` | 按归属地，不按后缀 |
| 6 | `geoip:cn` | `direct` | 域名库没收录、但机房在国内的站 |
| 7 | 其余全部 | `proxy` | |

### 后缀不等于归属地

1.3.0 之前「国内」是一张手写名单：117 条域名 + `regexp:\.cn$`。这个洞有个很好记的形状：
`libtv.com` 解析到阿里云北京（AS37963），是纯国内站，但它是 `.com`、也不在任何名单里，于是
428 MB 的安装包绕道洛杉矶，12.8 KB/s。换成按归属地判断后，同一条请求 **0.65 s**，直连。

两边并不对称，这也是 `\.cn$` 能留下来的原因：

- `.cn` 由 CNNIC 管理、注册需实名，境外服务几乎不会用 —— 整个后缀全直连是安全的。
- `.com` 是全球后缀，`google.com`、`chatgpt.com`、`openai.com` 全是 `.com`。按后缀直连不是
  误伤几个站，而是把代理关掉。

所以判据换成归属地：域名走 `geosite:cn`，地址走 `geoip:cn`，`domainStrategy: IPIfNonMatch`
只在域名规则没命中时才付出一次 DNS 解析的代价。

### 两个数据文件是配置的一部分

`geosite.dat`（11.2 MB）与 `geoip.dat`（16.0 MB）就是上面两个标签读的库。它们不在 git 里，
也不是可选项：只把 `client-*.json` 拷到新机器而漏掉数据文件，内核会直接拒绝启动，报错读起来
跟 JSON 写错了一模一样。建议每季度从
[Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat) 覆盖更新一次。

四个文件、一个含义 —— 暂时如此：

| 文件 | 谁读它 | 作用 |
|---|---|---|
| [`win/rules/rules.yaml`](win/rules/rules.yaml) | 人 | 带注释的规则源，上面那段故障写在这里 |
| [`win/rules/rules.json`](win/rules/rules.json) | `make-config.ps1` | 机器版，拼进 `config.json`；兜底那条由脚本追加 |
| [`win/policies/v2rayn-routing.json`](win/policies/v2rayn-routing.json) | v2rayN 导入 | 同一张表，完整的 `routing` 对象 |
| [`mac/runtime/routing-source.json`](mac/runtime/routing-source.json) | `make-config.py` | macOS 侧同构规则，外加面板的广告 / 国内直连开关 |

把这四个收敛成一个生成器是[路线图第 1 条](#路线图) —— 这是当前布局真正的弱点，写出来而不是藏起来。

仓库里全部是占位数据（`203.0.113.10`、`sub.example.com`、`00000000-0000-4000-8000-000000000000`），
没有任何可用端点或凭据。替换表和「命中数 = 0」的核对过程见
[`docs/desensitization.md`](docs/desensitization.md)。

## 路线图

- [x] 两个系统共用一套节点结构与生成式 `config.json`
- [x] 面板 API + 菜单栏外壳 + 干净退出
- [x] 分流表与内核解耦
- [x] 判据换成归属地（`geosite:cn` + `geoip:cn`），不再靠手写名单
- [x] 自动选路：抖动抑制、冷却、审计日志（面板 + `auto-switch.ps1`）
- [x] 每节点握手延迟，UDP 节点单独标注
- [x] `switch-proxy.ps1` 默认绕过服务器 IP 与面板域名
- [x] 预编译 app 指定 `macosx13.0`，不再被更高 SDK 的 `minos` 拦住
- [ ] 单一规则生成器：`rules.yaml` → `rules.json` + `routing-source.json` + v2rayN 导出
- [ ] `make-config.ps1` 补 VLESS-WS / hysteria2 分支
- [ ] 两端共用同一个 `auto-nodes.json` 结构
- [ ] macOS 通用二进制（现在 `xray` 只有 arm64）
- [ ] Homebrew cask + 签名公证
- [x] Windows：以 ChatGPT 为探针的自动切换、REALITY/TCP 443 候选、语音网络回环转发
      （`docs/win-voice-network.md`）
- [x] 服务器侧 BBR：交替 A/B 实测数据与回滚套件（`mac/system/linux/`、`docs/network-2026-12-19.zh-CN.md`）
- [x] Windows：守护看管的 Codex 后端回环转发 + macOS 只读重连诊断（`docs/codex-relay.md`、`mac/Mac-Codex-check.sh`）
- [x] macOS：可选本机 ChatGPT Relay，分域 DNS → 回环 TCP → 本机 Xary，无需安装证书（`docs/xary-relay.md`）
- [x] Windows：统一部署/预检/状态/还原，七份配置与九个本机监听的计划式管理（`docs/win-unified-setup.md`）
- [x] 配套 `dot-codex-local`：从其他设备向官方 Windows Codex 队列发送授权指令并查询回执
- [x] 自适应 Cloudflare WebSocket 入口：TLS/WS 探测、实际线路验收、缓存校验、DNS 回退与一键刷新（`docs/cf-edge.md`）
- [x] 连接恢复：macOS 重置突发提前复测、同节点优先换新入口、合格备选按上传耗时排序、切后工作流量审计；Windows 双向传输感知切换与回退（`docs/connection-recovery.md`、`docs/win-unified-setup.md`）
- [ ] 延迟页改成最近 100 次探测的曲线，而不是一个数

## License

MIT © 2026 lvsun080403 — 见 [LICENSE](LICENSE)。
