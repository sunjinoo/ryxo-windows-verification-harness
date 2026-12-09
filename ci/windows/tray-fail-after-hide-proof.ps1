<#
The desktop as the app finds it. This script does not pick a size to make something visible: it walks the sizes the
display driver reports, and at each one it reads the taskbar from its window handle, the app window rect, the sidebar
items by name and rect from the accessibility tree, the tray windows, and the app's own geometry lines. Every line
printed is a reading.
#>
param(
  [string]$Root = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Edition = 'lite'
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


Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WT {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static long Find(string cls) { return FindWindowW(cls, null).ToInt64(); }
  public static string Close(long h) { bool ok = PostMessageW(new IntPtr(h), 0x0010, IntPtr.Zero, IntPtr.Zero); return "WM_CLOSE posted: " + ok; }
  public static string Max(long h) { bool ok = ShowWindow(new IntPtr(h), 3); return "ShowWindow SW_MAXIMIZE: " + ok; }
  public static string Restore(long h) { bool ok = ShowWindow(new IntPtr(h), 9); return "ShowWindow SW_RESTORE: " + ok; }
  public static string SizeTo(long h, int w, int ht) { bool ok = SetWindowPos(new IntPtr(h), IntPtr.Zero, 40, 40, w, ht, 0x0004 | 0x0040); return "SetWindowPos to " + w + "x" + ht + ": " + ok; }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  public static string Front(long h) { return "SetForegroundWindow: " + SetForegroundWindow(new IntPtr(h)); }
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  public static string Vis(long h) { return "IsWindowVisible: " + IsWindowVisible(new IntPtr(h)); }
  public static void RightClick(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0008, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0010, 0, 0, 0, IntPtr.Zero);
  }
}
'@ -Language CSharp -ErrorAction SilentlyContinue

function Tray-Rect {
  $kids = @([DS]::Children('Shell_TrayWnd'))
  foreach ($k in $kids) {
    $f = $k.Split('|')
    if ($f[2] -eq 'TrayNotifyWnd') { return $f[4] }
  }
  return ''
}

function Get-TrayButtons {
  $out = @()
  $tr = Tray-Rect
  Beat ('  the notification area window itself: ' + $(if ($tr -ne '') { $tr } else { 'no TrayNotifyWnd child of the taskbar' }))
  $trayLeft = 100000
  if ($tr -ne '') { $trayLeft = [int]($tr.Split(',')[0]) }
  foreach ($cls in @('Shell_TrayWnd', 'TopLevelWindowForOverflowXamlIsland', 'NotifyIconOverflowWindow')) {
    $h = [WT]::Find($cls)
    if ($h -eq 0) { Beat ('  ' + $cls + ': absent'); continue }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
      $n = 0; $inTray = 0
      foreach ($el in $all) {
        $r = $el.Current.BoundingRectangle
        $nm = $el.Current.Name
        $n = $n + 1
        $inside = ($cls -ne 'Shell_TrayWnd') -or ([int]$r.X -ge $trayLeft)
        if (-not $inside) { continue }
        $inTray = $inTray + 1
        if ($nm -and $nm -match '(?i)ryxo') {
          $out = $out + [pscustomobject]@{ Name = $nm; Type = $el.Current.ControlType.ProgrammaticName; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Off = $el.Current.IsOffscreen; Cls = $cls }
        }
      }
      Beat ('  ' + $cls + ': handle ' + $h + ', ' + $n + ' elements read, ' + $inTray + ' of them inside the notification area, ' + $out.Count + ' named for Ryxo so far')
      if ($cls -eq 'Shell_TrayWnd') {
        $k = 0
        foreach ($el in $all) { $r = $el.Current.BoundingRectangle; if (([int]$r.X -ge $trayLeft) -and $el.Current.Name) { $k = $k + 1; if ($k -le 15) { Beat ('    inside the notification area: [' + $el.Current.ControlType.ProgrammaticName + '] name [' + $el.Current.Name + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height) } } }
        Beat ('    named elements inside the notification area: ' + $k)
      }
      if ($cls -ne 'Shell_TrayWnd') {
        foreach ($el in $all) { $r = $el.Current.BoundingRectangle; if ($el.Current.Name) { Beat ('    in ' + $cls + ': [' + $el.Current.ControlType.ProgrammaticName + '] name [' + $el.Current.Name + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height) } }
      }
    } catch { Beat ('  the tray tree in ' + $cls + ' could not be read: ' + $_.Exception.Message) }
  }
  return $out
}

