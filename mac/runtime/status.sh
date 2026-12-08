#!/bin/bash
# One screen of truth: pid, ports, mode, last log lines, active node (redacted).
set -uo pipefail
cd "$(dirname "$0")" || exit 1

pid=""
[ -f xray.pid ] && pid=$(cat xray.pid) && { kill -0 "$pid" 2>/dev/null || pid=""; }

printf 'core      %s\n' "${pid:+running, pid $pid}${pid:-stopped}"
printf 'mode      %s\n' "$(cat mode.txt 2>/dev/null || echo rule)"
printf 'socks     %s\n' "$(nc -z 127.0.0.1 10809 2>/dev/null && echo 'up   127.0.0.1:10809' || echo 'down 127.0.0.1:10809')"
printf 'http      %s\n' "$(nc -z 127.0.0.1 10810 2>/dev/null && echo 'up   127.0.0.1:10810' || echo 'down 127.0.0.1:10810')"
printf 'panel     %s\n' "$(nc -z 127.0.0.1 2080 2>/dev/null && echo 'up   127.0.0.1:2080' || echo 'down 127.0.0.1:2080')"

if [ -f node.json ] && command -v python3 >/dev/null; then
  python3 - <<'PY'
import json
n = json.load(open("node.json"))
print("node      %s  %s:%s  %s" % (n.get("name", "?"), n.get("address", "?"),
                                  n.get("port", "?"), n.get("type", "vless")))
PY
fi

echo "--- last 20 log lines ---"
[ -f xray.log ] && tail -n 20 xray.log || echo "(no xray.log)"
