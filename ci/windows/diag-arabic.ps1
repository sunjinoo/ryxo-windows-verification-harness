<#
  Why does a first start from a folder with Arabic characters fail, when the same tree starts from an ASCII folder?

  Everything here is observation, in this order:
    A. the start the way a buyer makes it, from the Arabic path, with a screenshot every 15 s and every window listed
    B. what the launcher wrote: launcher.log holds the exact command line it ran, so that is read out verbatim
    C. the text inside the message box the launcher showed
    D. the runtime on its own, from that folder: java.exe -version, which needs no class path and no app
    E. the console launcher bin\ryxo.bat, whose output is on screen and therefore capturable: this is where a runtime
       that dies before it can log anything says why
    F. the same tokens handed to the runtime straight from PowerShell, which passes them as Unicode: if this starts
       and E does not, the fault is in the launcher's own handover, not in the runtime or the path
    G. the control: the same tree copied to an ASCII folder and started the same way
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$ControlRoot,
  [Parameter(Mandatory = $true)][string]$OutDir,
  [int]$StartSeconds = 150,
  [int]$BatSeconds = 90,
  [int]$DirectSeconds = 60,
  [int]$ControlSeconds = 90,
  [int]$JunctionSeconds = 90
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$env:JAVA_TOOL_OPTIONS = '-Dprism.order=sw'
. (Join-Path $PSScriptRoot 'diag-lib.ps1')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$R = [ordered]@{}
$heart = Join-Path $OutDir 'heartbeat.txt'
function Beat([string]$m) { Say $m; Add-Content -Path $heart -Value ("[{0}] {1}" -f (Now), $m) }

# ---------- the ground facts about the path itself ----------
$R.root = $Root
$R.root_exists = Test-Path $Root
$R.launcher_present = Test-Path (Join-Path $Root 'Ryxo.cmd')
$R.root_char_codes = (($Root.ToCharArray() | ForEach-Object { [int]$_ }) -join ',')
$R.root_is_non_ascii = ([bool]($Root.ToCharArray() | Where-Object { [int]$_ -gt 127 }))
$R.console_output_encoding = [Console]::OutputEncoding.CodePage
$R.default_encoding = [System.Text.Encoding]::Default.CodePage
$R.current_culture = [System.Globalization.CultureInfo]::CurrentCulture.Name
$chcp = (& cmd /c chcp) 2>&1
$R.chcp = ($chcp -join ' ')
$R.files_in_tree = @(Get-ChildItem $Root -Recurse -File -ErrorAction SilentlyContinue).Count
Beat "path [$Root] exists $($R.root_exists), non-ASCII $($R.root_is_non_ascii), files $($R.files_in_tree), chcp [$($R.chcp)], console cp $($R.console_output_encoding), default cp $($R.default_encoding)"

function Clear-Logs {
  foreach ($lg in @((Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'), (Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'), (Join-Path $Root 'data\logs\launcher.log'), (Join-Path $Root 'data\logs\ryxo.log'))) {
    Remove-Item $lg -Force -ErrorAction SilentlyContinue
  }
  Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
}

# Copies every launcher log and the app log out, and prints them.
function Save-Logs([string]$prefix, [string]$rootForLogs) {
  $saved = @()
  foreach ($lg in @(Get-LauncherLog $rootForLogs)) {
    $name = "$prefix-" + (Split-Path $lg -Leaf) + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.txt'
    Copy-Item $lg (Join-Path $OutDir $name) -Force -ErrorAction SilentlyContinue
    Beat "$prefix launcher log [$lg]:"
    Get-Content $lg -ErrorAction SilentlyContinue | ForEach-Object { Beat ('  ' + $_) }
    $saved += $name
  }
  if ($saved.Count -eq 0) { Beat "${prefix}: NO launcher log anywhere (looked in %APPDATA%\Ryxo\logs, data\logs, and the root)" }
  $appDirs = @((Join-Path $env:APPDATA 'Ryxo\logs'), (Join-Path $rootForLogs 'data\logs'))
  $any = $false
  foreach ($d in $appDirs) {
    $f = Join-Path $d 'ryxo.log'
    if (Test-Path $f) {
      $any = $true
      $name = "$prefix-ryxo.log.txt"
      Copy-Item $f (Join-Path $OutDir $name) -Force -ErrorAction SilentlyContinue
      Beat "$prefix app log [$f], last 15 lines:"
      Get-Content $f -ErrorAction SilentlyContinue | Select-Object -Last 15 | ForEach-Object { Beat ('  ' + $_) }
    }
  }
  if (-not $any) { Beat "${prefix}: no app log at all" }
  return $saved
}

