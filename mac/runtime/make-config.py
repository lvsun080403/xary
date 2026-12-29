#!/usr/bin/env python3
"""routing-source.json (v2rayN 格式) + node.json + settings.json + mode -> config.json"""
import copy
import io
import json
import os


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

d = os.path.dirname(os.path.abspath(__file__))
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

SRC = os.path.join(d, "routing-source.json")
LEGACY = os.path.join(d, "rules.json")

FIELDS = {"Domain": "domain", "Ip": "ip", "Port": "port", "Network": "network",
          "Protocol": "protocol", "Process": "process", "InboundTag": "inboundTag",
          "SourcePort": "sourcePort", "Source": "source"}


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


def wanted(r):
    rem = r["_remark"]
    if not settings.get("ads", True) and "广告" in rem:
        return False
    if not settings.get("cn_direct", True) and ("中国" in rem or "国内" in rem):
        return False
    return True


if os.path.exists(SRC):
    rules = [r for r in convert(load(SRC)) if wanted(r)]
else:
    rules = load(LEGACY).get("rules", [])

summary = [{"remark": r.get("_remark", ""), "tag": r["outboundTag"],
            "count": r.get("_count", len(r.get("domain", [])) + len(r.get("ip", [])))}
           for r in rules]
for r in rules:
    r.pop("_remark", None); r.pop("_count", None)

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

def _v4(host):
    """CF 边缘同时有 A/AAAA；本机 IPv6 出口半通，AAAA 拨号会 EOF/超时，这里强制走 A 记录"""
    import socket
    try:
        infos = socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)
        return infos[0][4][0] if infos else host
    except Exception:
        return host


def _proxy_outbound(n):
    """按节点类型生成主 outbound：vless+reality 或 hysteria2"""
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
                "settings": {"vnext": [{"address": _v4(n["address"]), "port": int(n["port"]),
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
        _proxy_outbound(n),
        {"tag": "direct", "protocol": "freedom", "settings": {}},
        {"tag": "block", "protocol": "blackhole", "settings": {"response": {"type": "http"}}}],
    "routing": routing}

# --- Optional ChatGPT edge routing (v11, 2026-12-30) -------------------------------
# For the existing LA-CF-WS node only, prefer the tested A record while DNS still lists it.
# Keep other hosts, direct mode, and the regular proxy path untouched.
PREFERRED_EDGE = "198.51.100.21"   # TEST-NET-2 placeholder; use an edge IP your own DNS returns
if mode == "rule" and n.get("name") == "LA-CF-WS" and n.get("address") == "sub.example.com" and n.get("transport") == "ws":
    import socket
    try:
        live_edges = {ai[4][0] for ai in socket.getaddrinfo(n["address"], None, socket.AF_INET, socket.SOCK_STREAM)}
    except OSError:
        live_edges = set()
    if PREFERRED_EDGE in live_edges:
        for pos, rule in enumerate(routing["rules"]):
            if rule.get("outboundTag") == "proxy" and "domain:chatgpt.com" in rule.get("domain", []):
                chat = copy.deepcopy(cfg["outbounds"][0])
                chat["tag"] = "chatgpt-cf"
                chat["settings"]["vnext"][0]["address"] = PREFERRED_EDGE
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
                break

dump(cfg, os.path.join(d, "config.json"))
dump(summary, os.path.join(d, "rules-active.json"))
print("[OK] config.json  mode=%s  rules=%d" % (mode, len(rules)))
