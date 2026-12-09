<#
The desktop as the app finds it. This script does not pick a size to make something visible: it walks the sizes the
display driver reports, and at each one it reads the taskbar from its window handle, the app window rect, the sidebar
items by name and rect from the accessibility tree, the tray windows, and the app's own geometry lines. Every line
printed is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-settings.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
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
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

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
  public static string Probe(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    RECT r; GetWindowRect(h, out r);
    return "handle " + h.ToInt64() + ", " + (IsWindowVisible(h) ? "visible" : "hidden") + ", rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
  public static bool Visible(string cls) {
    IntPtr h = FindWindowW(cls, null);
    return h != IntPtr.Zero && IsWindowVisible(h);
  }
  public static bool Hide(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return false; }
    return ShowWindow(h, 0);
  }
  public static bool Show(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return false; }
    return ShowWindow(h, 5);
  }
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  private static List<string> tops;
  private static bool TopCb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) { return true; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    tops.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom);
    return true;
  }
  public static string[] Windows() {
    tops = new List<string>();
    EnumWindows(new EnumProc(TopCb), IntPtr.Zero);
    return tops.ToArray();
  }
  private static List<string> kids;
  private static bool KidCb(IntPtr h, IntPtr l) {
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    kids.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + (IsWindowVisible(h) ? "visible" : "hidden"));
    return true;
  }
  public static string[] Children(string cls) {
    kids = new List<string>();
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return new string[0]; }
    EnumChildWindows(h, new EnumProc(KidCb), IntPtr.Zero);
    return kids.ToArray();
  }
  public static string TextOf(long h) {
    StringBuilder t = new StringBuilder(512);
    GetWindowTextW(new IntPtr(h), t, 512);
    return t.ToString();
  }
  public static string[] ChildrenH(long h) {
    kids = new List<string>();
    EnumChildWindows(new IntPtr(h), new EnumProc(KidCb), IntPtr.Zero);
    return kids.ToArray();
  }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static void Wheel(int x, int y, int notches) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(300);
    mouse_event(0x0800, 0, notches * 120, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(300);
  }
  public static void Hover(int x, int y) {
    SetCursorPos(x - 12, y - 6);
    System.Threading.Thread.Sleep(250);
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(250);
    SetCursorPos(x + 2, y + 1);
  }
  public static string TrayWindows() {
    List<string> found = new List<string>();
    foreach (string cls in new string[] { "TrayNotifyWnd", "TrayClockWClass", "TrayInputIndicatorWClass", "TopLevelWindowForOverflowXamlIsland", "NotifyIconOverflowWindow", "tooltips_class32", "SunAwtTrayIcon" }) {
      IntPtr h = FindWindowW(cls, null);
      if (h != IntPtr.Zero) {
        RECT r; GetWindowRect(h, out r);
        found.Add(cls + ": handle " + h.ToInt64() + ", " + (IsWindowVisible(h) ? "visible" : "hidden") + ", rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom);
      } else {
        found.Add(cls + ": absent");
      }
    }
    return string.Join(" | ", found.ToArray());
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue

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
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$settings = Join-Path $cfg ('settings-' + $Edition + '.json')
$appLog = Join-Path $cfg 'logs\ryxo.log'

function App-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -notmatch 'TaskbarWatchdog') } | ForEach-Object { [int]$_.ProcessId })
}
function Watchdogs {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and $_.CommandLine -match 'TaskbarWatchdog' })
}
function StateFiles {
  return @(Get-ChildItem -Path $cfg -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'taskbar' })
}
function Set-HideTaskbar([bool]$on) {
  if (-not (Test-Path $settings)) { Beat '  there is no settings file, so the setting was not written'; return }
  try { $j = Get-Content $settings -Raw | ConvertFrom-Json } catch { Beat ('  the settings file is not JSON: ' + $_.Exception.Message); return }
  if (-not ($j.PSObject.Properties.Name -contains 'ui')) { $j | Add-Member -NotePropertyName ui -NotePropertyValue (New-Object psobject) -Force }
  $j.ui | Add-Member -NotePropertyName hideTaskbar -NotePropertyValue $on -Force
  $j | ConvertTo-Json -Depth 12 | Set-Content -Path $settings -Encoding utf8
  $back = Get-Content $settings -Raw | ConvertFrom-Json
  Beat ('  ui.hideTaskbar written as ' + $on + ', read back from the file as ' + $back.ui.hideTaskbar)
}
function Reset-Clean([string]$label) {
  Beat ($label)
  foreach ($p in Watchdogs) { & taskkill /f /pid $p.ProcessId 2>&1 | ForEach-Object { Beat ('    taskkill the watchdog: ' + [string]$_) } }
  foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
  Start-Sleep -Seconds 2
  foreach ($f in StateFiles) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
  if (-not [DS]::Visible('Shell_TrayWnd')) { Beat ('  the taskbar was not visible, so the harness shows it: ' + [DS]::Show('Shell_TrayWnd')) }
  Beat ('  state files left: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count + '; app processes: ' + (App-Pids).Count)
}
function App-Window {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { return $f }
  }
  return ''
}
function LogGrep([string]$label, [string]$pattern) {
  Beat $label
  if (-not (Test-Path $appLog)) { Beat '  there is no app log'; return }
  $lines = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  $hit = @($lines | Where-Object { $_ -match $pattern })
  Beat ('  ' + $hit.Count + ' app log lines match /' + $pattern + '/, the last of them:')
  $from = [math]::Max(0, $hit.Count - 10)
  for ($i = $from; $i -lt $hit.Count; $i++) { Beat ('    ' + $hit[$i]) }
}

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

