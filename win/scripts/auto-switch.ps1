# auto-switch.ps1 — 故障切换：探测当前节点，连续不健康就按 rank 换到下一个
#
#   .\auto-switch.ps1 -Status          只打印状态与延迟，不动节点
#   .\auto-switch.ps1 -Once            跑一轮健康检查，不健康就切换
#   .\auto-switch.ps1 -Watch           常驻守护，每 60s 一轮
#   .\auto-switch.ps1 -Force tcp|cf    立刻强制切到指定节点
#   .\auto-switch.ps1 -Pin tcp|cf      锁定节点，自动切换跳过
#   .\auto-switch.ps1 -Unpin           解除锁定
#
# 候选来自 auto-nodes.json：{"id","name","config","rank"}，rank 小的先试。
# 与 macOS 面板的 auto_route_tick() 同一套规则：一次抖动不切、二次确认、120s 冷却。
param(
  [switch]$Status,
  [switch]$Once,
  [switch]$Watch,
  [string]$Force = "",
  [string]$Pin = "",
  [switch]$Unpin,
  [int]$Interval = 60,
  [int]$FailTT = 8
)

$ErrorActionPreference = "Continue"

$Root = $PSScriptRoot
if (Test-Path (Join-Path $Root "..\app\xray.exe")) { $Root = (Resolve-Path (Join-Path $Root "..")).Path }

$Exe     = Join-Path $Root "app\xray.exe"
$Manifest = Join-Path $Root "auto-nodes.json"
$Log     = Join-Path $Root "auto.log"
$StateF  = Join-Path $Root "auto-state.json"
$PinF    = Join-Path $Root "auto-pin.json"
$ProbeUrl  = "https://www.gstatic.com/generate_204"
$ProbeUrl2 = "https://www.google.com/generate_204"

function Log($msg) {
  $line = "{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  Add-Content -Path $Log -Value $line -Encoding UTF8
  if (-not $Watch) { Write-Host $line }
}

function Get-Nodes {
  $list = @(
    @{ id = "tcp"; name = "reality-tcp"; config = "presets\client-tcp.json"; rank = 10 },
    @{ id = "cf";  name = "vless-ws-cf"; config = "presets\client-cf.json";  rank = 40 }
  )
  if (Test-Path $Manifest) {
    try {
      $j = Get-Content $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($j.nodes) { $list = @($j.nodes) }
    } catch { Log "auto-nodes.json 解析失败，用内置候选" }
  }
  $list
}

function Resolve-Conf($cfgName) {
  if ([IO.Path]::IsPathRooted($cfgName)) { if (Test-Path $cfgName) { return $cfgName } else { return $null } }
  foreach ($base in @($Root, (Join-Path $Root ".."), (Join-Path $Root "../.."))) {
    $p = Join-Path $base $cfgName
    if (Test-Path $p) { return (Resolve-Path $p).Path }
  }
  return $null
}

function Get-NodeConf($cfgName) {
  $p = Resolve-Conf $cfgName
  if (-not $p) { return $null }
  try { $j = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
  $ob = $j.outbounds | Where-Object { $_.protocol -in @("vless", "hysteria") } | Select-Object -First 1
  if (-not $ob) { return $null }
  $v = $null
  if ($ob.settings.vnext) { $v = $ob.settings.vnext[0] }
  elseif ($ob.settings.server) { $v = [pscustomobject]@{ address = $ob.settings.server; port = $ob.settings.port } }
  if (-not $v) { return $null }
  $http = $j.inbounds | Where-Object { $_.protocol -eq "http" } | Select-Object -First 1
  [pscustomobject]@{
    path    = $p
    address = $v.address
    port    = [int]$v.port
    http    = $(if ($http) { [int]$http.port } else { 10810 })
    kind    = $ob.streamSettings.network
  }
}

function Test-TcpMs($addr, $port, $try = 3) {
  $best = $null
  for ($i = 0; $i -lt $try; $i++) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $c = New-Object Net.Sockets.TcpClient
    try {
      $iar = $c.BeginConnect($addr, $port, $null, $null)
      if ($iar.AsyncWaitHandle.WaitOne(2000, $false) -and $c.Connected) {
        $sw.Stop(); $ms = [int]$sw.ElapsedMilliseconds
        if ($null -eq $best -or $ms -lt $best) { $best = $ms }
      }
    } catch {} finally { $c.Close() }
  }
  $best
}

function Test-Health($httpPort) {
  foreach ($u in @($ProbeUrl, $ProbeUrl2)) {
    $out = & curl.exe -s --ssl-no-revoke -o NUL -w "%{http_code} %{time_total}" -m ([string]([Math]::Max($FailTT, 2) + 4)) -x "http://127.0.0.1:$httpPort" $u 2>$null
    if ($LASTEXITCODE -eq 0 -and $out) {
      $p = "$out".Trim().Split(" ")
      if ($p.Count -ge 2 -and ($p[0] -eq "204" -or $p[0] -eq "200")) { return [double]$p[1] }
    }
  }
  return $null
}