# Starts the buyer's launcher in a child process and watches; never blocks on the launch itself.
function Watch-Start([string]$root, [string]$tag, [int]$seconds, [int]$every = 15) {
  $child = Join-Path $OutDir "launch-$tag.ps1"
  @"
Start-Process -FilePath '$root\Ryxo.cmd' -WorkingDirectory '$root'
Start-Sleep -Seconds 600
"@ | Set-Content -Path $child -Encoding UTF8
  $t0 = Get-Date
  $p = Start-Process pwsh -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $child -PassThru -WindowStyle Hidden
  $ticks = @()
  $n = [int][math]::Floor($seconds / $every)
  for ($i = 1; $i -le $n; $i++) {
    Start-Sleep -Seconds $every
    $el = ((Get-Date) - $t0).TotalSeconds
    $w = Get-RyxoWindow
    $dlg = @([DW]::DialogHandles())
    Beat ("$tag tick {0} at {1:N0} s: ryxo window {2}; dialogs {3}; child alive {4}" -f $i, $el, $(if ($w) { 'yes' } else { 'no' }), $dlg.Count, (-not $p.HasExited))
    $shot = Save-Screen $OutDir ("$tag-t{0:d2}.png" -f $i)
    $rep = Get-WindowReport
    $rep | Set-Content -Path (Join-Path $OutDir ("$tag-t{0:d2}-windows.txt" -f $i)) -Encoding UTF8
    $ticks += [ordered]@{ tick = $i; seconds = [math]::Round($el); ryxo_window = [string]$w; dialogs = $dlg.Count; child_alive = (-not $p.HasExited); screenshot = $shot }
    if ($dlg.Count -gt 0) { $rep | ForEach-Object { Beat ('  ' + $_) } }
    if ($w -and $w -match 'vis=True') { Beat "${tag}: a visible app window at tick $i"; break }
  }
  Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  return $ticks
}

# ---------- A. the start a buyer makes, twice in a row ----------
# The second start is the one that used to break: the junction from the first start is still there, and removing it
# prompted PowerShell in NonInteractive mode. Both starts are watched and both leave their own record.
function Get-PublicDir {
  $pub = $env:PUBLIC
  if (-not $pub) { $pub = (Join-Path $env:SystemDrive 'Users\Public') }
  return $pub
}
function Report-PublicJunctions([string]$label) {
  $pub = Get-PublicDir
  $rows = @()
  foreach ($d in @(Get-ChildItem -LiteralPath $pub -Filter 'RyxoRun-*' -ErrorAction SilentlyContinue)) {
    $tgt = ''
    if ($d.PSObject.Properties['LinkTarget']) { $tgt = [string]$d.LinkTarget } else { $tgt = [string]$d.Target }
    $resolves = Test-Path -LiteralPath (Join-Path $d.FullName 'runtime\bin\javaw.exe')
    $row = ("{0} -> [{1}]; resolves to the Arabic package: {2}" -f $d.FullName, $tgt, $resolves)
    $rows += $row
    Beat ('    ' + $row)
  }
  if ($rows.Count -eq 0) { Beat "    no RyxoRun-* entries in [$pub]" }
  return $rows
}
function Read-LaunchDebug([string]$label) {
  $f = Join-Path (Get-PublicDir) 'ryxo-launch-debug.txt'
  if (Test-Path $f) {
    Copy-Item $f (Join-Path $OutDir ("launch-debug-{0}.txt" -f $label)) -Force -ErrorAction SilentlyContinue
    $c = @(Get-Content $f -ErrorAction SilentlyContinue)
    Beat "    $label launch debug [$f], verbatim:"
    $c | ForEach-Object { Beat ('      ' + $_) }
    return $c
  }
  Beat "    ${label}: no ryxo-launch-debug.txt in [$(Get-PublicDir)]"
  return @()
}

