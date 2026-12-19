param([switch]$Undo,[switch]$TestOnly)
# voice-setup.ps1 — loopback HTTPS relay for the ChatGPT desktop app (voice network)
#
# The app opens plain HTTPS to chatgpt.com / ab.chatgpt.com and expects Windows to resolve
# them. Behind this proxy those names can resolve to addresses the app cannot reach. The
# relay below listens on four loopback addresses and forwards the connections through the
# local Xary HTTP inbound; four exact hosts entries point the names at it. There is no TLS
# interception, no certificate replacement and no browser setting change: it is a TCP relay.
#
#   127.79.17.1:443  chatgpt.com        -> proxy
#   127.79.17.2:443  ab.chatgpt.com     -> proxy
#   127.79.17.3:80/443  c.pki.goog      -> proxy   (certificate status)
#   127.79.17.4:80/443  i.pki.goog      -> proxy
#
#   .\voice-setup.ps1 -TestOnly   hosts helper round-trip / duplicate / conflict check
#   .\voice-setup.ps1             start relay, add the hosts block, verify through it
#   .\voice-setup.ps1 -Undo       remove the block, stop the relay
#
# hosts is machine-wide; other apps resolving those four names also depend on Xary while
# the block is present. Undo first if you are going to stop Xary.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
if (Test-Path (Join-Path $Root "..\app\xray.exe")) { $Root = (Resolve-Path (Join-Path $Root "..")).Path }
$exe = Join-Path $Root "app\xray.exe"
$cfg = Join-Path $PSScriptRoot 'skydive-relay.json'
$hostsTool = Join-Path $PSScriptRoot 'voice-hosts.ps1'
$hostsFile = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

function Get-VoiceCore {
  Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object { $_.ExecutablePath -eq $exe -and $_.CommandLine -like "*$cfg*" }
}
function Set-VoiceHosts($mode) {
  if (!(Test-Path -LiteralPath $hostsTool)) { throw 'voice-hosts.ps1 missing' }
  $argsLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action {1}' -f $hostsTool, $mode
  $p = Start-Process -FilePath $psExe -ArgumentList $argsLine -Verb RunAs -WindowStyle Hidden -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw "hosts $mode failed ($($p.ExitCode))" }
}
function Test-VoiceHttps([switch]$Local) {
  foreach ($pair in @(@('chatgpt.com', '127.79.17.1', '/robots.txt'), @('ab.chatgpt.com', '127.79.17.2', '/'))) {
    $domain = $pair[0]; $ip = $pair[1]
    $extra = @()
    if ($Local) { $extra = @('--resolve', "$($domain):443:$ip") }
    $res = & "$env:windir\System32\curl.exe" -q -sS --ssl-revoke-best-effort --noproxy '*' @extra --max-time 9 -o NUL -w '%{remote_ip} %{http_code} %{time_total}' "https://$domain$($pair[2])"
    "$domain $res"
    if ($LASTEXITCODE -ne 0 -or !("$res" -match ('^' + [regex]::Escape($ip) + ' [234]\d\d '))) { throw "HTTPS check failed for $domain" }
  }
}
function Test-HostsBlock {
  ([IO.File]::ReadAllText($hostsFile)).Contains('# Xary Skydive 20261219 begin')
}

if ($TestOnly) {
  $text = Get-Content $hostsTool -Raw
  $null = [scriptblock]::Create($text)
  . ([scriptblock]::Create($text.Substring(0, $text.IndexOf("try{"))))
  $sample = "127.0.0.1 localhost" + [char]244
  $stage = Get-UpdatedHosts $sample Apply
  if ((Get-UpdatedHosts $stage Undo) -cne $sample -or (Get-UpdatedHosts $stage Apply) -cne $stage) { throw 'hosts test failed' }
  $refused = $false
  try { $null = Get-UpdatedHosts '127.0.0.1 chatgpt.com' Apply } catch { $refused = $true }
  if (!$refused) { throw 'conflict test failed' }
  'hosts roundtrip, duplicate and conflict checks passed'
  return
}

if ($Undo) {
  if (Test-HostsBlock) { Set-VoiceHosts Undo }
  if (Test-HostsBlock) { throw 'hosts still active' }
  foreach ($p in @(Get-VoiceCore)) { Stop-Process -Id $p.ProcessId -Force }
  'Voice mapping removed; proxy and certificate rules untouched (run voice-pki.ps1 -Undo for those).'
  return
}

if (!(Test-Path -LiteralPath $cfg)) { throw 'skydive-relay.json missing' }
& $exe run -test -c $cfg | Out-Null
if ($LASTEXITCODE) { throw 'Relay syntax error' }
$worker = $null
try {
  if (!@(Get-VoiceCore).Count) {
    $worker = Start-Process -FilePath $exe -WindowStyle Hidden -WorkingDirectory $Root -ArgumentList ('run -c "{0}"' -f $cfg) -PassThru
    Start-Sleep -Seconds 1
    if ($worker.HasExited) { throw 'Relay failed to start' }
  }
  Test-VoiceHttps -Local
  if (!(Test-HostsBlock)) { Set-VoiceHosts Apply }
  if (!(Test-HostsBlock)) { throw 'No records installed' }
  Start-Sleep -Seconds 2
  Test-VoiceHttps
  'Voice HTTPS relay verified'
} finally {
  if ($worker -and !$worker.HasExited -and !(Test-HostsBlock)) { $worker.Kill() }
}
