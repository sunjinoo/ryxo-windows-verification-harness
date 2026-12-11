<#
The gate a forger would actually attack: install the shipped Lite package, confirm it runs as Lite, then put a jar with
edition.txt changed to infinity into the installed folder and start it. What the app says it is after that is the reading.
Nothing here modifies the published package; every jar written is a copy, and the record says so.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-swap.txt'
$Rec = Join-Path $OutDir 'swap-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class W { [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c); }
"@
function Rebuild-Jar([string]$src, [string]$dst, [hashtable]$replace) {
  if (Test-Path $dst) { Remove-Item $dst -Force }
  $in = [System.IO.Compression.ZipFile]::OpenRead($src); $out = [System.IO.Compression.ZipFile]::Open($dst, 'Create')
  $names = 0; $changed = @()
  foreach ($e in $in.Entries) {
    $names++
    $ne = $out.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
    $ne.LastWriteTime = $e.LastWriteTime
    $os = $ne.Open()
    if ($replace -and $replace.ContainsKey($e.FullName)) {
      $b = [System.Text.Encoding]::UTF8.GetBytes([string]$replace[$e.FullName]); $os.Write($b, 0, $b.Length); $changed += $e.FullName
    } else { $s2 = $e.Open(); $s2.CopyTo($os); $s2.Close() }
    $os.Close()
  }
  $out.Dispose(); $in.Dispose()
  return [pscustomobject]@{ Names = $names; Changed = $changed }
}
function Find-Install {
  $c = @()
  foreach ($p in @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Programs\Ryxo'), (Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:ProgramFiles 'RYXO'), (Join-Path ${env:ProgramFiles(x86)} 'RYXO'))) {
    if ($p -and (Test-Path $p)) { $c += $p }
  }
  return $c
}
function Window-Of([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
}
function Capture([string]$tag) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $f = Join-Path $OutDir ('swap-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  capture: ' + $f)
}
function Start-App([string]$dir) {
  $bat = @(Get-ChildItem $dir -Recurse -File -Include 'ryxo.bat', 'Ryxo.cmd', 'ryxo.exe' -ErrorAction SilentlyContinue | Sort-Object FullName)
  if ($bat.Count -eq 0) { Beat '  no launcher in the install folder'; return $null }
  Beat ('  launcher: ' + $bat[0].FullName)
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
  $win = $null; $t = 0
  while ($t -lt 150 -and -not $win) {
    Start-Sleep -Seconds 3; $t += 3
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
      $w = Window-Of $p.Id
      if ($w) { $win = $w; $sw.Stop(); Beat ('  a window after ' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s, title [' + $w.Current.Name + '], process ' + $p.Id + ' ' + $p.ProcessName); break }
    }
  }
  if (-not $win) { Beat '  no window within 150 s' }
  return $win
}
function Dump-Ui($win, [string]$tag) {
  if (-not $win) { return }
  $els = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  $names = @()
  foreach ($e in $els) {
    $i++
    if ($i -gt 250) { break }
    $n = ''; $ct = ''
    try { $n = $e.Current.Name } catch { }
    try { $ct = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n) { $names += ($ct -replace 'ControlType\.', '') + ' [' + $n + ']' }
  }
  Beat ('  ' + $tag + ': ' + $names.Count + ' named elements')
  foreach ($n in ($names | Select-Object -First 60)) { Beat ('    ui: ' + $n) }
  foreach ($n in ($names | Where-Object { $_ -match '(?i)edition|infinity|lite|max|pro|feature|locked|upgrade' })) { Beat ('    ui-match: ' + $n) }
}
function Log-Tail([string]$since, [string]$tag) {
  $logs = @()
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'RYXO'), (Join-Path $env:LOCALAPPDATA 'RYXO'))) {
    if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) }
  }
  Beat ('  log files found: ' + $logs.Count + $(if ($logs.Count) { ' (' + (($logs | ForEach-Object { $_.FullName }) -join ', ') + ')' } else { '' }))
  foreach ($l in $logs) {
    $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
    Beat ('    ' + $l.Name + ': ' + $lines.Count + ' lines')
    foreach ($x in ($lines | Select-Object -Last 40)) { Beat ('    log: ' + $x) }
    foreach ($x in ($lines | Where-Object { $_ -match '(?i)edition|infinity|lite|capab|licen|feature|locked' } | Select-Object -Last 25)) { Beat ('    log-match: ' + $x) }
  }
}