$repA = @()
for ($n = 1; $n -le 2; $n++) {
  Clear-Logs
  Beat "A${n}: starting Ryxo.cmd from the Arabic path, as a double-click does (start $n of 2)"
  $ticks = Watch-Start $Root ("arabic{0}" -f $n) $StartSeconds
  $R["start{0}_ticks" -f $n] = $ticks
  $w = Get-RyxoWindow
  $R["start{0}_window" -f $n] = [string]$w
  $R["start{0}_dialogs" -f $n] = @([DW]::DialogHandles()).Count
  Save-Screen $OutDir ("arabic{0}-after.png" -f $n) | Out-Null
  $repA = Get-WindowReport
  $repA | Set-Content -Path (Join-Path $OutDir ("arabic{0}-windows-after.txt" -f $n)) -Encoding UTF8
  $repA | ForEach-Object { Beat ('  ' + $_) }
  $R["start{0}_launch_debug" -f $n] = Read-LaunchDebug ("start{0}" -f $n)
  $R["start{0}_junctions" -f $n] = Report-PublicJunctions ("start{0}" -f $n)
  $R["start{0}_launcher_logs" -f $n] = Save-Logs ("arabic{0}" -f $n) $Root
}
$R.start_ticks = $R['start1_ticks']
$R.start_window = $R['start1_window']
$R.start_dialogs = $R['start1_dialogs']

# ---------- B and C: what the launcher wrote, and what the box said ----------
Beat 'B: the launcher record'
$R.launcher_logs = Save-Logs 'arabic' $Root
$R.dialog_text = @($repA | Where-Object { $_ -match '::' -or $_ -match 'dialog handle' })
Beat 'C: the message box text is in the lines above (Static :: ... and Button :: ...)'

Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
$R.dialogs_dismissed = Close-Dialogs 'the runtime checks'

# ---------- D. the runtime on its own ----------
Beat 'D: java.exe -version from the Arabic folder'
$java = Join-Path $Root 'runtime\bin\java.exe'
$R.java_present = Test-Path $java
if ($R.java_present) {
  Push-Location $Root
  try {
    $o = (& $java -version) 2>&1
    $R.java_version_exit = $LASTEXITCODE
    $R.java_version_output = ($o | ForEach-Object { $_.ToString() })
  } catch {
    $R.java_version_error = $_.ToString()
  } finally { Pop-Location }
  Beat "  exit $($R.java_version_exit): $($R.java_version_output -join ' | ')"
} else { Beat "  runtime missing at [$java]" }

# ---------- D2. the same runtime, started from an ASCII working directory ----------
# The runtime fails on its own, from the Arabic folder, with no launcher and no arguments. This asks which of the two
# paths involved is the one that breaks it: the exe's own path, or the folder it is started in. Nothing but the
# working directory changes here: same java.exe, same -version, same Arabic folder on disk.
Beat 'D2: the Arabic folder''s own java.exe -version, with the process working directory set to C:\'
if ($R.java_present) {
  $cwdOut = Join-Path $OutDir 'cwd-ascii-stdout.txt'
  $cwdErr = Join-Path $OutDir 'cwd-ascii-stderr.txt'
  $R.cwd_ascii_workdir = 'C:\'
  $p2 = Start-Process -FilePath $java -ArgumentList '-version' -WorkingDirectory 'C:\' -PassThru -WindowStyle Hidden -RedirectStandardOutput $cwdOut -RedirectStandardError $cwdErr
  $null = $p2.WaitForExit(60000)
  Start-Sleep -Seconds 1
  $R.cwd_ascii_exit = $p2.ExitCode
  $R.cwd_ascii_stdout = @(Get-Content $cwdOut -ErrorAction SilentlyContinue)
  $R.cwd_ascii_stderr = @(Get-Content $cwdErr -ErrorAction SilentlyContinue)
  Beat "  working directory given: C:\; exit $($R.cwd_ascii_exit)"
  Beat "  stdout [$($R.cwd_ascii_stdout -join ' | ')]"
  Beat "  stderr [$($R.cwd_ascii_stderr -join ' | ')]"
} else { Beat '  no runtime to run' }

