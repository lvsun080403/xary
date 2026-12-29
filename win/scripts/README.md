# Xary 套件

去敏版。不含任何服务器地址、UUID、密钥、账号。节点信息由你自己填进 `node.json`。

---

## 目录

```
Xary\
├─ app\                  内核（Xray 26.11.9）
│   ├─ xray.exe
│   ├─ geoip.dat         国内 IP 库
│   └─ geosite.dat       域名分类库
├─ v2rayN\               图形前端（v2rayN 7.25.6，自带 Xray 内核，免装 .NET）
│   ├─ v2rayN.exe        双击运行
│   └─ bin\              xray.exe / sing-box / mihomo 三内核
├─ mac\                  macOS 版前端
├─ rules\                规则（与程序分离，单独维护）
│   ├─ rules.yaml        可读版，带分类注释
│   └─ rules.json        机器版，Xray 实际读取
├─ presets\              自动切换的三个候选（占位符，换你自己的工作版本）
│   ├─ client-tcp443.json   REALITY/TCP 443（1.7.0 新增）
│   ├─ client-tcp.json      REALITY/TCP 2053
│   └─ client-cf.json       VLESS/WS + Cloudflare Tunnel
├─ node.example.json     节点模板
├─ make-config.ps1       合成器：node.json + rules.json → config.json
├─ switch-proxy.ps1      系统代理开关（bat 调用）
├─ 生成配置.bat           ← 第一次用，先跑这个
├─ 1-连接.bat
├─ 2-断开.bat
├─ 3-关闭节点.bat
└─ 4-查看规则.bat
```

---

## 第一次使用

1. 双击 **`生成配置.bat`**
   - 它会自动把 `node.example.json` 复制成 `node.json`，并用记事本打开
2. 在 `node.json` 里填你自己的参数：

   | 字段 | 填什么 |
   |---|---|
   | `address` | 服务器 IP |
   | `port` | 一般是 `443` |
   | `uuid` | 面板里客户端的 UUID |
   | `publicKey` | REALITY 公钥（面板「安全」页的公钥） |
   | `shortId` | Short ID 之一 |
   | `serverName` | 与服务器 REALITY 目标一致，如 `www.cloudflare.com` |
   | `spiderX` | 面板里的 SpiderX |
   | `socksPort` / `httpPort` | 本地监听端口，默认 10809 / 10810，冲突就改 |

3. 保存后再双击一次 **`生成配置.bat`**
   - 它生成 `config.json` 并自动做语法校验
   - 看到 `Configuration OK.` 就成了
4. 双击 **`1-连接.bat`** → 开系统代理

---

## 日常

| 想要 | 双击 |
|---|---|
| 上网 | `1-连接.bat` |
| 只关代理，保留进程 | `2-断开.bat` |
| 彻底停 | `3-关闭节点.bat` |
| 看/改规则 | `4-查看规则.bat` |
| 自动切换 | `5-自动切换.bat` |
| 节点状态 | `6-节点状态.bat` |
| 语音网络（1.7.0） | `启用语音网络.cmd` / `还原语音网络.cmd` |
| Codex 同步转发（1.9.0） | `启用同步转发.cmd` / `还原同步转发.cmd` |

---

## 改规则