function Get-AppElements {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = $el.Current.Name
          if ($nm -and $nm.Trim().Length -gt 0) {
            $r = $el.Current.BoundingRectangle
            $state = ''
            try { $tp = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern); if ($tp) { $state = [string]$tp.Current.ToggleState } } catch { }
            $out = $out + [pscustomobject]@{ Name = $nm; Type = $el.Current.ControlType.ProgrammaticName; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Off = $el.Current.IsOffscreen; State = $state }
          }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}

function Get-ScrollFacts {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $ct = $el.Current.ControlType.ProgrammaticName
          $r = $el.Current.BoundingRectangle
          if ($ct -match 'ScrollBar') {
            $out = $out + [pscustomobject]@{ Kind = 'bar'; Type = $ct; Name = $el.Current.Name; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Horiz = ''; HorizPct = ''; Vert = ''; VertPct = ''; Off = $el.Current.IsOffscreen }
          }
          $sp = $null
          if ($el.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern, [ref]$sp)) {
            if ($sp) {
              $out = $out + [pscustomobject]@{ Kind = 'scrollable'; Type = $ct; Name = $el.Current.Name; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Horiz = [string]$sp.Current.HorizontallyScrollable; HorizPct = [string]$sp.Current.HorizontalScrollPercent; Vert = [string]$sp.Current.VerticallyScrollable; VertPct = [string]$sp.Current.VerticalScrollPercent; Off = $el.Current.IsOffscreen }
            }
          }
        }
      }
    }
  } catch { Beat ('  the scroll facts could not be read: ' + $_.Exception.Message) }
  return $out
}

function Tray-Inside {
  $kids = @([DS]::Children('Shell_TrayWnd'))
  $line = ''
  foreach ($cls in @('TrayNotifyWnd', 'TrayClockWClass', 'TrayInputIndicatorWClass')) {
    $hit = @($kids | Where-Object { $_ -match ('\|' + $cls + '\|') })
    if ($hit.Count -eq 0) { $line = $line + $cls + ': not a child of the taskbar | ' }
    else {
      foreach ($k in $hit) {
        $f = $k.Split('|')
        $line = $line + $cls + ': child handle ' + $f[0] + ' at ' + $f[4] + ', ' + $f[5]
        $sub = @([DS]::ChildrenH([long]$f[0]))
        $line = $line + ', its own children: ' + $sub.Count
        if ($sub.Count -gt 0) { $line = $line + ' (' + (($sub | ForEach-Object { $_.Split('|')[2] + ' at ' + $_.Split('|')[4] + ' ' + $_.Split('|')[5] }) -join '; ') + ')' }
        $line = $line + ' | '
      }
    }
  }
  return $line
}

Beat 'R0: this machine, and every display mode the driver reports'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
$modes = @()
for ($i = 0; $i -lt 200; $i++) {
  $m = [DS]::Mode($i)
  if (-not $m) { break }
  $modes = $modes + $m
}
Beat ('  the driver reports ' + $modes.Count + ' modes: ' + (($modes | Select-Object -Unique) -join ', '))
$screenStart = [DS]::Screen()
Beat ('  the screen before anything: ' + $screenStart)
Beat ('  the tray windows before anything: ' + [DS]::TrayWindows())
Shot 'r0-start.png'