# What the volume answers when the folder is asked for its short name, which is what the launcher's short-form route
# depends on. Empty means the volume has short names switched off and that route has nothing to work with.
try {
  $fso = New-Object -ComObject Scripting.FileSystemObject
  $R.root_short_path = [string]$fso.GetFolder($Root).ShortPath
  $R.root_long_path = [string]$fso.GetFolder($Root).Path
} catch { $R.root_short_path_error = $_.ToString() }
Beat "  short name for [$Root]: [$($R.root_short_path)] (long path [$($R.root_long_path)])"

# ---------- E. the console launcher, whose output can be captured ----------
Beat 'E: bin\ryxo.bat with its output on screen, captured to a file'
$bat = Join-Path $Root 'bin\ryxo.bat'
$R.bat_present = Test-Path $bat
if ($R.bat_present) {
  $outFile = Join-Path $OutDir 'bat-output.txt'
  $exitFile = Join-Path $OutDir 'bat-exit.txt'
  # The wrapper file carries no Arabic text of its own: the folder arrives as an argument on the command line, which
  # Windows passes as Unicode, so nothing here depends on a batch file's code page.
  $wrap = Join-Path $OutDir 'run-bat.cmd'
  @"
@echo off
call "%~1" > "%~2" 2>&1 < NUL
echo %ERRORLEVEL% > "%~3"
"@ | Set-Content -Path $wrap -Encoding ASCII
  $bp = Start-Process cmd -ArgumentList '/c', "`"$wrap`" `"$bat`" `"$outFile`" `"$exitFile`"" -PassThru -WindowStyle Hidden
  $done = $bp.WaitForExit($BatSeconds * 1000)
  Beat "  the bat run finished on its own: $done"
  if (-not $done) { Beat '  it did not return, so the app may be running: stopping it'; Stop-Process -Id $bp.Id -Force -ErrorAction SilentlyContinue }
  Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 1
  if (Test-Path $outFile) {
    $oem = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $R.bat_output = @(($oem.GetString([System.IO.File]::ReadAllBytes($outFile))) -split "`r?`n")
    Copy-Item $outFile (Join-Path $OutDir 'bat-output.txt') -Force
    Beat "  bat output ($($R.bat_output.Count) lines):"
    $R.bat_output | Select-Object -First 40 | ForEach-Object { Beat ('    ' + $_) }
  } else { Beat '  the bat wrote no output file at all' }
  if (Test-Path $exitFile) { $R.bat_exit = (Get-Content $exitFile | Select-Object -First 1); Beat "  bat exit code: $($R.bat_exit)" }
  $R.bat_launcher_logs = Save-Logs 'bat' $Root
}

# ---------- F. the same tokens handed over from PowerShell, as Unicode ----------
Beat 'F: the runtime started from PowerShell with the same tokens (PowerShell passes them as Unicode)'
if ($R.java_present) {
  Clear-Logs
  $cp = $null
  # Start-Process joins the arguments with spaces and adds no quotes of its own, so the class path carries its own:
  # the Arabic folder has a space in it, and an unquoted -cp value would arrive as two tokens.
  $args2 = @('-Dfile.encoding=UTF-8', '-cp', ('"' + (Join-Path $Root 'lib\*') + '"'), 'com.dsx.ui.Main')
  $jOut = Join-Path $OutDir 'direct-stdout.txt'
  $jErr = Join-Path $OutDir 'direct-stderr.txt'
  $jp = Start-Process -FilePath $java -ArgumentList $args2 -WorkingDirectory $Root -PassThru -WindowStyle Hidden -RedirectStandardOutput $jOut -RedirectStandardError $jErr
  $t0 = Get-Date
  $saw = $null
  for ($i = 1; $i -le [int][math]::Floor($DirectSeconds / 10); $i++) {
    Start-Sleep -Seconds 10
    $w = Get-RyxoWindow
    Beat ("  direct tick {0} at {1:N0} s: ryxo window {2}; java alive {3}" -f $i, ((Get-Date) - $t0).TotalSeconds, $(if ($w) { 'yes' } else { 'no' }), (-not $jp.HasExited))
    if ($w) { $saw = $w; Save-Screen $OutDir ("direct-t{0:d2}.png" -f $i) | Out-Null; break }
    if ($jp.HasExited) { break }
  }
  $R.direct_window = $saw
  $R.direct_exit = if ($jp.HasExited) { $jp.ExitCode } else { 'still running' }
  Beat "  direct: window [$saw]; exit $($R.direct_exit)"
  foreach ($f in @($jOut, $jErr)) {
    if (Test-Path $f) {
      $txt = @(Get-Content $f -ErrorAction SilentlyContinue)
      Beat "  $(Split-Path $f -Leaf) ($($txt.Count) lines):"
      $txt | Select-Object -First 20 | ForEach-Object { Beat ('    ' + $_) }
    }
  }
  $R.direct_stdout = if (Test-Path $jOut) { @(Get-Content $jOut -ErrorAction SilentlyContinue) } else { @() }
  $R.direct_stderr = if (Test-Path $jErr) { @(Get-Content $jErr -ErrorAction SilentlyContinue) } else { @() }
  $R.direct_launcher_logs = Save-Logs 'direct' $Root
  if (-not $jp.HasExited) { Stop-Process -Id $jp.Id -Force -ErrorAction SilentlyContinue }
  Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

# ---------- H. the launcher's own junction line, run by hand ----------
# The launcher on this head builds a junction through Windows PowerShell 5.1 and then sets its working directory to
# the junction. In the failing start there is no launcher.log at all and the box points at the line that sets the
# working directory. This runs the launcher's own command line itself, with the same interpreter, the same flags and
# the same script text, so "PowerShell refused" and "the command was malformed" stop looking alike.
Beat 'H: the launcher''s own junction command, run with the same Windows PowerShell 5.1 it uses'
$pub = $env:PUBLIC
if (-not $pub) { $pub = (Join-Path $env:SystemDrive 'Users\Public') }
$R.public_dir = $pub
$before = @(Get-ChildItem -LiteralPath $pub -Filter 'RyxoRun-*' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
$R.public_junctions_before = $before
Beat "  %PUBLIC% is [$pub]; RyxoRun-* entries before: $($before.Count)"
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$R.powershell51 = $ps51
$R.powershell51_exists = Test-Path $ps51
$target = $Root.TrimEnd('\')
$jscript = "`$t='" + $target + "'; `$h=0; foreach(`$c in `$t.ToCharArray()){`$h=(`$h*31+[int]`$c)%1000003}; " +
           "`$j=Join-Path '" + $pub + "' ('RyxoRun-' + `$h); " +
           "if (Test-Path -LiteralPath `$j) { Remove-Item -LiteralPath `$j -Force -ErrorAction SilentlyContinue }; " +
           "New-Item -ItemType Junction -Path `$j -Target `$t | Out-Null; Write-Output `$j"