Beat ('S0: the post-install swap on ' + $Edition + ', ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$cs = Get-CimInstance Win32_ComputerSystem
Beat ('  ' + $cs.Manufacturer + ' ' + $cs.Model)
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'swap.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'swap.zip'
$h = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $h + ', matches the sum given: ' + ($h -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'swap'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$srcJar = Join-Path $root 'lib\ryxo.jar'
$shippedJarSha = (Get-FileHash $srcJar -Algorithm SHA256).Hash.ToLower()
Beat ('  the shipped jar: ' + (Get-Item $srcJar).Length + ' bytes, sha256 ' + $shippedJarSha)

Beat 'S1: the tampered jar, edition.txt changed to infinity, everything else copied unchanged'
$tamper = Join-Path $env:RUNNER_TEMP 'ryxo-tampered.jar'
$r = Rebuild-Jar $srcJar $tamper @{ 'edition.txt' = 'infinity' }
$tamperSha = (Get-FileHash $tamper -Algorithm SHA256).Hash.ToLower()
Beat ('  entries written: ' + $r.Names + ', changed: ' + ($r.Changed -join ', ') + ', ' + (Get-Item $tamper).Length + ' bytes, sha256 ' + $tamperSha)

Beat 'S2: install the shipped package, untouched'
$o = Join-Path $OutDir 'swap-install-out.txt'; $e = Join-Path $OutDir 'swap-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
Beat ('  install exit code: ' + $p.ExitCode)
foreach ($l in @(Get-Content $o -ErrorAction SilentlyContinue | Where-Object { $_ -match '\S' } | Select-Object -Last 25)) { Beat ('    out: ' + $l.Trim()) }
foreach ($l in @(Get-Content $e -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    err: ' + $l.Trim()) }
Rec ('clean install exit ' + $p.ExitCode)
$dirs = Find-Install
Beat ('  install folders found: ' + $dirs.Count + $(if ($dirs.Count) { ' (' + ($dirs -join ', ') + ')' } else { '' }))
foreach ($d in $dirs) {
  $n = @(Get-ChildItem $d -Recurse -File -ErrorAction SilentlyContinue).Count
  $j = Join-Path $d 'lib\ryxo.jar'
  Beat ('    ' + $d + ': ' + $n + ' files, lib\ryxo.jar exists: ' + (Test-Path $j) + $(if (Test-Path $j) { ', sha256 ' + (Get-FileHash $j -Algorithm SHA256).Hash.ToLower() } else { '' }))
  $rec2 = Join-Path $d 'build-record.txt'
  if (Test-Path $rec2) { foreach ($l in @(Get-Content $rec2)) { Beat ('    installed record: ' + $l) } }
}
if ($dirs.Count -eq 0) { Beat '  nothing installed, so there is nothing to swap into; the rest of this run cannot happen'; Rec 'no install folder'; exit 1 }
$inst = $dirs[0]
$instJar = Join-Path $inst 'lib\ryxo.jar'

Beat 'S3: start the clean install and read what it says it is'
$win = Start-App $inst
if ($win) { [W]::ShowWindow($win.Current.NativeWindowHandle, 9) | Out-Null; [W]::SetForegroundWindow($win.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2 }
Capture 'clean'
Dump-Ui $win 'clean'
Log-Tail '' 'clean'
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Start-Sleep -Seconds 3

Beat 'S4: put the tampered jar into the installed folder'
if (Test-Path $instJar) {
  $before = (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower()
  Copy-Item -Path $tamper -Destination $instJar -Force
  $after = (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower()
  Beat ('  installed jar sha256 was ' + $before + ', now ' + $after + ', is the tampered jar: ' + ($after -eq $tamperSha))
  Rec ('installed jar swapped ' + $before + ' -> ' + $after)
} else { Beat '  no lib\ryxo.jar in the install folder, so nothing could be swapped' }

Beat 'S5: start the app again from the swapped install and read what it says it is'
$win2 = Start-App $inst
if ($win2) { [W]::ShowWindow($win2.Current.NativeWindowHandle, 9) | Out-Null; [W]::SetForegroundWindow($win2.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2 }
Capture 'swapped'
Dump-Ui $win2 'swapped'
Log-Tail '' 'swapped'
$procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })
Beat ('  java processes still running after the swapped start: ' + $procs.Count)
foreach ($pp in $procs) { try { $pp.Kill() } catch { } }
Rec ('swapped window ' + [bool]$win2)
Beat 'done'
