param([ValidateSet('Enable','Undo')][string]$Mode)
$ErrorActionPreference='Stop'
$path=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$mark='Xary-Codex-Executor-20261230'
$line='127.79.17.6 codex-cloud-environments.chatgpt.com # '+$mark
$nl=[Environment]::NewLine
$block=$nl+$line+$nl
$enc=[Text.Encoding]::GetEncoding(28591)
function Update-HostsText([string]$text,[string]$action) {
 if($text.Contains([char]0)){throw 'Non-ASCII compatible hosts file'}
 if($action -eq 'Undo'){
  if(!$text.Contains($mark)){return $text}
  if(!$text.Contains($block)){throw 'Managed entry edited'}
  return $text.Replace($block,'')
 }
 if($action -ne 'Enable'){throw 'No mode'}
 if($text.Contains($block)){return $text}
 if($text.Contains($mark) -or $text -match '(?im)^[^#\r\n]*[ \t]codex-cloud-environments\.chatgpt\.com\.?(?:[ \t#]|\r?$)' -or $text -match '(?m)^[ \t]*127\.79\.17\.6[ \t]'){throw 'Duplicate mapping'}
 return $text+$block
}
try{
 $src=$enc.GetString([IO.File]::ReadAllBytes($path))
 $after=Update-HostsText $src $Mode
 if($src -ceq $after){exit 0}
 if($Mode -eq 'Enable'){
   $owner=@(Get-NetTCPConnection -State Listen -LocalAddress '127.79.17.6' -LocalPort 443)
   if($owner.Count -ne 1 -or (Get-Process -Id $owner[0].OwningProcess).Name -ne 'xray'){exit 12}
 }
 $base=$path+'.bak-'+(Get-Date -Format 'yyyy-MM-dd')
 $save=$base
 for($n=1;[IO.File]::Exists($save);$n++){$save=$base+'-'+$n}
 [IO.File]::Copy($path,$save,$false)
 if($src -cne $enc.GetString([IO.File]::ReadAllBytes($path))){exit 13}
 try{
   [IO.File]::WriteAllBytes($path,$enc.GetBytes($after))
   if($after -cne $enc.GetString([IO.File]::ReadAllBytes($path))){throw 'Verify failed'}
 }catch{[IO.File]::WriteAllBytes($path,$enc.GetBytes($src));throw}
 exit 0
}catch{exit 14}
