<#
  A first start of a copy that carries mark-of-the-web, watched while it happens.

  Twice now the plain version of this test hung until the job's time limit and left no picture, so the cause was
  invisible. This one never waits on the launch: the launch runs in its own child process, which may block on
  anything it likes, while this script keeps taking a screenshot every few seconds and listing every window on the
  desktop with its title and class. If a prompt is up, it is in the pictures and in the list, with the text inside it.

  Then it removes the mark (Unblock-File on the whole tree) and repeats the start on the same bytes, so the two
  runs differ in one thing only: whether the files carry the mark a browser download leaves behind.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$OutDir,
  [int]$IntervalSeconds = 10,
  [int]$TotalSeconds = 150,
  [int]$ControlSeconds = 90
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$env:JAVA_TOOL_OPTIONS = '-Dprism.order=sw'
. (Join-Path $PSScriptRoot 'diag-lib.ps1')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$result = [ordered]@{ root = $Root; interval_seconds = $IntervalSeconds; mark_of_the_web = @(); ticks = @(); control = @() }
$heart = Join-Path $OutDir 'heartbeat.txt'
function Beat([string]$m) { Say $m; Add-Content -Path $heart -Value ("[{0}] {1}" -f (Now), $m) }

Beat "root [$Root]; exists $(Test-Path $Root); launcher present $(Test-Path (Join-Path $Root 'Ryxo.cmd'))"

# The mark a browser download leaves: a Zone.Identifier stream with ZoneId=3 on each file the start touches.
$zone = "`r`n[ZoneTransfer]`r`nZoneId=3`r`n"
foreach ($rel in @('Ryxo.cmd', 'bin\ryxo.bat', 'runtime\bin\java.exe')) {
  $p = Join-Path $Root $rel
  if (Test-Path $p) {
    Set-Content -Path $p -Stream 'Zone.Identifier' -Value $zone -ErrorAction SilentlyContinue
    $sid = Get-Item $p -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue
    $val = if ($sid) { ($sid | ForEach-Object { $_.Stream }) -join ',' } else { 'none' }
    $line = "$rel : stream " + $(if ($sid) { 'present' } else { 'MISSING' })
    $result.mark_of_the_web += $line
    Beat "mark on $line"
  } else {
    Beat "mark skipped, no such file: $rel"
  }
}

# The launch, in its own process: whatever it blocks on, this script keeps watching.
$child = Join-Path $OutDir 'launch-child.ps1'
@"
Start-Process -FilePath '$Root\Ryxo.cmd' -WorkingDirectory '$Root'
Start-Sleep -Seconds 600
"@ | Set-Content -Path $child -Encoding UTF8

Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
foreach ($lg in @((Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'), (Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'))) {
  Remove-Item $lg -Force -ErrorAction SilentlyContinue
}

Beat 'starting the marked copy in a child process'
$t0 = Get-Date
$launcher = Start-Process pwsh -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $child -PassThru -WindowStyle Hidden
Beat "child launcher pid $($launcher.Id)"

$n = [int][math]::Floor($TotalSeconds / $IntervalSeconds)
for ($i = 1; $i -le $n; $i++) {
  Start-Sleep -Seconds $IntervalSeconds
  $el = ((Get-Date) - $t0).TotalSeconds
  $w = Get-RyxoWindow
  $dlg = @([DW]::DialogHandles()).Count
  Beat ("tick {0} at {1:N0} s: ryxo window {2}; dialogs {3}; child alive {4}" -f $i, $el, $(if ($w) { 'yes' } else { 'no' }), $dlg, (-not $launcher.HasExited))
  $shot = Save-Screen $OutDir ("motw-t{0:d2}.png" -f $i)
  $rep = Get-WindowReport
  $rep | Set-Content -Path (Join-Path $OutDir ("motw-t{0:d2}-windows.txt" -f $i)) -Encoding UTF8
  $result.ticks += [ordered]@{ tick = $i; seconds = [math]::Round($el); ryxo_window = [string]$w; dialogs = $dlg; child_alive = (-not $launcher.HasExited); screenshot = $shot; windows = $rep }
  # A window titled Ryxo with a real rectangle means the start got through; no need to watch longer.
  if ($w -and $w -match 'vis=True') { Beat "the app window is visible at tick $i; stopping the watch early"; break }
}

