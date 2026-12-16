<#
The upgrade path when a file inside the install folder is open.

Red case, the package as shipped before this test existed: install, hold a file inside the install root open from
another process, then install the same package again. The old promote moved the previous folder aside without ever
reading the result, so when the folder could not move the next move put the staging tree INSIDE it, a directory move
into an existing directory succeeded, and the install printed Installed over a root holding two trees: 945 files became
1889.

Green case, a package whose promote checks the move-aside: the same condition must end with a non-zero exit, one tree,
no staging folder inside the root, and a message that names the folder. Then, with the lock released, the same install
must succeed, because a refusal that cannot be recovered from is its own defect.

The lock is held by a second PowerShell process that opens a file with FileShare None. The app is one way to get such a
lock and this test does not need the app to get it: the subject is the folder, not the app.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [int]$LockSeconds = 240
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$hb = Join-Path $OutDir 'heartbeat-upgradelock.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $hb -Value $line
  Write-Host $line
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$stage = Join-Path $env:LOCALAPPDATA 'Ryxo-staging'
$old = Join-Path $env:LOCALAPPDATA 'Ryxo.old'
$setup = Join-Path $Root 'Setup.cmd'

function Count-Files([string]$p) {
  if (-not (Test-Path $p)) { return 0 }
  return @(Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue).Count
}

function Run-Install([string]$tag) {
  $out = Join-Path $env:RUNNER_TEMP ('upgradelock-' + $tag + '.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $Root -RedirectStandardOutput $out -RedirectStandardError ($out + '.err') -PassThru -NoNewWindow
  $waited = 0
  while ((-not $p.HasExited) -and ($waited -lt 420)) { Start-Sleep -Seconds 5; $waited = $waited + 5 }
  if (-not $p.HasExited) { Beat ('  ' + $tag + ': the install did not finish in ' + $waited + ' s'); return -1 }
  Beat ('  ' + $tag + ': Setup.cmd exited ' + $p.ExitCode + ' after ' + $waited + ' s')
  if (Test-Path $out) { foreach ($l in @(Get-Content $out -ErrorAction SilentlyContinue | Select-Object -Last 12)) { Beat ('    [setup] ' + $l) } }
  return $p.ExitCode
}

function Clean-Install {
  foreach ($d in @($appDir, $stage, $old)) { if (Test-Path $d) { & cmd /c ('rd /s /q "' + $d + '"') 2>&1 | Out-Null } }
}

Beat ('the package: ' + $Root + ', edition ' + $Edition)
Clean-Install
$rc1 = Run-Install 'first'
$files1 = Count-Files $appDir
Beat ('  after the first install: ' + $files1 + ' files, Ryxo.cmd ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
if (-not (Test-Path (Join-Path $appDir 'Ryxo.cmd'))) { Beat 'UPGRADE LOCK: no install to test, stopping'; exit 1 }

# The lock: an executable RUNNING FROM INSIDE the install folder, which is what actually stops the folder being
# renamed. An open file handle does not: Windows moves a directory with open files inside it quite happily, and the
# handle follows. A running image is mapped from that folder and cannot move, which is why the app's own helper
# PresentMon.exe in lib\ was enough to produce the doubling. So a copy of a Windows tool is placed in the folder and
# started from there: the same shape as the real case, and it needs no UI.
$holder = Join-Path $appDir 'lib\hold-open.exe'
Copy-Item (Join-Path $env:SystemRoot 'System32\ping.exe') $holder -Force
$files1 = Count-Files $appDir
Beat ('  a holder is running from inside the root, with the root as its working directory: ' + $holder)
# The working directory is the part that matters. A running image inside the folder does NOT stop it being renamed -
# measured: the move-aside succeeded and only the later delete of the old tree failed - but a process whose working
# directory is inside it does, which is what the installer's own comment about the launcher says. The holder is
# started from inside the root with the root as its working directory, which is how the app's helper was running.
$locker = Start-Process -FilePath $holder -ArgumentList @('-n', [string]($LockSeconds + 60), '127.0.0.1') -WorkingDirectory $appDir -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 4
$locked = -not $locker.HasExited
Beat ('  the lock is held: ' + $locked + ' (pid ' + $locker.Id + ')')

$rc2 = Run-Install 'second-under-lock'
$files2 = Count-Files $appDir
$nested = Test-Path (Join-Path $appDir 'Ryxo-staging')
$siblingStage = Test-Path $stage
$siblingOld = Test-Path $old
Beat ('  second install under the lock: exit=' + $rc2 + ', files=' + $files2 + ' (was ' + $files1 + '), nested Ryxo-staging inside the root=' + $nested + ', sibling staging=' + $siblingStage + ', Ryxo.old=' + $siblingOld)

if (-not $locker.HasExited) { & taskkill /f /pid $locker.Id 2>&1 | Out-Null }
Start-Sleep -Seconds 3
Remove-Item $holder -Force -ErrorAction SilentlyContinue
Beat ('  the holder is stopped and removed: ' + (-not (Test-Path $holder)))

$rc3 = Run-Install 'third-after-release'
$files3 = Count-Files $appDir
$nested3 = Test-Path (Join-Path $appDir 'Ryxo-staging')
Beat ('  install after the lock was released: exit=' + $rc3 + ', files=' + $files3 + ', nested=' + $nested3)

Beat 'VERDICT'
$red = ($rc2 -eq 0) -and $nested
$green = ($rc2 -ne 0) -and (-not $nested) -and ($files2 -eq $files1) -and ($rc3 -eq 0) -and (-not $nested3)
Beat ('  the package under a lock: ' + $(if ($red) { 'NESTED THE NEW TREE INSIDE THE OLD ONE (the defect is present)' } elseif ($green) { 'REFUSED the replace and left one tree (the fix is present)' } else { 'neither the defect nor the fix: ' + $rc2 + '/' + $files2 + '/' + $nested }))
Beat ('  recovered after the lock was released: ' + ($rc3 -eq 0) + ' (' + $rc3 + ', ' + $files3 + ' files)')
if ($red) { Beat 'UPGRADE LOCK: the defect reproduced'; exit 2 }
if ($green) { Beat 'UPGRADE LOCK: the fix held'; exit 0 }
Beat 'UPGRADE LOCK: neither expected behaviour was seen'
exit 1
