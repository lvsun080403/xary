# Turn the Windows system proxy on/off and make the change visible to running apps.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File switch-proxy.ps1 on
#   powershell -NoProfile -ExecutionPolicy Bypass -File switch-proxy.ps1 off
#   powershell -NoProfile -ExecutionPolicy Bypass -File switch-proxy.ps1 on -Bypass "192.0.2.7,panel.example.com"
#
# `on` waits for the core's HTTP port (default 10810, or node.json httpPort) before touching the
# registry, and exits 2 without enabling anything if the port never opens.
#
# ProxyOverride used to be "<local>" only, which sent traffic for the node's own IP and for the
# panel hostname through the tunnel — the classic "panel times out while the proxy is on".
# The server address from node.json is now bypassed automatically.

param(
    [string]$Action = "on",
    [string[]]$Bypass = @(),
    [string]$Root = "",
    [int]$WaitSec = 15
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Root)) {
    $Root = Split-Path -Parent $PSScriptRoot
    if (-not (Test-Path (Join-Path $Root "config.json")) -and (Test-Path (Join-Path $PSScriptRoot "config.json"))) {
        $Root = $PSScriptRoot
    }
}

$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
$httpPort = 10810
$socksPort = 10809

$nodeFile = Join-Path $Root "node.json"
if (Test-Path $nodeFile) {
    try {
        $node = Get-Content $nodeFile -Raw | ConvertFrom-Json
        if ($node.httpPort) { $httpPort = [int]$node.httpPort }
        if ($node.socksPort) { $socksPort = [int]$node.socksPort }
        if ($node.address) { $Bypass += $node.address }
    } catch {
        Write-Host "[WARN] node.json unreadable, using default ports" -ForegroundColor Yellow
    }
}

function Refresh-Proxy {
    $sig = @'
using System;
using System.Runtime.InteropServices;
public class WinInet {
    [DllImport("wininet.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);
}
'@
    if (-not ("WinInet" -as [type])) { Add-Type -TypeDefinition $sig }
    [WinInet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0) | Out-Null  # SETTINGS_CHANGED
    [WinInet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0) | Out-Null  # REFRESH
}

function Test-CorePort([int]$Port, [int]$TimeoutSec) {
    if ($TimeoutSec -le 0) { return $true }
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        $client = New-Object Net.Sockets.TcpClient
        try {
            $pending = $client.BeginConnect("127.0.0.1", $Port, $null, $null)
            if ($pending.AsyncWaitHandle.WaitOne(300) -and $client.Connected) { return $true }
        } catch {
        } finally {
            $client.Close()
        }
        Start-Sleep -Milliseconds 400
    }
    return $false
}

if ($Action -eq "on") {
    # Flipping the registry before the core listens turns every request into a proxy error for as
    # long as startup takes — and if the core never comes up, it stays broken with no clue why.
    if (-not (Test-CorePort $httpPort $WaitSec)) {
        Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord
        Refresh-Proxy
        Write-Host "PROXY NOT ENABLED: nothing is listening on 127.0.0.1:$httpPort after ${WaitSec}s" -ForegroundColor Red
        Write-Host "                   core log: $(Join-Path $Root 'run.log')" -ForegroundColor DarkGray
        Write-Host "                   check: xray run -test -c $(Join-Path $Root 'config.json')" -ForegroundColor DarkGray
        exit 2
    }
    $server = "http=127.0.0.1:$httpPort;https=127.0.0.1:$httpPort;socks=127.0.0.1:$socksPort"
    $override = (@("<local>", "127.0.0.1", "localhost") + $Bypass |
                 Where-Object { $_ } |
                 Select-Object -Unique) -join ";"
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $key -Name ProxyServer -Value $server -Type String
    Set-ItemProperty -Path $key -Name ProxyOverride -Value $override -Type String
    Refresh-Proxy
    Write-Host "PROXY ON  -> http/socks 127.0.0.1:$httpPort/$socksPort" -ForegroundColor Green
    Write-Host "            bypass: $override" -ForegroundColor DarkGray
} else {
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord
    Refresh-Proxy
    Write-Host "PROXY OFF" -ForegroundColor Yellow
}
