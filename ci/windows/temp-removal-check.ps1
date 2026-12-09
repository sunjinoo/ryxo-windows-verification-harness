<#
One removal path, and the user TEMP folder read before and after it.

The .30 runs left ryxo-uninstall-launcher.cmd (51903 bytes) in %TEMP% after every removal path. This script names
the exact paths in TEMP before the removal, runs the working copy in the settings folder on its own with the app
running, waits, and lists TEMP again. Every line is a reading; nothing is inferred.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-tempcheck.txt'
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

function TempList([string]$when) {
  $hits = @(Get-ChildItem -Path $env:TEMP -Filter 'ryxo*' -Force -ErrorAction SilentlyContinue)
  Beat ('  TEMP ryxo* ' + $when + ': ' + $hits.Count)
  foreach ($h in $hits) { Beat ('    ' + $h.FullName + '  ' + $h.Length + ' bytes  ' + $h.LastWriteTime.ToString('HH:mm:ss.fff')) }
  return $hits
}

Beat 'Y0: this machine and the package'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Beat ('  the user TEMP folder is: ' + $env:TEMP)

Beat 'Y1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    out: ' + $l) }
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$copy = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
Beat ('  install folder exists: ' + (Test-Path $inst) + '; the working copy in the settings folder: ' + (Test-Path $copy))
if (Test-Path $copy) { Beat ('  the working copy is ' + (Get-Item $copy).Length + ' bytes') }

Beat 'Y2: start the app the way a buyer does, so the removal has something to stop'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
if (Test-Path $lnk) { Start-Process -FilePath $lnk | Out-Null }
$t = 0
while ($t -lt 60) {
  Start-Sleep -Seconds 1; $t = $t + 1
  $jw = @(Get-Process javaw, java -ErrorAction SilentlyContinue)
  if ($jw.Count -gt 0) { break }
}
Beat ('  javaw or java processes after ' + $t + ' s: ' + @(Get-Process javaw, java -ErrorAction SilentlyContinue).Count + ' (' + ((@(Get-Process javaw, java -ErrorAction SilentlyContinue) | ForEach-Object { $_.Id }) -join ',') + ')')
Start-Sleep -Seconds 3

Beat 'Y3: TEMP before the removal'
$before = TempList 'before'

Beat 'Y4: one removal path, the working copy in the settings folder run on its own'
$t0 = Get-Date
$uo = Join-Path $OutDir 'uninstall-out.txt'; $ue = Join-Path $OutDir 'uninstall-err.txt'
# cmd does the redirecting itself, into a file: a detached child that inherits a .NET pipe keeps Start-Process -Wait
# waiting long after the removal has finished, which is what ate two of these runs.
$inner = '""' + $copy + '" /uninstall /quiet /from-copy > "' + $uo + '" 2>&1"'
$up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $inner) -PassThru
$w = 0
while (-not $up.HasExited -and $w -lt 150) { Start-Sleep -Seconds 1; $w = $w + 1 }
$code = 'none, it is still running'
if ($up.HasExited) { $code = [string]$up.ExitCode }
Beat ('  it exited: ' + $up.HasExited + ', watched for ' + $w + ' s of a 150 s limit; exit code: ' + $code + '; total ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s')
if (-not $up.HasExited) { & taskkill /f /pid $up.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
foreach ($l in @(Get-Content $uo -ErrorAction SilentlyContinue | Select-Object -Last 12)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ue -ErrorAction SilentlyContinue | Select-Object -Last 4)) { Beat ('    err: ' + $l) }

Beat 'Y5: TEMP right after it returned'
$after = TempList 'right after'
Start-Sleep -Seconds 8
Beat 'Y6: TEMP eight seconds later'
$late = TempList 'eight seconds later'

Start-Sleep -Seconds 27
Beat 'Y6b: TEMP thirty-five seconds after the removal, to see whether a retry loop gets there'
$late2 = TempList 'thirty-five seconds later'
Beat ('  the launcher path thirty-five seconds later: ' + (Test-Path (Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd')))
Start-Sleep -Seconds 25
Beat 'Y6c: TEMP sixty seconds after the removal'
$late3 = TempList 'sixty seconds later'
Beat ('  the launcher path sixty seconds later: ' + (Test-Path (Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd')))

Beat 'Y7: what the removal left'
Beat ('  install folder gone: ' + (-not (Test-Path $inst)))
Beat ('  the working copy gone: ' + (-not (Test-Path $copy)))
Beat ('  java or javaw processes left: ' + @(Get-Process javaw, java -ErrorAction SilentlyContinue).Count)
$launcher = Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd'
Beat ('  the exact path this check is about: ' + $launcher)
Beat ('  that path right after the removal: ' + (Test-Path $launcher))
Beat ('  that path eight seconds later: ' + (Test-Path $launcher))
Beat ('  TEMP entries named ryxo* at the end: ' + $late.Count)
foreach ($h in $late) { Beat ('    still there: ' + $h.FullName + '  ' + $h.Length + ' bytes') }
Beat 'done'
