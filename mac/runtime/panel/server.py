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
_lock = threading.RLock()
_child = None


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
    # Reap this panel’s child before checking the PID file.
    if _child is not None:
        _child.poll()
    try:
        pid = int(open(PIDF).read().strip())
    except Exception:
        return 0
    if pid<=1:return 0
    try:
        os.kill(pid, 0)
        return pid
    except Exception:
        return 0


def start_core():
    global _child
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
    _child=p
    open(PIDF, "w").write(str(p.pid))
    for _ in range(60):
        if p.poll() is not None:return False, "core exited"
        rc, _o = sh(["/usr/bin/nc", "-z", "127.0.0.1", "10809"], 2)
        if rc == 0:
            return True, "started"
        time.sleep(0.15)
    return True, "started (port not ready)"


def stop_core():
    pid = core_pid()
    if not pid:
        return True, "not running"
    if _child is None or pid!=_child.pid:
        rc,command=sh(['/bin/ps','-p',str(pid),'-o','comm='],2)
        if rc or command.strip()!=XRAY:
            return False,'core identity changed'
    try:
        os.kill(pid,15)
    except ProcessLookupError:
        pass
    except OSError as exc:
        return False,str(exc)
    for _ in range(60):
        if not core_pid():break
        time.sleep(.05)
    if core_pid():return False,'core still running'
    try:
        if int(open(PIDF).read().strip())==pid:os.remove(PIDF)
    except FileNotFoundError:pass
    return True,'stopped'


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
AUTO_FAIL_N = 3             # 连续 3 轮不健康才验证备选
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

    # Only during confirmed trouble or an isolated check. No user session.
    targets=PROBE_TARGETS
    if port!=10810 or _AUTO.get('fail',0)>=2:
        targets=targets+[('https://codex-cloud-backend.chatgpt.com/','401')]
    with ThreadPoolExecutor(max_workers=len(targets)) as ex:
        res=list(ex.map(one,targets))

    good = [r for r in res if r is not None]
    detail = " ".join("%s=%s" % (targets[i][0].split("/")[2],
                                 "-" if r is None else "%.2fs" % r) for i, r in enumerate(res))
    return len(good), (min(good) if good else None), detail


def _work_alive(detail):
    return bool(re.search(r'codex-cloud-backend[.]chatgpt[.]com=[0-9]',detail))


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
            # POSIX keeps the replaced file's mode; Windows has no os.fchmod (offline tests run there too).
            if os.path.exists(dst) and hasattr(os,'fchmod'):os.fchmod(f.fileno(),os.stat(dst).st_mode & 0o777)
        os.replace(f.name,dst)


def _preflight(candidate, snapshot, scores=None):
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
        if is_ws(node) and node_key(node)==node_key(json.loads(snapshot['node.json'])):
            old_tags={o['tag'] for o in json.loads(snapshot['config.json'])['outbounds']}
            new_tags={o['tag'] for o in cfg['outbounds']}
            if not (old_tags & {'chatgpt-remote','chatgpt-cf'}) <= new_tags:
                return None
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
                if scores is not None:
                    scores['upload']=_upload_sample(port)
                    if child.poll() is not None:return None
            finally:
                if child.poll() is None:child.terminate()
                try:child.wait(timeout=3)
                except subprocess.TimeoutExpired:child.kill();child.wait()
        return {name:(tmp/name).read_bytes() for name in
                ('config.json','rules-active.json','cf-edge.json','node.json') if (tmp/name).is_file()}


