param([switch]$Undo,[switch]$TestOnly)
# sync-setup.ps1 — loopback relays for the Codex desktop client's backend names (Windows)
#
# The desktop client also opens two HTTPS names directly. Behind this proxy they can stall
# while the main tunnel is healthy. Two small relays accept those names on loopback and
# forward the TCP streams through the local Xary HTTP inbound. There is no TLS interception,
# no certificate replacement, no app-data reset and no change to the core routing table.
#
#   127.79.17.5:443  codex-cloud-backend.chatgpt.com       durable-relay.json        reference only
#   127.79.17.6:443  codex-cloud-environments.chatgpt.com  codex-executor-relay.json managed here
#
#   .\sync-setup.ps1 -TestOnly   hosts helper round-trip / duplicate / conflict / edited-entry checks
#   .\sync-setup.ps1             start relay, add one marked hosts line, verify through it
#   .\sync-setup.ps1 -Undo       remove the marked line, stop the executor relay
#
# Only the executor name (127.79.17.6) is installed here. The backend mapping belongs to an
# earlier relay and is never created, removed or stopped by this script. hosts is machine-wide;
# other apps resolving the executor name also depend on Xary while the mapping is present.
# Run -Undo before stopping Xary. Requires an extracted release (app\xray.exe) with Xary connected.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
if (Test-Path (Join-Path $Root "..\app\xray.exe")) { $Root = (Resolve-Path (Join-Path $Root "..")).Path }
$exe = Join-Path $Root "app\xray.exe"
$cfg = Join-Path $Root 'codex-executor-relay.json'
$scriptCfg = Join-Path $PSScriptRoot 'codex-executor-relay.json'
$hostsTool = Join-Path $PSScriptRoot 'sync-hosts.ps1'
$hostsFile = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$marker = 'Xary-Codex-Executor-20261230'
$domain = 'codex-cloud-environments.chatgpt.com'
$loopback = '127.79.17.6'
# SHA-256 of the repository-form relay config (HTTP outbound 127.0.0.1:10810, not the upstream 10809).
$expectedCfg = '153B6031E9C81128EAF243B9174401914471D2D7FBCAB412C43076A645692C43'

function Get-ExecutorCore {
  Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object { $_.ExecutablePath -eq $exe -and $_.CommandLine -like "*$cfg*" }
}
function Set-SyncHosts($mode) {
  if (!(Test-Path -LiteralPath $hostsTool)) { throw 'sync-hosts.ps1 missing' }
  $argsLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Mode {1}' -f $hostsTool, $mode
  $p = Start-Process -FilePath $psExe -ArgumentList $argsLine -Verb RunAs -WindowStyle Hidden -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw "hosts $mode failed ($($p.ExitCode))" }
}
function Test-ExecutorHttps([switch]$Local) {
  $extra = @()
  if ($Local) { $extra = @('--resolve', "$($domain):443:$loopback") }
  $res = & "$env:windir\System32\curl.exe" -q -sS --ssl-revoke-best-effort --noproxy '*' @extra --max-time 12 -o NUL -w '%{remote_ip} %{http_code} %{time_total}' "https://$domain/"
  "$domain $res"
  if ($LASTEXITCODE -ne 0 -or !("$res" -match ('^' + [regex]::Escape($loopback) + ' [234]\d\d '))) { throw "HTTPS check failed for $domain" }
}
function Test-HostsMarker {
  ([IO.File]::ReadAllText($hostsFile)).Contains($marker)
}

if ($TestOnly) {
  $text = Get-Content -LiteralPath $hostsTool -Raw
  $null = [scriptblock]::Create($text)
  . ([scriptblock]::Create($text.Substring(0, $text.IndexOf("try{"))))
  $sample = "127.0.0.1 localhost" + [char]247
  $stage = Update-HostsText $sample 'Enable'
  if ((Update-HostsText $stage 'Undo') -cne $sample -or (Update-HostsText $stage 'Enable') -cne $stage) { throw 'hosts round-trip test failed' }
  foreach ($bad in @("$sample`n127.0.0.1 $domain`n", "$sample`n127.79.17.6 other.example`n")) {
    $refused = $false
    try { $null = Update-HostsText $bad 'Enable' } catch { $refused = $true }
    if (!$refused) { throw 'conflict test failed' }
  }
  $edited = $stage.Replace("127.79.17.6 $domain", "127.79.17.9 $domain")
  $refused = $false
  try { $null = Update-HostsText $edited 'Undo' } catch { $refused = $true }
  if (!$refused) { throw 'edited-entry test failed' }
  'hosts round-trip, duplicate, conflict and edited-entry checks passed'
  return
}

if ($Undo) {
  if (Test-HostsMarker) { Set-SyncHosts Undo }
  if (Test-HostsMarker) { throw 'hosts still mapped' }
  foreach ($p in @(Get-ExecutorCore)) { Stop-Process -Id $p.ProcessId -Force }
  'Codex executor mapping removed and relay stopped; durable relay, voice mapping and hosts backups untouched.'
  return
}

if (!(Test-Path -LiteralPath $exe)) { throw 'app\xray.exe missing — run from an extracted release with Xary connected' }
if (!(Test-Path -LiteralPath $scriptCfg)) { throw 'codex-executor-relay.json missing beside sync-setup.ps1' }
if ($cfg -ne $scriptCfg -and !(Test-Path -LiteralPath $cfg)) { Copy-Item -LiteralPath $scriptCfg -Destination $cfg }
if ((Get-FileHash -LiteralPath $cfg -Algorithm SHA256).Hash -ne $expectedCfg) { throw 'codex-executor-relay.json does not match the pinned relay config' }
& $exe run -test -c $cfg | Out-Null
if ($LASTEXITCODE) { throw 'Relay syntax error' }
$worker = $null
try {
  if (!@(Get-ExecutorCore).Count) {
    $worker = Start-Process -FilePath $exe -WindowStyle Hidden -WorkingDirectory $Root -ArgumentList ('run -c "{0}"' -f $cfg) -PassThru
    Start-Sleep -Seconds 1
    if ($worker.HasExited) { throw 'Relay failed to start (is 127.79.17.6:443 already in use?)' }
  }
  Test-ExecutorHttps -Local
  if (!(Test-HostsMarker)) { Set-SyncHosts Enable }
  if (!(Test-HostsMarker)) { throw 'No hosts record installed' }
  Start-Sleep -Seconds 2
  Test-ExecutorHttps
  'Codex executor relay verified. Keep the 1.9.0 watchdog (auto-switch.ps1 -Watch) running to repair it automatically.'
} finally {
  if ($worker -and !$worker.HasExited -and !(Test-HostsMarker)) { $worker.Kill() }
}
