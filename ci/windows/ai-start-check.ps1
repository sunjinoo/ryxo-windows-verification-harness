<#
Does this AI package open a window on Windows, and what does it say while it does.

Small and deliberately narrow: unpack, launch through the package's own launcher, poll for a window every 5 s for up to
ten minutes and print the second each poll lands on, then read the app's own log from %APPDATA%\RYXO AI\logs and print
whether that file was created at all and what its last stage line is. Then a console run of the same main class with its
stdout and stderr kept, so a failure has words instead of silence. Every line is a reading.
#>
param(
  [string]$Url = '',
  [string]$Sha256 = '',
  [string]$Tag = 'unknown',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [int]$WaitSeconds = 600
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('start-check-' + $Tag + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Beat ('S0: ' + $Tag + ' on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
# the download step of this job has already fetched and unpacked the package into $env:RUNNER_TEMP\pkg, and it has
# already checked the hash. Downloading it a second time from an api asset endpoint would only fetch metadata.
$pre = Join-Path $env:RUNNER_TEMP 'pkg'
$preLauncher = @(Get-ChildItem $pre -Recurse -File -Include 'ryxo-ai.bat','ryxo.bat' -ErrorAction SilentlyContinue)
if ((Test-Path $pre) -and $preLauncher.Count -gt 0) {
  Beat ('  the download step already unpacked the package: ' + $pre + ', launcher ' + $preLauncher[0].FullName)
  $root = $pre
} else {
$sw = [Diagnostics.Stopwatch]::StartNew()
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'ai.zip') -UseBasicParsing -TimeoutSec 900
$sw.Stop()
$zip = Join-Path $env:RUNNER_TEMP 'ai.zip'
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded in ' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'ai'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
}
Beat '  the package root holds:'
foreach ($e in @(Get-ChildItem $root)) { Beat ('    ' + $e.Name + $(if ($e.PSIsContainer) { '\' } else { '  ' + $e.Length + ' bytes' })) }
$bat = @(Get-ChildItem $root -Recurse -File -Include 'ryxo-ai.bat','ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
if ($bat.Count -eq 0) { Beat 'FAILED: no launcher in the package'; exit 0 }
Beat ('  launcher: ' + $bat[0].FullName)
foreach ($l in @(Get-Content $bat[0].FullName)) { Beat ('    bat: ' + $l) }
$logDir = Join-Path $env:APPDATA 'RYXO AI\logs'
Beat ('  the log folder before the launch: ' + $logDir + ', exists: ' + (Test-Path $logDir))

Beat 'S1: launch through the package own launcher, and poll for a window every 5 s'
$t0 = Get-Date
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName -PassThru | Out-Null
$found = ''
$elapsed = 0
while ($elapsed -lt $WaitSeconds -and -not $found) {
  Start-Sleep -Seconds 5
  $elapsed = [int]((Get-Date) - $t0).TotalSeconds
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    if ($p.MainWindowTitle) { $found = $p.MainWindowTitle; Beat ('  a window appeared after ' + $elapsed + ' s: pid ' + $p.Id + ' [' + $p.ProcessName + '] title [' + $p.MainWindowTitle + ']') ; break }
  }
  if (($elapsed % 30) -eq 0) { Beat ('  ' + $elapsed + ' s: java processes ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' }).Count + ', windows ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle }).Count) }
}
if ($found) {
  Beat ('RESULT start: a window appeared after ' + $elapsed + ' s: [' + $found + ']')
  Start-Sleep -Seconds 5
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $png = Join-Path $OutDir ('start-' + $Tag + '.png')
  $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $png)
} else {
  Beat ('RESULT start: NO window in ' + $WaitSeconds + ' s')
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { Beat ('    java still running: pid ' + $p.Id + ' [' + $p.ProcessName + '] title [' + $p.MainWindowTitle + ']') }
}

Beat 'S2: the app own log, whether it exists at all, and its last stage line'
Beat ('  the log folder now: ' + $logDir + ', exists: ' + (Test-Path $logDir))
if (Test-Path $logDir) {
  foreach ($f in @(Get-ChildItem $logDir -Recurse -File -ErrorAction SilentlyContinue)) { Beat ('    log file: ' + $f.Name + ' ' + $f.Length + ' bytes, written ' + $f.LastWriteTime.ToString('HH:mm:ss')) }
  $log = Join-Path $logDir 'ryxo-ai.log'
  Beat ('  ryxo-ai.log exists: ' + (Test-Path $log))
  if (Test-Path $log) {
    foreach ($l in @(Get-Content $log -Tail 40)) { Beat ('    log: ' + $l) }
    $stages = @(Get-Content $log | Where-Object { $_ -match '(?i)stage' })
    Beat ('  stage lines in the log: ' + $stages.Count)
    if ($stages.Count -gt 0) { Beat ('  the last stage line: ' + ($stages | Select-Object -Last 1)) }
  }
  $sf = Join-Path $logDir 'startup-failure.txt'
  Beat ('  startup-failure.txt exists: ' + (Test-Path $sf))
  if (Test-Path $sf) { foreach ($l in @(Get-Content $sf -Tail 40)) { Beat ('    startup-failure: ' + $l) } }
}

Beat 'S3: the same main class with the console java, its stdout and stderr kept'
$dir = $bat[0].DirectoryName
$jexe = Join-Path $dir 'runtime\bin\java.exe'
if (Test-Path $jexe) {
  $so = Join-Path $OutDir ('console-' + $Tag + '-out.txt')
  $se = Join-Path $OutDir ('console-' + $Tag + '-err.txt')
  $p2 = Start-Process -FilePath $jexe -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', '"ryxo-ai.jar;lib/*"', 'com.ryxo.ai.ui.Launcher') -WorkingDirectory $dir -PassThru -RedirectStandardOutput $so -RedirectStandardError $se
  Start-Sleep -Seconds 60
  Beat ('  the console java exited: ' + $p2.HasExited + $(if ($p2.HasExited) { ', exit code ' + $p2.ExitCode } else { '' }))
  foreach ($f in @(@('out', $so), @('err', $se))) { if (Test-Path $f[1]) { foreach ($l in @(Get-Content $f[1] -Tail 40)) { Beat ('    console ' + $f[0] + ': ' + $l) } } }
  if (-not $p2.HasExited) { try { $p2.Kill() } catch { } }
} else { Beat ('  no bundled console java at ' + $jexe) }
Beat 'done'
