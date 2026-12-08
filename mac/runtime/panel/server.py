#!/usr/bin/env python3
"""Xary Panel — 本地控制面板（仅标准库）"""
import json, os, re, subprocess, threading, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.environ.get("XARY_HOME") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PANEL = os.path.join(BASE, "panel")
XRAY = os.path.join(BASE, "xray")
CONFIG = os.path.join(BASE, "config.json")
PIDF = os.path.join(BASE, "xray.pid")
LOG = os.path.join(BASE, "xray.log")
NODES = os.path.join(BASE, "nodes.json")
MODE = os.path.join(BASE, "mode.txt")
SETTINGS = os.path.join(BASE, "settings.json")
APP_BUNDLE = os.path.abspath(os.path.join(BASE, "..", "..", ".."))
PLIST_LABEL = "com.xary.app" if APP_BUNDLE.endswith(".app") else "com.xary.xray"
PLIST = os.path.expanduser("~/Library/LaunchAgents/%s.plist" % PLIST_LABEL)
PORT = 2080

_cache = {"exit": (0, None), "lat": (0, None)}
_lock = threading.Lock()


def sh(cmd, timeout=20, **kw):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, **kw)
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except Exception as e:
        return 1, str(e)


def service_name():
    _, out = sh(["/sbin/route", "-n", "get", "default"], 5)
    m = re.search(r"interface:\s*(\S+)", out)
    if not m:
        return "Wi-Fi"
    dev = m.group(1)
    _, order = sh(["/usr/sbin/networksetup", "-listnetworkserviceorder"], 5)
    name = None
    for line in order.splitlines():
        mm = re.match(r"^\(\d+\)\s+(.*)$", line)
        if mm:
            name = mm.group(1)
        elif name and f"Device: {dev})" in line:
            return name
    return "Wi-Fi"


def path_service():
    return service_name().strip()


def core_pid():
    try:
        pid = int(open(PIDF).read().strip())
    except Exception:
        return 0
    try:
        os.kill(pid, 0)
        return pid
    except Exception:
        return 0


def start_core():
    if core_pid():
        return True, "already running"
    if not os.path.exists(CONFIG):
        sh(["python3", os.path.join(BASE, "make-config.py")], 15)
        if not os.path.exists(CONFIG):
            return False, "config.json missing and make-config.py produced nothing"
    rc, out = sh([XRAY, "run", "-test", "-c", CONFIG], 15)
    if "Configuration OK" not in out:
        return False, out[-400:]
    try:
        if os.path.getsize(LOG) > 5 * 1024 * 1024:
            open(LOG, "w").close()
    except Exception:
        pass
    log = open(LOG, "ab")
    p = subprocess.Popen([XRAY, "run", "-c", CONFIG], cwd=BASE,
                         stdout=log, stderr=log, start_new_session=True)
    open(PIDF, "w").write(str(p.pid))
    for _ in range(60):
        rc, _o = sh(["/usr/bin/nc", "-z", "127.0.0.1", "10809"], 2)
        if rc == 0:
            return True, "started"
        time.sleep(0.15)
    return True, "started (port not ready)"


def stop_core():
    pid = core_pid()
    if not pid:
        return True, "not running"
    try:
        os.kill(pid, 15)
    except Exception as e:
        return False, str(e)
    for _ in range(30):
        try:
            os.kill(pid, 0)
            time.sleep(0.1)
        except Exception:
            break
    if os.path.exists(PIDF):
        os.remove(PIDF)
    return True, "stopped"


def proxy_state():
    svc = path_service()
    _, out = sh(["/usr/sbin/networksetup", "-getwebproxy", svc], 5)
    en_https = "Enabled: Yes" in sh(["/usr/sbin/networksetup", "-getsecurewebproxy", svc], 5)[1]
    en = "Enabled: Yes" in out and en_https
    port = ""
    m = re.search(r"Port:\s*(\d+)", out)
    if m:
        port = m.group(1)
    return {"service": svc, "enabled": en, "port": port}


