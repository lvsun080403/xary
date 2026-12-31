param([ValidateSet('Install','Check','Undo','Status','Refresh','Upload')][string]$Mode='Install')
$ErrorActionPreference='Stop'
$src=$PSScriptRoot
if((Split-Path -Leaf $src) -eq '配置'){$src=Join-Path (Split-Path -Parent $src) 'win'}
$d=Join-Path $env:APPDATA 'dsh-proxy'
$dur=Join-Path $env:LOCALAPPDATA 'CodexDurableRelay'
$startDir=[Environment]::GetFolderPath('Startup')
$startup=Join-Path $startDir 'Xary守护.lnk'
$main=Join-Path $d 'auto-switch.ps1'
$exe=Join-Path $d 'xray.exe'
$ps=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$stateFile=Join-Path $d 'xary-unified-31b.json'
$reg='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$helper=Join-Path $src 'xary-hosts.ps1'
$package=Join-Path $src 'deploy.json'
$names='cf-edge.ps1','cf-seeds.json','xray.exe','geoip.dat','geosite.dat','client-tcp.json','client-tcp443.json','client-cf.json','skydive-relay.json','durable-relay.json','codex-executor-relay.json','auto-switch.ps1'
$routes=@('client-tcp.json','client-tcp443.json','client-cf.json')
$relays=@('skydive-relay.json','durable-relay.json','codex-executor-relay.json')
$trustedWatch=@('ff451f48d4165483220851e4ac20be83949aa940a970b609a5207ec1e759cf51','97fbf94d9f7ab798926f3672d6de1e7e7fb12aa05df20edb84c747ec89cf4582','19e746072d4228da4ae5ac42f045cad283f2af65e734f730d9889831ae6576c3','77754B0EEDB518CAC06FED10B3DF12CEEEC061FA4235E742D227EDF4A03D9859','E7C8FB15C558BEFD02A5F2C120B116AC1B1062AAF6D4778F7ECE2168F9D6BECE','0823FDAAFE009B152CACC4A73CAF9E42E03A0E434194351A5CF6EF5BFA3B0556')
function Get-Digest($file){(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
function Read-ObjectFile($file){[IO.File]::ReadAllText($file)|ConvertFrom-Json}
function Get-Source($name){
 if($name -eq 'xray.exe'){return (Join-Path $src 'v2rayN\bin\xray\xray.exe')}
 return (Join-Path $src $name)
}
function Get-Target($name){
 if($name -notin $names){throw 'Unknown component'}
 if($name -eq 'durable-relay.json'){return (Join-Path $dur $name)}
 return (Join-Path $d $name)
}
function Test-Payload {
 if((Get-Digest $package) -ne '24aea33cc67efc8eef6720cc541d7268b304ae1d01a5e0bbd46b29e2e5ad6e29'){throw '安装清单已更改，请重新解压完整包。'}
 $script:catalog=Read-ObjectFile $package
 if(!$catalog.installable){throw '去敏版仅用于审阅。请使用自用完整版安装。'}
 foreach($name in ($names+@('xary-hosts.ps1','cf-edge.json','cf-runtime/client-cf.json'))){
   if((Get-Digest (Get-Source $name)) -ne $catalog.hashes.$name){throw "文件校验失败 $name"}
 }
 foreach($name in $routes){
  $node=Read-ObjectFile (Get-Source $name)
  if($node.inbounds.Count -ne 1 -or $node.inbounds[0].listen -ne '127.0.0.1' -or $node.inbounds[0].port -ne 10809 -or $node.inbounds[0].protocol -ne 'http'){throw "代理监听配置异常 $name"}
 }
}
function Test-Engine {
 $x=Get-Source 'xray.exe'
 $old=$env:XRAY_LOCATION_ASSET
 try{
  $env:XRAY_LOCATION_ASSET=$src
  foreach($name in ($routes+$relays+@('cf-runtime/client-cf.json'))){
   $null=& $x run -test -c (Get-Source $name) 2>&1
   if($LASTEXITCODE -ne 0){throw "Xray 配置检查失败 $name"}
  }
 }finally{$env:XRAY_LOCATION_ASSET=$old}
 Write-Host 'Xray 七组配置校验通过。'
}
function Get-Unit($name){
 if($name -eq 'watch'){
  return Get-CimInstance Win32_Process -Filter "Name='powershell.exe'"|Where-Object {
    $_.CommandLine -and $_.CommandLine.TrimEnd().EndsWith(('"{0}" -Watch' -f $main),[StringComparison]::OrdinalIgnoreCase)
  }
 }
 $path=Get-Target $name
 $pattern=[regex]::Escape($path)
 if($name -eq 'client-cf.json'){$pattern='(?:'+$pattern+'|'+[regex]::Escape((Join-Path $d 'cf-runtime\client-cf.json'))+')'}
 Get-CimInstance Win32_Process -Filter "Name='xray.exe'"|Where-Object {
   $_.ExecutablePath -eq $exe -and $_.CommandLine -and $_.CommandLine.TrimEnd() -match ('(?i)\s-c(?:onfig)?\s+"?'+$pattern+'"?$')
 }
}
function Get-Units {
 $units=@()
 foreach($name in ($routes+$relays+@('watch'))){
   $p=@(Get-Unit $name)
   if($p.Count -gt 1){throw "已存在重复进程 $name"}
   if($p.Count){$units+=$name}
 }
 if(@($units|Where-Object {$_ -in $routes}).Count -gt 1){throw '发现多个主节点'}
 return $units
}
function Resolve-BootConfig($name){
 $normal=Get-Target $name
 if($name -ne 'client-cf.json'){return $normal}
 $cache=Join-Path $d 'cf-edge.json'
 $profilePath=Join-Path $d 'cf-runtime\client-cf.json'
 if([IO.File]::Exists($cache) -and [IO.File]::Exists($profilePath)){
  try{
   $selected=Read-ObjectFile $cache
   if($selected.proxyVerified -and (Get-Digest $normal) -eq $selected.template -and (Get-Digest $profilePath) -eq $selected.config){return $profilePath}
  }catch{}
 }
 return $normal
}
function Start-Unit($name){
 if(@(Get-Unit $name).Count){return}
 if($name -eq 'watch'){
   $p=Start-Process -FilePath $ps -WorkingDirectory $d -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Watch' -f $main)
 }else{
   $p=Start-Process -FilePath $exe -WorkingDirectory $d -WindowStyle Hidden -PassThru -ArgumentList ('run -c "{0}"' -f (Resolve-BootConfig $name))
 }
 Start-Sleep -Milliseconds 800
 if($p.HasExited){throw "启动失败或端口冲突 $name"}
}
function Stop-Unit($name){
 foreach($p in @(Get-Unit $name)){
   $proc=Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
   if($proc -and $proc.ProcessName -in 'powershell','xray' -and $proc.Id -ne $PID){
    if(!@(Get-Unit $name|Where-Object ProcessId -eq $proc.Id).Count){throw '进程已变化'}
    Stop-Process -InputObject $proc -Force
    if(!$proc.WaitForExit(5000)){throw "进程未退出 $name"}
   }
 }
}
function Test-Ports([switch]$Ready){
 $ports=@(Get-NetTCPConnection -State Listen -ErrorAction Stop|Where-Object LocalPort -in 80,443,10809)
 $primary=@($routes|ForEach-Object {Get-Unit $_})
 foreach($id in 0..6){
  $ip=if(!$id){'127.0.0.1'}else{"127.79.17.$id"}
  $needed=if(!$id){10809}elseif($id -in 3,4){443,80}else{443}
  $owners=if(!$id){$primary}elseif($id -lt 5){Get-Unit $relays[0]}elseif($id -eq 5){Get-Unit $relays[1]}else{Get-Unit $relays[2]}
  foreach($port in $needed){
   $bound=@($ports|Where-Object {$_.LocalPort -eq $port -and $_.LocalAddress -eq $ip})
   if(!$bound.Count -and !$Ready){
     if(@($ports|Where-Object {$_.LocalPort -eq $port -and $_.LocalAddress -eq '0.0.0.0'}).Count){throw "通配监听冲突 $port"}
     continue
   }
   if($bound.Count -ne 1 -or $bound[0].OwningProcess -notin @($owners.ProcessId)){throw "监听缺失或被其他程序占用 $ip / $port"}
  }
 }
}
function Get-ProxyState {
 $v=Get-ItemProperty -LiteralPath $reg
 [pscustomobject]@{ProxyEnable=$v.ProxyEnable;ProxyServer=$v.ProxyServer;ProxyOverride=$v.ProxyOverride}
}
function Set-ProxyState($values){
 foreach($key in 'ProxyServer','ProxyOverride','ProxyEnable'){
   if($null -eq $values.$key){
     if($null -ne (Get-ProxyState).$key){Remove-ItemProperty -LiteralPath $reg -Name $key}
   }else{
     $kind=if($key -eq 'ProxyEnable'){'DWord'}else{'String'}
     Set-ItemProperty -LiteralPath $reg -Name $key -Value $values.$key -Type $kind
   }
 }
 if(!('Xary.WinInet' -as [type])){
   Add-Type -Namespace Xary -Name WinInet -MemberDefinition '[DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
 }
 foreach($o in 39,37){[void][Xary.WinInet]::InternetSetOption([IntPtr]::Zero,$o,[IntPtr]::Zero,0)}
}
function Get-DesiredProxy($existing){
 $cfg=Read-ObjectFile (Get-Source $routes[0])
 $node=($cfg.outbounds|Where-Object protocol -eq vless|Select-Object -First 1).settings.vnext[0].address
 if(!$node){throw '未找到节点地址'}
 $list=@(([string]$existing.ProxyOverride).Split(';')|Where-Object {$_})
 foreach($entry in @('localhost','127.*','10.*','172.16.*','192.168.*',$node,'*.racknerd.com','racknerd.com','*.cloudflare.com','<local>')){
   if($entry -notin $list){$list+=$entry}
 }
 [pscustomobject]@{ProxyServer='127.0.0.1:10809';ProxyEnable=1;ProxyOverride=($list -join ';')}
}
function Test-Startup {
 if(![IO.File]::Exists($startup)){return $false}
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut($startup)
 if($link.TargetPath -ne $ps -or !$link.Arguments.TrimEnd().EndsWith(('"{0}" -Watch' -f $main),[StringComparison]::OrdinalIgnoreCase)){throw '已有同名的其他登录启动项'}
 return $true
}
function Add-Startup {
 if(Test-Startup){return}
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut($startup)
 $link.TargetPath=$ps
 $link.Arguments='-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Watch' -f $main
 $link.WorkingDirectory=$d
 $link.WindowStyle=7
 $link.Save()
 if(!(Test-Startup)){throw '无法保存 Xary 守护登录启动项'}
}
function Invoke-Mappings($verb,$bits){
 if($bits -eq '0000'){return}
 $digest=Get-Digest $hostsFile
 $prior=Read-Mappings
 $planned=Edit-Mappings $prior $verb $bits
 if($planned -ceq $prior){return}
 if((Get-Digest $helper) -ne $catalog.hashes.'xary-hosts.ps1'){throw 'hosts 校验失败'}
 Write-Host '请确认 Windows 管理员提示，仅用于备份及修改 hosts。'
 $pr=Start-Process -FilePath $ps -Verb RunAs -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action {1} -Mask {2} -Expected {3}' -f $helper,$verb,$bits,$digest) -PassThru -Wait
 if($pr.ExitCode -ne 0 -or ![string]::Equals((Read-Mappings),$planned,[StringComparison]::Ordinal)){throw 'hosts 更新未完成，请查看管理员权限及安全软件设置。'}
}
function Get-BackupName($file){
 $base=$file+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
 $out=$base
 for($n=1;[IO.File]::Exists($out);$n++){$out="$base-$n"}
 return $out
}
function Test-Environment {
 if(![Environment]::Is64BitOperatingSystem -or ![Environment]::Is64BitProcess){throw '请在 64 位 Windows 系统运行。'}
 if(Get-Process -Name v2rayN -ErrorAction SilentlyContinue){throw '请先退出 v2rayN，再重试。'}
 foreach($path in (@($d,$dur,$stateFile,$startup)+@($names|ForEach-Object {Get-Target $_}))){
   if((Test-Path -LiteralPath $path) -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)){throw '检测到重定向文件，停止安装。'}
 }
 if([IO.File]::Exists((Join-Path $d 'auto-pin.json'))){
   $pin=(Read-ObjectFile (Join-Path $d 'auto-pin.json')).id
   if($pin -notin 'tcp','tcp443','cf'){throw '现有节点锁定文件异常。'}
 }
}
function Install-InitialEdge {
 $cache=Join-Path $d 'cf-edge.json'
 $cfg=Join-Path $d 'cf-runtime\client-cf.json'
 if([IO.File]::Exists($cache) -or [IO.File]::Exists($cfg)){return}
 $snapshot=Read-ObjectFile (Get-Source 'cf-edge.json')
 $age=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-$snapshot.ts
 if(!$snapshot.proxyVerified -or $age -lt 0){return}
 # A boot seed is never treated as a fresh benchmark. The watcher checks the live route after launch.
 $folder=Join-Path $d 'cf-runtime'
 [void][IO.Directory]::CreateDirectory($folder)
 if([IO.File]::GetAttributes($folder) -band [IO.FileAttributes]::ReparsePoint){throw 'Unexpected directory'}
 [IO.File]::Copy((Get-Source 'cf-runtime/client-cf.json'),$cfg,$false)
 [IO.File]::Copy((Get-Source 'cf-edge.json'),$cache,$false)
}
function New-Plan {
 $add=@()
 $prior=$null
 foreach($n in $names){
  $file=Get-Target $n
  if(![IO.File]::Exists($file)){$add+=$n;continue}
  $hash=Get-Digest $file
  if($hash -eq $catalog.hashes.$n){continue}
  if($n -eq 'auto-switch.ps1' -and $hash -in $trustedWatch){$prior=$hash;continue}
  throw "发现自定义或未知的 $n，已停止，未覆盖。"
 }
 $bits=Get-EntryMask (Read-Mappings)
 $before=@(Get-Units)
 $login=Test-Startup
 $proxy=Get-ProxyState
 Test-Ports
 [pscustomobject]@{version='2026-12-31-b';hadRouteState=[IO.File]::Exists((Join-Path $d 'auto-route-31b.json'));hadCache=[IO.File]::Exists((Join-Path $d 'cf-edge.json'));hadProfile=[IO.File]::Exists((Join-Path $d 'cf-runtime\client-cf.json'));bits=$bits;created=$add;previous=$prior;backup=$null;originalUnits=$before;hadStartup=$login;proxy=$proxy;desired=(Get-DesiredProxy $proxy)}
}
function Read-Plan {
 $plan=Read-ObjectFile $stateFile
 if($plan.version -ne '2026-12-31-b' -or $plan.bits -notmatch '^[01]{4}$'){throw '未知还原记录'}
 foreach($item in $plan.created){if($item -notin $names){throw '还原清单异常'}}
 foreach($item in $plan.originalUnits){if($item -notin ($routes+$relays+@('watch'))){throw '还原服务清单异常'}}
 if($plan.previous){
  if($plan.previous -notin $trustedWatch -or $plan.backup -notmatch '^\.bak-\d{4}-\d{2}-\d{2}(-\d+)?$' -or (Get-Digest ($main+$plan.backup)) -ne $plan.previous){throw '旧守护备份无效'}
 }
 return $plan
}
function Save-Plan($plan){
 [void][IO.Directory]::CreateDirectory($d)
 if($plan.previous){
  $backup=Get-BackupName $main
  [IO.File]::Copy($main,$backup,$false)
  if((Get-Digest $backup) -ne $plan.previous){throw '旧版守护已变化'}
  $plan.backup=$backup.Substring($main.Length)
 }
 $json=ConvertTo-Json -InputObject $plan -Depth 8
 $temp=$stateFile+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
 [IO.File]::WriteAllText($temp,$json)
 [IO.File]::Move($temp,$stateFile)
}
function Restore-Plan($plan){
 foreach($n in $plan.created){
  $f=Get-Target $n
  if([IO.File]::Exists($f) -and (Get-Digest $f) -ne $catalog.hashes.$n){throw "文件已手动修改，保留原状 $n"}
 }
 if($plan.previous -and (Get-Digest $main) -notin @($plan.previous,$catalog.hashes.'auto-switch.ps1')){throw '守护有新的更改，已保留'}
 if(!$plan.hadStartup){$hasLink=Test-Startup}
 Invoke-Mappings Undo $plan.bits
 $replace=$plan.previous -and (Get-Digest $main) -ne $plan.previous
 if($replace -or 'watch' -notin $plan.originalUnits){Stop-Unit 'watch'}
 if(!$plan.hadStartup -and $hasLink){
  $arch=Get-BackupName (Join-Path $d 'old-startup.lnk')
  [IO.File]::Move($startup,$arch)
 }
 $cur=Get-ProxyState
 if($cur.ProxyServer -eq $plan.desired.ProxyServer -and $cur.ProxyEnable -eq $plan.desired.ProxyEnable -and $cur.ProxyOverride -eq $plan.desired.ProxyOverride){
   Set-ProxyState $plan.proxy
 }elseif($cur.ProxyServer -ne $plan.proxy.ProxyServer -or $cur.ProxyOverride -ne $plan.proxy.ProxyOverride -or $cur.ProxyEnable -ne $plan.proxy.ProxyEnable){
   Write-Warning '系统代理已被另外修改，已保留，请核对。'
 }
 foreach($n in ($relays+$routes)){if($n -notin $plan.originalUnits){Stop-Unit $n}}
 if($replace){
   [IO.File]::Copy($main,(Get-BackupName $main),$false)
   [IO.File]::Copy(($main+$plan.backup),$main,$true)
 }
 foreach($n in $plan.created){
  $file=Get-Target $n
  if([IO.File]::Exists($file)){[IO.File]::Move($file,(Get-BackupName $file))}
 }
 foreach($n in @('cf-edge.json','cf-runtime\client-cf.json')){
  if(($n -eq 'cf-edge.json' -and $plan.hadCache) -or ($n -ne 'cf-edge.json' -and $plan.hadProfile)){continue}
  $current=Join-Path $d $n
  if([IO.File]::Exists($current) -and !([IO.File]::GetAttributes((Split-Path $current)) -band [IO.FileAttributes]::ReparsePoint)){[IO.File]::Move($current,(Get-BackupName $current))}
 }
 $routeState=Join-Path $d 'auto-route-31b.json'
 if(!$plan.hadRouteState -and [IO.File]::Exists($routeState)){[IO.File]::Move($routeState,(Get-BackupName $routeState))}
 foreach($n in $plan.originalUnits){Start-Unit $n}
 [IO.File]::Move($stateFile,(Get-BackupName $stateFile))
 Write-Host '还原完成。原有映射、登录项和文件保留。新增文件已转为本地备份。' -ForegroundColor Green
}
function Install-Plan($plan,[bool]$repeat){
 if($repeat){
   $delta=New-Plan
   if($delta.bits -ne '0000' -and $delta.bits -ne $plan.bits){throw '映射与原部署记录不一致。请先核对或还原。'}
   if($delta.previous -and $delta.previous -ne $plan.previous){throw '守护版本与还原记录不符。'}
   $bits=$delta.bits
   $desired=Get-DesiredProxy (Get-ProxyState)
 }else{
   Save-Plan $plan
   $bits=$plan.bits
   $desired=$plan.desired
 }
 try{
  [void][IO.Directory]::CreateDirectory($dur)
  foreach($name in $names){
   $dst=Get-Target $name
   if(![IO.File]::Exists($dst)){
    [IO.File]::Copy((Get-Source $name),$dst,$false)
   }elseif((Get-Digest $dst) -ne $catalog.hashes.$name){
    if($name -ne 'auto-switch.ps1' -or !$plan.previous -or (Get-Digest $dst) -ne $plan.previous){throw "文件在安装过程中被修改 $name"}
    if($repeat){[IO.File]::Copy($dst,(Get-BackupName $dst),$false)}
    Stop-Unit 'watch'
    [IO.File]::Copy((Get-Source $name),$dst,$true)
   }
   if((Get-Digest $dst) -ne $catalog.hashes.$name){throw "复制校验失败 $name"}
  }
  Install-InitialEdge
  $active=@(Get-Units)
  if(!@($active|Where-Object {$_ -in $routes}).Count){
    $route='client-cf.json'
    $pinFile=Join-Path $d 'auto-pin.json'
    if([IO.File]::Exists($pinFile)){$route='client-'+(Read-ObjectFile $pinFile).id+'.json'}
    Start-Unit $route
  }
  foreach($name in $relays){Start-Unit $name}
  Test-Ports -Ready
  Invoke-Mappings Apply $bits
  if((Get-EntryMask (Read-Mappings)) -ne '0000'){throw 'hosts 有缺失'}
  Add-Startup
  $currentProxy=Get-ProxyState
  if($currentProxy.ProxyEnable -ne 1 -or $currentProxy.ProxyOverride -ne $desired.ProxyOverride -or $currentProxy.ProxyServer -ne $desired.ProxyServer){Set-ProxyState $desired}
  $v=Get-ProxyState
  if($v.ProxyServer -ne $desired.ProxyServer -or $v.ProxyEnable -ne 1 -or $v.ProxyOverride -ne $desired.ProxyOverride){throw '系统代理未生效'}
  Start-Unit 'watch'
  if(@(Get-Unit 'watch').Count -ne 1){throw '未能确认单实例守护'}
  Test-Ports -Ready
  Write-Host 'Xary 本机部署成功。保留 GPT 原来的启动方式。' -ForegroundColor Green
 }catch{
  $reason=$_.Exception.Message
  if(!$repeat){
    Write-Warning '首次部署未完成，正在自动还原。'
    try{Restore-Plan $plan}catch{throw "部署未完成，请运行一键还原。$reason / $($_.Exception.Message)"}
  }
  throw $reason
 }
}
function Show-Health {
 Test-Ports -Ready
 if((Get-EntryMask (Read-Mappings)) -ne '0000'){throw 'hosts 映射缺失'}
 if(@(Get-Unit 'watch').Count -ne 1){throw '请检查 Xary 守护'}
 if(!(Test-Startup)){throw '未发现登录启动项'}
 $v=Get-ProxyState
 $want=Get-DesiredProxy $v
 if($v.ProxyEnable -ne 1 -or $v.ProxyServer -ne $want.ProxyServer -or $v.ProxyOverride -ne $want.ProxyOverride){throw '系统代理或绕过项异常'}
 Write-Host '本地检查通过。9 个监听，6 个域名，1 个守护。'
 & $ps -NoProfile -ExecutionPolicy Bypass -File $main -Status
 $curl="$env:SystemRoot\System32\curl.exe"
 $flags=@('-q','-s','--max-time','10','--noproxy','localhost.invalid','-x','http://127.0.0.1:10809')
 $code=& $curl @flags -o NUL -w '%{http_code}' 'https://chatgpt.com/'
 $ip=& $curl @flags 'https://api.ipify.org'
 $trace=& $curl @flags 'https://www.cloudflare.com/cdn-cgi/trace'
 $cfg=Read-ObjectFile (Get-Source $routes[0])
 $target=($cfg.outbounds|Where-Object protocol -eq vless|Select-Object -First 1).settings.vnext[0].address
 Write-Host "ChatGPT HTTP $code  /  出口匹配 $($ip -eq $target)"
 $trace|Where-Object {$_ -match '^(colo|loc)=[A-Z]{2,3}$'}
 if($code -ne '200' -or $ip -ne $target -or $trace -notcontains 'colo=LAX' -or $trace -notcontains 'loc=US'){Write-Warning '外网检查未全部达标，请核查网络与节点。'}
 Write-Host '语音实际接通及跨端正文显示需在应用内确认。'
}
function Invoke-Setup {
 if($Mode -eq 'Status'){Show-Health;return}
 if($Mode -eq 'Upload'){
  $measured=& $ps -NoProfile -ExecutionPolicy Bypass -File (Get-Source 'auto-switch.ps1') -UploadCheck
  if($LASTEXITCODE -ne 0 -or "$measured" -notmatch '^up279KiB=([0-9.]+) down512KiB=([0-9.]+)$'){throw '上传或下载没有得到有效结果，未切换线路。'}
  if($Matches[2] -eq '99'){throw '下载超时且数据不完整，未切换线路。'}
  Write-Host ("合成上传 279 KiB 用时 {0} 秒，下载 512 KiB 用时 {1} 秒。未切换线路。" -f $Matches[1],$Matches[2])
  return
 }
 if($Mode -eq 'Refresh'){
  if(![IO.File]::Exists($main) -or (Get-Digest $main) -ne $catalog.hashes.'auto-switch.ps1'){throw '请先部署同版守护'}
  & $ps -NoProfile -ExecutionPolicy Bypass -File $main -RefreshEdge
  if($LASTEXITCODE -ne 0){throw '本次没有更换入口，原配置保留。'}
  return
 }
 if($Mode -eq 'Undo'){
   if(![IO.File]::Exists($stateFile)){Write-Host '没有本版安装记录，原有环境未更改。';return}
   Restore-Plan (Read-Plan)
   return
 }
 Test-Environment
 Test-Engine
 $repeat=[IO.File]::Exists($stateFile)
 $plan=New-Plan
 Write-Host "待补文件 $(@($plan.created).Count)  hosts 新增组 $($plan.bits)  已有登录项 $($plan.hadStartup)"
 if($repeat){$priorPlan=Read-Plan}
 if($plan.previous){Write-Host '已识别旧守护。部署时会备份再更新。'}
 if($repeat){$plan=$priorPlan}
 if($Mode -eq 'Check'){Write-Host '预检查完成，没有更改系统。';return}
 Install-Plan $plan $repeat
 Show-Health
}
# ENTRY
try{
 Test-Payload
 . $helper
 $fresh=$false
 $lock=New-Object Threading.Mutex($false,'Local\XaryUnifiedSetup',[ref]$fresh)
 if(!$fresh){throw '另一个安装程序正在运行。'}
 Invoke-Setup
}catch{
 Write-Host $_.Exception.Message -ForegroundColor Red
 exit 1
}finally{if($lock){$lock.Dispose()}}

