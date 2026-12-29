# auto-switch.ps1 — ChatGPT-first failover for the Windows presets
#
#   .\auto-switch.ps1 -Status              print node table and exit-IP probe, touch nothing
#   .\auto-switch.ps1 -Once                one health tick, switch if the line stays unhealthy
#   .\auto-switch.ps1 -Watch               resident loop, one tick every 60 s
#   .\auto-switch.ps1 -Force tcp443|tcp|cf switch to a candidate now
#   .\auto-switch.ps1 -Pin tcp443|tcp|cf   pin a candidate; auto-route skips while pinned
#   .\auto-switch.ps1 -Unpin               release the pin
#
# Candidates come from auto-nodes.json ({"id","name","config","rank"}), lowest rank first.
# A tick probes ChatGPT through the running core (chatgpt.com/robots.txt, then the Codex
# backend). One lost round is ignored; two consecutive lost rounds open a 180 s cooldown,
# and every other candidate is first proven on its own temporary loopback port before the
# live core is touched. The current line is re-probed right before the swap; if it came
# back, the swap is abandoned. If every candidate fails preflight the running core stays.
#
# In -Watch mode the same loop also keeps skydive-relay.json alive when the voice-network
# hosts block is present (see voice-setup.ps1).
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

$Exe      = Join-Path $Root "app\xray.exe"
$Manifest = Join-Path $Root "auto-nodes.json"
$Log      = Join-Path $Root "auto.log"
$StateF   = Join-Path $Root "auto-state.json"
$PinF     = Join-Path $Root "auto-pin.json"
$ProbeUrl  = "https://chatgpt.com/robots.txt"
$ProbeUrl2 = "https://codex-cloud-backend.chatgpt.com/"
$CooldownSec = 180
$HostsMarker = "# Xary Skydive 20261219 begin"

# The desktop Codex client also opens two backend names directly. Each relay below is started
# on demand, and only when all three checks pass: the hosts file maps the exact name to its
# loopback IP, nothing is listening on that IP:443, and the config beside this script is
# byte-identical to the shipped one (SHA-256 pin). The backend entry is a reference copy of
# an earlier relay; sync-setup.ps1 manages only the executor entry (127.79.17.6).
$CodexRelays = @(
  @{ ip = "127.79.17.5"; name = "codex-cloud-backend.chatgpt.com";      file = "durable-relay.json";         sha256 = "1D0CDBEF0602957A261EA6466E3364DCD469DD959438165736480362EEE689B0" },
  @{ ip = "127.79.17.6"; name = "codex-cloud-environments.chatgpt.com"; file = "codex-executor-relay.json"; sha256 = "153B6031E9C81128EAF243B9174401914471D2D7FBCAB412C43076A645692C43" }
)

function Log($msg) {
  $line = "{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  Add-Content -Path $Log -Value $line -Encoding UTF8
  if (-not $Watch) { Write-Host $line }
}