规则在 `rules\` 里，**与程序完全分离**，换版本、换节点都不用重新配。

- `rules.yaml` 是给人看的：分类清晰、带注释，改之前先看这里
- `rules.json` 是给 Xray 看的：改完 yaml 后把对应条目同步过来（结构一一对应）

改完运行一次 `生成配置.bat`，它会把你改的规则合并进 `config.json` 并校验语法。

加一条规则示例（放进 `rules.json` 的 `rules` 数组）：

```json
{ "type": "field", "domain": ["domain:example.com"], "outboundTag": "proxy" }
```

- `outboundTag` 可选：`proxy`（走代理）/ `direct`（直连）/ `block`（拦截）
- `domain:` 后缀匹配；`full:` 完全匹配；`keyword:` 关键词；`regexp:` 正则

---

## 分流策略

| 分类 | 去向 |
|---|---|
| AI 工具（OpenAI / Claude / Gemini / Cursor…） | 代理 |
| 常见外网（Google / YouTube / Telegram / GitHub…） | 代理 |
| 国内视频（B 站 / 爱奇艺 / 优酷 / 抖音…） | 直连 |
| 国内电商社交（淘宝 / 京东 / 微信 / 知乎…） | 直连 |
| 国内游戏 | 直连 |
| 国内其余站点（域名 + IP 双重判定） | 直连 |
| 广告跟踪 | 拦截 |
| 局域网私有地址 | 直连 |
| 其余 | 代理 |

---

## 自动切换与锁定

`auto-switch.ps1` 每 60 s 经正在运行的内核探测 ChatGPT：先 `chatgpt.com/robots.txt`，再
`codex-cloud-backend.chatgpt.com/`，超时阈值 `-FailTT`（默认 8 s）。两个目标都没回应才算输掉
一轮；**连续两轮**没回应进入切换流程，切之前还有 **180 s** 冷却。`-Watch` 常驻，单实例。

```powershell
.\scripts\auto-switch.ps1 -Status        # 节点表：TCP 延迟 + 当前出口 IP
.\scripts\auto-switch.ps1 -Once          # 跑一轮，不健康就切
.\scripts\auto-switch.ps1 -Watch         # 常驻，60 s 一轮
.\scripts\auto-switch.ps1 -Force cf      # 立刻切到 cf
.\scripts\auto-switch.ps1 -Pin cf        # 锁定 cf → 写入 auto-pin.json，自动切换跳过
.\scripts\auto-switch.ps1 -Unpin         # 解除锁定
```

- 候选顺序按 `auto-nodes.json` 的 `rank`：`tcp443`（REALITY 443，rank 5）→ `tcp`（REALITY 2053，rank 10）→ `cf`（WS 隧道，rank 40）
- 每个备用候选先在**自己的临时回环端口**上单独起一个内核，两个探测目标都通过，才动正在跑的主进程
- 切换前会再测一次当前线路；已经恢复就不切。切完再测新线路，不通就拉回原节点
- 所有候选都没通过验证时，原进程保持不动（日志：`没有通过验证的备用线路，保留原进程`）
- 锁定文件是配置目录下的 `auto-pin.json`（`{"id":"tcp443","at":"…"}`）；锁定期间自动切换只跳过不探测
- 内核不在运行时，`-Once` / `-Watch` 会先拉起锁定的节点；没锁定就拉 `cf`，没有 `cf` 再按 rank 取第一个
- 锁定后 `-Pin` 之外没有自动解锁：自动切换看到 pin 直接跳过

## 语音网络（1.7.0）

ChatGPT 桌面端的语音网络会直连 `chatgpt.com` 和 `ab.chatgpt.com`。在代理环境里这两个名字可能
解析到桌面端到不了的地址，而且 Windows 信任新证书前要查 `c.pki.goog` / `i.pki.goog` 的吊销状态。

`启用语音网络.cmd` 做两件事：

1. `voice-pki.ps1` 把 `full:c.pki.goog`、`full:i.pki.goog` 两条走代理的规则放到三个
   `client-*.json` 规则表第一位（改前留 `.bak-yyyy-MM-dd` 备份，用 `xray run -test` 校验）
2. `voice-setup.ps1` 启动 `skydive-relay.json`：四个回环地址上的纯 TCP 转发
   （`127.79.17.1:443`→`chatgpt.com`、`127.79.17.2:443`→`ab.chatgpt.com`、
   `127.79.17.3/.4` 的 80/443→`c.pki.goog` / `i.pki.goog`），全部经本机 HTTP 入站转发；
   然后往 `hosts` 写入四个精确域名（提权一次、先备份 `hosts.bak-yyyy-MM-dd`、有冲突检查），
   最后用 `curl --resolve` 经回环地址验证 HTTPS。

没有 TLS 解密，没有替换证书，也不改浏览器设置。装完重启 ChatGPT 桌面端即可。

`还原语音网络.cmd` 先删 `hosts` 块、停掉转发，再撤掉 PKI 规则——要在停止或卸载 Xary **之前**
执行。`auto-switch.ps1 -Watch` 在 `hosts` 块存在时会顺手把转发进程拉起来。

手工执行与限制见 `docs/win-voice-network.md`（仓库 docs 目录与压缩包根目录下都有）。

## Codex 同步转发（1.9.0）

ChatGPT/Codex 桌面端的 Codex 部分还会直连两个后端名字。它们不走上面的语音转发，也可能在
浏览正常时让任务卡在重连。1.9.0 让 `-Watch` 每轮在语音巡检之前先跑 `Start-CodexRelays`，
看管两个纯 TCP 回环转发：

| 回环入口 | 后端域名 | 配置 | 谁管 |
|---|---|---|---|
| `127.79.17.5:443` | `codex-cloud-backend.chatgpt.com` | `durable-relay.json` | 较早后台转发的参考副本；已有映射时一并巡检，安装器不建、不删、不停它 |
| `127.79.17.6:443` | `codex-cloud-environments.chatgpt.com` | `codex-executor-relay.json` | 本次新增的执行器转发，由 `sync-setup.ps1` 安装与撤销 |

两个配置都是 `dokodemo-door` 入站 + 本机 HTTP 出站 `127.0.0.1:10810`（与仓库 presets 的
HTTP 入站一致）。只转发 TCP，**不解密 TLS、不替换证书、不清数据库、不改分流表**。只有
`hosts` 精确映射存在、端口无人监听、配置文件 SHA-256 与脚本里的钉值一致（执行器
`153B6031…`，后台 `1D0CDBEF…`）三者同时满足，守护才拉起随包内核；改过的配置不会自动运行。

先让 Xary 连上并保持守护运行；刚升级的旧版守护要重启一次才会加载新代码。然后双击
`启用同步转发.cmd`，或运行 `.\scripts\sync-setup.ps1`。它会核验配置哈希、跑
`xray run -test`、必要时启动执行器转发、用 `curl --resolve` 经回环验 HTTPS，再提权调用
`sync-hosts.ps1` 备份 `hosts` 并只写入一行：

```
127.79.17.6 codex-cloud-environments.chatgpt.com # Xary-Codex-Executor-20261230
```

最后按普通解析复验。根路径返回 404 是正常现象，HTTPS 有响应只说明可达，不代表已登录。
`sync-setup.ps1 -TestOnly` 只做 hosts 文本的往返、重复、冲突和手改保护检查，不改系统。

`还原同步转发.cmd`（`.\scripts\sync-setup.ps1 -Undo`）先删这一条标记行，再停止本目录启动的
执行器转发；旧后台转发、语音映射、守护与历史备份都保留，也不在停止 Xary 时顺手改别的。
映射是全机生效的，其他解析该域名的程序同样依赖 Xary。守护只负责拉起，不会主动杀掉仍在
运行的转发。仓库版守护本身已包含新代码，没有旧版备份可恢复。

维护者完整版实测到 00:19:25 执行器第 845 次尝试连上，至 00:25 未再见两类新重试，但
Windows 被控端仍报 `Remote environment is offline`，Mac 正文仍慢或空白，**双向验收未通过**。
这只是可达性修复，不保证远程会话或模型速度。架构、证据与边界：
`docs/codex-relay.md`；维护者原始中文记录：`docs/codex-sync-2026-12-30.zh-CN.md`。

---

## 图形界面（v2rayN）

双击 `v2rayN\v2rayN.exe`。**免安装 .NET 运行时**，自带 Xray / sing-box / mihomo 三个内核。

导入节点：

1. 复制 `vless://...` 链接
2. v2rayN 顶部菜单 `服务器 → 从剪贴板导入批量URL`
3. 列表里双击该节点，让它变成选中状态
4. 右下角托盘图标右键 → `系统代理 → 自动配置系统代理`
5. 想测速：右键节点 → `测试服务器真连接延迟`

内核选择（重要）：

| 内核 | 在哪设 | 能否连 REALITY |
|---|---|---|
| **Xray** | 设置 → 核心 → Xray（默认） | ✅ 能 |
| mihomo | 设置 → 核心 → mihomo | ❌ REALITY 握手被拒 |
| sing-box | 设置 → 核心 → sing-box | ❌ 同上 |

**保持默认的 Xray 内核就行**，不要切到 mihomo / sing-box，否则会报 `REALITY authentication failed`。

**注意**：`v2rayN` 和 `app` + `1-连接.bat` 只用一套。同时开会互相覆盖系统代理设置，表现为"连上了但网页打不开"。

---

## 说明

- 全部便携，不写注册表，删目录即卸载
- 不需要 .NET 运行时，不需要安装
- 拷到 U 盘可在任意 Windows 10/11 上直接用
