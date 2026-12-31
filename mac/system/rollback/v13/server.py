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


_LAT = {"ts": 0.0, "data": {}}


def measure_nodes(force=False, ttl=20):
    """并发测每个节点的 TCP 握手延迟（ms），带缓存。hysteria2 走 UDP，不参与。"""
    if not force and time.time() - _LAT["ts"] < ttl:
        return _LAT["data"]
    import socket
    from concurrent.futures import ThreadPoolExecutor
    ns = load_nodes()

    def one(n):
        if n.get("type") == "hysteria2":
            return None
        key = "%s:%s" % (n.get("address"), n.get("port"))
        best = None
        for _ in range(3):
            t0 = time.time()
            try:
                sk = socket.create_connection((n["address"], int(n["port"])), timeout=3)
                sk.close()
                ms = int((time.time() - t0) * 1000)
                best = ms if best is None else min(best, ms)
            except Exception:
                pass
        return key, best

    out = {}
    try:
        with ThreadPoolExecutor(max_workers=8) as ex:
            for r in ex.map(one, ns):
                if r:
                    out[r[0]] = r[1]
    except Exception:
        pass
    _LAT["ts"] = time.time()
    _LAT["data"] = out
    return out


def load_settings():
    st = {"ads": True, "cn_direct": True}
    try:
        st.update(json.load(open(SETTINGS)))
    except Exception:
        pass
    return st


def save_settings(st):
    json.dump(st, open(SETTINGS, "w"), indent=2)


# ─────────────────────────── 自动选路 ───────────────────────────
PLOG = os.path.join(PANEL, "panel.log")
_VERIFY_FAIL = {}
_AUTO = {"fail": 0, "pin_fail": 0, "last_switch": 0.0, "log": [], "last": None}
AUTO_INTERVAL = 15          # 探测间隔（秒）
AUTO_FAIL_TT = 4.5          # 单目标「算慢」的阈值（仅作参考，不再单点定罪）
AUTO_FAIL_N = 3             # 连续 3 轮（约 45s）都不健康才切换
PROBE_TARGETS = [
    ("https://www.gstatic.com/generate_204", "204"),
    ("https://cp.cloudflare.com/generate_204", "204"),
    ("https://api.openai.com/v1/models", "401"),
]


def alog(msg):
    line = "%s [auto] %s" % (time.strftime("%H:%M:%S"), msg)
    _AUTO["log"] = (_AUTO["log"] + [line])[-40:]
    try:
        with open(PLOG, "a") as f:
            f.write(time.strftime("%Y-%m-%d ") + line + "\n")
    except Exception:
        pass


def is_ws(n):
    """是否为 WebSocket 传输（本网络里只有 WS 能穿透）"""
    return (n.get("transport") or n.get("network") or "") == "ws"


def _rank(n):
    """候选优先级：数字越小越优先（按实测稳定性排）"""
    port = int(n.get("port") or 0)
    if n.get("type") == "hysteria2":
        return 90 + (0 if port == 8443 else 1)
    if n.get("transport") == "ws" or n.get("network") == "ws":
        return 10          # 本机所在网络 WS 可通，优先
    return {2053: 20, 443: 30, 22: 40}.get(port, 50)


BADF = os.path.join(PANEL, "bad.json")
try:
    _BAD = json.load(open(BADF))
except Exception:
    _BAD = {}


def node_key(n):
    return "%s:%s" % (n.get("address"), int(n.get("port") or 0))


def is_bad(n):
    until = _BAD.get(node_key(n))
    return bool(until and until > time.time())


def mark_bad(n, minutes=10, why=""):
    _BAD[node_key(n)] = time.time() + minutes * 60
    try:
        json.dump(_BAD, open(BADF, "w"), indent=2)
    except Exception:
        pass
    alog("拉黑 %s %d 分钟%s" % (n.get("name"), minutes, ("（%s）" % why) if why else ""))


