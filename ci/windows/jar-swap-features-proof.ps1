<#
Does the Lite jar carry the Infinity code, or only the word? Install Lite, confirm it runs as Lite, swap in a jar whose
edition.txt says infinity, then try the two features main named: the visual studio page (canvas, panel, layout saved to a
file) and a theme render, reading the pixel size of the file it writes. Screenshots at every step; a visual finding needs
the pixels.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-feat.txt'
$Rec = Join-Path $OutDir 'feat-record.txt'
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
public class MU {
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
    if ($replace -and $replace.ContainsKey($e.FullName)) {
      $b = [System.Text.Encoding]::UTF8.GetBytes([string]$replace[$e.FullName]); $os.Write($b, 0, $b.Length); $changed += $e.FullName
    } else { $s2 = $e.Open(); $s2.CopyTo($os); $s2.Close() }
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
    $f = Join-Path $OutDir ('feat-' + $tag + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    $sz = (Get-Item $f).Length
    Beat ('  capture ' + $tag + ': ' + $f + ', ' + $sz + ' bytes, ' + $b.Width + 'x' + $b.Height + ' screen')
    Rec ('capture ' + $tag + ' ' + $sz + ' bytes')
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Win-Of([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $c)
}
function Find-App {
  $w = $null; $t = 0
  while ($t -lt 150 -and -not $w) {
    Start-Sleep -Seconds 3; $t += 3
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
      $x = Win-Of $p.Id
      if ($x) { $w = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + '], pid ' + $p.Id); break }
    }
  }
  if (-not $w) { Beat '  no window within 150 s' }
  return $w
}
function Elems($win) {
  $out = @()
  if (-not $win) { return $out }
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    $i++; if ($i -gt 400) { break }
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
  Beat ('  clicking [' + $el.Name + '] at ' + $cx + ',' + $cy + ' (' + [int]$el.W + 'x' + [int]$el.H + ')')
  [MU]::Click($cx, $cy); Start-Sleep -Seconds 3
  return $true
}
function Click-Named($win, [string]$name) {
  $els = Elems $win
  foreach ($e in $els) { if ($e.Type -match 'Button|Tab|ListItem' -and $e.Name.Trim() -eq $name) { return (Click-Elem $e) } }
  foreach ($e in $els) { if ($e.Name.Trim() -eq $name) { return (Click-Elem $e) } }
  return $false
}
function New-Files([datetime]$since) {
  $out = @()
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
    if (Test-Path $base) {
      $out += @(Get-ChildItem $base -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $since -and $_.Extension -match '(?i)^\.(png|jpg|jpeg|json|xml|layout|ryxo|txt)$' })
    }
  }
  return $out
}
function Describe-Files($files) {
  foreach ($f in $files) {
    $extra = ''
    if ($f.Extension -match '(?i)^\.(png|jpg|jpeg)$') {
      try { $img = [System.Drawing.Image]::FromFile($f.FullName); $extra = ', ' + $img.Width + 'x' + $img.Height + ' px'; $img.Dispose() } catch { $extra = ', pixel size unreadable' }
    }
    Beat ('    file: ' + $f.FullName + ', ' + $f.Length + ' bytes' + $extra + ', sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower())
  }
}

Beat ('V0: the feature test on a swapped install, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'feat.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'feat.zip'
$h = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $h + ', matches: ' + ($h -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'feat'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$srcJar = Join-Path $root 'lib\ryxo.jar'
Beat ('  shipped jar sha256 ' + (Get-FileHash $srcJar -Algorithm SHA256).Hash.ToLower())
$tamper = Join-Path $env:RUNNER_TEMP 'ryxo-feat.jar'
$r = Rebuild-Jar $srcJar $tamper @{ 'edition.txt' = 'infinity' }
$tamperSha = (Get-FileHash $tamper -Algorithm SHA256).Hash.ToLower()
Beat ('  tampered jar: entries ' + $r.Names + ', changed ' + ($r.Changed -join ', ') + ', sha256 ' + $tamperSha)
$o = Join-Path $OutDir 'feat-install-out.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $o
Beat ('  clean install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$instJar = Join-Path $inst 'lib\ryxo.jar'
Beat ('  install folder: ' + $inst + ', exists: ' + (Test-Path $inst) + ', files: ' + @(Get-ChildItem $inst -Recurse -File -ErrorAction SilentlyContinue).Count)
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Beat ('  launcher: ' + $(if ($bat.Count) { $bat[0].FullName } else { 'none' }))

Beat 'V1: start the clean Lite install and read what it says it is'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w1 = Find-App
if ($w1) { [MU]::ShowWindow($w1.Current.NativeWindowHandle, 9) | Out-Null; [MU]::SetForegroundWindow($w1.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2; Capture 'lite-clean' }
foreach ($e in (Elems $w1 | Where-Object { $_.Name -match '(?i)edition|v2\.0\.0' } | Select-Object -First 6)) { Beat ('  lite ui: ' + $e.Type + ' [' + $e.Name + ']') }
Beat ('  lite rail buttons: ' + ((Elems $w1 | Where-Object { $_.Type -match 'Button' } | ForEach-Object { $_.Name }) -join ' | '))
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Start-Sleep -Seconds 3

Beat 'V2: swap the jar and start again'
Copy-Item -Path $tamper -Destination $instJar -Force
Beat ('  installed jar sha256 now ' + (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower() + ', is the tampered jar: ' + ((Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower() -eq $tamperSha))
$t0 = Get-Date
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w2 = Find-App
if ($w2) { [MU]::ShowWindow($w2.Current.NativeWindowHandle, 9) | Out-Null; [MU]::SetForegroundWindow($w2.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3 }
Capture 'swapped-dashboard'
$els = Elems $w2
Beat ('  swapped ui edition lines: ' + (($els | Where-Object { $_.Name -match '(?i)edition|v2\.0\.0' } | Select-Object -First 6 | ForEach-Object { $_.Name }) -join ' | '))
$railButtons = @($els | Where-Object { $_.Type -match 'Button' } | ForEach-Object { $_.Name })
Beat ('  swapped rail buttons (' + $railButtons.Count + '): ' + ($railButtons -join ' | '))
Rec ('rail: ' + ($railButtons -join '|'))

Beat 'V3: feature 1, the visual studio page'
$vsNames = @('Visual Studio', 'Theme Studio', 'Studio')
$opened = $false
foreach ($n in $vsNames) { if (Click-Named $w2 $n) { Beat ('  pressed [' + $n + ']'); $opened = $true; break } }
if (-not $opened) { Beat '  none of the visual studio names exist on the rail on this install' }
Start-Sleep -Seconds 2
$page = Elems $w2
Beat ('  page elements: ' + $page.Count + '; buttons: ' + ((($page | Where-Object { $_.Type -match 'Button' }) | ForEach-Object { $_.Name }) -join ' | '))
foreach ($e in ($page | Where-Object { $_.Name -match '(?i)visual|studio|canvas|snap|layer|grid|undo|redo|save|layout|panel' } | Select-Object -First 40)) { Beat ('    page: ' + $e.Type + ' [' + $e.Name + '] at ' + [int]$e.X + ',' + [int]$e.Y + ' ' + [int]$e.W + 'x' + [int]$e.H) }
Capture 'visual-studio'
$canvas = $page | Where-Object { $_.Name -match '(?i)canvas' } | Select-Object -First 1
if (-not $canvas) { $canvas = $page | Sort-Object { $_.W * $_.H } -Descending | Select-Object -First 1 }
if ($canvas) {
  Beat ('  pressing on the canvas [' + $canvas.Name + '] at its centre')
  [MU]::Click([int]($canvas.X + $canvas.W / 2), [int]($canvas.Y + $canvas.H / 2)); Start-Sleep -Seconds 2
  Capture 'visual-studio-after-press'
  $after = Elems $w2
  Beat ('  after the press, buttons: ' + ((($after | Where-Object { $_.Type -match 'Button' }) | ForEach-Object { $_.Name }) -join ' | '))
  foreach ($e in ($after | Where-Object { $_.Name -match '(?i)panel|layer|snap|undo|redo|save' } | Select-Object -First 25)) { Beat ('    after: ' + $e.Type + ' [' + $e.Name + ']') }
  foreach ($n in @('Add panel', 'Add Panel', 'New panel', 'Save layout', 'Save', 'Save layout to file', 'Export layout')) {
    if (Click-Named $w2 $n) { Beat ('  pressed [' + $n + ']'); Start-Sleep -Seconds 2; Capture ('vs-' + ($n -replace ' ', '-')); break }
  }
} else { Beat '  no canvas element found on the page' }
Start-Sleep -Seconds 1
$new1 = New-Files $t0
Beat ('  files written since the swap start: ' + $new1.Count)
Describe-Files $new1

Beat 'V4: feature 2, a theme render'
$themesTried = @('Theme Engine', 'Themes', 'Theme Studio', 'Skins')
foreach ($n in $themesTried) { if (Click-Named $w2 $n) { Beat ('  pressed [' + $n + ']'); break } }
Start-Sleep -Seconds 3
Capture 'themes-page'
$tp = Elems $w2
Beat ('  themes page buttons: ' + ((($tp | Where-Object { $_.Type -match 'Button' }) | ForEach-Object { $_.Name }) -join ' | '))
$t1 = Get-Date
$rendered = $false
foreach ($n in @('Render', 'Render theme', 'Export', 'Export theme', 'Save image', 'Render at 4K', '4K', 'Render preview')) {
  if (Click-Named $w2 $n) { Beat ('  pressed [' + $n + ']'); $rendered = $true; break }
}
if (-not $rendered) {
  Beat '  no render or export control by those names; pressing the first theme card instead'
  $card = $tp | Where-Object { $_.Type -match 'Button' -and $_.Name -notmatch '(?i)^(settings|dashboard|desktop|files|themes|skins|studio|theme engine|theme studio|visual studio|launcher|profiles|automation|clipboard center|window chrome|start x|system info|about|maximize|minimize|close)$' } | Select-Object -First 1
  if ($card) { Click-Elem $card; Start-Sleep -Seconds 3; Capture 'theme-opened'
    foreach ($n in @('Render', 'Render theme', 'Export', 'Export theme', 'Save image', 'Render at 4K', '4K')) { if (Click-Named $w2 $n) { Beat ('  pressed [' + $n + '] after opening a theme'); $rendered = $true; break } } }
}
Start-Sleep -Seconds 5
Capture 'theme-rendered'
$new2 = New-Files $t1
Beat ('  files written after the render attempt: ' + $new2.Count)
Describe-Files $new2
Beat ('  render control pressed: ' + $rendered)
$logs = @()
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) } }
foreach ($l in $logs) {
  $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
  Beat ('  ' + $l.Name + ': ' + $lines.Count + ' lines')
  foreach ($x in ($lines | Where-Object { $_ -match '(?i)render|layout|visual studio|4k|2160|3840|canvas|snap|edition|not part of' } | Select-Object -Last 30)) { Beat ('    log: ' + $x) }
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
