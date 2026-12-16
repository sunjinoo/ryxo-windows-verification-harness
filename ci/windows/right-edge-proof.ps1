<#
The right-edge strip: at 1024 wide there is text at the far right of the content area, cut off mid-character.

Three questions, answered by measurement rather than by looking: is the content pane wider than its viewport at this size;
does the strip disappear at 1400 and 1600 wide; is there a horizontal scrollbar, and what does the app's own log say about
the content width. And if something is there, the first few words of it, read from the accessibility tree, identify it.

Per size: the display is set, the app is started fresh, the app is waited for (window shown / RAILGEOM settled), then the
app's own RAILGEOM and SURFACES lines are printed verbatim, the window rectangle is printed, every element that reaches
past the scene's right edge is printed with its name and rectangle, every scroll bar is printed with its orientation, and
the strip itself is cropped out of the screenshot and saved enlarged so the pixels can be looked at.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Sizes = '1024x768,1400x1050,1600x1200'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-rightedge-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$code = @'
using System;
using System.Runtime.InteropServices;
public static class RE {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
    public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
    public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
    public int dmDisplayFlags; public int dmDisplayFrequency;
    public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
    public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplaySettingsW(string dev, int mode, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int ChangeDisplaySettingsW(ref DEVMODE dm, int flags);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  public static string SetMode(int w, int h) {
    DEVMODE t = new DEVMODE(); t.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    int i = 0; bool found = false;
    while (true) {
      DEVMODE q = new DEVMODE(); q.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettingsW(null, i, ref q)) { break; }
      if (q.dmPelsWidth == w && q.dmPelsHeight == h) { t = q; found = true; break; }
      i = i + 1;
    }
    if (!found) { return "the driver does not report " + w + "x" + h; }
    t.dmFields = 0x80000 | 0x100000;
    int rc = ChangeDisplaySettingsW(ref t, 0);
    return "ChangeDisplaySettings to " + w + "x" + h + " returned " + rc + " (0 means applied), screen now " + GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
  }
  public static string Screen() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
}
'@
try { Add-Type -TypeDefinition $code -ErrorAction Stop } catch { Beat ('  the display helper did not load: ' + $_.Exception.Message) }
function SafeInt($v) {
  $d = 0.0
  try { $d = [double]$v } catch { return 0 }
  if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 0 }
  if ($d -gt 100000) { return 100000 }
  if ($d -lt -100000) { return -100000 }
  return [int]$d
}
$script:appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$script:appData = Join-Path $env:APPDATA 'Ryxo'
$script:appLog = Join-Path $script:appData 'logs\ryxo.log'
$script:win = $null
function App-Window {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cands = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    if ($n -notmatch '(?i)ryxo') { continue }
    $r = $null; try { $r = $w.Current.BoundingRectangle } catch { }
    $area = 0
    if ($r) { $area = (SafeInt $r.Width) * (SafeInt $r.Height) }
    $score = 0
    if ($n -match '(?i)^ryxo\s*-\s*.+edition') { $score = 2 } elseif ($n -notmatch '(?i)^ryxo\s+desktop') { $score = 1 }
    $cands += [pscustomobject]@{ Win = $w; Title = $n; Area = $area; Score = $score }
  }
  $strict = @($cands | Where-Object { $_.Score -ge 2 })
  if ($strict.Count -eq 0) { return $null }
  return @($strict | Sort-Object Area -Descending)[0].Win
}
function Get-Els {
  if (-not $script:win) { return @() }
  $out = @()
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { return @() }
  foreach ($e in $all) {
    $nm = ''; $ct = ''; $ai = ''; $off = $false
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    try { $ai = [string]$e.Current.AutomationId } catch { }
    try { $off = [bool]$e.Current.IsOffscreen } catch { }
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $w = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $w = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; AutoId = $ai; X = $x; Y = $y; W = $w; H = $h; Off = $off }
  }
  return $out
}
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('edge-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
function Crop-Strip([int]$fromX, [int]$toX, [string]$tag) {
  # The strip itself, cut out of the screenshot and enlarged three times, so the pixels can be read rather than guessed at.
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = $toX - $fromX
    if ($w -lt 8) { Beat ('  the strip would be ' + $w + ' px wide; not cropped'); return }
    $h = [int]$b.Height
    $src = New-Object System.Drawing.Bitmap([int]$b.Width, $h)
    $g1 = [System.Drawing.Graphics]::FromImage($src)
    $g1.CopyFromScreen(0, 0, 0, 0, $src.Size)
    $dst = New-Object System.Drawing.Bitmap(($w * 3), ($h * 3))
    $g2 = [System.Drawing.Graphics]::FromImage($dst)
    $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g2.DrawImage($src, (New-Object System.Drawing.Rectangle(0, 0, ($w * 3), ($h * 3))), (New-Object System.Drawing.Rectangle($fromX, 0, $w, $h)), [System.Drawing.GraphicsUnit]::Pixel)
    $f = Join-Path $OutDir ('strip-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $dst.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
    $g1.Dispose(); $g2.Dispose(); $src.Dispose(); $dst.Dispose()
    Beat ('  the strip from x=' + $fromX + ' to x=' + $toX + ' saved at 3x: ' + $f)
  } catch { Beat ('  the strip could not be cropped: ' + $_.Exception.Message) }
}
function Log-Lines([string]$pattern, [string]$tag, [int]$max) {
  if (-not (Test-Path $script:appLog)) { Beat ('  ' + $tag + ': the app log is not there'); return }
  $m = @(Select-String -Path $script:appLog -Pattern $pattern)
  Beat ('  ' + $tag + ': ' + $m.Count + ' line(s) match [' + $pattern + ']')
  $i = 0
  foreach ($l in $m) { Beat ('    app: ' + $l.Line.Trim()); $i++; if ($i -ge $max) { Beat ('    ... ' + ($m.Count - $i) + ' more not printed'); break } }
}
function Scene-Width {
  # The app's own statement of its scene and its content viewport, read from the last RAILGEOM line it wrote.
  if (-not (Test-Path $script:appLog)) { return 0 }
  $last = @(Select-String -Path $script:appLog -Pattern 'RAILGEOM settled' | Select-Object -Last 1)
  if ($last.Count -eq 0) { $last = @(Select-String -Path $script:appLog -Pattern 'RAILGEOM startup' | Select-Object -Last 1) }
  if ($last.Count -eq 0) { return 0 }
  $t = $last[0].Line
  $sw = 0
  if ($t -match 'sceneWidth=(\d+)') { $sw = [int]$Matches[1] }
  Beat ('  the app says sceneWidth = ' + $sw + ' in its last RAILGEOM line')
  return $sw
}
function Kill-App {
  foreach ($pp in @(Get-Process -Name javaw,java -ErrorAction SilentlyContinue)) { & taskkill /f /pid $pp.Id 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  Beat ('  app processes left after the kill: ' + @(Get-Process -Name javaw,java -ErrorAction SilentlyContinue).Count)
}
Beat ('R0: this machine and the sizes asked for: ' + $Sizes)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  screen now: ' + [RE]::Screen())
Beat 'R1: install the edition from the package, with stdout and stderr kept'
$io = Join-Path $OutDir 'edge-install-out.txt'; $ie = Join-Path $OutDir 'edge-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 4)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Select-Object -Last 4)) { Beat ('    err: ' + $l) }
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))
$n = 0
foreach ($sz in ($Sizes -split ',')) {
  $n++
  $wh = $sz.Trim() -split 'x'
  $w = [int]$wh[0]; $h = [int]$wh[1]
  Beat ('R' + ($n + 1) + ': ' + $w + 'x' + $h)
  Beat ('  ' + [RE]::SetMode($w, $h))
  Start-Sleep -Seconds 3
  Beat ('  screen now: ' + [RE]::Screen())
  Kill-App
  if (Test-Path $script:appLog) { Remove-Item $script:appLog -Force -ErrorAction SilentlyContinue }
  $script:win = $null
  Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
  $t = 0
  while ($t -lt 90 -and -not $script:win) { Start-Sleep -Seconds 3; $t += 3; $script:win = App-Window }
  if (-not $script:win) { Beat '  no Ryxo window appeared in 90 s at this size'; continue }
  $tw = 0; $shown = $false
  while ($tw -lt 90) {
    Start-Sleep -Seconds 2; $tw += 2
    if (Test-Path $script:appLog) {
      $hits = @(Select-String -Path $script:appLog -Pattern 'window shown|RAILGEOM settled' -ErrorAction SilentlyContinue)
      if ($hits.Count -ge 2) { $shown = $true; break }
    }
  }
  Beat ('  the app said its window was shown after ' + $tw + ' s more: ' + $shown)
  Start-Sleep -Seconds 6
  $script:win = App-Window
  $r = $null; try { $r = $script:win.Current.BoundingRectangle } catch { }
  $wr = 'no rect'
  if ($r) { $wr = (SafeInt $r.X).ToString() + ',' + (SafeInt $r.Y).ToString() + ' ' + (SafeInt $r.Width).ToString() + 'x' + (SafeInt $r.Height).ToString() }
  Beat ('  the app window: ' + $wr)
  Shot ('window-' + $w + 'x' + $h)
  Beat '  the app''s own lines about the rail, the scene and its surfaces, verbatim'
  Log-Lines 'RAILGEOM|SURFACES' 'rail and surfaces' 40
  $sw = Scene-Width
  Log-Lines 'width|Width|clip|overflow|minWidth|prefWidth|fitToWidth' 'the app on width' 30
  $els = @(Get-Els)
  Beat ('  elements in the app tree: ' + $els.Count)
  # WHAT REACHES PAST THE SCENE'S RIGHT EDGE: this is the strip, if the strip is inside the app's tree.
  $over = @($els | Where-Object { $sw -gt 0 -and ($_.X + $_.W) -gt $sw -and $_.W -gt 0 -and $_.H -gt 3 })
  Beat ('  elements whose right edge passes the scene width (' + $sw + '): ' + $over.Count)
  foreach ($e in @($over | Sort-Object X -Descending | Select-Object -First 25)) {
    Beat ('    past the edge: ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + ' offscreen ' + $e.Off)
  }
  # THE COLUMN ITSELF: anything at all sitting in the last 60 px before the window's right edge.
  $edgeFrom = 0
  if ($sw -gt 0) { $edgeFrom = $sw - 60 }
  $strip = @($els | Where-Object { $_.X -ge $edgeFrom -and $_.W -gt 0 -and $_.H -gt 3 -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object X)
  Beat ('  elements sitting in the last 60 px of the scene (from x=' + $edgeFrom + '): ' + $strip.Count)
  foreach ($e in @($strip | Select-Object -First 25)) {
    Beat ('    near the edge: ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H)
  }
  # SCROLL BARS: a horizontal one would mean the pane is wider than its viewport and can be scrolled to.
  $bars = @($els | Where-Object { $_.Type -match '(?i)scrollbar' })
  Beat ('  scroll bars in the app tree: ' + $bars.Count)
  foreach ($b in $bars) {
    $orient = ''
    try { $orient = [string]$b.W -eq '' } catch { }
    $o = 'unknown'
    if ($b.W -gt $b.H) { $o = 'horizontal' } elseif ($b.H -gt $b.W) { $o = 'vertical' }
    Beat ('    scroll bar [' + $b.Name + '] at ' + $b.X + ',' + $b.Y + ' ' + $b.W + 'x' + $b.H + ' orientation by shape: ' + $o)
  }
  # the pixels: the whole window, and the strip beside it, enlarged
  Crop-Strip ([math]::Max(0, $sw - 30)) ([math]::Max(0, (SafeInt $r.X) + (SafeInt $r.Width))) ('strip-' + $w + 'x' + $h)
}
Beat 'R9: done; the app left running and the display left at the last size'
Beat 'done'