def proxy_set(on):
    svc = path_service()
    if on:
        for a in (["-setwebproxy", svc, "127.0.0.1", "10810"],
                  ["-setsecurewebproxy", svc, "127.0.0.1", "10810"],
                  ["-setsocksfirewallproxy", svc, "127.0.0.1", "10809"],
                  ["-setwebproxystate", svc, "on"],
                  ["-setsecurewebproxystate", svc, "on"],
                  ["-setsocksfirewallproxystate", svc, "on"]):
            sh(["/usr/sbin/networksetup", *a], 8)
        sh(["/usr/sbin/networksetup", "-setproxybypassdomains", svc, "127.0.0.1", "localhost",
            "*.local", "169.254/16", "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12"], 8)
    else:
        for st in ("-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate"):
            sh(["/usr/sbin/networksetup", st, svc, "off"], 8)
    return proxy_state()


def stats():
    rc, out = sh([XRAY, "api", "statsquery", "--server=127.0.0.1:10085", "-pattern", ""], 6)
    up = down = 0
    if out.strip().startswith("{"):
        try:
            for it in json.loads(out)["stat"]:
                name = it.get("name", "")
                val = it.get("value", 0) or 0
                if not name.startswith("inbound>>>"):
                    continue
                if name.endswith("uplink"):
                    up += val
                elif name.endswith("downlink"):
                    down += val
        except Exception:
            pass
    return up, down


def exit_info(force=False):
    ts, val = _cache["exit"]
    if not force and val and time.time() - ts < 20:
        return val
    rc, out = sh(["/usr/bin/curl", "-s", "-m", "8", "-x", "http://127.0.0.1:10810",
                  "https://www.cloudflare.com/cdn-cgi/trace"], 10)
    info = None
    if rc == 0 and "ip=" in out:
        d = dict(l.split("=", 1) for l in out.splitlines() if "=" in l)
        info = {"ip": d.get("ip", ""), "loc": d.get("loc", ""), "colo": d.get("colo", "")}
    _cache["exit"] = (time.time(), info)
    return info


def latency():
    """节点 TCP 握手延迟（毫秒）"""
    import socket
    try:
        n = json.load(open(os.path.join(BASE, "node.json")))
        host, port = n["address"], int(n["port"])
    except Exception:
        return None
    best = None
    for _ in range(3):
        t0 = time.time()
        try:
            s = socket.create_connection((host, port), timeout=4)
            s.close()
            ms = int((time.time() - t0) * 1000)
            best = ms if best is None else min(best, ms)
        except Exception:
            return None
    return best


def load_settings():
    st = {"ads": True, "cn_direct": True}
    try:
        st.update(json.load(open(SETTINGS)))
    except Exception:
        pass
    return st


def save_settings(st):
    json.dump(st, open(SETTINGS, "w"), indent=2)


def ensure_autostart_loaded():
    """登录项已存在但未加载时补一次 bootstrap，保证开关状态真实可用"""
    try:
        if not os.path.exists(PLIST):
            return
        rc, out = sh(["/bin/launchctl", "print", "gui/%d/%s" % (os.getuid(), PLIST_LABEL)], 5)
        if "Could not find service" in out or rc != 0:
            sh(["/bin/launchctl", "bootstrap", "gui/%d" % os.getuid(), PLIST], 8)
    except Exception:
        pass


def autostart_state():
    return os.path.exists(PLIST)


def autostart_set(on):
    if on:
        os.makedirs(os.path.dirname(PLIST), exist_ok=True)
        if APP_BUNDLE.endswith(".app"):
            xml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>%s</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>%s</string></array>
<key>RunAtLoad</key><true/><key>LaunchOnlyOnce</key><true/>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
""" % (PLIST_LABEL, APP_BUNDLE)
        else:
            xml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>%s</string>
<key>ProgramArguments</key><array><string>%s</string><string>run</string><string>-c</string><string>%s</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardOutPath</key><string>%s</string><key>StandardErrorPath</key><string>%s</string>
</dict></plist>
""" % (PLIST_LABEL, XRAY, CONFIG, LOG, LOG)
        open(PLIST, "w").write(xml)
        domain = "gui/%d" % os.getuid()
        sh(["/bin/launchctl", "bootout", domain + "/" + PLIST_LABEL], 8)
        sh(["/bin/launchctl", "bootstrap", domain, PLIST], 8)
    else:
        sh(["/bin/launchctl", "bootout", "gui/%d/%s" % (os.getuid(), PLIST_LABEL)], 8)
        if os.path.exists(PLIST):
            os.remove(PLIST)
    return autostart_state()


