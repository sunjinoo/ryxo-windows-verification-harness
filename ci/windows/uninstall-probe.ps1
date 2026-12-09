<#
The uninstaller says it cannot put a working copy in %APPDATA%\Ryxo. This script installs the package, then reads that
folder before and after a failed uninstall attempt, checks whether a plain copy into it works at all with nothing
suppressed, prints the environment the uninstall sees, and prints the whole setup log from that attempt.
Every line is a reading.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'probe.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

function Show-Text([string]$path, [string]$label) {
  if (-not (Test-Path $path)) { Beat ('  ' + $label + ': no file at ' + $path); return }
  $raw = Get-Content $path -Raw
  if ($null -eq $raw) { $raw = '' }
  $clean = $raw -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
  Beat ('  ' + $label + ':')
  $clean -split '\r?\n' | ForEach-Object { Beat ('    ' + $_) }
}

function List-Folder([string]$path, [string]$label) {
  Beat ($label + ': ' + $path)
  if (-not (Test-Path $path)) { Beat '  the folder does not exist'; return }
  $items = @(Get-ChildItem $path -ErrorAction SilentlyContinue)
  Beat ('  ' + $items.Count + ' entries:')
  foreach ($i in $items) {
    $kind = 'file'
    if ($i.PSIsContainer) { $kind = 'dir ' }
    Beat ('    ' + $kind + ' ' + $i.Name + '  ' + $i.Length + ' bytes  ' + $i.LastWriteTime.ToString('HH:mm:ss.fff'))
  }
}

$cfg = Join-Path $env:APPDATA 'Ryxo'
$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$setup = Join-Path $Root 'Setup.cmd'
$setupLog = Join-Path $env:TEMP 'ryxo-setup.log'

Beat '0: the package and the machine'
Beat ('  package root: ' + $Root)
$setupBytes = 0
if (Test-Path $setup) { $setupBytes = (Get-Item $setup).Length }
Beat ('  Setup.cmd present: ' + (Test-Path $setup) + ', ' + $setupBytes + ' bytes')
List-Folder $cfg 'settings folder before anything'

Beat '1: installing, so there is something to uninstall'
$iout = Join-Path $OutDir 'install-output.txt'
$ierr = Join-Path $OutDir 'install-error.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install lite /quiet')) -RedirectStandardOutput $iout -RedirectStandardError $ierr -PassThru -NoNewWindow
$done = $p.WaitForExit(300000)
Beat ('  install exited: ' + $done + ', exit code ' + $(if ($done) { $p.ExitCode } else { 'still running' }))
Beat ('  install folder exists: ' + (Test-Path $appDir) + ', Ryxo.cmd in it: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
List-Folder $cfg 'settings folder after the install'

Beat '2: the environment the uninstall sees, read the way the harness runs it'
$eout = Join-Path $OutDir 'env-output.txt'
$eerr = Join-Path $OutDir 'env-error.txt'
$envCmd = 'echo APPDATA=[%APPDATA%] & echo USERPROFILE=[%USERPROFILE%] & echo TEMP=[%TEMP%] & echo CD=[%CD%] & echo whoami: & whoami & echo test > "%APPDATA%\Ryxo\write-test.txt" & echo write exit: %ERRORLEVEL% & dir "%APPDATA%\Ryxo\write-test.txt" & del "%APPDATA%\Ryxo\write-test.txt" & echo delete exit: %ERRORLEVEL%'
$ep = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $envCmd) -RedirectStandardOutput $eout -RedirectStandardError $eerr -PassThru -NoNewWindow
$null = $ep.WaitForExit(60000)
Beat ('  the environment probe exited: ' + $ep.ExitCode)
Show-Text $eout 'what the environment probe printed'
Show-Text $eerr 'its error stream'

Beat '3: a plain copy of the package Setup.cmd into that folder, nothing suppressed'
$cout = Join-Path $OutDir 'copy-output.txt'
$cerr = Join-Path $OutDir 'copy-error.txt'
$dst = Join-Path $cfg 'probe-copy.cmd'
if (Test-Path $dst) { Remove-Item $dst -Force -ErrorAction SilentlyContinue }
$copyCmd = 'copy /y "' + $setup + '" "' + $dst + '" & echo copy exit: %ERRORLEVEL% & if exist "' + $dst + '" (echo the file is there & dir "' + $dst + '") else (echo the file is NOT there)'
$cp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $copyCmd) -RedirectStandardOutput $cout -RedirectStandardError $cerr -PassThru -NoNewWindow
$null = $cp.WaitForExit(60000)
Beat ('  the copy command exited: ' + $cp.ExitCode)
Show-Text $cout 'what the copy printed'
Show-Text $cerr 'its error stream'
if (Test-Path $dst) {
  Beat ('  probe-copy.cmd exists: True, ' + (Get-Item $dst).Length + ' bytes')
  Remove-Item $dst -Force -ErrorAction SilentlyContinue
  Beat ('  deleted it again, gone now: ' + (-not (Test-Path $dst)))
} else {
  Beat '  probe-copy.cmd exists: False'
}
List-Folder $cfg 'settings folder after the copy probe'

