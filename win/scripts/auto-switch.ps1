# auto-switch.ps1 — Xary Windows 自动切换（仿 macOS v2 的 auto_route_tick）
# 用法:
#   .\auto-switch.ps1 -Status            只看状态与延迟，不动节点
#   .\auto-switch.ps1 -Once              跑一轮健康检查，不健康就切换
#   .\auto-switch.ps1 -Watch             常驻守护，每 60s 一轮
#   .\auto-switch.ps1 -Force cf|tcp|tcp443      立刻强制切到指定节点
#   .\auto-switch.ps1 -Pin cf|tcp|tcp443        锁定节点，自动切换跳过
#   .\auto-switch.ps1 -Unpin             解除锁定
param(
  [switch]$Status,
  [switch]$RefreshEdge,
  [switch]$UploadCheck,
  [switch]$Once,
  [switch]$Watch,
  [ValidateSet("cf","tcp","tcp443","")][string]$Force="",
  [ValidateSet("cf","tcp","tcp443","")][string]$Pin="",
  [switch]$Unpin,
  [int]$Interval = 60,
  [int]$FailTT = 8          # 超过这个秒数算不健康（REALITY 实测 5-6s，阈值要大于它）
)

$ErrorActionPreference = "Continue"
$Dir    = "$env:APPDATA\dsh-proxy"
$Exe    = Join-Path $Dir "xray.exe"
$Log    = Join-Path $Dir "auto.log"
$StateF = Join-Path $Dir "auto-route-31b.json"
$NodeF  = Join-Path $Dir "auto-pin.json"
$Port   = 10809
$ProbeUrl  = "https://chatgpt.com/robots.txt"
$ProbeUrl2 = "https://codex-cloud-backend.chatgpt.com/"

# 优先级从高到低，当前线路健康时不切换。
$Nodes = @(
  @{ id="tcp"; name="LA-REALITY-2053"; cfg="client-tcp.json"; rank=20; kind="tcp" },
  @{ id="tcp443"; name="LA-REALITY-443"; cfg="client-tcp443.json"; rank=10; kind="tcp" },
  @{ id="cf"; name="LA-CF-WS"; cfg="client-cf.json"; rank=30; kind="ws" }
)

function Log($msg){
  $line = "{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $msg
  Add-Content -Path $Log -Value $line -Encoding UTF8
  if(-not $Watch){ Write-Host $line }
}

function Get-XaryNodePath($name){
 $normal=Join-Path $Dir $name
 if($name -ne 'client-cf.json'){return $normal}
 try{
  $meta=[IO.File]::ReadAllText((Join-Path $Dir 'cf-edge.json'))|ConvertFrom-Json
  $runtime=Join-Path $Dir 'cf-runtime\client-cf.json'
  if($meta.proxyVerified -and (Get-FileHash -LiteralPath $normal -ErrorAction Stop).Hash -eq $meta.template -and (Get-FileHash -LiteralPath $runtime -ErrorAction Stop).Hash -eq $meta.config){return $runtime}
 }catch{}
 return $normal
}
function Invoke-XaryEdgeCheck([switch]$Manual){
 if(Get-Process -Name v2rayN -ErrorAction SilentlyContinue){return $false}
 $ok=$false
 $m=[Threading.Mutex]::new($false,'Local\XaryCfRefresh30c')
 try{
  try{$ok=$m.WaitOne(0)}catch [Threading.AbandonedMutexException]{$ok=$true}
  if(!$ok){return $false}
  $lib=Join-Path $Dir 'cf-edge.ps1'
  if((Get-FileHash -LiteralPath $lib -ErrorAction Stop).Hash -ne 'bcb91c506a0ffdc26c5e68380116961e24e86e6900e03e5f147933417470b1ac'){throw 'CF module checksum'}
  if((Get-FileHash -LiteralPath (Join-Path $Dir 'cf-seeds.json') -ErrorAction Stop).Hash -ne '8b2f4845aa07c66f160717ca08ec6c28470f6b1a9a6a77e7df8262a3185a0c48'){throw 'CF seed checksum'}
  . $lib
  $res=Update-XaryEdge $Dir $Dir
  Log ("CF tested={0} ws={1} tried={2} verified={3} latency_ms={4}" -f $res.tested,$res.passed,$res.attempts,$res.ready,$res.ms)
  if($Manual -and $res.probe){Write-Host ("ChatGPT {0} / Work {1} / Executor {2} / Mux {3} / egress {4}" -f $res.probe.home,$res.probe.work,$res.probe.env,$res.probe.mux,$res.probe.exitOK)}
  return [bool]$res.ready
 }catch{Log 'CF verification interrupted; retained last known profile';return $false}
 finally{if($ok){$m.ReleaseMutex()};$m.Dispose()}
}
function Get-XaryNetworkStamp {
 # In memory only. No Wi-Fi control, SSID, connection names or persisted network identifiers.
 $tokens=@()
 foreach($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()){
  if($ni.OperationalStatus -ne 'Up' -or $ni.NetworkInterfaceType -eq 'Loopback'){continue}
  $prop=$ni.GetIPProperties()
  $gw=@($prop.GatewayAddresses|Where-Object {$_.Address.AddressFamily -eq 'InterNetwork'})
  if(!$gw.Count){continue}
  $v4=@($prop.UnicastAddresses|Where-Object {$_.Address.AddressFamily -eq 'InterNetwork'})
  $tokens+=($ni.Id+'-'+($gw.Address.IPAddressToString -join ',')+'-'+($v4.Address.IPAddressToString -join ','))
 }
 return (($tokens|Sort-Object) -join '|')
}

