#!/bin/sh
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
unset CDPATH ENV BASH_ENV
umask 022
label=local.xary.chatgpt-relay
dest='/Library/Application Support/XaryChatGPTRelay'
plist="/Library/LaunchDaemons/$label.plist"
state="/private/var/run/$label.status"
marker='XaryChatGPTRelay-1.0.0'
sup='59d75ccf1de78653b222222e5d02aa0f243de8bbc0d1fb1743c35eff7a33ecc3'
worker='2beb5dec1f584e63288bdebec76e6ac7f987eb04da998f997b9c1c202059caad'
fail(){ printf '%s\n' "$1" >&2; exit 1; }
[ "$(/usr/bin/id -u)" = 0 ] || fail '需要系统管理员授权。'
[ "$#" = 3 ] || fail '参数不完整。'
mode="$1"
owner="$2"
input="$3"
case "$owner" in ''|*[!0-9]*) fail '用户 ID 不正确。';; esac
[ "$owner" -ge 501 ] && [ "$owner" = "$(/usr/bin/stat -f %u /dev/console)" ] || fail '请由当前登录的用户操作。'
matches(){
 result=$(/usr/bin/shasum -a 256 "$1") || return 1
 [ "${result%% *}" = "$2" ]
}
is_owned(){
 [ -d "$dest" ] && [ ! -L "$dest" ] && [ -f "$dest/owner" ] && [ ! -L "$dest/owner" ] && [ "$(/usr/bin/stat -f %u "$dest")" = 0 ] && [ "$(/bin/cat "$dest/owner")" = "$marker/$owner" ]
}
loaded(){ /bin/launchctl print "system/$label" >/dev/null 2>&1; }
stopservice(){
 if loaded; then
  /bin/launchctl bootout "system/$label" || return 1
  for i in 1 2 3 4 5 6 7 8; do
   if ! loaded; then return 0; fi
   /bin/sleep 1
  done
  return 1
 fi
 return 0
}
remove_known(){
 for path in "$plist" "$dest/RelayWorker" "$dest/XaryChatGPTRelay" "$dest/owner" "$state"; do
  if [ -f "$path" ] && [ ! -L "$path" ]; then /bin/unlink "$path"; fi
 done
 if [ -d "$dest" ]; then /bin/rmdir "$dest" 2>/dev/null || echo '已保留不属于服务的其他文件。'; fi
}
case "$mode" in
 uninstall)
  if [ ! -e "$dest" ] && [ ! -e "$plist" ] && ! loaded ; then echo '服务没有安装。';exit 0; fi
  is_owned || fail '标记或用户不符合，未卸载。'
  if [ -e "$plist" ]; then
   [ ! -L "$plist" ] && [ "$(/usr/bin/plutil -extract Label raw "$plist")" = "$label" ] && [ "$(/usr/bin/plutil -extract ProgramArguments.0 raw "$plist")" = "$dest/XaryChatGPTRelay" ] || fail '启动项不是此服务，未改动。'
  fi
  stopservice || fail '卸载停止，服务仍在运行。'
  remove_known
  echo '已卸载 Xary ChatGPT Relay，原有 Xary 和配对保留。'
  exit 0;;
 install) ;;
 *) fail '未知操作。';;
esac
if [ -e "$dest" ] || [ -L "$dest" ] || [ -e "$plist" ] || [ -L "$plist" ] || loaded; then
 if is_owned && [ -f "$plist" ] && matches "$dest/XaryChatGPTRelay" "$sup" && matches "$dest/RelayWorker" "$worker" && loaded; then
  echo '相同版本已经安装，无需重复安装。';exit 0
 fi
 fail '检测到同名文件或其他版本，已保留原状。请核对后先卸载原版本。'
fi
[ ! -e "$state" ] && [ ! -L "$state" ] || fail '存在同名状态文件，请核对。'
case "$input" in /private/tmp/XaryChatGPT.*) ;; *) fail '临时目录不匹配。';; esac
[ -d "$input" ] && [ ! -L "$input" ] && [ "$(/usr/bin/stat -f %u "$input")" = "$owner" ] || fail '暂存目录归属不正确。'
for name in XaryChatGPTRelay RelayWorker; do
 [ -f "$input/$name" ] && [ ! -L "$input/$name" ] || fail '缺少安装文件。'
done
/bin/mkdir -m 0755 "$dest"
committed=0
rollback(){
 if [ "$committed" = 0 ]; then
  if stopservice; then remove_known; else echo '启动项仍在运行。请使用卸载程序。' >&2;fi
 fi
}
trap rollback EXIT
trap 'exit 1' INT TERM HUP
printf '%s/%s\n' "$marker" "$owner" > "$dest/owner"
for name in XaryChatGPTRelay RelayWorker; do
 /usr/bin/install -o root -g wheel -m 0755 "$input/$name" "$dest/$name"
 /usr/bin/codesign --verify --strict "$dest/$name"
done
matches "$dest/XaryChatGPTRelay" "$sup" && matches "$dest/RelayWorker" "$worker" || fail '二进制校验失败。'
/bin/cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>$dest/XaryChatGPTRelay</string><string>--service</string><string>$owner</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ProcessType</key><string>Background</string>
<key>ThrottleInterval</key><integer>15</integer>
<key>ExitTimeOut</key><integer>8</integer>
<key>StandardOutPath</key><string>/dev/null</string>
<key>StandardErrorPath</key><string>/dev/null</string>
</dict></plist>
PLIST
/usr/sbin/chown root:wheel "$plist"
/bin/chmod 0644 "$plist"
/usr/bin/plutil -lint "$plist" >/dev/null
/bin/launchctl bootstrap system "$plist"
current=''
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do
 /bin/sleep 1
 if [ -f "$state" ]; then current=$(/bin/cat "$state"); fi
 case "$current" in
  active|paused|system-proxy-off|direct-mode|core-off|different-user|waiting-for-dns) break ;;
 esac
done
loaded || fail '启动项未能正常运行，正在回退。'
case "$current" in
 active|paused|system-proxy-off|direct-mode|core-off|different-user|waiting-for-dns) committed=1 ;;
 *) fail "服务自检未通过 ($current)，正在回退。" ;;
esac
printf 'Xary ChatGPT Relay 1.0.0 已安装，当前状态 %s。\n' "$current"
