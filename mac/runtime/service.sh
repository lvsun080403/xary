#!/bin/bash
# Thin dispatcher: service.sh start|stop|restart|status|proxy-on|proxy-off
set -uo pipefail
cd "$(dirname "$0")" || exit 1

SVC=${XARY_SERVICE:-}
if [ -z "$SVC" ]; then
  dev=$(/sbin/route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  SVC=$(/usr/sbin/networksetup -listnetworkserviceorder 2>/dev/null |
        awk -v d="$dev" '/^\([0-9]+\)/{sub(/^\([0-9]+\) /,""); name=$0}
                         $0 ~ "Device: "d"\\)" {print name; exit}')
  SVC=${SVC:-Wi-Fi}
fi

proxy_on() {
  /usr/sbin/networksetup -setwebproxy "$SVC" 127.0.0.1 10810
  /usr/sbin/networksetup -setsecurewebproxy "$SVC" 127.0.0.1 10810
  /usr/sbin/networksetup -setsocksfirewallproxy "$SVC" 127.0.0.1 10809
  /usr/sbin/networksetup -setproxybypassdomains "$SVC" 127.0.0.1 localhost '*.local' \
    169.254/16 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12
  echo "proxy on  ($SVC → http 10810 / socks 10809)"
}

proxy_off() {
  /usr/sbin/networksetup -setwebproxystate "$SVC" off
  /usr/sbin/networksetup -setsecurewebproxystate "$SVC" off
  /usr/sbin/networksetup -setsocksfirewallproxystate "$SVC" off
  echo "proxy off ($SVC)"
}

case "${1:-status}" in
  start)     ./start.sh ;;
  stop)      ./stop.sh ;;
  restart)   ./stop.sh; ./start.sh ;;
  status)    ./status.sh ;;
  proxy-on)  proxy_on ;;
  proxy-off) proxy_off ;;
  *) echo "usage: $0 start|stop|restart|status|proxy-on|proxy-off"; exit 2 ;;
esac
