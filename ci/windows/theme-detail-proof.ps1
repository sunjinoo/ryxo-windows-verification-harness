<#
The skin library page: what each card actually says, and whether the capture renders.

Install the edition from the package, start it, open the Application Skin Library page by clicking its rail item, then read
every named element the page exposes with its position, so each card's own lines sit in the log in reading order. Screenshot
the page, scroll it and read and screenshot again, until the card list stops changing. Count what the installed jar carries
as well, so "the resources are in the package" and "the page reads them" stay separate readings.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$ThemeId = 'arctic-white'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-themedetail-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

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
try { $null = [DS]::Screen(); Beat ('  the win32 helper compiled: the screen reads ' + [DS]::Screen()) } catch { Beat ('  the win32 helper did NOT compile: ' + $_.Exception.Message) }

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p + ' (' + $b.Width + 'x' + $b.Height + ')')
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$appLog = Join-Path $cfg 'logs\ryxo.log'

function App-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -notmatch 'TaskbarWatchdog') } | ForEach-Object { [int]$_.ProcessId })
}
function App-Window {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { return $f }
  }
  return ''
}

function Get-Elements {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          $ct = ''
          try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $ai = ''
          try { $ai = $el.Current.AutomationId } catch { }
          $r = $el.Current.BoundingRectangle
          $isImg = ($ct -match 'Image')
          if ((-not $nm) -and (-not $isImg)) { continue }
          $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; AutoId = [string]$ai; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}

function Clean-Name([string]$s) {
  $t = $s -replace "`r", ' ' -replace "`n", ' / '
  if ($t.Length -gt 140) { $t = $t.Substring(0, 140) + '...' }
  return $t
}

function Dump-Page([string]$label, [string]$tag) {
  Beat ('  ' + $label + ': every named element the app exposes, in reading order (top to bottom, left to right)')
  $els = @(Get-Elements)
  Beat ('    elements: ' + $els.Count)
  foreach ($e in ($els | Sort-Object Y, X)) {
    $t = $e.Type -replace 'ControlType\.', ''
    if ($t -eq 'Image') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' IMAGE'); continue }
    $id = ''
    if ($e.AutoId) { $id = ' #' + $e.AutoId }
    Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t + $id + ' [' + (Clean-Name $e.Name) + ']')
  }
  $ver = @($els | Where-Object { $_.Name -match 'Visually verified' })
  $none = @($els | Where-Object { $_.Name -match 'No capture from the running application yet' })
  $sevens = @($ver | Where-Object { $_.Name -match 'Visually verified\s+7\s*/\s*7' })
  Beat ('    ' + $tag + ' summary: lines saying "Visually verified": ' + $ver.Count + ', of those reading 7/7: ' + $sevens.Count + ', lines saying "No capture from the running application yet": ' + $none.Count)
  $vals = @($ver | ForEach-Object { ($_.Name -replace '.*Visually verified\s*', '').Trim() } | Sort-Object -Unique)
  if ($vals.Count -gt 0) { Beat ('    ' + $tag + ' distinct counts: ' + ($vals -join ' | ')) }
  return $els
}

Beat ('K0: this machine and the package, edition asked for: ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen() + '; package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))

Beat 'K1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 4)) { Beat ('    out: ' + $l) }
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))

Beat 'D1: how the package starts the app'
$cmd = Join-Path $appDir 'Ryxo.cmd'
if (Test-Path $cmd) {
  Beat ('  the launcher is ' + $cmd + ', ' + (Get-Item $cmd).Length + ' bytes')
  foreach ($l in (Get-Content $cmd -ErrorAction SilentlyContinue)) { if ($l.Trim() -ne '') { Beat ('    launcher: ' + $l) } }
} else { Beat ('  there is no Ryxo.cmd at ' + $cmd) }

