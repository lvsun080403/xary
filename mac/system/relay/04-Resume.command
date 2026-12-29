#!/bin/zsh
set -eu
cd "${0:A:h}"
gate="$HOME/Library/Application Support/XaryChatGPTRelay/paused"
if [[ -e "$gate" || -L "$gate" ]];then
 [[ -f "$gate" && ! -L "$gate" && ! -L "${gate:h}" && "$(<"$gate")" = XaryChatGPTRelay-paused ]] || { echo '暂停标记不符合预期，请核对。';exit 1; }
 /bin/unlink "$gate"
 /bin/rmdir "${gate:h}" 2>/dev/null || true
fi
for n in {1..10};do
 s='/private/var/run/local.xary.chatgpt-relay.status'
 if [[ -f "$s" && "$(<"$s")" != paused ]];then break;fi
 /bin/sleep 1
done
/bin/zsh ./02-Check.command