def load_nodes():
    if os.path.exists(NODES):
        try:
            return json.load(open(NODES))
        except Exception:
            pass
    return []


def save_nodes(ns):
    json.dump(ns, open(NODES, "w"), indent=2, ensure_ascii=False)


def current_node():
    try:
        return json.load(open(os.path.join(BASE, "node.json")))
    except Exception:
        return {}


def parse_vless(url):
    u = urllib.parse.urlsplit(url.strip())
    if u.scheme != "vless":
        raise ValueError("not a vless link")
    q = dict(urllib.parse.parse_qsl(u.query))
    node = {"name": urllib.parse.unquote(u.fragment) or u.hostname,
            "address": u.hostname, "port": u.port or 443, "uuid": u.username,
            "publicKey": q.get("pbk", ""), "shortId": q.get("sid", ""),
            "serverName": q.get("sni", ""), "spiderX": urllib.parse.unquote(q.get("spx", "/")),
            "fingerprint": q.get("fp", "chrome"), "flow": q.get("flow", ""),
            "security": q.get("security", "reality"), "network": q.get("type", "tcp"),
            "socksPort": 10809, "httpPort": 10810}
    return node


def parse_hy2(url):
    """hy2://auth@host:port?obfs=salamander&obfs-password=xxx&sni=www.bing.com#name"""
    u = urllib.parse.urlsplit(url.strip())
    if u.scheme not in ("hy2", "hysteria2"):
        raise ValueError("not a hysteria2 link")
    q = dict(urllib.parse.parse_qsl(u.query))
    return {"type": "hysteria2", "name": urllib.parse.unquote(u.fragment) or u.hostname,
            "address": u.hostname, "port": u.port or 443,
            "auth": urllib.parse.unquote(u.username or ""),
            "serverName": q.get("sni") or q.get("peer") or "",
            "obfsPassword": q.get("obfs-password", "") if q.get("obfs") in ("", "salamander") else "",
            "certSha256": (q.get("pinSHA256") or "").lower(),
            "socksPort": 10809, "httpPort": 10810}


def set_active(node):
    cur = dict(node)
    cur["socksPort"] = int(cur.get("socksPort", 10809))
    cur["httpPort"] = int(cur.get("httpPort", 10810))
    json.dump(cur, open(os.path.join(BASE, "node.json"), "w"), indent=2, ensure_ascii=False)
    sh(["python3", os.path.join(BASE, "make-config.py")], 15)


def status():
    pid = core_pid()
    up, down = stats() if pid else (0, 0)
    ns = load_nodes()
    cur = current_node()
    return {"core": {"running": bool(pid), "pid": pid},
            "proxy": proxy_state(),
            "node": {"address": cur.get("address"), "port": cur.get("port"),
                     "sni": cur.get("serverName"), "type": cur.get("type", "vless"),
                     "transport": cur.get("transport") or cur.get("network") or "tcp",
                     "name": cur.get("name"),
                     "label": cur.get("name") or next(
                         (n["name"] for n in ns if n.get("address") == cur.get("address")
                          and n.get("port") == cur.get("port")), "LA-REALITY")},
            "mode": (open(MODE).read().strip() if os.path.exists(MODE) else "rule"),
            "settings": load_settings(), "autostart": autostart_state(),
            "rules": (json.load(open(os.path.join(BASE, "rules-active.json")))
                      if os.path.exists(os.path.join(BASE, "rules-active.json")) else []),
            "home": BASE,
            "traffic": {"up": up, "down": down},
            "exit": (_cache["exit"][1] if pid else None),
            "nodes": ns, "port": {"socks": 10809, "http": 10810}}


