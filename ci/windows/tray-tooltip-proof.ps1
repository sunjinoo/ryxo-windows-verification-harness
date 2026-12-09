<#
The notification area, with the app running and the taskbar visible. Hovering is not proof: after every hover this
script captures a frame around the point and lists every visible top-level window whose rect contains that point, so a
tooltip that is not a tooltips_class32 window still shows up. Then it clicks the overflow chevron, reads the flyout
window if one appears, and hovers the icons inside it the same way. Every line printed is a reading.
#>
param(
  [string]$Root = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-tray.txt'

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
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
  public static void Close(long h) { PostMessageW(new IntPtr(h), 0x0010, IntPtr.Zero, IntPtr.Zero); }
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
$settings = Join-Path $cfg 'settings-lite.json'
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


function Shot-Crop([string]$name, [int]$cx, [int]$cy, [int]$cw, [int]$ch) {
  $sw = [System.Windows.Forms.SystemInformation]::VirtualScreen.Width
  $sh = [System.Windows.Forms.SystemInformation]::VirtualScreen.Height
  $x0 = [math]::Max(0, $cx - [int]($cw / 2))
  $y0 = [math]::Max(0, $cy - [int]($ch / 2))
  if (($x0 + $cw) -gt $sw) { $x0 = $sw - $cw }
  if (($y0 + $ch) -gt $sh) { $y0 = $sh - $ch }
  $bmp = New-Object System.Drawing.Bitmap($cw, $ch)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x0, $y0, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p + ' around ' + $cx + ',' + $cy + ' (' + $cw + 'x' + $ch + ' from ' + $x0 + ',' + $y0 + ')')
}

function Windows-At([int]$x, [int]$y, [string]$label) {
  Beat ($label + ': visible top-level windows whose rect contains ' + $x + ',' + $y)
  $n = 0
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q.Count -lt 5) { continue }
    if ($q[2] -match '^(Shell_TrayWnd|Progman|WorkerW|Windows\.UI\.Composition\.DesktopWindowContentBridge|Windows\.UI\.Input\.InputSite\.WindowClass|MSTaskSwWClass|MSTaskListWClass|ReBarWindow32|TrayNotifyWnd|Start|TrayDummySearchControl)$') { continue }
    if ($q[3] -match '^Ryxo - ') { continue }
    $r = $q[4].Split(',')
    if (($x -ge [int]$r[0]) -and ($x -le [int]$r[2]) -and ($y -ge [int]$r[1]) -and ($y -le [int]$r[3])) {
      $n = $n + 1
      Beat ('    ' + $f)
    }
  }
  Beat ('    count: ' + $n)
  return $n
}

function Tooltip-Read([string]$label) {
  $tp = [DS]::Probe('tooltips_class32')
  $m = [regex]::Match($tp, 'handle (\d+), visible')
  $line = $label + ': tooltips_class32 ' + $tp
  if ($m.Success) {
    $h = [long]$m.Groups[1].Value
    $kids = @([DS]::ChildrenH($h))
    $line = $line + ' | its own text [' + [DS]::TextOf($h) + '] | its children: ' + $kids.Count
    foreach ($k in $kids) { $line = $line + ' (' + $k + ')' }
  }
  Beat $line
  if ($m.Success) { return $true } else { return $false }
}

function All-Visible([string]$label) {
  Beat ($label + ': every visible top-level window with a rect touching the bottom 200 px of the screen')
  $sy = [System.Windows.Forms.SystemInformation]::VirtualScreen.Height
  $n = 0
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q.Count -lt 5) { continue }
    $r = $q[4].Split(',')
    if ([int]$r[3] -lt ($sy - 200)) { continue }
    if ([int]$r[2] -lt 0) { continue }
    $n = $n + 1
    Beat ('    ' + $f)
  }
  Beat ('    count: ' + $n)
  return $n
}

Beat 'R0: this machine'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
$modes = @()
for ($i = 0; $i -lt 200; $i++) { $m = [DS]::Mode($i); if (-not $m) { break }; $modes = $modes + $m }
Beat ('  the driver reports ' + $modes.Count + ' modes: ' + (($modes | Select-Object -Unique) -join ', '))
$screenStart = [DS]::Screen()
Beat ('  the screen before anything: ' + $screenStart)

