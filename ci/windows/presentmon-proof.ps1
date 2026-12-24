# Does PresentMon start on this machine, write frame rows for our window, and what does the app itself do with them?
#
# It answers three of the four questions by measurement and prints raw output rather than a verdict:
#   1. PresentMon starts and stays running (its own process, its exit code and console).
#   2. It writes a CSV, and the CSV carries rows for the app's process (row count, columns, first rows).
#   3. What the app's own path reads - its log lines and a screenshot of the page that shows the tile.
# The fourth question (refused once, then an elevated retry) needs the app to be refused, which cannot happen on a
# runner that is already elevated; this script says so rather than pretending.
param(
  [string]$Root = (Join-Path $env:RUNNER_TEMP 'pkg'),
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Edition = 'lite',
  [int]$Seconds = 12
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Say($m) { Write-Host $m }

# 1. PresentMon, from Intel's own release, straight from the published asset URL.
$pm = Join-Path $env:RUNNER_TEMP 'PresentMon-2.6.1-x64.exe'
$url = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/PresentMon-2.6.1-x64.exe'
if (-not (Test-Path $pm)) {
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -Uri $url -OutFile $pm -MaximumRetryCount 3
}
Say ("presentmon: " + $pm + "  " + (Get-Item $pm).Length + " bytes  sha256 " + (Get-FileHash $pm -Algorithm SHA256).Hash.ToLower())
$banner = (& $pm --version 2>&1 | Out-String)
$global:LASTEXITCODE = 0
Say ("presentmon banner (an unknown flag prints its version and its option list): " + (($banner -split "`n")[0..1] -join ' '))
Say ("elevated: " + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

# 2. The app, on the page that carries the frame-rate tile.
$cmd = Join-Path $Root 'Ryxo.cmd'
if (-not (Test-Path $cmd)) { throw "no Ryxo.cmd at $cmd" }
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '" --nav=gaming')) -WorkingDirectory $Root | Out-Null
$app = $null
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Milliseconds 500
  $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 })
  if ($p.Count -gt 0) { $app = $p[0]; break }
}
if (-not $app) { throw 'the app never opened a window' }
Say ("app: pid " + $app.Id + " process " + $app.ProcessName + " title [" + $app.MainWindowTitle + "]")
Start-Sleep -Seconds 4

