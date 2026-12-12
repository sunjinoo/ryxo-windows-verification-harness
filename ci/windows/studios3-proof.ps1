<#
The five studios on a real Infinity install. Install the Infinity package, report the edition the app says it is and the
view class count from the installed jar, screenshot the rail, then open each studio by keyboard (focus plus Space and Enter)
and say for each whether a real page appears, what controls it has, and whether it throws. Then the same class count and a
rail screenshot on Max.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$UrlMax = '', [string]$Sha256Max = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-studios3.txt'
$Rec = Join-Path $OutDir 'studios3-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.IO.Compression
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

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class KB3 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, IntPtr dwExtraInfo);
  public static void Tap(byte vk) { keybd_event(vk, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60); keybd_event(vk, 0, 2, IntPtr.Zero); System.Threading.Thread.Sleep(120); }
  public static void Space() { Tap(0x20); }
  public static void Enter() { Tap(0x0D); }
}
"@
function App-Win([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  $best = $null; $bestArea = 0
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)^ryxo\s*-\s') { $best = $w; $bestArea = $area }
  }
  return $best
}
function Find-El($win, [string]$name, [string]$types) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n.Trim() -eq $name -and ($t -replace 'ControlType\.', '') -match $types) { return $e }
  }
  return $null
}
function Find-Like($win, [string]$pattern) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n -match $pattern -and ($t -replace 'ControlType\.', '') -match 'Button|MenuButton|ToggleButton|SplitButton|Hyperlink|ListItem') { return $e }
  }
  return $null
}
function Header($win) {
  $best = $null; $bestH = 0
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; $r=$null
    try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
    if ($n -and ($t -replace 'ControlType\.', '') -eq 'Text' -and [double]$r.Top -lt 160 -and [double]$r.Left -gt 240 -and [double]$r.Height -gt $bestH) { $best = $n; $bestH = [double]$r.Height }
  }
  if ($best) { return $best } else { return '(none)' }
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('s3-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Jar-Views([string]$jarPath) {
  $z = [System.IO.Compression.ZipFile]::OpenRead($jarPath)
  $names = @()
  foreach ($e in $z.Entries) { if ($e.FullName -like 'com/dsx/ui/views/*.class') { $names += ($e.FullName -split '/')[-1] } }
  $z.Dispose()
  return @($names | Sort-Object)
}
function Press($win, $el, [string]$label) {
  if (-not $el) { Beat ('  ' + $label + ': not found'); return $false }
  $en = $null; try { $en = $el.Current.IsEnabled } catch { }
  try { $el.SetFocus() } catch { Beat ('  could not focus ' + $label); return $false }
  Start-Sleep -Milliseconds 300
  [KB3]::Space(); Start-Sleep -Milliseconds 500; [KB3]::Enter()
  Start-Sleep -Seconds 2
  Beat ('  pressed ' + $label + ' (enabled=' + $en + ')')
  return $true
}
function Log-Since([datetime]$since) {
  $p = $null
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p = $c[0].FullName; break } } }
  if (-not $p) { return @() }
  $out = @()
  foreach ($l in @(Get-Content $p -ErrorAction SilentlyContinue | Select-Object -Last 300)) {
    if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') { $ts = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null); if ($ts -ge $since.AddSeconds(-2)) { $out += $l } }
  }
  return $out
}

