<#
Three modes, one script, each on its own clean machine:
  visualstudio - install Infinity, open Visual Studio by keyboard, dump every control uncapped, screenshot
  maxclean     - install Max on a clean machine: jar sha256, class count, window title, rail, screenshot
  overinstall  - install Infinity, confirm it, then install Max over it, then report title, jar sha256, class count
#>
param(
  [string]$Mode = 'visualstudio', [string]$Url = '', [string]$Sha256 = '', [string]$UrlMax = '', [string]$Sha256Max = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-' + $Mode + '.txt')
$Rec = Join-Path $OutDir ('mode-' + $Mode + '-record.txt')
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
public class KB4 {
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
    $f = Join-Path $OutDir ('m-' + $Mode + '-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Jar-Facts([string]$jarPath) {
  $sha = (Get-FileHash $jarPath -Algorithm SHA256).Hash.ToLower()
  $z = [System.IO.Compression.ZipFile]::OpenRead($jarPath)
  $views = @()
  foreach ($e in $z.Entries) { if ($e.FullName -like 'com/dsx/ui/views/*.class') { $views += ($e.FullName -split '/')[-1] } }
  $z.Dispose()
  return [pscustomobject]@{ Sha = $sha; Views = @($views | Sort-Object) }
}
function Press($win, $el, [string]$label) {
  if (-not $el) { Beat ('  ' + $label + ': not found'); return $false }
  try { $el.SetFocus() } catch { Beat ('  could not focus ' + $label); return $false }
  Start-Sleep -Milliseconds 300
  [KB4]::Space(); Start-Sleep -Milliseconds 500; [KB4]::Enter()
  Start-Sleep -Seconds 2
  Beat ('  pressed ' + $label)
  return $true
}
function Install-Pkg([string]$zipPath, [string]$edition, [string]$tag) {
  $r = Join-Path $env:RUNNER_TEMP ('x-' + $tag)
  if (Test-Path $r) { Remove-Item $r -Recurse -Force }
  Expand-Archive -Path $zipPath -DestinationPath $r -Force
  $s = Join-Path $r 'Setup.cmd'
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $s + '" /install ' + $edition + ' /quiet')) -WorkingDirectory $r -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir ('install-' + $tag + '.txt'))
  Beat ('  install ' + $edition + ' exit code: ' + $p.ExitCode)
  foreach ($l in @(Get-Content (Join-Path $OutDir ('install-' + $tag + '.txt')) -ErrorAction SilentlyContinue | Where-Object { $_ -match '(?i)installed\.|Add or remove programs:' } | Select-Object -Last 3)) { Beat ('    out: ' + $l.Trim()) }
  return $p.ExitCode
}
function Start-App([string]$inst) {
  $bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
  if ($bat.Count -eq 0) { Beat '  no launcher'; return $null }
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
  $w = $null; $t = 0
  while ($t -lt 180 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id; if ($x) { $w = $x; Beat ('  frame after ' + $t + ' s, [' + $x.Current.Name + ']'); break } } }
  if ($w) { [DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4 }
  return $w
}
function Kill-App { foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }; Start-Sleep -Seconds 4 }

$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$instJar = Join-Path $inst 'lib\ryxo.jar'
Beat ('M0: mode ' + $Mode + ', ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))

if ($Mode -eq 'visualstudio' -or $Mode -eq 'overinstall') {
  Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'inf.zip') -UseBasicParsing -TimeoutSec 1800
  $z1 = Join-Path $env:RUNNER_TEMP 'inf.zip'
  Beat ('  infinity zip: ' + (Get-Item $z1).Length + ' bytes, sha256 ' + (Get-FileHash $z1 -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $z1 -Algorithm SHA256).Hash.ToLower() -eq ([string]$Sha256).Trim().ToLower()))
  Install-Pkg $z1 'infinity' 'infinity' | Out-Null
  $f1 = Jar-Facts $instJar
  Beat ('  installed jar sha256 ' + $f1.Sha + ', view classes ' + $f1.Views.Count + ', studios: ' + (@($f1.Views | Where-Object { $_ -match 'Studio|Forge' }) -join ', '))
  Rec ('infinity jar ' + $f1.Sha + ' views ' + $f1.Views.Count)
}