Beat 'R1: the app has to be on this machine and running'
Beat ('  the start menu shortcut is there: ' + (Test-Path $lnk) + '; the install folder is there: ' + (Test-Path $appDir))
if (-not (Test-Path $lnk)) {
  if ($Root -and (Test-Path (Join-Path $Root 'Setup.cmd'))) {
    Beat '  it is not installed here, so it is installed from the package first'
    $io = Join-Path $OutDir 'tray-install-output.txt'
    $ie = Join-Path $OutDir 'tray-install-error.txt'
    $ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install lite /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
    $idone = $ip.WaitForExit(300000)
    $icode = 'still running'
    if ($idone) { $icode = $ip.ExitCode }
    Beat ('  that install exited: ' + $idone + ', exit code ' + $icode)
    if (Test-Path $ie) { Beat '  its error stream, verbatim:'; foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
    Beat ('  the start menu shortcut is there now: ' + (Test-Path $lnk))
  } else { Beat '  no package root, so nothing can be measured'; Beat 'done'; exit 0 }
}

Beat 'R2: a size with room for the taskbar, the setting off, and the app running'
Beat ('  ' + [DS]::SetMode(1600, 900))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen())
Reset-Clean '  a known state'
Set-HideTaskbar $false
Beat ('  the taskbar with the setting off: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  the tray inside the taskbar, before the app starts: ' + (Tray-Inside))
$lp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut, pid ' + $lp.Id)
$t = 0
while ($t -lt 60) { Start-Sleep -Seconds 1; $t = $t + 1; if ((App-Window) -ne '') { break } }
$aw = App-Window
if ($aw -eq '') { Beat '  no app window appeared within 60 s, so nothing below can be measured'; Beat 'done'; exit 0 }
Beat ('  the app window after ' + $t + ' s: ' + $aw)
Beat ('  app processes: ' + ((App-Pids) -join ','))
Start-Sleep -Seconds 8
Beat ('  the taskbar while the app runs with the setting off: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  the tray inside the taskbar: ' + (Tray-Inside))
Shot 'tray-1-with-the-app-running.png'

$trayKid = @([DS]::Children('Shell_TrayWnd') | Where-Object { $_ -match '\|TrayNotifyWnd\|' })
if ($trayKid.Count -eq 0) { Beat '  there is no notification area window in the taskbar, so nothing can be hovered'; Beat 'done'; exit 0 }
$tf = $trayKid[0].Split('|')
$tr = $tf[4].Split(',')
$tx0 = [int]$tr[0]; $ty0 = [int]$tr[1]; $tx1 = [int]$tr[2]; $ty1 = [int]$tr[3]
$my = [int](($ty0 + $ty1) / 2)
Beat ('R3: hovering across the notification area ' + $tx0 + ',' + $ty0 + ' to ' + $tx1 + ',' + $ty1 + ' at y ' + $my + ', a frame at every point')
$pts = 0; $tips = 0; $pops = 0
$x = $tx1 - 12
$i3 = 0
while ($x -gt ($tx0 + 4)) {
  $i3 = $i3 + 1
  $pts = $pts + 1
  Beat ('  point ' + $i3 + ' at ' + $x + ',' + $my)
  [DS]::Hover($x, $my)
  Start-Sleep -Milliseconds 2500
  Shot-Crop ('tray-hover-' + $i3 + '.png') $x $my 420 140
  if (Tooltip-Read '    after the hover') { $tips = $tips + 1 }
  if ((Windows-At $x $my '    after the hover') -gt 0) { $pops = $pops + 1 }
  $x = $x - 8
}
Beat ('  hover points: ' + $pts + '; points where the tooltip window was visible: ' + $tips + '; points where any other window covered the point: ' + $pops)

Beat 'R4: the window closed to the tray, and the tray read again'
$aw2 = App-Window
if ($aw2 -ne '') {
  $q2 = $aw2.Split('|')
  Beat ('  closing the window hwnd ' + $q2[0] + ' with WM_CLOSE')
  [DS]::Close([long]$q2[0])
  Start-Sleep -Seconds 6
  Beat ('  app processes after the close: ' + ((App-Pids) -join ','))
  Beat ('  the app window after the close: [' + (App-Window) + ']')
  Beat ('  the taskbar after the close: ' + [DS]::Probe('Shell_TrayWnd'))
  Beat ('  the tray inside the taskbar after the close: ' + (Tray-Inside))
  Shot 'tray-3-after-close.png'
  Beat '  hovering the tray again with the window closed, a frame at every point'
  $i6 = 0
  $x2 = $tx1 - 8
  while ($x2 -gt ($tx0 + 4)) {
    $i6 = $i6 + 1
    [DS]::Hover($x2, $my)
    Start-Sleep -Milliseconds 2000
    Shot-Crop ('tray-closed-hover-' + $i6 + '.png') $x2 $my 420 140
    Beat ('  closed-state point ' + $i6 + ' at ' + $x2 + ',' + $my)
    [void](Tooltip-Read '    tooltip window')
    [void](Windows-At $x2 $my '    windows at the point')
    $x2 = $x2 - 8
  }
} else { Beat '  there was no app window to close' }