Beat ('N0: the studios on Infinity, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'inf.zip') -UseBasicParsing -TimeoutSec 1800
$zip = Join-Path $env:RUNNER_TEMP 'inf.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'inf'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install infinity /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 's3-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
foreach ($l in @(Get-Content (Join-Path $OutDir 's3-install.txt') -ErrorAction SilentlyContinue | Where-Object { $_ -match '(?i)installed|Add or remove|edition' } | Select-Object -Last 4)) { Beat ('    out: ' + $l.Trim()) }
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$instJar = Join-Path $inst 'lib\ryxo.jar'
Beat ('  installed jar: ' + $instJar + ', exists: ' + (Test-Path $instJar) + ', sha256 ' + (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower())
$views = Jar-Views $instJar
Beat ('  view classes in the installed jar: ' + $views.Count)
foreach ($v in $views) { Beat ('    ' + $v) }
Rec ('infinity installed view classes ' + $views.Count)
$rec1 = Join-Path $inst 'build-record.txt'
if (Test-Path $rec1) { foreach ($l in @(Get-Content $rec1)) { Beat ('  installed record: ' + $l) } }
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $t = 0
while ($t -lt 180 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id; if ($x) { $w = $x; Beat ('  frame after ' + $t + ' s, [' + $x.Current.Name + ']'); break } } }
if (-not $w) { Beat '  no frame window'; Rec 'no frame'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4
Beat ('  the edition the app reports: window title [' + $w.Current.Name + '], page header [' + (Header $w) + ']')
Capture 'infinity-rail'
$railNames = @()
foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
  $n=''; $t2=''; try { $n = $e.Current.Name } catch { }; try { $t2 = $e.Current.ControlType.ProgrammaticName } catch { }
  if ($n -and ($t2 -replace 'ControlType\.', '') -match 'Button|MenuButton|ToggleButton|ListItem') { $railNames += $n.Trim() }
}
$railNames = @($railNames | Sort-Object -Unique)
Beat ('  every pressable control on the page (' + $railNames.Count + '): ' + ($railNames -join ' | '))
Rec ('rail ' + ($railNames -join '|'))

Beat 'N1: the five studios, by keyboard'
foreach ($pair in @(@('Theme Studio','(?i)^theme studio$'), @('Icon Studio','(?i)^icon studio$'), @('Studio (layout)','(?i)^studio$'), @('Widget Studio','(?i)^widget studio$'), @('Mod Forge','(?i)^mod forge$'))) {
  $label = $pair[0]; $pat = $pair[1]
  $el = Find-Like $w $pat
  if (-not $el) {
    Beat ('  ' + $label + ': no control with that name on this page or rail')
    Rec ($label + ' not found')
    continue
  }
  $before = Get-Date
  $hBefore = Header $w
  Press $w $el $label | Out-Null
  $hAfter = Header $w
  Beat ('  ' + $label + ': header before [' + $hBefore + '], after [' + $hAfter + ']')
  Rec ($label + ' -> ' + $hAfter)
  $shot = Capture ('studio-' + ($label -replace '[^A-Za-z0-9]', '-'))
  $ctl = @()
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t3=''; try { $n = $e.Current.Name } catch { }; try { $t3 = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and ($t3 -replace 'ControlType\.', '') -match 'Button|Slider|ComboBox|CheckBox|TextField|Text') { $ctl += (($t3 -replace 'ControlType\.', '') + ' [' + $n.Trim() + ']') }
  }
  Beat ('    controls on the page: ' + $ctl.Count)
  foreach ($c in ($ctl | Select-Object -First 30)) { Beat ('      ' + $c) }
  foreach ($x in (Log-Since $before | Where-Object { $_ -match '(?i)exception|error|fail|studio|canvas|layer|snap' } | Select-Object -First 12)) { Beat ('      log: ' + $x) }
  # back to the dashboard for the next one
  $dash = Find-El $w 'Dashboard' 'Button'
  if ($dash) { Press $w $dash 'rail Dashboard' | Out-Null }
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }

if ($UrlMax) {
  Beat 'N2: Max, the class count and the rail'
  Invoke-WebRequest -Uri $UrlMax -OutFile (Join-Path $env:RUNNER_TEMP 'max.zip') -UseBasicParsing -TimeoutSec 1800
  $mz = Join-Path $env:RUNNER_TEMP 'max.zip'
  Beat ('  downloaded: ' + (Get-Item $mz).Length + ' bytes, sha256 ' + (Get-FileHash $mz -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $mz -Algorithm SHA256).Hash.ToLower() -eq ([string]$Sha256Max).Trim().ToLower()))
  $mroot = Join-Path $env:RUNNER_TEMP 'max'
  if (Test-Path $mroot) { Remove-Item $mroot -Recurse -Force }
  Expand-Archive -Path $mz -DestinationPath $mroot -Force
  $msetup = Join-Path $mroot 'Setup.cmd'
  $mp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $msetup + '" /install max /quiet')) -WorkingDirectory $mroot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 's3-install-max.txt')
  Beat ('  Max install exit code: ' + $mp.ExitCode)
  $mjar = Join-Path $inst 'lib\ryxo.jar'
  Beat ('  Max installed jar sha256 ' + (Get-FileHash $mjar -Algorithm SHA256).Hash.ToLower())
  $mviews = Jar-Views $mjar
  Beat ('  view classes in the Max install: ' + $mviews.Count + '; studios: ' + (@($mviews | Where-Object { $_ -match 'Studio|Forge' }) -join ', '))
  Rec ('max view classes ' + $mviews.Count)
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
  $mw = $null; $t = 0
  while ($t -lt 180 -and -not $mw) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id; if ($x) { $mw = $x; Beat ('  Max frame after ' + $t + ' s, [' + $x.Current.Name + ']'); break } } }
  if ($mw) {
    [DS]::Focus($mw.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4
    Capture 'max-rail'
    $mnames = @()
    foreach ($e in $mw.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $t2=''; try { $n = $e.Current.Name } catch { }; try { $t2 = $e.Current.ControlType.ProgrammaticName } catch { }
      if ($n -and ($t2 -replace 'ControlType\.', '') -match 'Button|MenuButton|ToggleButton') { $mnames += $n.Trim() }
    }
    $mnames = @($mnames | Sort-Object -Unique)
    Beat ('  Max pressable controls (' + $mnames.Count + '): ' + ($mnames -join ' | '))
    Rec ('max rail ' + ($mnames -join '|'))
  }
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