Beat ('D2: start the app straight on a theme detail with -Ddsx.detail=' + $ThemeId + ' and --nav=themes')
$env:JAVA_TOOL_OPTIONS = '-Ddsx.detail=' + $ThemeId
Beat ('  JAVA_TOOL_OPTIONS is ' + $env:JAVA_TOOL_OPTIONS)
$t0 = Get-Date
$sp = $null
if (Test-Path $cmd) {
  $sp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '" --nav=themes')) -WorkingDirectory $appDir -PassThru
} else {
  Beat '  no launcher to start'
}
$aw = ''; $t = 0
while ($t -lt 40 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  the app window exists after ' + $t + ' s: [' + $aw + ']')
if (-not $aw) { Beat '  the app did not put a window up; stopping here'; Beat 'done'; exit 0 }
$q = $aw.Split('|')
Start-Sleep -Seconds 6
Shot ('themedetail-' + $Edition + '-1-detail.png')
Beat ('  window: ' + $q[3] + ' rect ' + $q[4] + ', foreground ' + [DS]::Foreground())

Beat 'D3: what the page shows'
$els = @(Get-Elements)
$imgs = @($els | Where-Object { $_.Type -match 'Image' -and $_.W -gt 1 -and $_.H -gt 1 } | Sort-Object Y, X)
Beat ('  named elements ' + $els.Count + ', images with a real size ' + $imgs.Count)
foreach ($im in $imgs) { Beat ('    IMAGE ' + $im.W + 'x' + $im.H + ' at ' + $im.X + ',' + $im.Y) }
$words = @($els | Where-Object { $_.Name -match '(?i)capture|drawn|preview|edition|theme|real' })
Beat ('  text mentioning capture, drawn, preview, edition, theme or real: ' + $words.Count)
foreach ($x in ($words | Select-Object -First 40)) { Beat ('    ' + $x.W + 'x' + $x.H + ' at ' + $x.X + ',' + $x.Y + ' [' + (Clean-Name $x.Name) + ']') }
Beat '  every named element, in reading order'
foreach ($e in ($els | Sort-Object Y, X)) {
  $t2 = $e.Type -replace 'ControlType\.', ''
  if ($t2 -eq 'Image') { continue }
  if ($e.Name) { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t2 + ' [' + (Clean-Name $e.Name) + ']') }
}
if (Test-Path $appLog) {
  $hits = @(Select-String -Path $appLog -Pattern '(?i)detail|theme|preview|capture|nav' -ErrorAction SilentlyContinue)
  Beat ('  app log lines about detail, theme, preview, capture or nav: ' + $hits.Count)
  foreach ($l in ($hits | Select-Object -Last 40)) { Beat ('    log: ' + $l.Line) }
}

Beat 'D4: the click path a real person would use, in a 1280x800 window'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 2
Remove-Item Env:\JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$sp2 = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 40 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  the app window exists after ' + $t + ' s: [' + $aw + ']')
if ($aw) {
  Beat ('  display put to 1280x800: ' + [DS]::SetMode(1280, 800))
  Start-Sleep -Seconds 3
  $aw = App-Window
  $q2 = $aw.Split('|')
  Beat ('  window now: [' + $aw + ']')
  $els2 = @(Get-Elements)
  $nav = $null
  foreach ($e in $els2) { if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and $e.Name.Trim() -eq 'Theme Engine') { $nav = $e; break } }
  if ($nav) { [DS]::Click($nav.X + [int]$nav.W / 2, $nav.Y + [int]$nav.H / 2); Start-Sleep -Seconds 3 }
  Beat '  clicking the middle of the first theme card mockup at 390,610'
  [DS]::Click(390, 610)
  Start-Sleep -Seconds 3
  Shot ('themedetail-' + $Edition + '-2-click-path.png')
  $els3 = @(Get-Elements)
  $imgs3 = @($els3 | Where-Object { $_.Type -match 'Image' -and $_.W -gt 1 -and $_.H -gt 1 } | Sort-Object Y, X)
  Beat ('  after the click: named elements ' + $els3.Count + ', images with a real size ' + $imgs3.Count)
  foreach ($im in ($imgs3 | Select-Object -First 10)) { Beat ('    IMAGE ' + $im.W + 'x' + $im.H + ' at ' + $im.X + ',' + $im.Y) }
  $w3 = @($els3 | Where-Object { $_.Name -match '(?i)capture|drawn|preview|edition' })
  foreach ($x in ($w3 | Select-Object -First 20)) { Beat ('    ' + $x.W + 'x' + $x.H + ' at ' + $x.X + ',' + $x.Y + ' [' + (Clean-Name $x.Name) + ']') }
}

Beat 'D5: done; the app stopped'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | ForEach-Object { Beat ('  taskkill: ' + [string]$_) } }
Beat ('  app processes left: ' + (App-Pids).Count)
Beat 'done'