def _still_current(snapshot,pid):
    return (pid and core_pid()==pid and snapshot==_route_snapshot() and
            (snapshot.get('mode.txt') or b'rule').strip()!=b'direct' and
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
            if not stop_core()[0]:
                raise RuntimeError('stop')
            stopped=True
            if not start_core()[0] or not _wait_listener():raise RuntimeError('startup')
            ok,best,_=probe_targets()
            if not healthy_enough(ok,best):raise RuntimeError('health')
        except Exception as exc:
            stopped_new=not stopped or stop_core()[0]
            _install_files(backup)
            restored=stopped_new and ((not stopped and core_pid()==pid) or
                                      (not core_pid() and start_core()[0] and _wait_listener()))
            alog('新节点未通过上线校验，原配置恢复%s (%s)' %
                 ('成功' if restored else '失败',type(exc).__name__))
            return
        _AUTO['fail']=0
        _AUTO['last_switch']=time.time()
        alog('备用线路通过两轮独立检查及上线校验，已切换至 %s' %
             json.loads(prepared['node.json']).get('name'))
        _start_watch(core_pid())


def _upload_sample(port):
    """Single synthetic sample during backup comparison only, no user data."""
    cmd=['/usr/bin/curl','-q','--noproxy','','-s','--http1.1','-m','6',
         '-x','http://127.0.0.1:%d'%port,'-H','Expect:','--data-binary','@-',
         '-o','/dev/null','-w','%{http_code} %{size_upload} %{time_total}',
         'https://speed.cloudflare.com/__up']
    try:
        p=subprocess.run(cmd,input=bytes(65536),capture_output=True,timeout=7)
        code,size,duration=p.stdout.split()
        if not p.returncode and code==b'200' and int(size)==65536:
            return float(duration)
    except (ValueError, OSError, subprocess.TimeoutExpired):
        pass
    return None


def _choose_backup(nodes, snapshot):
    # Compare at most two already configured backups in parallel. Upload
    # scoring cannot qualify a failed candidate or disqualify the only one.
    from concurrent.futures import ThreadPoolExecutor
    def test(n):
        scores={} if len(nodes)>1 else None
        try:
            prepared=_preflight(n,snapshot,scores)
        except Exception as exc:
            alog('隔离验证异常 (%s)'%type(exc).__name__)
            return None, None
        return prepared,(scores or {}).get('upload')
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(test,nodes))
    choices=[]
    for i,(prepared,score) in enumerate(results):
        key=node_key(nodes[i])
        if prepared:
            _VERIFY_FAIL[key]=0
            choices.append((score if score is not None else float('inf'),i,prepared))
        else:
            _VERIFY_FAIL[key]=_VERIFY_FAIL.get(key,0)+1
            if _VERIFY_FAIL[key]>=2:
                mark_bad(nodes[i],10,'独立检查连续失败')
                _VERIFY_FAIL[key]=0
    return min(choices)[2] if choices else None


def _find_replacement(cur,st,snapshot,pid):
    if is_ws(cur):
        # Same profile first. The existing generator still chooses the endpoint.
        try:
            prepared=_preflight(cur,snapshot)
            if prepared:
                return prepared
        except Exception as exc:
            alog('当前节点复核异常 (%s)'%type(exc).__name__)
    options=[n for n in load_nodes() if node_key(n)!=node_key(cur) and not is_bad(n)
             and not (n.get('type')=='hysteria2' and st.get('skip_hysteria',True))]
    options.sort(key=lambda n:(_rank(n),node_key(n)))
    for i in range(0,len(options),2):
        if not _still_current(snapshot,pid) or time.time()-_AUTO['last_switch']>90:
            return None
        prepared=_choose_backup(options[i:i+2],snapshot)
        if prepared:
            return prepared
    return None


# After a real failover, observe only subsequent transport events for 90s.
# Never request a thread, attach to the client or write a desktop log.
_WORK={'phase':'idle'}
def _transport_events(rows):
    for row in rows:
        line=row[:1800]
        if b'app_server_connection.state_changed' in line and b'remote-control' in line:
            if b'next=connected ' in line:yield 'connected'
            elif b'next=error ' in line:yield 'disconnected'
        elif b'response_routed' in line and b'hostKind=remote ' in line and b'method=thread/items/list ' in line and b'errorCode=null' in line:
            yield 'history'
        elif b'App server request timed out' in line:
            yield 'timeout'
        elif b'reason=pong_timeout' in line:
            yield 'heartbeat'


