# Using Xary with v2rayN (optional GUI)

The scripts in this repository are the primary interface: double-click a `.bat`, get a proxy. That
is also the least friendly thing for someone who has never seen a `vless://` link before. v2rayN is
the GUI escape hatch — same core, same routing, a window with a list in it.

Xary does **not** bundle v2rayN. Grab it from the upstream releases page and pin the version that
matches the routing preset here:

<https://github.com/2dust/v2rayN/releases> (tested with 7.25.6, `v2rayN-windows-64-desktop.zip`)

## Why the kernel choice matters

v2rayN ships three cores and lets you pick. Only one of them can speak REALITY:

| Core | Where | REALITY |
|---|---|---|
| **Xray** | Settings → Core → Xray (default) | works |
| mihomo | Settings → Core → mihomo | `REALITY authentication failed` |
| sing-box | Settings → Core → sing-box | same handshake failure |

Leave the default alone. This is the single most common way a working node "stops working" after
someone explores the settings menu.

## Import a node

1. Copy the `vless://…` link.
2. `Servers → Import bulk URL from clipboard`.
3. Double-click the imported node so it becomes the active one.
4. Tray icon → `System proxy → Set system proxy`.
5. To measure: right-click the node → `Test server real delay`. Green means the whole chain
   answered, not just that the port is open.

## Import the routing preset

`win/policies/v2rayn-routing.json` is the same policy the scripts enforce, in v2rayN's routing
format:

- DeepSeek and `deepseeksvc.com` → direct (the API does not need a proxy and does not like one)
- CN domestic: the whole `.cn` TLD plus the usual CDN/short-video/streaming domains → direct
- everything else → proxy

Apply it in `Settings → Routing → Import rules from file`, then confirm `domainStrategy` is
`IPIfNonMatch` — without it the `.cn` regexp rule is the only thing doing work.

## Do not run both

`v2rayN` and `1-连接.bat` both write the Windows system proxy. Running them together produces the
most confusing failure mode in this repository: the core is up, the panel says connected, and
nothing loads, because the other process overwrote the proxy setting. Pick one.

## Licence

v2rayN is GPL-3.0 and is distributed by its own project; this repository only ships a routing
preset that happens to be in its format. If you redistribute a v2rayN build, you carry the GPL
obligations with it — ship the licence text and keep the source offer intact.
