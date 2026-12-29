#!/bin/zsh
set -eu
cd "${0:A:h}"
echo '卸载后，这台 Mac 直连 chatgpt.com 的程序将恢复使用原网络路径。正在使用的远程控制连接可能中断。'
echo '仅移除 Xary ChatGPT Relay，不会卸载 Xary、删除配对或改动分流规则。'
echo '如需继续，请在 macOS 的系统授权框确认。'
/bin/zsh system/run.sh uninstall