# 2b. A control capture with no process filter, writing to stdout: if this machine records nothing even from every
# process on it, the answer to "does PresentMon write frame rows here" is no, and the cause is the machine rather than
# the app. It runs first, while the app window is already up and being repainted by the sweep below.
$ctl = Join-Path $OutDir 'presentmon-all-stdout.txt'
Say ("control: PresentMon with no process filter, 8 s, to stdout -> " + $ctl)
$ctlArgs = @('--timed', '8', '--terminate_after_timed', '--output_stdout')
$c = Start-Process -FilePath $pm -ArgumentList $ctlArgs -PassThru -NoNewWindow -RedirectStandardOutput $ctl -RedirectStandardError ($ctl + '.err')
$cs = [Diagnostics.Stopwatch]::StartNew()
$j = 0
while (-not $c.HasExited -and $cs.Elapsed.TotalSeconds -lt 14) {
  $cx = 100 + (($j * 61) % 700); $cy = 120 + (($j * 43) % 400)
  try { [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point($cx, $cy) } catch { }
  $j++; Start-Sleep -Milliseconds 120
}
$c.WaitForExit()
Say ("control exit code: " + $c.ExitCode + "  pointer moves: " + $j)
$ctlText = @(Get-Content $ctl -ErrorAction SilentlyContinue)
Say ("control stdout lines: " + $ctlText.Count)
$ctlText | Select-Object -First 6 | ForEach-Object { Say ("  " + $_) }
Say ("control stderr: " + ((@(Get-Content ($ctl + '.err') -ErrorAction SilentlyContinue) | Select-Object -First 6) -join ' | '))

# 2c. A window that presents frames with no GPU: D3D11 on WARP, a real swap chain on a real HWND, Present() in a loop.
# The control above showed this machine records nothing from any process. If a WARP swap chain is presented, the same
# DXGI Present call should be observable, and then the CSV exists and our own reader can be fed real rows.
$src = Join-Path $PSScriptRoot 'warp-present.cpp'
$exe = Join-Path $env:RUNNER_TEMP 'warp-present.exe'
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vsPath = $null
if (Test-Path $vswhere) { $vsPath = (& $vswhere -latest -property installationPath) }
Say ("visual studio: " + $vsPath)
$vcvars = Join-Path $vsPath 'VC\Auxiliary\Build\vcvars64.bat'
if (-not (Test-Path $vcvars)) { throw "no vcvars64.bat at $vcvars" }
# No /Fo at all: a directory passed with a trailing backslash inside quotes hands cl an escaped quote, which is the
# same quoting rule that bit Setup.cmd with "%VAR%.". The object file lands beside the source's working directory.
$cl = 'call "' + $vcvars + '" >nul && cd /d "' + $env:RUNNER_TEMP + '" && cl /nologo /EHsc /std:c++17 /O2 "' + $src + '" /Fe:"' + $exe + '" d3d11.lib dxgi.lib user32.lib'
$build = cmd /c $cl 2>&1
$build | Select-Object -Last 6 | ForEach-Object { Say ("  cl: " + $_) }
if (-not (Test-Path $exe)) { throw 'warp-present did not build' }
Say ("warp-present built: " + (Get-Item $exe).Length + " bytes")

$wp = Start-Process -FilePath $exe -ArgumentList @('14') -PassThru -NoNewWindow -RedirectStandardOutput (Join-Path $OutDir 'warp-present.txt')
Start-Sleep -Seconds 2
if ($wp.HasExited) { Say 'warp-present exited early:'; Get-Content (Join-Path $OutDir 'warp-present.txt') | ForEach-Object { Say ("  " + $_) }; throw 'the presenting window did not stay up' }
Say ("warp-present pid " + $wp.Id + " running")

$wcsv = Join-Path $OutDir 'presentmon-warp.csv'
# Two captures against the same presenting window, in the order the app's own ladder would make them:
#   A. exactly the argument list PresentMonProvider.start() passes today: --process_name, --output_stdout,
#      --stop_existing_session, --terminate_on_proc_exit
#   B. the same, relaxed with --no_track_display --no_track_gpu
# A that records nothing followed by a B that records rows is the case the ladder exists for.
$capA = Join-Path $OutDir 'presentmon-provider-args.txt'
Say ("A: PresentMon " + "--process_name warp-present.exe --output_stdout --stop_existing_session --terminate_on_proc_exit")
$a = Start-Process -FilePath $pm -ArgumentList @('--process_name','warp-present.exe','--output_stdout','--stop_existing_session','--terminate_on_proc_exit') -PassThru -NoNewWindow -RedirectStandardOutput $capA -RedirectStandardError ($capA + '.err')
Start-Sleep -Seconds 8
if (-not $a.HasExited) { try { $a.Kill() } catch { } }
Start-Sleep -Milliseconds 300
$al = @(Get-Content $capA -ErrorAction SilentlyContinue)
Say ("A: exit " + $a.ExitCode + "  stdout lines: " + $al.Count)
$al | Select-Object -First 3 | ForEach-Object { Say ("  A: " + $_) }
Get-Content ($capA + '.err') -ErrorAction SilentlyContinue | Select-Object -First 3 | ForEach-Object { Say ("  A err: " + $_) }

$capB = Join-Path $OutDir 'presentmon-ladder-args.txt'
Say ("B: PresentMon " + "--process_name warp-present.exe --output_stdout --stop_existing_session --terminate_on_proc_exit --no_track_display --no_track_gpu")
$b2 = Start-Process -FilePath $pm -ArgumentList @('--process_name','warp-present.exe','--output_stdout','--stop_existing_session','--terminate_on_proc_exit','--no_track_display','--no_track_gpu') -PassThru -NoNewWindow -RedirectStandardOutput $capB -RedirectStandardError ($capB + '.err')
Start-Sleep -Seconds 8
if (-not $b2.HasExited) { try { $b2.Kill() } catch { } }
Start-Sleep -Milliseconds 300
$bl = @(Get-Content $capB -ErrorAction SilentlyContinue)
Say ("B: exit " + $b2.ExitCode + "  stdout lines: " + $bl.Count)
$bl | Select-Object -First 3 | ForEach-Object { Say ("  B: " + $_) }
Get-Content ($capB + '.err') -ErrorAction SilentlyContinue | Select-Object -First 3 | ForEach-Object { Say ("  B err: " + $_) }

# The redirect writes UTF-16, which the reader refuses; the probe gets a UTF-8 copy of the same bytes.
$wcsv = Join-Path $OutDir 'presentmon-ladder-args-utf8.txt'
if (Test-Path $capB) { Get-Content $capB | Set-Content -Path $wcsv -Encoding utf8 }
if (-not $wp.HasExited) { try { $wp.Kill() } catch { } }
Get-Content (Join-Path $OutDir 'warp-present.txt') -ErrorAction SilentlyContinue | ForEach-Object { Say ("  warp: " + $_) }

# 2d. Feed that CSV through the app's own reader, compiled against the package's jar, and ask decide() the question.
$libDir = Join-Path $Root 'lib'
$jar = Join-Path $libDir 'ryxo.jar'
if ((Test-Path $wcsv) -and (Test-Path $jar)) {
  $probeSrc = Join-Path $PSScriptRoot 'FrameCsvProbe.java'
  $probeOut = Join-Path $env:RUNNER_TEMP 'probe-classes'
  New-Item -ItemType Directory -Force -Path $probeOut | Out-Null
  $javac = (Get-Command javac.exe -ErrorAction SilentlyContinue)
  if (-not $javac -and $env:JAVA_HOME) { $javac = Get-Item (Join-Path $env:JAVA_HOME 'bin\javac.exe') }
  $javaExe = (Get-Command java.exe -ErrorAction SilentlyContinue)
  if (-not $javaExe -and $env:JAVA_HOME) { $javaExe = Get-Item (Join-Path $env:JAVA_HOME 'bin\java.exe') }
  Say ("javac: " + $javac.Source + "  java: " + $javaExe.Source)
  $cp = $jar + ';' + ((Get-ChildItem $libDir -Filter *.jar | ForEach-Object { $_.FullName }) -join ';')
  $jc = & $javac.Source -nowarn -cp $cp -d $probeOut $probeSrc 2>&1
  $jc | Select-Object -Last 8 | ForEach-Object { Say ("  javac: " + $_) }
  if (Test-Path (Join-Path $probeOut 'FrameCsvProbe.class')) {
    Say 'probe output:'
    & $javaExe.Source -cp ($probeOut + ';' + $cp) FrameCsvProbe $wcsv 2>&1 | ForEach-Object { Say ("  " + $_) }
  } else { Say 'probe: did not compile' }
} else { Say 'probe: skipped, no csv or no jar' }

# 3. PresentMon against that pid.
$csv = Join-Path $OutDir 'presentmon.csv'
$con = Join-Path $OutDir 'presentmon-console.txt'
# 2.6.1 takes the CSV path in --output_file and stops after --timed seconds when --terminate_after_timed is also given;
# the first run of this job proved that by passing --output_file_name, which the executable rejected by name.
$pmArgs = @('--process_id', [string]$app.Id, '--output_file', $csv, '--timed', [string]$Seconds, '--terminate_after_timed')
Say ("running: PresentMon " + ($pmArgs -join ' '))
$proc = Start-Process -FilePath $pm -ArgumentList $pmArgs -PassThru -NoNewWindow -RedirectStandardOutput $con -RedirectStandardError ($con + '.err')
Start-Sleep -Seconds 2
Say ("two seconds in, presentmon still running: " + (-not $proc.HasExited))
# A window that is not being touched presents nothing, so the recording would see no frames and write no CSV. Move the
# pointer across the app window for the length of the capture: JavaFX repaints on hover, and each repaint is a present.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$r = $null
try {
  Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $app.MainWindowTitle)
  $win = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
  if ($win) { $r = $win.Current.BoundingRectangle }
} catch { Say ("uia rectangle unavailable: " + $_.Exception.Message) }
if (-not $r) { $r = New-Object System.Windows.Rect(200, 200, 900, 600) }
Say ("pointer sweep over: " + [int]$r.X + "," + [int]$r.Y + " " + [int]$r.Width + "x" + [int]$r.Height)
$sweep = [Diagnostics.Stopwatch]::StartNew()
$i = 0
while (-not $proc.HasExited -and $sweep.Elapsed.TotalSeconds -lt ($Seconds + 5)) {
  $x = [int]($r.X + 40 + (($i * 37) % [Math]::Max(40, [int]$r.Width - 80)))
  $y = [int]($r.Y + 60 + (($i * 53) % [Math]::Max(40, [int]$r.Height - 120)))
  [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point($x, $y)
  $i++
  Start-Sleep -Milliseconds 120
}
Say ("pointer moves sent: " + $i)
$proc.WaitForExit()
Say ("presentmon exit code: " + $proc.ExitCode)
Say 'console:'
Get-Content $con -ErrorAction SilentlyContinue | Select-Object -First 25 | ForEach-Object { Say ("  " + $_) }
Say 'stderr:'
Get-Content ($con + '.err') -ErrorAction SilentlyContinue | Select-Object -First 25 | ForEach-Object { Say ("  " + $_) }

if (Test-Path $csv) {
  $rows = @(Import-Csv $csv)
  Say ("csv: " + $csv + "  " + (Get-Item $csv).Length + " bytes  rows: " + $rows.Count)
  if ($rows.Count -gt 0) {
    Say ("columns: " + (($rows[0].PSObject.Properties | ForEach-Object Name) -join ','))
    $rows | Select-Object -First 3 | ForEach-Object { Say ("  " + (($_ | ConvertTo-Csv -NoTypeInformation)[1])) }
    $f = @($rows | Where-Object { $_.Application -match '^javaw?\.exe$' })
    Say ("rows for the app process: " + $f.Count)
    $ms = @($f | Where-Object { [double]$_.msBetweenPresents -gt 0 })
    Say ("rows with a positive msBetweenPresents: " + $ms.Count)
    if ($ms.Count -gt 0) { Say ("first msBetweenPresents: " + $ms[0].msBetweenPresents + "  last: " + $ms[-1].msBetweenPresents) }
  }
} else { Say 'csv: NOT WRITTEN' }

# 4. What the app's own path read: its log, and the page as it stands.
$logDir = Join-Path $env:USERPROFILE 'AppData\Roaming\Ryxo'
$logs = @(Get-ChildItem $logDir -Recurse -Include *.log -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
if ($logs.Count -gt 0) {
  Say ("app log: " + $logs[0].FullName)
  Say '  first 15 lines:'
  Get-Content $logs[0].FullName -ErrorAction SilentlyContinue | Select-Object -First 15 | ForEach-Object { Say ("    " + $_) }
  Say '  lines naming the pipeline or the capture:'
  Select-String -Path $logs[0].FullName -Pattern 'prism|pipeline|d3d|sw|frame|presentmon|capture' -ErrorAction SilentlyContinue | Select-Object -First 25 | ForEach-Object { Say ("    " + $_.Line) }
} else { Say 'app log: none found' }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
$shot = Join-Path $OutDir ("presentmon-" + $Edition + ".png")
$bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)
Say ("screenshot: " + $shot)
Say 'artefacts:'
Get-ChildItem $OutDir | ForEach-Object { Say ("  " + $_.Name + " " + $_.Length + " bytes") }
Say 'question 4 (refused once, then an elevated retry) needs an unelevated app to be refused; on this runner the app inherits elevation, so this script does not claim an answer for it.'
$global:LASTEXITCODE = 0
exit 0
