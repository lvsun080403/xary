param([switch]$Undo,[switch]$Check,[switch]$TestOnly,[string]$Action,[string]$Mode)
$ErrorActionPreference='Stop'
$entry=Join-Path (Split-Path -Parent $PSScriptRoot) 'win\xary-setup.ps1'
$job=if($Undo -or $Action -eq 'Undo' -or $Mode -eq 'Undo'){'Undo'}elseif($Check -or $TestOnly){'Check'}else{'Install'}
& $entry -Mode $job