if ($Mode -eq 'visualstudio') {
  $w = Start-App $inst
  if (-not $w) { Rec 'no frame'; exit 1 }
  Beat ('  title [' + $w.Current.Name + '], header [' + (Header $w) + ']')
  Capture 'rail'
  $vs = Find-El $w 'Visual Studio' 'Button|MenuButton|ToggleButton'
  $before = Get-Date
  Press $w $vs 'Visual Studio' | Out-Null
  Beat ('  header after Visual Studio: [' + (Header $w) + ']')
  Capture 'visual-studio'
  $dump = Join-Path $OutDir ('visual-studio-controls-' + $Mode + '.txt')
  $i = 0
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; $r=$null
    try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
    if (-not $n) { continue }
    $i++
    $line = ('{0,-14} [{1}] at {2},{3} {4}x{5}' -f ($t -replace 'ControlType\.', ''), $n.Trim(), [int]$r.Left, [int]$r.Top, [int]$r.Width, [int]$r.Height)
    Add-Content $dump $line
    if ($i -le 200) { Beat ('    ' + $line) }
  }
  Beat ('  every control written to ' + $dump + ' (' + $i + ' rows)')
  Beat '  the log around the press:'
  $p2 = $null
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p2 = $c[0].FullName; break } } }
  if ($p2) { foreach ($l in @(Get-Content $p2 -ErrorAction SilentlyContinue | Select-Object -Last 120 | Where-Object { $_ -match '(?i)visual|studio|canvas|snap|layer|undo|redo|layout|exception|error' })) { Beat ('    ' + $l) } }
  Kill-App
}

if ($Mode -eq 'maxclean' -or $Mode -eq 'overinstall') {
  if ($Mode -eq 'overinstall') { Beat '  (Max is installed over the Infinity install that is already there)' }
  Invoke-WebRequest -Uri $UrlMax -OutFile (Join-Path $env:RUNNER_TEMP 'max.zip') -UseBasicParsing -TimeoutSec 1800
  $z2 = Join-Path $env:RUNNER_TEMP 'max.zip'
  Beat ('  max zip: ' + (Get-Item $z2).Length + ' bytes, sha256 ' + (Get-FileHash $z2 -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $z2 -Algorithm SHA256).Hash.ToLower() -eq ([string]$Sha256Max).Trim().ToLower()))
  Install-Pkg $z2 'max' 'max' | Out-Null
  $f2 = Jar-Facts $instJar
  Beat ('  installed jar sha256 after the Max install: ' + $f2.Sha + ', view classes ' + $f2.Views.Count + ', studios: ' + (@($f2.Views | Where-Object { $_ -match 'Studio|Forge' }) -join ', '))
  Rec ('max jar ' + $f2.Sha + ' views ' + $f2.Views.Count)
  $rec1 = Join-Path $inst 'build-record.txt'
  if (Test-Path $rec1) { foreach ($l in @(Get-Content $rec1)) { Beat ('  installed record: ' + $l) } }
  $w2 = Start-App $inst
  if ($w2) {
    Beat ('  title [' + $w2.Current.Name + '], header [' + (Header $w2) + ']')
    Capture 'rail'
    $names = @()
    foreach ($e in $w2.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
      if ($n -and ($t -replace 'ControlType\.', '') -match 'Button|MenuButton|ToggleButton') { $names += $n.Trim() }
    }
    $names = @($names | Sort-Object -Unique)
    Beat ('  pressable controls (' + $names.Count + '): ' + ($names -join ' | '))
    Rec ('rail ' + ($names -join '|'))
    Kill-App
  } else { Rec 'no frame after max' }
}
Beat 'done'
