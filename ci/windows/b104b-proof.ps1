<#
Is there a confirmation dialog behind "Set as desktop wallpaper"? Open Theme engine, press the 4K wallpapers tile,
select the wallpaper, press the button, then dump every top-level window of the process and every dialog, alert and
OK/Apply/Yes/Confirm control, screenshot what appears, press OK if it is there, and follow the wallpaper to the registry.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-b104b.txt'
$Rec = Join-Path $OutDir 'b104b-record.txt'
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

function Frames([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)
}
function Win-Of([int]$procId) {
  $best = $null; $bestArea = 0
  foreach ($w in (Frames $procId)) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)^ryxo\s*-\s') { $best = $w; $bestArea = $area }
  }
  return $best
}
function Elems($win) {
  $out = @()
  if (-not $win) { return $out }
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    $i++; if ($i -gt 900) { break }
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
    $f = Join-Path $OutDir ('b104b-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Header($win) {
  $els = Elems $win
  $h = $els | Where-Object { $_.Type -eq 'Text' -and $_.Y -lt 160 -and $_.X -gt 240 -and $_.W -gt 40 } | Sort-Object H -Descending | Select-Object -First 1
  if ($h) { return $h.Name } else { return '(none)' }
}
function Dump-Windows([int]$procId, [string]$tag) {
  Beat ('  every top-level window of the process (' + $tag + '):')
  $i = 0
  foreach ($w in (Frames $procId)) {
    $i++
    $n = ''; $r = $null; $ct = ''
    try { $n = $w.Current.Name } catch { }
    try { $r = $w.Current.BoundingRectangle } catch { }
    try { $ct = $w.Current.ControlType.ProgrammaticName } catch { }
    Beat ('    ' + $i + ': ' + ($ct -replace 'ControlType\.', '') + ' [' + $n + '] at ' + [int]$r.Left + ',' + [int]$r.Top + ' ' + [int]$r.Width + 'x' + [int]$r.Height)
    $d = @()
    try { $d = @($w.FindAll([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)))) } catch { }
    foreach ($b in $d) {
      $bn = ''; try { $bn = $b.Current.Name } catch { }
      if ($bn -match '(?i)^(ok|apply|yes|confirm|set|continue)$') { Beat ('      dialog button: [' + $bn + ']') }
    }
  }
}
function Log-Since([datetime]$since) {
  $p = $null
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
    if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p = $c[0].FullName; break } }
  }
  if (-not $p) { return @() }
  $out = @()
  foreach ($l in @(Get-Content $p -ErrorAction SilentlyContinue | Select-Object -Last 300)) {
    if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') {
      $ts = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null)
      if ($ts -ge $since.AddSeconds(-2)) { $out += $l }
    }
  }
  return $out
}

function Measure-Band([string]$png, [string]$tag) {
  try {
    $img = [System.Drawing.Bitmap]::FromFile($png)
    $x0 = 273; $x1 = [Math]::Min($img.Width - 10, 1213)
    $y0 = 248; $y1 = [Math]::Min($img.Height - 70, 712)
    $vals = New-Object System.Collections.ArrayList
    for ($y = $y0; $y -lt $y1; $y += 3) { for ($x = $x0; $x -lt $x1; $x += 3) { $c = $img.GetPixel($x, $y); $l = 0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B; $null = $vals.Add($l) } }
    $n = $vals.Count
    $mean = 0.0; foreach ($v in $vals) { $mean += $v }; $mean = $mean / $n
    $sq = 0.0; foreach ($v in $vals) { $sq += ($v - $mean) * ($v - $mean) }
    $sd = [Math]::Sqrt($sq / $n)
    Beat ('  band ' + $tag + ': box ' + $x0 + ',' + $y0 + ' to ' + $x1 + ',' + $y1 + ', ' + $n + ' sampled pixels, mean brightness ' + [Math]::Round($mean, 1) + ', standard deviation ' + [Math]::Round($sd, 1))
    $rect = New-Object System.Drawing.Rectangle($x0, $y0, ($x1 - $x0), ($y1 - $y0))
    $c2 = $img.Clone($rect, $img.PixelFormat)
    $f = Join-Path $OutDir ('b104b-band-' + $tag + '.png'); $c2.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $c2.Dispose()
    Beat ('  band crop ' + $tag + ': ' + $f)
    $img.Dispose()
    Rec ('band ' + $tag + ' mean ' + [Math]::Round($mean, 1) + ' sd ' + [Math]::Round($sd, 1))
  } catch { Beat ('  band measure ' + $tag + ' FAILED: ' + $_.Exception.Message) }
}

