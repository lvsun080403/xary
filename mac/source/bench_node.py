#!/usr/bin/env python3
"""换节点 + 一条命令出对照数据。
用法: python3 bench_node.py "vless://..."
做的事情: 解析链接 -> 写 node.json/nodes.json -> 重建 config -> 重启内核 -> 测 TCP 建连/Google TTFB/下载速度
"""
import base64
import json
import os
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.request

RT = os.environ.get("XARY_HOME") or os.path.expanduser(
    "~/Applications/XaryNative.app/Contents/Resources/runtime")
PANEL = "http://127.0.0.1:2080"


def parse_link(link):
    u = urllib.parse.urlparse(link.strip())
    q = urllib.parse.parse_qs(u.query)
    g = lambda k, d="": (q.get(k, [d])[0])
    return {
        "name": urllib.parse.unquote(u.fragment) or "node",
        "address": u.hostname,
        "port": int(u.port or 443),
        "uuid": urllib.parse.unquote(u.username or ""),
        "publicKey": g("pbk"),
        "shortId": g("sid"),
        "serverName": g("sni") or g("host"),
        "spiderX": g("spx") or "/",
        "fingerprint": g("fp", "chrome"),
        "flow": g("flow"),
        "security": g("security", "reality"),
        "network": g("type", "tcp"),
        "socksPort": 10809,
        "httpPort": 10810,
    }


def apply_node(node):
    for f in ("node.json", "nodes.json"):
        p = os.path.join(RT, f)
        data = node if f == "nodes.json" else {k: v for k, v in node.items()}
        if f == "nodes.json":
            data = [node]
        else:
            data = {k: node[k] for k in ("address", "port", "uuid", "publicKey", "shortId",
                                         "serverName", "spiderX", "fingerprint", "flow",
                                         "socksPort", "httpPort")}
        json.dump(data, open(p, "w"), indent=2, ensure_ascii=False)
    subprocess.run(["python3", os.path.join(RT, "make-config.py")], check=False,
                   stdout=subprocess.DEVNULL)
    req = urllib.request.Request(PANEL + "/api/core", data=b'{"action":"restart"}',
                                 method="POST")
    urllib.request.urlopen(req, timeout=120).read()


def tcp_times(host, port, n=3, timeout=20):
    out = []
    for _ in range(n):
        s = socket.socket()
        s.settimeout(timeout)
        t = time.time()
        try:
            s.connect((host, port))
            out.append(round((time.time() - t) * 1000))
        except Exception:
            out.append(None)
        finally:
            s.close()
    return out


def curl(url, args, timeout=30):
    cmd = ["curl", "-s", "-o", "/dev/null", "-m", str(timeout), "-x",
           "http://127.0.0.1:10810"] + args + [url]
    t = time.time()
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.stdout.strip(), round(time.time() - t, 2), p.returncode


def main():
    link = sys.argv[1]
    node = parse_link(link)
    print(f"[节点] {node['name']}  {node['address']}:{node['port']}  sni={node['serverName']}  sid={node['shortId']}")
    apply_node(node)
    print("[已应用] config 重建 + 内核重启")

    tt = tcp_times(node["address"], node["port"])
    print(f"[TCP 建连] {tt} ms")

    ok = 0
    ttfbs = []
    for _ in range(3):
        out, el, rc = curl("https://www.gstatic.com/generate_204",
                           ["-w", "%{http_code} %{time_starttransfer}"], 20)
        code = out.split()[0] if out else "000"
        if code == "204":
            ok += 1
            try:
                ttfbs.append(float(out.split()[1]))
            except Exception:
                pass
    print(f"[Google 204] {ok}/3 成功" + (f"  首字节 {round(min(ttfbs)*1000)} ms" if ttfbs else ""))

    if ok:
        out, el, rc = curl("https://speed.cloudflare.com/__down?bytes=20000000",
                           ["-w", "%{speed_download}"], 25)
        try:
            mbps = round(float(out) * 8 / 1e6, 2)
        except Exception:
            mbps = 0
        print(f"[下载] {mbps} Mbps  ({el}s)")
        out, el, rc = curl("https://www.cloudflare.com/cdn-cgi/trace", ["-w", ""], 15)
        for line in out.splitlines():
            if line.startswith(("ip=", "loc=", "colo=")):
                print("   " + line)
    else:
        print("[下载] 跳过：代理不通")


if __name__ == "__main__":
    main()
