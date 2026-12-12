<#
Press "Set as desktop wallpaper" on a clean Lite install and follow the file: what the app logs it set, what the registry
says the desktop wallpaper is, and what that file actually is (bytes, sha256, pixel size), compared with the 13.jpg the
package carries. Separates "the preview cannot draw it" from "the app cannot read it".
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite', [string]$Screen = '1024x768',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-wallapply.txt'
$Rec = Join-Path $OutDir 'wallapply-record.txt'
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
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)
  $best = $null; $bestArea = 0
  foreach ($w in $all) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)^ryxo\s*-\s') { $best = $w; $bestArea = $area }
  }
  if ($best) { return $best }
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $c)
}
function Elems($win) {
  $out = @()
  if (-not $win) { return $out }
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    $i++; if ($i -gt 800) { break }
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
    $f = Join-Path $OutDir ('wallapply-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f + ', ' + (Get-Item $f).Length + ' bytes'); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Header($win) {
  $els = Elems $win
  $h = $els | Where-Object { $_.Type -eq 'Text' -and $_.Y -lt 160 -and $_.X -gt 240 -and $_.W -gt 40 } | Sort-Object H -Descending | Select-Object -First 1
  if ($h) { return $h.Name }
  return '(no header found)'
}
function Press($win, [string]$name) {
  $els = Elems $win
  $el = $els | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq $name } | Select-Object -First 1
  if (-not $el) { Beat ('  no button named [' + $name + '] on this page'); return $false }
  Beat ('  pressing [' + $name + '] at ' + ($el.X + [int]($el.W / 2)) + ',' + ($el.Y + [int]($el.H / 2)) + ' (' + $el.W + 'x' + $el.H + ')')
  [DS]::Click($el.X + [int]($el.W / 2), $el.Y + [int]($el.H / 2)); Start-Sleep -Seconds 3
  Beat ('  the page header now reads [' + (Header $win) + ']')
  return $true
}
function Describe([string]$path) {
  if (-not $path -or -not (Test-Path $path)) { Beat ('    ' + $path + ': not on disk'); return }
  $f = Get-Item $path
  $px = ''
  if ($f.Extension -match '(?i)^\.(jpg|jpeg|png|bmp)$') { try { $img = [System.Drawing.Image]::FromFile($f.FullName); $px = ', ' + $img.Width + 'x' + $img.Height + ' px'; $img.Dispose() } catch { $px = ', pixel size unreadable' } }
  Beat ('    ' + $f.FullName + ', ' + $f.Length + ' bytes' + $px + ', sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower())
  Rec ('file ' + $f.FullName + ' ' + $f.Length + $px)
}

Beat ('X0: the wallpaper apply, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'wa.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'wa.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())
$root = Join-Path $env:RUNNER_TEMP 'wa'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'wallapply-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
Beat ('  installed jar sha256 ' + (Get-FileHash (Join-Path $inst 'lib\ryxo.jar') -Algorithm SHA256).Hash.ToLower())
$pkg13 = Join-Path $inst 'assets\wallpapers\4K wallpapers\13.jpg'
Beat '  the 13.jpg inside the installed package:'
Describe $pkg13
Beat ('  the desktop wallpaper the registry holds before any press: ' + (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper)
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + ']'); break } } }
if (-not $w) { Beat '  no window, nothing further can happen'; Rec 'no window'; exit 1 }
$r = $w.Current.BoundingRectangle
Beat ('  window rectangle: ' + [int]$r.Left + ',' + [int]$r.Top + ' ' + [int]$r.Width + 'x' + [int]$r.Height)
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3
Capture 'before'
Press $w 'Theme Engine' | Out-Null
Start-Sleep -Seconds 2
Press $w '4K wallpapers' | Out-Null
Start-Sleep -Seconds 2
Capture 'section'
# scroll the page until the Set as desktop wallpaper button has a rectangle inside the window
$btn = $null
for ($i = 0; $i -lt 10 -and -not $btn; $i++) {
  $els = Elems $w
  $cand = $els | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq 'Set as desktop wallpaper' } | Select-Object -First 1
  if ($cand -and $cand.H -gt 0 -and $cand.Y -gt 0 -and $cand.Y -lt [int]$r.Height) { $btn = $cand; break }
  if ($cand) { Beat ('  the button is at y ' + $cand.Y + ', outside the window; scrolling') }
  [DS]::WheelOne(600, 400, -1); Start-Sleep -Milliseconds 500
}
if (-not $btn) { Beat '  the Set as desktop wallpaper button never came inside the window; nothing was pressed'; Rec 'no button in view'; Capture 'no-button'; exit 1 }
Beat ('  the button is in view at ' + $btn.X + ',' + $btn.Y + ' ' + $btn.W + 'x' + $btn.H)
$before = Get-Date
[DS]::Click($btn.X + [int]($btn.W / 2), $btn.Y + [int]($btn.H / 2))
Start-Sleep -Seconds 8
Beat ('  pressed it at ' + (Get-Date -Format 'HH:mm:ss') + ', header now [' + (Header $w) + ']')
Capture 'after-press'
Start-Sleep -Seconds 6
Capture 'after-6s'
Beat '  the registry says the desktop wallpaper is:'
Beat ('    ' + (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper)
$reg = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Describe $reg
Beat '  files written since the press:'
foreach ($f in @(Get-ChildItem (Join-Path $env:APPDATA 'Ryxo') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $before })) {
  $px = ''
  if ($f.Extension -match '(?i)^\.(jpg|jpeg|png|bmp)$') { try { $img = [System.Drawing.Image]::FromFile($f.FullName); $px = ', ' + $img.Width + 'x' + $img.Height + ' px'; $img.Dispose() } catch { } }
  Beat ('    ' + $f.FullName + ', ' + $f.Length + ' bytes' + $px + ', sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower())
}
Beat '  the app log around the press:'
$logs = @()
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $logs += @(Get-ChildItem $base -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) } }
foreach ($l in $logs) {
  $lines = @(Get-Content $l.FullName -ErrorAction SilentlyContinue)
  Beat ('  ' + $l.FullName + ': ' + $lines.Count + ' lines')
  foreach ($x in ($lines | Where-Object { $_ -match '(?i)wallpaper|SPI_SETDESKWALLPAPER|reading from|bytes=' } | Select-Object -Last 25)) { Beat ('    log: ' + $x) }
  foreach ($x in ($lines | Select-Object -Last 12)) { Beat ('    tail: ' + $x) }
}
# the desktop itself, with the app minimised, so the wallpaper is what is on screen
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Start-Sleep -Seconds 4
Capture 'desktop'
Beat 'done'
