#!/bin/zsh
set -eu
cd "${0:A:h}"
d="$HOME/Library/Application Support/XaryChatGPTRelay"
marker='/Library/Application Support/XaryChatGPTRelay/owner'
[[ -f "$marker" && "$(<"$marker")" = "XaryChatGPTRelay-1.0.0/$UID" ]] || { echo '当前用户未安装此版本。';exit 1; }
[[ ! -L "$d" ]] || { echo '发现异常路径，已停止。'; exit 1; }
umask 077
/bin/mkdir -p "$d"
if [[ ! -e "$d/paused" && ! -L "$d/paused" ]];then
 (set -C; printf '%s\n' 'XaryChatGPTRelay-paused' > "$d/paused")
fi
for n in {1..10};do
 s='/private/var/run/local.xary.chatgpt-relay.status'
 if [[ -f "$s" && "$(<"$s")" != active ]]; then echo '已暂停。Xary 的系统代理和路由规则保持原状。';exit 0;fi
 /bin/sleep 1
done
echo '已记录暂停请求，请使用 02-Check.command 核对。'
