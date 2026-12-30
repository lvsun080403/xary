"""Offline tests for the macOS config generator's Cloudflare edge selection.

Run from the repository root:  python -m unittest discover -s tests -v
No sockets are opened: DNS and the TLS/WS probe are injected.
"""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "mac" / "runtime"
spec = importlib.util.spec_from_file_location("xary_make_config", RUNTIME / "make-config.py")
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)

WS_NODE = {
    "address": "sub.example.com", "port": 443,
    "uuid": "00000000-0000-4000-8000-000000000000",
    "serverName": "sub.example.com", "transport": "ws", "path": "/ws",
    "host": "sub.example.com", "fingerprint": "chrome",
    "socksPort": 10809, "httpPort": 10810, "type": "vless",
    "name": "LA-CF-WS",
}


def dns_answer(*ips):
    return lambda host, port, family, kind: [
        (family.value if hasattr(family, "value") else 2, 1, 6, "", (ip, 0)) for ip in ips]


class EdgeSelection(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.cache = os.path.join(self.tmp.name, "cf-edge.json")

    def test_races_cached_dns_and_seeds_and_caches_fastest(self):
        gen.dump({"host": "sub.example.com", "ip": "198.51.100.30", "latency": 9}, self.cache)
        seen = {}
        lat = {"198.51.100.30": 0.9, "203.0.113.20": 0.5, "203.0.113.21": 0.2, "198.51.100.31": 0.7}

        def probe(ip, host, path, sni):
            seen[ip] = (host, path, sni)
            return lat.get(ip)

        best = gen._pick_cf_edge("sub.example.com", "/ws", "sub.example.com", cache_path=self.cache,
                                 seeds=["198.51.100.30", "198.51.100.31"], probe=probe,
                                 dns=dns_answer("203.0.113.20", "203.0.113.21", "203.0.113.20"))
        self.assertEqual(best, "203.0.113.21")
        self.assertEqual(set(seen), set(lat))
        self.assertEqual(seen[best], ("sub.example.com", "/ws", "sub.example.com"))
        meta = json.loads(Path(self.cache).read_text(encoding="utf-8"))
        self.assertEqual(meta["ip"], best)
        self.assertEqual(meta["tested"], 4)
        self.assertEqual(meta["ok"], 4)
        self.assertEqual(meta["latency"], 0.2)

    def test_cache_from_another_host_is_not_a_candidate(self):
        gen.dump({"host": "old.example.com", "ip": "203.0.113.99"}, self.cache)
        seen = []
        best = gen._pick_cf_edge("sub.example.com", "/ws", "sub.example.com", cache_path=self.cache,
                                 seeds=["198.51.100.31"], probe=lambda *a: seen.append(a[0]) or 1.0,
                                 dns=dns_answer("203.0.113.20"))
        self.assertEqual(best, "203.0.113.20")
        self.assertEqual(set(seen), {"203.0.113.20", "198.51.100.31"})

    def test_total_failure_keeps_previous_cache_and_returns_none(self):
        old = {"host": "sub.example.com", "ip": "198.51.100.30", "latency": 1.2, "ok": 3}
        gen.dump(old, self.cache)
        before = Path(self.cache).read_bytes()
        self.assertIsNone(gen._pick_cf_edge("sub.example.com", "/ws", "sub.example.com", cache_path=self.cache,
                                            seeds=[], probe=lambda *a: None, dns=lambda *a: []))
        self.assertEqual(Path(self.cache).read_bytes(), before)

    def test_probe_exception_is_a_failed_candidate_not_a_crash(self):
        def boom(ip, *a):
            if ip.endswith(".31"):
                raise OSError("network down")
            return 0.4
        best = gen._pick_cf_edge("sub.example.com", "/ws", "sub.example.com", cache_path=self.cache,
                                 seeds=["198.51.100.30", "198.51.100.31"], probe=boom, dns=lambda *a: [])
        self.assertEqual(best, "198.51.100.30")

    def test_probe_refuses_header_injection_before_connecting(self):
        self.assertIsNone(gen._ws_probe("198.51.100.30", "example.com", "/ws\r\nX: y", "example.com"))


class ConfigGeneration(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        for name in ("routing-source.json", "settings.json", "mode.txt"):
            shutil.copyfile(RUNTIME / name, self.dir / name)
        self.orig_pick, self.orig_v4 = gen._pick_cf_edge, gen._v4
        self.addCleanup(setattr, gen, "_pick_cf_edge", self.orig_pick)
        self.addCleanup(setattr, gen, "_v4", self.orig_v4)
        gen._v4 = lambda host: "198.51.100.99"

    def write_node(self, node):
        (self.dir / "node.json").write_text(json.dumps(node), encoding="utf-8")
        return gen.main(str(self.dir))

    def test_ws_selected_edge_feeds_all_ws_outbounds_and_keeps_rule_order(self):
        gen._pick_cf_edge = lambda *a, **k: None
        original = self.write_node(WS_NODE)["routing"]["rules"]
        original_summary = json.loads((self.dir / "rules-active.json").read_text(encoding="utf-8"))
        gen._pick_cf_edge = lambda *a, **k: "203.0.113.21"
        cfg = self.write_node(WS_NODE)
        out = {o["tag"]: o for o in cfg["outbounds"]}
        self.assertEqual(out["proxy"]["settings"]["vnext"][0]["address"], "203.0.113.21")
        self.assertNotIn("mux", out["proxy"])
        self.assertEqual(out["chatgpt-cf"]["settings"]["vnext"][0]["address"], "203.0.113.21")
        self.assertEqual(out["chatgpt-cf"]["mux"], {"enabled": True, "concurrency": 4, "xudpConcurrency": -1})
        self.assertNotIn("mux", out["chatgpt-remote"])
        self.assertEqual(out["chatgpt-remote"]["settings"]["vnext"][0]["address"], "203.0.113.21")
        rules = cfg["routing"]["rules"]
        pos = next(i for i, r in enumerate(original)
                   if r.get("outboundTag") == "proxy" and "domain:chatgpt.com" in r.get("domain", []))
        remote = {"type": "field", "domain": ["full:chatgpt.com"], "network": "tcp", "outboundTag": "chatgpt-remote"}
        sync = {"type": "field", "domain": ["full:codex-cloud-backend.chatgpt.com", "full:codex-cloud-environments.chatgpt.com", "full:ws.chatgpt.com"],
                "network": "tcp", "outboundTag": "proxy"}
        chat = {"type": "field", "domain": ["domain:chatgpt.com"], "network": "tcp", "outboundTag": "chatgpt-cf"}
        self.assertEqual(rules, original[:pos] + [remote, sync, chat] + original[pos:])
        self.assertEqual(rules[pos + 3], original[pos])
        self.assertEqual(rules[0]["outboundTag"], "api")
        summary = json.loads((self.dir / "rules-active.json").read_text(encoding="utf-8"))
        self.assertEqual(len(summary), len(original_summary) + 3)
        self.assertEqual([s["tag"] for s in summary[pos - 1:pos + 2]], ["chatgpt-remote", "proxy", "chatgpt-cf"])
        self.assertEqual(summary[pos]["count"], 3)
        self.assertEqual(summary[pos + 2:], original_summary[pos - 1:])

    def test_no_working_edge_keeps_dns_mode_without_split(self):
        gen._pick_cf_edge = lambda *a, **k: None
        cfg = self.write_node(WS_NODE)
        self.assertEqual([o["tag"] for o in cfg["outbounds"]], ["proxy", "direct", "block"])
        self.assertEqual(cfg["outbounds"][0]["settings"]["vnext"][0]["address"], "198.51.100.99")
        self.assertEqual(cfg["routing"]["rules"][0]["outboundTag"], "api")
        self.assertNotIn("chatgpt-cf", [r.get("outboundTag") for r in cfg["routing"]["rules"]])

    def test_explicit_edge_wins_over_automatic_choice(self):
        gen._pick_cf_edge = lambda *a, **k: "203.0.113.21"
        cfg = self.write_node(dict(WS_NODE, cfEdge="198.51.100.40"))
        for tag in ("proxy", "chatgpt-cf", "chatgpt-remote"):
            out = next(o for o in cfg["outbounds"] if o["tag"] == tag)
            self.assertEqual(out["settings"]["vnext"][0]["address"], "198.51.100.40")

    def test_direct_mode_does_not_emit_split_rules_or_probe(self):
        (self.dir / "mode.txt").write_text("direct\n", encoding="utf-8")

        def never(*a, **k):
            raise AssertionError("direct mode must not probe edges")

        gen._pick_cf_edge = never
        cfg = self.write_node(WS_NODE)
        self.assertEqual([r["outboundTag"] for r in cfg["routing"]["rules"]], ["direct"])
        self.assertEqual([o["tag"] for o in cfg["outbounds"]], ["proxy", "direct", "block"])

    def test_other_ws_node_never_probes_or_gets_split_rules(self):
        def never(*a, **k):
            raise AssertionError("only the documented rule-mode WS backup opts in")

        gen._pick_cf_edge = never
        cfg = self.write_node(dict(WS_NODE, name="MY-OWN-WS"))
        self.assertEqual([o["tag"] for o in cfg["outbounds"]], ["proxy", "direct", "block"])
        self.assertEqual(cfg["outbounds"][0]["settings"]["vnext"][0]["address"], "198.51.100.99")
        self.assertNotIn("chatgpt-cf", [r.get("outboundTag") for r in cfg["routing"]["rules"]])

    def test_reality_node_never_probes_or_changes(self):
        def never(*a, **k):
            raise AssertionError("must not probe for a non-WS node")
        gen._pick_cf_edge = never
        node = json.loads((RUNTIME / "node.example.json").read_text(encoding="utf-8"))
        cfg = self.write_node(node)
        self.assertEqual([o["tag"] for o in cfg["outbounds"]], ["proxy", "direct", "block"])
        self.assertEqual(cfg["outbounds"][0]["streamSettings"]["security"], "reality")
        self.assertEqual(cfg["outbounds"][0]["settings"]["vnext"][0]["address"], "203.0.113.10")
        self.assertNotIn("chatgpt-cf", [r.get("outboundTag") for r in cfg["routing"]["rules"]])


if __name__ == "__main__":
    unittest.main()