def probe_targets(timeout=6, port=10810):
    """多目标探测：返回 (成功数, 最好秒数, 明文)，避免单点误判"""
    from concurrent.futures import ThreadPoolExecutor

    def one(item):
        url, want = item
        rc, out = sh(["/usr/bin/curl", "-q", "--noproxy", "", "-s", "-o", "/dev/null", "-w", "%{http_code} %{time_total}",
                      "-m", str(timeout), "-x", "http://127.0.0.1:%d" % port, url], timeout + 3)
        parts = out.split()
        if rc != 0 or len(parts) < 2 or parts[0] != want:
            return None
        try:
            return float(parts[1])
        except Exception:
            return None

    with ThreadPoolExecutor(max_workers=len(PROBE_TARGETS)) as ex:
        res = list(ex.map(one, PROBE_TARGETS))
    good = [r for r in res if r is not None]
    detail = " ".join("%s=%s" % (PROBE_TARGETS[i][0].split("/")[2],
                                 "-" if r is None else "%.2fs" % r) for i, r in enumerate(res))
    return len(good), (min(good) if good else None), detail


def healthy_enough(ok_n, best):
    """至少 2 个目标通，或唯一通的那个足够快，才算健康"""
    return ok_n >= 2 or (ok_n == 1 and best is not None and best <= 2.5)


def probe_proxy(timeout=6):
    """经当前节点的 HTTP 代理打一次 generate_204，返回秒数；失败返回 None"""
    rc, out = sh(["/usr/bin/curl", "-s", "-o", "/dev/null",
                  "-w", "%{http_code} %{time_total}", "-m", str(timeout),
                  "-x", "http://127.0.0.1:10810",
                  "https://www.google.com/generate_204"], timeout + 4)
    if rc != 0:
        return None
    parts = out.split()
    if len(parts) < 2 or parts[0] != "204":
        return None
    try:
        return float(parts[1])
    except Exception:
        return None


def clear_pin():
    try:
        cur = json.load(open(os.path.join(BASE, "node.json")))
        cur.pop("pinned", None)
        json.dump(cur, open(os.path.join(BASE, "node.json"), "w"), indent=2, ensure_ascii=False)
        return True
    except Exception:
        return False


# Keep live traffic on the current core during candidate tests.
def _route_snapshot():
    from pathlib import Path
    keys = ['node.json','config.json','rules-active.json','cf-edge.json',
            'settings.json','mode.txt','nodes.json','routing-source.json','make-config.py']
    return {k:(Path(BASE,k).read_bytes() if Path(BASE,k).is_file() else None) for k in keys}


def _install_files(files):
    import tempfile
    for name, data in files.items():
        dst=os.path.join(BASE,name)
        if data is None:
            if os.path.isfile(dst):os.unlink(dst)
            continue
        with tempfile.NamedTemporaryFile(dir=BASE,delete=False) as f:
            f.write(data)
            if os.path.exists(dst):os.fchmod(f.fileno(),os.stat(dst).st_mode & 0o777)
        os.replace(f.name,dst)


