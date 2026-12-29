#!/bin/zsh
set -eu
cd "${0:A:h}"
export LC_ALL=C
opts=(-Wall -Wextra -Werror -O2 -fstack-protector-strong -D_FORTIFY_SOURCE=2 -mmacosx-version-min=14.0)
/usr/bin/clang "${opts[@]}" -std=c11 -D_DARWIN_C_SOURCE RelayWorker.c -o RelayWorker
/usr/bin/clang "${opts[@]}" -fobjc-arc -framework SystemConfiguration -framework Foundation Supervisor.m -o XaryChatGPTRelay
for name in XaryChatGPTRelay RelayWorker; do
  /usr/bin/codesign --force --sign - --options runtime --timestamp=none "$name"
  /usr/bin/codesign --verify --strict "$name"
done
