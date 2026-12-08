#!/bin/bash
# Stop the core. Does not touch the system proxy — use the panel or service.sh for that.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

if [ ! -f xray.pid ]; then
  echo "not running (no xray.pid)"
  exit 0
fi

pid=$(cat xray.pid)
if ! kill -0 "$pid" 2>/dev/null; then
  rm -f xray.pid
  echo "not running (stale pid $pid)"
  exit 0
fi

kill -TERM "$pid"
for _ in $(seq 1 30); do
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.1
done

if kill -0 "$pid" 2>/dev/null; then
  kill -KILL "$pid" 2>/dev/null
  echo "killed pid $pid (did not exit on TERM)"
else
  echo "stopped pid $pid"
fi
rm -f xray.pid
