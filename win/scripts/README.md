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

`auto-switch.ps1` 每 60 s 经代理探一次 `generate_204`，连续失败（阈值 `-FailTT`，默认 8 s）才切到
`auto-nodes.json` 里下一个 rank 的候选；`-Watch` 常驻，单实例。

```powershell
.\scripts\auto-switch.ps1 -Status        # 节点表：TCP 延迟 + 当前出口 IP
.\scripts\auto-switch.ps1 -Once          # 跑一轮，不健康就切
.\scripts\auto-switch.ps1 -Watch         # 常驻，60 s 一轮
.\scripts\auto-switch.ps1 -Force cf      # 立刻切到 cf
.\scripts\auto-switch.ps1 -Pin cf        # 锁定 cf → 写入 auto-pin.json，自动切换跳过
.\scripts\auto-switch.ps1 -Unpin         # 解除锁定
```

- 锁定文件是配置目录下的 `auto-pin.json`（`{"id":"cf","at":"…"}`），仓库自带一份默认锁定 `cf`
- 内核不在运行时，`-Once` / `-Watch` 会先拉起 `cf`（WS 隧道）而不是 `tcp`；没有 `cf` 条目时才按 rank 取第一个
- 锁定后 `-Pin` 之外没有自动解锁：自动切换看到 pin 直接跳过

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