function Get-CurrentId($nodes) {
  $p = Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Select-Object -First 1
  if (-not $p -or -not $p.CommandLine) { return $null }
  foreach ($n in $nodes) {
    $leaf = Split-Path $n.config -Leaf
    if ($p.CommandLine -match [regex]::Escape($leaf)) { return $n.id }
  }
  return $null
}

function Get-CurrentConf($nodes) {
  $id = Get-CurrentId $nodes
  if (-not $id) { return $null }
  $n = $nodes | Where-Object { $_.id -eq $id } | Select-Object -First 1
  Get-NodeConf $n.config
}

function Stop-Mine {
  Get-CimInstance Win32_Process -Filter "Name='xray.exe'" |
    Where-Object { $_.CommandLine -match 'client-(tcp|cf)\.json' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 600
}

function Start-Node($node) {
  $conf = Get-NodeConf $node.config
  if (-not $conf) { Log "缺少配置 $($node.config)"; return $false }
  Stop-Mine
  Start-Process -FilePath $Exe -ArgumentList "run", "-c", "`"$($conf.path)`"" -WindowStyle Hidden `
    -RedirectStandardError (Join-Path $Root "run.log") | Out-Null
  for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 400
    $c = New-Object Net.Sockets.TcpClient
    try { $c.Connect("127.0.0.1", $conf.http); $c.Close(); Enable-SysProxy $conf.http; return $true } catch {}
  }
  return $false
}

function Enable-SysProxy([int]$httpPort) {
  try {
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty $k -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty $k -Name ProxyServer -Value "127.0.0.1:$httpPort"
    Set-ItemProperty $k -Name ProxyOverride -Value 'localhost;127.*;10.*;172.16.*;192.168.*;<local>'
    if (-not ('WinInet.Helper' -as [type])) {
      Add-Type -Namespace WinInet -Name Helper -MemberDefinition '[DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
    }
    [void][WinInet.Helper]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
    [void][WinInet.Helper]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
  } catch { Log ("系统代理设置失败: " + $_.Exception.Message) }
}

function Read-State {
  $d = [pscustomobject]@{ fail = 0; lastSwitch = [double]0; lastTT = $null }
  if (Test-Path $StateF) {
    try {
      $raw = Get-Content $StateF -Raw -Encoding UTF8
      if ($raw -and $raw.Trim()) {
        $x = $raw | ConvertFrom-Json
        if ($x.PSObject.Properties['fail']) { $d.fail = [int]$x.fail }
        if ($x.PSObject.Properties['lastSwitch']) { $d.lastSwitch = [double]$x.lastSwitch }
        if ($x.PSObject.Properties['lastTT']) { $d.lastTT = $x.lastTT }
      }
    } catch {}
  }
  $d
}
function Save-State($s) {
  try {
    $t = "$StateF.tmp"
    $s | ConvertTo-Json | Set-Content -Path $t -Encoding UTF8 -Force
    Move-Item -Path $t -Destination $StateF -Force
  } catch {}
}

function Get-Pin {
  if (Test-Path $PinF) { try { return (Get-Content $PinF -Raw -Encoding UTF8 | ConvertFrom-Json).id } catch {} }
  return ""
}

