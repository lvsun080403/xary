# Xary - CF WebSocket readiness for the configured node only. Windows PowerShell 5.1
function Test-XaryPublicV4([string]$address){
 $ip=$null
 if(![ipaddress]::TryParse($address,[ref]$ip) -or $ip.AddressFamily -ne 'InterNetwork' -or $ip.ToString() -ne $address){return $false}
 return $address -notmatch '^(?:0|10|127|22[4-9]|23\d|24\d|25[0-5])\.|^(?:169\.254|192\.168|172\.(?:1[6-9]|2\d|3[01])|100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])|198\.1[89])\.|^(?:192\.0\.2|203\.0\.113|198\.51\.100)\.'
}
function Get-XaryCandidates($fq,$cache,$seed){
 $choices=@()
 if($cache -and $cache.host -eq $fq){$choices+=$cache.ip}
 try{
  $task=[Net.Dns]::GetHostAddressesAsync($fq)
  if($task.Wait(3000)){$choices+=@($task.Result|ForEach-Object {$_.IPAddressToString})}
 }catch{}
 if($seed.host -eq $fq){$choices+=@($seed.addresses)}
 $choices|Where-Object {Test-XaryPublicV4 $_}|Select-Object -Unique|Select-Object -First 14
}
function Test-XaryWebSocket([string]$address,[string]$fq,[string]$path){
 $tcp=[Net.Sockets.TcpClient]::new()
 $ssl=$null
 $sw=[Diagnostics.Stopwatch]::StartNew()
 $phase='tcp'
 try{
  if($fq -notmatch '^[a-zA-Z0-9.-]+$' -or $path -notmatch '^/[!-~]*$'){throw 'Invalid service'}
  if(!$tcp.ConnectAsync($address,443).Wait(2400)){throw 'timeout'}
  $phase='tls'
  $ssl=[Net.Security.SslStream]::new($tcp.GetStream(),$false)
  if(!$ssl.AuthenticateAsClientAsync($fq).Wait(3500)){throw 'timeout'}
  $phase='ws'
  $nonce=[Guid]::NewGuid().ToByteArray()
  $key=[Convert]::ToBase64String($nonce)
  $sha=[Security.Cryptography.SHA1]::Create()
  try{$expected=[Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($key+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11')))}finally{$sha.Dispose()}
  $crlf=[Environment]::NewLine
  $req=@("GET $path HTTP/1.1","Host: $fq",'Upgrade: websocket','Connection: Upgrade','Sec-WebSocket-Version: 13',"Sec-WebSocket-Key: $key",'','') -join $crlf
  $bytes=[Text.Encoding]::ASCII.GetBytes($req)
  $ssl.WriteTimeout=1800
  $ssl.Write($bytes,0,$bytes.Length)
  $buf=New-Object byte[] 4096
  $hdr=''
  $deadline=$sw.ElapsedMilliseconds+3700
  while(!$hdr.Contains($crlf+$crlf) -and $hdr.Length -lt 16384){
   $left=$deadline-$sw.ElapsedMilliseconds
   if($left -le 0){throw 'timeout'}
   $ssl.ReadTimeout=[int]$left
   $n=$ssl.Read($buf,0,$buf.Length)
   if(!$n){throw 'EOF'}
   $hdr+=[Text.Encoding]::ASCII.GetString($buf,0,$n)
  }
  if(!$hdr.Contains($crlf+$crlf)){throw 'headers'}
  $hdr=$hdr.Substring(0,$hdr.IndexOf($crlf+$crlf))
  if($hdr -notmatch '^HTTP/1\.1 101\b' -or $hdr -notmatch '(?im)^upgrade:\s*websocket\s*$' -or $hdr -notmatch '(?im)^connection:[^\r\n]*\bupgrade\b' -or $hdr -notmatch '(?im)^sec-websocket-accept:\s*(\S+)\s*$' -or $Matches[1] -cne $expected){throw 'upgrade'}
  $phase='pass'
 }catch{}finally{if($ssl){$ssl.Dispose()};$tcp.Dispose()}
 [pscustomobject]@{address=$address;phase=$phase;ms=$sw.ElapsedMilliseconds}
}
function New-XaryCfConfig($source,$address){
 $cfg=$source|ConvertTo-Json -Depth 60 -Compress|ConvertFrom-Json
 $proxy=$cfg.outbounds[0]
 if($proxy.tag -ne 'proxy' -or $proxy.streamSettings.network -ne 'ws' -or $proxy.streamSettings.security -ne 'tls' -or $proxy.settings.vnext[0].port -ne 443 -or $proxy.streamSettings.tlsSettings.allowInsecure -or $proxy.streamSettings.wsSettings.headers.Host -ne $proxy.streamSettings.tlsSettings.serverName){throw 'Unexpected CF template'}
 if($cfg.outbounds.tag -contains 'chatgpt-cf' -or $cfg.outbounds.tag -contains 'chatgpt-remote'){throw 'Already generated'}
 $proxy.settings.vnext[0].address=$address
 $proxy.streamSettings.wsSettings|Add-Member -NotePropertyName host -NotePropertyValue $proxy.streamSettings.wsSettings.headers.Host -Force
 $proxy.streamSettings.wsSettings.headers.PSObject.Properties.Remove('Host')
 $proxy.PSObject.Properties.Remove('mux')
 $json=$proxy|ConvertTo-Json -Depth 50 -Compress
 $chat=$json|ConvertFrom-Json
 $chat.tag='chatgpt-cf'
 $chat|Add-Member -NotePropertyName mux -NotePropertyValue ([pscustomobject]@{enabled=$true;concurrency=4;xudpConcurrency=-1})
 $remote=$json|ConvertFrom-Json
 $remote.tag='chatgpt-remote'
 $cfg.outbounds+=@($chat,$remote)
 $specific=@(
  [pscustomobject]@{type='field';domain=@('full:chatgpt.com');network='tcp';outboundTag='chatgpt-remote'}
  [pscustomobject]@{type='field';domain=@('full:codex-cloud-backend.chatgpt.com','full:codex-cloud-environments.chatgpt.com','full:ws.chatgpt.com');network='tcp';outboundTag='proxy'}
  [pscustomobject]@{type='field';domain=@('domain:chatgpt.com');network='tcp';outboundTag='chatgpt-cf'}
 )
 $cfg.routing.rules=$specific+@($cfg.routing.rules)
 return $cfg
}
function Get-XaryHandshakes($items,$fq,$path){
 $pool=[RunspaceFactory]::CreateRunspacePool(1,8)
 $pending=@()
 try{
  $pool.Open()
  foreach($address in $items){
   $job=[powershell]::Create()
   $job.RunspacePool=$pool
   [void]$job.AddScript((Get-Command Test-XaryWebSocket).Definition).AddArgument($address).AddArgument($fq).AddArgument($path)
   $pending+=[pscustomobject]@{job=$job;result=$job.BeginInvoke()}
  }
  foreach($e in $pending){$e.job.EndInvoke($e.result)}
 }finally{
  foreach($e in $pending){$e.job.Dispose()}
  $pool.Dispose()
 }
}
function Test-XaryRoute($config,$engine,$homeDir,[int]$rounds=0){
 $conf=($config|ConvertTo-Json -Depth 60 -Compress|ConvertFrom-Json)
 $sock=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
 try{$sock.Start();$testPort=$sock.LocalEndpoint.Port}finally{$sock.Stop()}
 $conf.inbounds[0].port=$testPort
 $conf.inbounds[0].listen='127.0.0.1'
 $conf.log=[pscustomobject]@{loglevel='none';access='none';error='none'}
 $child=$null
 $out=[ordered]@{ok=$false;phase='core';home='';work='';env='';mux='';exitOK=$false;timings=@()}
 try{
  $psi=New-Object Diagnostics.ProcessStartInfo
  $psi.FileName=$engine
  $psi.WorkingDirectory=$homeDir
  $psi.Arguments='run -c stdin:'
  $psi.UseShellExecute=$false
  $psi.RedirectStandardInput=$true
  $psi.RedirectStandardOutput=$true
  $psi.RedirectStandardError=$true
  $psi.CreateNoWindow=$true
  $child=[Diagnostics.Process]::Start($psi)
  $stdout=$child.StandardOutput.ReadToEndAsync()
  $stderr=$child.StandardError.ReadToEndAsync()
  $bytes=[Text.Encoding]::UTF8.GetBytes(($conf|ConvertTo-Json -Depth 60 -Compress))
  $child.StandardInput.BaseStream.Write($bytes,0,$bytes.Length)
  $child.StandardInput.Close()
  Start-Sleep -Milliseconds 800
  if($child.HasExited){throw 'core'}
  $curl="$env:SystemRoot\System32\curl.exe"
  $flags=@('-q','-s','--max-time','16','--connect-timeout','11','--noproxy','localhost.invalid','--proxy',"http://127.0.0.1:$testPort")
  $tests=[ordered]@{home='https://chatgpt.com/robots.txt';work='https://codex-cloud-backend.chatgpt.com/';env='https://codex-cloud-environments.chatgpt.com/';mux='https://ab.chatgpt.com/'}
  foreach($k in $tests.Keys){
   $out.phase=$k
   $v=& $curl @flags --compressed -o NUL -w '%{http_code} %{time_starttransfer} %{time_total}' $tests[$k] 2>$null
   $out[$k]="$v"
   if($LASTEXITCODE -ne 0 -or $child.HasExited -or "$v" -notmatch '^(200|204|301|302|401|403|404|405) ' -or ($k -eq 'home' -and "$v" -notmatch '^200 ')){throw 'service unavailable'}
  }
  $out.phase='egress'
  $ip=& $curl @flags 'https://api.ipify.org' 2>$null
  $node=[IO.File]::ReadAllText((Join-Path $homeDir 'client-tcp.json'))|ConvertFrom-Json
  $out.exitOK=($LASTEXITCODE -eq 0 -and $ip -eq $node.outbounds[0].settings.vnext[0].address)
  if(!$out.exitOK -or $child.HasExited){throw 'egress'}
  $out.phase='ready'
  $out.ok=$true
  for($i=0;$i -lt [math]::Max($rounds,1);$i++){
   $v=& $curl @flags --max-time 32 --compressed -o NUL -w '%{http_code} %{time_starttransfer} %{time_total}' 'https://chatgpt.com/' 2>$null
   $out.timings+="$v"
   if($LASTEXITCODE -ne 0 -or "$v" -notmatch '^200 '){$out.ok=$false;$out.phase='repeat';break}
  }
 }catch{}finally{
   if($child){if(!$child.HasExited){$child.Kill();[void]$child.WaitForExit(2500)};$child.Dispose()}
 }
 return [pscustomobject]$out
}
function Save-XaryJson($file,$data){
 $dirName=[IO.Path]::GetDirectoryName($file)
 [void][IO.Directory]::CreateDirectory($dirName)
 if(([IO.File]::GetAttributes($dirName) -band [IO.FileAttributes]::ReparsePoint)){throw 'Redirected folder'}
 $tmp=$file+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
 [IO.File]::WriteAllText($tmp,($data|ConvertTo-Json -Depth 60),[Text.UTF8Encoding]::new($false))
 if([IO.File]::Exists($file)){
   if([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected file'}
   $base=$file+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
   $backup=$base
   for($ix=1;[IO.File]::Exists($backup);$ix++){$backup="$base-$ix"}
   [IO.File]::Replace($tmp,$file,$backup)
 }else{[IO.File]::Move($tmp,$file)}
}
function Test-XaryBatch($batch,$source,$homeDir,$rounds){
 $jobs=@()
 try{
  foreach($entry in $batch){
   $cfg=New-XaryCfConfig $source $entry.address
   $psJob=[PowerShell]::Create()
   [void]$psJob.AddScript((Get-Command Test-XaryRoute).Definition).AddArgument($cfg).AddArgument((Join-Path $homeDir 'xray.exe')).AddArgument($homeDir).AddArgument($rounds)
   $jobs+=[pscustomobject]@{cmd=$psJob;async=$psJob.BeginInvoke();entry=$entry;cfg=$cfg}
   Start-Sleep -Milliseconds 150
  }
  foreach($task in $jobs){
   $res=@($task.cmd.EndInvoke($task.async))
   [pscustomobject]@{candidate=$task.entry;config=$task.cfg;test=$res[-1]}
  }
 }finally{foreach($task in $jobs){$task.cmd.Dispose()}}
}
function Update-XaryEdge($homeDir,$resultDir,[int]$rounds=0){
 $template=Join-Path $homeDir 'client-cf.json'
 $source=[IO.File]::ReadAllText($template)|ConvertFrom-Json
 $s=$source.outbounds[0].streamSettings
 $fq=$s.tlsSettings.serverName
 $seed=[IO.File]::ReadAllText((Join-Path $resultDir 'cf-seeds.json'))|ConvertFrom-Json
 if($seed.host -ne $fq -or $source.outbounds[0].settings.vnext[0].address -ne $fq -or $s.wsSettings.headers.Host -ne $fq -or $s.wsSettings.path -ne '/ws'){throw 'Node mismatch'}
 $cacheFile=Join-Path $resultDir 'cf-edge.json'
 $active=Join-Path $resultDir 'cf-runtime\client-cf.json'
 $cache=$null
 if([IO.File]::Exists($cacheFile)){try{$cache=[IO.File]::ReadAllText($cacheFile)|ConvertFrom-Json}catch{}}
 $items=@(Get-XaryCandidates $fq $cache $seed)
 $all=@(Get-XaryHandshakes $items $fq $s.wsSettings.path)
 $ok=@($all|Where-Object phase -eq 'pass'|Sort-Object ms)
 $summary=[ordered]@{tested=$items.Count;passed=$ok.Count;attempts=0;ready=$false;ms=0;probe=$null}
 $startTime=[Diagnostics.Stopwatch]::StartNew()
 for($offset=0;$offset -lt $ok.Count;$offset+=3){
  if($startTime.Elapsed.TotalSeconds -gt 70){break}
  $batch=@($ok|Select-Object -Skip $offset -First 3)
  $runs=@(Test-XaryBatch $batch $source $homeDir $rounds)
  $summary.attempts+=$runs.Count
  foreach($run in $runs){
   $summary.probe=$run.test
   Write-Verbose ("WS ms {0} phase={1} home={2} work={3} env={4} mux={5}" -f $run.candidate.ms,$run.test.phase,$run.test.home,$run.test.work,$run.test.env,$run.test.mux)
  }
  $best=$runs|Where-Object {$_.test.ok}|Sort-Object {$_.candidate.ms}|Select-Object -First 1
  if(!$best){continue}
  $v=$best.candidate
  $conf=$best.config
  $test=$best.test
  $summary.probe=$test
  $meta=[ordered]@{host=$fq;ip=$v.address;latency=[math]::Round($v.ms/1000.0,3);tested=$items.Count;ok=$ok.Count;ts=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();proxyVerified=$true;template=(Get-FileHash -LiteralPath $template).Hash}
  if(![IO.File]::Exists($active) -or [IO.File]::ReadAllText($active) -cne ($conf|ConvertTo-Json -Depth 60)){Save-XaryJson $active $conf}
  $meta.config=(Get-FileHash -LiteralPath $active).Hash
  Save-XaryJson $cacheFile $meta
  $summary.ready=$true
  $summary.ms=$v.ms
  break
 }
 if(!$summary.ready){
  $dnsCfg=New-XaryCfConfig $source $fq
  $dnsTest=Test-XaryRoute $dnsCfg (Join-Path $homeDir 'xray.exe') $homeDir $rounds
  if($dnsTest.ok){
   $summary.probe=$dnsTest
   $summary.ready=$true
   $meta=[ordered]@{host=$fq;ip=$null;latency=$null;tested=$items.Count;ok=$ok.Count;ts=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();proxyVerified=$true;template=(Get-FileHash -LiteralPath $template).Hash;dnsFallback=$true}
   Save-XaryJson $active $dnsCfg
   $meta.config=(Get-FileHash -LiteralPath $active).Hash
   Save-XaryJson $cacheFile $meta
  }
 }
 return [pscustomobject]$summary
}
