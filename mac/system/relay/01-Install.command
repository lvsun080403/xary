#!/bin/zsh
set -eu
cd "${0:A:h}"
echo 'Xary ChatGPT Relay 1.0.0 · 安装'
echo '仅在这台 Mac 的当前用户启用 Xary 时，转发主域名 chatgpt.com 的直接连接。'
[[ -f relay-manifest.txt ]] || { echo "缺少组件清单"; exit 1; }
 /usr/bin/shasum -a 256 -c relay-manifest.txt >/dev/null || { echo '文件校验失败，未安装。请重新解压原始 ZIP。';exit 1; }
/bin/zsh system/run.sh install
/bin/zsh ./02-Check.command