def _preflight(candidate, snapshot):
    """Run only a loopback HTTP listener, with no API, DNS listener or system proxy changes."""
    from pathlib import Path
    import socket, tempfile
    with tempfile.TemporaryDirectory(prefix="xary-check-") as td:
        tmp=Path(td)
        for name in ['make-config.py','routing-source.json','settings.json','mode.txt','cf-edge.json']:
            if snapshot.get(name) is not None:(tmp/name).write_bytes(snapshot[name])
        node=dict(candidate)
        node.pop('pinned',None)
        node.update(auto_selected=True, socksPort=10809,httpPort=10810)
        (tmp/'node.json').write_text(json.dumps(node,indent=2,ensure_ascii=False))
        rc,_=sh(['/usr/bin/python3',str(tmp/'make-config.py')],18,cwd=td)
        if rc:return None
        rc,out=sh([XRAY,'run','-test','-c',str(tmp/'config.json')],10,cwd=BASE)
        if rc or 'Configuration OK.' not in out:return None
        cfg=json.loads((tmp/'config.json').read_bytes())
        out=next(o for o in cfg['outbounds'] if o['tag']=='proxy')
        if out.get('protocol') not in ('vless','hysteria'):return None
        if node_key(node)==node_key(json.loads(snapshot['node.json'])):
            prev=next(o for o in json.loads(snapshot['config.json'])['outbounds'] if o['tag']=='proxy')
            if out==prev:return None
        # Xray uses the existing candidate's own settings. No client API is exposed.
        with socket.socket() as s:
            s.bind(('127.0.0.1',0))
            port=s.getsockname()[1]
        isolated={'log':{'loglevel':'error'},'inbounds':[{'listen':'127.0.0.1','port':port,
                  'protocol':'http','settings':{}}],'outbounds':[out]}
        with subprocess.Popen([XRAY,'run','-c','stdin:'],cwd=BASE,stdin=subprocess.PIPE,
                              stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) as child:
            try:
                child.stdin.write(json.dumps(isolated).encode())
                child.stdin.close()
                for _ in range(40):
                    if child.poll() is not None:return None
                    try:
                        with socket.create_connection(('127.0.0.1',port),timeout=.1):break
                    except OSError:time.sleep(.075)
                else:return None
                for i in range(2):
                    if i:time.sleep(1)
                    ok,best,_=probe_targets(port=port)
                    if child.poll() is not None or not healthy_enough(ok,best):return None
            finally:
                if child.poll() is None:child.terminate()
                try:child.wait(timeout=3)
                except subprocess.TimeoutExpired:child.kill();child.wait()
        return {name:(tmp/name).read_bytes() for name in
                ('config.json','rules-active.json','cf-edge.json','node.json') if (tmp/name).is_file()}


def _still_current(snapshot,pid):
    return (core_pid()==pid and snapshot==_route_snapshot() and
            load_settings().get('auto_route',True) and
            not json.loads(snapshot['node.json']).get('pinned'))


def _wait_listener():
    import socket
    for _ in range(30):
        if not core_pid():return False
        try:
            with socket.create_connection(('127.0.0.1',10810),timeout=.15):return True
        except OSError:time.sleep(.1)
    return False


def _commit_route(snapshot, pid, prepared):
    # Only a validated candidate may replace the live core; keep the exact old files.
    with _lock:
        if not _still_current(snapshot,pid):return
        backup={n:snapshot[n] for n in prepared}
        stopped=False
        try:
            _install_files(prepared)
            stopped=True
            stop_core()
            if not start_core()[0] or not _wait_listener():raise RuntimeError('startup')
            ok,best,_=probe_targets()
            if not healthy_enough(ok,best):raise RuntimeError('health')
        except Exception as exc:
            if stopped:stop_core()
            _install_files(backup)
            restored=not stopped or (start_core()[0] and _wait_listener())
            alog('新节点未通过上线校验，原配置恢复%s (%s)' %
                 ('成功' if restored else '失败',type(exc).__name__))
            return
        _AUTO['fail']=0
        _AUTO['last_switch']=time.time()
        alog('备用线路通过两轮独立检查及上线校验，已切换至 %s' %
             json.loads(prepared['node.json']).get('name'))