Beat '4: the uninstall, run the way Add or remove programs runs it, nothing filtered'
if (Test-Path $setupLog) { Remove-Item $setupLog -Force -ErrorAction SilentlyContinue }
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ryxo'
$u = $null
if (Test-Path $key) { $u = Get-ItemProperty $key -ErrorAction SilentlyContinue }
$us = ''
if ($u) {
  Beat ('  UninstallString: ' + $u.UninstallString)
  $us = [string]$u.UninstallString
} else {
  Beat '  no Add or remove entry, so the package Setup.cmd is run instead'
  $us = '"' + $setup + '" /uninstall /quiet'
}
$uout = Join-Path $OutDir 'uninstall-output.txt'
$uerr = Join-Path $OutDir 'uninstall-error.txt'
$up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $us) -RedirectStandardOutput $uout -RedirectStandardError $uerr -PassThru -NoNewWindow
$udone = $up.WaitForExit(300000)
Beat ('  the uninstall exited: ' + $udone + ', exit code ' + $(if ($udone) { $up.ExitCode } else { 'still running' }))
Show-Text $uout 'what the uninstall printed'
Show-Text $uerr 'its error stream'
List-Folder $cfg 'settings folder after the uninstall attempt'
Beat ('  install folder still there: ' + (Test-Path $appDir))
if (Test-Path $appDir) {
  Beat ('  it holds ' + @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count + ' files')
}
Beat ('  the temp folder [' + $env:TEMP + '] holds these uninstall copies:')
$tempCopies = @(Get-ChildItem $env:TEMP -Filter 'ryxo-uninstall-*' -ErrorAction SilentlyContinue)
if ($tempCopies.Count -gt 0) {
  foreach ($t in $tempCopies) { Beat ('    ' + $t.Name + '  ' + $t.Length + ' bytes  ' + $t.LastWriteTime.ToString('HH:mm:ss.fff')) }
} else {
  Beat '    none'
}

Beat '4b: the same plain copy again, now that the folder exists'
if (Test-Path $cfg) {
  $dst2 = Join-Path $cfg 'probe-copy-2.cmd'
  $cout2 = Join-Path $OutDir 'copy2-output.txt'
  $cerr2 = Join-Path $OutDir 'copy2-error.txt'
  $copyCmd2 = 'copy /y "' + $setup + '" "' + $dst2 + '" & echo copy exit: %ERRORLEVEL% & if exist "' + $dst2 + '" (echo the file is there & dir "' + $dst2 + '") else (echo the file is NOT there)'
  $cp2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $copyCmd2) -RedirectStandardOutput $cout2 -RedirectStandardError $cerr2 -PassThru -NoNewWindow
  $null = $cp2.WaitForExit(60000)
  Beat ('  the second copy exited: ' + $cp2.ExitCode)
  Show-Text $cout2 'what the second copy printed'
  Show-Text $cerr2 'its error stream'
  if (Test-Path $dst2) {
    Beat ('  probe-copy-2.cmd exists: True, ' + (Get-Item $dst2).Length + ' bytes')
    Remove-Item $dst2 -Force -ErrorAction SilentlyContinue
  } else {
    Beat '  probe-copy-2.cmd exists: False'
  }
} else {
  Beat ('  the folder still does not exist at ' + $cfg)
}
List-Folder $cfg 'settings folder at the very end'

Beat '5: the whole setup log from that uninstall, not a tail'
if (Test-Path $setupLog) {
  Beat ('  [' + $setupLog + '] ' + (Get-Item $setupLog).Length + ' bytes, verbatim:')
  Get-Content $setupLog | ForEach-Object { Beat ('    ' + $_) }
  Copy-Item $setupLog (Join-Path $OutDir 'ryxo-setup-after-uninstall.log') -Force -ErrorAction SilentlyContinue
} else {
  Beat ('  no log at ' + $setupLog)
}
Beat 'done'
