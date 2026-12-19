param([switch]$Undo,[switch]$Check)
# voice-pki.ps1 — put the two Google certificate-service domains on the proxy
#
# Windows checks revocation (CRL / OCSP) before it trusts a new certificate. On a network
# where those PKI endpoints are not reachable directly, Windows gets an HTML page instead
# of a CRL and silently fails the check. The rule below sends exactly c.pki.goog and
# i.pki.goog through the proxy, ahead of every other rule, in the client presets.
#
#   .\voice-pki.ps1 -Check     test the patched configs only, write nothing
#   .\voice-pki.ps1            patch, prove with xray run -test, reload the running core
#   .\voice-pki.ps1 -Undo      remove the exact rule again
#
# Every file is backed up as <name>.bak-yyyy-MM-dd before it changes.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
if (Test-Path (Join-Path $Root "..\app\xray.exe")) { $Root = (Resolve-Path (Join-Path $Root "..")).Path }
$Exe = Join-Path $Root "app\xray.exe"
$names = 'client-tcp.json', 'client-tcp443.json', 'client-cf.json'
$rule = '{"type":"field","domain":["full:c.pki.goog","full:i.pki.goog"],"outboundTag":"proxy"},'
$utf8 = [Text.UTF8Encoding]::new($false)

function Get-ConfigPath([string]$name) {
  foreach ($dir in @((Join-Path $Root "presets"), $Root)) {
    $p = Join-Path $dir $name
    if (Test-Path -LiteralPath $p) { return $p }
  }
  return $null
}

$plan = @()
foreach ($name in $names) {
  $file = Get-ConfigPath $name
  if (-not $file) { throw "Missing $name" }
  $data = [IO.File]::ReadAllText($file)
  $cfg = $data | ConvertFrom-Json
  if (!($cfg.outbounds.tag -contains 'proxy')) { throw "Unexpected node in $file" }
  if ($Undo) {
    if (!($data.Contains($rule))) { continue }
    $after = $data.Replace($rule, '')
  } else {
    if ($data.Contains($rule)) { continue }
    if ($data -match 'pki\.goog') { throw "Conflicting PKI rule in $file" }
    $m = [regex]::Matches($data, '"rules"\s*:\s*\[')
    if ($m.Count -ne 1) { throw "Unexpected routing rules in $file" }
    $after = $data.Insert($m[0].Index + $m[0].Length, $rule)
  }
  $verified = $after | ConvertFrom-Json
  if (!$Undo -and $verified.routing.rules[0].domain[0] -ne 'full:c.pki.goog') { throw "Rule mismatch in $file" }
  $psi = [Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $Exe
  $psi.Arguments = 'run -test -c stdin:'
  $psi.WorkingDirectory = $Root
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $proc = [Diagnostics.Process]::Start($psi)
  try {
    $b = $utf8.GetBytes($after)
    $proc.StandardInput.BaseStream.Write($b, 0, $b.Length); $proc.StandardInput.Close()
    if (!$proc.WaitForExit(6000) -or $proc.ExitCode) { throw "Xray test failed: $file" }
  } finally { if (!$proc.HasExited) { $proc.Kill() }; $proc.Dispose() }
  $save = $file + '.bak-' + (Get-Date -Format yyyy-MM-dd)
  if (Test-Path -LiteralPath $save) { $save += '-pki-' + (Get-Date -Format HHmmss) }
  $plan += @{ File = $file; Before = $data; After = $after; Save = $save }
}
"Xray preflight: $($plan.Count) files."
if ($Check -or !$plan.Count) { return }

function Get-Primary {
  Get-CimInstance Win32_Process -Filter "Name='xray.exe'" | Where-Object {
    $_.ExecutablePath -eq $Exe -and $_.CommandLine -match 'client-(tcp|tcp443|cf)\.json|config\.json' -and $_.CommandLine -notmatch 'skydive-relay'
  }
}
$primary = @(Get-Primary)
if ($primary.Count -gt 1) { throw 'Expected at most one main Xray' }
$activeFile = $null
if ($primary.Count -eq 1 -and $primary[0].CommandLine -match '"([^"]+\.json)"') {
  $activeFile = $Matches[1]
  if (-not (Test-Path -LiteralPath $activeFile)) { throw 'Active config not found' }
}
function Start-Primary {
  $child = Start-Process -FilePath $Exe -WindowStyle Hidden -PassThru -WorkingDirectory $Root -ArgumentList ('run -c "{0}"' -f $activeFile)
  Start-Sleep -Milliseconds 1400
  if ($child.HasExited) { throw 'Could not start primary' }
  "Ready: $($child.Id) on $activeFile"
}
foreach ($item in $plan) {
  if ([IO.File]::ReadAllText($item.File) -cne $item.Before) { throw 'Source changed' }
  [IO.File]::Copy($item.File, $item.Save, $false)
}
try {
  foreach ($item in $plan) { [IO.File]::WriteAllText($item.File, $item.After, $utf8) }
  if ($activeFile) {
    $cur = @(Get-Primary)
    if ($cur.Count -ne 1 -or $cur[0].ProcessId -ne $primary[0].ProcessId) { throw 'Route changed' }
    Stop-Process -Id $primary[0].ProcessId -Force
    Start-Sleep -Milliseconds 350
    Start-Primary
  }
} catch {
  foreach ($item in $plan) { [IO.File]::Copy($item.Save, $item.File, $true) }
  if ($activeFile -and !@(Get-Primary).Count) { Start-Primary }
  throw
}
