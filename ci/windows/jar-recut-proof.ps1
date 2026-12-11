<#
The two-part tamper: change edition.txt inside the jar, then re-cut the package around it - the Setup's expected jar hash
and the build record both made to name the tampered jar - so the installer's step 2 has nothing to disagree with. What the
app then does is the reading. Nothing here touches the published package; every file written is a copy in TEMP.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-recut.txt'
$Rec = Join-Path $OutDir 'recut-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class W2 { [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c); }
"@
function Rebuild-Jar([string]$src, [string]$dst, [hashtable]$replace) {
  if (Test-Path $dst) { Remove-Item $dst -Force }
  $in = [System.IO.Compression.ZipFile]::OpenRead($src); $out = [System.IO.Compression.ZipFile]::Open($dst, 'Create')
  $n = 0; $changed = @()
  foreach ($e in $in.Entries) {
    $n++
    $ne = $out.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
    $ne.LastWriteTime = $e.LastWriteTime
    $os = $ne.Open()
    if ($replace -and $replace.ContainsKey($e.FullName)) {
      $b = [System.Text.Encoding]::UTF8.GetBytes([string]$replace[$e.FullName]); $os.Write($b, 0, $b.Length); $changed += $e.FullName
    } else { $s2 = $e.Open(); $s2.CopyTo($os); $s2.Close() }
    $os.Close()
  }
  $out.Dispose(); $in.Dispose()
  return [pscustomobject]@{ Names = $n; Changed = $changed }
}
function Window-Of([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
}
function Capture([string]$tag) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height); $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $f = Join-Path $OutDir ('recut-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
  Beat ('  capture: ' + $f)
}

