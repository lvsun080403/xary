# ChatGPT Relay for macOS (opt-in, 1.0.0 component / Xary 2.0.0)

The original ChatGPT desktop app can bypass the macOS system proxy for some connections.
[`chatgpt-env-sync.md`](chatgpt-env-sync.md) covers applications that honour proxy environment
variables. Xary ChatGPT Relay is a separate, optional fallback for a plain HTTPS connection to
`chatgpt.com:443` that would otherwise leave the machine directly.

The complete operator guide, licence notes and component checks live beside the code in
[`mac/system/relay/README.md`](../mac/system/relay/README.md). This page explains the design and
its limits for reviewers of the main repository.

## Data path

```text
desktop app → system resolution for chatgpt.com:443
           → temporary, host-scoped answer 127.0.0.1
           → relay worker (unprivileged) → Xary HTTP inbound 127.0.0.1:10810
           → your Xary routing rule → your own server → service
```

- The worker is a plain TCP forwarder. It does not terminate TLS, inspect payloads, replace
  certificates or write application data. The app still validates the public certificate.
- Only the main `chatgpt.com` name is steered. Subdomains continue to use ordinary DNS.
- The relay targets Xary's local inbound; it contains no remote endpoint, account or secret.
- The small Objective-C supervisor owns the scoped system-resolver configuration while active.
  It checks the core, system proxy and local port before activating and backs out to an explicit
  inactive state when a prerequisite disappears.
- The C worker runs without administrator privileges. Installation uses a system LaunchDaemon
  and macOS authorization; the bundled binaries are locally ad-hoc signed, **not notarized**.

## Requirements

| Item | Requirement |
|---|---|
| Mac | Apple silicon, macOS 14 or later |
| Xary | app installed at `~/Applications/XaryNative.app`, bundled `xray` runnable |
| proxy | Xary system HTTP/HTTPS proxy enabled on `127.0.0.1:10810` |
| DNS / transport | IPv4, loopback TCP port 443 available, scoped DNS answer supported |
| privileges | administrator authorization for the relay installer only |
| removal | run `05-Uninstall.command`; deleting the extracted release or zip does not uninstall it |

## Commands

Run from the extracted release's `system/relay/` directory. Verify components first:

```bash
shasum -a 256 -c relay-manifest.txt
./01-Install.command      # authorize and install the optional relay
./02-Check.command        # read-only status and checks
./03-Pause.command        # pause steering; restore ordinary resolution
./04-Resume.command       # resume the relay
./05-Uninstall.command    # stop and remove installed relay state
```

If a package manager or archive tool lost execute permission, invoke the command files with
`bash ./01-Install.command`, or restore executable mode on the `.command`/`.sh` files. Do not
disable TLS checks to make the relay work.

## Reading the state

`02-Check.command` reports the component manifest, Xary core and local inbound, system proxy,
scoped resolution and TCP accept path. Typical non-active labels include: proxy disabled, core
not running, waiting for Xary, direct routing mode, another rule owns the domain, local port
unavailable or waiting for DNS. A paused relay intentionally bypasses steering. An unavailable
prerequisite is not a successful relay state.

## Privacy, scope and evidence

- **System-wide while active.** The temporary resolver answer applies to processes that resolve
  `chatgpt.com` through the Mac's system resolver, not just to one app. A dedicated VPN, a
  resolver that ignores the system configuration, or an app connecting to a saved address can
  bypass it.
- **Hosts and certificates unchanged.** No certificate is installed, no root CA is added, no
  traffic is decrypted and no `hosts` file is edited.
- **Plain TCP only.** UDP/QUIC to this name is outside this relay. Xary's own routing still
  governs the onward connection, so an unhealthy node or rule can still prevent access.
- **Pause is not uninstall.** Use pause for temporary normal resolution and uninstall to remove
  the service and scoped configuration.
- **Evidence boundary.** The upstream maintainer reports a working relay and privacy checks on a
  macOS 27.3 test machine. Those are upstream functional reports, not an independent audit or a
  controlled throughput/latency benchmark. No claim is made that this fixes model generation
  speed, remote-session media, voice quality or an unavailable upstream service.

For the raw design, installation paths, state meanings and safety checks, read the component
[README](../mac/system/relay/README.md), its [CHANGELOG](../mac/system/relay/CHANGELOG.md) and
source under `mac/system/relay/Source/`. The main macOS app and its diagnostic
[`Mac-Codex-check.sh`](../mac/Mac-Codex-check.sh) remain separate; the diagnostic is read-only.
