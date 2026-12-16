<#
The right-edge strip, decided: does it move with the window?

A column of about nine pixels of clipped glyphs sits between the content pane's scroll bar and the window frame at 1024
and at 1600 wide. Three readings decide what it is:

  1. Move the app window 200 px left on the 1600 screen and photograph it. A strip that moves with the window is the
     app's own content clipped by its frame; a strip that stays at the screen edge is another surface showing through.
  2. Crop 140 px from the window's right edge instead of 10, so the whole right-hand region is in frame and, if the
     strip is the edge of something wider, that thing can be read. Also crop the same band at 1024.
  3. Read the other windows the app owns - the desktop layer and the dock are separate top-level windows of the same
     process at the full screen rectangle - and print their elements in the right-hand band, named.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-rightedge2-' + $Edition + '.txt')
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
public static class RX {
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
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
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
  public static bool Move(IntPtr h, int x, int y) { return SetWindowPos(h, IntPtr.Zero, x, y, 0, 0, 0x0001 | 0x0004 | 0x0010); }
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
function Els-In([System.Windows.Automation.AutomationElement]$w) {
  $out = @()
  if (-not $w) { return $out }
  try { $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { return $out }
  foreach ($e in $all) {
    $nm = ''; $ct = ''
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $wd = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $wd = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; X = $x; Y = $y; W = $wd; H = $h }
  }
  return $out
}
function Crop([int]$fromX, [int]$toX, [string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = $toX - $fromX
    if ($w -lt 8) { Beat ('  the crop would be ' + $w + ' px wide; not taken'); return }
    $h = [int]$b.Height
    $src = New-Object System.Drawing.Bitmap([int]$b.Width, $h)
    $g1 = [System.Drawing.Graphics]::FromImage($src)
    $g1.CopyFromScreen(0, 0, 0, 0, $src.Size)
    $dst = New-Object System.Drawing.Bitmap(($w * 2), ($h * 2))
    $g2 = [System.Drawing.Graphics]::FromImage($dst)
    $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $g2.DrawImage($src, (New-Object System.Drawing.Rectangle(0, 0, ($w * 2), ($h * 2))), (New-Object System.Drawing.Rectangle($fromX, 0, $w, $h)), [System.Drawing.GraphicsUnit]::Pixel)
    $f = Join-Path $OutDir ('wide-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $dst.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
    $g1.Dispose(); $g2.Dispose(); $src.Dispose(); $dst.Dispose()
    Beat ('  the right-hand band from x=' + $fromX + ' to x=' + $toX + ' saved at 2x: ' + $f)
  } catch { Beat ('  the crop failed: ' + $_.Exception.Message) }
}
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('shot-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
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
function Win-Rect($w) {
  $r = $null; try { $r = $w.Current.BoundingRectangle } catch { }
  if (-not $r) { return $null }
  return [pscustomobject]@{ L = (SafeInt $r.X); T = (SafeInt $r.Y); R = (SafeInt ($r.X + $r.Width)); B = (SafeInt ($r.Y + $r.Height)) }
}
function Band($w, [int]$fromX, [int]$toX, [string]$tag) {
  # everything the app says is in the right-hand band, named, so a strip that is content has a name here and a strip that
  # is another surface does not
  $els = @(Els-In $w)
  $band = @($els | Where-Object { $_.X -ge $fromX -and $_.X -le $toX -and $_.W -gt 0 -and $_.H -gt 2 -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object X)
  Beat ('  ' + $tag + ': elements whose left edge is in x ' + $fromX + ' to ' + $toX + ': ' + $band.Count)
  foreach ($e in @($band | Select-Object -First 20)) { Beat ('    in band: ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  $cross = @($els | Where-Object { $_.X -lt $toX -and ($_.X + $_.W) -gt $toX -and $_.W -gt 0 -and $_.H -gt 2 -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object X)
  Beat ('  ' + $tag + ': elements that cross x=' + $toX + ' and are therefore cut by it: ' + $cross.Count)
  foreach ($e in @($cross | Select-Object -First 20)) { Beat ('    cut at ' + $toX + ': ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}
Beat ('X0: this machine: ' + [RX]::Screen())
Beat 'X1: install the edition from the package, with stdout and stderr kept'
$io = Join-Path $OutDir 'edge2-install-out.txt'; $ie = Join-Path $OutDir 'edge2-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))
foreach ($sz in @('1600x1200', '1024x768')) {
  Beat ('X2: ' + $sz)
  Beat ('  ' + [RX]::SetMode([int]($sz.Split('x')[0]), [int]($sz.Split('x')[1])))
  Start-Sleep -Seconds 3
  Beat ('  screen now: ' + [RX]::Screen())
  foreach ($pp in @(Get-Process -Name javaw,java -ErrorAction SilentlyContinue)) { & taskkill /f /pid $pp.Id 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  if (Test-Path $script:appLog) { Remove-Item $script:appLog -Force -ErrorAction SilentlyContinue }
  Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
  $w = $null; $t = 0
  while ($t -lt 90 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; $w = App-Window }
  if (-not $w) { Beat '  no Ryxo window appeared in 90 s at this size'; continue }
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
  $w = App-Window
  $r = Win-Rect $w
  Beat ('  the app window: ' + $r.L + ',' + $r.T + ' ' + ($r.R - $r.L) + 'x' + ($r.B - $r.T))
  $sw = 0
  if (Test-Path $script:appLog) {
    $last = @(Select-String -Path $script:appLog -Pattern 'RAILGEOM settled' | Select-Object -Last 1)
    if ($last.Count -gt 0 -and $last[0].Line -match 'sceneWidth=(\d+)') { $sw = [int]$Matches[1] }
  }
  Beat ('  the app says sceneWidth = ' + $sw + '; the window is ' + ($r.R - $r.L) + ' wide, so the frame is ' + (($r.R - $r.L) - $sw) + ' px')
  Shot ('before-' + $sz)
  Crop ([math]::Max(0, $r.R - 140)) $r.R ('before-' + $sz)
  Band $w ([math]::Max(0, $r.R - 140)) $r.R ('before-' + $sz)
  Beat '  X2b: move the app window 200 px left and photograph the same band'
  $hwnd = [IntPtr][long]0
  try { $hwnd = [IntPtr][long]$w.Current.NativeWindowHandle } catch { }
  Beat ('  the window handle: ' + $hwnd)
  if ($hwnd -ne [IntPtr]::Zero) {
    $ok = [RX]::Move($hwnd, ($r.L - 200), $r.T)
    Beat ('  SetWindowPos to x=' + ($r.L - 200) + ' returned ' + $ok)
    Start-Sleep -Seconds 4
    $w2 = App-Window
    $r2 = Win-Rect $w2
    Beat ('  the app window now: ' + $r2.L + ',' + $r2.T + ' ' + ($r2.R - $r2.L) + 'x' + ($r2.B - $r2.T))
    Shot ('moved-' + $sz)
    Crop ([math]::Max(0, $r2.R - 140)) $r2.R ('moved-' + $sz)
    Band $w2 ([math]::Max(0, $r2.R - 140)) $r2.R ('moved-' + $sz)
  } else { Beat '  the window has no native handle through UIA; nothing moved' }
  Beat '  X3: the other windows this app owns, and what each one holds in the right-hand band'
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $pid = 0
  try { $pid = [int]$w.Current.ProcessId } catch { }
  Beat ('  the app process id: ' + $pid)
  foreach ($tw2 in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; $cl = ''; $pp = 0
    try { $n = [string]$tw2.Current.Name } catch { }
    try { $cl = [string]$tw2.Current.ClassName } catch { }
    try { $pp = [int]$tw2.Current.ProcessId } catch { }
    $rr = Win-Rect $tw2
    $rect = 'no rect'
    if ($rr) { $rect = $rr.L.ToString() + ',' + $rr.T.ToString() + ' ' + ($rr.R - $rr.L).ToString() + 'x' + ($rr.B - $rr.T).ToString() }
    $mine = 'not the app'
    if ($pp -eq $pid -and $pid -ne 0) { $mine = 'THE APP' }
    Beat ('    window [' + $n + '] class [' + $cl + '] pid ' + $pp + ' rect ' + $rect + ' ' + $mine)
    if ($pp -eq $pid -and $pid -ne 0 -and $rr) {
      $els = @(Els-In $tw2)
      Beat ('      its elements: ' + $els.Count)
      $named = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' })
      Beat ('      named elements in the right-hand 140 px of that window (from x=' + ([math]::Max(0, $rr.R - 140)) + '):')
      foreach ($e in @($named | Where-Object { $_.X -ge ([math]::Max(0, $rr.R - 140)) } | Sort-Object X | Select-Object -First 20)) {
        Beat ('        ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H)
      }
    }
  }
  if (Test-Path $script:appLog) { Copy-Item $script:appLog (Join-Path $OutDir ('edge2-app-log-' + $sz + '.txt')) -Force }
}
Beat 'X9: done; the app left running and the display at the last size'
Beat 'done'
