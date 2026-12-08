# Changelog

## 1.0.0 — 2026-12-08

First public release. Sanitized snapshot of a working macOS + Windows setup.

### Added

- `mac/` — AppKit shell source (`main.swift`), stdlib-only panel (`server.py`, `index.html`),
  `make-config.py` with three outbound branches (REALITY / VLESS-WS / hysteria2), routing source,
  node examples, and `start.sh` / `stop.sh` / `status.sh` / `service.sh` for panel-less operation.
- `win/` — `make-config.ps1`, `switch-proxy.ps1`, four `.bat` launchers plus ASCII aliases, and the
  13-group routing table in three forms (`rules.yaml`, `rules.json`, `routing-full.json`).
- `docs/` — architecture, routing rationale, troubleshooting (troubleshooting.md), the
  desensitization contract, and the unedited debugging log that produced all of it.
- `.github/workflows/checks.yml` — Python/JSON/shell/PowerShell syntax, relative-link resolution,
  and an "no non-reserved IPv4 literal" guard.

### Changed from the pre-release zip

- `make-config.ps1` gained `type=hysteria2` and `transport=ws` branches; WS nodes force `flow: ""`
  and `security: "tls"` (previously hardcoded `tcp + reality`, so WS had to be hand-edited).
- `switch-proxy.ps1` now bypasses the node address from `node.json` in `ProxyOverride`, in addition
  to `<local>`. The old value sent traffic for the server itself through the tunnel.
- `make-config.ps1` / `switch-proxy.ps1` resolve `node.json`, `rules/`, `app/` relative to the
  script, so the same files work in the repo layout (`win/scripts/…`) and the flat Release layout.
- Added ASCII launcher aliases (`connect.bat`, `disconnect.bat`, `stop-node.bat`,
  `build-config.bat`, `edit-rules.bat`) for shells and paths where the Chinese filenames are painful.

### Known issues

- `rules.json` is missing `geosite:private` and the `udp:443` block that `routing-full.json` and
  the macOS source carry — four files, no single generator.
- macOS `runtime/xray` is arm64 only; Intel Macs are untested.
- The app bundle is unsigned; `xattr -dr com.apple.quarantine` is required on first launch.
- Release zips are the pre-fix build; `main` is ahead of them. v1.1.0 will re-cut both.
