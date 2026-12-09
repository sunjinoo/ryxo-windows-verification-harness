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

Beat 'W0: this machine, read from it'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  screen: ' + [DS]::Screen())
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Shot 'w0-start.png'

Beat 'W1: the edition has to be installed on this machine'
if (-not (Test-Path $lnk)) {
  $io = Join-Path $OutDir 'w1-install-output.txt'; $ie = Join-Path $OutDir 'w1-install-error.txt'
  $ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
  $idone = $ip.WaitForExit(420000); $icode = 'still running'; if ($idone) { $icode = $ip.ExitCode }
  Beat ('  install exited: ' + $idone + ', exit code ' + $icode)
  if (Test-Path $ie) { foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    stderr: ' + $l) } }
} else { Beat '  the Start menu shortcut was already there, so nothing was installed here' }
$edf = Join-Path $cfg 'installed-edition.txt'
if (Test-Path $edf) { Beat ('  installed-edition.txt: ' + (Get-Content $edf -Raw).Trim()) }
Beat ('  the shortcut: ' + (Test-Path $lnk) + '; the install folder: ' + (Test-Path $appDir))

Reset-Clean '  a known state before the first start'
Set-HideTaskbar $false
Beat 'W2: startup, the initial window, and whether it is centred'
$lp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut, pid ' + $lp.Id)
$t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
$aw = App-Window
Beat ('  the app window after ' + $t + ' s: ' + $aw)
Beat ('  app processes: ' + ((App-Pids) -join ','))
if ($aw -ne '') {
  $q = $aw.Split('|'); $r = $q[4].Split(',')
  $l = [int]$r[0]; $tp = [int]$r[1]; $rt = [int]$r[2]; $bt = [int]$r[3]
  $scr = ([DS]::Screen()).Split('x'); $sw = [int]$scr[0]; $sh = [int]$scr[1]
  Beat ('  window ' + ($rt - $l) + 'x' + ($bt - $tp) + ' at ' + $l + ',' + $tp + ' on a ' + $sw + 'x' + $sh + ' screen; left margin ' + $l + ', right margin ' + ($sw - $rt) + ', top margin ' + $tp + ', bottom margin ' + ($sh - $bt))
  Beat ('  centred horizontally: ' + ([math]::Abs($l - ($sw - $rt)) -le 4) + '; centred vertically: ' + ([math]::Abs($tp - ($sh - $bt)) -le 4))
}
Beat ('  the scene, read from the accessibility tree: ' + (App-Scene))
LogGrep '  the geometry the app itself logged' 'window|scene|stage|width|height|geometry|size'
Shot 'w2-startup.png'

Beat 'W2b: waiting for the tray icon before anything is closed'
$tb0 = @(Wait-TrayIcon 24)
if ($tb0.Count -eq 0) { Open-Overflow; Shot 'w2b-overflow.png'; $tb0 = @(Get-TrayButtons); Beat ('  after opening the overflow panel: ' + $tb0.Count + ' element(s) named for Ryxo') }
foreach ($x in $tb0) { Beat ('  icon: [' + $x.Type + '] name [' + $x.Name + '] at ' + $x.X + ',' + $x.Y + ' ' + $x.W + 'x' + $x.H + ' in ' + $x.Cls + ' offscreen ' + $x.Off) }
Shot 'w2b-tray-before-close.png'

Beat 'W3: closing the window'
$aw = App-Window
if ($aw -eq '') { Beat '  there is no window to close, so nothing below this line measured anything'; Beat 'done'; exit 0 }
$hw = [long]($aw.Split('|')[0])
Beat ('  ' + [WT]::Close($hw))
Start-Sleep -Milliseconds 100
Shot 'w3-close-0s.png'
Beat ('  at +0.1 s after the close, the window handle visibility: ' + [WT]::Vis($hw))
Start-Sleep -Milliseconds 900
Shot 'w3-close-1s.png'
Beat ('  at +1.0 s after the close, the window handle visibility: ' + [WT]::Vis($hw))
Start-Sleep -Seconds 3
Shot 'w3-close-4s.png'
Beat ('  at +4.0 s after the close, the window handle visibility: ' + [WT]::Vis($hw))
Beat ('  the app window after the close: [' + (App-Window) + ']')
$pids = App-Pids
Beat ('  the app process(es) after the close: ' + ($pids -join ','))
LogGrep '  the app log lines about the hide, verbatim' 'hidden to the notification area|still running as pid|tray:|window closed|notification area'
Beat ('  the watchdog process(es) after the close: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Shot 'w3-after-close.png'
$tb = @(Show-TrayButtons 'the notification area after the close')
if ($tb.Count -gt 0) {
  $ic = $tb[0]
  Beat ('  hovering the icon named for Ryxo at ' + ($ic.X + [int]($ic.W / 2)) + ',' + ($ic.Y + [int]($ic.H / 2)))
  [DS]::Hover(($ic.X + [int]($ic.W / 2)), ($ic.Y + [int]($ic.H / 2)))
  Start-Sleep -Seconds 3
  $tips = @(Read-Tooltip 'after hovering the icon')
  Shot 'w3-tooltip.png'
  Beat ('  tooltip text read: ' + $(if ($tips.Count -gt 0) { 'yes, above' } else { 'no tooltip window appeared' }))
} else {
  Beat '  no element named for Ryxo is in the notification area, so there was nothing to hover and no tooltip to read'
}

Beat 'W4: reopening the window from the notification area'
$tb = @(Ensure-TrayIcon 'W4')
if ($tb.Count -eq 0) { Beat '  no icon named for Ryxo, so the reopen could not be attempted' }
else {
  $ic = $tb[0]; $cx = $ic.X + [int]($ic.W / 2); $cy = $ic.Y + [int]($ic.H / 2)
  Beat ('  double-clicking the icon at ' + $cx + ',' + $cy)
  [DS]::Click($cx, $cy); Start-Sleep -Milliseconds 150; [DS]::Click($cx, $cy)
  $t = 0
  while ($t -lt 30) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
  Beat ('  the app window after ' + $t + ' s: [' + (App-Window) + ']')
  Beat ('  the scene after the reopen: ' + (App-Scene))
  Shot 'w4-reopened.png'
}

Beat 'W5: five hide and show cycles, counting the icons and the processes each time'
for ($c = 1; $c -le 5; $c++) {
  $aw = App-Window
  if ($aw -eq '') { Beat ('  cycle ' + $c + ': there is no window to close, so the cycle was skipped'); continue }
  Beat ('  cycle ' + $c + ': closing the window')
  Beat ('    ' + [WT]::Close([long]($aw.Split('|')[0])))
  Start-Sleep -Seconds 3
  $tb = @(Ensure-TrayIcon ('cycle ' + $c))
  Beat ('    window after the close: [' + (App-Window) + ']; app processes: ' + ((App-Pids) -join ',') + '; icons named for Ryxo: ' + $tb.Count)
  if ($tb.Count -gt 0) {
    $ic = $tb[0]; $cx = $ic.X + [int]($ic.W / 2); $cy = $ic.Y + [int]($ic.H / 2)
    [DS]::Click($cx, $cy); Start-Sleep -Milliseconds 150; [DS]::Click($cx, $cy)
    $t = 0
    while ($t -lt 25) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
    Beat ('    reopened after ' + $t + ' s: [' + (App-Window) + ']')
    $tb2 = @(Get-TrayButtons)
    Beat ('    icons named for Ryxo while the window is open again: ' + $tb2.Count)
    Shot ('w5-cycle' + $c + '.png')
  } else { Beat '    no icon to click, so the window was not reopened' }
}

Beat 'W6: the explicit Exit from the notification area'
$tb = @(Ensure-TrayIcon 'W6')
if ($tb.Count -eq 0) { Beat '  no icon named for Ryxo, so Exit could not be reached through the tray' }
else {
  $ic = $tb[0]; $cx = $ic.X + [int]($ic.W / 2); $cy = $ic.Y + [int]($ic.H / 2)
  Beat ('  hovering the icon first, then right-clicking it at ' + $cx + ',' + $cy)
  [DS]::Hover($cx, $cy)
  Start-Sleep -Milliseconds 600
  [WT]::RightClick($cx, $cy)
  Start-Sleep -Seconds 2
  Shot 'w6-menu.png'
  $menu = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($el in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
      if ($el.Current.ControlType.ProgrammaticName -match 'Menu' -or $el.Current.ClassName -match '(?i)menu') {
        foreach ($mi in $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = $mi.Current.Name
          if ($nm -and $nm.Trim().Length -gt 0) {
            $rr = $mi.Current.BoundingRectangle
            $menu = $menu + [pscustomobject]@{ Name = $nm; Type = $mi.Current.ControlType.ProgrammaticName; X = [int]$rr.X; Y = [int]$rr.Y; W = [int]$rr.Width; H = [int]$rr.Height }
          }
        }
      }
    }
  } catch { Beat ('  the menu could not be read: ' + $_.Exception.Message) }
  Beat ('  menu items read: ' + $menu.Count)
  foreach ($mi in $menu) { Beat ('    [' + $mi.Type + '] name [' + $mi.Name + '] at ' + $mi.X + ',' + $mi.Y + ' ' + $mi.W + 'x' + $mi.H) }
  $ex = $null
  foreach ($mi in $menu) { if ($mi.Name -match '(?i)^\s*(exit|quit|close ryxo|خروج|إغلاق)\s*$') { $ex = $mi; break } }
  if ($ex -eq $null) {
    Beat '  no menu item named for Exit was found in the accessibility tree'
    Beat '  every top-level window on the desktop after the right-click, so a menu can be seen even if the tree did not expose it:'
    foreach ($wf in [DS]::Windows()) { $q2 = $wf.Split('|'); Beat ('    class [' + $q2[2] + '] title [' + $q2[3] + '] pid ' + $q2[1] + ' rect ' + $q2[4]) }
    Shot 'w6-menu-fallback.png'
    $mp = App-Pids
    $menuWin = $null
    foreach ($wf in [DS]::Windows()) {
      $q3 = $wf.Split('|')
      if ($q3[2] -eq '#32768' -and ($mp -contains [int]$q3[1])) { $menuWin = $q3; break }
    }
    if ($menuWin -eq $null) {
      Beat '  no menu window belonging to the app is on the desktop, so the right-click opened no menu and Exit could not be clicked'
    } else {
      $mr = $menuWin[4].Split(',')
      $ml = [int]$mr[0]; $mt = [int]$mr[1]; $mrr = [int]$mr[2]; $mb = [int]$mr[3]
      Beat ('  the menu window: class [' + $menuWin[2] + '] pid ' + $menuWin[1] + ' rect ' + $menuWin[4] + ', so it is ' + ($mrr - $ml) + ' wide and ' + ($mb - $mt) + ' tall')
      Beat ('  its items are not in the tree, so the first item in it is clicked by position first: ' + ($ml + 40) + ',' + ($mt + 14))
      [DS]::Click(($ml + 40), ($mt + 14))
      Start-Sleep -Seconds 3
      Beat ('  the app window 3 s after clicking the first item in the menu: [' + (App-Window) + ']')
      Beat ('  the scene after that click: ' + (App-Scene))
      Shot 'w6-after-first-item.png'
      $tb2 = @(Ensure-TrayIcon 'W6b')
      if ($tb2.Count -eq 0) { Beat '  no icon named for Ryxo to right-click again, so the second item was not clicked' }
      else {
        $ic2 = $tb2[0]; $c2x = $ic2.X + [int]($ic2.W / 2); $c2y = $ic2.Y + [int]($ic2.H / 2)
        Beat ('  hovering and right-clicking the icon again at ' + $c2x + ',' + $c2y)
        [DS]::Hover($c2x, $c2y); Start-Sleep -Milliseconds 600; [WT]::RightClick($c2x, $c2y)
        Start-Sleep -Seconds 2
        Shot 'w6-menu-again.png'
        $menuWin2 = $null
        foreach ($wf in [DS]::Windows()) { $q4 = $wf.Split('|'); if ($q4[2] -eq '#32768' -and ((App-Pids) -contains [int]$q4[1])) { $menuWin2 = $q4; break } }
        if ($menuWin2 -eq $null) { Beat '  the second right-click opened no menu window belonging to the app' }
        else {
          $mr2 = $menuWin2[4].Split(','); $ml2 = [int]$mr2[0]; $mt2 = [int]$mr2[1]; $mrr2 = [int]$mr2[2]; $mb2 = [int]$mr2[3]
          Beat ('  the menu window again: rect ' + $menuWin2[4] + '; clicking the last item in it by position: ' + ($ml2 + 40) + ',' + ($mb2 - 16))
          [DS]::Click(($ml2 + 40), ($mb2 - 16))
        }
      }
      Shot 'w6-after-last-item.png'
      $t = 0
      while ($t -lt 30) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Pids).Count -eq 0) { break } }
      Beat ('  the app processes ' + $t + ' s after clicking the last item in the menu: ' + ((App-Pids) -join ','))
      Beat ('  the watchdog processes after that click: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
      Beat ('  the app window after that click: [' + (App-Window) + ']')
      $tb3 = @(Get-TrayButtons)
      Beat ('  icons named for Ryxo after that click: ' + $tb3.Count)
      LogGrep '  what the app logged about the exit, verbatim' 'exit|quit|shut|stop|tray|window hidden'
      Shot 'w6-after-exit.png'
    }
  }
  else {
    $exx = $ex.X + [int]($ex.W / 2); $exy = $ex.Y + [int]($ex.H / 2)
    Beat ('  clicking [' + $ex.Name + '] at ' + $exx + ',' + $exy)
    [DS]::Click($exx, $exy)
    $t = 0
    while ($t -lt 30) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Pids).Count -eq 0) { break } }
    Beat ('  the app processes ' + $t + ' s after Exit: ' + ((App-Pids) -join ','))
    Beat ('  the watchdog processes after Exit: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
    $tb3 = @(Get-TrayButtons)
    Beat ('  icons named for Ryxo after Exit: ' + $tb3.Count)
    Shot 'w6-after-exit.png'
  }
}

