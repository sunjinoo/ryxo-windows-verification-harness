<#
Second pass on the swapped install: the rail of the last run showed no Visual Studio and no Theme Studio, so this run walks
every rail page and prints its controls one per line (no truncation), then presses the 4K control the Theme Engine page does
carry and reads the pixel size of the file it writes. Screenshots at each step.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-feat2.txt'
$Rec = Join-Path $OutDir 'feat2-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class MU2 {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  public static void Click(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(120);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
}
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
    if ($replace -and $replace.ContainsKey($e.FullName)) { $b = [System.Text.Encoding]::UTF8.GetBytes([string]$replace[$e.FullName]); $os.Write($b, 0, $b.Length); $changed += $e.FullName }
    else { $s2 = $e.Open(); $s2.CopyTo($os); $s2.Close() }
    $os.Close()
  }
  $out.Dispose(); $in.Dispose()
  return [pscustomobject]@{ Names = $n; Changed = $changed }
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $f = Join-Path $OutDir ('feat2-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f + ', ' + (Get-Item $f).Length + ' bytes'); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Win-Of([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $c)
}
function Elems($win) {
  $out = @()
  if (-not $win) { return $out }
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    $i++; if ($i -gt 500) { break }
    $nm = ''; $ct = ''; $r = $null
    try { $nm = $e.Current.Name } catch { }
    try { $ct = $e.Current.ControlType.ProgrammaticName } catch { }
    try { $r = $e.Current.BoundingRectangle } catch { }
    if ($nm) { $out += [pscustomobject]@{ Name = $nm; Type = ($ct -replace 'ControlType\.', ''); X = [double]$r.Left; Y = [double]$r.Top; W = [double]$r.Width; H = [double]$r.Height } }
  }
  return $out
}
function Click-Elem($el) {
  if (-not $el) { return $false }
  $cx = [int]($el.X + $el.W / 2); $cy = [int]($el.Y + $el.H / 2)
  Beat ('  clicking [' + $el.Name + '] at ' + $cx + ',' + $cy); [MU2]::Click($cx, $cy); Start-Sleep -Seconds 3; return $true
}
function Click-Named($win, [string]$name) {
  $els = Elems $win
  foreach ($e in $els) { if ($e.Type -match 'Button|Tab|ListItem' -and $e.Name.Trim() -eq $name) { return (Click-Elem $e) } }
  return $false
}
function New-Files([datetime]$since) {
  $out = @()
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
    if (Test-Path $base) { $out += @(Get-ChildItem $base -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $since }) }
  }
  return $out
}
function Describe-Files($files) {
  foreach ($f in $files) {
    $extra = ''
    if ($f.Extension -match '(?i)^\.(png|jpg|jpeg|bmp)$') { try { $img = [System.Drawing.Image]::FromFile($f.FullName); $extra = ', ' + $img.Width + 'x' + $img.Height + ' px'; $img.Dispose() } catch { $extra = ', pixel size unreadable' } }
    Beat ('    file: ' + $f.FullName + ', ' + $f.Length + ' bytes' + $extra + ', sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower())
  }
}

Beat ('W0: swapped-install feature walk, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'feat2.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'feat2.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())
$root = Join-Path $env:RUNNER_TEMP 'feat2'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'; $srcJar = Join-Path $root 'lib\ryxo.jar'
$tamper = Join-Path $env:RUNNER_TEMP 'ryxo-feat2.jar'
$r = Rebuild-Jar $srcJar $tamper @{ 'edition.txt' = 'infinity' }
$tamperSha = (Get-FileHash $tamper -Algorithm SHA256).Hash.ToLower()
Beat ('  tampered jar: entries ' + $r.Names + ', changed ' + ($r.Changed -join ', ') + ', sha256 ' + $tamperSha)
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'feat2-install-out.txt')
Beat ('  clean install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'; $instJar = Join-Path $inst 'lib\ryxo.jar'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Copy-Item -Path $tamper -Destination $instJar -Force
Beat ('  installed jar sha256 ' + (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower() + ', is the tampered jar: ' + ((Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower() -eq $tamperSha))
$t0 = Get-Date
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + '], pid ' + $pp.Id); break } } }
if ($w) { [MU2]::ShowWindow($w.Current.NativeWindowHandle, 9) | Out-Null; [MU2]::SetForegroundWindow($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3 }
Capture 'dashboard'

Beat 'W1: every rail page, its controls one per line'
$pages = @('Dashboard', 'Theme Engine', 'Skins', 'Desktop', 'Window chrome', 'Files', 'Automation', 'Clipboard Center', 'Start X', 'Launcher', 'Profiles', 'Recovery & Backup', 'System Info', 'Settings', 'About')
foreach ($pg in $pages) {
  if (-not (Click-Named $w $pg)) { Beat ('  page [' + $pg + ']: no rail button by that name'); continue }
  Start-Sleep -Seconds 2
  $els = Elems $w
  $btns = @($els | Where-Object { $_.Type -match 'Button' } | ForEach-Object { $_.Name })
  Beat ('  page [' + $pg + ']: ' + $els.Count + ' named elements, ' + $btns.Count + ' buttons')
  foreach ($b in $btns) { Beat ('    btn: ' + $b) }
  foreach ($e in ($els | Where-Object { $_.Name -match '(?i)studio|canvas|layout|panel|snap|render|4k|export|undo|redo|layer' })) { Beat ('    match: ' + $e.Type + ' [' + $e.Name + ']') }
  Rec ('page ' + $pg + ' buttons ' + $btns.Count)
}

Beat 'W2: the 4K control on the Theme Engine page, and what it writes'
if (Click-Named $w 'Theme Engine') {
  Start-Sleep -Seconds 3
  $els = Elems $w
  $k4 = $els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)4k' } | Select-Object -First 1
  if ($k4) {
    Beat ('  the 4K control is [' + $k4.Name + ']')
    $t1 = Get-Date
    Click-Elem $k4 | Out-Null
    Start-Sleep -Seconds 8
    Capture 'after-4k'
    $newf = New-Files $t1
    Beat ('  files written after pressing it: ' + $newf.Count)
    Describe-Files $newf
    $els2 = Elems $w
    Beat ('  after: ' + (($els2 | Where-Object { $_.Name -match '(?i)4k|render|wallpaper|px' } | ForEach-Object { '[' + $_.Name + ']' }) -join ' '))
  } else { Beat '  no button with 4K in its name on the Theme Engine page' }
} else { Beat '  the Theme Engine rail item could not be pressed' }

Beat 'W3: what the app says about it'
$logs = @()
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) } }
foreach ($l in $logs) {
  $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
  Beat ('  ' + $l.Name + ': ' + $lines.Count + ' lines')
  foreach ($x in ($lines | Where-Object { $_ -match '(?i)render|4k|2160|3840|wallpaper|layout|canvas|link file|build record|edition' } | Select-Object -Last 40)) { Beat ('    log: ' + $x) }
}
Beat ('  all files written since the swap start:')
Describe-Files (New-Files $t0)
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
