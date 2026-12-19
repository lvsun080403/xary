param([ValidateSet("Apply","Undo")][string]$Action)
$ErrorActionPreference='Stop'
# Only four local address records. Preserve the original file's bytes.
$path=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$crlf=[Environment]::NewLine
$begin='# Xary Skydive 20261219 begin'
$end='# Xary Skydive 20261219 end'
$block=('',$begin,'127.79.17.1 chatgpt.com','127.79.17.2 ab.chatgpt.com',$end,'') -join $crlf
$enc=[Text.Encoding]::GetEncoding(28591)
$beginPki='# Xary Voice PKI 20261219 begin'
$blockPki=('',$beginPki,'127.79.17.3 c.pki.goog','127.79.17.4 i.pki.goog','# Xary Voice PKI 20261219 end','') -join $crlf
function Get-UpdatedHosts([string]$source,[string]$mode){
 if($source.Contains([char]0)){throw 'Unsupported encoding'}
  if($mode -eq 'Undo'){
   if($source.Contains($beginPki) -and !$source.Contains($blockPki)){throw 'PKI block changed'}
   $source=$source.Replace($blockPki,'')
   if(!$source.Contains($begin)){return $source}
   if(!$source.Contains($block)){throw 'Managed section changed'}
   return $source.Replace($block,'')
 }
 if($mode -ne 'Apply'){throw 'No action'}
  if(!$source.Contains($blockPki)){
  if($source.Contains($beginPki) -or $source -match '(?im)^[^#\r\n]*[ \t](?:c|i)\.pki\.goog\.?(?:[ \t#]|$|\r)'){throw 'PKI records conflict'}
  $source=$source+$blockPki
 }
 if($source.Contains($block)){return $source}
 if($source.Contains($begin) -or $source -match '(?im)^[^#\r\n]*[ \t](?:ab\.)?chatgpt\.com\.?(?:[ \t#]|$|\r)'){throw 'Existing records'}
 return ($source+$block)
}
try{
 $src=$enc.GetString([IO.File]::ReadAllBytes($path))
 $updated=Get-UpdatedHosts $src $Action
 if($updated -ceq $src){exit 0}
 if($Action -eq 'Apply'){
   foreach($ip in '127.79.17.1','127.79.17.2','127.79.17.3','127.79.17.4'){
      $owner=@(Get-NetTCPConnection -LocalAddress $ip -LocalPort 443 -State Listen -ErrorAction Stop)
      if($owner.Count -ne 1 -or (Get-Process -Id $owner[0].OwningProcess).Name -ne 'xray'){exit 14}
   }
 }
 $prefix=$path+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
 $backup=$prefix
 for($i=1;[IO.File]::Exists($backup);$i++){$backup="$prefix-$i"}
 [IO.File]::Copy($path,$backup,$false)
 if($src -cne $enc.GetString([IO.File]::ReadAllBytes($path))){exit 15}
 $bytes=$enc.GetBytes($updated)
 try{
  [IO.File]::WriteAllBytes($path,$bytes)
  if($updated -cne $enc.GetString([IO.File]::ReadAllBytes($path))){throw 'Verify failed'}
 }catch{[IO.File]::WriteAllBytes($path,$enc.GetBytes($src));throw}
 exit 0
}catch{exit 16}
