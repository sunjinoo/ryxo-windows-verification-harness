<#
The removal, run twice, with the only difference being where its output goes.

Measured on this runner before the fix existed: the same quiet removal returned in 7.7 s when its output went into a
pipe and never returned when its output went into a file - killed at 600 s, with its console sitting at a command
prompt. A child inherits the parent's input, so in the pipe case it reads end of file and finishes, and in the file case
it waits for a person who is not there. That is the defect: an install or a removal nobody is watching must not be able
to wait for input.

This test does not care which of the two cases is unlucky. It runs both, against the same package, and requires both to
return: a non-zero exit, a folder still standing or a working copy left behind in TEMP all count as a failure, and so
does a case that had to be killed.

The two cases run in this order: file first, because that is the one that hung, and a case that hangs costs the whole
run.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [int]$LimitSeconds = 300
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$hb = Join-Path $OutDir 'heartbeat-uninstallstdin.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $hb -Value $line
  Write-Host $line
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$stage = Join-Path $env:LOCALAPPDATA 'Ryxo-staging'
$old = Join-Path $env:LOCALAPPDATA 'Ryxo.old'
$setup = Join-Path $Root 'Setup.cmd'
$workCopy = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
$launcherCopy = Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd'

function Count-Files([string]$p) {
  if (-not (Test-Path $p)) { return 0 }
  return @(Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue).Count
}

function Clean-Install {
  foreach ($d in @($appDir, $stage, $old)) { if (Test-Path $d) { & cmd /c ('rd /s /q "' + $d + '"') 2>&1 | Out-Null } }
  Remove-Item $workCopy -Force -ErrorAction SilentlyContinue
  Remove-Item $launcherCopy -Force -ErrorAction SilentlyContinue
}