Beat 'W7: the sidebar and Settings at the three sizes he named'
$sizes = @(@(1024, 768), @(1280, 800), @(1366, 768))
$n = 0
foreach ($sz in $sizes) {
  $n = $n + 1
  $w = [int]$sz[0]; $h = [int]$sz[1]
  Beat ('S' + $n + ': the desktop at ' + $w + 'x' + $h)
  Beat ('  ' + [DS]::SetMode($w, $h))
  Start-Sleep -Seconds 3
  Beat ('  screen now: ' + [DS]::Screen())
  Reset-Clean ('  a known state at ' + $w + 'x' + $h)
  Set-HideTaskbar $false
  $lp = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the shortcut, pid ' + $lp.Id)
  $t = 0
  while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
  $aw = App-Window
  Beat ('  the app window after ' + $t + ' s: ' + $aw)
  if ($aw -eq '') { Beat '  no window, so nothing at this size was measured'; continue }
  $q = $aw.Split('|'); $r = $q[4].Split(',')
  $wLeft = [int]$r[0]; $wTop = [int]$r[1]; $wRight = [int]$r[2]; $wBottom = [int]$r[3]
  Beat ('  window ' + ($wRight - $wLeft) + 'x' + ($wBottom - $wTop) + ' at ' + $q[4] + ' on a ' + [DS]::Screen() + ' screen; the scene: ' + (App-Scene))
  $els = @()
  $t2 = 0
  while ($t2 -lt 40) { $els = @(Get-AppElements); if ($els.Count -ge 100) { break }; Start-Sleep -Seconds 2; $t2 = $t2 + 2 }
  Beat ('  the accessibility tree had ' + $els.Count + ' named elements after ' + $t2 + ' s')
  Shot ('s' + $n + '-' + $w + 'x' + $h + '-dashboard.png')
  $side = @($els | Where-Object { $_.X -ge ($wLeft - 5) -and $_.X -lt ($wLeft + 260) } | Sort-Object Y)
  Beat ('  elements in the sidebar column: ' + $side.Count)
  foreach ($e in $side) {
    $verdict = 'inside'
    if ($e.Off) { $verdict = 'offscreen' } elseif (($e.Y + $e.H) -gt $wBottom) { $verdict = 'below the window edge' }
    Beat ('    [' + $e.Type + '] name [' + $e.Name + '] x ' + $e.X + ' y ' + $e.Y + ' h ' + $e.H + ' -> ' + $verdict)
  }
  $sf = @(Get-ScrollFacts)
  Beat ('  scroll facts: ' + $sf.Count)
  foreach ($s in $sf) {
    if ($s.Kind -eq 'bar') { Beat ('    scroll bar [' + $s.Type + '] name [' + $s.Name + '] ' + $s.W + 'x' + $s.H + ' at ' + $s.X + ',' + $s.Y) }
    else { Beat ('    scrollable [' + $s.Type + '] name [' + $s.Name + '] ' + $s.W + 'x' + $s.H + ' horizontal ' + $s.Horiz + ' at ' + $s.HorizPct + ' percent, vertical ' + $s.Vert + ' at ' + $s.VertPct + ' percent') }
  }
  $setEl = $null
  foreach ($e in $side) { if (($e.Type -match 'Button') -and ($e.Name -match '(?i)^\s*settings\s*$')) { $setEl = $e; break } }
  if ($setEl -eq $null) { Beat '  no Settings button in the sidebar column' }
  elseif (($setEl.Y + $setEl.H) -gt $wBottom) {
    Beat ('  the Settings button is below the visible edge at y ' + $setEl.Y + ' h ' + $setEl.H + ' with the window bottom at ' + $wBottom + ', so the wheel is turned in the middle of the rail')
    $preY = $setEl.Y
    [DS]::Wheel(($wLeft + 110), [int](($wTop + $wBottom) / 2), -3)
    Start-Sleep -Seconds 2
    Shot ('s' + $n + '-' + $w + 'x' + $h + '-scrolled.png')
    $after = @(Get-AppElements)
    $setAfter = $null
    foreach ($e in $after) { if (($e.Type -match 'Button') -and ($e.Name -match '(?i)^\s*settings\s*$')) { $setAfter = $e; break } }
    if ($setAfter -eq $null) { Beat ('  after three wheel notches the tree has ' + $after.Count + ' named elements and no Settings button') }
    else {
      Beat ('  after three wheel notches the Settings button is at y ' + $setAfter.Y + ' h ' + $setAfter.H + ' with the window bottom at ' + $wBottom + ': ' + $(if (($setAfter.Y + $setAfter.H) -gt $wBottom) { 'still below the visible edge' } else { 'inside the window now' }))
      if (($setAfter.Y + $setAfter.H) -le $wBottom) { $setEl = $setAfter; Beat ('  the wheel moved Settings from y ' + $preY + ' to y ' + $setAfter.Y) }
    }
  }
  else {
    Beat ('  clicking Settings at ' + ($setEl.X + [int]($setEl.W / 2)) + ',' + ($setEl.Y + [int]($setEl.H / 2)) + ' (y ' + $setEl.Y + ' h ' + $setEl.H + ')')
    [DS]::Click(($setEl.X + [int]($setEl.W / 2)), ($setEl.Y + [int]($setEl.H / 2)))
    Start-Sleep -Seconds 3
    Shot ('s' + $n + '-' + $w + 'x' + $h + '-settings.png')
    $els2 = @(Get-AppElements)
    Beat ('  the Settings page rendered ' + $els2.Count + ' named elements')
    foreach ($e in ($els2 | Sort-Object Y | Select-Object -First 30)) { Beat ('    [' + $e.Type + '] name [' + $e.Name + '] y ' + $e.Y + ' ' + $e.W + 'x' + $e.H + ' offscreen ' + $e.Off + $(if ($e.State) { ' toggle ' + $e.State } else { '' })) }
    $out2 = @($els2 | Where-Object { $_.Off -or (($_.Y + $_.H) -gt $wBottom) })
    Beat ('  elements offscreen or below the window edge on the Settings page: ' + $out2.Count + $(if ($out2.Count -gt 0) { ' (' + (($out2 | ForEach-Object { $_.Name }) -join '; ') + ')' } else { '' }))
    [DS]::Wheel(($wLeft + 120), [int](($wTop + $wBottom) / 2), -5)
    Start-Sleep -Seconds 2
    Shot ('s' + $n + '-' + $w + 'x' + $h + '-settings-scrolled.png')
    $els3 = @(Get-AppElements)
    Beat ('  after five wheel notches the page has ' + $els3.Count + ' named elements; the bottom-most by y: ' + ((($els3 | Sort-Object Y | Select-Object -Last 5) | ForEach-Object { '[' + $_.Name + '] y ' + $_.Y }) -join ' | '))
    $pgB = @($side | Where-Object { $_.Type -match 'Button' } | Sort-Object Y)
    Beat ('  sidebar buttons: ' + (($pgB | ForEach-Object { $_.Name }) -join '; '))
    $pg = 0
    foreach ($b in $pgB) {
      $pg = $pg + 1
      if ($pg -gt 3) { break }
      if ($pg -eq 1) { continue }
      if (($b.Y + $b.H) -gt $wBottom) { Beat ('  page ' + $pg + ' item [' + $b.Name + '] is below the edge, not clicked'); continue }
      Beat ('  page ' + $pg + ': clicking [' + $b.Name + ']')
      [DS]::Click(($b.X + [int]($b.W / 2)), ($b.Y + [int]($b.H / 2)))
      Start-Sleep -Seconds 3
      Shot ('s' + $n + '-' + $w + 'x' + $h + '-page' + $pg + '.png')
      $pe = @(Get-AppElements)
      Beat ('  page ' + $pg + ' rendered ' + $pe.Count + ' named elements: ' + ((($pe | Sort-Object Y | Select-Object -First 5) | ForEach-Object { '[' + $_.Name + ']' }) -join ' '))
    }
  }
  Beat 'W8: maximize, restore, and a hand resize at this size'
  $aw = App-Window
  if ($aw -ne '') {
    $hw = [long]($aw.Split('|')[0])
    Beat ('  before maximize: ' + (App-Scene))
    Beat ('  ' + [WT]::Max($hw)); Start-Sleep -Seconds 3
    Beat ('  after maximize: ' + (App-Scene)); Shot ('s' + $n + '-maximized.png')
    Beat ('  ' + [WT]::Restore($hw)); Start-Sleep -Seconds 3
    Beat ('  after restore: ' + (App-Scene)); Shot ('s' + $n + '-restored.png')
    Beat ('  ' + [WT]::SizeTo($hw, 1180, 780)); Start-Sleep -Seconds 3
    Beat ('  after resizing smaller than 1420x900: ' + (App-Scene)); Shot ('s' + $n + '-small.png')
    Beat ('  ' + [WT]::SizeTo($hw, 1560, 980)); Start-Sleep -Seconds 3
    Beat ('  after resizing larger than 1420x900: ' + (App-Scene)); Shot ('s' + $n + '-large.png')
  }
  Beat 'W9: startup with the taskbar setting off, then on'
  Reset-Clean ('  a known state before the two starts at ' + $w + 'x' + $h)
  Set-HideTaskbar $false
  $l1 = Start-Process -FilePath $lnk -PassThru
  $t = 0; while ($t -lt 60) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
  Beat ('  setting off: window after ' + $t + ' s [' + (App-Window) + '], app processes ' + ((App-Pids) -join ',') + ', taskbar ' + [DS]::Probe('Shell_TrayWnd'))
  Start-Sleep -Seconds 8
  Beat ('  setting off, 8 s later: taskbar ' + [DS]::Probe('Shell_TrayWnd') + '; state files ' + (StateFiles).Count + '; watchdog ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
  Shot ('s' + $n + '-setting-off.png')
  foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
  Start-Sleep -Seconds 2
  Set-HideTaskbar $true
  $l2 = Start-Process -FilePath $lnk -PassThru
  $t = 0; while ($t -lt 60) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
  Beat ('  setting on: window after ' + $t + ' s [' + (App-Window) + '], app processes ' + ((App-Pids) -join ','))
  $t0 = Get-Date; $hid = $null
  while (((Get-Date) - $t0).TotalSeconds -lt 30) { if (-not [DS]::Visible('Shell_TrayWnd')) { $hid = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }; Start-Sleep -Milliseconds 250 }
  Beat ('  setting on: the taskbar read hidden after ' + $hid + ' s; state files ' + (StateFiles).Count + '; watchdog ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
  Shot ('s' + $n + '-setting-on.png')
  foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
  Start-Sleep -Seconds 3
  Beat ('  after the kill the taskbar reads: ' + [DS]::Probe('Shell_TrayWnd'))
  if (-not [DS]::Visible('Shell_TrayWnd')) { Beat ('  the harness shows the taskbar: ' + [DS]::Show('Shell_TrayWnd')) }
}

Beat 'W10: normal shutdown, and what is left behind'
Reset-Clean '  the reset before the end'
$left = @(Get-TrayButtons)
Beat ('  icons named for Ryxo after everything: ' + $left.Count)
Beat ('  app processes at the end: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes at the end: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Beat ('  state files at the end: ' + (StateFiles).Count)
Beat ('  the taskbar at the end: ' + [DS]::Probe('Shell_TrayWnd'))
Shot 'w10-end.png'
Beat 'done'
exit 0
