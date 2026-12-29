#!/bin/zsh
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:A:h:h}"
action="${1:-}"
case "$action" in
 install)
  [[ -x "$HOME/Applications/XaryNative.app/Contents/Resources/runtime/xray" ]] || { echo '找不到 XaryNative，请先将它安装到当前用户的「应用程序」。';exit 1; }
  [[ "$(/usr/bin/uname -m)" = arm64 ]] || { echo '本包用于 Apple 芯片的 Mac。';exit 1; }
  /usr/bin/codesign --verify --strict ./bin/XaryChatGPTRelay
  /usr/bin/codesign --verify --strict ./bin/RelayWorker
  ./bin/XaryChatGPTRelay --selftest >/dev/null
  echo '正在安装。管理员密码请只在 macOS 系统框中输入。';;
 uninstall) echo '正在卸载网络辅助服务。不会改动 Xary 的配置和配对。';;
 *) echo '未知操作。'; exit 1;;
esac
stage=$(/usr/bin/mktemp -d /private/tmp/XaryChatGPT.XXXXXXXX)
cleanupStage(){
 for name in manage.sh XaryChatGPTRelay RelayWorker; do
  if [[ -f "$stage/$name" ]]; then /bin/unlink "$stage/$name"; fi
 done
 /bin/rmdir "$stage" 2>/dev/null || true
}
trap cleanupStage EXIT
/bin/cp ./system/manage.sh "$stage/manage.sh"
if [[ "$action" = install ]]; then
 /bin/cp ./bin/XaryChatGPTRelay ./bin/RelayWorker "$stage/"
fi
/usr/bin/osascript ./system/authorize.applescript "$stage" "$action" "$(/usr/bin/id -u)"
if [[ "$action" = uninstall ]]; then
 gate="$HOME/Library/Application Support/XaryChatGPTRelay/paused"
 if [[ -f "$gate" && ! -L "$gate" && "$(<"$gate")" = XaryChatGPTRelay-paused ]]; then
  /bin/unlink "$gate"
  /bin/rmdir "${gate:h}" 2>/dev/null || true
 fi
fi