Beat 'R0b: the app has to be on this machine before any size is measured'
Beat ('  the start menu shortcut is there: ' + (Test-Path $lnk) + '; the install folder is there: ' + (Test-Path $appDir))
if (-not (Test-Path $lnk)) {
  if ($Root -and (Test-Path (Join-Path $Root 'Setup.cmd'))) {
    Beat '  it is not installed here, so it is installed from the package first'
    $io = Join-Path $OutDir 'settings-install-output.txt'
    $ie = Join-Path $OutDir 'settings-install-error.txt'
    $ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
    $idone = $ip.WaitForExit(300000)
    $icode = 'still running'
    if ($idone) { $icode = $ip.ExitCode }
    Beat ('  that install exited: ' + $idone + ', exit code ' + $icode)
    if (-not $idone) { & taskkill /T /F /PID $ip.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
    if (Test-Path $io) {
      $il = @(Get-Content $io -ErrorAction SilentlyContinue)
      Beat ('  what it printed, verbatim, the last 25 of ' + $il.Count + ' lines:')
      $from2 = [math]::Max(0, $il.Count - 25)
      for ($i2 = $from2; $i2 -lt $il.Count; $i2++) { Beat ('    ' + $il[$i2]) }
    }
    if (Test-Path $ie) { Beat '  its error stream, verbatim:'; foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
    Beat ('  the start menu shortcut is there now: ' + (Test-Path $lnk) + '; the install folder is there: ' + (Test-Path $appDir))
  } else {
    Beat '  no package root was given, so the app cannot be installed here and nothing below can be measured'
    Beat 'done'
    exit 0
  }
}
if (-not (Test-Path $lnk)) { Beat '  still no start menu shortcut, so the app cannot be started and nothing below can be measured'; Beat 'done'; exit 0 }
if (-not (Test-Path $settings)) {
  Beat '  there is no settings file yet, so the app is started once to write one'
  $lp0 = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the shortcut, pid ' + $lp0.Id)
  $t1 = 0
  while ($t1 -lt 60) { Start-Sleep -Seconds 1; $t1 = $t1 + 1; if ((App-Window) -ne '') { break } }
  Beat ('  a window after ' + $t1 + ' s: ' + (App-Window))
  Start-Sleep -Seconds 6
  foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
  Start-Sleep -Seconds 3
  Beat ('  the settings file is there now: ' + (Test-Path $settings))
}
if (Test-Path $settings) {
  Beat ('  the whole settings file the app runs with [' + $settings + '], verbatim:')
  Get-Content $settings | ForEach-Object { Beat ('    ' + $_) }
} else { Beat ('  no settings file at ' + $settings) }

$sizes = @(@(1024, 768), @(1366, 768), @(1600, 900), @(1920, 1080), @(1280, 800), @(2560, 1440))
$summary = @()
$n = 0
foreach ($sz in $sizes) {
  $n = $n + 1
  $w = [int]$sz[0]; $h = [int]$sz[1]
  Beat ('R' + $n + ': the desktop at ' + $w + 'x' + $h)
  if (-not ($modes -contains ($w.ToString() + 'x' + $h))) {
    Beat ('  the driver does not offer ' + $w + 'x' + $h + ', so nothing at this size was measured')
    $summary = $summary + ('{0}x{1}: not offered by this display driver (it reports {2})' -f $w, $h, (($modes | Select-Object -Unique) -join ', '))
    continue
  }
  Beat ('  ' + [DS]::SetMode($w, $h))
  Start-Sleep -Seconds 3
  $screen = [DS]::Screen()
  Beat ('  screen now: ' + $screen + ' (asked for ' + $w + 'x' + $h + ')')
  Beat ('  the taskbar: ' + [DS]::Probe('Shell_TrayWnd'))
  Beat ('  the tray windows, top level: ' + [DS]::TrayWindows())
  Beat ('  the tray inside the taskbar: ' + (Tray-Inside))
  Reset-Clean ('  a known state at ' + $screen)
  Beat ('  the taskbar with nothing running: ' + [DS]::Probe('Shell_TrayWnd'))
  Set-HideTaskbar $true
  Beat '  starting the app'
  $lp = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the shortcut, pid ' + $lp.Id)
  $t = 0
  while ($t -lt 60) {
    Start-Sleep -Seconds 1
    $t = $t + 1
    if ((App-Window) -ne '') { break }
  }
  $aw = App-Window
  if ($aw -eq '') {
    Beat '  no app window appeared within 60 s'
    $summary = $summary + ('{0}x{1}: no window' -f $w, $h)
    foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
    if (-not [DS]::Visible('Shell_TrayWnd')) { Beat ('  the harness shows the taskbar: ' + [DS]::Show('Shell_TrayWnd')) }
    foreach ($f in StateFiles) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
    Set-HideTaskbar $false
    continue
  }
  $q = $aw.Split('|')
  $wr = $q[4].Split(',')
  $wLeft = [int]$wr[0]; $wTop = [int]$wr[1]; $wRight = [int]$wr[2]; $wBottom = [int]$wr[3]
  Beat ('  the app window after ' + $t + ' s: hwnd ' + $q[0] + ', title ' + $q[3] + ', rect ' + $q[4])
  Beat ('  the screen is ' + $screen + ', so the window is ' + ($wRight - $wLeft) + ' wide and ' + ($wBottom - $wTop) + ' tall, its left edge at ' + $wLeft + ' and its bottom edge at ' + $wBottom)
  LogGrep '  the desktop layer geometry the app itself logged' 'screen|resolution|geometry|surface|dock|taskbar|monitor|px|size'
  Beat '  reading the hide from the taskbar handle, up to 25 s from the start of the app'
  $t0 = Get-Date
  $hid = $null
  while (((Get-Date) - $t0).TotalSeconds -lt 25) {
    if (-not [DS]::Visible('Shell_TrayWnd')) { $hid = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
    Start-Sleep -Milliseconds 250
  }
  Beat ('  the taskbar read hidden after ' + $hid + ' s, and now reads: ' + [DS]::Probe('Shell_TrayWnd'))
  Beat ('  the state files now: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count)
  Shot ('r' + $n + '-' + $w + 'x' + $h + '-dashboard.png')
  $els = @()
  $t2 = 0
  while ($t2 -lt 30) {
    $els = @(Get-AppElements)
    if ($els.Count -ge 100) { break }
    Start-Sleep -Seconds 2
    $t2 = $t2 + 2
  }
  Beat ('  the accessibility tree had ' + $els.Count + ' named elements after ' + $t2 + ' s of waiting')
  if ($els.Count -eq 0) { Start-Sleep -Seconds 8; $els = @(Get-AppElements); Beat ('  read again after another 8 s: ' + $els.Count + ' named elements') }
  Start-Sleep -Seconds 2
  Shot ('r' + $n + '-' + $w + 'x' + $h + '-dashboard2.png')
  $side = @($els | Where-Object { $_.X -ge ($wLeft - 5) -and $_.X -lt ($wLeft + 260) } | Sort-Object Y)
  Beat ('  elements in the sidebar column: ' + $side.Count + ', the window is ' + $wLeft + ',' + $wTop + ',' + $wRight + ',' + $wBottom)
  $below = @()
  foreach ($e in $side) {
    $verdict = 'inside'
    if ($e.Off) { $verdict = 'offscreen' }
    elseif (($e.Y + $e.H) -gt $wBottom) { $verdict = 'below the window edge'; $below = $below + $e.Name }
    Beat ('    [' + $e.Type + '] name [' + $e.Name + '] x ' + $e.X + ' y ' + $e.Y + ' h ' + $e.H + ' -> ' + $verdict)
  }
  Beat ('  sidebar items below the visible edge: ' + $below.Count + ' (' + ($below -join '; ') + ')')
  if ($side.Count -gt 0) {
    $minX = ($side | Measure-Object -Property X -Minimum).Minimum
    $maxR = ($side | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
    Beat ('  the sidebar items run from x ' + $minX + ' to x ' + $maxR + ', so the column they fill is ' + ($maxR - $minX) + ' px wide, with the window left edge at ' + $wLeft + ' and the window right edge at ' + $wRight)
    $outOf = @($side | Where-Object { $_.Off -or $_.X -lt $wLeft -or (($_.X + $_.W) -gt $wRight) })
    Beat ('  sidebar items offscreen or outside the window horizontally: ' + $outOf.Count + $(if ($outOf.Count -gt 0) { ' (' + (($outOf | ForEach-Object { $_.Name }) -join '; ') + ')' } else { '' }))
  }
  $sf = @(Get-ScrollFacts)
  Beat ('  scroll facts the window exposes: ' + $sf.Count + ' entries')
  foreach ($s in $sf) {
    if ($s.Kind -eq 'bar') { Beat ('    scroll bar [' + $s.Type + '] name [' + $s.Name + '] x ' + $s.X + ' y ' + $s.Y + ' ' + $s.W + 'x' + $s.H + ' offscreen ' + $s.Off) }
    else { Beat ('    scrollable [' + $s.Type + '] name [' + $s.Name + '] x ' + $s.X + ' y ' + $s.Y + ' ' + $s.W + 'x' + $s.H + ' horizontal ' + $s.Horiz + ' at ' + $s.HorizPct + ' percent, vertical ' + $s.Vert + ' at ' + $s.VertPct + ' percent') }
  }
  $flatBars = @($sf | Where-Object { $_.Kind -eq 'bar' -and $_.H -le 24 -and $_.W -gt $_.H })
  Beat ('  scroll bars lying flat (wider than tall, so horizontal): ' + $flatBars.Count + $(if ($flatBars.Count -gt 0) { ' (' + (($flatBars | ForEach-Object { $_.X.ToString() + ',' + $_.Y.ToString() + ' ' + $_.W.ToString() + 'x' + $_.H.ToString() }) -join '; ') + ')' } else { '' }))
  $hs = @($sf | Where-Object { $_.Kind -eq 'scrollable' -and $_.Horiz -eq 'True' })
  Beat ('  panes that report themselves horizontally scrollable: ' + $hs.Count + $(if ($hs.Count -gt 0) { ' (' + (($hs | ForEach-Object { '[' + $_.Type + '] [' + $_.Name + '] ' + $_.W + ' wide' }) -join '; ') + ')' } else { '' }))
  $sw = 'the Settings page was not opened'
  $settingsEl = $null
  foreach ($e in $side) { if (($e.Type -match 'Button') -and ($e.Name -match '(?i)^\s*settings\s*$|الإعدادات')) { $settingsEl = $e; break } }
  if (($settingsEl -ne $null) -and (($settingsEl.Y + $settingsEl.H) -gt $wBottom)) {
    $preY = $settingsEl.Y
    Beat ('  the Settings button is below the edge at y ' + $preY + ', so the wheel is tried: three notches down in the middle of the column')
    [DS]::Wheel(($wLeft + 120), [int](($wTop + $wBottom) / 2), -3)
    Start-Sleep -Seconds 2
    $elsAfter = @(Get-AppElements)
    $setAfter = $null
    foreach ($e in $elsAfter) { if (($e.Type -match 'Button') -and ($e.Name -match '(?i)^\s*settings\s*$')) { $setAfter = $e; break } }
    if ($setAfter -eq $null) { Beat ('  after the wheel the tree has ' + $elsAfter.Count + ' named elements and no Settings button') }
    else {
      Beat ('  after the wheel the Settings button is at y ' + $setAfter.Y + ' h ' + $setAfter.H + ' with the window bottom at ' + $wBottom + ': ' + $(if (($setAfter.Y + $setAfter.H) -gt $wBottom) { 'still below the visible edge' } else { 'inside the window now' }))
      Shot ('r' + $n + '-' + $w + 'x' + $h + '-scrolled.png')
      if (($setAfter.Y + $setAfter.H) -le $wBottom) { $settingsEl = $setAfter; $sw = 'reached only by scrolling: the button moved from y ' + $preY + ' to y ' + $setAfter.Y }
    }
  }
  if ($settingsEl -eq $null) {
    Beat '  no element in the sidebar column is named Settings, so the page was not opened'
    $sw = 'no Settings item in the sidebar tree'
  } elseif (($settingsEl.Y + $settingsEl.H) -gt $wBottom) {
    Beat ('  the Settings item sits at y ' + $settingsEl.Y + ' h ' + $settingsEl.H + ' and the window bottom is ' + $wBottom + ', so it is below the visible edge and cannot be clicked')
    $sw = 'the Settings item is below the visible edge at y ' + $settingsEl.Y + ' h ' + $settingsEl.H + ' (window bottom ' + $wBottom + ')'
  } else {
    $cx = $settingsEl.X + [int]($settingsEl.W / 2); $cy = $settingsEl.Y + [int]($settingsEl.H / 2)
    Beat ('  clicking Settings at ' + $cx + ',' + $cy + ' (element at y ' + $settingsEl.Y + ' h ' + $settingsEl.H + ')')
    [DS]::Click($cx, $cy)
    Start-Sleep -Seconds 3
    Shot ('r' + $n + '-' + $w + 'x' + $h + '-settings.png')
    $els2 = @(Get-AppElements)
    Beat ('  the page after the click, ' + $els2.Count + ' named elements, by y:')
    $k2 = 0
    foreach ($e in ($els2 | Sort-Object Y)) {
      $k2 = $k2 + 1
      if ($k2 -le 45) { Beat ('    [' + $e.Type + '] name [' + $e.Name + '] x ' + $e.X + ' y ' + $e.Y + ' ' + $e.W + 'x' + $e.H + ' offscreen ' + $e.Off + $(if ($e.State) { ' toggle ' + $e.State } else { '' })) }
    }
    $tg = $null
    foreach ($e in $els2) { if ($e.State -and ($e.Name -match '(?i)taskbar|hide|إخفاء|شريط')) { $tg = $e; break } }
    if ($tg -eq $null) {
      Beat '  no switch whose name mentions the taskbar is on the page, so nothing was flipped'
      $sw = 'the page opened, no switch named for the taskbar was found'
    } else {
      Beat ('  the switch: [' + $tg.Type + '] name [' + $tg.Name + '] reads ' + $tg.State + ' at ' + $tg.X + ',' + $tg.Y + ' ' + $tg.W + 'x' + $tg.H)
      $tx = $tg.X + [int]($tg.W / 2); $ty = $tg.Y + [int]($tg.H / 2)
      $was = [DS]::Visible('Shell_TrayWnd')
      Beat ('  the taskbar reads visible=' + $was + ' before the click')
      [DS]::Click($tx, $ty)
      $t0 = Get-Date
      $ch = $null
      while (((Get-Date) - $t0).TotalSeconds -lt 20) {
        if ([DS]::Visible('Shell_TrayWnd') -ne $was) { $ch = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
        Start-Sleep -Milliseconds 250
      }
      Beat ('  after one click the taskbar changed visibility after ' + $ch + ' s and reads: ' + [DS]::Probe('Shell_TrayWnd'))
      Shot ('r' + $n + '-' + $w + 'x' + $h + '-switch1.png')
      foreach ($e in @(Get-AppElements)) { if ($e.State -and ($e.Name -match '(?i)taskbar|hide|إخفاء|شريط')) { Beat ('  the switch now reads ' + $e.State); break } }
      $was2 = [DS]::Visible('Shell_TrayWnd')
      [DS]::Click($tx, $ty)
      $t0 = Get-Date
      $ch2 = $null
      while (((Get-Date) - $t0).TotalSeconds -lt 30) {
        if ([DS]::Visible('Shell_TrayWnd') -ne $was2) { $ch2 = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
        Start-Sleep -Milliseconds 250
      }
      Beat ('  after the second click the taskbar changed visibility after ' + $ch2 + ' s and reads: ' + [DS]::Probe('Shell_TrayWnd'))
      Shot ('r' + $n + '-' + $w + 'x' + $h + '-switch2.png')
      $sw = 'switch read ' + $tg.State + ', first click changed the taskbar after ' + $ch + ' s, second after ' + $ch2 + ' s'
    }
  }
  $pgBtns = @($side | Where-Object { $_.Type -match 'Button' } | Sort-Object Y)
  Beat ('  the sidebar buttons in order: ' + $pgBtns.Count + ' (' + (($pgBtns | ForEach-Object { $_.Name }) -join '; ') + ')')
  $pg = 0
  foreach ($b in $pgBtns) {
    $pg = $pg + 1
    if ($pg -gt 3) { break }
    if ($pg -eq 1) { continue }
    if (($b.Y + $b.H) -gt $wBottom) { Beat ('  page ' + $pg + ' item [' + $b.Name + '] sits at y ' + $b.Y + ' h ' + $b.H + ' with the window bottom at ' + $wBottom + ', so it was not clicked'); continue }
    $bx = $b.X + [int]($b.W / 2); $by = $b.Y + [int]($b.H / 2)
    Beat ('  page ' + $pg + ': clicking [' + $b.Name + '] at ' + $bx + ',' + $by + ' (element at y ' + $b.Y + ' h ' + $b.H + ')')
    [DS]::Click($bx, $by)
    Start-Sleep -Seconds 3
    Shot ('r' + $n + '-' + $w + 'x' + $h + '-page' + $pg + '.png')
    $pe = @(Get-AppElements)
    Beat ('  page ' + $pg + ' rendered ' + $pe.Count + ' named elements; the top of the page by y: ' + ((($pe | Sort-Object Y | Select-Object -First 6) | ForEach-Object { '[' + $_.Type + '] ' + $_.Name }) -join ' | '))
    $pout = @($pe | Where-Object { $_.Off -or (($_.Y + $_.H) -gt $wBottom) -or (($_.X + $_.W) -gt $wRight) -or ($_.X -lt $wLeft) })
    Beat ('  on page ' + $pg + ', named elements offscreen or outside the window: ' + $pout.Count + $(if ($pout.Count -gt 0) { ' (' + (($pout | ForEach-Object { $_.Name }) -join '; ') + ')' } else { '' }))
  }
  Beat '  killing the app, then reading the restore from the taskbar handle, up to 40 s'
  foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
  $t0 = Get-Date
  $back = $null
  while (((Get-Date) - $t0).TotalSeconds -lt 40) {
    if ([DS]::Visible('Shell_TrayWnd')) { $back = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
    Start-Sleep -Milliseconds 250
  }
  Beat ('  the taskbar read visible again after ' + $back + ' s, and now reads: ' + [DS]::Probe('Shell_TrayWnd'))
  Beat ('  state files after the restore: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count)
  Shot ('r' + $n + '-' + $w + 'x' + $h + '-restored.png')
  $summary = $summary + ('{0}x{1} screen {2}: window {3}; hidden after {4} s; restored after {5} s; sidebar items below the edge: {6}; {7}' -f $w, $h, $screen, $q[4], $hid, $back, $below.Count, $sw)
  if (-not [DS]::Visible('Shell_TrayWnd')) { Beat ('  the harness shows the taskbar: ' + [DS]::Show('Shell_TrayWnd')) }
  foreach ($f in StateFiles) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
  Set-HideTaskbar $false
}

Beat 'R7: the tray, at the last size that was set'
Beat ('  the tray windows: ' + [DS]::TrayWindows())
foreach ($cls in @('TrayNotifyWnd', 'Shell_TrayWnd')) {
  $kids = @([DS]::Children($cls))
  Beat ('  children of ' + $cls + ': ' + $kids.Count)
  $i2 = 0
  foreach ($kd in $kids) { $i2 = $i2 + 1; if ($i2 -le 20) { Beat ('    ' + $kd) } }
}
$fly = [DS]::Probe('TopLevelWindowForOverflowXamlIsland')
Beat ('  the overflow flyout: ' + $fly)
$trayKid = @([DS]::Children('Shell_TrayWnd') | Where-Object { $_ -match '\|TrayNotifyWnd\|' })
if ($trayKid.Count -eq 0) { Beat '  there is no notification area window in the taskbar, so nothing was hovered' }
else {
  $f = $trayKid[0].Split('|')
  $tr = $f[4].Split(',')
  $tx0 = [int]$tr[0]; $ty0 = [int]$tr[1]; $tx1 = [int]$tr[2]; $ty1 = [int]$tr[3]
  $my = [int](($ty0 + $ty1) / 2)
  Beat ('  hovering across the notification area ' + $tx0 + ',' + $ty0 + ' to ' + $tx1 + ',' + $ty1 + ' at y ' + $my + ', reading the tooltip window after each point')
  $tipSeen = 0
  $x = $tx1 - 14
  while ($x -gt ($tx0 + 6)) {
    [DS]::Hover($x, $my)
    Start-Sleep -Milliseconds 900
    $tp = [DS]::Probe('tooltips_class32')
    $tm = [regex]::Match($tp, 'handle (\d+), (visible|hidden)')
    $line = '    hover at ' + $x + ',' + $my + ': tooltips_class32 ' + $tp
    if ($tm.Success -and $tm.Groups[2].Value -eq 'visible') {
      $th = [long]$tm.Groups[1].Value
      $own = [DS]::TextOf($th)
      $sub = @([DS]::ChildrenH($th))
      $line = $line + ' | its own text [' + $own + '] | its children: ' + $sub.Count
      foreach ($k in $sub) { $line = $line + ' (' + $k + ')' }
      $tipSeen = $tipSeen + 1
      Shot ('r7-tip-' + $x + '.png')
    }
    Beat $line
    if ($x -eq ($tx1 - 14)) { Shot ('r7-tray-first.png') }
    $x = $x - 24
  }
  Beat ('  points where the tooltip window was visible: ' + $tipSeen)
  Shot 'r7-tray-end.png'
  $still = [DS]::Probe('TrayNotifyWnd')
  Beat ('  the notification area after the sweep, top level probe: ' + $still)
  Beat ('  the notification area after the sweep, inside the taskbar: ' + (Tray-Inside))
}

Beat 'R7c: startup with the taskbar setting off, then on, at the last size that was set'
Reset-Clean '  a known state before the two starts'
Set-HideTaskbar $false
$lp1 = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut with the setting off, pid ' + $lp1.Id)
$t3 = 0
while ($t3 -lt 45) { Start-Sleep -Seconds 1; $t3 = $t3 + 1; if ((App-Window) -ne '') { break } }
Beat ('  the app window after ' + $t3 + ' s: ' + (App-Window))
Start-Sleep -Seconds 10
Beat ('  with the setting off, 10 s after the window appeared, the taskbar reads: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  with the setting off, state files: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count)
Shot 'r7c-setting-off.png'
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
Start-Sleep -Seconds 3
Set-HideTaskbar $true
$lp2 = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut with the setting on, pid ' + $lp2.Id)
$t4 = 0
while ($t4 -lt 45) { Start-Sleep -Seconds 1; $t4 = $t4 + 1; if ((App-Window) -ne '') { break } }
Beat ('  the app window after ' + $t4 + ' s: ' + (App-Window))
$t5 = Get-Date
$hid2 = $null
while (((Get-Date) - $t5).TotalSeconds -lt 25) { if (-not [DS]::Visible('Shell_TrayWnd')) { $hid2 = [math]::Round(((Get-Date) - $t5).TotalSeconds, 2); break }; Start-Sleep -Milliseconds 250 }
Beat ('  with the setting on, the taskbar read hidden after ' + $hid2 + ' s and now reads: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  with the setting on, state files: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count)
Shot 'r7c-setting-on.png'
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
$t6 = Get-Date
$back2 = $null
while (((Get-Date) - $t6).TotalSeconds -lt 40) { if ([DS]::Visible('Shell_TrayWnd')) { $back2 = [math]::Round(((Get-Date) - $t6).TotalSeconds, 2); break }; Start-Sleep -Milliseconds 250 }
Beat ('  after killing the app, the taskbar read visible again after ' + $back2 + ' s and now reads: ' + [DS]::Probe('Shell_TrayWnd'))

Beat 'R8: the machine put back'
Reset-Clean '  the reset before the end'
Set-HideTaskbar $false
$bw = [int]($screenStart -split 'x')[0]; $bh = [int]($screenStart -split 'x')[1]
Beat ('  putting the display back to ' + $screenStart + ': ' + [DS]::SetMode($bw, $bh))
Start-Sleep -Seconds 2
Beat ('  the screen at the end: ' + [DS]::Screen())
Beat ('  the taskbar at the end: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  app processes at the end: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes at the end: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Beat 'R8b: the app log lines this build writes, verbatim, from the whole run'
LogGrep '  RAILGEOM, RAILREVEAL, RAILWHEEL, SCROLL and SURFACES lines' 'RAILGEOM|RAILREVEAL|RAILWHEEL|SCROLL|SURFACES|tray|notification area'
if (Test-Path $appLog) {
  $all = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  Beat ('  the app log has ' + $all.Count + ' lines in total; the last 120 of them, verbatim:')
  $from = [math]::Max(0, $all.Count - 120)
  for ($i = $from; $i -lt $all.Count; $i++) { Beat ('    ' + $all[$i]) }
} else { Beat '  there is no app log to read' }

Beat 'R9: every size, side by side'
foreach ($l in $summary) { Beat ('  ' + $l) }
Beat 'done'
exit 0