Beat 'R5: the overflow panel, found by clicking across the tray'
$panel = $null
$cx = $tx0 + 6
while (($cx -lt ($tx1 - 4)) -and ($panel -eq $null)) {
  Beat ('  clicking the tray at ' + $cx + ',' + $my)
  [DS]::Click($cx, $my)
  Start-Sleep -Milliseconds 1400
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q.Count -lt 5) { continue }
    if ($q[2] -notmatch 'Popup|Flyout|Overflow|NotifyIcon|Xaml') { continue }
    $rr = $q[4].Split(',')
    $hh = [int]$rr[3] - [int]$rr[1]
    if ($hh -gt 60) { $panel = $f; break }
  }
  if ($panel -ne $null) { Beat ('  a panel appeared after the click at ' + $cx + ': ' + $panel); Shot 'tray-4-overflow-panel.png'; break }
  $cx = $cx + 6
}
if ($panel -eq $null) { Beat '  no overflow panel taller than 60 px appeared anywhere across the tray' }
$fly = $panel
foreach ($f in [DS]::Windows()) {
  if ($fly -ne $null) { break }
  $q = $f.Split('|')
  if ($q.Count -lt 5) { continue }
  if ($q[2] -match 'Overflow|Flyout|XamlIsland|NotifyIcon') { $fly = $f; break }
  $r2 = $q[4].Split(',')
  if (([int]$r2[2] -gt $tx0) -and ([int]$r2[1] -lt $ty0) -and (([int]$r2[3] -ge ($ty0 - 120))) -and ($q[2] -notmatch '^(Shell_TrayWnd|Progman|WorkerW|TrayNotifyWnd|MSTaskSwWClass|ReBarWindow32|Windows\.UI\..*)$')) { $fly = $f; break }
}
if ($fly -eq $null) { Beat '  no overflow flyout window appeared, so no icon could be hovered there' }
else {
  Beat ('  the flyout: ' + $fly)
  $fq = $fly.Split('|')
  $fr = $fq[4].Split(',')
  $fx0 = [int]$fr[0]; $fy0 = [int]$fr[1]; $fx1 = [int]$fr[2]; $fy1 = [int]$fr[3]
  Beat ('  hovering inside the flyout ' + $fx0 + ',' + $fy0 + ' to ' + $fx1 + ',' + $fy1)
  $fx = $fx0 + 24
  $i4 = 0
  while ($fx -lt ($fx1 - 8)) {
    $i4 = $i4 + 1
    $fyy = [int](($fy0 + $fy1) / 2)
    Beat ('  flyout point ' + $i4 + ' at ' + $fx + ',' + $fyy)
    [DS]::Hover($fx, $fyy)
    Start-Sleep -Milliseconds 1200
    Shot-Crop ('tray-flyout-' + $i4 + '.png') $fx $fyy 420 140
    [void](Tooltip-Read '    after the hover')
    [void](Windows-At $fx $fyy '    after the hover')
    $fx = $fx + 24
  }
}

Beat 'R5: the machine put back'
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
Start-Sleep -Seconds 3
Reset-Clean '  the reset before the end'
Set-HideTaskbar $false
$bw = [int]($screenStart -split 'x')[0]; $bh = [int]($screenStart -split 'x')[1]
Beat ('  putting the display back to ' + $screenStart + ': ' + [DS]::SetMode($bw, $bh))
Start-Sleep -Seconds 2
Beat ('  the screen at the end: ' + [DS]::Screen())
Beat ('  the taskbar at the end: ' + [DS]::Probe('Shell_TrayWnd'))
Beat ('  app processes at the end: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes at the end: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Beat 'done'
exit 0