function Show-Status {
  $nodes = Get-Nodes
  $cur = Get-CurrentId $nodes
  "当前节点 : " + $(if ($cur) { ($nodes | Where-Object { $_.id -eq $cur }).name } else { "未运行" })
  $pin = Get-Pin
  if ($pin) { "已锁定   : " + ($nodes | Where-Object { $_.id -eq $pin }).name }
  "系统代理 : " + $(if ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings').ProxyEnable -eq 1) { "开" } else { "关" })
  ""
  "{0,-16} {1,-24} {2,8} {3,10}" -f "节点", "地址:端口", "TCP", "出口"
  foreach ($n in $nodes) {
    $c = Get-NodeConf $n.config
    if (-not $c) { "{0,-16} {1}" -f $n.name, "配置缺失"; continue }
    $ms = Test-TcpMs $c.address $c.port
    $eg = "—"
    if ($cur -eq $n.id) {
      $ip = & curl.exe -s --ssl-no-revoke -m 8 -x "http://127.0.0.1:$($c.http)" https://api.ipify.org 2>$null
      if ($ip) { $eg = "$ip" }
    }
    "{0,-16} {1,-24} {2,8} {3,10}" -f $n.name, "$($c.address):$($c.port)", $(if ($ms) { "$ms ms" } else { "超时" }), $eg
  }
}

function Tick {
  $nodes = Get-Nodes
  $st = Read-State
  $pin = Get-Pin
  if ($pin) { Log "已锁定 $pin，跳过自动切换"; return }

  $cur = Get-CurrentId $nodes
  if (-not $cur) {
    $fb = $nodes | Where-Object { $_.id -eq "cf" } | Select-Object -First 1
    if (-not $fb) { $fb = $nodes | Sort-Object rank | Select-Object -First 1 }
    Log "内核不在运行，拉起后备节点 $($fb.name)"; Start-Node $fb | Out-Null; return
  }
  $conf = Get-NodeConf ($nodes | Where-Object { $_.id -eq $cur } | Select-Object -First 1).config

  $tt = Test-Health $conf.http
  $st.lastTT = $tt; Save-State $st
  if ($null -ne $tt -and $tt -le $FailTT) {
    if ($st.fail -gt 0) { Log ("恢复：{0} 可用 {1:N2}s" -f $cur, $tt) }
    $st.fail = 0; Save-State $st; return
  }
  $st.fail = [int]$st.fail + 1
  Log ("不健康 {0}（{1}，连续 {2} 次）" -f $cur, $(if ($null -eq $tt) { "超时" } else { "{0:N2}s" -f $tt }), $st.fail)
  if ($st.fail -eq 1) {
    Start-Sleep -Seconds 5
    $tt2 = Test-Health $conf.http
    if ($null -ne $tt2 -and $tt2 -le $FailTT) {
      $st.fail = 0; Save-State $st; Log ("二次探测恢复 {0:N2}s，不切换" -f $tt2); return
    }
    $st.fail = 2; Log ("二次探测仍不健康（{0}）" -f $(if ($null -eq $tt2) { "超时" } else { "{0:N2}s" -f $tt2 }))
  }
  if (((Get-Date).ToUniversalTime() - [datetime]::UnixEpoch).TotalSeconds - [double]$st.lastSwitch -lt 120) {
    Log "冷却中（距上次切换不足 120s）"; return
  }
  foreach ($n in ($nodes | Where-Object { $_.id -ne $cur } | Sort-Object rank)) {
    Log ("尝试切换到 {0}" -f $n.name)
    if (-not (Start-Node $n)) { Log ("  {0} 起核失败" -f $n.name); continue }
    Start-Sleep -Seconds 2
    $c2 = Get-NodeConf $n.config
    $t2 = Test-Health $c2.http
    if ($null -ne $t2 -and $t2 -le $FailTT) {
      $st.fail = 0
      $st.lastSwitch = ((Get-Date).ToUniversalTime() - [datetime]::UnixEpoch).TotalSeconds
      Save-State $st
      Log ("已切换到 {0}，{1:N2}s" -f $n.name, $t2)
      return
    }
    Log ("  {0} 探测失败" -f $n.name)
  }
  Log "所有候选均失败，保持原节点"
  $st.lastSwitch = ((Get-Date).ToUniversalTime() - [datetime]::UnixEpoch).TotalSeconds
  Save-State $st
}

if ($Status) { Show-Status; return }
if ($Unpin) { if (Test-Path $PinF) { Remove-Item $PinF -Force }; Log "已解除锁定"; return }
if ($Pin) {
  $n = Get-Nodes | Where-Object { $_.id -eq $Pin }
  if (-not $n) { Log "没有 id=$Pin 的候选"; return }
  @{ id = $Pin; at = (Get-Date -Format "s") } | ConvertTo-Json | Set-Content $PinF -Encoding UTF8
  Log ("已锁定 {0}" -f $n.name)
  return
}
if ($Force) {
  $n = Get-Nodes | Where-Object { $_.id -eq $Force }
  if (-not $n) { Log "没有 id=$Force 的候选"; return }
  Log ("强制切换 → {0}" -f $n.name)
  if (Start-Node $n) {
    Start-Sleep -Seconds 1
    $conf = Get-NodeConf $n.config
    $t = Test-Health $conf.http
    Log ("结果: " + $(if ($null -ne $t) { "可用 {0:N2}s" -f $t } else { "探测失败" }))
  }
  return
}
if ($Watch) {
  $created = $false
  $mutex = New-Object System.Threading.Mutex($false, 'Local\XaryAutoSwitchWatch', [ref]$created)
  if (-not $created) { Log "已有守护实例在运行，本实例退出"; return }
  Log ("守护启动，间隔 {0}s，健康阈值 {1}s" -f $Interval, $FailTT)
  while ($true) { try { Tick } catch { Log ("异常: " + $_.Exception.Message) }; Start-Sleep -Seconds $Interval }
}
if ($Once) { Tick; return }
Show-Status
