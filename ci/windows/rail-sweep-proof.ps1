<#
The rail sweep: two editions, four sizes, and the app's own log read in full at every step.

Per size: the app is started fresh so the rail begins where it begins at startup, then three single wheel notches with
the cursor inside the rail, and after each one the exact bytes the app appended, verbatim, then three more seconds and
the bytes again so a value that moved and then went back is visible as a second line. Then Tab, Shift+Tab to come back
into the rail, and two Page Downs, again with the appended bytes. Then the Settings button against the window bottom, and a screenshot after the notches
and after the keys. The whole app log is copied into the artifact at the end of every size.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'max',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Sizes = '1024x768,1280x800,1366x768,1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-railsweep-' + $Edition + '.txt')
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
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
  public static bool Focus(long h) { return SetForegroundWindow(new IntPtr(h)); }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  public static string Foreground() {
    IntPtr h = GetForegroundWindow();
    if (h == IntPtr.Zero) { return "no window holds the foreground"; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    return "hwnd " + h.ToInt64() + ", pid " + pid + ", class [" + c.ToString() + "], title [" + t.ToString() + "], rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
  public static void WheelOne(int x, int y, int dir) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0800, 0, 0, (dir < 0 ? -120 : 120), IntPtr.Zero);
  }
  private static List<string> allw;
  private static bool AllCb(IntPtr h, IntPtr l) {
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    long style = GetWindowLongPtr(h, -16).ToInt64();
    long ex = GetWindowLongPtr(h, -20).ToInt64();
    allw.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + style.ToString("X8") + "|" + ex.ToString("X8") + "|" + (IsWindowVisible(h) ? "visible" : "hidden"));
    return true;
  }
  public static string[] AllWindows() {
    allw = new List<string>();
    EnumWindows(new EnumProc(AllCb), IntPtr.Zero);
    return allw.ToArray();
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


function Log-Delta([string]$log, [long]$from, [string]$label) {
  $now = 0
  if (Test-Path $log) { $now = (Get-Item $log).Length }
  Beat ('  ' + $label + ': the log is now ' + $now + ' bytes, ' + ($now - $from) + ' bytes added')
  if ($now -gt $from) {
    $fs = [System.IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
    $fs.Position = $from
    $sr = New-Object System.IO.StreamReader($fs)
    $added = $sr.ReadToEnd()
    $sr.Close(); $fs.Close()
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
  }
  return $now
}

function Rail-State {
  $sf = @(Get-ScrollFacts)
  foreach ($s in $sf) {
    if ($s.Kind -eq 'scrollable' -and $s.Vert -eq 'True') {
      Beat ('    the rail pane reports vertical ' + $s.Vert + ' at ' + $s.VertPct + ' percent, ' + $s.W + 'x' + $s.H + ' at ' + $s.X + ',' + $s.Y)
    }
  }
}

function Settings-Against-Bottom([int]$bottom) {
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($ap in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $ap)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          if ($el.Current.ControlType.ProgrammaticName -match 'Button' -and $el.Current.Name -match '(?i)^\s*settings\s*$|الإعدادات') {
            $r = $el.Current.BoundingRectangle
            $verdict = if (([int]$r.Y + [int]$r.Height) -le $bottom) { 'inside the window' } else { 'below the window edge' }
            Beat ('    Settings button at x ' + [int]$r.X + ' y ' + [int]$r.Y + ' h ' + [int]$r.Height + ', window bottom ' + $bottom + ': ' + $verdict)
            return
          }
        }
      }
    }
    Beat '    no Button named Settings was found in the app tree'
  } catch { Beat ('    the accessibility tree could not be read: ' + $_.Exception.Message) }
}

Beat ('S0: this machine, the package, and the sizes asked for: ' + $Sizes)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  screen: ' + [DS]::Screen() + '; edition asked for: ' + $Edition)
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
$log = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'

Beat 'S1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 5)) { Beat ('    out: ' + $l) }
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $inst 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))

