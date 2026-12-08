#!/usr/bin/env python3
"""pathcheck.py — 换 IP / 换端口后 30 秒验收这条链路值不值得用。

用法:
    python3 pathcheck.py 203.0.113.10            # 默认测 443
    python3 pathcheck.py 203.0.113.10 8443
    python3 pathcheck.py 203.0.113.10 443 --sni www.bing.com

三项指标:
    1. ICMP 丢包率      ping 40 包
    2. TCP 建连成功率   SYN 10 次，并给出 P50 建连耗时
    3. TLS 握手成功率   openssl s_client 5 次（可指定 SNI）

判定线:
    丢包 <2% 且 TCP 10/10 且 TLS 5/5   → 链路健康，可上 hy2/REALITY
    丢包 <8% 且 TCP >=8/10             → 可用，QUIC 优先（抗丢包）
    其余                                → 换 IP 或套 CDN，别再调客户端
"""
import socket
import ssl
import subprocess
import sys
import time

host = sys.argv[1] if len(sys.argv) > 1 else "203.0.113.10"
port = int(sys.argv[2]) if len(sys.argv) > 2 else 443
sni = host
if "--sni" in sys.argv:
    sni = sys.argv[sys.argv.index("--sni") + 1]


def icmp_loss(n=40):
    out = subprocess.run(
        ["ping", "-c", str(n), "-i", "0.25", "-t", str(n + 10), host],
        capture_output=True, text=True,
    ).stdout
    for line in out.splitlines():
        if "packet loss" in line:
            try:
                return float(line.split("%")[0].split()[-1])
            except ValueError:
                pass
    return 100.0


def tcp_probe(n=10, timeout=6.0):
    times, ok = [], 0
    for _ in range(n):
        s = socket.socket()
        s.settimeout(timeout)
        t0 = time.time()
        try:
            s.connect((host, port))
            ok += 1
            times.append((time.time() - t0) * 1000)
        except Exception:
            pass
        finally:
            s.close()
    times.sort()
    p50 = times[len(times) // 2] if times else None
    return ok, n, p50


def tls_probe(n=5, timeout=8.0):
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    ok, times = 0, []
    for _ in range(n):
        t0 = time.time()
        try:
            with socket.create_connection((host, port), timeout=timeout) as raw:
                with ctx.wrap_socket(raw, server_hostname=sni):
                    ok += 1
                    times.append((time.time() - t0) * 1000)
        except Exception:
            pass
    times.sort()
    p50 = times[len(times) // 2] if times else None
    return ok, n, p50


def main():
    loss = icmp_loss()
    tok, tn, tp50 = tcp_probe()
    sok, sn, sp50 = tls_probe()

    print(f"target      {host}:{port}  (sni={sni})")
    print(f"icmp loss   {loss:.0f}%")
    print(f"tcp         {tok}/{tn}  p50={'-' if tp50 is None else f'{tp50:.0f}ms'}")
    print(f"tls         {sok}/{sn}  p50={'-' if sp50 is None else f'{sp50:.0f}ms'}")

    if loss < 2 and tok == tn and sok == sn:
        verdict = "链路健康 → 直接上 hy2/REALITY"
    elif loss < 8 and tok >= tn * 0.8:
        verdict = "可用但不稳 → 用 QUIC(hy2) 抗丢包，别用纯 TCP"
    else:
        verdict = "不可用 → 换 IP 或套 Cloudflare CDN，客户端不要再调"
    print(f"verdict     {verdict}")


if __name__ == "__main__":
    main()
