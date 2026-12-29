#!/bin/bash
# macOS, read-only. No raw log lines, proxy credentials, host IDs or chat text are printed.
set -u
export LC_ALL=C
if [ "$(uname -s)" != Darwin ]; then echo '请在 Mac 的终端运行此脚本。'; exit 2; fi
echo 'Codex / Mac 只读检查 v1'
date -u '+UTC %Y-%m-%d %H:%M:%S'
/usr/bin/sw_vers -productVersion
for app in ChatGPT Codex codex; do
  printf '%s processes=%d\n' "$app" "$(/usr/bin/pgrep -x "$app" | wc -l)"
done
/usr/sbin/scutil --proxy | awk '$1 ~ /^(HTTPSEnable|HTTPSPort|SOCKSEnable|SOCKSPort|ProxyAutoConfigEnable)$/ {print $1,$3}'
echo '近 20 分钟应用日志事件计数（同一故障可重复记录，0 不代表已连通）'
cutoff=$(date -u -v-20M +%Y-%m-%dT%H:%M:%S)
for app in Codex ChatGPT; do
  dir="$HOME/Library/Logs/$app"
  if [ ! -d "$dir" ]; then echo "$app 日志目录不可用"; continue; fi
  echo "$app"
  find "$dir" -type f -name '*.log' -mmin -21 -exec tail -n 8000 {} \; 2>/dev/null |
  awk -v start="$cutoff" '
   /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ && substr($0,1,19)>=start && substr($0,20,10)~/Z/ {
    n++; s=tolower($0)
    t=substr($0,1,19)"Z"
    if(s~/remote environment is offline/) {offline++; if(t>last["offline"]) last["offline"]=t}
    if(s~/stream became unknown/) {unknown++; if(t>last["unknown"]) last["unknown"]=t}
    if(s~/sequence gap detected|gap replay timed out/) {gap++; if(t>last["gap"]) last["gap"]=t}
    if(s~/opening handshake has timed out/) {handshake++; if(t>last["handshake"]) last["handshake"]=t}
    if(s~/failed to hydrate thread|thread_resume_failed|timed out waiting for mcp response to thread\/(list|resume|turns\/list|read)/) {load++; if(t>last["load_fail"]) last["load_fail"]=t}
    if(s~/hostid=durable/ && s~/next=error/) {durable++; if(t>last["durable_error"]) last["durable_error"]=t}
    if(s~/local work executor rendezvous unavailable/) {executor++; if(t>last["executor_retry"]) last["executor_retry"]=t}
    if(s~/hostid=remote-control:/ && s~/next=connected/) {opened++; if(t>last["remote_connected"]) last["remote_connected"]=t}
   }
   END{printf "lines=%d offline=%d unknown=%d gaps=%d handshake=%d load_fail=%d durable_error=%d executor_retry=%d remote_connected=%d\n",n,offline,unknown,gap,handshake,load,durable,executor,opened
    for(k in last) print "latest_utc",k,last[k]
   }'
done
probe() {
  local mode="$1" domain="$2" path="$3" result rc
  shift 3
  result=$(/usr/bin/curl -q -s -o /dev/null -w 'HTTP=%{http_code} TCP=%{time_connect} TLS=%{time_appconnect} first=%{time_starttransfer} total=%{time_total}' --connect-timeout 5 --max-time 9 "$@" "https://$domain/$path")
  rc=$?
  printf '%s %s %s curl=%d\n' "$mode" "$domain" "$result" "$rc"
}
for h in chatgpt.com codex-cloud-backend.chatgpt.com codex-cloud-environments.chatgpt.com; do
  path=''
  if [ "$h" = chatgpt.com ]; then path=robots.txt; fi
  probe '无显式代理' "$h" "$path" --noproxy '*' &
  if /usr/bin/nc -z -w 1 127.0.0.1 10810 >/dev/null 2>&1; then
    probe 'Xary-10810' "$h" "$path" --proxy http://127.0.0.1:10810 --noproxy '' &
  fi
done
wait
echo 'curl=0 表示收到 HTTPS 响应。401/403/404 不能证明已登录或正文已同步。缺少 Xary-10810 行表示该端口未监听。'
echo '无显式代理仍可能经过 hosts 或虚拟网卡。请只分享上方汇总和打开正文的等待秒数。'