def _watch_work(pid):
    from pathlib import Path
    global _WORK
    result={'phase':'watching','started':int(time.time()),'public_ok':False,
            'history':0,'heartbeat':0,'timeout':0,'disconnected':0,'connected':0}
    _WORK=result
    end=time.time()+90
    cursors={}
    def observe(initial=False):
        path=Path.home()/'Library/Logs/com.openai.codex'/time.strftime('%Y/%m/%d',time.gmtime())
        for f in path.glob('*.log'):
            try:
                if f.is_symlink():continue
                info=f.stat()
                if initial:
                    cursors[info.st_ino]=info.st_size
                    continue
                offset=cursors.get(info.st_ino,0)
                if info.st_size==offset:continue
                with f.open('rb') as stream:
                    stream.seek(max(0,offset if offset<info.st_size else 0,info.st_size-131072))
                    chunk=stream.read(131072)
                    last=chunk.rfind(b'\n')
                    if last<0:
                        cursors[info.st_ino]=stream.tell()
                        continue
                    cursors[info.st_ino]=stream.tell()-len(chunk)+last+1
                    for key in _transport_events(chunk[:last].splitlines()):
                        result[key]+=1
            except OSError:
                continue
    try:
        observe(True)
        for i in range(31):
            if core_pid()!=pid or result is not _WORK or time.time()>end+3:break
            if i in (0,5,15) and not result['public_ok']:
                rc,code=sh(['/usr/bin/curl','-q','--noproxy','','-s','-o','/dev/null',
                    '-w','%{http_code}','-m','6','-x','http://127.0.0.1:10810',
                    'https://codex-cloud-backend.chatgpt.com/'],8)
                result['public_ok']=rc==0 and code in ('200','401')
            observe()
            if time.time()>=end:break
            time.sleep(3)
        if result is _WORK and core_pid()==pid:
            observe()
            result['phase']='finished'
            alog('切换后检查：工作入口%s，远程连接恢复 %d，历史响应 %d，请求超时 %d，心跳超时 %d' %
                 ('可达' if result['public_ok'] else '未确认',result['connected'],
                  result['history'],result['timeout'],result['heartbeat']))
        else:result['phase']='stopped'
    except Exception:
        result['phase']='unavailable'


def _start_watch(pid):
    threading.Thread(target=_watch_work,args=(pid,),daemon=True).start()


def auto_route_tick():
    """健康判定：多目标投票；切换：先验证再保留，失败立即回滚"""
    now=time.time()
    gap=now-_AUTO.get('last_check',now)
    _AUTO['last_check']=now
    if gap < 0 or gap > AUTO_INTERVAL*3:
        _AUTO.update(fail=0,pin_fail=0)
        alog('检测间隔过长，重新累计失败次数')
    st = load_settings()
    if not st.get("auto_route", True) or not core_pid() or (
            os.path.isfile(MODE) and open(MODE).read().strip()=='direct'):
        _AUTO.update(fail=0,pin_fail=0)
        return
    try:
        cur = json.load(open(os.path.join(BASE, "node.json")))
    except Exception:
        return

    before=_route_snapshot()
    pid=core_pid()
    if not pid or cur!=json.loads(before['node.json']):return
    owner=(pid,hash(before['node.json']),hash(before['settings.json']),hash(before['mode.txt']))
    if _AUTO.get('owner') not in (None,owner):
        _AUTO.update(fail=0,pin_fail=0)
    _AUTO['owner']=owner
    ok_n, best, detail = probe_targets()
    if pid!=core_pid() or before!=_route_snapshot():
        _AUTO.update(fail=0,pin_fail=0)
        return
    if not 0 <= time.time()-now <= 15:
        _AUTO.update(fail=0,pin_fail=0)
        return
    _AUTO["last"] = best if ok_n else None
    healthy = healthy_enough(ok_n, best) or _work_alive(detail)

    # 1) 手动锁定：只探测记录，绝不自动解锁/切换
    if cur.get("pinned"):
        _AUTO["fail"]=0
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
    if _AUTO["last_switch"]>now:_AUTO["last_switch"]=0
    if time.time() - _AUTO["last_switch"] < 120:
        return

    # The first three health votes and the final confirmation are independent.
    if not _still_current(before,pid):return
    _AUTO['last_switch']=time.time()
    prepared=_find_replacement(cur,st,before,pid)
    if not _still_current(before,pid):return
    if not prepared:
        alog('暂无通过独立验证的替代线路，未中断当前连接')
        return
    ok,best,detail=probe_targets()
    if healthy_enough(ok,best) or _work_alive(detail):
        _AUTO.update(fail=0,last_switch=0)
        alog('原线路已恢复，保留现有连接')
        return
    elapsed=time.time()-_AUTO['last_switch']
    if not 0<=elapsed<=90:
        _AUTO.update(fail=0,pin_fail=0)
        alog('验证结果已过期，保留当前连接')
        return
    _commit_route(before,pid,prepared)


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
    return {"route_check": "isolated-v2", "work_health": dict(_WORK), "core": {"running": bool(pid), "pid": pid},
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
            "latencies": dict(_LAT["data"])}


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


