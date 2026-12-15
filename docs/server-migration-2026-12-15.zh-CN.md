# 新服务器切换记录 · 2026-12-15

## 1. 背景

12-14 晚旧机被重装，代理出口失效。12-15 在同一机房重新部署（Debian 12，RackNerd 洛杉矶），
三端配置随之更新。文档里统一用占位地址 `203.0.113.10` 指代当前服务器。

## 2. 服务器侧（203.0.113.10）

| 项 | 值 |
|---|---|
| Xray | 26.11.9，`/usr/local/bin/xray`，配置 `/usr/local/etc/xray/config.json`，`xray.service` active，`loglevel: warning` |
| 入站 443 / 2053 | VLESS + REALITY，flow `xtls-rprx-vision`，SNI `www.cloudflare.com`，UUID `00000000-0000-4000-8000-000000000000`，publicKey `PUBLIC_KEY_BASE64URL_44CHARS_PLACEHOLDER000`，shortId `0000000000000000`，spiderX `/SPX_PLACEHOLDER` |
| 入站 127.0.0.1:8080 | VLESS + WS，path `/ws`，仅本机隧道调用 |
| cloudflared | 2026.12.0，`/usr/local/bin/cloudflared`，命名隧道 token 安装为 systemd 服务，`/etc/cloudflared/token` 600 root:root；QUIC，connIndex 0–3 已注册 |
| 隧道 | ID `TUNNEL_ID_PLACEHOLDER`，`sub.example.com → http://localhost:8080` |

配置校验：`xray -test -config /usr/local/etc/xray/config.json` 通过。`X-Forwarded-For ... ignoring it`
为无害 warning；入站 WS 加 `trustedXForwardedFor` 反报 potentially forged，已撤回。
`--protocol http2` 实测 1/8 成功，已恢复 QUIC。

## 3. Mac 侧

- `nodes.json`：`LA-CF-WS` 的 address/serverName/host 保持 `sub.example.com`；`LA-REALITY`、
  `LA-REALITY-2053` 换新地址/公钥/shortId；删旧 hy2 与 `LA-REALITY-22`；备份
  `nodes.json.bak-before-newvps`
- `nodes.json` 校验通过并重载；`loglevel` debug→warning
- `panel/server.py`：手动 pinned 只记不健康日志，永不自动解锁、不切换（备份
  `panel/server.py.bak-pin-20261215`，语法校验通过，面板重启）；当前 pinned `LA-CF-WS`
- 实测回切后 8/8 次 gstatic 204，1.09–1.57 s，出口 `203.0.113.10`
- VNC 脚本目录：`/Users/USER/xary-vnc/`

## 4. Windows 侧

- `%APPDATA%\dsh-proxy\client-tcp.json`：`203.0.113.10:2053`，新 publicKey/shortId，UUID 为占位值
- `auto-switch.ps1`：内核不在运行时兜底启动 `cf`（原来 `tcp`）；ProxyOverride 换新地址
- `start-proxy.ps1`、`switch.ps1`：ProxyOverride 换新地址
- `auto-pin.json`：`{"id":"cf","at":"2026-12-15T16:31:08"}`，锁定 `LA-CF-WS`
- 守护 `-Watch` 单实例，xray 以 `client-cf.json` 运行监听 127.0.0.1:10809；auto.log
  「守护启动，间隔 60s，健康阈值 8s」「已锁定 cf，跳过自动切换」
- 改动前备份：`*.bak-2026-12-15`
- 实测：cloudflare trace `ip=203.0.113.10 loc=US colo=LAX warp=off`；api.ipify.org 同；
  chatgpt.com 200，3.74 s

## 5. 手机端

- 主用：LA-CF-WS（VLESS + WS + TLS，`sub.example.com:443`，path `/ws`，host/sni
  `sub.example.com`，fp `chrome`），走 Cloudflare 隧道，任何网络都可用
- 备用：LA-REALITY-2053（`203.0.113.10:2053`，REALITY，flow `xtls-rprx-vision`，SNI
  `www.cloudflare.com`）
- 旧的 hy2 节点（443/8443）与 `LA-REALITY-22` 均已删除

## 6. 本轮做的事

1. 12-15 15:57 新机重建、旧机被重装
2. cloudflared 命名隧道恢复（token）
3. Mac `nodes.json` / `server.py` 更新并 pin
4. Windows 配置更新并 pin cf
5. 三端实测出口 `203.0.113.10`

## 7. 为什么 pin 不再自动解锁

当天 16:11 左右，自动选路在 REALITY 直连首包要十几秒的网络里连续三轮不健康，把锁定的
`LA-CF-WS` 自动解掉并切到 `LA-REALITY-2053`，结果出口整体失效数分钟。之后改成：锁定节点仍每轮
探测并写日志，但绝不自动解锁、绝不自动切换——只有手动选节点才会改变 pin。