function Install-Quiet([string]$tag) {
  $out = Join-Path $env:RUNNER_TEMP ('stdin-install-' + $tag + '.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $Root -RedirectStandardOutput $out -RedirectStandardError ($out + '.err') -PassThru -NoNewWindow
  $waited = 0
  while ((-not $p.HasExited) -and ($waited -lt 420)) { Start-Sleep -Seconds 5; $waited = $waited + 5 }
  if (-not $p.HasExited) { & taskkill /f /t /pid $p.Id 2>&1 | Out-Null; Beat ('  ' + $tag + ': the install did not finish in ' + $waited + ' s'); return -1 }
  Beat ('  ' + $tag + ': the install exited ' + $p.ExitCode + ' after ' + $waited + ' s, ' + (Count-Files $appDir) + ' files in the folder')
  return $p.ExitCode
}

function Report-State([string]$tag) {
  $gone = -not (Test-Path $appDir)
  $leftWork = Test-Path $workCopy
  $leftLaunch = Test-Path $launcherCopy
  Beat ('  ' + $tag + ': the folder is gone=' + $gone + ', the working copy is left behind=' + $leftWork + ', the launcher copy is left behind=' + $leftLaunch)
  return $gone -and (-not $leftWork) -and (-not $leftLaunch)
}

# Case A: the output goes into a file. This is the case that never returned.
function Uninstall-ToFile([string]$tag) {
  $out = Join-Path $env:RUNNER_TEMP ('stdin-uninstall-' + $tag + '.txt')
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /uninstall /quiet')) -WorkingDirectory $Root -RedirectStandardOutput $out -RedirectStandardError ($out + '.err') -PassThru -NoNewWindow
  while ((-not $p.HasExited) -and ($sw.Elapsed.TotalSeconds -lt $LimitSeconds)) { Start-Sleep -Milliseconds 500 }
  $sw.Stop()
  $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  if (-not $p.HasExited) {
    & taskkill /f /t /pid $p.Id 2>&1 | Out-Null
    Beat ('  ' + $tag + ' (output to a file): STILL RUNNING after ' + $secs + ' s - killed. It is waiting on input.')
    if (Test-Path $out) { foreach ($l in @(Get-Content $out -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    [setup] ' + $l) } }
    return @{ hung = $true; rc = -1; secs = $secs }
  }
  Beat ('  ' + $tag + ' (output to a file): returned in ' + $secs + ' s with exit code ' + $p.ExitCode)
  if (Test-Path $out) { foreach ($l in @(Get-Content $out -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    [setup] ' + $l) } }
  return @{ hung = $false; rc = $p.ExitCode; secs = $secs }
}

# Case B: the output goes into a pipe, which is what a person watching a console is not, but which happens to hand the
# child end-of-file on input.
function Uninstall-ToPipe([string]$tag) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $job = Start-Job -ScriptBlock {
    param($s, $r)
    $lines = & cmd.exe /c ('"' + $s + '" /uninstall /quiet') 2>&1 | Out-String
    'EXIT=' + $LASTEXITCODE
    $lines
  } -ArgumentList $setup, $Root
  $done = Wait-Job $job -Timeout $LimitSeconds
  $sw.Stop()
  $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  $text = ''
  $rc = -1
  if ($done) {
    $text = (Receive-Job $job -ErrorAction SilentlyContinue | Out-String)
    $m = [regex]::Match($text, 'EXIT=(-?\d+)')
    if ($m.Success) { $rc = [int]$m.Groups[1].Value }
  }
  Remove-Job $job -Force -ErrorAction SilentlyContinue
  if (-not $done) {
    Beat ('  ' + $tag + ' (output to a pipe): STILL RUNNING after ' + $secs + ' s - stopped. It is waiting on input.')
    return @{ hung = $true; rc = -1; secs = $secs }
  }
  Beat ('  ' + $tag + ' (output to a pipe): returned in ' + $secs + ' s with exit code ' + $rc)
  foreach ($l in @($text -split "`r?`n" | Select-Object -Last 8)) { if ($l.Trim() -ne '') { Beat ('    [setup] ' + $l) } }
  return @{ hung = $false; rc = $rc; secs = $secs }
}

Beat ('the package: ' + $Root + ', edition ' + $Edition + ', limit ' + $LimitSeconds + ' s per case')
Clean-Install

# ---- case A: output to a file
$rc0 = Install-Quiet 'a'
if ($rc0 -ne 0 -or -not (Test-Path (Join-Path $appDir 'Ryxo.cmd'))) { Beat 'UNINSTALL STDIN: nothing was installed, stopping'; exit 1 }
$a = Uninstall-ToFile 'case-a'
$aClean = Report-State 'case-a'

# ---- case B: output to a pipe
Clean-Install
$rc1 = Install-Quiet 'b'
if ($rc1 -ne 0 -or -not (Test-Path (Join-Path $appDir 'Ryxo.cmd'))) { Beat 'UNINSTALL STDIN: the second install did not happen, stopping'; exit 1 }
$b = Uninstall-ToPipe 'case-b'
$bClean = Report-State 'case-b'

Beat 'VERDICT'
$pass = (-not $a.hung) -and (-not $b.hung) -and ($a.rc -eq 0) -and ($b.rc -eq 0) -and $aClean -and $bClean
Beat ('  output to a file: ' + $(if ($a.hung) { 'WAITED FOR INPUT (the defect is present)' } else { 'returned ' + $a.rc + ' in ' + $a.secs + ' s' }))
Beat ('  output to a pipe: ' + $(if ($b.hung) { 'WAITED FOR INPUT (the defect is present)' } else { 'returned ' + $b.rc + ' in ' + $b.secs + ' s' }))
Beat ('  both cases returned, both removed the folder, neither left a working copy behind: ' + $pass)
if ($pass) { Beat 'UNINSTALL STDIN: the removal cannot wait for input'; exit 0 }
Beat 'UNINSTALL STDIN: a case waited for input or left something behind'
exit 1