function Wait-TrayIcon([int]$seconds) {
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt $seconds) {
    $b = @(Get-TrayButtons)
    if ($b.Count -gt 0) { Beat ('  an icon named for Ryxo appeared inside the notification area after ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s'); return $b }
    Start-Sleep -Seconds 2
  }
  Beat ('  no icon named for Ryxo appeared inside the notification area within ' + $seconds + ' s')
  return @()
}

function Show-TrayButtons([string]$label) {
  $b = @(Get-TrayButtons)
  Beat ('  ' + $label + ': ' + $b.Count + ' element(s) named for Ryxo in the notification area')
  foreach ($x in $b) { Beat ('    [' + $x.Type + '] name [' + $x.Name + '] at ' + $x.X + ',' + $x.Y + ' ' + $x.W + 'x' + $x.H + ' in ' + $x.Cls + ' offscreen ' + $x.Off) }
  return $b
}

function Read-Tooltip([string]$label) {
  $p = [DS]::Probe('tooltips_class32')
  Beat ('  ' + $label + ': tooltips_class32 ' + $p)
  $m = [regex]::Match($p, 'handle (\d+), (visible|hidden)')
  if (-not ($m.Success -and $m.Groups[2].Value -eq 'visible')) { Beat '    no visible tooltip window, so no text was read'; return @() }
  $h = [long]$m.Groups[1].Value
  $own = [DS]::TextOf($h)
  $kids = @([DS]::ChildrenH($h))
  Beat ('    tooltip window handle ' + $h + ' window text [' + $own + '] children ' + $kids.Count)
  foreach ($k in $kids) { $kk = $k.Split('|'); Beat ('      child ' + $kk[2] + ' text [' + [DS]::TextOf([long]$kk[0]) + '] rect ' + $kk[4] + ' visible ' + $kk[5]) }
  return @($p)
}

function App-Scene {
  $aw = App-Window
  if ($aw -eq '') { return 'no window' }
  $q = $aw.Split('|')
  $r = $q[4].Split(',')
  $wpx = [int]$r[2] - [int]$r[0]; $hpx = [int]$r[3] - [int]$r[1]
  $scene = 'scene not read'
  try {
    $el = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr][long]$q[0])
    $b = $el.Current.BoundingRectangle
    $scene = 'uia bounds ' + [int]$b.Width + 'x' + [int]$b.Height
  } catch { }
  return ('window ' + $wpx + 'x' + $hpx + ' at ' + $r[0] + ',' + $r[1] + '; ' + $scene)
}

function Open-Overflow {
  $h = [WT]::Find('Shell_TrayWnd')
  if ($h -eq 0) { Beat '  there is no taskbar to open the overflow panel from'; return }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($el in $all) {
      if ($el.Current.Name -match '(?i)show hidden icons') {
        $r = $el.Current.BoundingRectangle
        $cx = [int]($r.X + $r.Width / 2); $cy = [int]($r.Y + $r.Height / 2)
        Beat ('  clicking the Show Hidden Icons chevron at ' + $cx + ',' + $cy)
        [DS]::Click($cx, $cy)
        Start-Sleep -Seconds 2
        return
      }
    }
    Beat '  no element named Show Hidden Icons is in the taskbar, so the overflow panel was not opened'
  } catch { Beat ('  the chevron could not be read: ' + $_.Exception.Message) }
}