function Get-NodeConf([string]$cfgName){
  $p = Get-XaryNodePath $cfgName
  if(-not (Test-Path $p)){ return $null }
  try { $j = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
  $ob = $j.outbounds | Where-Object { $_.protocol -eq "vless" } | Select-Object -First 1
  if(-not $ob){ return $null }
  $v = $ob.settings.vnext[0]
  [pscustomobject]@{
    address = $v.address
    port    = [int]$v.port
    network = $ob.streamSettings.network
    sni     = $(if($ob.streamSettings.tlsSettings){ $ob.streamSettings.tlsSettings.serverName }
                 elseif($ob.streamSettings.realitySettings){ $ob.streamSettings.realitySettings.serverName } else { "" })
  }
}

function Test-TcpMs([string]$addr,[int]$port,[int]$try=3){
  $best = $null
  for($i=0;$i -lt $try;$i++){
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $c = New-Object Net.Sockets.TcpClient
    try {
      $iar = $c.BeginConnect($addr,$port,$null,$null)
      if($iar.AsyncWaitHandle.WaitOne(2000,$false) -and $c.Connected){
        $sw.Stop(); $ms = [int]$sw.ElapsedMilliseconds
        if($null -eq $best -or $ms -lt $best){ $best = $ms }
      }
    } catch {} finally { $c.Close() }
  }
  $best
}

function Test-Health([int]$ListenPort=$Port,[int]$Which=0){
  $url=@($ProbeUrl,$ProbeUrl2,'https://codex-cloud-environments.chatgpt.com/')[$Which]
  $result=& "$env:SystemRoot\System32\curl.exe" -q -s --ssl-revoke-best-effort --noproxy "localhost.invalid" -x "http://127.0.0.1:$ListenPort" --max-time $FailTT -o NUL -w "%{http_code} %{time_total}" $url 2>$null
  if($LASTEXITCODE -eq 0 -and "$result" -match '^(200|204|401|403|404|405|429) ([0-9.]+)$'){
    return [double]::Parse($Matches[2],[Globalization.CultureInfo]::InvariantCulture)
  }
  return $null
}

function Measure-Download([int]$ListenPort=$Port,[switch]$HomePage) {
  $url=if($HomePage){'https://chatgpt.com/'}else{'https://speed.cloudflare.com/__down?bytes=524288'}
  $v=& "$env:SystemRoot\System32\curl.exe" -q -s --noproxy localhost.invalid --proxy "http://127.0.0.1:$ListenPort" --max-time 14 --connect-timeout 7 --max-filesize 4194304 -o NUL -w '%{http_code} %{size_download} %{time_total}' $url 2>$null
  $rc=$LASTEXITCODE
  if("$v" -notmatch '^200 ([0-9]+) ([0-9.]+)$'){return $null}
  $n=[long]$Matches[1];$seconds=[double]::Parse($Matches[2],[Globalization.CultureInfo]::InvariantCulture)
  if($rc -eq 28 -and $n -gt 0 -and $seconds -ge 13){return 99.0}
  if($rc -ne 0 -or (!$HomePage -and $n -ne 524288) -or ($HomePage -and $n -lt 65536)){return $null}
  return $seconds
}
function Verify-Throughput([int]$ListenPort,[double]$Limit){
 $homeTime=Measure-Download $ListenPort -HomePage
 if($null -eq $homeTime -or $homeTime -ge 9){return $false}
 $down=Measure-Download $ListenPort
 $up=Measure-XaryUpload $ListenPort
 $dl=8.0;$ul=8.0
 if($Limit -gt 0){
   if($script:Direction -eq 'down'){$dl=$Limit}else{$ul=$Limit}
 }
 if($down -ge $dl -or $up -ge $ul -or ($Limit -gt 0 -and ($null -eq $down -or $null -eq $up))){return $false}
 $actual=& "$env:SystemRoot\System32\curl.exe" -q -s --noproxy localhost.invalid --proxy "http://127.0.0.1:$ListenPort" --max-time 9 'https://api.ipify.org' 2>$null
 return ($LASTEXITCODE -eq 0 -and $actual -and $actual -eq (Get-NodeConf 'client-tcp.json').address)
}
function Get-CfTrial($cur,[double]$Limit){
  $lib=Join-Path $Dir 'cf-edge.ps1'
  if((Get-FileHash -LiteralPath $lib).Hash -ne 'BCB91C506A0FFDC26C5E68380116961E24E86E6900E03E5F147933417470B1AC'){return $false}
  . $lib
  $template=Join-Path $Dir 'client-cf.json'
  $source=[IO.File]::ReadAllText($template)|ConvertFrom-Json
  $seed=[IO.File]::ReadAllText((Join-Path $Dir 'cf-seeds.json'))|ConvertFrom-Json
  $cache=$null
  $file=Join-Path $Dir 'cf-edge.json'
  if([IO.File]::Exists($file)){$cache=[IO.File]::ReadAllText($file)|ConvertFrom-Json}
  $fq=$source.outbounds[0].streamSettings.tlsSettings.serverName
  if(!$fq -or $fq -ne $seed.host -or $source.outbounds[0].settings.vnext[0].address -ne $fq){return $false}
  $items=@(Get-XaryCandidates $fq $cache $seed)
  $passed=@(Get-XaryHandshakes $items $fq '/ws'|Where-Object phase -eq 'pass'|Sort-Object ms)
  $skip=if($cur -eq 'cf'){(Get-NodeConf 'client-cf.json').address}else{''}
  $clock=[Diagnostics.Stopwatch]::StartNew()
  foreach($item in $passed){
    if($item.address -eq $skip){continue}
    if($clock.Elapsed.TotalSeconds -gt 100 -or (Get-Process -Name v2rayN -ErrorAction SilentlyContinue) -or (Get-Pin) -or (Get-CurrentCfg) -ne $cur){return $false}
    $candidate=New-XaryCfConfig $source $item.address
    if(!(Test-Profile $candidate $Limit)){continue}
    $script:CandidateCf=$candidate
    $script:CandidateMeta=[ordered]@{host=$fq;ip=$item.address;latency=[math]::Round($item.ms/1000.0,3);tested=$items.Count;ok=$passed.Count;ts=Get-RouteTime;proxyVerified=$true;template=(Get-FileHash -LiteralPath $template).Hash}
    return $true
  }
  return $false
}
function Publish-Edge {
 . (Join-Path $Dir 'cf-edge.ps1')
 $runtime=Join-Path $Dir 'cf-runtime\client-cf.json'
 $cache=Join-Path $Dir 'cf-edge.json'
 $script:PriorEdge=@()
 foreach($path in @($runtime,$cache)){
    if(![IO.File]::Exists($path)){throw 'Existing CF pair required'}
    $script:PriorEdge+=@([pscustomobject]@{path=$path;original=[IO.File]::ReadAllBytes($path);newHash=$null})
 }
 Save-XaryJson $runtime $script:CandidateCf
 $script:PriorEdge[0].newHash=(Get-FileHash -LiteralPath $runtime -ErrorAction Stop).Hash
 $script:CandidateMeta.config=$script:PriorEdge[0].newHash
 Save-XaryJson $cache $script:CandidateMeta
 $script:PriorEdge[1].newHash=(Get-FileHash -LiteralPath $cache -ErrorAction Stop).Hash
 if((Get-XaryNodePath 'client-cf.json') -ne $runtime){throw 'Cannot validate profile'}
}
function Restore-Edge {
 foreach($record in $script:PriorEdge){
    if($record.newHash -and (Get-FileHash -LiteralPath $record.path -ErrorAction Stop).Hash -ne $record.newHash){throw 'CF changed externally'}
 }
 foreach($record in $script:PriorEdge){
    if(!$record.newHash){continue}
    $tmp=$record.path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    [IO.File]::WriteAllBytes($tmp,$record.original)
    $base=$record.path+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
    $backup=$base
    for($i=1;[IO.File]::Exists($backup);$i++){$backup="$base-$i"}
    [IO.File]::Replace($tmp,$record.path,$backup)
 }
}
function Test-Alternate($node,[double]$Limit=0){
 $script:CandidateCf=$null
 $trialPath=Get-XaryNodePath $node.cfg
 $script:VerifiedTrialHash=(Get-FileHash -LiteralPath $trialPath -ErrorAction Stop).Hash
 if($node.id -eq 'cf'){return (Get-CfTrial (Get-CurrentCfg) $Limit)}
 $config=Get-Content -LiteralPath $trialPath -Encoding UTF8 -Raw -ErrorAction Stop|ConvertFrom-Json -ErrorAction Stop
 return (Test-Profile $config $Limit)
}

function Test-Profile($sourceConfig,[double]$Limit=0){
  $probe=$null
  try {
    $config=$sourceConfig|ConvertTo-Json -Depth 60 -Compress|ConvertFrom-Json
    if($config.inbounds.Count -ne 1 -or $config.inbounds[0].protocol -ne "http"){return $false}
    $sock=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    try { $sock.Start(); $temporaryPort=$sock.LocalEndpoint.Port } finally { $sock.Stop() }
    $config.inbounds[0].listen="127.0.0.1"
    $config.inbounds[0].port=$temporaryPort
    $config.log=[pscustomobject]@{loglevel="none";access="none";error="none"}
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$Exe
    $psi.WorkingDirectory=$Dir
    $psi.Arguments="run -c stdin:"
    $psi.UseShellExecute=$false
    $psi.RedirectStandardInput=$true
    $psi.RedirectStandardOutput=$true
    $psi.RedirectStandardError=$true
    $psi.CreateNoWindow=$true
    $probe=[Diagnostics.Process]::Start($psi)
    $outRead=$probe.StandardOutput.ReadToEndAsync();$errRead=$probe.StandardError.ReadToEndAsync()
    $raw=[Text.Encoding]::UTF8.GetBytes(($config | ConvertTo-Json -Depth 50 -Compress))
    $probe.StandardInput.BaseStream.Write($raw,0,$raw.Length)
    $probe.StandardInput.Close()
    Start-Sleep -Milliseconds 800
    if($probe.HasExited){ return $false }
    return (Test-XaryTrial $temporaryPort $probe $Limit)
  }catch{ Log ("备用探测异常");return $false }
  finally{
    if($probe){if(!$probe.HasExited){$probe.Kill();[void]$probe.WaitForExit(2000)};$probe.Dispose()}
  }
}



function Get-CurrentCfg(){
  $p = Get-CimInstance Win32_Process -Filter "Name='xray.exe'" |
       Where-Object { $_.ExecutablePath -eq $Exe -and $_.CommandLine -match 'client-(tcp443|tcp|cf)\.json' } | Select-Object -First 1
  if(-not $p){ return $null }
  if($p.CommandLine -match 'client-(tcp443|tcp|cf)\.json'){ return $Matches[1] }
  return $null
}

function Stop-Mine(){
  Get-CimInstance Win32_Process -Filter "Name='xray.exe'" |
    Where-Object { $_.ExecutablePath -eq $Exe -and $_.CommandLine -match 'client-(tcp443|tcp|cf)\.json' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 600
}

function Start-Node([string]$id){
  $node = $Nodes | Where-Object { $_.id -eq $id }
  if(-not $node){ return $false }
  if(Get-Process -Name v2rayN -ErrorAction SilentlyContinue){Log "v2rayN 正在运行，暂停启动";return $false}
  $cfg = Get-XaryNodePath $node.cfg
  if(-not (Test-Path $cfg)){ Log "缺少配置 $($node.cfg)"; return $false }
  $busy=Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
  if($busy -and !(Get-CurrentCfg)){Log "端口已被其他程序使用，跳过";return $false}
  Stop-Mine
  $child=Start-Process -PassThru -FilePath $Exe -ArgumentList "run","-c","`"$cfg`"" -WindowStyle Hidden `
    -RedirectStandardError (Join-Path $Dir "run.log")
  for($i=0;$i -lt 30;$i++){
    Start-Sleep -Milliseconds 400
    $c = New-Object Net.Sockets.TcpClient
    if(!$child -or $child.HasExited){$c.Dispose();return $false}
    try { $c.Connect("127.0.0.1",$Port); $c.Close(); Enable-SysProxy; return $true } catch {}
  }
  return $false
}

function Enable-SysProxy(){
  try {
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty $k -Name ProxyEnable -Value 1 -Type DWord
    Set-ItemProperty $k -Name ProxyServer -Value "127.0.0.1:$Port"
    $bypass=@(([string](Get-ItemProperty $k).ProxyOverride).Split(';')|Where-Object {$_})
    $server=(Get-NodeConf 'client-tcp.json').address
    foreach($item in @('localhost','127.*','10.*','172.16.*','192.168.*',$server,'*.racknerd.com','racknerd.com','*.cloudflare.com','<local>')){
      if($item -and $item -notin $bypass){$bypass+=$item}
    }
    Set-ItemProperty $k -Name ProxyOverride -Value ($bypass -join ';')
    if(-not ('WinInet.Helper' -as [type])){
      Add-Type -Namespace WinInet -Name Helper -MemberDefinition '[DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
    }
    [void][WinInet.Helper]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
    [void][WinInet.Helper]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
  } catch {}
}

function Read-State(){
  $d = [pscustomobject]@{ fail=0; lastSwitch=[double]0; lastTT=$null;lastCheck=[long]0;lastRoute='';lastGood='';nextUpload=[long]0;lastUpload=$null;lastDownload=$null;direction='';slow=0 }
  if(Test-Path $StateF){
    try {
      $raw = Get-Content $StateF -Raw -Encoding UTF8
      if($raw -and $raw.Trim()){
        $x = $raw | ConvertFrom-Json
        foreach($field in 'lastCheck','lastRoute','lastGood','nextUpload','lastUpload','slow','lastDownload','direction'){
          if($x.PSObject.Properties[$field]){$d.$field=$x.$field}
        }
        if($x.PSObject.Properties['fail']){ $d.fail = [int]$x.fail }
        if($x.PSObject.Properties['lastSwitch']){ $d.lastSwitch = [double]$x.lastSwitch }
        if($x.PSObject.Properties['lastTT']){ $d.lastTT = $x.lastTT }
      }
    } catch {}
  }
  $d
}
function Save-State($s){
  try {
    $t = "$StateF.tmp"
    $s | ConvertTo-Json | Set-Content -Path $t -Encoding UTF8 -Force
    Move-Item -Path $t -Destination $StateF -Force
  } catch {}
}

function Get-Pin(){
  if(Test-Path $NodeF){ try { return (Get-Content $NodeF -Raw -Encoding UTF8 | ConvertFrom-Json).id } catch {} }
  return ""
}

function Show-Status(){
  $cur = Get-CurrentCfg
  "当前节点 : " + $(if($cur){ ($Nodes|Where-Object{$_.id -eq $cur}).name } else { "未运行" })
  $pin = Get-Pin; if($pin){ "已锁定   : " + ($Nodes|Where-Object{$_.id -eq $pin}).name }
  "系统代理 : " + $(if((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings').ProxyEnable -eq 1){"开"}else{"关"})
  ""
  "{0,-16} {1,-22} {2,8} {3,8}" -f "节点","地址:端口","TCP","出口"
  foreach($n in $Nodes){
    $c = Get-NodeConf $n.cfg
    $ms = Test-TcpMs $c.address $c.port
    $eg = "—"
    if($cur -eq $n.id){
      $ip = & curl.exe -s --ssl-revoke-best-effort -m 8 -x "http://127.0.0.1:$Port" https://api.ipify.org 2>$null
      if($ip){ $eg = "$ip" }
    }
    "{0,-16} {1,-22} {2,8} {3,8}" -f $n.name, "$($c.address):$($c.port)", $(if($ms){"$ms ms"}else{"超时"}), $eg
  }
}

function Invoke-Choice($st,$cur,$n,$stamp,[double]$limit){
 $mutex=[Threading.Mutex]::new($false,'Local\XaryCfRefresh30c')
 $owned=$false
 try{
   try{$owned=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
   if(!$owned -or !(Test-PlanFresh $cur $stamp $n)){return}
   $script:PriorEdge=@()
   if($script:CandidateCf){
     try{Publish-Edge}catch{Restore-Edge;Log 'CF publish rejected';return}
   }
   if((Get-Pin) -or (Get-CurrentCfg) -ne $cur -or (Get-Process v2rayN -ErrorAction SilentlyContinue)){
     Restore-Edge;return
   }
   $healthy=$false
   try{
     if(Start-Node $n.id){
        $healthy=($null -ne (Test-PrimaryRoute) -and (Verify-Throughput $Port $limit))
     }
   }catch{Log '正式切换检查异常'}
   if($healthy){
      $st.lastGood=$n.id;$st.lastRoute=$n.id;$st.fail=0;$st.slow=0;$st.lastSwitch=Get-RouteTime;$st.nextUpload=$st.lastSwitch+1800
      Save-State $st;Log "切换完成 $($n.id)";return
   }
   if(!(Get-Pin) -and (Get-CurrentCfg) -in @($n.id,$null,'')){
     Restore-Edge
     Log "未通过正式验证，恢复 $cur"
     if(Start-Node $cur){$st.lastGood=$cur;$st.fail=0;$st.slow=0;Save-State $st}
   }
 }finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Request-Change($st,$cur,$now,$limit){
  if($now-$st.lastSwitch -lt 300){Save-State $st;return}
  $st.lastSwitch=$now;Save-State $st
  $stamp=Get-XaryStamp $cur
  foreach($n in ($Nodes|Where-Object {$_.id -ne $cur -or $_.id -eq 'cf'}|Sort-Object rank -Descending)){
    if((Get-Pin) -or (Get-XaryStamp $cur) -ne $stamp){return}
    if(!(Test-Alternate $n $limit)){Log "备用 $($n.id) 未通过，保留原进程";continue}
    if(!(Test-PlanFresh $cur $stamp $n)){return}
    if($limit -gt 0){
      if($script:Direction -eq 'down'){
        $again=Measure-Download
        $againHome=Measure-Download $Port -HomePage
        if($null -eq $againHome -or $againHome -lt 9){return}
      }else{$again=Measure-XaryUpload}
      if($null -eq $again -or $again -lt 8 -or $again*0.70 -lt $limit){return}
    }elseif($null -ne (Test-PrimaryRoute)){return}
    Invoke-Choice $st $cur $n $stamp $limit
    return
  }
}
function Check-Transfer($st,$cur,$now){
  if(!$st.slow -and $now -lt $st.nextUpload){Save-State $st;return}
  $upload=Measure-XaryUpload
  $download=Measure-Download
  $st.nextUpload=$now+1800
  $st.lastUpload=$upload;$st.lastDownload=$download
  $dirFlag=''
  if($null -ne $upload -and $upload -ge 8){$dirFlag='up';$delay=$upload}
  if($null -ne $download -and $download -ge 8){
    $hp=Measure-Download $Port -HomePage
    if($null -ne $hp -and $hp -ge 9){$dirFlag='down';$delay=$download}
  }
  if(!$dirFlag){
    $st.slow=0
    if($null -ne $upload -and $upload -lt 8 -and $null -ne $download -and $download -lt 8){$st.lastGood=$cur}
    Save-State $st;return
  }
  if($st.direction -ne $dirFlag){$st.slow=0}
  $st.direction=$dirFlag;$script:Direction=$dirFlag
  $st.slow++
  Log "传输复测 $cur $dirFlag 第 $($st.slow) 轮"
  if($st.slow -lt 2){Save-State $st;return}
  $st.slow=0
  Request-Change $st $cur $now ([math]::Min(6.0,$delay*0.70))
}

function Get-RouteTime {return [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
function Measure-XaryUpload([int]$ListenPort=$Port) {
  # A fixed synthetic request. No redirects, user files or credentials.
  $p=$null
  try{
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=Join-Path $env:SystemRoot 'System32\curl.exe'
    $psi.Arguments='-q -s --max-time 16 --connect-timeout 7 --noproxy localhost.invalid --proxy http://127.0.0.1:'+$ListenPort+' -H "Content-Type: application/octet-stream" -H "Expect:" --data-binary @- -o NUL -w "%{http_code} %{size_upload} %{time_total}" https://speed.cloudflare.com/__up'
    $psi.UseShellExecute=$false
    $psi.CreateNoWindow=$true
    $psi.RedirectStandardInput=$true
    $psi.RedirectStandardOutput=$true
    $p=[Diagnostics.Process]::Start($psi)
    $data=New-Object byte[] 285696
    $p.StandardInput.BaseStream.Write($data,0,$data.Length)
    $p.StandardInput.Close()
    if(!$p.WaitForExit(19000)){return $null}
    $result=$p.StandardOutput.ReadToEnd()
    if($p.ExitCode -ne 0 -or $result -notmatch '^200 285696 ([0-9.]+)$'){return $null}
    return [double]::Parse($Matches[1],[Globalization.CultureInfo]::InvariantCulture)
  }catch{return $null}
  finally{if($p){if(!$p.HasExited){$p.Kill()};$p.Dispose()}}
}
function Test-PrimaryRoute {
  $tt=Test-Health
  $work=Test-Health $Port 1
  if($null -eq $tt -or $null -eq $work){
    Start-Sleep -Seconds 2
    if($null -eq $tt){$tt=Test-Health}
    if($null -eq $work){$work=Test-Health $Port 2}
  }
  if($null -eq $tt -or $null -eq $work){return $null}
  return [Math]::Max([double]$tt,[double]$work)
}
function Test-XaryTrial([int]$TemporaryPort,$Child,[double]$Limit){
  for($round=1;$round -le 2;$round++){
    if($Child.HasExited -or $null -eq (Test-Health $TemporaryPort 0) -or $null -eq (Test-Health $TemporaryPort 1) -or $null -eq (Test-Health $TemporaryPort 2)){return $false}
    if(!(Verify-Throughput $TemporaryPort $Limit)){return $false}
    if($round -eq 1){Start-Sleep -Milliseconds 650}
  }
  return !$Child.HasExited
}
function Get-XaryStamp($cur){
  $route=$Nodes|Where-Object id -eq $cur
  if(!$route){throw 'Invalid route'}
  $path=Get-XaryNodePath $route.cfg
  $owner=@(Get-CimInstance Win32_Process -Filter "Name='xray.exe'"|Where-Object {$_.ExecutablePath -eq $Exe -and $_.CommandLine -match 'client-(tcp443|tcp|cf)\.json'})
  if($owner.Count -ne 1){throw 'Unexpected ownership'}
  $files=@($path,$NodeF,(Join-Path $Dir 'cf-edge.json'),(Join-Path $Dir 'cf-runtime\client-cf.json'),(Join-Path $Dir 'cf-edge.ps1'),(Join-Path $Dir 'cf-seeds.json'),(Join-Path $Dir 'auto-switch.ps1'),(Join-Path $Dir 'client-cf.json'),(Join-Path $Dir 'client-tcp.json'),(Join-Path $Dir 'client-tcp443.json'))
  $stamp=@($cur,$owner[0].ProcessId,(Get-XaryNetworkStamp))
  foreach($f in $files){
    if([IO.File]::Exists($f)){$stamp+=(Get-FileHash -LiteralPath $f -ErrorAction Stop).Hash}else{$stamp+='-'}
  }
  return ($stamp -join '|')
}
function Test-PlanFresh($cur,$stamp,$node){
  if((Get-Pin) -or (Get-CurrentCfg) -ne $cur -or (Get-XaryStamp $cur) -ne $stamp){return $false}
  if(Get-Process -Name v2rayN -ErrorAction SilentlyContinue){return $false}
  $path=Get-XaryNodePath $node.cfg
  return ((Get-FileHash -LiteralPath $path -ErrorAction Stop).Hash -eq $script:VerifiedTrialHash)
}
function Get-XaryStartRoute($st){
  $pin=Get-Pin
  if($pin){return $pin}
  if($st.lastGood -in 'cf','tcp','tcp443'){return $st.lastGood}
  return 'cf'
}
function Tick(){
  $st=Read-State
  $cur=Get-CurrentCfg
  $now=Get-RouteTime
  $pin=Get-Pin
  $gap=$now-$st.lastCheck
  $net=Get-XaryNetworkStamp
  $netChanged=$script:CheckedNetwork -and $net -ne $script:CheckedNetwork
  if(!$script:CheckedNetwork -or !$net){$st.fail=0;$st.slow=0;$st.nextUpload=0}
  $script:CheckedNetwork=$net
  if(!$st.lastCheck -or $gap -lt 0 -or $gap -gt ($Interval+45) -or $netChanged -or $st.lastRoute -ne $cur){
    $st.fail=0;$st.slow=0
  }
  if($netChanged -or $gap -gt ($Interval+45) -or $st.lastRoute -ne $cur){$st.nextUpload=0}
  $st.lastCheck=$now
  $st.lastRoute=$cur
  if(!$net){$st.slow=0;$st.fail=0;Save-State $st;return}
  if(!$cur){
    $id=Get-XaryStartRoute $st
    Log "代理未运行，优先恢复 $id"
    if(!(Start-Node $id) -and !$pin -and !(Get-Pin) -and !(Get-CurrentCfg)){
      $fallback=if($id -eq 'cf'){'tcp'}else{'cf'}
      $null=Start-Node $fallback
    }
    $st.fail=0;$st.slow=0;Save-State $st;return
  }
  if($pin){$st.fail=0;$st.slow=0;Save-State $st;return}
  $tt=Test-PrimaryRoute
  $st.lastTT=$tt
  if($null -ne $tt){
    $st.fail=0
    Check-Transfer $st $cur $now
    return
  }
  $st.slow=0;$st.fail++;Log ("健康复核未通过 第 "+$st.fail+" 轮")
  if($st.fail -lt 2){Save-State $st;return}
  Request-Change $st $cur $now 0
}

function Start-SkydiveRelay {
  # Enable the voice and PKI relay only for the managed hosts group.
  $relay=Join-Path $Dir 'skydive-relay.json'
  if(!(Test-Path -LiteralPath $relay) -or (Get-FileHash -LiteralPath $relay).Hash -ne '0fde3adb1a1b3ae95876f929ebd59c528e3684bf6435db214cfd79eac7649b5d'){return}
  $hf=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  if(!([IO.File]::ReadAllText($hf).Contains('# Xary Skydive 20261219 begin'))){return}
  $running=Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object {
    $_.ExecutablePath -eq $Exe -and $_.CommandLine -like "*$relay*"
  }
  if($running){return}
  $worker=Start-Process -FilePath $Exe -WorkingDirectory $Dir -WindowStyle Hidden -ArgumentList ('run -c "{0}"' -f $relay) -PassThru
  Start-Sleep -Milliseconds 550
  if(!$worker -or $worker.HasExited){Log 'Skydive relay start failed'}else{Log 'Skydive relay started'}
}


function Start-CodexRelays {
  $lines=[IO.File]::ReadAllText("$env:windir\System32\drivers\etc\hosts")
  $paths=@(
    @{ ip="127.79.17.5"; dest="codex-cloud-backend.chatgpt.com"; config=(Join-Path $env:LOCALAPPDATA "CodexDurableRelay\durable-relay.json"); hash="6F32CC7BF08F0A9D02F20D1AEDF95C778E884E8D107FCFE251BFA96CA39E8358" },
    @{ ip="127.79.17.6"; dest="codex-cloud-environments.chatgpt.com"; config=(Join-Path $Dir "codex-executor-relay.json"); hash="E4934F58EBA0C7A174835463DC9FEAF09EA9A44F8257DC9DA4A953DE30DFF9F3" }
  )
  $listeners=[Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
  foreach($entry in $paths){
    $pattern='(?im)^[ \t]*'+[regex]::Escape($entry.ip)+'[ \t]+'+[regex]::Escape($entry.dest)+'(?:[ \t#]|\r?$)'
    if($lines -notmatch $pattern){continue}
    if($listeners|Where-Object {$_.Address.ToString() -eq $entry.ip -and $_.Port -eq 443}){continue}
    $file=$entry.config
    if(!(Test-Path -LiteralPath $file) -or (Get-FileHash -LiteralPath $file).Hash -ne $entry.hash){continue}
    $worker=Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $file) -WindowStyle Hidden -ArgumentList ('run -c "{0}"' -f $file) -PassThru
    Start-Sleep -Milliseconds 550
    if($worker -and !$worker.HasExited){Log ("Codex relay restored "+$entry.ip)}else{Log ("Codex relay not started "+$entry.ip)}
  }
}


# ── 入口
if($UploadCheck){
  $u=Measure-XaryUpload;$dw=Measure-Download
  Write-Output ('up279KiB='+$u+' down512KiB='+$dw)
  return
}
if($RefreshEdge){
  if(!(Invoke-XaryEdgeCheck -Manual)){Write-Warning '没有通过完整验证的新入口，保留原配置';exit 2}
  return
}
if($Status){ Show-Status; return }
if($Unpin){ if(Test-Path $NodeF){ Remove-Item $NodeF -Force }; Log "已解除锁定"; return }
if($Pin){
  @{ id=$Pin; at=(Get-Date -Format "s") } | ConvertTo-Json | Set-Content $NodeF -Encoding UTF8
  Log ("已锁定 {0}" -f ($Nodes|Where-Object{$_.id -eq $Pin}).name)
  return
}
if($Force -eq 'cf' -and !(Invoke-XaryEdgeCheck -Manual)){Write-Warning 'CF 未通过验证，保留现有节点。';return}
if($Force){
  Log ("强制切换 → {0}" -f ($Nodes|Where-Object{$_.id -eq $Force}).name)
  if(Start-Node $Force){ Start-Sleep -Seconds 1; $t=Test-Health
    Log ("结果: " + $(if($null -ne $t){"可用 {0:N2}s" -f $t}else{"探测失败"})) }
  return
}
if($Watch){
  $created = $false
  $mutex = New-Object System.Threading.Mutex($false, 'Local\XaryAutoSwitchWatch', [ref]$created)
  if(-not $created){ Log "已有守护实例在运行，本实例退出"; return }
  Log ("GPT 守护启动，间隔 {0}s，健康阈值 {1}s" -f $Interval,$FailTT)
  $script:CheckedNetwork=$null
  while($true){ if(Get-Process -Name v2rayN -ErrorAction SilentlyContinue){Start-Sleep -Seconds $Interval;continue}; try { Start-CodexRelays } catch { Log "Codex relay check failed" }; try { Start-SkydiveRelay } catch { Log "Skydive relay check failed" }; try { Tick } catch { Log ("异常: " + $_.Exception.Message) };
    [GC]::KeepAlive($mutex)
    Start-Sleep -Seconds $Interval }
}
if($Once){ Tick; return }
Show-Status



