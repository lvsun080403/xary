#!/usr/bin/env python3
"""routing-source.json (v2rayN format) + node.json + settings.json + mode -> config.json

For a VLESS + WebSocket node the generator also races the cached edge, the live A
records and the documented seed list with a real TLS + WebSocket upgrade. The fastest
accepted edge is written to cf-edge.json and used by every WS outbound. If none pass,
the original DNS path is kept. See docs/cf-edge.md and docs/routing.md.
"""
import base64
import copy
import hashlib
import io
import json
import os
import socket
import ssl
import threading
import time

FIELDS = {"Domain": "domain", "Ip": "ip", "Port": "port", "Network": "network",
          "Protocol": "protocol", "Process": "process", "InboundTag": "inboundTag",
          "SourcePort": "sourcePort", "Source": "source"}

EDGE_CACHE_NAME = "cf-edge.json"
# TEST-NET-2 placeholders. Put the edge addresses you actually observed for your
# own Cloudflare service here (or in node.json as cfEdge for a fixed choice).
CF_EDGE_SEEDS = [
    "198.51.100.30", "198.51.100.31", "198.51.100.32",
    "198.51.100.33", "198.51.100.34", "198.51.100.35",
    "198.51.100.36", "198.51.100.37", "198.51.100.38",
    "198.51.100.39", "198.51.100.40", "198.51.100.41",
]
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
WS_LIMIT = 4096


def load(path):
    with io.open(path, encoding="utf-8") as fh:
        return json.load(fh)


def read(path):
    with io.open(path, encoding="utf-8") as fh:
        return fh.read().strip()


def dump(obj, path):
    with io.open(path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(obj, fh, indent=2, ensure_ascii=False)
        fh.write("\n")


def _write_json_atomic(obj, path):
    tmp = "%s.%s.tmp" % (path, os.getpid())
    try:
        dump(obj, tmp)
        os.replace(tmp, path)
    finally:
        try:
            if os.path.exists(tmp):
                os.remove(tmp)
        except OSError:
            pass


def convert(items):
    out = []
    for it in items:
        if not it.get("Enabled", True):
            continue
        tag = it.get("OutboundTag")
        if tag not in ("proxy", "direct", "block"):
            continue
        r = {"type": "field", "outboundTag": tag}
        for k, v in it.items():
            if k in FIELDS and v not in (None, "", []):
                r[FIELDS[k]] = v
        r["_remark"] = it.get("Remarks", "")
        r["_count"] = sum(len(v) for k, v in it.items() if k in FIELDS and isinstance(v, list))
        out.append(r)
    return out


def wanted(r, settings):
    rem = r["_remark"]
    if not settings.get("ads", True) and "广告" in rem:
        return False
    if not settings.get("cn_direct", True) and ("中国" in rem or "国内" in rem):
        return False
    return True


def _v4(host):
    """CF 边缘同时有 A/AAAA；IPv6 出口半通，AAAA 拨号会 EOF/超时，这里取 A 记录"""
    try:
        infos = socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)
        return infos[0][4][0] if infos else host
    except Exception:
        return host