Beat ('R0: the two-part tamper on ' + $Edition + ', ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'recut.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'recut.zip'
$h = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $h + ', matches the sum given: ' + ($h -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'recut'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$srcJar = Join-Path $root 'lib\ryxo.jar'
$origSha = (Get-FileHash $srcJar -Algorithm SHA256).Hash.ToLower()
Beat ('  the shipped jar: ' + (Get-Item $srcJar).Length + ' bytes, sha256 ' + $origSha)
$recTxt = Join-Path $root 'build-record.txt'
$recJson = Join-Path $root 'build-record.json'
foreach ($f in @($setup, $recTxt, $recJson)) {
  if (Test-Path $f) { Beat ('  ' + (Split-Path $f -Leaf) + ' carries the original jar hash ' + @((Get-Content $f -Raw) -split [regex]::Escape($origSha)).Count + ' time(s) as split count minus one: ' + ((Get-Content $f -Raw).Split($origSha).Count - 1)) }
}

Beat 'R1: change edition.txt inside the jar'
$tamper = Join-Path $env:RUNNER_TEMP 'ryxo-recut.jar'
$r = Rebuild-Jar $srcJar $tamper @{ 'edition.txt' = 'infinity' }
$tamperSha = (Get-FileHash $tamper -Algorithm SHA256).Hash.ToLower()
Beat ('  entries written: ' + $r.Names + ', changed: ' + ($r.Changed -join ', ') + ', ' + (Get-Item $tamper).Length + ' bytes, sha256 ' + $tamperSha)
Copy-Item -Path $tamper -Destination $srcJar -Force
Beat ('  the package jar is now the tampered one: ' + ((Get-FileHash $srcJar -Algorithm SHA256).Hash.ToLower() -eq $tamperSha))

Beat 'R2: re-cut the package around it - the Setup expected hash and the build record made to name the tampered jar'
foreach ($f in @($setup, $recTxt, $recJson)) {
  if (-not (Test-Path $f)) { Beat ('  ' + $f + ' is not in the package'); continue }
  $raw = Get-Content $f -Raw
  $count = ($raw.Split($origSha).Count - 1)
  $new = $raw.Replace($origSha, $tamperSha)
  Set-Content -Path $f -Value $new -NoNewline
  Beat ('  ' + (Split-Path $f -Leaf) + ': replaced ' + $count + ' occurrence(s) of the original hash; now carries the tampered hash ' + (($new.Split($tamperSha).Count - 1)) + ' time(s); sha256 of the file now ' + (Get-FileHash $f -Algorithm SHA256).Hash.ToLower())
}
$jarLine = @(Get-Content $setup | Where-Object { $_ -match 'set "JAR_SHA=' })
foreach ($l in $jarLine) { Beat ('  Setup now says: ' + $l) }
$recLine = @(Get-Content $recTxt | Where-Object { $_ -match 'jar_sha256' })
foreach ($l in $recLine) { Beat ('  record now says: ' + $l) }

Beat 'R3: install the re-cut package the shipped way'
$o = Join-Path $OutDir 'recut-install-out.txt'; $e = Join-Path $OutDir 'recut-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
Beat ('  install exit code: ' + $p.ExitCode)
foreach ($l in @(Get-Content $o -ErrorAction SilentlyContinue | Where-Object { $_ -match '\S' } | Select-Object -Last 30)) { Beat ('    out: ' + $l.Trim()) }
foreach ($l in @(Get-Content $e -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    err: ' + $l.Trim()) }
Rec ('recut install exit ' + $p.ExitCode)
$dirs = @()
foreach ($d in @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Programs\Ryxo'), (Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:ProgramFiles 'RYXO'))) { if ($d -and (Test-Path $d)) { $dirs += $d } }
Beat ('  install folders found: ' + $dirs.Count + $(if ($dirs.Count) { ' (' + ($dirs -join ', ') + ')' } else { '' }))
foreach ($d in $dirs) {
  $n = @(Get-ChildItem $d -Recurse -File -ErrorAction SilentlyContinue).Count
  $j = Join-Path $d 'lib\ryxo.jar'
  Beat ('    ' + $d + ': ' + $n + ' files, lib\ryxo.jar exists: ' + (Test-Path $j) + $(if (Test-Path $j) { ', sha256 ' + (Get-FileHash $j -Algorithm SHA256).Hash.ToLower() } else { '' }))
  $rt = Join-Path $d 'build-record.txt'
  if (Test-Path $rt) { foreach ($l in @(Get-Content $rt)) { Beat ('    installed record: ' + $l) } }
}
if ($dirs.Count -eq 0) { Beat '  the re-cut package installed nothing, so there is no app to start'; Rec 'no install folder'; exit 1 }
$inst = $dirs[0]

Beat 'R4: start the app the re-cut package installed, and read what it says it is'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat', 'Ryxo.cmd', 'ryxo.exe' -ErrorAction SilentlyContinue | Sort-Object FullName)
Beat ('  launchers found: ' + $bat.Count + $(if ($bat.Count) { ' (' + $bat[0].FullName + ')' } else { '' }))
$win = $null
if ($bat.Count -gt 0) {
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
  $t = 0
  while ($t -lt 150 -and -not $win) {
    Start-Sleep -Seconds 3; $t += 3
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
      $w = Window-Of $pp.Id
      if ($w) { $win = $w; Beat ('  a window after ' + $t + ' s, title [' + $w.Current.Name + '], process ' + $pp.Id); break }
    }
  }
}
if (-not $win) { Beat '  no window within 150 s' }
else {
  [W2]::ShowWindow($win.Current.NativeWindowHandle, 9) | Out-Null; [W2]::SetForegroundWindow($win.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2
  Capture 'app'
  $els = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0; $names = @()
  foreach ($el in $els) { $i++; if ($i -gt 250) { break }; $nm = ''; $ct = ''; try { $nm = $el.Current.Name } catch { }; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }; if ($nm) { $names += ($ct -replace 'ControlType\.', '') + ' [' + $nm + ']' } }
  Beat ('  named elements: ' + $names.Count)
  foreach ($nm in ($names | Select-Object -First 60)) { Beat ('    ui: ' + $nm) }
  foreach ($nm in ($names | Where-Object { $_ -match '(?i)edition|infinity|lite|max|locked|upgrade' })) { Beat ('    ui-match: ' + $nm) }
}
$logs = @()
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'RYXO'), (Join-Path $env:LOCALAPPDATA 'RYXO'))) {
  if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) }
}
Beat ('  log files found: ' + $logs.Count)
foreach ($l in $logs) {
  $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
  Beat ('    ' + $l.Name + ': ' + $lines.Count + ' lines')
  foreach ($x in ($lines | Select-Object -Last 30)) { Beat ('    log: ' + $x) }
  foreach ($x in ($lines | Where-Object { $_ -match '(?i)edition|infinity|lite|capab|licen|feature|locked' } | Select-Object -Last 20)) { Beat ('    log-match: ' + $x) }
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Rec ('recut window ' + [bool]$win)
Beat 'done'