$n = 0
foreach ($sz in ($Sizes -split ',')) {
  $n = $n + 1
  $wh = $sz.Trim() -split 'x'
  $w = [int]$wh[0]; $h = [int]$wh[1]
  Beat ('S' + ($n + 1) + ': ' + $w + 'x' + $h)
  Beat ('  ' + [DS]::SetMode($w, $h))
  Start-Sleep -Seconds 3
  Beat ('  screen now: ' + [DS]::Screen())
  Reset-Clean ('  a known state at ' + $w + 'x' + $h)
  Start-Sleep -Seconds 2
  if (Test-Path $log) { Remove-Item $log -Force -ErrorAction SilentlyContinue }
  Beat '  starting the app fresh, so the rail begins where it begins at startup'
  $sp = Start-Process -FilePath $lnk -PassThru
  $aw = ''
  $t = 0
  while ($t -lt 60) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
  if ($aw -eq '') { Beat '  no app window appeared within 60 s'; continue }
  Beat ('  the window handle exists after ' + $t + ' s; now waiting for the app itself to say the window is shown, so a notch cannot land in the middle of its startup')
  $tw = 0
  $shown = $false
  while ($tw -lt 120) {
    Start-Sleep -Seconds 1; $tw = $tw + 1
    if (Test-Path $log) {
      $hits = @(Select-String -Path $log -Pattern 'window shown|RAILGEOM settled|RAILGEOM startup' -ErrorAction SilentlyContinue)
      if ($hits.Count -ge 2) { $shown = $true; break }
    }
  }
  Beat ('  the app said its window was shown after ' + $tw + ' s more: ' + $shown)
  $q = $aw.Split('|'); $r = $q[4].Split(',')
  $left = [int]$r[0]; $top = [int]$r[1]; $right = [int]$r[2]; $bottom = [int]$r[3]
  Beat ('  the app window after ' + $t + ' s: hwnd ' + $q[0] + ', pid ' + $q[1] + ', rect ' + $q[4])
  Start-Sleep -Seconds 4
  $aw2 = App-Window
  if ($aw2 -ne '') {
    $q2 = $aw2.Split('|'); $r2 = $q2[4].Split(',')
    $left = [int]$r2[0]; $top = [int]$r2[1]; $right = [int]$r2[2]; $bottom = [int]$r2[3]
    $st = ''
    foreach ($wd in [DS]::AllWindows()) { $f = $wd.Split('|'); if ($f[0] -eq $q2[0]) { $st = 'style ' + $f[5] + ', extended style ' + $f[6] + ', ' + $f[7] } }
    Beat ('  settled: rect ' + $q2[4] + ', ' + $st)
  }
  Start-Sleep -Seconds 2
  Shot ('s' + $n + '-' + $w + 'x' + $h + '-start.png')
  if (Test-Path $log) {
    Beat ('  RAILGEOM and SURFACES at startup, verbatim (the log is ' + (Get-Item $log).Length + ' bytes)')
    foreach ($l in @(Select-String -Path $log -Pattern 'RAILGEOM|SURFACES')) { Beat ('    ' + $l.Line) }
  } else { Beat '  the app log is not there' }
  $prev = 0
  if (Test-Path $log) { $prev = (Get-Item $log).Length }
  $cx = $left + 120; $cy = [int](($top + $bottom) / 2)
  Beat ('  the notch point is ' + $cx + ',' + $cy + '; the app window is hwnd ' + $q[0] + ', pid ' + $q[1])
  [DS]::Focus([long]$q[0]) | Out-Null
  Start-Sleep -Milliseconds 400
  Beat ('  foreground before the notches: ' + [DS]::Foreground())
  foreach ($wd in [DS]::Windows()) {
    $f = $wd.Split('|')
    if ($f[1] -eq $q[1]) { continue }
    $rr = $f[4].Split(',')
    if ($cx -ge [int]$rr[0] -and $cx -le [int]$rr[2] -and $cy -ge [int]$rr[1] -and $cy -le [int]$rr[3]) {
      Beat ('  a window that is not the app covers the notch point: class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4] + ', pid ' + $f[1] + '; minimizing it now: ' + [DS]::ShowWindow([System.IntPtr][long]$f[0], 6))
    }
  }
  Start-Sleep -Milliseconds 600
  [DS]::Focus([long]$q[0]) | Out-Null
  Start-Sleep -Milliseconds 400
  Beat ('  foreground after clearing the point: ' + [DS]::Foreground())
  for ($i = 1; $i -le 3; $i++) {
    [DS]::WheelOne($cx, $cy, -1)
    Beat ('  notch ' + $i + ' sent at ' + (Get-Date -Format 'HH:mm:ss.fff') + ' at ' + $cx + ',' + $cy + ' (deltaY -120)')
    Start-Sleep -Seconds 2
    $prev = Log-Delta $log $prev ('after notch ' + $i)
    Start-Sleep -Seconds 3
    $prev = Log-Delta $log $prev ('three seconds later, notch ' + $i + ' settled, so a value that moved and then went back shows here as a second line')
    Rail-State
  }
  if ($w -eq 1366 -and $h -eq 768) {
    Beat '  three more notches at 1366x768, to see whether successive notches keep moving or stall at the end of the first page'
    for ($i2 = 4; $i2 -le 6; $i2++) {
      [DS]::WheelOne($cx, $cy, -1)
      Beat ('  notch ' + $i2 + ' sent at ' + (Get-Date -Format 'HH:mm:ss.fff') + ' at ' + $cx + ',' + $cy + ' (deltaY -120)')
      Start-Sleep -Seconds 2
      $prev = Log-Delta $log $prev ('after notch ' + $i2)
      Start-Sleep -Seconds 3
      $prev = Log-Delta $log $prev ('three seconds later, notch ' + $i2 + ' settled')
      Rail-State
    }
    Rail-State
    Shot ('s' + $n + '-' + $w + 'x' + $h + '-after-6notches.png')
  }
  Rail-State
  Shot ('s' + $n + '-' + $w + 'x' + $h + '-after-notches.png')
  Settings-Against-Bottom $bottom
  [DS]::Focus([long]$q[0]) | Out-Null
  Start-Sleep -Milliseconds 500
  [System.Windows.Forms.SendKeys]::SendWait('{TAB}')
  Beat ('  Tab sent at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  Start-Sleep -Seconds 2
  $prev = Log-Delta $log $prev 'after Tab'
  [System.Windows.Forms.SendKeys]::SendWait('+{TAB}')
  Beat ('  Shift+Tab sent at ' + (Get-Date -Format 'HH:mm:ss.fff') + ', from where Tab left the rail, to measure the way back in')
  Start-Sleep -Seconds 2
  $prev = Log-Delta $log $prev 'after Shift+Tab'
  Rail-State
  for ($k2 = 1; $k2 -le 2; $k2++) {
    [System.Windows.Forms.SendKeys]::SendWait('{PGDN}')
    Beat ('  Page Down ' + $k2 + ' sent at ' + (Get-Date -Format 'HH:mm:ss.fff'))
    Start-Sleep -Seconds 2
    $prev = Log-Delta $log $prev ('after Page Down ' + $k2)
  }
  Rail-State
  Shot ('s' + $n + '-' + $w + 'x' + $h + '-after-keys.png')
  Settings-Against-Bottom $bottom
  Beat '  every top-level window the app owns, with style and extended style'
  foreach ($wd in [DS]::AllWindows()) {
    $f = $wd.Split('|')
    if ($f[1] -ne $q[1]) { continue }
    $ex = [Convert]::ToInt64($f[6], 16)
    $ct = if (($ex -band 0x20) -ne 0) { 'click-through' } else { 'not-click-through' }
    $ly = if (($ex -band 0x80000) -ne 0) { 'layered' } else { 'not-layered' }
    Beat ('    class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4] + ' style ' + $f[5] + ' exstyle ' + $f[6] + ' ' + $ct + ' ' + $ly + ' ' + $f[7])
  }
  if (Test-Path $log) {
    $dst = Join-Path $OutDir ('ryxo-app-log-' + $w + 'x' + $h + '.txt')
    Copy-Item $log $dst -Force
    $all = @(Select-String -Path $log -Pattern 'SCROLL|RAILWHEEL|RAILKEY|RAILREVEAL|RAILTAB|RAILFOCUS|SURFACES')
    Beat ('  the whole log for this size: ' + @(Get-Content $log).Count + ' lines, ' + $all.Count + ' of them match, copied to ' + $dst)
    foreach ($l in $all) { Beat ('    whole-log: ' + $l.Line) }
  }
}

Beat 'S9: done; the machine put back'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | ForEach-Object { Beat ('  taskkill the app: ' + [string]$_) } }
foreach ($ww in (Watchdogs)) { & taskkill /f /pid $ww.ProcessId 2>&1 | ForEach-Object { Beat ('  taskkill the watchdog: ' + [string]$_) } }
Beat ('  app processes left: ' + (App-Pids).Count + '; watchdogs left: ' + (Watchdogs).Count)
Beat 'done'