Beat "watch ended after $([math]::Round(((Get-Date) - $t0).TotalSeconds)) s; child alive: $(-not $launcher.HasExited)"

# The launcher's own record of the command it ran, and the app's log, copied out verbatim.
foreach ($lg in @(Get-LauncherLog $Root)) {
  $name = 'motw-' + (Split-Path $lg -Leaf) + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.txt'
  Copy-Item $lg (Join-Path $OutDir $name) -Force -ErrorAction SilentlyContinue
  Beat "launcher log from [$lg]:"
  Get-Content $lg -ErrorAction SilentlyContinue | ForEach-Object { Beat ('  ' + $_) }
}
$app = Get-RyxoLogLines
Beat "app log lines: $($app.Count)"
$app | Select-Object -Last 20 | ForEach-Object { Beat ('  ' + $_) }

# Stop whatever the marked start left running, then the control: the same bytes with the mark removed.
Stop-Process -Id $launcher.Id -Force -ErrorAction SilentlyContinue
Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
$dismissed = Close-Dialogs 'the control start'
Beat "dialogs dismissed before the control: $dismissed"

Beat 'removing the mark from the whole tree (Unblock-File)'
Get-ChildItem $Root -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
$left = 0
foreach ($rel in @('Ryxo.cmd', 'bin\ryxo.bat', 'runtime\bin\java.exe')) {
  $p = Join-Path $Root $rel
  if (Test-Path $p) { if (Get-Item $p -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue) { $left++ } }
}
Beat "files still carrying a mark after Unblock-File: $left"

foreach ($lg in @((Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'), (Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'))) {
  Remove-Item $lg -Force -ErrorAction SilentlyContinue
}
$c0 = Get-Date
$c = Start-Process pwsh -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $child -PassThru -WindowStyle Hidden
$cn = [int][math]::Floor($ControlSeconds / $IntervalSeconds)
for ($i = 1; $i -le $cn; $i++) {
  Start-Sleep -Seconds $IntervalSeconds
  $el = ((Get-Date) - $c0).TotalSeconds
  $w = Get-RyxoWindow
  Beat ("control tick {0} at {1:N0} s: ryxo window {2}; dialogs {3}; child alive {4}" -f $i, $el, $(if ($w) { 'yes' } else { 'no' }), @([DW]::DialogHandles()).Count, (-not $c.HasExited))
  $shot = Save-Screen $OutDir ("control-t{0:d2}.png" -f $i)
  $rep = Get-WindowReport
  $rep | Set-Content -Path (Join-Path $OutDir ("control-t{0:d2}-windows.txt" -f $i)) -Encoding UTF8
  $result.control += [ordered]@{ tick = $i; seconds = [math]::Round($el); ryxo_window = [string]$w; child_alive = (-not $c.HasExited); screenshot = $shot }
  if ($w) { Beat "control: the app window exists at tick $i"; break }
}
$capp = Get-RyxoLogLines
$cstarted = @($capp | Where-Object { $_ -match 'starting on' }).Count
$cshown = @($capp | Where-Object { $_ -match 'window shown' }).Count
Beat "control: app log 'starting on' lines $cstarted, 'window shown' lines $cshown"
foreach ($lg in @(Get-LauncherLog $Root)) {
  $name = 'control-' + (Split-Path $lg -Leaf) + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.txt'
  Copy-Item $lg (Join-Path $OutDir $name) -Force -ErrorAction SilentlyContinue
  Beat "control launcher log from [$lg]:"
  Get-Content $lg -ErrorAction SilentlyContinue | ForEach-Object { Beat ('  ' + $_) }
}
Stop-Process -Id $c.Id -Force -ErrorAction SilentlyContinue
Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

$result | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir 'motw-watch.json') -Encoding UTF8
Beat 'done'
exit 0