def auto_route_tick():
    """健康判定：多目标投票；切换：先验证再保留，失败立即回滚"""
    now=time.time()
    gap=now-_AUTO.get('last_check',now)
    _AUTO['last_check']=now
    if gap < 0 or gap > AUTO_INTERVAL*3:
        _AUTO.update(fail=0,pin_fail=0)
        alog('检测间隔过长，重新累计失败次数')
    st = load_settings()
    if not st.get("auto_route", True) or not core_pid():
        _AUTO.update(fail=0,pin_fail=0)
        return
    try:
        cur = json.load(open(os.path.join(BASE, "node.json")))
    except Exception:
        return

    ok_n, best, detail = probe_targets()
    if not 0 <= time.time()-now <= 15:
        _AUTO.update(fail=0,pin_fail=0)
        return
    _AUTO["last"] = best if ok_n else None
    healthy = healthy_enough(ok_n, best)

    # 1) 手动锁定：只探测记录，绝不自动解锁/切换
    if cur.get("pinned"):
        if healthy:
            _AUTO["pin_fail"] = 0
            return
        _AUTO["pin_fail"] = _AUTO.get("pin_fail", 0) + 1
        alog("锁定节点 %s 探测不健康（%s，%d/%d，pinned 保持锁定不切换）" % (cur.get("name"), detail, _AUTO["pin_fail"], AUTO_FAIL_N))
        return

    if healthy:
        if _AUTO["fail"]:
            alog("恢复：%s 健康（%s）" % (cur.get("name"), detail))
        _AUTO["fail"] = 0
        return

    # 2) 不健康：连续计数，够了才动
    _AUTO["fail"] = min(_AUTO["fail"] + 1, AUTO_FAIL_N)
    alog("不健康 %s（%s，连续 %d/%d）" % (cur.get("name"), detail, _AUTO["fail"], AUTO_FAIL_N))
    if _AUTO["fail"] < AUTO_FAIL_N:
        return
    if time.time() - _AUTO["last_switch"] < 120:
        return

    # The cooldown applies even if no candidate qualifies.
    _AUTO['last_switch']=time.time()
    pid=core_pid()
    snapshot=_route_snapshot()
    if not pid or not _still_current(snapshot,pid) or cur!=json.loads(snapshot['node.json']):return
    options=[n for n in load_nodes() if node_key(n)!=node_key(cur) and not is_bad(n)
             and not (n.get('type')=='hysteria2' and st.get('skip_hysteria',True))]
    options.sort(key=lambda n:(_rank(n),node_key(n)))
    # Preserve the installed generator's recovery option for the current WS profile.
    if is_ws(cur):options.append(cur)
    for n in options:
        if not _still_current(snapshot,pid):return
        try:
            prepared=_preflight(n,snapshot)
        except Exception as exc:
            alog('隔离验证异常，保留当前连接 (%s)' % type(exc).__name__)
            continue
        if not _still_current(snapshot,pid):return
        if not prepared:
            if node_key(n)!=node_key(cur):
                count=_VERIFY_FAIL.get(node_key(n),0)+1
                _VERIFY_FAIL[node_key(n)]=count
                if count>=2:
                    mark_bad(n,10,'独立检查连续失败')
                    _VERIFY_FAIL[node_key(n)]=0
            continue
        _VERIFY_FAIL[node_key(n)]=0
        ok,best,_=probe_targets()
        if healthy_enough(ok,best):
            _AUTO['fail']=0
            alog('原线路已恢复，保留现有连接')
            return
        if time.time()-_AUTO['last_switch']>120:
            alog('验证时间过长，下一轮重新评估')
            return
        _commit_route(snapshot,pid,prepared)
        return
    alog('暂无通过独立验证的替代线路，未中断当前连接')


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


def set_active(node, pin=False):
    cur = dict(node)
    cur.pop("pinned", None)          # 自动切换不继承锁定状态，只有显式 pin 才写
    cur.pop("auto_selected", None)
    if pin:
        cur["pinned"] = True
    cur["socksPort"] = int(cur.get("socksPort", 10809))
    cur["httpPort"] = int(cur.get("httpPort", 10810))
    json.dump(cur, open(os.path.join(BASE, "node.json"), "w"), indent=2, ensure_ascii=False)
    sh(["python3", os.path.join(BASE, "make-config.py")], 15)


def status():
    pid = core_pid()
    up, down = stats() if pid else (0, 0)
    ns = load_nodes()
    cur = current_node()
    return {"route_check": "isolated-v1", "core": {"running": bool(pid), "pid": pid},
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
            "auto": {"enabled": load_settings().get("auto_route", True),
                     "pinned": bool(cur.get("pinned")), "fail": _AUTO["fail"],
                     "log": _AUTO["log"][-6:], "last_tt": _AUTO["last"]},
            "rules": (json.load(open(os.path.join(BASE, "rules-active.json")))
                      if os.path.exists(os.path.join(BASE, "rules-active.json")) else []),
            "home": BASE,
            "traffic": {"up": up, "down": down},
            "exit": (_cache["exit"][1] if pid else None),
            "nodes": ns, "port": {"socks": 10809, "http": 10810},
            "latencies": measure_nodes()}