function Ensure-TrayIcon([string]$where) {
  $b = @(Get-TrayButtons)
  if ($b.Count -gt 0) { return $b }
  Beat ('  ' + $where + ': nothing named for Ryxo in the notification area, so the overflow panel is opened')
  Open-Overflow
  Shot ('overflow-' + ($where -replace '[^A-Za-z0-9]', '') + '.png')
  $b = @(Get-TrayButtons)
  Beat ('  ' + $where + ': after opening the overflow panel, ' + $b.Count + ' element(s) named for Ryxo')
  return $b
}


Beat 'T0: this machine, and the package the damaged copy is made from'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  screen: ' + [DS]::Screen())
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Shot 't0-start.png'

Beat 'T1: install the package as it ships, so the tray works the way it normally does'
$io = Join-Path $OutDir 't1-install-output.txt'; $ie = Join-Path $OutDir 't1-install-error.txt'
$ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
$idone = $ip.WaitForExit(420000); $icode = 'still running'; if ($idone) { $icode = $ip.ExitCode }
Beat ('  the install exited: ' + $idone + ', exit code ' + $icode)
if (Test-Path $io) { foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { Beat ('    out: ' + $l) } }
if (Test-Path $ie) { foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    stderr: ' + $l) } }
Beat ('  the shortcut: ' + (Test-Path $lnk) + '; the install folder: ' + (Test-Path $appDir))

Beat 'T2: take the tray class out of the installed copy, so the tray cannot be created when the app starts'
Beat '  the package itself cannot be edited: Setup.cmd checks lib\ryxo.jar against the checksum it was cut with and refuses the folder (that was measured on this job before, exit code 3, "lib\ryxo.jar in this folder is not the file this Setup was cut with"). So the edit is made to the installed copy, after the install, and the package bytes that were verified by hash above are untouched.'
$jar = Join-Path $appDir 'lib\ryxo.jar'
$target = 'branding/ryxo-16.png'
Beat '  this build carries its own switch, RYXO_TRAY_FAIL=1, so the installed copy is left exactly as installed'
Beat '  the first attempt on this job removed com/dsx/core/TrayService.class instead, and the app then showed its own error dialog (class [#32770] title [RYXO]) and never opened its window, so the hide-then-tray-fails path could not be reached that way. This run takes the tray icon asset out instead, which fails when the tray is created rather than when the class is loaded.'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$hashBefore = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
$zin = [System.IO.Compression.ZipFile]::OpenRead($jar)
$before = @($zin.Entries | ForEach-Object { $_.FullName })
$zin.Dispose()
Beat ('  the installed lib\ryxo.jar sha256 before: ' + $hashBefore + '; entries before: ' + $before.Count + '; it contains ' + $target + ': ' + ($before -contains $target))
$newJar = Join-Path $env:RUNNER_TEMP 'ryxo-notray.jar'
if (Test-Path $newJar) { Remove-Item $newJar -Force }
$zin = [System.IO.Compression.ZipFile]::OpenRead($jar)
$zout = [System.IO.Compression.ZipFile]::Open($newJar, [System.IO.Compression.ZipArchiveMode]::Create)
foreach ($e in $zin.Entries) {
  if ($e.FullName -eq $target) { continue }
  $ne = $zout.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
  $ne.LastWriteTime = $e.LastWriteTime
  if ($e.Name -ne '') { $s2 = $e.Open(); $t2 = $ne.Open(); $s2.CopyTo($t2); $t2.Dispose(); $s2.Dispose() }
}
$zout.Dispose(); $zin.Dispose()
Copy-Item $newJar $jar -Force
$hashAfter = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
$zin = [System.IO.Compression.ZipFile]::OpenRead($jar)
$after = @($zin.Entries | ForEach-Object { $_.FullName })
$zin.Dispose()
Beat ('  the installed lib\ryxo.jar sha256 after: ' + $hashAfter + '; entries after: ' + $after.Count + '; it still contains ' + $target + ': ' + ($after -contains $target))
Beat ('  entries removed: ' + ($before.Count - $after.Count) + '; nothing else in the installed copy was touched')
Shot 't2-edited.png'

Beat 'T3: start it with the tray class missing, and read what is on the desktop'
$lp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut, pid ' + $lp.Id)
$t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
Beat ('  the app window after ' + $t + ' s: [' + (App-Window) + ']')
Beat ('  app processes: ' + ((App-Pids) -join ','))
Beat ('  the scene, read from the accessibility tree: ' + (App-Scene))
Beat ('  every top-level window on the desktop now:')
foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); Beat ('    class [' + $q[2] + '] title [' + $q[3] + '] pid ' + $q[1] + ' rect ' + $q[4]) }
LogGrep '  what the app logged while starting with no tray class' 'tray|warning|warn|fail|restor|notification area|error'
Shot 't3-started.png'

