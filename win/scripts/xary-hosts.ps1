param([ValidateSet('Apply','Undo')][string]$Action,[ValidatePattern('^[01]{4}$')][string]$Mask,[ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$Expected)
$ErrorActionPreference='Stop'
$encoding=[Text.Encoding]::GetEncoding(28591)
$hostsFile=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$domains='chatgpt.com','ab.chatgpt.com','c.pki.goog','i.pki.goog','codex-cloud-backend.chatgpt.com','codex-cloud-environments.chatgpt.com'
$nl=[Environment]::NewLine
$groups=@(
 [pscustomobject]@{ids=@(1,2);tag='# Xary Skydive 20261219 begin';text=(@('','# Xary Skydive 20261219 begin','127.79.17.1 chatgpt.com','127.79.17.2 ab.chatgpt.com','# Xary Skydive 20261219 end','') -join $nl)}
 [pscustomobject]@{ids=@(3,4);tag='# Xary Voice PKI 20261219 begin';text=(@('','# Xary Voice PKI 20261219 begin','127.79.17.3 c.pki.goog','127.79.17.4 i.pki.goog','# Xary Voice PKI 20261219 end','') -join $nl)}
 [pscustomobject]@{ids=@(5);tag='# CodexDurableRelay-20261229';text=$nl+'127.79.17.5 codex-cloud-backend.chatgpt.com # CodexDurableRelay-20261229'+$nl}
 [pscustomobject]@{ids=@(6);tag='# Xary-Codex-Executor-20261230';text=$nl+'127.79.17.6 codex-cloud-environments.chatgpt.com # Xary-Codex-Executor-20261230'+$nl}
)
function Get-EntryMask([string]$raw){
 if($raw.Contains([char]0)){throw 'Unsupported hosts encoding'}
 $found=@{}
 foreach($line in ($raw -split '\r?\n')){
  $fields=($line.Split('#')[0].Trim()) -split '\s+'
  if($fields.Count -lt 2){continue}
  $ownIP=$fields[0] -match '^127\.79\.17\.[1-6]$'
  for($i=1;$i -lt $fields.Count;$i++){
   $key=$fields[$i].TrimEnd('.').ToLowerInvariant()
   $id=[array]::IndexOf($domains,$key)+1
   if(!$ownIP -and !$id){continue}
   if(!$id -or $fields[0] -ne "127.79.17.$id" -or $found.ContainsKey($id)){throw 'Conflicting or duplicate hosts records'}
   $found[$id]=$true
  }
 }
 $bits=''
 foreach($g in $groups){
  $count=@($g.ids|Where-Object {$found.ContainsKey($_)}).Count
  if($count -eq 0 -and !$raw.Contains($g.tag)){$bits+='1'}
  elseif($count -eq $g.ids.Count -and $raw.Contains($g.tag)){$bits+='0'}
  else{throw 'Partial or unmanaged hosts group. No changes.'}
 }
 return $bits
}
function Edit-Mappings([string]$raw,[string]$verb,[string]$bits){
 if($bits -notmatch '^[01]{4}$'){throw 'Invalid mapping selection'}
 if($verb -eq 'Apply' -and (Get-EntryMask $raw) -ne $bits){throw 'Hosts changed during preparation'}
 for($i=0;$i -lt 4;$i++){
  if($bits[$i] -ne '1'){continue}
  $g=$groups[$i]
  if($verb -eq 'Apply'){$raw+=$g.text}
  elseif($verb -eq 'Undo'){
   $p=$raw.IndexOf($g.text,[StringComparison]::Ordinal)
   if($p -ge 0){
    if($raw.LastIndexOf($g.text,[StringComparison]::Ordinal) -ne $p){throw 'Duplicate managed block'}
    $raw=$raw.Remove($p,$g.text.Length)
   }elseif($raw.Contains($g.tag)){throw 'Mapping has been manually changed'}
  }else{throw 'Missing action'}
 }
 $remain=Get-EntryMask $raw
 if($verb -eq 'Apply' -and $remain -ne '0000'){throw 'Incomplete mapping'}
 if($verb -eq 'Undo'){
  for($i=0;$i -lt 4;$i++){if($bits[$i] -eq '1' -and $remain[$i] -ne '1'){throw 'Managed mapping still in use'}}
 }
 return $raw
}
function Read-Mappings {return $encoding.GetString([IO.File]::ReadAllBytes($hostsFile))}
function Save-Mappings {
 if([IO.File]::GetAttributes($hostsFile) -band [IO.FileAttributes]::ReparsePoint){throw 'Refusing redirected hosts'}
 if((Get-FileHash -LiteralPath $hostsFile).Hash -ne $Expected){throw 'Concurrent edit'}
 $before=Read-Mappings
 $after=Edit-Mappings $before $Action $Mask
 if($after -ceq $before){return}
 if($Action -eq 'Apply'){
  $ports=@(Get-NetTCPConnection -State Listen -LocalPort 443,80,10809)
  foreach($id in 0..6){
   $ip=if(!$id){'127.0.0.1'}else{"127.79.17.$id"}
   $needed=if(!$id){10809}elseif($id -in 3,4){443,80}else{443}
   foreach($port in $needed){
    $match=@($ports|Where-Object {$_.LocalAddress -eq $ip -and $_.LocalPort -eq $port})
    if($match.Count -ne 1 -or (Get-Process -Id $match[0].OwningProcess).Name -ne 'xray'){throw 'Listener missing'}
   }
  }
 }
 $prefix=$hostsFile+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
 $save=$prefix
 for($i=1;[IO.File]::Exists($save);$i++){$save="$prefix-$i"}
 [IO.File]::Copy($hostsFile,$save,$false)
 if((Get-FileHash -LiteralPath $hostsFile).Hash -ne $Expected -or (Get-FileHash -LiteralPath $save).Hash -ne $Expected){throw 'Concurrent edit after backup'}
 try{
  [IO.File]::WriteAllBytes($hostsFile,$encoding.GetBytes($after))
  if(![string]::Equals((Read-Mappings),$after,[StringComparison]::Ordinal)){throw 'Write verification failed'}
 }catch{[IO.File]::WriteAllBytes($hostsFile,$encoding.GetBytes($before));throw}
}
if($MyInvocation.InvocationName -ne '.'){
 try{Save-Mappings;exit 0}catch{exit 17}
}
