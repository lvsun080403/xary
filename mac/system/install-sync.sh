#!/bin/bash
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
label=local.xary.proxy-sync
dest="$HOME/Library/Application Support/XaryProxySync"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
if [[ -x "$dest/XaryProxySync" && -f "$plist" ]] && cmp -s "$dest/XaryProxySync" "$here/XaryProxySync"; then
  echo "已有相同版本，保留原文件。"
else
  if [[ -e "$dest" || -e "$plist" ]]; then echo "已有不同版本或不完整的安装，请先备份并撤销旧同步服务。"; exit 1; fi
  test -x "$HOME/Applications/XaryNative.app/Contents/Resources/runtime/xray" || { echo "请先将 XaryNative.app 安装到 ~/Applications。"; exit 1; }
  "$here/XaryProxySync" --selftest
  mkdir -p "$HOME/Library/LaunchAgents" "$dest"
  install -m 700 "$here/XaryProxySync" "$dest/XaryProxySync"
  cp "$here/$label.plist" "$plist"
  /usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 $dest/XaryProxySync" "$plist"
  plutil -lint "$plist"
fi
launchctl print "$domain/$label" >/dev/null 2>&1 || launchctl bootstrap "$domain" "$plist"
for i in {1..15}; do [[ -s "$dest/status" ]] && break; sleep 1; done
"$dest/XaryProxySync" --check
echo '开启 Xary 系统代理后检查以上四项。全部为 OK 时完全退出 ChatGPT，再从原图标打开。'