def _ws_probe(ip, host, path, sni, timeout=4.0):
    """Return seconds for a verified TLS + WebSocket upgrade through ``ip``.

    Only the handshake is measured: no application data is sent. Certificate and
    hostname checks stay enabled, and the 101 response must echo our nonce.
    """
    raw = ss = None
    try:
        if not path.startswith("/") or any(c in path + host + sni + ip for c in "\r\n"):
            return None
        t0 = time.monotonic()
        raw = socket.create_connection((ip, 443), timeout=timeout)
        ctx = ssl.create_default_context()
        ss = ctx.wrap_socket(raw, server_hostname=sni)
        raw = None
        ss.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        expected = base64.b64encode(hashlib.sha1((key + WS_GUID).encode("ascii")).digest())
        req = ("GET %s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
               "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (path, host, key))
        ss.sendall(req.encode("ascii"))
        buf = b""
        while b"\r\n\r\n" not in buf and len(buf) < WS_LIMIT:
            chunk = ss.recv(1024)
            if not chunk:
                return None
            buf += chunk
        head, sep, _ = buf.partition(b"\r\n\r\n")
        if not sep:
            return None
        lines = head.split(b"\r\n")
        if not lines or lines[0].split(b" ", 1)[0:2] != [b"HTTP/1.1", b"101"]:
            return None
        headers = {}
        for line in lines[1:]:
            name, colon, value = line.partition(b":")
            if colon:
                headers[name.strip().lower()] = value.strip()
        if (headers.get(b"upgrade", b"").lower() != b"websocket"
                or b"upgrade" not in headers.get(b"connection", b"").lower().split(b", ")
                or headers.get(b"sec-websocket-accept") != expected):
            return None
        return time.monotonic() - t0
    except Exception:
        return None
    finally:
        if ss is not None:
            try:
                ss.close()
            except Exception:
                pass
        elif raw is not None:
            try:
                raw.close()
            except Exception:
                pass


def _is_v4(ip):
    try:
        return isinstance(ip, str) and socket.inet_pton(socket.AF_INET, ip) is not None
    except (OSError, ValueError):
        return False


def _pick_cf_edge(host, path, sni, cache_path=None, seeds=None, probe=None, dns=None):
    """Race cached + DNS + seed edges; return the fastest IP and persist metadata.

    The cache only contributes a candidate. It is never trusted as a result on its
    own: every generation re-probes, and a failed round leaves the previous cache
    untouched so the next run can try it again.
    """
    cache_path = cache_path or os.path.join(os.path.dirname(os.path.abspath(__file__)), EDGE_CACHE_NAME)
    seeds = CF_EDGE_SEEDS if seeds is None else seeds
    probe = probe or _ws_probe
    dns = dns or socket.getaddrinfo
    cands = []

    def add(ip):
        if _is_v4(ip) and ip not in cands:
            cands.append(ip)

    try:
        cached = load(cache_path)
        if isinstance(cached, dict) and cached.get("host") == host:
            add(cached.get("ip"))
    except Exception:
        pass
    try:
        for ai in dns(host, None, socket.AF_INET, socket.SOCK_STREAM):
            add(ai[4][0])
    except Exception:
        pass
    for ip in seeds:
        add(ip)
    if not cands:
        return None
    res = {}
    lock = threading.Lock()

    def work(ip):
        try:
            lat = probe(ip, host, path, sni)
        except Exception:
            lat = None
        if lat is not None:
            with lock:
                res[ip] = lat

    ths = [threading.Thread(target=work, args=(ip,), daemon=True) for ip in cands]
    for t in ths:
        t.start()
    for t in ths:
        t.join()
    if not res:
        return None
    best = min(res, key=lambda k: (res[k], cands.index(k)))
    meta = {"host": host, "ip": best, "latency": round(res[best], 3),
            "tested": len(cands), "ok": len(res), "ts": int(time.time())}
    try:
        _write_json_atomic(meta, cache_path)
    except Exception as exc:
        print("[edge] warning: could not write cache: %s" % exc)
    return best


def _proxy_outbound(n, edge_ip=None):
    """按节点类型生成主 outbound：vless+ws / vless+reality / hysteria2"""
    if n.get("type") == "hysteria2":
        ob = {"tag": "proxy", "protocol": "hysteria",
              "settings": {"version": 2, "address": n["address"], "port": int(n["port"])},
              "streamSettings": {
                  "network": "hysteria", "security": "tls",
                  "hysteriaSettings": {"version": 2, "auth": n.get("auth", "")},
                  "tlsSettings": {"serverName": n.get("serverName") or n["address"]}}}
        if n.get("certSha256"):
            ob["streamSettings"]["tlsSettings"]["pinnedPeerCertSha256"] = n["certSha256"]
        if n.get("obfsPassword"):
            ob["streamSettings"]["finalmask"] = {
                "udp": [{"type": "salamander", "settings": {"password": n["obfsPassword"]}}]}
        return ob
    if n.get("transport") == "ws" or n.get("network") == "ws":
        # VLESS + WebSocket + TLS（Cloudflare 边缘终止 TLS，回源走 tunnel）
        return {"tag": "proxy", "protocol": "vless",
                "settings": {"vnext": [{"address": n.get("cfEdge") or edge_ip or _v4(n["address"]),
                                        "port": int(n["port"]),
                                        "users": [{"id": n["uuid"], "encryption": "none",
                                                   "flow": ""}]}]},
                "sockopt": {"domainStrategy": "UseIPv4"},
                "streamSettings": {"network": "ws", "security": "tls",
                                   "tlsSettings": {"serverName": n.get("serverName") or n["address"],
                                                   "fingerprint": n.get("fingerprint", "chrome"),
                                                   "allowInsecure": False},
                                   "wsSettings": {"path": n.get("path", "/ws"),
                                                  "host": n.get("host") or n.get("serverName") or n["address"]}}}
    return {"tag": "proxy", "protocol": "vless",
            "settings": {"vnext": [{"address": n["address"], "port": int(n["port"]),
                                    "users": [{"id": n["uuid"], "encryption": "none",
                                               "flow": n.get("flow", "")}]}]},
            "streamSettings": {"network": "tcp", "security": "reality",
                               "realitySettings": {"serverName": n["serverName"],
                                                   "fingerprint": n.get("fingerprint", "chrome"),
                                                   "publicKey": n["publicKey"],
                                                   "shortId": n["shortId"],
                                                   "spiderX": n.get("spiderX", "/")}}}


def _edge_eligible(n, mode):
    """Only the documented rule-mode WebSocket backup opts into edge racing."""
    return bool(mode == "rule" and n.get("name") == "LA-CF-WS"
                and n.get("address") == "sub.example.com"
                and (n.get("transport") == "ws" or n.get("network") == "ws"))


def _add_chatgpt_edge(cfg, summary, routing, n, mode, edge_ip):
    """v11/v12 split for the documented WS node. Returns True when applied.

    The public example uses reserved names/addresses; fill node.json with your own
    WS node and its parameters. ``cfEdge`` pins one edge; otherwise the probe's
    winner is used for every WS outbound in this generation only.
    """
    if not _edge_eligible(n, mode):
        return False
    preferred = n.get("cfEdge") or edge_ip
    if not preferred:
        return False
    for pos, rule in enumerate(routing["rules"]):
        if rule.get("outboundTag") == "proxy" and "domain:chatgpt.com" in rule.get("domain", []):
            chat = copy.deepcopy(cfg["outbounds"][0])
            chat["tag"] = "chatgpt-cf"
            chat["settings"]["vnext"][0]["address"] = preferred
            chat["mux"] = {"enabled": True, "concurrency": 4, "xudpConcurrency": -1}
            cfg["outbounds"].append(chat)
            routing["rules"].insert(pos, {"type": "field", "domain": ["domain:chatgpt.com"],
                                          "network": "tcp", "outboundTag": "chatgpt-cf"})
            summary.insert(pos - 1, {"remark": "ChatGPT connection reuse", "tag": "chatgpt-cf", "count": 1})
            # Dedicated TCP connections for Work event streams, still through the current proxy.
            sync_hosts = ["full:codex-cloud-backend.chatgpt.com",
                          "full:codex-cloud-environments.chatgpt.com", "full:ws.chatgpt.com"]
            routing["rules"].insert(pos, {"type": "field", "domain": sync_hosts,
                                          "network": "tcp", "outboundTag": "proxy"})
            summary.insert(pos - 1, {"remark": "Codex work sync", "tag": "proxy", "count": len(sync_hosts)})
            # Keep root-domain remote streams off Mux on the tested alternate edge.
            remote = copy.deepcopy(chat)
            remote.pop("mux", None)
            remote["tag"] = "chatgpt-remote"
            cfg["outbounds"].append(remote)
            routing["rules"].insert(pos, {"type": "field", "domain": ["full:chatgpt.com"],
                                          "network": "tcp", "outboundTag": "chatgpt-remote"})
            summary.insert(pos - 1, {"remark": "ChatGPT root domain and remote sessions", "tag": "chatgpt-remote", "count": 1})
            return True
    return False


def main(base=None):
    d = base or os.path.dirname(os.path.abspath(__file__))
    n = load(os.path.join(d, "node.json"))
    settings = {"ads": True, "cn_direct": True}
    if os.path.exists(os.path.join(d, "settings.json")):
        try:
            settings.update(load(os.path.join(d, "settings.json")))
        except Exception:
            pass
    mode = "rule"
    if os.path.exists(os.path.join(d, "mode.txt")):
        mode = read(os.path.join(d, "mode.txt")) or "rule"
    src = os.path.join(d, "routing-source.json")
    legacy = os.path.join(d, "rules.json")
    if os.path.exists(src):
        rules = [r for r in convert(load(src)) if wanted(r, settings)]
    else:
        rules = load(legacy).get("rules", [])
    summary = [{"remark": r.get("_remark", ""), "tag": r["outboundTag"],
                "count": r.get("_count", len(r.get("domain", [])) + len(r.get("ip", [])))}
               for r in rules]
    for r in rules:
        r.pop("_remark", None)
        r.pop("_count", None)

    if mode == "global":
        routing = {"domainStrategy": "AsIs",
                   "rules": [{"type": "field", "network": "tcp,udp", "outboundTag": "proxy"}]}
    elif mode == "direct":
        routing = {"domainStrategy": "AsIs",
                   "rules": [{"type": "field", "network": "tcp,udp", "outboundTag": "direct"}]}
    else:
        routing = {"domainStrategy": "IPIfNonMatch",
                   "rules": [{"type": "field", "inboundTag": ["api"], "outboundTag": "api"}] + rules +
                            [{"type": "field", "network": "tcp,udp", "outboundTag": "proxy"}]}

    edge_ip = None
    if _edge_eligible(n, mode):
        edge_ip = _pick_cf_edge(n["address"], n.get("path", "/ws"),
                                n.get("serverName") or n["address"],
                                cache_path=os.path.join(d, EDGE_CACHE_NAME))
        print("[edge] selected: %s" % (edge_ip or "(none, fallback DNS)"))

    cfg = {
        "log": {"loglevel": "warning"},
        "api": {"tag": "api", "services": ["StatsService", "HandlerService", "LoggerService"]},
        "stats": {},
        "policy": {"levels": {"0": {"statsUserUplink": True, "statsUserDownlink": True}},
                   "system": {"statsInboundUplink": True, "statsInboundDownlink": True,
                              "statsOutboundUplink": True, "statsOutboundDownlink": True}},
        "inbounds": [
            {"tag": "api", "listen": "127.0.0.1", "port": 10085,
             "protocol": "dokodemo-door", "settings": {"address": "127.0.0.1"}},
            {"tag": "socks", "listen": "127.0.0.1", "port": int(n["socksPort"]),
             "protocol": "socks", "settings": {"udp": True, "auth": "noauth"},
             "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"]}},
            {"tag": "http", "listen": "127.0.0.1", "port": int(n["httpPort"]),
             "protocol": "http", "settings": {},
             "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"]}}],
        "outbounds": [
            _proxy_outbound(n, edge_ip),
            {"tag": "direct", "protocol": "freedom", "settings": {}},
            {"tag": "block", "protocol": "blackhole", "settings": {"response": {"type": "http"}}}],
        "routing": routing}
    _add_chatgpt_edge(cfg, summary, routing, n, mode, edge_ip)
    dump(cfg, os.path.join(d, "config.json"))
    dump(summary, os.path.join(d, "rules-active.json"))
    print("[OK] config.json  mode=%s  rules=%d" % (mode, len(rules)))
    return cfg


if __name__ == "__main__":
    main()