# Only fresh errors on the active upstream can accelerate checks. No log line
# or endpoint address goes into panel status.
class ResetWindow:
    def __init__(self):
        self.key = None
        self.pos = 0
        self.pending = b""
        self.hits = []
        self.last = 0

    def poll(self, now):
        try:
            st = os.stat(LOG)
            key = (st.st_ino, os.stat(PIDF).st_mtime_ns, os.stat(CONFIG).st_mtime_ns)
            if key != self.key or self.pos > st.st_size or not 0 <= now-self.last <= 45:
                self.key, self.pos, self.pending, self.hits = key, st.st_size, b"", []
                return False
            if st.st_size == self.pos:
                return False
            with open(CONFIG) as config:
                outbound = next(x for x in json.load(config)['outbounds'] if x['tag']=='proxy')
            if outbound.get('streamSettings',{}).get('network')!='ws':
                self.pos=st.st_size
                return False
            target=outbound['settings']['vnext'][0]
            needle=('websocket: failed to dial to %s:%d ' %
                    (target['address'],target['port'])).encode()
            with open(LOG,'rb') as f:
                if st.st_size-self.pos>131072:
                    self.pending=b""
                    self.pos=st.st_size-131072
                f.seek(self.pos)
                rows=(self.pending+f.read(131072)).split(b'\n')
                self.pos=f.tell()
            self.pending=rows.pop()[-2048:]
            self.hits=[t for t in self.hits if 0<=now-t<=5]
            for row in rows:
                if needle not in row or b'connection reset by peer' not in row:
                    continue
                try:
                    ts=time.mktime(time.strptime(row[:19].decode('ascii'),'%Y/%m/%d %H:%M:%S'))
                except (ValueError,UnicodeError,OverflowError):
                    continue
                if 0<=now-ts<=5:
                    self.hits.append(ts)
            self.hits=self.hits[-256:]
            return len(self.hits)>=6 and len(set(self.hits))>=2
        except (OSError,ValueError,StopIteration,KeyError,IndexError,TypeError):
            return False
        finally:
            self.last=now


def _next_probe(now, due, burst, last_fast):
    if now>=due or due-now>45:
        return True
    return burst and now-last_fast>=2 and now-_AUTO.get('last_check',0)>=2


def _delay():
    # Slow links get the normal timeout. Only speed up the gaps when failing.
    if 0<_AUTO['fail']<AUTO_FAIL_N:
        return 5
    return AUTO_INTERVAL


def _auto_worker():
    watcher=ResetWindow()
    due=last_fast=last_notice=quiet_until=0
    while True:
        now=time.time()
        try:
            burst=watcher.poll(now)
            if _next_probe(now,due,burst,last_fast):
                fast=(burst and now>=quiet_until and time.time()-_AUTO.get('last_switch',0)>=120
                      and load_settings().get('auto_route',True)
                      and not current_node().get('pinned'))
                if fast or now>=due or due-now>45:
                    if fast and now-last_notice>=30:
                        last_notice=now
                        alog('当前入口连续重置，提前复测，保持连接')
                    auto_route_tick()
                    last_fast=time.time()
                    if fast and not _AUTO['fail']:
                        quiet_until=last_fast+AUTO_INTERVAL
                    due=last_fast+_delay()
        except Exception as exc:
            alog('健康检查异常 (%s)' % type(exc).__name__)
            last_fast=time.time()
            due=last_fast+AUTO_INTERVAL
        time.sleep(1)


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
            except (BrokenPipeError,ConnectionResetError):return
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
        # Serialize manual writes and automatic commits, including generation.
        with _lock:
            return self._mutate(p,body)

    def _mutate(self,p,body):
        if p.path == "/api/core":
            a = body.get("action")
            if a=="restart" or (a=="start" and not core_pid()):
                if sh(["python3",os.path.join(BASE,"make-config.py")],18)[0]:
                    return self._send(200,{"ok":False,"msg":"config generation failed"})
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
