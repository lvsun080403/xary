#!/bin/zsh
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:A:h}"
directory='/Library/Application Support/XaryChatGPTRelay'
stateFile='/private/var/run/local.xary.chatgpt-relay.status'
plist='/Library/LaunchDaemons/local.xary.chatgpt-relay.plist'
echo 'Xary ChatGPT Relay 1.0.0 · 当前状态'
if [[ ! -f "$plist" || ! -x "$directory/XaryChatGPTRelay" || ! -f "$directory/owner" ]]; then
 echo '尚未安装或已卸载。安装请双击 01-Install.command。'
 exit 0
fi
if [[ "$(<"$directory/owner")" != "XaryChatGPTRelay-1.0.0/$UID" ]]; then
 echo '此服务属于其他 Mac 用户或其他版本。请先核对安装来源。'
 exit 1
fi
for item in XaryChatGPTRelay RelayWorker;do
 if ! /usr/bin/cmp -s "$directory/$item" "bin/$item" || ! /usr/bin/codesign --verify --strict "$directory/$item";then
  echo "安装文件与本包不一致或签名检查失败  $item"
  exit 1
 fi
done
echo '安装文件与本包一致，两个程序的本地签名均通过。'
if ! /bin/launchctl print system/local.xary.chatgpt-relay 2>/dev/null | /usr/bin/grep -q 'state = running'; then
 echo '启动项没有运行。请先检查系统设置中的后台项目是否允许该服务。'
 exit 1
fi
s='starting'
if [[ -f "$stateFile" ]];then s=$(<"$stateFile");fi
echo "服务状态  $s"
case "$s" in
 active) echo '服务已将 chatgpt.com 的 TCP 443 直连请求转交 Xary。正在检查 TLS 和远程连接入口。';;
 paused) echo '已暂停。双击 04-Resume.command 恢复。';exit 0;;
 system-proxy-off|core-off|waiting-for-xary) echo '服务在待机。请检查 Xary 内核和系统代理是否已开启。';exit 0;;
 direct-mode) echo 'Xary 当前为全部直连。切回规则分流可恢复转发。';exit 0;;
 different-user) echo '安装服务的用户没有登录到前台。';exit 0;;
 local-port-unavailable) echo '本机回环 443 或临时端口被占用。服务不会抢占。';exit 1;;
 other-domain-rule) echo '已存在其他 chatgpt.com 域名规则。服务保留了原设置。';exit 1;;
 waiting-for-dns) echo '等待有效的系统 IPv4 DNS 地址。';exit 0;;
 *) echo '请等 10 秒再查。若状态不变，先暂停并检查网络。';exit 1;;
esac
if ! /usr/sbin/scutil --dns | /usr/bin/grep -qE 'domain[[:space:]]*:[[:space:]]*chatgpt\.com$';then
 echo '没有找到临时解析项，请稍后重试。';exit 1
fi
key=$(/usr/bin/openssl rand -base64 16)
if ! response=$(/usr/bin/curl -q --http1.1 --noproxy '*' --connect-timeout 7 --max-time 11 -sS -o /dev/null -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H "Sec-WebSocket-Key: $key" -w '%{remote_ip} %{ssl_verify_result} %{http_code} %{time_total}' 'https://chatgpt.com/backend-api/codex/remote/control/client'); then
 echo '连接入口测试失败。请检查 Xary 节点，遇到证书警告不要跳过验证。';exit 1
fi
read -r endpoint tls code seconds <<< "$response"
if [[ "$endpoint" != '127.0.0.1' || "$tls" != 0 ]];then
 echo '本次请求没有通过预期回环地址或证书未通过验证。';exit 1
fi
echo "已确认本机转发及证书验证。远程入口返回 HTTP $code，耗时 $seconds 秒。"
case "$code" in
 400|401) echo '测试未发送登录凭据。此响应能证明入口可达，设备连接以 ChatGPT 中的状态为准。';;
 403) echo '网络已通，但服务器拒绝本次无凭据请求。请在 ChatGPT 内重试。';;
 *) echo '入口响应与预期不同，请在 ChatGPT 中确认设备是否可以连接。';;
esac
