<#
What is drawn in the band under BUNDLED WALLPAPERS on the Theme engine page? Installs the shipped Lite package, opens
the page, scrolls to that section, captures the screen at the resolution asked for, writes down every control with its
rectangle, crops the band, and reads the app's own log at that moment. Runs on a clean install, no jar is touched.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite', [string]$Screen = '1280x800',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-streaks-' + $Screen + '.txt')
$Rec = Join-Path $OutDir ('streaks-record-' + $Screen + '.txt')
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.IO.Compression.FileSystem


$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class DS {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
    public int dmFields;
    public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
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
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);

  public static string Mode(int i) {
    DEVMODE d = new DEVMODE();
    d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettingsW(null, i, ref d)) { return null; }
    return d.dmPelsWidth + "x" + d.dmPelsHeight;
  }
  public static string SetMode(int w, int h) {
    DEVMODE t = new DEVMODE();
    t.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    int i = 0; bool found = false;
    while (true) {
      DEVMODE q = new DEVMODE();
      q.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettingsW(null, i, ref q)) { break; }
      if (q.dmPelsWidth == w && q.dmPelsHeight == h) { t = q; found = true; break; }
      i = i + 1;
    }
    if (!found) { return "the driver does not report " + w + "x" + h; }
    t.dmFields = 0x80000 | 0x100000;
    int rc = ChangeDisplaySettingsW(ref t, 0);
    return "ChangeDisplaySettings to " + w + "x" + h + " returned " + rc + " (0 means the change was applied), screen now " + GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
  }
  public static string Screen() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static void WheelOne(int x, int y, int dir) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0800, 0, 0, (dir < 0 ? -120 : 120), IntPtr.Zero);
    System.Threading.Thread.Sleep(200);
  }
  public static bool Focus(long h) { return SetForegroundWindow(new IntPtr(h)); }
  private static List<string> allw;
  private static bool AllCb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) { return true; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    long style = GetWindowLongPtr(h, -16).ToInt64();
    long ex = GetWindowLongPtr(h, -20).ToInt64();
    allw.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + style.ToString("X8") + "|" + ex.ToString("X8"));
    return true;
  }
  public static string[] Windows() {
    allw = new List<string>();
    EnumWindows(new EnumProc(AllCb), IntPtr.Zero);
    return allw.ToArray();
  }
  public static string Foreground() {
    IntPtr h = GetForegroundWindow();
    if (h == IntPtr.Zero) { return "no window holds the foreground"; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    return "hwnd " + h.ToInt64() + ", pid " + pid + ", class [" + c.ToString() + "], title [" + t.ToString() + "], rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue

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
    $i++; if ($i -gt 700) { break }
    $nm = ''; $ct = ''; $r = $null
    try { $nm = $e.Current.Name } catch { }
    try { $ct = $e.Current.ControlType.ProgrammaticName } catch { }
    try { $r = $e.Current.BoundingRectangle } catch { }
    if ($nm) { $out += [pscustomobject]@{ Name = $nm; Type = ($ct -replace 'ControlType\.', ''); X = [int]$r.Left; Y = [int]$r.Top; W = [int]$r.Width; H = [int]$r.Height } }
  }
  return $out
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('streaks-' + $Screen + '-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f + ', ' + (Get-Item $f).Length + ' bytes, ' + $b.Width + 'x' + $b.Height); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Crop([string]$src, [string]$tag, [int]$x, [int]$y, [int]$w, [int]$h) {
  try {
    $img = [System.Drawing.Image]::FromFile($src)
    if ($x -lt 0) { $x = 0 }; if ($y -lt 0) { $y = 0 }
    if ($x + $w -gt $img.Width) { $w = $img.Width - $x }
    if ($y + $h -gt $img.Height) { $h = $img.Height - $y }
    if ($w -le 0 -or $h -le 0) { Beat ('  crop ' + $tag + ' skipped, region is empty'); $img.Dispose(); return $null }
    $rect = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
    $c = $img.Clone($rect, $img.PixelFormat)
    $f = Join-Path $OutDir ('streaks-' + $Screen + '-crop-' + $tag + '.png')
    $c.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
    Beat ('  crop ' + $tag + ': ' + $f + ', from ' + $x + ',' + $y + ' ' + $w + 'x' + $h + ', ' + (Get-Item $f).Length + ' bytes')
    $c.Dispose(); $img.Dispose()
    return $f
  } catch { Beat ('  crop ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}

Beat ('S0: the band under BUNDLED WALLPAPERS, screen ' + $Screen + ', ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Beat ('  screen now: ' + [DS]::Screen())
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'streaks.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'streaks.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'streaks'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$jar = Join-Path $root 'lib\ryxo.jar'
Beat ('  shipped jar sha256 ' + (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower() + ' (this run does not change it)')
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir ('streaks-install-' + $Screen + '.txt'))
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
Beat ('  install folder: ' + $inst + ', files: ' + @(Get-ChildItem $inst -Recurse -File -ErrorAction SilentlyContinue).Count + ', installed jar sha256 ' + (Get-FileHash (Join-Path $inst 'lib\ryxo.jar') -Algorithm SHA256).Hash.ToLower())
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + ']'); break } } }
if ($w) { [DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3 }
Capture 'dashboard'
$els = Elems $w
$te = $els | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq 'Theme Engine' } | Select-Object -First 1
if ($te) { [DS]::Click($te.X + [int]($te.W / 2), $te.Y + [int]($te.H / 2)); Start-Sleep -Seconds 4; Beat '  pressed Theme Engine' } else { Beat '  no Theme Engine button' }
Capture 'theme-engine-top'
$tile = $null
$els2 = Elems $w
$tile = $els2 | Where-Object { $_.Name -match '(?i)4K wallpapers' } | Select-Object -First 1
if ($tile) { Beat ('  the 4K wallpapers tile is at ' + $tile.X + ',' + $tile.Y + ' ' + $tile.W + 'x' + $tile.H) }
# scroll the page so the band below the tile is in view
for ($i = 0; $i -lt 4; $i++) { [DS]::WheelOne([int]([DS]::Screen().Split('x')[0]) / 2, 400, -1); Start-Sleep -Milliseconds 400 }
Start-Sleep -Seconds 2
$shot = Capture 'theme-engine-scrolled'
Start-Sleep -Seconds 10
Capture 'theme-engine-after-10s'
$els3 = Elems $w
$f = Join-Path $OutDir ('streaks-' + $Screen + '-elements.txt')
foreach ($e in $els3) { Add-Content $f ('{0,-12} [{1}] at {2},{3} {4}x{5}' -f $e.Type, $e.Name, $e.X, $e.Y, $e.W, $e.H) }
Beat ('  every named element written to ' + $f + ' (' + $els3.Count + ' rows)')
Beat ('  elements whose rectangle sits in the band below the tile (y > 300, x > 220):')
foreach ($e in ($els3 | Where-Object { $_.Y -gt 300 -and $_.X -gt 220 -and $e.W -gt 0 } | Select-Object -First 40)) { Beat ('    ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
# the band: from under the tile down to the window bottom, page column only
$bandTop = 320
if ($tile) { $bandTop = $tile.Y + $tile.H + 8 }
if ($shot) {
  Crop $shot 'band' 230 $bandTop 780 380 | Out-Null
  Crop $shot 'band-left' 230 $bandTop 260 380 | Out-Null
}
$logs = @()
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) } }
foreach ($l in $logs) {
  $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
  Beat ('  ' + $l.FullName + ': ' + $lines.Count + ' lines')
  foreach ($x in ($lines | Select-Object -Last 30)) { Beat ('    log: ' + $x) }
  foreach ($x in ($lines | Where-Object { $_ -match '(?i)render|card|wallpaper|image|exception|error|fail|scroll|virtual' } | Select-Object -Last 25)) { Beat ('    log-match: ' + $x) }
}
Beat 'done'