def _warmer():
    while True:
        try:
            if core_pid():
                exit_info(force=True)
                latency()
        except Exception:
            pass
        time.sleep(10)


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        p = urllib.parse.urlsplit(self.path)
        if p.path in ("/", "/index.html"):
            return self._send(200, open(os.path.join(PANEL, "index.html"), "rb").read(), "text/html")
        if p.path == "/api/status":
            return self._send(200, status())
        if p.path == "/api/log":
            n = int(dict(urllib.parse.parse_qsl(p.query)).get("n", 60))
            try:
                lines = open(LOG, "rb").read().decode("utf-8", "replace").splitlines()[-n:]
            except Exception:
                lines = []
            return self._send(200, {"lines": lines})
        if p.path == "/api/latency":
            return self._send(200, {"ms": latency()})
        return self._send(404, {"error": "not found"})

    def do_POST(self):
        p = urllib.parse.urlsplit(self.path)
        ln = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(ln) or b"{}")
        except Exception:
            body = {}
        if p.path == "/api/core":
            a = body.get("action")
            # 任何启动/重启前都重建 config，避免 node.json 改了却不生效
            sh(["python3", os.path.join(BASE, "make-config.py")], 15)
            with _lock:
                if a == "start":
                    ok, msg = start_core()
                elif a == "stop":
                    ok, msg = stop_core()
                elif a == "restart":
                    stop_core(); time.sleep(0.4); ok, msg = start_core()
                else:
                    ok, msg = False, "unknown action"
            return self._send(200, {"ok": ok, "msg": msg, "status": status()})
        if p.path == "/api/proxy":
            with _lock:
                st = proxy_set(body.get("action") == "on")
            return self._send(200, {"ok": True, "proxy": st})
        if p.path == "/api/mode":
            m = body.get("mode")
            if m not in ("rule", "global", "direct"):
                return self._send(400, {"ok": False, "msg": "bad mode"})
            open(MODE, "w").write(m)
            sh(["python3", os.path.join(BASE, "make-config.py")], 15)
            with _lock:
                stop_core(); time.sleep(0.4); ok, msg = start_core()
            return self._send(200, {"ok": ok, "msg": msg, "mode": m})
        if p.path == "/api/node":
            ns = load_nodes()
            if "link" in body:
                try:
                    link = body["link"].strip()
                    node = parse_hy2(link) if link.startswith(("hy2://", "hysteria2://")) else parse_vless(link)
                except Exception as e:
                    return self._send(400, {"ok": False, "msg": str(e)})
                ns.append(node); save_nodes(ns); idx = len(ns) - 1
            else:
                idx = int(body.get("index", 0))
            if not (0 <= idx < len(ns)):
                return self._send(400, {"ok": False, "msg": "bad index"})
            set_active(ns[idx])
            with _lock:
                stop_core(); time.sleep(0.4); ok, msg = start_core()
            return self._send(200, {"ok": ok, "msg": msg, "active": idx})
        if p.path == "/api/settings":
            st = load_settings()
            changed = False
            for k in ("ads", "cn_direct"):
                if k in body:
                    st[k] = bool(body[k]); changed = True
            save_settings(st)
            if changed:
                sh(["python3", os.path.join(BASE, "make-config.py")], 15)
                with _lock:
                    stop_core(); time.sleep(0.4); start_core()
            if "autostart" in body:
                autostart_set(bool(body["autostart"]))
            return self._send(200, {"ok": True, "settings": st, "autostart": autostart_state()})
        if p.path == "/api/quit":
            with _lock:
                stop_core()
                proxy_set(False)
            self._send(200, {"ok": True})
            threading.Timer(0.4, lambda: os._exit(0)).start()
            return
        if p.path == "/api/node/delete":
            ns = load_nodes(); idx = int(body.get("index", -1))
            if 0 <= idx < len(ns):
                ns.pop(idx); save_nodes(ns)
            return self._send(200, {"ok": True})
        return self._send(404, {"error": "not found"})


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    print(f"Xary Panel -> http://127.0.0.1:{PORT}")
    ensure_autostart_loaded()
    threading.Thread(target=_warmer, daemon=True).start()
    srv.serve_forever()
