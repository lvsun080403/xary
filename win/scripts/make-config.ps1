# Build xray config.json from node.json + rules/rules.json
# Usage:  powershell -NoProfile -ExecutionPolicy Bypass -File make-config.ps1
#         powershell -NoProfile -ExecutionPolicy Bypass -File make-config.ps1 -Node node.json -Out config.json

param(
    [string]$Node = "",
    [string]$Out  = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Node)) { $Node = Join-Path $PSScriptRoot "node.json" }
if ([string]::IsNullOrWhiteSpace($Out))  { $Out  = Join-Path $PSScriptRoot "config.json" }

if (-not (Test-Path $Node)) {
    Write-Host "[ERROR] node file not found: $Node" -ForegroundColor Red
    Write-Host "        copy node.example.json to node.json and fill in your own values" -ForegroundColor Yellow
    exit 1
}

$n = Get-Content $Node -Raw | ConvertFrom-Json
$r = Get-Content (Join-Path $PSScriptRoot "rules\rules.json") -Raw | ConvertFrom-Json

$config = [ordered]@{
    log = @{ loglevel = "warning" }
    inbounds = @(
        [ordered]@{
            listen = "127.0.0.1"
            port = [int]$n.socksPort
            protocol = "socks"
            settings = @{ udp = $true }
            sniffing = @{ enabled = $true; destOverride = @("http", "tls", "quic") }
        },
        [ordered]@{
            listen = "127.0.0.1"
            port = [int]$n.httpPort
            protocol = "http"
            settings = @{}
            sniffing = @{ enabled = $true; destOverride = @("http", "tls", "quic") }
        }
    )
    outbounds = @(
        [ordered]@{
            tag = "proxy"
            protocol = "vless"
            settings = @{
                vnext = @(
                    [ordered]@{
                        address = $n.address
                        port = [int]$n.port
                        users = @([ordered]@{ id = $n.uuid; encryption = "none"; flow = $n.flow })
                    }
                )
            }
            streamSettings = [ordered]@{
                network = "tcp"
                security = "reality"
                realitySettings = [ordered]@{
                    serverName = $n.serverName
                    fingerprint = $n.fingerprint
                    publicKey = $n.publicKey
                    shortId = $n.shortId
                    spiderX = $n.spiderX
                }
            }
        },
        [ordered]@{ tag = "direct"; protocol = "freedom"; settings = @{} },
        [ordered]@{ tag = "block"; protocol = "blackhole"; settings = @{ response = @{ type = "http" } } }
    )
    routing = $r
}

$json = $config | ConvertTo-Json -Depth 12
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "[OK] written: $Out" -ForegroundColor Green

$xray = Join-Path $PSScriptRoot "app\xray.exe"
if (Test-Path $xray) {
    Write-Host "[CHECK] validating syntax..." -ForegroundColor Cyan
    & $xray run -test -c $Out
}
