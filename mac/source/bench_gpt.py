#!/usr/bin/env python3
"""bench_gpt.py — 测 ChatGPT 链路的延迟与稳定性（走本机 2080 面板 / 10810 HTTP 代理）

用法:
  python3 bench_gpt.py            # 只测当前节点
  python3 bench_gpt.py --all      # 依次切每个节点都测一遍（会改动当前节点）
  python3 bench_gpt.py -n 20      # 每项采样次数

指标:
  成功率、TLS 握手 p50/p90/max、TTFB p50/p90/max、总耗时 p50、抖动（TLS 标准差）
"""
import argparse
import json
import statistics
import subprocess
import sys
import time
import urllib.request

API = "http://127.0.0.1:2080"
PROXY = "http://127.0.0.1:10810"
TARGETS = [
    ("chatgpt.com", "https://chatgpt.com/"),
    ("ab.chatgpt.com", "https://ab.chatgpt.com/"),
    ("api.openai.com", "https://api.openai.com/v1/models"),
    ("cdn.oaistatic.com", "https://cdn.oaistatic.com/"),
]


def api(path, payload=None, timeout=90):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(API + path, data=data,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read() or b"{}")
    except Exception as e:
        return {"error": str(e)}


def status():
    return api("/api/status")


ONE_TIMEOUT = 25


def one(url, timeout=None):
    """返回 (http_code, tls, ttfb, total)；失败时 tls/ttfb/total 为 None"""
    timeout = ONE_TIMEOUT if timeout is None else timeout
    fmt = "%{http_code} %{time_appconnect} %{time_starttransfer} %{time_total}"
    rc = subprocess.run(
        ["/usr/bin/curl", "-s", "-o", "/dev/null", "-m", str(timeout),
         "-x", PROXY, "-w", fmt, url],
        capture_output=True, text=True, timeout=timeout + 5)
    parts = (rc.stdout or "").split()
    if rc.returncode != 0 or len(parts) < 4:
        return (parts[0] if parts else "000"), None, None, None
    try:
        return parts[0], float(parts[1]), float(parts[2]), float(parts[3])
    except ValueError:
        return parts[0], None, None, None


def pct(vals, p):
    if not vals:
        return None
    s = sorted(vals)
    k = max(0, min(len(s) - 1, int(round((p / 100.0) * (len(s) - 1)))))
    return s[k]


def fmt(v, unit="s"):
    return "—" if v is None else f"{v:.2f}{unit}"


def bench_node(label, samples):
    print(f"\n=== {label} ===")
    rows = []
    for name, url in TARGETS:
        codes, tls, ttfb, tot = [], [], [], []
        for _ in range(samples):
            c, a, b, t = one(url)
            codes.append(c)
            if a is not None:
                tls.append(a)
                ttfb.append(b)
                tot.append(t)
        ok = sum(1 for c in codes if c.startswith("2") or c in ("301", "302", "401", "403", "404"))
        hard = [c for c in codes if c == "000"]
        row = {
            "target": name,
            "ok": ok,
            "n": samples,
            "fail": len(hard),
            "tls_p50": pct(tls, 50), "tls_p90": pct(tls, 90),
            "tls_max": max(tls) if tls else None,
            "ttfb_p50": pct(ttfb, 50), "ttfb_p90": pct(ttfb, 90),
            "tot_p50": pct(tot, 50),
            "jitter": statistics.pstdev(tls) if len(tls) > 1 else None,
            "codes": sorted(set(codes)),
        }
        rows.append(row)
        print(f"  {name:18s} 成功 {ok}/{samples}  TLS p50 {fmt(row['tls_p50'])} p90 {fmt(row['tls_p90'])} "
              f"max {fmt(row['tls_max'])}  TTFB p50 {fmt(row['ttfb_p50'])} p90 {fmt(row['ttfb_p90'])}  "
              f"抖动 {fmt(row['jitter'])}  代码 {','.join(row['codes'])}")
    return rows


def pause_auto():
    """--all 会不停切节点，先关自动选路，避免探针互打架把好节点拉黑"""
    try:
        st = api("/api/status")
        prev = (st.get("settings") or {}).get("auto_route", True)
        api("/api/settings", {"auto_route": False})
        return prev
    except Exception:
        return None


def restore_auto(prev, node_index=None):
    try:
        if node_index is not None:
            api("/api/node", {"index": node_index})
            time.sleep(3)
        if prev:
            api("/api/settings", {"auto_route": True})
    except Exception:
        pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-n", "--samples", type=int, default=12)
    ap.add_argument("--all", action="store_true")
    ap.add_argument("-t", "--timeout", type=float, default=25)
    a = ap.parse_args()
    global ONE_TIMEOUT
    ONE_TIMEOUT = a.timeout

    st = status()
    if "node" not in st:
        print("面板无响应：", st)
        return 1
    cur = st["node"]
    print(f"当前节点: {cur['label']}  {cur['address']}:{cur['port']}  "
          f"pinned={cur.get('pinned')}  模式={st.get('mode')}")

    if not a.all:
        bench_node(f"{cur['label']} ({cur['address']}:{cur['port']})", a.samples)
        return 0

    nodes = st.get("nodes", [])
    orig_idx = next((i for i, n in enumerate(nodes)
                     if n.get("address") == cur.get("address") and n.get("port") == cur.get("port")), None)
    auto_prev = pause_auto()          # 全程关自动选路，避免探针互打架把好节点拉黑
    print("已暂停自动选路，测完恢复原节点。")
    try:
        for i, n in enumerate(nodes):
            if n.get("type") == "hysteria2":
                print(f"[{i}] {n['name']}: 跳过（UDP，本地网络不通）")
                continue
            api("/api/node", {"index": i})
            time.sleep(4)
            bench_node(f"[{i}] {n['name']} ({n['address']}:{n['port']})", a.samples)
    finally:
        restore_auto(auto_prev, orig_idx)
        print("已恢复原节点与自动选路。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
