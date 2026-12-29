# Xary ChatGPT Relay

**1.0.0 · 2026-12-27 · Apple 芯片 Mac**

服务解决 ChatGPT 桌面端在「控制其他设备」中直接连接 `chatgpt.com:443` 时绕过系统代理的问题。它只负责把这类连接交给本机 Xary，出口和节点仍由 Xary 决定。

## 日常使用

安装后继续从原图标打开 ChatGPT。Xary 开启系统代理、内核运行并选择「规则分流」或「全局代理」时，服务自动启用转发。关闭 Xary 系统代理、停止内核、切到「全部直连」或切换前台登录用户，都会让转发停止。状态变化需要几秒。

在 ChatGPT 的「设置 → 连接 → 控制其他设备」选择已配对电脑。对端需要保持开机、联网、运行 ChatGPT 并允许连接。通常无需重新配对。

| 双击文件 | 作用 |
| --- | --- |
| `01-Install.command` | 安装到当前用户使用的这台 Mac。首次安装需要在 macOS 授权框中确认。相同版本已运行时保留现状。 |
| `02-Check.command` | 核验安装文件、签名、服务状态和 TLS。已启用时向 ChatGPT 远程连接入口发出一次无登录凭据的握手。 |
| `03-Pause.command` | 暂停转发并保留安装。暂停会中断当前依赖转发的远程会话，重启后仍暂停。 |
| `04-Resume.command` | 解除暂停。Xary 条件满足后自动恢复，并执行检查。 |
| `05-Uninstall.command` | 通过 macOS 授权框卸载本服务。保留原 Xary、代理同步、路由规则、聊天和配对。 |

如果本机已安装并显示 `active`，直接使用即可。压缩包和解压目录都是备份，服务独立运行。删除下载目录不会卸载服务。请保留本文件夹或 ZIP，便于暂停和卸载。

## 使用条件

- 在 Apple 芯片的 Mac 上运行。已在 macOS 27.3 实测，其他版本未逐一验证。两份程序采用本地临时签名，未经过 Apple 公证。
- XaryNative 已安装到当前用户的 `~/Applications/XaryNative.app`，内核位于 `Contents/Resources/runtime/xray`。需要已有可用的系统 HTTP 和 HTTPS 代理 `127.0.0.1:10810`、本机回环 TCP 443 端口可用，以及有效的系统 IPv4 DNS 地址。
- 这个独立服务包不含 Xary 主程序、服务器、节点配置、登录凭据或配对数据。安装时识别当前用户，同一时刻仅为一位用户配置服务。
- 若原有 Xary 策略选择直连或阻断某目标，服务尊重 Xary 实际出口。它不修改 Xary 节点、策略、原有代理环境同步或远端电脑。

## 网络范围和隐私

激活时，服务通过 macOS 动态配置为 `chatgpt.com` 注册临时分域解析，仅在本机回环地址监听。使用系统解析且直连该主域名的**所有应用**都会受到影响。该主域名暂时解析至 `127.0.0.1`，本工具只转发 TCP 443，依赖该名称的其他端口或 UDP 可能不可用。访问 `*.chatgpt.com` 子域名的地址查询交给当前系统的原 IPv4 DNS，其他域名不在这个分域配置内。独立使用安全 DNS、硬编码地址或自行缓存解析的应用可能有不同表现。

程序只向 `127.0.0.1:10810` 申请连接固定的 `chatgpt.com:443`，双向传递原始加密数据。TLS 仍由客户端和原网站建立。服务不解密流量，不安装证书，不修改 `/etc/hosts`，不记录请求正文、登录信息、设备 ID 或对话内容。系统管理进程负责配置和端口，传输进程在读取网络数据前切换为安装用户权限。

有其他进程占用回环端口或已存在同名分域配置时，先使用检查工具核对状态。若网络切换后无法连接，先暂停服务以恢复原网络路径，检查 Xary 是否正常，再恢复。不要忽略证书告警。

## 怎样理解检查结果

- `active` 表示本地转发运行中。检查工具同时确认回环地址和 TLS 证书校验结果。未带凭据的测试可能返回 HTTP 400 或 401，这可以证明入口可达。设备登录和端到端可用性以 ChatGPT 内实际连接为准。
- `paused` 表示已主动暂停。使用 `04-Resume.command` 恢复。
- `system-proxy-off`、`core-off`、`waiting-for-xary` 或 `direct-mode` 表示正在等待匹配的 Xary 状态。
- `other-domain-rule`、`local-port-unavailable` 和 `waiting-for-dns` 分别表示已有同名解析规则、本地端口不可用、系统 DNS 暂不可用。

## 安装位置

| 项目 | 位置 |
| --- | --- |
| 系统启动项 | `/Library/LaunchDaemons/local.xary.chatgpt-relay.plist` |
| 两个程序及版本标记 | `/Library/Application Support/XaryChatGPTRelay/` |
| 运行状态 | `/private/var/run/local.xary.chatgpt-relay.status` |
| 仅暂停时存在的标记 | `~/Library/Application Support/XaryChatGPTRelay/paused` |

启动项由 macOS 的 launchd 管理。待机时仅监测条件，转发端口和临时分域解析随条件撤销。手动卸载时请用随包工具，避免单独删除程序文件后遗留启动项。

## 校验备份

在「终端」中进入交付文件夹，运行以下命令核对解压文件。

```sh
/usr/bin/shasum -a 256 -c relay-manifest.txt
```

本组件原版二进制要求 Apple 芯片与 macOS 14 或更高版本。v11 使用 relay-manifest.txt 检查组件内容，完整发布清单在包顶层。
