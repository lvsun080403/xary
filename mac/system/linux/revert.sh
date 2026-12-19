#!/bin/sh
set -eu
cd /root/xary-tcp-v9-20261219
sysctl -p ./original.conf
for f in /etc/modules-load.d/90-xary-bbr.conf /etc/sysctl.d/90-xary-bbr.conf; do
 if test -f "$f" && test -f "./$(basename "$(dirname "$f")").txt" && cmp -s "$f" "./$(basename "$(dirname "$f")").txt"; then
  mv "$f" "./$(basename "$(dirname "$f")").disabled"
 fi
done
