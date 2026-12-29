# Xary 2026-12-30 · Windows Codex 连接恢复

> **仓库附注**：本文是 2026-12-30 更新包随附的原始实测记录，描述维护者本机已部署的完整版（守护的路径、备份重载流程和 `10809` HTTP 入口属于那套完整版）。仓库通用版把两个转发配置的出站统一为 `presets/client-*.json` 使用的 `127.0.0.1:10810`，由通用的 `win/scripts/sync-setup.ps1` 安装、检查和回退；以 [codex-relay.md](codex-relay.md) 和仓库脚本为准。原始记录保留不改，方便对照当时的证据与边界。

基线为 Xary更新-2026-12-19。保留历史说明和全部旧包。仅用于已经安装该版 Windows 守护的电脑。Mac 应用与服务器未部署变更。

## 文件与用途

以下文件在 win 和 配置 两处同步。

- auto-switch.ps1 增加两条本地 TCP 转发的巡检。守护每轮约 60 秒检查一次，只在 hosts 映射和配置哈希匹配且未监听时拉起，沿用 Local\XaryAutoSwitchWatch 单实例。
- durable-relay.json 保存已有后台域名转发配置的参考副本。已在本机恢复原有进程，使用 %LOCALAPPDATA%\CodexDurableRelay\durable-relay.json 和原有的 127.79.17.5 映射。安装工具不会创建这一旧映射。
- codex-executor-relay.json 新增 127.79.17.6 的 443 端口到 codex-cloud-environments.chatgpt.com 的 TCP 转发，通过 127.0.0.1 的 10809 HTTP 代理。仅处理该域名，TLS 由应用验证。
- sync-hosts.ps1 提权后备份 hosts，仅添加或移除带 Xary-Codex-Executor-20261230 标记的条目。它会影响整台 Windows 电脑上使用系统解析的该域名直连。
- sync-setup.ps1 核验原版、备份、转发配置和监听，重载一个守护，提供检查与回退。
- 启用同步转发.cmd 和 还原同步转发.cmd 分别执行安装和回退。仅在本机匹配的完整版目录内使用，保留同目录配套文件。
- mac/Mac-Codex-check.sh 为可选只读检查。刚复现慢加载后，在 Mac 终端输入 bash 加空格，拖入文件并回车。汇总近 20 分钟标准目录内近期日志的事件数并比较 HTTPS 访问路径。仅探测公共域名，不改网络设置。仅做 Bash 语法检查，未实测 macOS。
- docs/Codex同步-2026-12-30.md、更新说明.md 与本说明记录操作及边界。

## 生效与回退

本机已经启用，无需重启 GPT 或更换打开方式。仅重载 Xary 守护，主节点、pin、系统代理、绕过项和历史语音转发保持原样。没有清除数据库、重置设备或读取会话正文。

双击完整版 win\还原同步转发.cmd 并确认 Windows 提权。先删除本次标记的映射，再从 %APPDATA%\dsh-proxy\auto-switch.ps1.bak-2026-12-30 恢复匹配的旧守护并重载，停止新增执行器转发，保留已有后台转发、历史备份和未启用配置。原 hosts 备份在 %SystemRoot%\System32\drivers\etc\hosts.bak-2026-12-30。保留后来写入的其他条目，避免整文件覆盖。如果要继续回退旧版，按更新逆序操作。再次启用可用同目录的启用同步转发.cmd。

## 实机检查与范围

- xray.exe run -test -c codex-executor-relay.json 通过。sync-setup.ps1 -Check 的映射往返、重复与冲突测试通过。powershell.exe -NoProfile -ExecutionPolicy Bypass -File work\check-sync.ps1 的六项模拟通过。未对已恢复的线上连接执行破坏性断线或整机回滚测试。
- auto-switch.ps1 -Status 正常。Get-NetTCPConnection 确认原代理、两条转发监听，后台两条连接和执行器一条连接建立。系统代理启用且绕过项包含原服务器，守护单实例。
- curl.exe 经本地代理检查 chatgpt.com 返回 200，api.ipify.org 与原出口一致，Cloudflare trace 为 LAX、US。执行器域名根路径返回 404，仅用于验证 HTTPS 可达。
- 北京时间 00:14 两个后台实例恢复，00:19:25 执行器第 845 次尝试连接成功。至 00:25 未观察到这两类故障的新重试。Windows 被控端出现 3 笔写出，Windows 作为客户端仍有 Remote environment is offline。未证明对应设备身份、Mac 正文收齐或双向恢复。
- 本次 Mac 实测反馈能看到标题，正文仍然很慢或空白。双向验收未通过。可对照 Mac 脚本的 latest_utc 各类事件最后时间，匹配 Windows 被控端日志。Mac 和 Windows 均需核实目标设备所在的账号及工作区、远程连接开关和在线状态。以同一条旧会话打开到正文显示的时间为准。

## 去敏

沿用上一版去敏模板，服务器地址替换为 203.0.113.9，自建域名替换为 example.com，账号、口令、密钥、隧道标识、私有路径及机器标识用占位符或清空。保留必要的回环地址、本地端口、公共服务域名与文件校验值。完整版仅自用，外发只给去敏版。去敏版不用于现网安装。
