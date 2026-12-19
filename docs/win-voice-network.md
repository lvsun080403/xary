# Windows voice network — the loopback relay

The Windows build used to leave the ChatGPT desktop app's realtime audio path alone. On the
maintainer's network that path opened plain HTTPS to `chatgpt.com` and `ab.chatgpt.com`, and those
names resolved to addresses the app could not reach through the tunnel. The routing table was not
the problem: the connections never reached `xray.exe`.

1.7.0 adds a small relay in front of those names. It is four loopback listeners and four `hosts`
entries. There is **no TLS interception, no certificate replacement and no browser setting**: the
app still opens TLS to the real hostname, the relay only forwards the TCP bytes through Xary's
local HTTP inbound.

```
app  ──►  chatgpt.com / ab.chatgpt.com     (hosts → 127.79.17.1 / .2 :443)
              │
              ▼
         Xary 127.79.17.1:443  chatgpt.com      ─┐
         Xary 127.79.17.2:443  ab.chatgpt.com   ─┤  dokodemo-door → http 127.0.0.1:10810 → proxy
         Xary 127.79.17.3:80/443  c.pki.goog    ─┤
         Xary 127.79.17.4:80/443  i.pki.goog    ─┘
```

`c.pki.goog` / `i.pki.goog` are Google's certificate status services. Windows checks revocation
before it trusts a new certificate; on a network where those endpoints only answer through the
proxy, Windows gets an HTML page instead of a CRL and fails the check silently. Two routing rules
(`full:c.pki.goog`, `full:i.pki.goog` → `proxy`) sit at the very top of every client preset, ahead
of every other rule.

## Files

| File | What it is |
|---|---|
| `win/scripts/skydive-relay.json` | six `dokodemo-door` inbounds on `127.79.17.1`–`.4`, one HTTP outbound to `127.0.0.1:10810` |
| `win/scripts/voice-hosts.ps1` | adds / removes the two marked blocks in `hosts` (requires Administrator) |
| `win/scripts/voice-pki.ps1` | puts the two PKI routing rules into the presets, or removes them again |
| `win/scripts/voice-setup.ps1` | starts the relay, installs the hosts block, verifies HTTPS through it; `-Undo` reverses it |
| `win/scripts/启用语音网络.cmd` | double-click: `voice-pki.ps1` then `voice-setup.ps1` |
| `win/scripts/还原语音网络.cmd` | double-click: `voice-setup.ps1 -Undo` then `voice-pki.ps1 -Undo` |
| `win/presets/client-tcp443.json` | REALITY/TCP on port 443 — the fallback added in 1.7.0 |

The loopback addresses in `skydive-relay.json` are Windows-specific: Windows accepts `127.0.0.0/8`
as loopback, so a listener on `127.79.17.1` is reachable locally without touching the routing table.

## Use it

1. Make sure Xary is running and the system proxy is on (`1-连接.bat`).
2. Double-click `scripts\启用语音网络.cmd`. Windows asks once for elevation — `hosts` is
   machine-wide. The script stops at the first failed check.
3. Fully quit and reopen the ChatGPT app.

The script verifies before reporting success: it resolves `chatgpt.com` and `ab.chatgpt.com` to
`127.79.17.1` / `.2` with `curl --resolve` and expects the loopback address, a status in
2xx–4xx and a valid TLS handshake. `hosts` has a duplicate / conflict check and is backed up as
`hosts.bak-yyyy-MM-dd` before it is changed.

Manual form, from the unzipped `win\` folder:

```powershell
.\scripts\voice-pki.ps1              # add the two rules, validate with xray run -test
.\scripts\voice-setup.ps1            # relay + hosts + verification (elevates for hosts only)
.\scripts\voice-setup.ps1 -TestOnly  # hosts helper round-trip, duplicate and conflict tests
```

## Remove it

`scripts\还原语音网络.cmd` does both halves in the right order: it removes the hosts blocks and
stops the relay first, then removes the PKI rules. Do this **before** stopping or uninstalling
Xary — while the hosts block is present, every app on the machine that resolves those four names
depends on the relay.

```powershell
.\scripts\voice-setup.ps1 -Undo   # hosts blocks out, relay stopped
.\scripts\voice-pki.ps1 -Undo     # PKI rules out of the presets
```

`voice-pki.ps1 -Undo` needs the presets to still contain the exact rule it wrote; if a preset was
edited by hand and the rule is gone, it leaves the file alone. Each change keeps a
`<file>.bak-yyyy-MM-dd` copy next to the original.

## What the auto-route loop does with it

`auto-switch.ps1 -Watch` checks for the hosts block (`# Xary Skydive 20261219 begin`) on every
tick. When it is present and the relay is not running, the watcher starts it from
`skydive-relay.json`; when the block is absent it starts nothing. Without `-Watch`, the relay is
started by `voice-setup.ps1` and lives until you stop it or undo.

## Limits

- No traffic is decrypted. The relay is a TCP forwarder, not a MITM proxy.
- Only those four exact names go to loopback. Subdomains are not wildcarded.
- `hosts` cannot hold a port. The relay listens on 443 and 80, so nothing else may already own
  those addresses on the loopback interface. The hosts helper refuses to apply the block while the
  expected listeners are not owned by `xray.exe`.
- The relay forwards **through the local HTTP inbound** (`127.0.0.1:10810` in this repository's
  presets). If you changed `httpPort` in the presets, change the outbound port in
  `skydive-relay.json` to match.
- The 2026-12-19 measurements come from the maintainer's network: STUN probes 3/3, TCP
  establishment 5/5, `chatgpt.com/robots.txt` 200, `ab.chatgpt.com/` 403, `/realtime/sd` 405, TLS
  verification pass. This is a working relay, not a guarantee that every voice deployment path
  succeeds on every network.
