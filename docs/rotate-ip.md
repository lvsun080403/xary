# Rotating the node IP

A VPS gets a new IPv4 (provider migration, reinstall, abuse report) and every client that pins the
old address stops working. This is the checklist that survives the panic, written after doing it
once the wrong way round.

**Order matters: DNS → server certificate → clients.** Cloudflare is decoupled from the address, so
fixing DNS first restores the WS path on its own while you are still in SSH.

## 1. Server

```bash
ip -4 addr show | grep inet          # must already show the new address
curl -4 https://ifconfig.me          # and so must the default route
```

### Re-issue the Hysteria2 certificate

The old certificate has the old IP baked into its SAN; every client that pins it now fails the
handshake.

```bash
~/.acme.sh/acme.sh --issue -d NEW_IP --standalone --server letsencrypt \
  --certificate-profile shortlived -k ec-256 --days 6 --force
~/.acme.sh/acme.sh --install-cert -d NEW_IP \
  --key-file       /etc/hysteria/server.key \
  --fullchain-file /etc/hysteria/server.crt \
  --reloadcmd      "systemctl restart hysteria-server"
systemctl is-active hysteria-server
```

Clients that carry `pinnedPeerCertSha256` must be re-pinned after this — the pin is the hash of the
leaf certificate, not of the key, so a re-issue changes it.

### Ports

The 3x-ui panel binds `0.0.0.0`, so it does not care about the address. What it does care about is
that all four listeners came back:

```bash
ss -lntup | grep -E ':443|:2053|:8080|:30502'
```

| Port | Role |
|---|---|
| 443/udp | Hysteria2 |
| 443/tcp | REALITY (primary) |
| 2053/tcp | REALITY (fallback) |
| 8080/tcp | VLESS-WS origin, reached through the tunnel |
| 30502/tcp | panel |

### Tunnel and firewall

`cloudflared` dials out, so a new inbound address does not break it — verify anyway:

```bash
systemctl is-active cloudflared
journalctl -u cloudflared -n 20 --no-pager | grep -i "registered tunnel"
```

Then the rules, including any that were written against the *old* source address:

```bash
ufw status
iptables -L INPUT -n | head -20
```

## 2. Cloudflare

The WS node connects to a hostname, so only the A record is stale.

1. DNS → the `sub` record → replace the content with the new IP, **keep the orange cloud**.
2. The tunnel's CNAME points at `<id>.cfargotunnel.com`; leave it alone.

```powershell
nslookup sub.example.com            # a Cloudflare edge address means traffic still enters via the cloud
```

## 3. Windows client

Config lives in `%APPDATA%\dsh-proxy`. Grep first, edit second — hard-coded addresses hide in more
files than the obvious one:

```powershell
Select-String -Path "$env:APPDATA\dsh-proxy\*" -Pattern 'OLD_IP' -Recurse
```

| File | Change |
|---|---|
| `client-tcp.json` | `outbounds[0].settings.vnext[0].address` |
| `start-proxy.ps1` | the `$ProxyOverride` entry — otherwise the machine proxies its own SSH to the box |
| `auto-switch.ps1`, `switch.ps1` | any probe or node list that names the address |
| `nodes.json` | the share links handed to phones |
| `client-cf.json` | none — it dials the hostname |

Then restart the core and prove the exit address changed:

```powershell
Get-Process xray -ErrorAction SilentlyContinue | Stop-Process -Force
& "$env:APPDATA\dsh-proxy\start-proxy.ps1"
curl.exe -s --ssl-no-revoke -m 15 -x http://127.0.0.1:10809 https://api.ipify.org
```

## 4. Phone

- REALITY node: edit the address only. UUID, `pbk`, `sid`, `sni`, `spx` are unchanged; re-copy the
  share link afterwards.
- WS node: nothing to do.

## 5. What gets forgotten

| Place | Action |
|---|---|
| `~/.ssh/known_hosts` | the old entry now answers with a different host key — delete it instead of debugging `Host key verification failed` |
| provider control panel | updates itself; no edit needed |
| uptime monitors | the target address moved too |
| any script that hard-codes an address | `Select-String -Path <project> -Pattern 'OLD_IP' -Recurse` |

## 6. Rollback

| Point | Restore |
|---|---|
| REALITY client | `client-tcp.json.bak-rotate` |
| proxy bypass list | `start-proxy.ps1.bak-rotate` |
| DNS | point the A record back, orange cloud untouched |

Once the old address is released, rollback is theatre. Confirm the new path first, delete the
backups after.