def _warmer():
    while True:
        try:
            if core_pid():
                exit_info(force=True)
                latency()
                measure_nodes()
        except Exception:
            pass
        time.sleep(10)


def _auto_worker():
    while True:
        try:
            auto_route_tick()
        except Exception as e:
            alog("tick 异常: %s" % e)
        time.sleep(AUTO_INTERVAL)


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
            html = open(os.path.join(PANEL, "index.html"), "rb").read()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html)))
            self.send_header("Cache-Control", "no-store, no-cache, must-revalidate")
            self.end_headers()
            self.wfile.write(html)
            return
        if p.path == "/api/status":
            try:
                return self._send(200, status())
            except Exception as e:          # 重启内核瞬间可能读不到状态，别让前端拿到空body
                alog("status 异常: %s" % e)
                try:
                    cur = current_node()
                except Exception:
                    cur = {}
                return self._send(200, {"core": {"running": bool(core_pid()), "pid": core_pid()},
                                        "proxy": {"service": path_service(), "enabled": False, "port": "10810"},
                                        "node": {"label": cur.get("name", "—"), "address": cur.get("address", ""),
                                                 "port": cur.get("port", 0), "type": cur.get("type", "vless"),
                                                 "transport": cur.get("transport", "tcp"), "name": cur.get("name")},
                                        "mode": "rule", "settings": load_settings(), "autostart": autostart_state(),
                                        "auto": {"enabled": True, "pinned": bool(cur.get("pinned")), "fail": _AUTO["fail"],
                                                 "log": _AUTO["log"][-6:], "last_tt": _AUTO["last"]},
                                        "rules": [], "home": BASE, "traffic": {"up": 0, "down": 0},
                                        "exit": None, "nodes": load_nodes(), "port": {"socks": 10809, "http": 10810},
                                        "latencies": {}, "degraded": True})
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
            want = body.get("action") == "on"
            with _lock:
                st = proxy_set(want)
            try:
                cfg = load_settings(); cfg["system_proxy"] = want; save_settings(cfg)
            except Exception:
                pass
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
            sel = dict(ns[idx]); sel["pinned"] = True
            set_active(sel, pin=True)
            with _lock:
                stop_core(); time.sleep(0.4); ok, msg = start_core()
            return self._send(200, {"ok": ok, "msg": msg, "active": idx})
        if p.path == "/api/settings":
            st = load_settings()
            changed = False
            if "auto_route" in body:
                st["auto_route"] = bool(body["auto_route"])
                if st["auto_route"]:
                    clear_pin()            # 重新交给自动选路
                alog("自动选路 -> %s" % ("开" if st["auto_route"] else "关"))
            for k in ("skip_hysteria",):
                if k in body:
                    st[k] = bool(body[k])
                    alog("%s -> %s" % (k, st[k]))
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


def restore_proxy():
    """面板启动时按 settings.system_proxy 恢复系统代理，避免重启后浏览器直连"""
    try:
        st = load_settings()
    except Exception:
        return
    want = st.get("system_proxy")
    if want is None:
        return
    proxy_set(bool(want))
    alog("恢复系统代理: %s" % ("开" if want else "关"))


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    print(f"Xary Panel -> http://127.0.0.1:{PORT}")
    if '--reload-panel' not in __import__('sys').argv:
        ensure_autostart_loaded()
        restore_proxy()
    else:
        alog('仅重载面板，保持原内核和系统代理')
    threading.Thread(target=_warmer, daemon=True).start()
    threading.Thread(target=_auto_worker, daemon=True).start()
    srv.serve_forever()