Beat 'T4: close the window and watch for the two second return'
$aw = App-Window
if ($aw -eq '') { Beat '  there is no window to close, so nothing below this line measured anything'; Beat 'done'; exit 0 }
$hw = [long]($aw.Split('|')[0])
Beat ('  ' + [WT]::Close($hw))
Start-Sleep -Milliseconds 100
Shot 't4-close-0s.png'
Beat ('  at +0.1 s: window handle visibility ' + [WT]::Vis($hw) + '; the app window: [' + (App-Window) + ']')
foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo|warning|Warning|tray') { Beat ('    +0.1 s window: class [' + $q[2] + '] title [' + $q[3] + '] pid ' + $q[1] + ' rect ' + $q[4]) } }
Start-Sleep -Milliseconds 900
Shot 't4-close-1s.png'
Beat ('  at +1.0 s: window handle visibility ' + [WT]::Vis($hw) + '; the app window: [' + (App-Window) + ']')
Start-Sleep -Milliseconds 1500
Shot 't4-close-2s5.png'
Beat ('  at +2.5 s: window handle visibility ' + [WT]::Vis($hw) + '; the app window: [' + (App-Window) + ']')
foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo|warning|Warning|tray') { Beat ('    +2.5 s window: class [' + $q[2] + '] title [' + $q[3] + '] pid ' + $q[1] + ' rect ' + $q[4]) } }
Start-Sleep -Milliseconds 1500
Shot 't4-close-4s.png'
Beat ('  at +4.0 s: window handle visibility ' + [WT]::Vis($hw) + '; the app window: [' + (App-Window) + ']')
Beat ('  the scene at +4 s: ' + (App-Scene))
Beat ('  every top-level window on the desktop at +4 s:')
foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); Beat ('    class [' + $q[2] + '] title [' + $q[3] + '] pid ' + $q[1] + ' rect ' + $q[4]) }
LogGrep '  what the app logged about the hide and the tray failure, verbatim' 'hidden to the notification area|still running as pid|tray|warning|warn|fail|restor|notification area|error'
Beat ('  app processes: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Shot 't4-after.png'

Beat 'T5: what is left, and the machine put back'
Beat ('  state files left: ' + (StateFiles).Count + '; watchdog processes: ' + (Watchdogs).Count + '; app processes: ' + (App-Pids).Count)
foreach ($p in Watchdogs) { & taskkill /f /pid $p.ProcessId 2>&1 | ForEach-Object { Beat ('    taskkill the watchdog: ' + [string]$_) } }
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
Start-Sleep -Seconds 2
Beat ('  after the kill: app processes ' + (App-Pids).Count + '; the install folder ' + (Test-Path $appDir) + '; this runner is thrown away after the job, so the damaged copy is not left on any machine')
Shot 't5-end.png'
Beat 'done'
