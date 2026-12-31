# Windows scripts and launchers

Operator guide: [`../README.md`](../README.md) · Detailed design and evidence:
[`../../docs/win-unified-setup.md`](../../docs/win-unified-setup.md) · Upstream field note for
2.2.0: [`../../docs/windows-duplex-2026-12-31-b.zh-CN.md`](../../docs/windows-duplex-2026-12-31-b.zh-CN.md).

The Release zip flattens the runnable Windows files under `win\` beside seven root `.cmd` launchers.
This source tree separates them for review:

| Folder | Release location | Contents |
|---|---|---|
| `win/launchers` | archive root `*.cmd` | seven entry points: preflight, install, status, refresh CF edge, manual bidirectional check, compatibility upload-check alias, undo |
| `win/scripts` | `win\` | setup/hosts/watchdog/CF/start/switch/generator scripts, manifest and compatibility aliases |
| `win/presets` | `win\` | sanitized client route configs and loopback relay configs |
| `win/rules`, `win/policies` | `win\rules`, `win\policies` | routing tables, geosite/ip policy inputs and v2rayN export |

Entry mapping (`-File` from the extracted root):

```powershell
.\win\xary-setup.ps1 -Mode Check      # 部署前检查.cmd
.\win\xary-setup.ps1 -Mode Install    # 一键部署.cmd
.\win\xary-setup.ps1 -Mode Status     # 连接检查.cmd
.\win\xary-setup.ps1 -Mode Refresh    # 刷新CF入口.cmd
.\win\xary-setup.ps1 -Mode Upload     # 双向传输检查.cmd / alias 上传检查.cmd
.\win\xary-setup.ps1 -Mode Undo       # 一键还原.cmd
```

`-Mode Upload` prints synthetic timings only and does not switch. It is not an install mode.
`deploy.json` is the raw-byte manifest; `installable: false` in the public bundle is intentional.
Editing a config or copying only one script invalidates hashes or breaks relative paths. Keep the
whole extracted tree; never deploy from a partial copy or expose a private full build.