function Get-Nodes {
  $list = @(
    @{ id = "tcp443"; name = "reality-tcp443"; config = "presets\client-tcp443.json"; rank = 5 },
    @{ id = "tcp";    name = "reality-tcp";    config = "presets\client-tcp.json";    rank = 10 },
    @{ id = "cf";     name = "vless-ws-cf";    config = "presets\client-cf.json";     rank = 40 }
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

function Test-Health([int]$httpPort) {
  foreach ($u in @($ProbeUrl, $ProbeUrl2)) {
    $out = & curl.exe -q -s --ssl-revoke-best-effort --noproxy "localhost.invalid" -o NUL -w "%{http_code} %{time_total}" -m ([string]$FailTT) -x "http://127.0.0.1:$httpPort" $u 2>$null
    if ($LASTEXITCODE -eq 0 -and "$out" -match '^(200|204|401|403|404|405|429) ([0-9.]+)$') {
      $t = [double]::Parse($Matches[2], [Globalization.CultureInfo]::InvariantCulture)
      if ($t -le $FailTT) { return $t }
    }
  }
  return $null
}

function Test-Alternate($node) {
  # Prove a candidate on its own temporary loopback port, both destinations, before touching the live core.
  $probe = $null
  try {
    $path = Resolve-Conf $node.config
    if (-not $path) { return $false }
    $config = Get-Content $path -Encoding UTF8 -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $http = $config.inbounds | Where-Object { $_.protocol -eq "http" } | Select-Object -First 1
    if (-not $http) { return $false }
    $sock = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    try { $sock.Start(); $temporaryPort = $sock.LocalEndpoint.Port } finally { $sock.Stop() }
    $http.listen = "127.0.0.1"
    $http.port = $temporaryPort
    $config.inbounds = @($http)
    $config.log = [pscustomobject]@{ loglevel = "none"; access = "none"; error = "none" }
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.WorkingDirectory = $Root
    $psi.Arguments = "run -c stdin:"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    $probe = [Diagnostics.Process]::Start($psi)
    $raw = [Text.Encoding]::UTF8.GetBytes(($config | ConvertTo-Json -Depth 50 -Compress))
    $probe.StandardInput.BaseStream.Write($raw, 0, $raw.Length)
    $probe.StandardInput.Close()
    Start-Sleep -Milliseconds 800
    if ($probe.HasExited) { return $false }
    $a = Test-Health $temporaryPort
    if ($null -eq $a -or $probe.HasExited) { return $false }
    $b = & curl.exe -q -s --ssl-revoke-best-effort --noproxy "localhost.invalid" -o NUL -w "%{http_code} %{time_total}" -m ([string]$FailTT) -x "http://127.0.0.1:$temporaryPort" $ProbeUrl2 2>$null
    if ($LASTEXITCODE -ne 0 -or "$b" -notmatch '^(200|204|401|403|404|405|429) ([0-9.]+)$') { return $false }
    $t = [double]::Parse($Matches[2], [Globalization.CultureInfo]::InvariantCulture)
    return ($t -le $FailTT -and -not $probe.HasExited)
  } catch { Log ("备用探测异常 " + $node.id); return $false }
  finally {
    if ($probe) { if (-not $probe.HasExited) { $probe.Kill(); [void]$probe.WaitForExit(2000) }; $probe.Dispose() }
  }
}

function Get-CurrentId($nodes) {
  $procs = Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object { $_.ExecutablePath -eq $Exe -and $_.CommandLine }
  foreach ($p in $procs) {
    foreach ($n in $nodes) {
      $leaf = Split-Path $n.config -Leaf
      if ($p.CommandLine -match ('([\\/]|^)' + [regex]::Escape($leaf) + '(["\s]|$)')) { return $n.id }
    }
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
    Where-Object { $_.ExecutablePath -eq $Exe -and $_.CommandLine -match 'client-(tcp443|tcp|cf)\.json' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 600
}

function Start-Node($node) {
  $conf = Get-NodeConf $node.config
  if (-not $conf) { Log "缺少配置 $($node.config)"; return $false }
  $busy = Get-NetTCPConnection -State Listen -LocalPort $conf.http -ErrorAction SilentlyContinue
  if ($busy -and -not (Get-CurrentId (Get-Nodes))) { Log "端口 $($conf.http) 已被其他程序占用，跳过"; return $false }
  Stop-Mine
  $child = Start-Process -PassThru -FilePath $Exe -ArgumentList "run", "-c", "`"$($conf.path)`"" -WindowStyle Hidden `
    -RedirectStandardError (Join-Path $Root "run.log")
  for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 400
    if (-not $child -or $child.HasExited) { return $false }
    $c = New-Object Net.Sockets.TcpClient
    try { $c.Connect("127.0.0.1", $conf.http); $c.Close(); Enable-SysProxy $conf.http; return $true } catch {} finally { $c.Dispose() }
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
      $ip = & curl.exe -s --ssl-revoke-best-effort -m 8 -x "http://127.0.0.1:$($c.http)" https://api.ipify.org 2>$null
      if ($ip) { $eg = "$ip" }
    }
    "{0,-16} {1,-24} {2,8} {3,10}" -f $n.name, "$($c.address):$($c.port)", $(if ($ms) { "$ms ms" } else { "超时" }), $eg
  }
}

function Tick {
  $nodes = Get-Nodes
  $st = Read-State
  $pin = Get-Pin
  $cur = Get-CurrentId $nodes
  if (-not $cur) {
    $target = $null
    if ($pin) { $target = $nodes | Where-Object { $_.id -eq $pin } | Select-Object -First 1 }
    if (-not $target) { $target = $nodes | Where-Object { $_.id -eq "cf" } | Select-Object -First 1 }
    if (-not $target) { $target = $nodes | Sort-Object rank | Select-Object -First 1 }
    Log "内核不在运行，拉起节点 $($target.name)"; Start-Node $target | Out-Null; return
  }
  if ($pin) { return }
  $conf = Get-NodeConf ($nodes | Where-Object { $_.id -eq $cur } | Select-Object -First 1).config

  $tt = Test-Health $conf.http
  if ($null -eq $tt) {
    Start-Sleep -Seconds 3
    $tt = Test-Health $conf.http
  }
  $st.lastTT = $tt
  if ($null -ne $tt) {
    if ($st.fail -gt 0) { Log "原线路恢复 $cur" }
    $st.fail = 0; Save-State $st; return
  }
  $st.fail = [int]$st.fail + 1; Save-State $st
  Log "两个目标均无响应 $cur 第 $($st.fail) 轮"
  if ($st.fail -lt 2) { return }
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  if ($now - [double]$st.lastSwitch -lt $CooldownSec) { Log "冷却中（距上次切换不足 $CooldownSec s）"; return }
  $st.lastSwitch = $now; Save-State $st
  foreach ($n in ($nodes | Where-Object { $_.id -ne $cur } | Sort-Object rank)) {
    if (-not (Test-Alternate $n)) { Log "备用 $($n.id) 独立端口探测未通过，未动主进程"; continue }
    if ((Get-Pin) -or (Get-CurrentId $nodes) -ne $cur) { return }
    $again = Test-Health $conf.http
    if ($null -ne $again) {
      $st.fail = 0; $st.lastTT = $again; Save-State $st
      Log "切换前原线路已恢复，保留连接"; return
    }
    if ((Get-Pin) -or (Get-CurrentId $nodes) -ne $cur) { return }
    Log "备用 $($n.id) 两项均通过，原线路仍无响应，开始切换"
    if (Start-Node $n) {
      Start-Sleep -Seconds 1
      $c2 = Get-NodeConf $n.config
      $newTT = Test-Health $c2.http
      if ($null -ne $newTT) {
        $st.lastSwitch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $st.lastTT = $newTT; $st.fail = 0; Save-State $st
        Log ("已切换到 {0}，{1:N2}s" -f $n.name, $newTT); return
      }
    }
    Log "正式监听失败，恢复 $cur"
    Start-Node (($nodes | Where-Object { $_.id -eq $cur }) | Select-Object -First 1) | Out-Null
    return
  }
  Log "没有通过验证的备用线路，保留原进程"
}

function Start-SkydiveRelay {
  # Only when the user has applied the voice-network hosts block (voice-setup.ps1).
  $relay = Join-Path $Root "skydive-relay.json"
  if (-not (Test-Path -LiteralPath $relay)) { $relay = Join-Path $PSScriptRoot "skydive-relay.json" }
  if (-not (Test-Path -LiteralPath $relay)) { return }
  $hf = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  try { if (-not ([IO.File]::ReadAllText($hf).Contains($HostsMarker))) { return } } catch { return }
  $running = Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object {
    $_.ExecutablePath -eq $Exe -and $_.CommandLine -like "*$relay*"
  }
  if ($running) { return }
  $worker = Start-Process -FilePath $Exe -WorkingDirectory $Root -WindowStyle Hidden -ArgumentList ('run -c "{0}"' -f $relay) -PassThru
  Start-Sleep -Milliseconds 550
  if (-not $worker -or $worker.HasExited) { Log "Skydive relay start failed" } else { Log "Skydive relay started" }
}

function Find-RelayConfig([string]$name) {
  foreach ($dir in @($Root, $PSScriptRoot)) {
    $p = Join-Path $dir $name
    if (Test-Path -LiteralPath $p) { return (Resolve-Path -LiteralPath $p).Path }
  }
  return $null
}

function Start-CodexRelays {
  # Per-tick repair for the two Codex backend relays. A relay that is already listening is
  # left alone; a missing/edited config is never launched, because a hosts entry alone is
  # not a reason to run an arbitrary file. -Watch calls this before the health Tick.
  $hostsFile = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  try { $hostsText = [IO.File]::ReadAllText($hostsFile) } catch { return }
  $listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
  foreach ($entry in $CodexRelays) {
    $pattern = '(?im)^[ \t]*' + [regex]::Escape($entry.ip) + '[ \t]+' + [regex]::Escape($entry.name) + '(?:[ \t#]|\r?$)'
    if ($hostsText -notmatch $pattern) { continue }
    if ($listeners | Where-Object { $_.Address.ToString() -eq $entry.ip -and $_.Port -eq 443 }) { continue }
    $file = Find-RelayConfig $entry.file
    if (-not $file) { continue }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.sha256) { continue }
    $worker = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $file) -WindowStyle Hidden -ArgumentList ('run -c "{0}"' -f $file) -PassThru
    Start-Sleep -Milliseconds 550
    if ($worker -and -not $worker.HasExited) { Log ("Codex relay restored " + $entry.ip) } else { Log ("Codex relay not started " + $entry.ip) }
  }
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
  Log ("GPT 守护启动，间隔 {0}s，健康阈值 {1}s" -f $Interval, $FailTT)
  while ($true) {
    try { Start-CodexRelays } catch { Log ("Codex relay check failed: " + $_.Exception.Message) }
    try { Start-SkydiveRelay } catch { Log ("Skydive relay check failed: " + $_.Exception.Message) }
    try { Tick } catch { Log ("异常: " + $_.Exception.Message) }
    Start-Sleep -Seconds $Interval
  }
}
if ($Once) { Tick; return }
Show-Status
