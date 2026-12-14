# When an IP stops working

One day a node that has been up for weeks loses 90% of its inbound TCP, while outbound
from the box is untouched and the provider's console says the machine is healthy. Nothing
in your config changed. This is what an address-level filter looks like, how to prove it,
and the ticket that gets you a new IPv4 instead of a support loop.

The measurements below are from a real case: a Los Angeles VPS that kept serving at full
speed to every other network but collapsed to ~1 Mbps from one ISP.

## 1. Rule out the server first

Two minutes, all inside SSH or the provider's VNC console:

```bash
uptime; free -m; df -h /                 # healthy box, low load
ss -lntup | grep -E ':443|:2053|:8080|:30502'
curl -4 -s https://ifconfig.me           # outbound still works
ufw status verbose; iptables -S | head   # no rule matching your home address
fail2ban-client status sshd              # no ban for your IP
```

If the console works and outbound works, the machine and the service are not the problem.
The remaining suspect is the path to one address.

## 2. Measure the inbound path from the client

Four numbers, same minute, same connection:

```powershell
# ICMP loss, 40 packets
ping -n 40 TARGET_IP

# TCP handshake success rate — the number that matters
1..10 | % { (Test-NetConnection TARGET_IP -Port 2053).TcpTestSucceeded }
1..10 | % { (Test-NetConnection TARGET_IP -Port 30502).TcpTestSucceeded }
```

```bash
# from the repo, on macOS/Linux: TCP + TLS in one shot
python3 mac/source/pathcheck.py TARGET_IP 443 --sni www.bing.com
```

Then a traceroute-style sample with per-hop loss — WinMTR on Windows, `mtr -rwzc 100`
on Unix. Keep `Nr` (sample count) honest; 20 samples cannot support a percentage claim.

The signature of an address filter, in one table:

| Measurement | Filtered address | Healthy address |
|---|---|---|
| ICMP loss | 4–30%, often bursty | 0% |
| TCP handshake, 10 tries | 4–5 succeed | 10/10 |
| TLS when TCP succeeds | 5/5 complete | 5/5 |
| Throughput | ~1 Mbps | 35–45 Mbps |
| Second ISP, same server | full speed | full speed |

## 3. Read WinMTR correctly

Three rules, or the numbers will lie to you:

1. **Mid-path loss that recovers downstream is not your loss.** A router deprioritises
   ICMP for transit traffic; if hop 7 shows 21% and the final hop shows 4%, the 21% is
   that router's control-plane policy, not packet loss on your flow.
2. **Only the final hop's `Sent`/`Recv` describes your connection.** 222 sent, 213 received
   is 4% — that is the real number to quote.
3. **`No response from host` means ICMP is filtered, not that the hop is down.** Consecutive
   silent hops usually sit behind one upstream that blocks probes.

Sample from the case above (`Nr = 222`, 1s interval):

| Hop | Node | Loss | Sent / Recv | Best / Avg / Worst |
|---|---|---|---|---|
| 7 | ISP backbone | 21% | — | 145 / 182 / 266 ms |
| 8–17 | no response (ICMP filtered) | — | — | — |
| 18 | provider edge `IPYX-…` | 7% | 266 / 250 | 172 / 190 / 277 ms |
| 24 | target VPS | **4%** | 222 / 213 | 172 / 190 / 235 ms |

A clean 4% at the last hop with 50% TCP handshake failure is the interesting combination:
few packets are lost, but most SYNs never arrive. That is filtering, not congestion.

## 4. The control test that ends the argument

Run the same measurement from a second network — phone hotspot, another ISP, a friend's
line. Same server, same ports, no config change:

```
network A:  1 Mbps,  4/10 TCP handshakes
network B: 35 Mbps, 10/10 TCP handshakes
```

No server-side explanation survives that pair. Say so in the ticket, with both numbers.

## 5. The ticket

What support needs, in this order:

1. **Scope**: one address, one direction (inbound), one date it started.
2. **Server health**: console reachable, load near zero, ports listening — so it is not
   "my VPS is down".
3. **Numbers**: ICMP loss, TCP success rate per port, TLS completion rate, throughput.
4. **The control test**: second network at full speed.
5. **The ask**: a new primary IPv4. Offer to reinstall or reconfigure anything on your side.
   If a re-provision is required, ask explicitly whether disk data is preserved.

Template (replace the placeholders, keep the structure):

```text
Subject: Request: new IPv4 for VPS SERVER_LABEL (TARGET_IP) — inbound filtered

My VPS (SERVER_LABEL, TARGET_IP, LOCATION) has lost almost all inbound connectivity
from my location since DATE. Outbound is fine; the machine is healthy — reachable over
VNC from the control panel, load near zero.

Measured from my network (ISP_A and ISP_B, same result):
- ICMP to TARGET_IP: 30% loss on one network, 0-20% on the other, RTT 194-196 ms
  (gateway 192.168.1.1 shows 0%, so the loss is on the international path).
- TCP SYN success, 10 attempts each: 22/tcp 0/10, 443/tcp 1/10, 2053/tcp 0/10,
  30502/tcp 1/10.
- UDP 443: no packets observed arriving at the server (ss -uanp shows no peers).
- WinMTR (Nr=222): final hop 222 sent / 213 recv, best 172 / avg 190 / worst 235 ms.
  Mid-path loss recovers downstream, so it is control-plane ICMP policy, not flow loss.

From a different network the same server answers every time at ~45 MB/s, so service
config and hardware are not the problem. ufw/iptables are open for the ports above and
fail2ban has no ban for my address.

Please assign a new primary IPv4 to this VPS. I will re-test immediately. If a
re-provision is required, please confirm whether existing disk data is preserved.

SERVER_LABEL / TARGET_IP / OS / LOCATION
```

Expect one round of "please run WinMTR" before they act — have the file ready, and attach
the screenshot rather than pasting text; the Host column is what they match against
their own looking glasses. Just remember the screenshot contains your address and the
backbone hops, so it belongs in the ticket, not in a repo (`docs/` here keeps only the
text version with placeholders).

## 6. After the new address lands

Everything that pins the old IP has to move, in a fixed order. That checklist is
[rotate-ip.md](rotate-ip.md) — DNS first, then the certificate, then the clients.