$R.junction_command_text = $jscript
$jOut = Join-Path $OutDir 'ps51-stdout.txt'
$jErr = Join-Path $OutDir 'ps51-stderr.txt'
if ($R.powershell51_exists) {
  $jp = Start-Process -FilePath $ps51 -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', $jscript) -PassThru -WindowStyle Hidden -RedirectStandardOutput $jOut -RedirectStandardError $jErr
  $null = $jp.WaitForExit(90000)
  Start-Sleep -Seconds 1
  $R.ps51_exit = $jp.ExitCode
  $R.ps51_stdout = @(Get-Content $jOut -ErrorAction SilentlyContinue)
  $R.ps51_stderr = @(Get-Content $jErr -ErrorAction SilentlyContinue)
  Beat "  exit $($R.ps51_exit)"
  Beat "  stdout [$($R.ps51_stdout -join ' | ')]"
  Beat "  stderr [$($R.ps51_stderr -join ' | ')]"
} else { Beat "  no Windows PowerShell 5.1 at [$ps51]" }
$after = @(Get-ChildItem -LiteralPath $pub -Filter 'RyxoRun-*' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
$R.public_junctions_after = $after
$R.public_junction_count_after = $after.Count
Beat "  RyxoRun-* entries after: $($after.Count) [$($after -join ' | ')]"
foreach ($j in $after) {
  Beat ("  [$j] exists $(Test-Path -LiteralPath $j); runtime there: $(Test-Path -LiteralPath (Join-Path $j 'runtime\bin\javaw.exe'))")
}
$polOut = Join-Path $OutDir 'ps51-policy.txt'
try {
  $pp = Start-Process -FilePath $ps51 -ArgumentList @('-NoProfile', '-NonInteractive', '-Command', 'Get-ExecutionPolicy -List | Out-String') -PassThru -WindowStyle Hidden -RedirectStandardOutput $polOut -RedirectStandardError (Join-Path $OutDir 'ps51-policy-err.txt')
  $null = $pp.WaitForExit(60000)
  $R.ps51_policy = @(Get-Content $polOut -ErrorAction SilentlyContinue)
  Beat "  execution policy on that image: $($R.ps51_policy -join ' / ')"
} catch { $R.ps51_policy_error = $_.ToString() }

# ---------- G2. an ASCII junction in front of the same files ----------
# The runtime fails on its own, from the Arabic folder, with no launcher and no arguments. This asks whether an ASCII
# path in front of the same bytes is enough: a junction named in ASCII points at the Arabic folder, and every check
# runs again through the junction. If the runtime works there, the fix is a path the launcher or installer can lay
# down; if it fails there too, the folder name is not the whole story.
Beat 'G2: an ASCII junction to the Arabic folder, then java.exe -version and a start through it'
$junction = 'C:\ryxo-junction'
$jParent = Split-Path $Root -Parent
try {
  if (Test-Path $junction) { (Get-Item $junction).Delete() }
  New-Item -ItemType Junction -Path $junction -Target $jParent -ErrorAction Stop | Out-Null
  $R.junction_created = $true
} catch {
  $R.junction_created = $false
  $R.junction_error = $_.ToString()
}
$jRoot = Join-Path $junction (Split-Path $Root -Leaf)
$R.junction_root = $jRoot
Beat "  junction $junction -> [$jParent]; junction_created $($R.junction_created); root through it [$jRoot] exists $(Test-Path $jRoot)"
if ($R.junction_created -and (Test-Path $jRoot)) {
  $jjava = Join-Path $jRoot 'runtime\bin\java.exe'
  Push-Location $jRoot
  try {
    $jo = (& $jjava -version) 2>&1
    $R.junction_java_exit = $LASTEXITCODE
    $R.junction_java_output = ($jo | ForEach-Object { $_.ToString() })
  } catch { $R.junction_java_error = $_.ToString() } finally { Pop-Location }
  Beat "  java.exe -version through the junction: exit $($R.junction_java_exit): $($R.junction_java_output -join ' | ')"
  Clear-Logs
  $jt = Watch-Start $jRoot 'junction' $JunctionSeconds
  $R.junction_ticks = $jt
  $jw = Get-RyxoWindow
  $R.junction_window = [string]$jw
  Beat "  a window through the junction: $(if ($jw) { $jw } else { 'NONE' })"
  Save-Screen $OutDir 'junction-after.png' | Out-Null
  $R.junction_launcher_logs = Save-Logs 'junction' $jRoot
  Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  Close-Dialogs 'after the junction start' | Out-Null
} else { Beat '  no junction, so nothing was run through one' }

# ---------- G. the control: the same tree at an ASCII path ----------
Beat "G: the control, the same tree at [$ControlRoot]"
if (-not (Test-Path (Join-Path $ControlRoot 'Ryxo.cmd'))) {
  New-Item -ItemType Directory -Force -Path $ControlRoot | Out-Null
  Copy-Item (Join-Path $Root '*') $ControlRoot -Recurse -Force -ErrorAction SilentlyContinue
}
$R.control_root = $ControlRoot
$R.control_files = @(Get-ChildItem $ControlRoot -Recurse -File -ErrorAction SilentlyContinue).Count
Beat "  control tree has $($R.control_files) files"
Clear-Logs
$R.control_ticks = Watch-Start $ControlRoot 'control' $ControlSeconds
$R.control_window = Get-RyxoWindow
$R.control_launcher_logs = Save-Logs 'control' $ControlRoot
$repG = Get-WindowReport
$repG | Set-Content -Path (Join-Path $OutDir 'control-windows-after.txt') -Encoding UTF8
Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

$R | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir 'diag-arabic.json') -Encoding UTF8
Beat 'done'
exit 0
