param([string]$Action = "on")

$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"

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

if ($Action -eq "on") {
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty -Path $key -Name ProxyServer -Value "http=127.0.0.1:10810;https=127.0.0.1:10810;socks=127.0.0.1:10809" -Type String
    Set-ItemProperty -Path $key -Name ProxyOverride -Value "<local>" -Type String
    Refresh-Proxy
    Write-Host "PROXY ON  -> http/socks 127.0.0.1" -ForegroundColor Green
} else {
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord
    Refresh-Proxy
    Write-Host "PROXY OFF" -ForegroundColor Yellow
}
