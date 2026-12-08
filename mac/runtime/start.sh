#!/bin/bash
# Start the core without the panel or the system proxy.
# Rebuilds config.json first, so node.json / routing-source.json / mode.txt always win.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

if [ -f xray.pid ] && kill -0 "$(cat xray.pid)" 2>/dev/null; then
  echo "already running (pid $(cat xray.pid))"
  exit 0
fi

command -v python3 >/dev/null || { echo "python3 not found"; exit 1; }
python3 make-config.py || exit 1

if ! ./xray run -test -c config.json | grep -q "Configuration OK"; then
  echo "config invalid:"
  ./xray run -test -c config.json
  exit 1
fi

[ -f xray.log ] && [ "$(wc -c <xray.log)" -gt 5242880 ] && : >xray.log

nohup ./xray run -c config.json >>xray.log 2>&1 &
pid=$!
echo "$pid" >xray.pid

for _ in $(seq 1 60); do
  if nc -z 127.0.0.1 10809 2>/dev/null; then
    echo "started pid $pid, socks5 127.0.0.1:10809 http 127.0.0.1:10810"
    exit 0
  fi
  sleep 0.15
done

echo "started pid $pid, but 10809 is not listening yet — tail xray.log"
exit 0
