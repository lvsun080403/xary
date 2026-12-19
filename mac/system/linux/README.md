# Linux 服务器配置和回滚

本目录归档 Debian 12 VPS 上的 BBR 配置。现有服务器已启用，Mac 和 Windows 无需运行这些命令。服务器备份目录沿用实际部署时的 v9 名称。

## 只读检查

在服务器管理员终端执行，预期依次为 bbr、fq_codel 和两个 active。

```sh
sysctl -n net.ipv4.tcp_congestion_control
sysctl -n net.core.default_qdisc
systemctl is-active xray cloudflared
```

## 同等环境恢复

仅迁移至新的 Debian 服务器时，将本目录单独复制到服务器，进入复制后的目录以管理员身份执行。前置检查要求默认算法为 CUBIC，队列为 fq_codel。若已有目标配置或备份目录，请先核对，脚本将停止而不覆盖。

```sh
(
  set -eu
  test "$(id -u)" = 0
  test "$(sysctl -n net.ipv4.tcp_congestion_control)" = cubic
  test "$(sysctl -n net.core.default_qdisc)" = fq_codel
  d=/root/xary-tcp-v9-20261219
  a=/etc/modules-load.d/90-xary-bbr.conf
  b=/etc/sysctl.d/90-xary-bbr.conf
  for f in "$d" "$a" "$b"; do test ! -e "$f"; test ! -L "$f"; done
  modprobe tcp_bbr
  umask 077
  mkdir "$d"
  sysctl net.ipv4.tcp_congestion_control > "$d/original.conf"
  cmp original.conf "$d/original.conf"
  install -m 700 revert.sh "$d/revert.sh"
  install -m 600 modules-load.d/90-xary-bbr.conf "$d/modules-load.d.txt"
  install -m 600 sysctl.d/90-xary-bbr.conf "$d/sysctl.d.txt"
  trap 'sh "$d/revert.sh"' EXIT
  install -m 644 "$d/modules-load.d.txt" "$a"
  install -m 644 "$d/sysctl.d.txt" "$b"
  sysctl -p "$b"
  test "$(sysctl -n net.ipv4.tcp_congestion_control)" = bbr
  trap - EXIT
)
```

## 回滚至原算法

确认是目标 VPS，服务器备份目录中有 original.conf、revert.sh、modules-load.d.txt 和 sysctl.d.txt。恢复脚本会切回 CUBIC，仅移走仍和备份匹配的两份启动配置。若曾手改，请核对文件，避免重启时载入其他值。

```sh
/root/xary-tcp-v9-20261219/revert.sh
sysctl -n net.ipv4.tcp_congestion_control
```

服务器回滚无需撤销 Mac 同步服务。现有连接可能继续使用旧算法。