function Press-Named($win, [string]$name) {
  $el = (Elems $win) | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq $name } | Select-Object -First 1
  if (-not $el) { return $false }
  [DS]::Click($el.X + [int]($el.W / 2), $el.Y + [int]($el.H / 2)); Start-Sleep -Seconds 2
  return $true
}

Beat ('Z0: build 104, the wallpapers section, element by element, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'wa2.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'wa2.zip'
$root = Join-Path $env:RUNNER_TEMP 'wa2'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'wa2-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $procId = 0; $t = 0
while ($t -lt 150 -and -not $w) {
  Start-Sleep -Seconds 3; $t += 3
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w = $x; $procId = $pp.Id; Beat ('  frame after ' + $t + ' s, title [' + $x.Current.Name + '], pid ' + $pp.Id); break } }
}
if (-not $w) { Beat '  no frame window'; Rec 'no frame'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3
Press-Named $w 'Theme Engine' | Out-Null
Start-Sleep -Seconds 2
Beat ('  header after Theme Engine: [' + (Header $w) + ']')
Press-Named $w '4K wallpapers' | Out-Null
Start-Sleep -Seconds 3
Beat ('  header after the tile: [' + (Header $w) + ']')
$paneShot = Capture 'pane'
if ($paneShot) { Measure-Band $paneShot 'before' }
# select the wallpaper: press the preview image itself, then the tile again if that is what selects it
$els = Elems $w
$img = $els | Where-Object { $_.Name -match '(?i)13|4K wallpapers' -and $_.W -gt 100 } | Select-Object -First 1
if ($img) { Beat ('  pressing the preview/selection at ' + $img.X + ',' + $img.Y + ' ' + $img.W + 'x' + $img.H); [DS]::Click($img.X + [int]($img.W / 2), $img.Y + [int]($img.H / 2)); Start-Sleep -Seconds 2 }
Capture 'selected'
Dump-Windows $procId 'before the press'
$before = Get-Date
$pressed = $false
for ($i = 0; $i -lt 8 -and -not $pressed; $i++) {
  $cand = (Elems $w) | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq 'Set as desktop wallpaper' } | Select-Object -First 1
  if ($cand -and $cand.Y -gt 0 -and $cand.Y -lt 720) { [DS]::Click($cand.X + [int]($cand.W / 2), $cand.Y + [int]($cand.H / 2)); $pressed = $true; break }
  [DS]::WheelOne(600, 400, -1); Start-Sleep -Milliseconds 500
}
Beat ('  pressed Set as desktop wallpaper: ' + $pressed)
Start-Sleep -Seconds 3
Capture 'after-press'
Dump-Windows $procId 'after the press'
$dlg = (Elems $w) | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^(ok|apply|yes|confirm)$' } | Select-Object -First 1
if ($dlg) {
  Beat ('  a dialog button is there: [' + $dlg.Name + '] at ' + $dlg.X + ',' + $dlg.Y + '; pressing it')
  [DS]::Click($dlg.X + [int]($dlg.W / 2), $dlg.Y + [int]($dlg.H / 2))
  Start-Sleep -Seconds 8
  Capture 'after-ok'
  Dump-Windows $procId 'after OK'
} else { Beat '  no OK/Apply/Yes/Confirm button in any window of the process' }
$reg = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Beat '  the wallpapers section, every element with its rectangle:'
$all = Elems $w
$dump = Join-Path $OutDir 'b104b-elements.txt'
foreach ($e in $all) { Add-Content $dump ('{0,-12} [{1}] at {2},{3} {4}x{5}' -f $e.Type, $e.Name, $e.X, $e.Y, $e.W, $e.H) }
Beat ('  every named element written to ' + $dump + ' (' + $all.Count + ' rows)')
foreach ($e in ($all | Where-Object { $_.Y -gt 200 -and $_.X -gt 240 })) { Beat ('    ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
$cap = $all | Where-Object { $_.Name -match '(?i)reading from the package|could not be decoded' } | Select-Object -First 3
if ($cap) { foreach ($c in $cap) { Beat ('  caption candidate: [' + $c.Name + '] at ' + $c.X + ',' + $c.Y) } } else { Beat '  no caption element carries the reading or decoded text' }
$bg = Join-Path $env:APPDATA 'Ryxo\wallpapers\01.jpg'
if (Test-Path $bg) {
  Copy-Item -Path $bg -Destination (Join-Path $OutDir 'b104b-theme-background-01.jpg') -Force
  $f = Get-Item $bg
  $img = [System.Drawing.Image]::FromFile($f.FullName)
  Beat ('  the app theme background: ' + $f.FullName + ', ' + $f.Length + ' bytes, ' + $img.Width + 'x' + $img.Height + ' px, sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower() + ', copied into the artifact')
  $img.Dispose()
} else { Beat ('  no theme background at ' + $bg) }
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
