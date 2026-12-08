# Build config.json from node.json + rules/rules.json, then validate it with the core.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File make-config.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File make-config.ps1 -Node ..\node.json -Out ..\config.json
#
# Node types understood:
#   vless + reality   (transport tcp, security reality)      -> default branch
#   vless + ws + tls  (transport: "ws", flow MUST be empty)  -> Cloudflare-Tunnel style
#   hysteria2         (type: "hysteria2", Xray 26.11 wants protocol "hysteria" + version 2)

param(
    [string]$Node = "",
    [string]$Out = "",
    [string]$Root = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Root)) {
    # repo layout: win/scripts -> win ; flat release layout: root next to app\
    $Root = Split-Path -Parent $PSScriptRoot
    if (-not (Test-Path (Join-Path $Root "app\xray.exe")) -and (Test-Path (Join-Path $PSScriptRoot "app\xray.exe"))) {
        $Root = $PSScriptRoot
    }
}
if ([string]::IsNullOrWhiteSpace($Node)) { $Node = Join-Path $Root "node.json" }
if ([string]::IsNullOrWhiteSpace($Out)) { $Out = Join-Path $Root "config.json" }

if (-not (Test-Path $Node)) {
    Write-Host "[ERROR] node file not found: $Node" -ForegroundColor Red
    Write-Host "        copy node.example.json to node.json and fill in your own values" -ForegroundColor Yellow
    exit 1
}

$rulesPath = Join-Path $Root "rules\rules.json"
if (-not (Test-Path $rulesPath)) { $rulesPath = Join-Path $PSScriptRoot "rules\rules.json" }
if (-not (Test-Path $rulesPath)) {
    Write-Host "[ERROR] rules\rules.json not found under $Root" -ForegroundColor Red
    exit 1
}

$n = Get-Content $Node -Raw | ConvertFrom-Json
$rules = (Get-Content $rulesPath -Raw | ConvertFrom-Json).rules

$socksPort = if ($n.socksPort) { [int]$n.socksPort } else { 10809 }
$httpPort = if ($n.httpPort) { [int]$n.httpPort } else { 10810 }

# ---- proxy outbound -------------------------------------------------------
switch ($n.type) {
    "hysteria2" {
        $tls = [ordered]@{ serverName = $(if ($n.serverName) { $n.serverName } else { $n.address }) }
        if ($n.certSha256) { $tls["pinnedPeerCertSha256"] = $n.certSha256 }
        $stream = [ordered]@{
            network          = "hysteria"
            security         = "tls"
            hysteriaSettings = [ordered]@{ version = 2; auth = "$($n.auth)" }
            tlsSettings      = $tls
        }
        if ($n.obfsPassword) {
            $stream["finalmask"] = [ordered]@{
                udp = @([ordered]@{ type = "salamander"; settings = [ordered]@{ password = $n.obfsPassword } })
            }
        }
        $proxy = [ordered]@{
            tag            = "proxy"
            protocol       = "hysteria"
            settings       = [ordered]@{ version = 2; address = $n.address; port = [int]$n.port }
            streamSettings = $stream
        }
    }
    { $n.transport -eq "ws" -or $n.network -eq "ws" } {
        $proxy = [ordered]@{
            tag      = "proxy"
            protocol = "vless"
            settings = [ordered]@{
                vnext = @([ordered]@{
                    address = $n.address
                    port    = [int]$n.port
                    users   = @([ordered]@{ id = $n.uuid; encryption = "none"; flow = "" })
                })
            }
            streamSettings = [ordered]@{
                network      = "ws"
                security     = "tls"
                tlsSettings  = [ordered]@{
                    serverName  = $(if ($n.serverName) { $n.serverName } else { $n.address })
                    fingerprint = $(if ($n.fingerprint) { $n.fingerprint } else { "chrome" })
                }
                wsSettings   = [ordered]@{
                    path = $(if ($n.path) { $n.path } else { "/ws" })
                    host = $(if ($n.host) { $n.host } elseif ($n.serverName) { $n.serverName } else { $n.address })
                }
            }
        }
    }
    default {
        $proxy = [ordered]@{
            tag      = "proxy"
            protocol = "vless"
            settings = [ordered]@{
                vnext = @([ordered]@{
                    address = $n.address
                    port    = [int]$n.port
                    users   = @([ordered]@{ id = $n.uuid; encryption = "none"; flow = "$($n.flow)" })
                })
            }
            streamSettings = [ordered]@{
                network        = "tcp"
                security       = "reality"
                realitySettings = [ordered]@{
                    serverName  = $n.serverName
                    fingerprint = $(if ($n.fingerprint) { $n.fingerprint } else { "chrome" })
                    publicKey   = $n.publicKey
                    shortId     = $n.shortId
                    spiderX     = $(if ($n.spiderX) { $n.spiderX } else { "/" })
                }
            }
        }
    }
}

# ---- full config ----------------------------------------------------------
$config = [ordered]@{
    log     = [ordered]@{ loglevel = "warning" }
    api     = [ordered]@{ tag = "api"; services = @("StatsService", "HandlerService", "LoggerService") }
    stats   = @{}
    policy  = [ordered]@{
        levels = [ordered]@{ "0" = [ordered]@{ statsUserUplink = $true; statsUserDownlink = $true } }
        system = [ordered]@{
            statsInboundUplink    = $true; statsInboundDownlink = $true
            statsOutboundUplink   = $true; statsOutboundDownlink = $true
        }
    }
    inbounds = @(
        [ordered]@{
            tag = "api"; listen = "127.0.0.1"; port = 10085
            protocol = "dokodemo-door"; settings = [ordered]@{ address = "127.0.0.1" }
        },
        [ordered]@{
            listen = "127.0.0.1"; port = $socksPort; protocol = "socks"
            settings = [ordered]@{ udp = $true; auth = "noauth" }
            sniffing = [ordered]@{ enabled = $true; destOverride = @("http", "tls", "quic") }
        },
        [ordered]@{
            listen = "127.0.0.1"; port = $httpPort; protocol = "http"
            settings = [ordered]@{}
            sniffing = [ordered]@{ enabled = $true; destOverride = @("http", "tls", "quic") }
        }
    )
    outbounds = @(
        $proxy,
        [ordered]@{ tag = "direct"; protocol = "freedom"; settings = [ordered]@{} },
        [ordered]@{ tag = "block"; protocol = "blackhole"; settings = [ordered]@{ response = [ordered]@{ type = "http" } } }
    )
    routing = [ordered]@{
        domainStrategy = "IPIfNonMatch"
        rules          = $rules + @([ordered]@{ type = "field"; network = "tcp,udp"; outboundTag = "proxy" })
    }
}
if (-not $config.routing.rules[0].inboundTag) {
    $config.routing.rules = @([ordered]@{ type = "field"; inboundTag = @("api"); outboundTag = "api" }) + $config.routing.rules
}

$json = $config | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "[OK] written: $Out  ($($config.routing.rules.Count) routing rules)" -ForegroundColor Green

$xray = Join-Path $Root "app\xray.exe"
if (-not (Test-Path $xray)) { $xray = Join-Path $PSScriptRoot "app\xray.exe" }
if (Test-Path $xray) {
    Write-Host "[CHECK] validating syntax..." -ForegroundColor Cyan
    & $xray run -test -c $Out
} else {
    Write-Host "[SKIP] core not found ($xray) - cannot validate" -ForegroundColor Yellow
}
