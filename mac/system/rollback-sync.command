#!/bin/zsh
set -eu
label=local.xary.proxy-sync
agent="$HOME/Library/LaunchAgents/$label.plist"
root="$HOME/Library/Application Support/XaryProxySync"
domain="gui/$(/usr/bin/id -u)"
if [[ ! -f "$agent" && ! -e "$root" ]]; then
    echo '同步服务已撤销。'
    exit 0
fi
if [[ ! -x "$root/XaryProxySync" || ! -f "$agent" ]]; then
    echo '安装文件不完整，未执行修改。'
    exit 1
fi
if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
    /bin/launchctl bootout "$domain/$label"
fi
for i in {1..20}; do
    if ! /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then break; fi
    sleep 0.25
done
if /bin/launchctl print "$domain/$label" >/dev/null 2>&1; then
    echo '服务仍在退出，请稍后再试。'
    exit 1
fi
"$root/XaryProxySync" --remove
archive="$root.disabled-$(/bin/date +%Y%m%d-%H%M%S)"
/bin/mv "$agent" "$root/"
/bin/mv "$root" "$archive"
echo '已撤销当前用户的自动代理同步。Xary 原有的系统代理和分流规则保持不变。'
echo '已运行的应用需退出并重新打开，才能使用恢复后的环境。'
