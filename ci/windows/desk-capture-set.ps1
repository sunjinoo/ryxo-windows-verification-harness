<#
Capture the real Windows desktop for each desktop theme, one theme at a time.

Mode index: open the Themes page, scroll the whole grid from the top and record every numbered card's own name, so each
key can be tied to its name.

Mode capture: for each key in the list, start the app with -Ddsx.desktopTheme=<key>, wait until the Windows wallpaper
setting is that key's own jpg and the dock and widget windows exist, close the main window to the tray, dismiss any
leftover RYXO box, capture the desktop, and record one line per theme with the key, the wallpaper path and hash, the dock
and widget rects, the file, the source, the edition and the build.

Nothing here asserts a pass. Every line is a reading.
#>
<#
Old header:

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
  [string]$Keys = 'index',
  [string]$Shard = '',
  [switch]$Watch,
  [string]$TraySwitch = '0',
  [switch]$SafeProbe,
  [string]$ThemeChange = '',
  [switch]$MarkerScan,
  [switch]$MinimizeShot,
  [switch]$Autostart,
  [switch]$AiProbe,
  [switch]$AssistantPage,
  [switch]$DamageCheck,
  [switch]$Inventory,
  [switch]$GridProbe,
  [string]$Modes = '',
  [string]$AiAsk = '',
  [switch]$SkinShot,
  [switch]$Flicker,
  [string]$HideAfter = '0',
  [switch]$TrayExit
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
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static bool CloseWin(long h) { return PostMessageW(new IntPtr(h), 0x0010, IntPtr.Zero, IntPtr.Zero); }
  public static bool ShowWin(long h, int c) { return ShowWindow(new IntPtr(h), c); }
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibraryW(string path);
  [DllImport("kernel32.dll")] public static extern uint GetLastError();
  public static void KeyDown(byte vk) { keybd_event(vk, 0, 0, IntPtr.Zero); }
  public static void KeyUp(byte vk) { keybd_event(vk, 0, 2, IntPtr.Zero); }
  public static long Find(string cls) { return FindWindowW(cls, null).ToInt64(); }
  public static void RightClickAt(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0008, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0010, 0, 0, 0, IntPtr.Zero);
  }
  public static void LeftClickAt(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }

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
$wpDir = Join-Path $env:APPDATA 'Ryxo\wallpapers'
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

if ($TrayExit) {
  $tn = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\TrayNotify'
  try {
    Set-ItemProperty -Path $tn -Name EnableAutoTray -Value 0 -Type DWord -ErrorAction Stop
    Beat '  EnableAutoTray set to 0, so every notification icon is shown and the Ryxo icon is not behind the chevron'
  } catch { Beat ('  EnableAutoTray could not be set: ' + $_.Exception.Message) }
  & taskkill /f /im explorer.exe 2>&1 | Out-Null
  Start-Sleep -Seconds 2
  Start-Process 'explorer.exe' | Out-Null
  Start-Sleep -Seconds 6
  Beat '  explorer restarted before anything else, so the tray is rebuilt with the icons shown'
}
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




function Get-MainWindowHwnd {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if (($ap -contains [int]$q[1]) -and $q[3] -match '^Ryxo - ') { return [int64]$q[0] } }
  return 0
}
function Get-MainElements {
  $out = @()
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $out }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $r = $el.Current.BoundingRectangle
      if ((-not $nm) -and ($ct -notmatch 'Image')) { continue }
      $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
    }
  } catch { }
  return $out
}
function Find-Button([string]$name) {
  foreach ($e in (@(Get-MainElements) | Sort-Object Y, X)) { if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq $name)) { return $e } }
  return $null
}
function Invoke-Element([string]$regex, [string]$exact) {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $null }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      if (-not $nm) { continue }
      $ok = $false
      if ($exact) { if ($nm.Trim() -eq $exact) { $ok = $true } }
      elseif ($regex) { if ($nm -match $regex) { $ok = $true } }
      if (-not $ok) { continue }
      try {
        $p1 = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        if ($p1) { $p1.Invoke(); return $nm.Trim() }
      } catch { }
      try {
        $p2 = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        if ($p2) { $p2.Select(); return $nm.Trim() }
      } catch { }
    }
  } catch { }
  return $null
}
function Scroll-Until([string]$name) {
  for ($i = 0; $i -lt 40; $i++) {
    $b = Find-Button $name
    if ($b -and $b.Y -gt 60 -and ($b.Y + $b.H) -lt 700) { return $b }
    [DS]::WheelOne(700, 420, -1); Start-Sleep -Milliseconds 700
  }
  return (Find-Button $name)
}
function Widget-Lines {
  $e = @(Get-MainElements)
  foreach ($k in @('CPU', 'MEMORY', 'NETWORK', 'WEATHER', 'DATE')) {
    $lab = @($e | Where-Object { $_.Name -eq $k }) | Select-Object -First 1
    if ($lab) {
      $vals = @($e | Where-Object { $_.X -ge $lab.X -and $_.X -le ($lab.X + 200) -and $_.Y -gt $lab.Y -and $_.Y -le ($lab.Y + 70) -and $_.Name -and $_.Name -ne $k } | Sort-Object Y, X | Select-Object -First 1)
      if ($vals.Count -gt 0) { Beat ('    widget ' + $k + ': [' + (Clean-Name $vals[0].Name) + ']') }
    }
  }
}


function Wallpaper-Read {
  $wp = ''
  try { $wp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper } catch { }
  $hash = 'none'
  if ($wp -and (Test-Path $wp)) { $hash = (Get-FileHash -Algorithm SHA256 -Path $wp).Hash.Substring(0, 16) }
  Beat ('  the Windows wallpaper setting: [' + $wp + '] hash ' + $hash)
  return $wp
}
function App-Windows-List {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($ap -contains [int]$q[1]) { Beat ('    app window: hwnd ' + $q[0] + ' class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4] + ' visible ' + $q[5]) }
  }
}
function Click-Rail([string]$label) {
  foreach ($e in (@(Get-MainElements) | Sort-Object Y, X)) {
    if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and ($e.Name.Trim() -eq $label)) { [DS]::Click($e.X + [int]($e.W/2), $e.Y + [int]($e.H/2)); Start-Sleep -Seconds 4; return $true }
  }
  return $false
}


function Dismiss-Boxes {
  $n = 0
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[2] -match '32770' -and $q[3] -match 'RYXO') {
      $h = [IntPtr][int64]$q[0]
      [DS]::ShowWindow($h, 0) | Out-Null
      $n++
    }
  }
  if ($n -gt 0) { Beat ('  hid ' + $n + ' leftover RYXO box(es) before the capture') }
}
function Dismiss-OSDialogs {
  $ap = App-Pids
  $n = 0
  for ($pass = 1; $pass -le 2; $pass++) {
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[2] -ne '#32770') { continue }
    if ($ap -contains [int]$q[1]) { continue }
    if ($q[3] -notmatch '^(System Pro|Performance Options|Virtual Memory|Environment Variables|Advanced)') { continue }
    $null = [DS]::CloseWin([int64]$q[0])
    Beat ('  asked the machine dialog [' + $q[3] + '] pid ' + $q[1] + ' to close, so it is not in the picture')
    $n++
  }
  Start-Sleep -Milliseconds 500
  }
  if ($n -gt 0) { Start-Sleep -Seconds 2 }
}
function Get-TrayIcon {
  $out = @()
  $sw = [DS]::Screen()
  $screenW = [int]($sw.Split('x')[0])
  $trayFrom = $screenW - 400
  Beat ('  looking for the icon only in the notification area, from x ' + $trayFrom + ' to ' + $screenW)
  foreach ($cls in @('Shell_TrayWnd', 'TopLevelWindowForOverflowXamlIsland', 'NotifyIconOverflowWindow')) {
    $h = [DS]::Find($cls)
    if ($h -eq 0) { continue }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $nm = $el.Current.Name
        if ($nm -and $nm -match '(?i)ryxo') {
          $r = $el.Current.BoundingRectangle
          if ([int]$r.Width -gt 0) {
            Beat ('    a Ryxo element in ' + $cls + ': [' + $nm + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height)
            if ([int]$r.X -ge $trayFrom) { $out = $out + [pscustomobject]@{ Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height } }
          }
        }
      }
    } catch { }
  }
  return $out
}
function Find-App-Menu {
  param([int[]]$ap)
  $winList = [DS]::Windows()
  foreach ($f in $winList) {
    $q = $f.Split('|')
    if ($q[2] -eq '#32768') {
      if ($ap -contains [int]$q[1]) { return $q }
    }
  }
  return $null
}
function Runner-Console-Windows {
  $out = @()
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[2] -eq 'CASCADIA_HOSTING_WINDOW_CLASS' -or $q[3] -match 'HostedComputeAgent') { $out = $out + ,$q }
  }
  return $out
}
function Hide-RunnerConsole {
  foreach ($q in @(Runner-Console-Windows)) {
    $null = [DS]::ShowWin([int64]$q[0], 0)
    Beat ('  hid the runner terminal [' + $q[3] + '] hwnd ' + $q[0] + ' so no console is in the picture')
  }
}
function Show-RunnerConsole {
  foreach ($q in @(Runner-Console-Windows)) { $null = [DS]::ShowWin([int64]$q[0], 5) }
}
function All-Windows-With-Process {
  Beat '  every top level window, titled or not, with pid and process name'
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    $pn = ''
    try { $pn = (Get-Process -Id ([int]$q[1]) -ErrorAction Stop).ProcessName } catch { $pn = 'unknown' }
    Beat ('    hwnd ' + $q[0] + ' pid ' + $q[1] + ' [' + $pn + '] class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4] + ' style ' + $q[5])
  }
}
function Press-Key([byte]$vk) {
  [DS]::KeyDown($vk); Start-Sleep -Milliseconds 70; [DS]::KeyUp($vk); Start-Sleep -Milliseconds 120
}
function Press-Combo([byte[]]$mods, [byte]$vk) {
  foreach ($m in $mods) { [DS]::KeyDown($m); Start-Sleep -Milliseconds 60 }
  Press-Key $vk
  foreach ($m in $mods) { [DS]::KeyUp($m) }
  Start-Sleep -Milliseconds 200
}
function Focused-Name {
  $nm = ''
  try { $fe = [System.Windows.Automation.AutomationElement]::FocusedElement; $nm = $fe.Current.Name } catch { }
  return $nm
}
function Wallpaper-Now {
  $wp = ''
  try { $wp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper } catch { }
  return $wp
}
function SafeFlag {
  $f = Join-Path $cfg ('settings-' + $Edition + '.json')
  if (-not (Test-Path $f)) { return ('no settings file at ' + $f) }
  $raw = Get-Content $f -Raw
  $out = @()
  $m = [regex]::Match($raw, '"cleanExit"\s*:\s*(true|false)')
  if ($m.Success) { $out = $out + ('cleanExit=' + $m.Groups[1].Value) } else { $out = $out + 'no cleanExit key' }
  $m2 = [regex]::Match($raw, '"safeMode"\s*:\s*(true|false)')
  if ($m2.Success) { $out = $out + ('safeMode=' + $m2.Groups[1].Value) } else { $out = $out + 'no safeMode key' }
  return (($out -join ', ') + ' in ' + $f)
}
function Layer-Windows {
  $dock = ''; $wid = ''
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[3] -eq 'RYXO Desktop Dock') { $dock = $q[0] + ' ' + $q[4] }
    if ($q[3] -eq 'RYXO Desktop Widgets') { $wid = $q[0] + ' ' + $q[4] }
  }
  return @($dock, $wid)
}
function Start-Theme([string]$key) {
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1200
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $key
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  return $true
}
function Close-MainWindow {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $false }
  $q = @([DS]::Windows() | Where-Object { $_.Split('|')[0] -eq [string]$h }) | Select-Object -First 1
  if ($q) { $mpid = [int]$q.Split('|')[1]; $pr = Get-Process -Id $mpid -ErrorAction SilentlyContinue; if ($pr) { $null = $pr.CloseMainWindow() } }
  for ($i = 0; $i -lt 4; $i++) {
    Start-Sleep -Seconds 1
    if ((Get-MainWindowHwnd) -eq 0) { Beat ('    the main window left the screen after ' + ($i + 1) + ' s'); return $true }
  }
  $r = @([DS]::Windows() | Where-Object { $_.Split('|')[0] -eq [string]$h }) | Select-Object -First 1
  if ($r) {
    $rect = $r.Split('|')[4]
    $parts = $rect -split ','
    $x = [int]$parts[2] - 18; $y = [int]$parts[1] + 14
    Beat ('    the main window was still there, clicking its close box at ' + $x + ',' + $y)
    [DS]::Click($x, $y)
    for ($i = 0; $i -lt 12; $i++) { Start-Sleep -Seconds 1; if ((Get-MainWindowHwnd) -eq 0) { Beat ('    the main window left the screen after the close box, ' + ($i + 1) + ' s'); return $true } }
  }
  Beat '    the main window is still on screen; the capture will show it'
  return $false
}

$modesList = @()
if ($Modes) { $modesList = @($Modes.Split(',') | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }) }
function Has-Mode($n) { return ($modesList -contains $n) }
function Edition-File { return (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') }
Beat ('  modes asked for on this run: [' + ($modesList -join ',') + ']')

if ($Shard -eq '' -and $Keys -eq 'index') {
  Beat 'I1: every numbered card name on the Themes grid, in order'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  Remove-Item Env:\JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '" --nav=themes')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  the app window is up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 10
  $seen = @{}
  for ($i = 0; $i -lt 400; $i++) {
    foreach ($e in @(Get-MainElements)) {
      if ($e.Name -and ($e.Name -match '^\s*(\d{1,3})\.\s*(.+)$')) {
        $k = $matches[1].PadLeft(2, '0'); $nm = $matches[2].Trim()
        if (-not $seen.ContainsKey($k)) { $seen[$k] = $nm; Beat ('    ' + $k + ' [' + $nm + ']') }
      }
    }
    [DS]::WheelOne(700, 420, -1); Start-Sleep -Milliseconds 600
  }
  Beat ('  distinct cards seen: ' + $seen.Count)
  $out = Join-Path $OutDir ('theme-index-' + $Edition + '.txt')
  $lines = @($seen.Keys | Sort-Object | ForEach-Object { $_ + ' ' + $seen[$_] })
  Set-Content -Path $out -Value $lines
  Beat ('  written: ' + $out + ' (' + $lines.Count + ' lines)')
  Beat 'done'
  return
}

if ($Shard -ne '') {
  $map = @{
    'pilot' = @('89', '104', '276')
    's1' = @(1..60)
    's2' = @(61..120)
    's3' = @(121..180)
    's4' = @(181..240)
    's5' = @(241..300)
  }
  if ($Shard -eq 'keys') {
    $raw = [string]$Keys
    Beat ('C0: shard [keys], so the key list is the -Keys value: [' + $raw + ']')
  } elseif ($map.ContainsKey($Shard)) {
    $raw = (@($map[$Shard] | ForEach-Object { [string]$_ }) -join ',')
    Beat ('C0: shard [' + $Shard + '] is the range ' + $raw)
  } else {
    Beat ('C0: shard [' + $Shard + '] is not defined in this script (pilot, s1..s5, keys), so nothing was launched')
    Beat 'done'
    return
  }
} else {
  $raw = [string]$Keys
}
$keyList = @()
$seps = [char[]]@(',', ';', ' ', "`t", "`r", "`n")
foreach ($part in $raw.Split($seps, [System.StringSplitOptions]::RemoveEmptyEntries)) { $t = $part.Trim(); if ($t -ne '') { $keyList = $keyList + $t } }
Beat ('C0: the key list is [' + $raw + '] (' + $raw.Length + ' characters), read as ' + $keyList.Count + ' key(s): ' + ($keyList -join ' | '))
if ($keyList.Count -eq 0) { Beat '  no keys, so nothing was launched'; Beat 'done'; return }
Beat ('  the Windows wallpaper before anything starts: [' + (Wallpaper-Now) + ']')

if ([int]$TraySwitch -gt 0) {
  $secs = [int]$TraySwitch
  $k = (@($keyList)[0]).Trim().PadLeft(2, '0')
  $before = Wallpaper-Now
  $beforeHash = 'none'
  if ($before -and (Test-Path $before)) { $beforeHash = (Get-FileHash -Algorithm SHA256 -Path $before).Hash.Substring(0, 16) }
  Beat ('T0: tray exit switch run, theme ' + $k + ', launched with --tray-exit-after=' + $secs)
  Beat ('  the wallpaper before the app started: [' + $before + '] hash ' + $beforeHash)
  if ($SafeProbe) {
    Beat 'P0: safe mode probe - a clean start, then an unclean end, then the switch exit'
    Beat ('  settings at the very start: ' + (SafeFlag))
    Beat ('  settings files in ' + $cfg + ': ' + ((Get-ChildItem $cfg -Filter 'settings-*.json' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes' }) -join ', '))
    $null = Start-Theme $k
    $pw = ''; $pt = 0
    while ($pt -lt 70 -and -not $pw) { Start-Sleep -Seconds 1; $pt++; $pw = App-Window }
    Beat ('  the probe start had its window up after ' + $pt + ' s: ' + [bool]$pw)
    Start-Sleep -Seconds 5
    Beat ('  settings while it is running: ' + (SafeFlag))
    $kill = App-Pids
    Beat ('  ending it with taskkill so the next start sees an unclean end: pid(s) [' + ($kill -join ',') + ']')
    foreach ($pp in $kill) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 3
    Beat ('  settings right after the kill: ' + (SafeFlag))
    Beat ('  the app pid(s) after the kill: [' + ((App-Pids) -join ',') + ']')
    $markerPath = Join-Path $cfg 'last-run-crashed'
    $ms = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    [System.IO.File]::WriteAllText($markerPath, [string]$ms, (New-Object System.Text.UTF8Encoding($false)))
    Beat ('  placed the crash marker at ' + $markerPath + ': ' + (Get-Item $markerPath).Length + ' bytes, content ' + $ms)
    Beat ('  the marker is there before the launch: ' + (Test-Path $markerPath))
    Beat ('  the settings the next start will read: ' + (SafeFlag))
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1200
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $k
  $argline = '"' + $cmd + '" --tray-exit-after=' + $secs
  Beat ('  the command line handed to the launcher: ' + $argline)
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $argline) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  the app window is up after ' + $t + ' s: ' + [bool]$aw)
  $lw = @(Layer-Windows); $w = 0
  while ($w -lt 40 -and $lw[0] -eq '') { Start-Sleep -Seconds 1; $w++; $lw = @(Layer-Windows) }
  Beat ('  the layer before the switch fires: dock [' + $lw[0] + '] widgets [' + $lw[1] + '], wallpaper [' + (Wallpaper-Now) + ']')
  $t0 = Get-Date
  $fired = $false
  while (((Get-Date) - $t0).TotalSeconds -lt ($secs + 12)) {
    Start-Sleep -Seconds 1
    if ((-not $fired) -and (Test-Path $appLog)) { $fired = [bool](@(Get-Content $appLog | Where-Object { $_ -match 'tray exit switch' }).Count) }
  }
  $ap = App-Pids
  $alive = @($ap | Where-Object { $null -ne (Get-Process -Id $_ -ErrorAction SilentlyContinue) })
  Beat ('  ' + ($secs + 12) + ' s after the launch: app pid(s) [' + ($ap -join ',') + '], still running [' + ($alive -join ',') + ']')
  $lw = @(Layer-Windows)
  Beat ('  the layer now: dock [' + $lw[0] + '] widgets [' + $lw[1] + ']')
  $after = Wallpaper-Now
  $afterHash = 'none'
  if ($after -and (Test-Path $after)) { $afterHash = (Get-FileHash -Algorithm SHA256 -Path $after).Hash.Substring(0, 16) }
  Beat ('  the wallpaper now: [' + $after + '] hash ' + $afterHash)
  Beat ('  the wallpaper is back to the machine own: ' + ($after -eq $before))
  Beat ('  settings after the clean exit: ' + (SafeFlag))
  $titles = @()
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo') { $titles = $titles + ($q[3] + ' pid ' + $q[1] + ' ' + $q[4]) } }
  Beat ('  windows named for Ryxo now: ' + ($titles -join ' | '))
  Beat '  the app log tail, unedited:'
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 60)) { Beat ('    ' + $l) } } else { Beat '    there is no app log' }
  if (Test-Path $appLog) {
    $sw = @(Get-Content $appLog | Where-Object { $_ -match 'tray exit switch' })
    Beat ('  lines matching tray exit switch: ' + $sw.Count)
    foreach ($l in $sw) { Beat ('    ' + $l) }
    $sm = @(Get-Content $appLog | Where-Object { $_ -match '(?i)safe.?mode' })
    Beat ('  lines matching safe mode: ' + $sm.Count)
    foreach ($l in $sm) { Beat ('    ' + $l) }
  }
  Beat '  the Windows event log, Application, errors and criticals in the last 10 minutes:'
  try {
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-10); Level = 1, 2 } -ErrorAction Stop)
    Beat ('    entries: ' + $ev.Count)
    foreach ($e in ($ev | Select-Object -First 10)) { Beat ('    ' + $e.TimeCreated.ToString('HH:mm:ss') + ' [' + $e.ProviderName + '] id ' + $e.Id + ' ' + (($e.Message -split "`n")[0])) }
  } catch { Beat ('    the event log could not be read: ' + $_.Exception.Message) }
  Beat '  every top level window, titled or not, with pid and process name'
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); Beat ('    hwnd ' + $q[0] + ' pid ' + $q[1] + ' class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4]) }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 1
  $null = Shot ('tray-switch-' + $k)
  Beat ('  captured tray-switch-' + $k + '.png')
  Beat 'S0: start the app again after the clean exit, to read whether it comes up in safe mode'
  $null = Start-Theme $k
  $aw2 = ''; $t2 = 0
  while ($t2 -lt 70 -and -not $aw2) { Start-Sleep -Seconds 1; $t2++; $aw2 = App-Window }
  Beat ('  the app window is up again after ' + $t2 + ' s: ' + [bool]$aw2)
  Start-Sleep -Seconds 8
  $lw2 = @(Layer-Windows)
  Beat ('  the layer on the second start: dock [' + $lw2[0] + '] widgets [' + $lw2[1] + '], wallpaper [' + (Wallpaper-Now) + ']')
  Beat ('  settings after the second start: ' + (SafeFlag))
  $sf = Join-Path $cfg ('settings-' + $Edition + '.json')
  if (Test-Path $sf) {
    Beat ('  the settings file ' + $sf + ', ' + (Get-Item $sf).Length + ' bytes, unedited, first 80 lines:')
    foreach ($l in @(Get-Content $sf -TotalCount 80)) { Beat ('    ' + $l) }
    $keys = @([regex]::Matches((Get-Content $sf -Raw), '"(\w+)"\s*:') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
    Beat ('  every key name in the settings file: ' + ($keys -join ', '))
  } else { Beat ('  there is no settings file at ' + $sf) }
  if (Test-Path $appLog) {
    foreach ($pat in @('previous run did not exit cleanly', 'safe mode cleared', 'safe mode is on')) {
      $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') })
      Beat ('  [' + $pat + '] ' + $hit.Count + ' line(s)')
      foreach ($l in $hit) { Beat ('    ' + $l) }
    }
    $smAll = @(Get-Content $appLog | Where-Object { $_ -match '(?i)safe.?mode' })
    Beat ('  safe mode lines in the whole log: ' + $smAll.Count)
    foreach ($l in $smAll) { Beat ('    ' + $l) }
    Beat '  the log from the second start onwards, unedited:'
    foreach ($l in @(Get-Content $appLog -Tail 45)) { Beat ('    ' + $l) }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if ($Inventory -or (Has-Mode 'inventory')) {
  Beat 'I0: what the installed package actually ships, so the skins and the engine can be addressed by id'
  Beat ('  install root: ' + $appDir)
  Beat ('  installed edition file says: ' + (Edition-File))
  $dirs = @(Get-ChildItem $appDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
  Beat ('  folders at the top of the install root: ' + $dirs.Count)
  foreach ($d in $dirs) {
    $fs = @(Get-ChildItem $d.FullName -Recurse -File -ErrorAction SilentlyContinue)
    Beat ('    ' + $d.Name + '\  ' + $fs.Count + ' file(s), ' + [math]::Round((($fs | Measure-Object Length -Sum).Sum / 1MB), 1) + ' MB')
    foreach ($sub in @(Get-ChildItem $d.FullName -Directory -ErrorAction SilentlyContinue | Select-Object -First 12)) { Beat ('        ' + $d.Name + '\' + $sub.Name) }
  }
  $topFiles = @(Get-ChildItem $appDir -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending)
  Beat ('  files at the top of the install root: ' + $topFiles.Count)
  foreach ($f in $topFiles) { Beat ('    ' + $f.Name + '  ' + $f.Length + ' bytes') }
  Beat '  manifests and json that could name the skins:'
  $mans = @(Get-ChildItem $appDir -Recurse -File -Include *.json,*.manifest,*.txt -ErrorAction SilentlyContinue | Where-Object { $_.Length -lt 3MB -and $_.Name -match '(?i)skin|theme|manifest|catalog|index' } | Select-Object -First 25)
  Beat ('    candidates: ' + $mans.Count)
  foreach ($m in $mans) {
    Beat ('    ' + $m.FullName.Substring($appDir.Length) + '  ' + $m.Length + ' bytes')
    if ($m.Length -lt 200000) {
      $head = (Get-Content $m.FullName -Raw -ErrorAction SilentlyContinue)
      if ($head) { Beat ('      first 600 characters: ' + $head.Substring(0, [Math]::Min(600, $head.Length)).Replace("`r", ' ').Replace("`n", ' ')) }
    }
  }
  $skinDirs = @(Get-ChildItem $appDir -Recurse -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)skin' } | Select-Object -First 10)
  Beat ('  folders whose name mentions skins: ' + $skinDirs.Count)
  foreach ($sd in $skinDirs) {
    $kids = @(Get-ChildItem $sd.FullName -ErrorAction SilentlyContinue | Select-Object -First 40)
    Beat ('    ' + $sd.FullName.Substring($appDir.Length) + ' holds ' + @(Get-ChildItem $sd.FullName -ErrorAction SilentlyContinue).Count + ' item(s), first 40:')
    foreach ($k in $kids) { Beat ('      ' + $k.Name + $(if ($k.PSIsContainer) { '\' } else { '  ' + $k.Length + ' bytes' })) }
  }
  Beat '  the skin and theme lines the app logged, if it ran in this job:'
  foreach ($pat in @('skin library', 'skin applied', 'theme applied', 'skins')) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') } | Select-Object -Last 4) }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in $hit) { Beat ('      ' + $l) }
  }
  Beat 'done'
  return
}

if ($DamageCheck -or (Has-Mode 'damagecheck')) {
  Beat 'D0: install is done; now damage one runtime binary under ai\engine\bin and run Setup.cmd again'
  Beat ('  package root: ' + $Root)
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  $binDir = Join-Path $appDir 'ai\engine\bin'
  Beat ('  the runtime folder ' + $binDir + ' exists: ' + (Test-Path $binDir))
  $victim = $null
  if (Test-Path $binDir) {
    $files = @(Get-ChildItem $binDir -File -Recurse -ErrorAction SilentlyContinue | Sort-Object Length -Descending)
    Beat ('  files under it: ' + $files.Count)
    foreach ($f in $files) { Beat ('    ' + $f.Name + '  ' + $f.Length + ' bytes') }
    $victim = $files | Where-Object { $_.Extension -in @('.exe', '.dll') } | Select-Object -First 1
    if (-not $victim) { $victim = $files | Select-Object -First 1 }
  }
  if (-not $victim) {
    Beat '  there is no runtime file to damage under ai\engine\bin, so this check cannot run on this edition. That is the answer for this edition.'
    Beat 'done'
    return
  }
  Beat ('  the file that will be damaged: ' + $victim.FullName + '  ' + $victim.Length + ' bytes')
  $orig = [System.IO.File]::ReadAllBytes($victim.FullName)
  $origHash = (Get-FileHash -Algorithm SHA256 -Path $victim.FullName).Hash
  Beat ('  its sha256 before: ' + $origHash)
  $copy = [byte[]]$orig.Clone()
  $mid = [int]($copy.Length / 2)
  $copy[$mid] = [byte](($copy[$mid] + 1) % 256)
  try {
    [System.IO.File]::WriteAllBytes($victim.FullName, $copy)
    Beat ('  changed one byte at offset ' + $mid + ', name and size unchanged; sha256 now: ' + (Get-FileHash -Algorithm SHA256 -Path $victim.FullName).Hash)
  } catch {
    Beat ('  could not write the file: ' + $_.Exception.Message)
    Beat 'done'
    return
  }
  $setup = Join-Path $Root 'Setup.cmd'
  Beat ('  running Setup.cmd again from [' + $setup + '] with that file damaged')
  $o = Join-Path $env:RUNNER_TEMP 'setup-damaged-out.txt'
  $e = Join-Path $env:RUNNER_TEMP 'setup-damaged-err.txt'
  $t0 = Get-Date
  $sp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $Root -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $false
  while (-not $done -and ((Get-Date) - $t0).TotalSeconds -lt 600) { Start-Sleep -Seconds 2; try { $sp.Refresh(); if ($sp.HasExited) { $done = $true } } catch { $done = $true } }
  if (-not $done) { Beat '  Setup.cmd was still running after 600 s, stopping it'; try { & taskkill /f /pid $sp.Id 2>&1 | Out-Null } catch {} }
  Beat ('  Setup.cmd finished in ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s; exit code ' + $(if ($done) { $sp.ExitCode } else { 'killed' }))
  Beat ('  the damaged file afterwards: ' + $victim.FullName + ' exists ' + (Test-Path $victim.FullName))
  if (Test-Path $victim.FullName) {
    $after = (Get-FileHash -Algorithm SHA256 -Path $victim.FullName).Hash
    Beat ('    its sha256 after the re-run: ' + $after)
    Beat ('    it matches the original, so the re-run put the file back: ' + ($after -eq $origHash))
  }
  Beat ('  the install still runs after the re-run: starting the app and waiting for its window')
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw2 = ''; $tt = 0
  while ($tt -lt 70 -and -not $aw2) { Start-Sleep -Seconds 1; $tt++; $aw2 = App-Window }
  Beat ('    the app window came up after ' + $tt + ' s: ' + [bool]$aw2)
  Beat '  what it printed, stdout last 60 lines:'
  if (Test-Path $o) { foreach ($l in (Get-Content $o | Select-Object -Last 60)) { Beat ('    ' + $l) } }
  Beat '  stderr last 30 lines:'
  if (Test-Path $e) { foreach ($l in (Get-Content $e | Select-Object -Last 30)) { Beat ('    ' + $l) } }
  Beat '  the lines that decide whether it stopped where it should:'
  foreach ($pat in @('step', '2/8', 'ai', 'engine', 'damaged', 'corrupt', 'hash', 'failed', 'error')) {
    $hit = @()
    foreach ($f2 in @($o, $e)) { if (Test-Path $f2) { $hit += @(Get-Content $f2 | Where-Object { $_ -like ('*' + $pat + '*') }) } }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in ($hit | Select-Object -Last 3)) { Beat ('      ' + $l) }
  }
  Beat ('  the installed app is still there after the failed install: ' + (Test-Path (Join-Path $appDir 'ryxo.exe')))
  Beat '  restoring the byte and running Setup.cmd once more, to show the stop was caused by the damage'
  try { [System.IO.File]::WriteAllBytes($victim.FullName, $orig) } catch { Beat ('  could not restore: ' + $_.Exception.Message) }
  Beat ('  sha256 after restoring: ' + (Get-FileHash -Algorithm SHA256 -Path $victim.FullName).Hash)
  $o2 = Join-Path $env:RUNNER_TEMP 'setup-repaired-out.txt'
  $e2 = Join-Path $env:RUNNER_TEMP 'setup-repaired-err.txt'
  $t1 = Get-Date
  $sp2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '"')) -WorkingDirectory $Root -RedirectStandardOutput $o2 -RedirectStandardError $e2 -PassThru -NoNewWindow
  $done2 = $false
  while (-not $done2 -and ((Get-Date) - $t1).TotalSeconds -lt 600) { Start-Sleep -Seconds 2; try { $sp2.Refresh(); if ($sp2.HasExited) { $done2 = $true } } catch { $done2 = $true } }
  if (-not $done2) { Beat '  the repaired run was still running after 600 s, stopping it'; try { & taskkill /f /pid $sp2.Id 2>&1 | Out-Null } catch {} }
  Beat ('  repaired run finished in ' + [math]::Round(((Get-Date) - $t1).TotalSeconds, 1) + ' s; exit code ' + $(if ($done2) { $sp2.ExitCode } else { 'killed' }))
  if (Test-Path $o2) { foreach ($l in (Get-Content $o2 | Select-Object -Last 25)) { Beat ('    ' + $l) } }
  Beat 'done'
  return
}

if ($AssistantPage -or (Has-Mode 'assistantpage')) {
  Beat 'AP0: open the assistant page inside the running app, with the desktop layer up, and capture what it really shows'
  $key = '89'
  if ($keyList.Count -gt 0) { $key = $keyList[0].Trim() }
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $key
  $argline = '"' + $cmd + '"'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $argline) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up ' + [bool]$aw + ' after ' + $t + ' s; pid(s) [' + ((App-Pids) -join ',') + ']')
  Start-Sleep -Seconds 8
  $lw = @(Layer-Windows)
  Beat ('  the layer behind it: [' + $lw[0] + '] / [' + $lw[1] + ']')
  $els = @(Get-MainElements)
  Beat ('  elements on the page it opened with: ' + $els.Count)
  $cands = @($els | Where-Object { $_.Name -and ($_.Name -match '(?i)^\s*(ai|assistant|ryxo ai|ai assistant|ai engine)') })
  Beat ('  elements whose name starts with AI or Assistant: ' + $cands.Count)
  foreach ($c in $cands) { Beat ('    [' + $c.Name + '] at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H + ' [' + $c.Class + ']') }
  $nav = @($els | Where-Object { $_.Class -like '*Button*' -and $_.Name -and ($_.Name -match '(?i)ai|assistant') })
  Beat ('  buttons naming AI or assistant: ' + $nav.Count)
  foreach ($n in $nav) { Beat ('    [' + $n.Name + '] at ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H) }
  if ($nav.Count -eq 0) {
    Beat '  no button on this page names AI or assistant, so there is nothing to open. The page list above is what exists.'
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Beat 'done'
    return
  }
  $target = $nav[0]
  $cx = $target.X + [int]($target.W / 2)
  $cy = $target.Y + [int]($target.H / 2)
  Beat ('  clicking [' + $target.Name + '] at ' + $cx + ',' + $cy)
  $null = [DS]::Click($cx, $cy)
  Start-Sleep -Seconds 5
  $els2 = @(Get-MainElements)
  Beat ('  elements after the click: ' + $els2.Count + '; the first 60 named ones:')
  $shown = 0
  foreach ($e in $els2) {
    if (-not $e.Name) { continue }
    if ($shown -ge 60) { break }
    Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' [' + $e.Class + '] ' + $e.Name)
    $shown++
  }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 1
  $null = Shot ('assistant-page-' + $Edition)
  Beat ('  captured assistant-page-' + $Edition + '.png with the layer [' + ((@(Layer-Windows))[0]) + '] behind the window')
  Beat '  the app own lines about AI, the engine, the model and the badge:'
  foreach ($pat in @('ai engine', 'llama', 'gguf', 'model', 'fallback', 'not linked', 'badge', 'assistant')) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') } | Select-Object -Last 4) }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in $hit) { Beat ('      ' + $l) }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'enginecontrol') {
  Beat 'EC0: control experiment - the untouched upstream llama.cpp build, run on this same machine with the model from our install'
  $binPath = Join-Path $appDir 'ai\engine\bin'
  $ctlUrl = 'https://github.com/ggml-org/llama.cpp/releases/download/b13132/llama-b13132-bin-win-cpu-x64.zip'
  $ctlSha = 'a6e7c6fc3473e09dd2af53cb6a1ee5db97278afa27e8e423d88098e698819938'
  $ctlZip = Join-Path $env:RUNNER_TEMP 'llama-ctl.zip'
  $ctlDir = Join-Path $env:RUNNER_TEMP 'llama-ctl'
  try {
    Invoke-WebRequest -Uri $ctlUrl -OutFile $ctlZip -UseBasicParsing -TimeoutSec 300
    $h = (Get-FileHash $ctlZip -Algorithm SHA256).Hash.ToLower()
    Beat ('  downloaded the upstream build: ' + (Get-Item $ctlZip).Length + ' bytes, sha256 ' + $h)
    Beat ('  that digest matches the one I was given: ' + ($h -eq $ctlSha))
  } catch { Beat ('  the upstream build could not be downloaded: ' + $_.Exception.Message) }
  if (Test-Path $ctlZip) {
    try { Expand-Archive -Path $ctlZip -DestinationPath $ctlDir -Force } catch { Beat ('  unzip failed: ' + $_.Exception.Message) }
    $ctlExe = @(Get-ChildItem $ctlDir -Recurse -Filter 'llama-cli.exe' -ErrorAction SilentlyContinue) | Select-Object -First 1
    Beat ('  upstream llama-cli.exe: ' + $(if ($ctlExe) { $ctlExe.FullName + ' (' + $ctlExe.Length + ' bytes)' } else { 'not found in the archive' }))
    $ctlRoot = $ctlDir
    $ctlNames = @(Get-ChildItem $ctlRoot -Recurse -File | ForEach-Object { $_.Name })
    Beat ('  the upstream archive ships ' + $ctlNames.Count + ' files in total')
    $ctlTop = @(Get-ChildItem $ctlRoot -Recurse -File | Where-Object { $_.DirectoryName -eq $ctlRoot } | ForEach-Object { $_.Name })
    Beat ('  in its top folder (' + $ctlTop.Count + '): ' + ($ctlTop -join ', '))
    $ourNames = @()
    if (Test-Path $binPath) { $ourNames = @(Get-ChildItem $binPath -File | ForEach-Object { $_.Name }) }
    Beat ('  our ai\engine\bin (' + $ourNames.Count + '): ' + ($ourNames -join ', '))
    $onlyUp = @($ctlNames | Where-Object { $ourNames -notcontains $_ } | Sort-Object -Unique)
    $onlyOurs = @($ourNames | Where-Object { $ctlNames -notcontains $_ } | Sort-Object -Unique)
    Beat ('  shipped upstream, absent from our bin (' + $onlyUp.Count + '): ' + ($onlyUp -join ', '))
    Beat ('  in our bin, not in the upstream archive (' + $onlyOurs.Count + '): ' + ($onlyOurs -join ', '))
    foreach ($need in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'concrt140.dll', 'vcomp140.dll', 'libomp.dll')) {
      $inUp = $ctlNames -contains $need
      $inOurs = $ourNames -contains $need
      $inRuntime = Test-Path (Join-Path $appDir ('runtime\bin\' + $need))
      $inSys = Test-Path (Join-Path $env:SystemRoot ('System32\' + $need))
      Beat ('    ' + $need + ': upstream ' + $inUp + ', our engine bin ' + $inOurs + ', our runtime\bin ' + $inRuntime + ', System32 ' + $inSys)
    }
    $model = $null
    $aiDir = Join-Path $appDir 'ai\engine'
    if (Test-Path $aiDir) { $model = @(Get-ChildItem $aiDir -Recurse -Filter '*.gguf' -ErrorAction SilentlyContinue) | Sort-Object Length -Descending | Select-Object -First 1 }
    if (-not $model) { Beat '  no .gguf model in the install, so the control run cannot be made'; }
    else {
      Beat ('  model for both runs: ' + $model.FullName + ' (' + $model.Length + ' bytes)')
      function Run-Engine([string]$exe, [string]$wd, [string]$tag) {
        $o = Join-Path $env:RUNNER_TEMP ($tag + '-out.txt')
        $e = Join-Path $env:RUNNER_TEMP ($tag + '-err.txt')
        $swx = [Diagnostics.Stopwatch]::StartNew()
        $p = Start-Process -FilePath $exe -ArgumentList @('-m', ('"' + $model.FullName + '"'), '-p', '"What is this desktop for?"', '-n', '24', '--no-warmup') -WorkingDirectory $wd -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -ErrorAction SilentlyContinue
        $fin = $p.WaitForExit(180000)
        $swx.Stop()
        $code = 'still running'
        if ($fin) { $code = $p.ExitCode }
        Beat ('    ' + $tag + ': exited ' + $fin + ' after ' + [int]$swx.Elapsed.TotalMilliseconds + ' ms, exit code ' + $code)
        if (-not $fin) { & taskkill /f /pid $p.Id 2>&1 | Out-Null }
        $so = @(); if (Test-Path $o) { $so = @(Get-Content $o -ErrorAction SilentlyContinue) }
        $se = @(); if (Test-Path $e) { $se = @(Get-Content $e -ErrorAction SilentlyContinue) }
        Beat ('    ' + $tag + ': ' + $so.Count + ' line(s) of output, ' + $se.Count + ' line(s) of error')
        foreach ($l in ($so | Select-Object -Last 12)) { Beat ('      out| ' + $l) }
        foreach ($l in ($se | Select-Object -Last 12)) { Beat ('      err| ' + $l) }
      }
      if ($ctlExe) { Run-Engine $ctlExe.FullName $ctlRoot 'upstream' }
      $ourExe = Join-Path $binPath 'llama-cli.exe'
      if (Test-Path $ourExe) { Run-Engine $ourExe $binPath 'ourbin' }
      Beat '  the upstream build and ours, run the same way with the same model, above - one line each'
    }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'enginemix') {
  Beat 'EM0: the same package files, with the two files the upstream build ships and ours does not, run side by side'
  $binPath = Join-Path $appDir 'ai\engine\bin'
  $mixUrl = 'https://github.com/ggml-org/llama.cpp/releases/download/b13132/llama-b13132-bin-win-cpu-x64.zip'
  $mixZip = Join-Path $env:RUNNER_TEMP 'llama-mix.zip'
  $mixDir = Join-Path $env:RUNNER_TEMP 'llama-mix'
  try {
    Invoke-WebRequest -Uri $mixUrl -OutFile $mixZip -UseBasicParsing -TimeoutSec 300
    Expand-Archive -Path $mixZip -DestinationPath $mixDir -Force
    Beat ('  upstream build unpacked at ' + $mixDir)
  } catch { Beat ('  the upstream build could not be fetched: ' + $_.Exception.Message) }
  $model = $null
  $aiDir = Join-Path $appDir 'ai\engine'
  if (Test-Path $aiDir) { $model = @(Get-ChildItem $aiDir -Recurse -Filter '*.gguf' -ErrorAction SilentlyContinue) | Sort-Object Length -Descending | Select-Object -First 1 }
  if (-not $model) { Beat '  no model in the install, stopping'; Beat 'done'; return }
  $work = Join-Path $env:RUNNER_TEMP 'mixbin'
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  New-Item -ItemType Directory -Path $work | Out-Null
  Copy-Item (Join-Path $binPath '*') $work -Force
  foreach ($need in @('llama-server-impl.dll', 'mtmd.dll')) {
    $src = Join-Path $mixDir $need
    if (Test-Path $src) { Copy-Item $src $work -Force; Beat ('  added ' + $need + ' (' + (Get-Item $src).Length + ' bytes) to a copy of our bin') }
    else { Beat ('  ' + $need + ' is not in the upstream archive') }
  }
  $ours = @(Get-ChildItem $work -File | ForEach-Object { $_.Name })
  Beat ('  the copy now holds ' + $ours.Count + ' files: ' + ($ours -join ', '))
  function Mix-Run([string]$exe, [string]$wd, [string]$tag) {
    $o = Join-Path $env:RUNNER_TEMP ($tag + '-out.txt'); $e = Join-Path $env:RUNNER_TEMP ($tag + '-err.txt')
    $swm = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $exe -ArgumentList @('-m', ('"' + $model.FullName + '"'), '-p', '"Say in one short sentence what this desktop is."', '-n', '24', '-t', '4', '--no-warmup') -WorkingDirectory $wd -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -ErrorAction SilentlyContinue
    $fin = $p.WaitForExit(180000); $swm.Stop()
    $code = 'still running'; if ($fin) { $code = $p.ExitCode }
    Beat ('    ' + $tag + ': exited ' + $fin + ' after ' + [int]$swm.Elapsed.TotalMilliseconds + ' ms, exit code ' + $code)
    if (-not $fin) { & taskkill /f /pid $p.Id 2>&1 | Out-Null }
    $so = @(); if (Test-Path $o) { $so = @(Get-Content $o -ErrorAction SilentlyContinue) }
    $se = @(); if (Test-Path $e) { $se = @(Get-Content $e -ErrorAction SilentlyContinue) }
    foreach ($l in $so) { Beat ('      out| ' + $l) }
    foreach ($l in ($se | Select-Object -Last 15)) { Beat ('      err| ' + $l) }
  }
  Beat '  A: our llama-cli.exe, our files only, in a clean folder'
  Mix-Run (Join-Path $binPath 'llama-cli.exe') $binPath 'A-ours-only'
  Beat '  B: our llama-cli.exe, our files plus the two upstream files, same folder copy'
  Mix-Run (Join-Path $work 'llama-cli.exe') $work 'B-ours-plus-two'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'firstrun2') {
  Beat 'FR2: the start-with-Windows first-run path in the order that tests the fix - on a clean machine the Run entry is removed BEFORE the app has ever run, so the first launch must not record a choice it did not get; then the switch is read from the Settings page opened by name; then the entry is put back and the settings file reset, to show the positive case on the same machine'
  $cmd0 = Join-Path $appDir 'Ryxo.cmd'
  Beat ('  app folder: ' + $appDir + ' launcher present: ' + (Test-Path $cmd0))
  if (-not (Test-Path $cmd0)) { Beat '  the step before this one did not install the package; stopping'; Beat 'done'; return }
  $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $setFile = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
  function RunVal { $v = ''; if (Test-Path $runKey) { if ((Get-Item $runKey).Property -contains 'Ryxo') { $v = (Get-ItemProperty $runKey).'Ryxo' } }; return $v }
  function Show-Settings([string]$tag) {
    $cfgRoot = Join-Path $env:APPDATA 'Ryxo'
    if (Test-Path $cfgRoot) {
      foreach ($sf in @(Get-ChildItem $cfgRoot -Filter 'settings*.json' -File -ErrorAction SilentlyContinue)) {
        Beat ('  ' + $tag + ': ' + $sf.Name + ' ' + $sf.Length + ' bytes, every line')
        foreach ($l in (Get-Content $sf.FullName)) { Beat ('    ' + $tag + ' settings: ' + $l.Trim()) }
      }
    }
    Beat ('  ' + $tag + ': the HKCU Run entry Ryxo reads [' + (RunVal) + ']')
    $n = 0; if (RunVal) { $n++ }
    Beat ('  ' + $tag + ': autostart entries in total: ' + $n)
  }
  function Launch([string]$args2, [string]$tag, [int]$wait) {
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 6
    if ($args2) { Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd0 + '" ' + $args2)) -WorkingDirectory $appDir -PassThru | Out-Null }
    else { Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd0 + '"')) -WorkingDirectory $appDir -PassThru | Out-Null }
    $aw = ''; $t = 0
    while ($t -lt 90 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    Beat ('  ' + $tag + ': the window was up after ' + $t + ' s: ' + [bool]$aw)
    Start-Sleep -Seconds $wait
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 700
    $null = Shot ('fr2-' + $tag)
    return [bool]$aw
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  Beat '  --- 1: the machine as the installer left it, before the app has ever run ---'
  Show-Settings 'BEFORE'
  if (Test-Path $appLog) { Beat ('  the app log exists before the first launch: True (' + (Get-Item $appLog).Length + ' bytes)') } else { Beat '  the app log exists before the first launch: False' }
  $installerLine = RunVal
  Beat '  --- 2: remove only the Run value, then launch for the first time, which is the case the fix is about ---'
  if ($installerLine) { Remove-ItemProperty -Path $runKey -Name 'Ryxo' -ErrorAction SilentlyContinue }
  Beat ('  the Run entry after the removal reads [' + (RunVal) + ']; the installer had written [' + $installerLine + ']')
  $null = Launch '' 'first-launch-no-entry' 20
  Show-Settings 'AFTER-FIRST-LAUNCH'
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|first.?run|start with|run key' } | Select-Object -Last 10)) { Beat ('    app log: ' + $l) } }
  Beat '  --- 3: open the Settings page by name and read the start-with-Windows switch ---'
  $null = Launch '--nav=settings' 'settings-by-name' 16
  $any = 0
  foreach ($e in @(Get-MainElements)) {
    if ($e.Name -and $e.Name -match '(?i)start ryxo|sign in|autostart|start with windows') { $any++; Beat ('    on the page: [' + ($e.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $e.Name) + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  }
  if ($any -eq 0) { Beat '    the settings page shows nothing about start with Windows' }
  $st = @(Get-MainElements) | Where-Object { $_.Type -match 'CheckBox|Toggle' } | ForEach-Object { '[' + $_.Name + '] @' + $_.X + ',' + $_.Y }
  Beat ('    every checkbox or toggle on the page: ' + ($st -join ' | '))
  Beat '  --- 4: put the entry back exactly as the installer wrote it, reset the settings file, and launch again - the positive case ---'
  if ($installerLine) {
    New-ItemProperty -Path $runKey -Name 'Ryxo' -Value $installerLine -PropertyType String -Force | Out-Null
    Beat ('  wrote the Run entry back as [' + (RunVal) + ']')
  } else { Beat '  there was no installer line to write back' }
  if (Test-Path $setFile) { Remove-Item $setFile -Force; Beat ('  deleted ' + $setFile + ' so the app is in its first-run state again') }
  $null = Launch '' 'first-launch-with-entry' 20
  Show-Settings 'AFTER-POSITIVE'
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|first.?run|start with|run key' } | Select-Object -Last 10)) { Beat ('    app log: ' + $l) } }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-firstrun2.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-firstrun2.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'firstrun') {
  Beat 'FR0: the start-with-Windows first-run path on a clean machine - read the entry and the recorded choice before the app has ever run, launch it once, read both again, then remove only the Run value and launch once more'
  $cmd0 = Join-Path $appDir 'Ryxo.cmd'
  Beat ('  app folder: ' + $appDir + ' launcher present: ' + (Test-Path $cmd0))
  if (-not (Test-Path $cmd0)) { Beat '  the step before this one did not install the package; stopping'; Beat 'done'; return }
  $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  function RunVal { $v = ''; if (Test-Path $runKey) { if ((Get-Item $runKey).Property -contains 'Ryxo') { $v = (Get-ItemProperty $runKey).'Ryxo' } }; return $v }
  function Read-State([string]$tag) {
    $v = RunVal
    Beat ('  ' + $tag + ': the HKCU Run entry Ryxo reads [' + $v + ']')
    $found = 0
    if ($v) { $found++ }
    foreach ($k in @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce')) {
      if (Test-Path $k) { foreach ($n in (Get-Item $k).Property) { if ($n -match 'ryxo') { $found++; Beat ('  ' + $tag + ' ENTRY ' + $k + ' :: ' + $n + ' = ' + (Get-ItemProperty $k).$n) } } }
    }
    foreach ($d in @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'))) {
      if (Test-Path $d) { foreach ($f in @(Get-ChildItem $d -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'ryxo' })) { $found++; Beat ('  ' + $tag + ' STARTUPFILE ' + $f.FullName) } }
    }
    Beat ('  ' + $tag + ': RYXO autostart entries in total: ' + $found)
    $cfgRoot = Join-Path $env:APPDATA 'Ryxo'
    if (Test-Path $cfgRoot) {
      foreach ($sf in @(Get-ChildItem $cfgRoot -Filter 'settings*.json' -File -ErrorAction SilentlyContinue)) {
        Beat ('  ' + $tag + ': settings file ' + $sf.FullName + ' ' + $sf.Length + ' bytes, every line as it stands')
        foreach ($l in (Get-Content $sf.FullName)) { Beat ('    ' + $tag + ' settings: ' + $l.Trim()) }
      }
    }
    $cfgDir = Join-Path $env:APPDATA 'Ryxo'
    if (Test-Path $cfgDir) { foreach ($f in @(Get-ChildItem $cfgDir -File -ErrorAction SilentlyContinue)) { Beat ('  ' + $tag + ': file in the config folder ' + $f.Name + ' ' + $f.Length + ' bytes') } }
    return $found
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  Beat '  --- before the app has ever run on this machine ---'
  Read-State 'BEFORE' | Out-Null
  if (Test-Path $appLog) { Beat ('  the app log exists before the first launch: True (' + (Get-Item $appLog).Length + ' bytes)') } else { Beat '  the app log exists before the first launch: False' }
  Beat '  --- first launch, no arguments, the way a person opens it ---'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd0 + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 90 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  the window was up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds 15
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
  $null = Shot 'fr-first-launch'
  $w = App-Window
  if ($w) { Beat ('  window: ' + $w) }
  $els = @(Get-MainElements)
  foreach ($e in $els) { if ($e.Name -and $e.Name -match '(?i)sign in|start with windows|autostart|first') { Beat ('    page says: [' + ($e.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $e.Name) + '] at ' + $e.X + ',' + $e.Y) } }
  Beat '  --- after the first launch ---'
  Read-State 'AFTER' | Out-Null
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|first.?run|run key|start with' } | Select-Object -Last 12)) { Beat ('    app log: ' + $l) } }
  Beat '  --- now remove only the Run value, leave everything else, and launch once more ---'
  $before = RunVal
  if ($before) {
    Remove-ItemProperty -Path $runKey -Name 'Ryxo' -ErrorAction SilentlyContinue
    Beat ('  removed the HKCU Run value Ryxo (it read [' + $before + ']); it reads [' + (RunVal) + '] now')
  } else { Beat '  there was no Run value to remove' }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 6
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd0 + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw2 = ''; $t2 = 0
  while ($t2 -lt 90 -and -not $aw2) { Start-Sleep -Seconds 1; $t2++; $aw2 = App-Window }
  Beat ('  second window up after ' + $t2 + ' s: ' + [bool]$aw2)
  Start-Sleep -Seconds 15
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
  $null = Shot 'fr-second-launch'
  Read-State 'AFTER-REMOVAL' | Out-Null
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|first.?run|run key|start with' } | Select-Object -Last 12)) { Beat ('    app log: ' + $l) } }
  $v2 = RunVal
  Beat ('  the Run entry at the end reads [' + $v2 + ']')
  Beat '  --- what the Settings page says about start-with-Windows now that the entry is gone ---'
  $sb = @(Get-MainElements) | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^settings$' } | Select-Object -First 1
  if ($sb) {
    Beat ('  pressing [Settings] at ' + $sb.X + ',' + $sb.Y)
    [DS]::Click(($sb.X + [int]($sb.W / 2)), ($sb.Y + [int]($sb.H / 2)))
    Start-Sleep -Seconds 5
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 600
    $null = Shot 'fr-settings-after-removal'
    $any = 0
    foreach ($e in @(Get-MainElements)) {
      if ($e.Name -and $e.Name -match '(?i)start ryxo|sign in|autostart|start with windows') { $any++; Beat ('    on the page: [' + ($e.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $e.Name) + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
    }
    if ($any -eq 0) { Beat '    the settings page shows nothing about start with Windows' }
    $st = @(Get-MainElements) | Where-Object { $_.Type -match 'CheckBox|Toggle' } | ForEach-Object { $_.Name + ' @' + $_.X + ',' + $_.Y }
    Beat ('    every checkbox or toggle on the page: ' + ($st -join ' | '))
  } else { Beat '    no Settings button in the tree, so the page was not opened' }
  if ($v2) {
    Beat '  running that exact command line, to see what Windows would start at sign-in'
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 6
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('start "" ' + $v2)) -WorkingDirectory $appDir -PassThru | Out-Null
    Start-Sleep -Seconds 25
    $pids = @(App-Pids)
    Beat ('  processes after it: ' + $pids.Count + ' [' + ($pids -join ', ') + ']')
    $w3 = App-Window
    Beat ('  a main window is up: ' + [bool]$w3)
    $null = Shot 'fr-run-entry-launch'
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-firstrun.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-firstrun.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'aigeom') {
  Beat 'AG0: geometry - where the assistant prompt field actually is, against the app window and against the screen'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  $model = Join-Path $appDir 'ai\engine\qwen2.5-0.5b-instruct-q5_k_m.gguf'
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  Beat ('  the model file: present ' + (Test-Path $model) + $(if (Test-Path $model) { ' ' + (Get-Item $model).Length + ' bytes' } else { '' }))
  $scr = [System.Windows.Forms.Screen]::PrimaryScreen
  Beat ('  screen bounds: ' + $scr.Bounds.Width + 'x' + $scr.Bounds.Height + '; working area with the taskbar excluded: ' + $scr.WorkingArea.Width + 'x' + $scr.WorkingArea.Height + ' at ' + $scr.WorkingArea.X + ',' + $scr.WorkingArea.Y)
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 4
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds 12
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
  function WinEl {
    $out = $null
    $re = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $re.FindAll([System.Windows.Automation.TreeScope]::Children, $c)) {
        try { if ((-not $out) -and $w.Current.Name -match 'Ryxo') { $out = $w } } catch { }
      }
    }
    return $out
  }
  function PromptEl { return (@(Get-MainElements) | Where-Object { $_.Name -and $_.Name.Trim() -match '(?i)^type a question' } | Select-Object -First 1) }
  function Report-Geom([string]$label) {
    $w = WinEl; $p = PromptEl
    if (-not $w) { Beat ('  ' + $label + ': no app window element in the tree'); return }
    $wr = $w.Current.BoundingRectangle
    Beat ('  ' + $label + ': app window rect x=' + [int]$wr.X + ' y=' + [int]$wr.Y + ' w=' + [int]$wr.Width + ' h=' + [int]$wr.Height + '; its bottom edge is y=' + [int]($wr.Y + $wr.Height))
    if (-not $p) { Beat ('  ' + $label + ': no "Type a question" element in the tree at all'); return }
    Beat ('  ' + $label + ': prompt element rect x=' + $p.X + ' y=' + $p.Y + ' w=' + $p.W + ' h=' + $p.H + '; its bottom edge is y=' + ($p.Y + $p.H))
    $inX = ($p.X -ge [int]$wr.X -and ($p.X + $p.W) -le [int]($wr.X + $wr.Width))
    $inY = ($p.Y -ge [int]$wr.Y -and ($p.Y + $p.H) -le [int]($wr.Y + $wr.Height))
    Beat ('  ' + $label + ': inside the window left-to-right: ' + $inX + '; inside it top-to-bottom: ' + $inY)
    if ($p.Y -ge [int]($wr.Y + $wr.Height)) { Beat ('  ' + $label + ': the field sits ' + [int]($p.Y - ($wr.Y + $wr.Height)) + ' px BELOW the window bottom edge, so it is outside the window') }
    elseif ($p.Y -lt [int]$wr.Y) { Beat ('  ' + $label + ': the field sits above the window top edge, outside the window') }
    else { Beat ('  ' + $label + ': the field is inside the window') }
  }
  Report-Geom 'step 1'
  Beat '  step 2: does anything on the assistant page scroll'
  $found = 0
  $re = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $re.FindAll([System.Windows.Automation.TreeScope]::Children, $c)) {
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $ct2 = ''; try { $ct2 = $el.Current.ControlType.ProgrammaticName } catch { }
        $sp = $null
        try { $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) } catch { }
        if ($sp) {
          $found++
          $r = $el.Current.BoundingRectangle
          Beat ('    scrollable: ' + ($ct2 -replace 'ControlType\.', '') + ' rect x=' + [int]$r.X + ' y=' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height + '; vertical position ' + $sp.Current.VerticalScrollPercent + ' percent; can scroll vertically ' + $sp.Current.VerticallyScrollable)
        }
        if ($ct2 -match 'ScrollBar') { $r2 = $el.Current.BoundingRectangle; Beat ('    scrollbar element: rect x=' + [int]$r2.X + ' y=' + [int]$r2.Y + ' ' + [int]$r2.Width + 'x' + [int]$r2.Height) }
      }
    }
  }
  if ($found -eq 0) { Beat '    no element on the assistant page supports the scroll pattern, and no scrollbar element was found' }
  $null = Shot 'ag-1-initial'
  Beat '  step 2b: Page Down twice over the page, then read the field again'
  $p0 = PromptEl
  if ($p0) { [DS]::Click(($p0.X + 40), [Math]::Max(60, [Math]::Min($p0.Y - 60, 700))); Start-Sleep -Milliseconds 600 }
  [System.Windows.Forms.SendKeys]::SendWait('{PGDN}'); Start-Sleep -Milliseconds 1200
  [System.Windows.Forms.SendKeys]::SendWait('{PGDN}'); Start-Sleep -Milliseconds 1200
  Report-Geom 'after PageDown'
  $null = Shot 'ag-2-pagedown'
  Beat '  step 3: maximise the window properly, then read the field again'
  $w = WinEl
  if ($w) {
    $wp = $null
    try { $wp = $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern) } catch { }
    if ($wp) { try { $wp.SetWindowVisualState([System.Windows.Automation.WindowVisualState]::Maximized); Beat '    maximise sent through the window pattern' } catch { Beat ('    the window pattern refused the maximise: ' + $_.Exception.Message) } }
    else { $hh = [long]($aw.Split('|')[0]); if ($hh -ne 0) { $null = [DS]::ShowWin($hh, 3); Beat '    maximise sent through ShowWindow' } }
    Start-Sleep -Seconds 3
    Report-Geom 'after maximise'
    $null = Shot 'ag-3-maximised'
  }
  $w = WinEl; $p = PromptEl; $visible = $false
  if ($w -and $p) { $wr = $w.Current.BoundingRectangle; if (($p.Y -ge [int]$wr.Y) -and (($p.Y + $p.H) -le [int]($wr.Y + $wr.Height))) { $visible = $true } }
  Beat ('  step 4: can the field be clicked where it is: ' + $visible)
  if ($visible) {
    Beat ('  typing into the field at ' + ($p.X + 300) + ',' + ($p.Y + 8))
    [DS]::Click(($p.X + [int]($p.W / 2)), ($p.Y + [int]($p.H / 2))); Start-Sleep -Milliseconds 900
    $q = 'What is this desktop for?'
    foreach ($ch in $q.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait([string]$ch); Start-Sleep -Milliseconds 45 }
    Start-Sleep -Milliseconds 900
    $null = Shot 'ag-4-typed'
    $typed = @(Get-MainElements) | Where-Object { $_.Name -and $_.Name -match 'desktop for' } | Select-Object -First 1
    Beat ('  the typed text is in the app tree: ' + [bool]$typed)
    $send = @(Get-MainElements) | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$' } | Select-Object -First 1
    if ($send) { Beat ('  pressing [Send] at ' + $send.X + ',' + $send.Y); [DS]::Click(($send.X + [int]($send.W / 2)), ($send.Y + [int]($send.H / 2))) }
    Beat '  waiting 75 s for an answer'
    Start-Sleep -Seconds 75
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
    $null = Shot 'ag-5-answer'
    Beat '  the page text after asking:'
    foreach ($e in @(Get-MainElements)) { if ($e.Name -and $e.Name.Trim().Length -gt 2) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name)) } }
  } else {
    Beat '  stopping here: the field is not inside the window, so no click, no typing and no send were attempted'
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-aigeom.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-aigeom.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'aifield') {
  Beat 'AF0: the prompt field and the Send button against the window rectangle at 752, 700 and 600 px of window height, then maximised, then below the minimum'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  Add-Type -Namespace RyxoField -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
'@
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds 12
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800

  function Field-Pair {
    $els = @(Get-MainElements)
    # the prompt field is the one that says so; failing that, the lowest editable box in the content area
    $f = $els | Where-Object { $_.Name -and $_.Name.Trim() -match '(?i)^type a question' } | Select-Object -First 1
    if (-not $f) { $f = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' } | Sort-Object Y -Descending | Select-Object -First 1 }
    $s = $els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$' } | Select-Object -First 1
    return @{ Field = $f; Send = $s }
  }
  function Win-Box {
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $null }
    $r = New-Object 'RyxoField.Win+RECT'
    $null = [RyxoField.Win]::GetWindowRect([IntPtr]$h, [ref]$r)
    return @{ X = $r.Left; Y = $r.Top; W = ($r.Right - $r.Left); H = ($r.Bottom - $r.Top) }
  }
  function Scroll-Facts {
    $canV = $false; $pc = -1
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return @{ Can = $false; Percent = -1 } }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $sp = $null
        try { $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) } catch { }
        if ($sp) {
          try { if ($sp.Current.VerticallyScrollable) { $canV = $true; $pc = [int]$sp.Current.VerticalScrollPercent } } catch { }
        }
      }
    } catch { }
    return @{ Can = $canV; Percent = $pc }
  }
  function Read-State([string]$label) {
    $b = Win-Box
    if (-not $b) { Beat ('  ' + $label + ': no main window'); return }
    Beat ('  ' + $label + ': WINDOW x=' + $b.X + ' y=' + $b.Y + ' w=' + $b.W + ' h=' + $b.H + '; bottom edge y=' + ($b.Y + $b.H) + '; right edge x=' + ($b.X + $b.W))
    $p = Field-Pair
    $f = $p.Field; $s = $p.Send
    if (-not $f) { Beat ('  ' + $label + ': no prompt field in the accessibility tree at all') }
    else {
      $fb = $f.Y + $f.H; $over = $fb - ($b.Y + $b.H)
      $inside = (($f.X -ge $b.X) -and (($f.X + $f.W) -le ($b.X + $b.W)) -and ($f.Y -ge $b.Y) -and ($fb -le ($b.Y + $b.H)))
      Beat ('  ' + $label + ': FIELD x=' + $f.X + ' y=' + $f.Y + ' w=' + $f.W + ' h=' + $f.H + '; bottom edge y=' + $fb + '; ' + $over + ' px past the window bottom; FULLY INSIDE: ' + $inside)
    }
    if (-not $s) { Beat ('  ' + $label + ': no Send button in the accessibility tree') }
    else {
      $sb = $s.Y + $s.H; $sover = $sb - ($b.Y + $b.H)
      $sinside = (($s.X -ge $b.X) -and (($s.X + $s.W) -le ($b.X + $b.W)) -and ($s.Y -ge $b.Y) -and ($sb -le ($b.Y + $b.H)))
      Beat ('  ' + $label + ': SEND  x=' + $s.X + ' y=' + $s.Y + ' w=' + $s.W + ' h=' + $s.H + '; bottom edge y=' + $sb + '; ' + $sover + ' px past the window bottom; FULLY INSIDE: ' + $sinside)
    }
    $sc = Scroll-Facts
    Beat ('  ' + $label + ': the page can scroll vertically: ' + $sc.Can + '; vertical position ' + $sc.Percent + ' percent')
  }
  function Size-Window([int]$w, [int]$hh) {
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $false }
    $null = [RyxoField.Win]::SetWindowPos([IntPtr]$h, [IntPtr]::Zero, 0, 0, $w, $hh, 0x0004 -bor 0x0010)
    Start-Sleep -Seconds 3
    return $true
  }

  foreach ($hh in @(752, 700, 600)) {
    if (Size-Window 1280 $hh) {
      Read-State ('window 1280x' + $hh)
      $null = Shot ('af-' + $hh)
      if ($hh -eq 752) {
        $p = Field-Pair
        if ($p.Field) {
          [DS]::Click(($p.Field.X + 60), ($p.Field.Y + [int]($p.Field.H / 2)))
          Start-Sleep -Milliseconds 700
          foreach ($ch in 'layout check'.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait([string]$ch); Start-Sleep -Milliseconds 40 }
          Start-Sleep -Milliseconds 600
          $typed = @(Get-MainElements) | Where-Object { $_.Name -and $_.Name -match 'layout check' } | Select-Object -First 1
          Beat ('  window 1280x752: the typed text reached the field: ' + [bool]$typed)
          $null = Shot 'af-752-typed'
          [System.Windows.Forms.SendKeys]::SendWait('{BS}{BS}{BS}{BS}{BS}{BS}{BS}{BS}{BS}{BS}{BS}{BS}')
          Start-Sleep -Milliseconds 400
        }
      }
    }
  }

  Beat '  below the page minimum: 1280x520, where the page must scroll instead of pushing the row out'
  if (Size-Window 1280 520) {
    Read-State 'window 1280x520'
    $null = Shot 'af-520'
    [System.Windows.Forms.SendKeys]::SendWait('{PGDN}'); Start-Sleep -Milliseconds 1500
    Read-State 'window 1280x520 after one Page Down'
    $null = Shot 'af-520-pagedown'
    [System.Windows.Forms.SendKeys]::SendWait('{PGUP}'); Start-Sleep -Milliseconds 1200
  }

  Beat '  maximised on a 1280x800 screen'
  $h = Get-MainWindowHwnd
  if ($h -ne 0) {
    $null = [DS]::ShowWin([long]$h, 3)
    Start-Sleep -Seconds 4
    Read-State 'maximised'
    $null = Shot 'af-max'
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-aifield.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-aifield.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'pagesweep') {
  Beat 'PS0: every page in its own start, at a 1280x752 window on a 1280x800 screen, bottom-most control against the window bottom'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  Add-Type -Namespace RyxoField -Name Win2 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
'@
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  $pageIds = @('dashboard','themes','themestudio','skins','chrome','files','studio','iconstudio','desktop','widgetstudio','integration','assistant','monitors','gaming','automation','clipboard','startx','launcher','profiles','plugins','recovery','modforge','components','system','settings','about')
  $rows = @()
  foreach ($pageId in $pageIds) {
    Beat ('== page ' + $pageId)
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 2
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=' + $pageId + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 60 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    if (-not $aw) { Beat ('  ' + $pageId + ': no window came up'); $rows = $rows + [pscustomobject]@{ Page = $pageId; Bottom = -1; WinBottom = -1; Over = -1; Scroll = $false; Note = 'no window' }; continue }
    Start-Sleep -Seconds 8
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 600
    $h = Get-MainWindowHwnd
    if ($h -ne 0) { $null = [RyxoField.Win2]::SetWindowPos([IntPtr]$h, [IntPtr]::Zero, 0, 0, 1280, 752, 0x0004 -bor 0x0010); Start-Sleep -Seconds 3 }
    $r = New-Object 'RyxoField.Win2+RECT'
    $null = [RyxoField.Win2]::GetWindowRect([IntPtr]$h, [ref]$r)
    $wx = $r.Left; $wy = $r.Top; $ww = $r.Right - $r.Left; $wh = $r.Bottom - $r.Top
    $els = @(Get-MainElements)
    $bottom = -1; $who = ''
    foreach ($e in $els) {
      if ($e.W -le 10 -or $e.H -le 5) { continue }
      if ($e.X -lt ($wx + 260)) { continue }
      $b2 = $e.Y + $e.H
      if ($b2 -gt $bottom) { $bottom = $b2; $who = (($e.Type -replace 'ControlType\.', '') + ' [' + (Clean-Name $e.Name) + '] at y=' + $e.Y) }
    }
    # The page's own pane is the largest scrollable on the window; the rail has a scroll pane of its own, so a
    # "does anything scroll" test answers yes on every page and says nothing about the page. Take the largest.
    $canV = $false; $pane = 'none'
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      $best = $null; $bestArea = 0
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $sp = $null
        try { $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) } catch { }
        if (-not $sp) { continue }
        $rr = $el.Current.BoundingRectangle
        $area = [int]$rr.Width * [int]$rr.Height
        if ($area -gt $bestArea) { $bestArea = $area; $best = $sp; $pane = ('rect ' + [int]$rr.Width + 'x' + [int]$rr.Height + ' at ' + [int]$rr.X + ',' + [int]$rr.Y) }
      }
      if ($best) { try { $canV = $best.Current.VerticallyScrollable } catch { } }
    } catch { }
    $over = $bottom - ($wy + $wh)
    Beat ('  ' + $pageId + ': window 1280x' + $wh + ' bottom y=' + ($wy + $wh) + '; bottom-most content control ' + $who + ' bottom y=' + $bottom + '; ' + $over + ' px past the window bottom; the page pane ' + $pane + ' scrolls vertically: ' + $canV)
    $null = Shot ('ps-' + $pageId)
    $rows = $rows + [pscustomobject]@{ Page = $pageId; Bottom = $bottom; WinBottom = ($wy + $wh); Over = $over; Scroll = $canV; Note = $who }
  }
  Beat 'PS1: the list'
  Beat ('  ' + 'page'.PadRight(14) + 'bottom-most y   window bottom   px past bottom   page scrolls')
  foreach ($row in $rows) {
    $verdict = 'inside'
    if ($row.Over -gt 0) { $verdict = 'OUTSIDE' }
    Beat ('  ' + ([string]$row.Page).PadRight(14) + ([string]$row.Bottom).PadRight(16) + ([string]$row.WinBottom).PadRight(16) + ([string]$row.Over).PadRight(18) + [string]$row.Scroll + '  -> ' + $verdict)
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-pagesweep.log') -Force }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'aifield2') {
  Beat 'AF2: the prompt field and Send against the window rectangle with the page scrolled to the top and to the bottom, at 1280x752, at the smallest window the app allows, and maximised'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  Add-Type -Namespace RyxoField2 -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
'@
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds 12
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800

  function Win-Box2 {
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $null }
    $r = New-Object 'RyxoField2.Win+RECT'
    $null = [RyxoField2.Win]::GetWindowRect([IntPtr]$h, [ref]$r)
    return @{ X = $r.Left; Y = $r.Top; W = ($r.Right - $r.Left); H = ($r.Bottom - $r.Top) }
  }
  function Scrollables {
    $out = @()
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $out }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $sp = $null
        try { $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) } catch { }
        if (-not $sp) { continue }
        $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
        $r = $el.Current.BoundingRectangle
        $pct = -1; $canV = $false
        try { $pct = [int]$sp.Current.VerticalScrollPercent; $canV = $sp.Current.VerticallyScrollable } catch { }
        $out = $out + [pscustomobject]@{ El = $el; Sp = $sp; Type = ($ct -replace 'ControlType\.', ''); X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Pct = $pct; CanV = $canV }
      }
    } catch { }
    return $out
  }
  function Page-Scroll {
    $all = @(Scrollables)
    if ($all.Count -eq 0) { return $null }
    return ($all | Sort-Object { $_.W * $_.H } -Descending | Select-Object -First 1)
  }
  function Set-PageScroll([double]$pct) {
    $p = Page-Scroll
    if (-not $p) { Beat '    no page scroll element to move'; return $false }
    try { $p.Sp.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); Start-Sleep -Milliseconds 1200; return $true }
    catch { Beat ('    the page scroll refused ' + $pct + ': ' + $_.Exception.Message); return $false }
  }
  function Say-Geom([string]$label) {
    $b = Win-Box2
    if (-not $b) { Beat ('  ' + $label + ': no main window'); return }
    Beat ('  ' + $label + ': WINDOW x=' + $b.X + ' y=' + $b.Y + ' w=' + $b.W + ' h=' + $b.H + '; bottom edge y=' + ($b.Y + $b.H))
    $els = @(Get-MainElements)
    $f = $els | Where-Object { $_.Name -and $_.Name.Trim() -match '(?i)^type a question' } | Select-Object -First 1
    if (-not $f) { $f = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' } | Sort-Object Y -Descending | Select-Object -First 1 }
    $s = $els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$' } | Select-Object -First 1
    if ($f) {
      $fb = $f.Y + $f.H
      $inside = (($f.X -ge $b.X) -and (($f.X + $f.W) -le ($b.X + $b.W)) -and ($f.Y -ge $b.Y) -and ($fb -le ($b.Y + $b.H)))
      Beat ('  ' + $label + ': FIELD x=' + $f.X + ' y=' + $f.Y + ' w=' + $f.W + ' h=' + $f.H + '; bottom y=' + $fb + '; ' + ($fb - ($b.Y + $b.H)) + ' px past the window bottom; FULLY INSIDE: ' + $inside)
    } else { Beat ('  ' + $label + ': no prompt field in the tree') }
    if ($s) {
      $sb = $s.Y + $s.H
      $sinside = (($s.X -ge $b.X) -and (($s.X + $s.W) -le ($b.X + $b.W)) -and ($s.Y -ge $b.Y) -and ($sb -le ($b.Y + $b.H)))
      Beat ('  ' + $label + ': SEND  x=' + $s.X + ' y=' + $s.Y + ' w=' + $s.W + ' h=' + $s.H + '; bottom y=' + $sb + '; ' + ($sb - ($b.Y + $b.H)) + ' px past the window bottom; FULLY INSIDE: ' + $sinside)
    } else { Beat ('  ' + $label + ': no Send button in the tree') }
    foreach ($sc in @(Scrollables)) {
      Beat ('  ' + $label + ': scrollable ' + $sc.Type + ' rect ' + $sc.W + 'x' + $sc.H + ' at ' + $sc.X + ',' + $sc.Y + '; vertical position ' + $sc.Pct + ' percent; scrolls vertically: ' + $sc.CanV)
    }
  }
  function Size-Window2([int]$w, [int]$hh) {
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $false }
    $null = [RyxoField2.Win]::SetWindowPos([IntPtr]$h, [IntPtr]::Zero, 0, 0, $w, $hh, 0x0004 -bor 0x0010)
    Start-Sleep -Seconds 3
    return $true
  }

  $null = Size-Window2 1280 752
  $null = Set-PageScroll 0
  Say-Geom 'window 1280x752, page at the top'
  $null = Shot 'af2-752-top'
  $null = Set-PageScroll 100
  Say-Geom 'window 1280x752, page at the bottom'
  $null = Shot 'af2-752-bottom'

  $null = Size-Window2 1280 600
  Say-Geom 'asked for 1280x600 (the window may refuse to go that small)'
  $null = Shot 'af2-600'
  $null = Set-PageScroll 0
  Say-Geom 'window as small as it goes, page at the top'
  $null = Set-PageScroll 100
  Say-Geom 'window as small as it goes, page at the bottom'
  $null = Shot 'af2-small-bottom'

  $h = Get-MainWindowHwnd
  if ($h -ne 0) { $null = [DS]::ShowWin([long]$h, 3); Start-Sleep -Seconds 4 }
  $null = Set-PageScroll 0
  Say-Geom 'maximised, page at the top'
  $null = Shot 'af2-max-top'
  $null = Set-PageScroll 100
  Say-Geom 'maximised, page at the bottom'
  $null = Shot 'af2-max-bottom'

  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-aifield2.log') -Force }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'deepreach') {
  Beat 'DR0: can a person reach the bottom-most control on themestudio and desktop, and by which scroll container'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
  Add-Type -Namespace RyxoReach -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
'@
  $cmd = Join-Path $appDir 'Ryxo.cmd'

  function Crop-Bottom([string]$name) {
    $bmp = New-Object System.Drawing.Bitmap(1280, 300)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 452, 0, 0, (New-Object System.Drawing.Size 1280, 300))
    $p = Join-Path $OutDir ($name + '-bottom')
    $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Beat ('  captured the bottom strip y=452..752 of the screen: ' + $p)
  }
  function Scroll-List {
    $out = @()
    $h = Get-MainWindowHwnd
    if ($h -eq 0) { return $out }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $sp = $null
        try { $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) } catch { }
        if (-not $sp) { continue }
        $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
        $nm = ''; try { $nm = $el.Current.Name } catch { }
        $r = $el.Current.BoundingRectangle
        $canV = $false; $canH = $false; $pct = -1
        try { $canV = $sp.Current.VerticallyScrollable; $canH = $sp.Current.HorizontallyScrollable; $pct = [int]$sp.Current.VerticalScrollPercent } catch { }
        $out = $out + [pscustomobject]@{ El = $el; Sp = $sp; Type = ($ct -replace 'ControlType\.', ''); Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; CanV = $canV; CanH = $canH; Pct = $pct }
      }
    } catch { }
    return $out
  }
  function Bottom-Control {
    $h = Get-MainWindowHwnd
    $r = New-Object 'RyxoReach.Win+RECT'
    $null = [RyxoReach.Win]::GetWindowRect([IntPtr]$h, [ref]$r)
    $wx = $r.Left; $wy = $r.Top; $ww = $r.Right - $r.Left; $wh = $r.Bottom - $r.Top
    $els = @(Get-MainElements)
    $best = $null
    foreach ($e in $els) {
      if ($e.W -le 10 -or $e.H -le 5) { continue }
      if ($e.X -lt ($wx + 260)) { continue }
      if (-not $best) { $best = $e; continue }
      if (($e.Y + $e.H) -gt ($best.Y + $best.H)) { $best = $e }
    }
    return @{ Win = @{ X = $wx; Y = $wy; W = $ww; H = $wh }; El = $best }
  }
  function Inside-Window($e, $win) {
    if (-not $e) { return $false }
    return (($e.X -ge $win.X) -and (($e.X + $e.W) -le ($win.X + $win.W)) -and ($e.Y -ge $win.Y) -and (($e.Y + $e.H) -le ($win.Y + $win.H)))
  }

  foreach ($pageId in @('themestudio', 'desktop')) {
    Beat ('== page ' + $pageId)
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 2
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=' + $pageId + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 60 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    if (-not $aw) { Beat ('  ' + $pageId + ': no window came up'); continue }
    Start-Sleep -Seconds 9
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 600
    $h = Get-MainWindowHwnd
    if ($h -ne 0) { $null = [RyxoReach.Win]::SetWindowPos([IntPtr]$h, [IntPtr]::Zero, 0, 0, 1280, 752, 0x0004 -bor 0x0010); Start-Sleep -Seconds 3 }

    $b0 = Bottom-Control
    $win = $b0.Win; $b = $b0.El
    Beat ('  window ' + $win.W + 'x' + $win.H + ' at ' + $win.X + ',' + $win.Y + ', bottom edge y=' + ($win.Y + $win.H))
    if (-not $b) { Beat '  no content control found at all'; continue }
    Beat ('  bottom-most content control: ' + ($b.Type -replace 'ControlType\.', '') + ' [' + (Clean-Name $b.Name) + '] at y=' + $b.Y + ' h=' + $b.H + ', bottom y=' + ($b.Y + $b.H) + ', ' + (($b.Y + $b.H) - ($win.Y + $win.H)) + ' px past the window bottom')
    Beat ('  that control is fully inside the window before any scrolling: ' + (Inside-Window $b $win))
    $null = Shot ('dr-' + $pageId + '-as-is')
    Crop-Bottom ('dr-' + $pageId + '-as-is')

    $sl = @(Scroll-List)
    Beat ('  scroll containers on this page: ' + $sl.Count)
    $i = 0
    foreach ($s in $sl) {
      $i++
      Beat ('    [' + $i + '] ' + $s.Type + ' rect ' + $s.W + 'x' + $s.H + ' at ' + $s.X + ',' + $s.Y + '; scrolls vertically: ' + $s.CanV + '; horizontally: ' + $s.CanH + '; at ' + $s.Pct + ' percent')
    }

    # try every container that can scroll vertically, one at a time, and see whether the control comes into the window
    $reachedBy = ''
    $i = 0
    foreach ($s in $sl) {
      $i++
      if (-not $s.CanV) { continue }
      $before = $s.Pct
      try { $s.Sp.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 100); Start-Sleep -Milliseconds 1200 } catch { Beat ('    [' + $i + '] refused to move: ' + $_.Exception.Message); continue }
      $b1 = Bottom-Control
      $inside = Inside-Window $b1.El $win
      Beat ('    [' + $i + '] scrolled to the bottom: the bottom-most control is now at y=' + $b1.El.Y + ', bottom y=' + ($b1.El.Y + $b1.El.H) + ', inside the window: ' + $inside)
      if ($inside -and -not $reachedBy) { $reachedBy = ('container [' + $i + '] ' + $s.Type + ' ' + $s.W + 'x' + $s.H + ' at ' + $s.X + ',' + $s.Y) }
      try { $s.Sp.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $before); Start-Sleep -Milliseconds 600 } catch { }
    }

    if (-not $reachedBy) {
      Beat '    no scroll container carried it into the window; trying the keyboard the way a person would'
      [DS]::Click(700, 400); Start-Sleep -Milliseconds 700
      for ($k = 0; $k -lt 8; $k++) { [System.Windows.Forms.SendKeys]::SendWait('{PGDN}'); Start-Sleep -Milliseconds 350 }
      [System.Windows.Forms.SendKeys]::SendWait('{END}'); Start-Sleep -Milliseconds 1500
      $b2 = Bottom-Control
      Beat ('    after eight Page Downs and End: the bottom-most control is at y=' + $b2.El.Y + ', bottom y=' + ($b2.El.Y + $b2.El.H) + ', inside the window: ' + (Inside-Window $b2.El $win))
      $null = Shot ('dr-' + $pageId + '-keys')
      Crop-Bottom ('dr-' + $pageId + '-keys')
      if (Inside-Window $b2.El $win) { $reachedBy = 'the keyboard (Page Down and End) moved the page' }
    }

    if ($reachedBy) {
      Beat ('  VERDICT ' + $pageId + ': REACHABLE by ' + $reachedBy)
    } else {
      Beat ('  VERDICT ' + $pageId + ': UNREACHABLE - the bottom-most control stays below the window bottom with every scroll container this page has, and the keyboard does not move it. What is missing: a vertical scroll on the page, or on the container that holds that control.')
    }
    $null = Shot ('dr-' + $pageId + '-final')
    Crop-Bottom ('dr-' + $pageId + '-final')
    if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir ('ryxo-deepreach-' + $pageId + '.log')) -Force }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'aiboth') {
  Beat 'AB0: one session - ask with the model present and get an answer (proof B), then move the model out, restart, ask again and see whether the command engine answers (proof A), then put it back'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  $model = Join-Path $appDir 'ai\engine\qwen2.5-0.5b-instruct-q5_k_m.gguf'
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  Beat ('  the model file: ' + $model + ' present: ' + (Test-Path $model) + $(if (Test-Path $model) { ' ' + (Get-Item $model).Length + ' bytes' } else { '' }))
  function Open-Assistant {
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 4
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    Beat ('    window up after ' + $t + ' s: ' + [bool]$aw)
    Start-Sleep -Seconds 12
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
    return [bool]$aw
  }
  function Ask([string]$tag) {
    $els = @(Get-MainElements)
    $prompt = $els | Where-Object { $_.Name -and $_.Name.Trim() -match '(?i)^type a question' } | Select-Object -First 1
    if (-not $prompt) { Beat ('  ' + $tag + ': no "Type a question" prompt in the tree, so the field was not found'); return }
    $cx = $prompt.X + [int]($prompt.W / 2); $cy = $prompt.Y + [int]($prompt.H / 2)
    Beat ('  ' + $tag + ': the prompt text is at ' + $prompt.X + ',' + $prompt.Y + ' ' + $prompt.W + 'x' + $prompt.H + '; clicking its own centre at ' + $cx + ',' + $cy)
    $null = Shot ('ab-' + $tag + '-before')
    [DS]::Click($cx, $cy)
    Start-Sleep -Milliseconds 900
    $q = 'What is this desktop for?'
    foreach ($ch in $q.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait([string]$ch); Start-Sleep -Milliseconds 45 }
    Start-Sleep -Milliseconds 900
    $null = Shot ('ab-' + $tag + '-after-typing')
    $typed = @(Get-MainElements) | Where-Object { $_.Name -and $_.Name -match 'desktop for' } | Select-Object -First 1
    Beat ('  ' + $tag + ': the typed text is in the tree after typing: ' + [bool]$typed + $(if ($typed) { ' [' + $typed.Name + ']' } else { '' }))
    if (-not $typed) {
      Beat ('  ' + $tag + ': the characters did not land, so clicking the field centre once more and typing again')
      [DS]::Click($cx, $cy); Start-Sleep -Milliseconds 700
      foreach ($ch in $q.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait([string]$ch); Start-Sleep -Milliseconds 45 }
      Start-Sleep -Milliseconds 900
      $null = Shot ('ab-' + $tag + '-after-typing-2')
      $typed = @(Get-MainElements) | Where-Object { $_.Name -and $_.Name -match 'desktop for' } | Select-Object -First 1
      Beat ('  ' + $tag + ': after the second attempt the typed text is in the tree: ' + [bool]$typed)
    }
    $send = @(Get-MainElements) | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$|^إرسال$' } | Select-Object -First 1
    if ($send) { Beat ('  ' + $tag + ': pressing [Send] at ' + $send.X + ',' + $send.Y); [DS]::Click($send.X + [int]($send.W / 2), $send.Y + [int]($send.H / 2)) }
    else { Beat ('  ' + $tag + ': no Send button, pressing Enter'); [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') }
    Beat ('  ' + $tag + ': waiting 75 s for an answer')
    Start-Sleep -Seconds 75
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
    $null = Shot ('ab-' + $tag + '-answer')
    Beat ('  ' + $tag + ': the page text after asking:')
    foreach ($e in @(Get-MainElements)) { if ($e.Name -and $e.Name.Trim().Length -gt 2) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name)) } }
    Beat ('  ' + $tag + ': app log lines about the engine, the model or a fallback:')
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)engine|fallback|command|model|assistant|answer' } | Select-Object -Last 25)) { Beat ('    ' + $l) } }
  }
  if (Open-Assistant) {
    Ask 'model-in-place'
    if (Test-Path $model) {
      $moved = $model + '.moved-away'
      Move-Item $model $moved -Force
      Beat ('  moved the model out: present now ' + (Test-Path $model) + '; the moved copy is ' + (Get-Item $moved).Length + ' bytes')
      if (Open-Assistant) { Ask 'model-moved-away' }
      Move-Item $moved $model -Force
      Beat ('  put the model back: present ' + (Test-Path $model) + ' ' + (Get-Item $model).Length + ' bytes')
      if (Open-Assistant) { Ask 'model-restored' }
    } else { Beat '  no model file at that path; the fallback half cannot be set up' }
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-aiboth.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-aiboth.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'aifallback') {
  Beat 'AF0: ask the assistant a question with the model in place, then with the model file moved out of the engine folder, then again with it back - and read the app log at each step'
  Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
  $model = Join-Path $appDir 'ai\engine\qwen2.5-0.5b-instruct-q5_k_m.gguf'
  Beat ('  the model file the app ships: ' + $model + ' present: ' + (Test-Path $model))
  if (Test-Path $model) { Beat ('  its size: ' + (Get-Item $model).Length + ' bytes') }
  $engineDir = Join-Path $appDir 'ai\engine'
  if (Test-Path $engineDir) { foreach ($f in (Get-ChildItem $engineDir -File)) { Beat ('  engine folder file: ' + $f.Name + ' ' + $f.Length) } }
  function Ask([string]$tag) {
    $els = @(Get-MainElements)
    $field = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' -and $_.X -gt 250 } | Select-Object -First 1
    if (-not $field) { $field = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' } | Select-Object -First 1 }
    if (-not $field) { Beat ('  ' + $tag + ': no field to type into on the page'); return }
    Beat ('  ' + $tag + ': typing into [' + ($field.Type -replace 'ControlType\.', '') + '] at ' + $field.X + ',' + $field.Y)
    [DS]::Click($field.X + [int]($field.W / 2), $field.Y + [int]($field.H / 2))
    Start-Sleep -Milliseconds 700
    [System.Windows.Forms.SendKeys]::SendWait('In one sentence, what is this desktop for?')
    Start-Sleep -Milliseconds 800
    $send = @(Get-MainElements) | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$|^إرسال$' } | Select-Object -First 1
    if ($send) { Beat ('  ' + $tag + ': pressing [Send] at ' + $send.X + ',' + $send.Y); [DS]::Click($send.X + [int]($send.W / 2), $send.Y + [int]($send.H / 2)) }
    else { Beat ('  ' + $tag + ': no Send button, pressing Enter'); [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') }
    Start-Sleep -Seconds 40
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Milliseconds 800
    $null = Shot ('ai-' + $tag)
    Beat ('  ' + $tag + ': the text on the page after asking:')
    foreach ($e in @(Get-MainElements)) { if ($e.Name -and $e.Name.Trim().Length -gt 3) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name)) } }
    Beat ('  ' + $tag + ': app log lines about the engine, the model or a fallback:')
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)engine|fallback|command|model|assistant' } | Select-Object -Last 20)) { Beat ('    ' + $l) } }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 12
  Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
  Ask 'model-in-place'
  if (Test-Path $model) {
    $moved = $model + '.moved-away'
    Move-Item $model $moved -Force
    Beat ('  moved the model out of the engine folder: ' + $model + ' present now: ' + (Test-Path $model) + '; the moved file is ' + $moved + ' ' + (Get-Item $moved).Length + ' bytes')
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 3
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    Beat ('  restart with the model gone: window up after ' + $t + ' s: ' + [bool]$aw)
    Start-Sleep -Seconds 12
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
    Ask 'model-moved-away'
    Move-Item $moved $model -Force
    Beat ('  put the model back: ' + $model + ' present: ' + (Test-Path $model) + ' ' + (Get-Item $model).Length + ' bytes')
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 3
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=assistant"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    Beat ('  restart with the model back: window up after ' + $t + ' s: ' + [bool]$aw)
    Start-Sleep -Seconds 12
    Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Milliseconds 800
    Ask 'model-restored'
  } else { Beat '  there is no model file at that path, so the fallback test cannot be set up this way' }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-aifallback.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-aifallback.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'assistpage') {
  Beat 'AP0: open the AI Assistant page the way a person would and photograph what is actually on it'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 10
  $found = $null
  for ($i = 0; $i -lt 10 -and (-not $found); $i++) {
    foreach ($e in @(Get-MainElements)) {
      if ($e.Name -and ($e.Name.Trim() -match '(?i)^ai assistant$') -and $e.Y -gt 40 -and $e.Y -lt 720) { $found = $e; break }
    }
    if (-not $found) { [DS]::WheelOne(120, 500, -1); Start-Sleep -Milliseconds 500 }
  }
  if ($found) {
    Beat ('  the AI Assistant button is at ' + $found.X + ',' + $found.Y + ' (' + $found.W + 'x' + $found.H + ') after scrolling the rail; clicking it')
    [DS]::Click($found.X + [int]($found.W / 2), $found.Y + [int]($found.H / 2))
  } else { Beat '  the button never came on screen' }
  Start-Sleep -Seconds 6
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  $null = Shot 'assist-after-click'
  $els = @(Get-MainElements)
  Beat ('  every named element on the window now (' + $els.Count + ' in total), no filter:')
  foreach ($e in $els) {
    if ($e.Name) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name) + ' at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  }
  $field = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' -and $_.X -gt 250 } | Select-Object -First 1
  if (-not $field) { $field = $els | Where-Object { $_.Type -match '(?i)Edit|Document|TextArea' } | Select-Object -First 1 }
  if ($field) {
    Beat ('  a field to type into: [' + ($field.Type -replace 'ControlType\.', '') + '] at ' + $field.X + ',' + $field.Y + ' ' + $field.W + 'x' + $field.H)
    [DS]::Click($field.X + [int]($field.W / 2), $field.Y + [int]($field.H / 2))
    Start-Sleep -Milliseconds 700
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.SendKeys]::SendWait('What is this desktop for? One sentence.')
    Start-Sleep -Milliseconds 700
    $send = @(Get-MainElements) | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -match '(?i)^send$|^إرسال$' } | Select-Object -First 1
    if ($send) { Beat ('  pressing [Send] at ' + $send.X + ',' + $send.Y); [DS]::Click($send.X + [int]($send.W / 2), $send.Y + [int]($send.H / 2)) }
    else { Beat '  no Send button found, pressing Enter'; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') }
    Beat '  sent the question; waiting 35 s for the answer'
    Start-Sleep -Seconds 35
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Milliseconds 800
    $null = Shot 'assist-answer'
    Beat '  the text on the page after asking:'
    foreach ($e in @(Get-MainElements)) {
      if ($e.Name -and $e.Name.Trim().Length -gt 3) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name)) }
    }
  } else { Beat '  no field of any kind on the page after the click - nothing to type into' }
  Beat '  the app log tail:'
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 25)) { Beat ('    ' + $l) } }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'skinwin') {
  Beat 'SW0: capture each app skin with the app window on screen, because a skin lives in the app window and not on the desktop layer'
  $skinDir = Join-Path $appDir 'assets\skins'
  $names = @()
  if (Test-Path $skinDir) { $names = @(Get-ChildItem $skinDir -File | Where-Object { $_.Name -notlike 'lib-*' } | Sort-Object Name | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) }) }
  Beat ('  skins to capture (' + $names.Count + '): ' + ($names -join ', '))
  $first = $true
  foreach ($nm in $names) {
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Milliseconds 1200
    $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --skin=' + $nm + ' --nav=skins"')) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    if (-not $aw) { Beat ('  ' + $nm + ': no window after 70 s'); continue }
    Start-Sleep -Seconds 7
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Milliseconds 700
    $null = Shot ('skinwin-infinity-' + $nm)
    $names2 = @(Get-MainElements | Where-Object { $_.Name -and $_.Name.Trim().Length -gt 2 } | ForEach-Object { (Clean-Name $_.Name) })
    Beat ('  ' + $nm + ': window up, ' + $names2.Count + ' named elements; the first 18: ' + (($names2 | Select-Object -First 18) -join ' | '))
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like '*skin applied*' } | Select-Object -Last 2) }
    foreach ($l in $hit) { Beat ('    ' + $l) }
    $first = $false
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'flicker2') {
  Beat 'F2-0: the same five changes with the app window hidden, so the strip is the desktop itself and the question is only whether the layer blinks'
  $from = '89'
  if ($keyList.Count -gt 0) { $from = $keyList[0].Trim() }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $from
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=themes"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 8
  foreach ($e in @(Get-MainElements)) {
    if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq 'Change theme')) {
      Beat ('  opening the grid: clicking Change theme at ' + $e.X + ',' + $e.Y)
      [DS]::Click($e.X + [int]($e.W / 2), $e.Y + [int]($e.H / 2)); break
    }
  }
  Start-Sleep -Seconds 4
  Add-Type -Namespace RyxoProof -Name WinMove -MemberDefinition '[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);' -ErrorAction SilentlyContinue
  $hid = 0
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    $tt = $q[3]
    if (-not $tt) { continue }
    if ($tt -notmatch '(?i)ryxo') { continue }
    if ($tt -match '(?i)dock') { continue }
    $parts = $f.Split('|')
    $w = 0; $h2 = 0
    try { $rc = $parts[4].Split(','); $w = [int]$rc[2] - [int]$rc[0]; $h2 = [int]$rc[3] - [int]$rc[1] } catch {}
    if ($w -lt 1000 -or $h2 -lt 600) { continue }
    [RyxoProof.WinMove]::MoveWindow([IntPtr][int64]$q[0], -2200, 0, $w, $h2, $true) | Out-Null
    $hid++
    Beat ('  moved the app window [' + $tt + '] hwnd ' + $q[0] + ' off-screen to -2200,0 keeping its size ' + $w + 'x' + $h2 + ', so its accessibility tree still exists')
  }
  Beat ('  app windows moved off-screen: ' + $hid)
  Start-Sleep -Milliseconds 1200
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  Beat ('  dock windows before: ' + (@([DS]::Windows() | Where-Object { $_.Split('|')[3] -eq 'RYXO Desktop Dock' }).Count))
  $targets = @(104, 276, 89, 104, 276)
  $rep = 0
  foreach ($target in $targets) {
    $states = @(); $n = 0; $gaps = @(); $prevH = ''; $prevMs = 0
    $inv = Invoke-Element -regex ('^\s*' + [int]$target + '\.')
    if (-not $inv) { Beat ('  rep ' + $rep + ': card ' + $target + ' not reachable'); $rep++; continue }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 2500) {
      $msNow = [int]$sw.ElapsedMilliseconds
      $bmp = New-Object System.Drawing.Bitmap 600, 60
      $g = [System.Drawing.Graphics]::FromImage($bmp)
      $g.CopyFromScreen(200, 690, 0, 0, (New-Object System.Drawing.Size 600, 60))
      $g.Dispose()
      $msS = New-Object System.IO.MemoryStream
      $bmp.Save($msS, [System.Drawing.Imaging.ImageFormat]::Bmp)
      $bytes = $msS.ToArray(); $msS.Dispose()
      $hsh = [BitConverter]::ToString(([System.Security.Cryptography.SHA1]::Create()).ComputeHash($bytes)).Replace('-', '').Substring(0, 10)
      if ($n -gt 0) { $gaps += ($msNow - $prevMs) }
      $n++; $prevMs = $msNow
      if ($hsh -ne $prevH) {
        $nm = 'f2-r' + $rep + '-t' + $msNow
        $bmp.Save((Join-Path $OutDir ($nm + '.png')), [System.Drawing.Imaging.ImageFormat]::Png) | Out-Null
        $states += [pscustomobject]@{ ms = $msNow; h = $hsh; shot = $nm }
        $prevH = $hsh
        $smp = @(); for ($k = 0; $k -lt $bytes.Length; $k += 4999) { $smp += $bytes[$k] }
        $mn = ($smp | Measure-Object -Average).Average
        $vr = 0; foreach ($v in $smp) { $vr += ($v - $mn) * ($v - $mn) }; $vr = [Math]::Sqrt($vr / [Math]::Max(1, $smp.Count))
        Beat ('    state at ' + $msNow + ' ms: ' + $hsh + ', sampled mean ' + [int]$mn + ', spread ' + [int]$vr)
        if ($vr -lt 6) { $null = Shot ($nm + '-full'); Beat '      (that state is uniform across the strip, so a full picture was taken to show what it is)' }
      }
      $bmp.Dispose()
    }
    $sw.Stop()
    $med = 0; if ($gaps.Count -gt 0) { $sg = @($gaps | Sort-Object); $med = $sg[[int]($sg.Count / 2)] }
    $wp = Wallpaper-Now; $wh = 'none'; if ($wp -and (Test-Path $wp)) { $wh = (Get-FileHash -Algorithm SHA256 -Path $wp).Hash.Substring(0, 16) }
    Beat ('  rep ' + $rep + ': [' + $inv + '] - ' + $n + ' samples over ' + $sw.ElapsedMilliseconds + ' ms, median gap ' + $med + ' ms, ' + $states.Count + ' state(s), wallpaper ' + $wh)
    $rep++
    Start-Sleep -Seconds 7
  }
  Beat ('  dock windows after five changes: ' + (@([DS]::Windows() | Where-Object { $_.Split('|')[3] -eq 'RYXO Desktop Dock' }).Count))
  $hit = @(); if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like '*applied to the running layer in place*' }) }
  Beat ('  [applied to the running layer in place] ' + $hit.Count + ' line(s)')
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'themenames') {
  Beat 'TN0: read every theme card label off the grid, so each id has its name'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=themes"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 8
  foreach ($e in @(Get-MainElements)) {
    if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq 'Change theme')) { [DS]::Click($e.X + [int]($e.W / 2), $e.Y + [int]($e.H / 2)); break }
  }
  Start-Sleep -Seconds 5
  $map = @{}
  for ($pass = 0; $pass -lt 26; $pass++) {
    foreach ($e in @(Get-MainElements)) {
      if (-not $e.Name) { continue }
      $m = [regex]::Match($e.Name.Trim(), '^(\d{1,3})\.\s*(.+)$')
      if ($m.Success) { $id = [int]$m.Groups[1].Value; if (-not $map.ContainsKey($id)) { $map[$id] = $m.Groups[2].Value.Trim() } }
    }
    if ($map.Count -ge 300) { break }
    [DS]::WheelOne(700, 420, -1); Start-Sleep -Milliseconds 700
  }
  Beat ('  names collected: ' + $map.Count)
  foreach ($k in ($map.Keys | Sort-Object)) { Beat ('  NAME ' + $k + '|' + $map[$k]) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'griddrag') {
  Beat 'GD0: drag the grid scrollbar by pointer at x = width - 14, the way you described, and read the cards afterwards'
  Add-Type -Namespace RyxoProof -Name WinDrag -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, int e);
public static void DragPath(int x1, int y1, int x2, int y2) {
  SetCursorPos(x1, y1); System.Threading.Thread.Sleep(150);
  mouse_event(0x0002, 0, 0, 0, 0);
  int steps = 24;
  for (int i = 1; i <= steps; i++) {
    int x = x1 + (x2 - x1) * i / steps;
    int y = y1 + (y2 - y1) * i / steps;
    SetCursorPos(x, y); System.Threading.Thread.Sleep(35);
  }
  mouse_event(0x0004, 0, 0, 0, 0);
}
'@ -ErrorAction SilentlyContinue
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=themes"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 8
  foreach ($e in @(Get-MainElements)) {
    if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq 'Change theme')) { [DS]::Click($e.X + [int]($e.W / 2), $e.Y + [int]($e.H / 2)); break }
  }
  Start-Sleep -Seconds 12
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  function Cards {
    $ids = @()
    foreach ($e in @(Get-MainElements)) {
      if (-not $e.Name) { continue }
      $m = [regex]::Match($e.Name.Trim(), '^(\d{1,3})\.\s')
      if ($m.Success) { $ids += [int]$m.Groups[1].Value }
    }
    return @($ids | Sort-Object -Unique)
  }
  function Visible-Cards {
    $out = @()
    foreach ($e in @(Get-MainElements)) {
      if (-not $e.Name) { continue }
      $m = [regex]::Match($e.Name.Trim(), '^(\d{1,3})\.\s')
      if (-not $m.Success) { continue }
      if ($e.Y -ge 60 -and $e.Y -le 735) { $out += [pscustomobject]@{ id = [int]$m.Groups[1].Value; y = $e.Y } }
    }
    return @($out | Sort-Object y)
  }
  $visBefore = @(Visible-Cards)
  $before = @(Cards)
  Beat ('  the tree holds ' + $before.Count + ' cards in total')
  Beat ('  cards whose own position is inside the grid viewport before the drag: ' + $visBefore.Count)
  if ($visBefore.Count -gt 0) { Beat ('    from id ' + $visBefore[0].id + ' at y=' + $visBefore[0].y + ' to id ' + $visBefore[-1].id + ' at y=' + $visBefore[-1].y) }
  $null = Shot 'drag-before'
  $w = [System.Windows.Forms.SystemInformation]::VirtualScreen.Width
  Beat ('  dragging at x = ' + ($w - 14) + ' (width - 14) from y=170 to y=735')
  [RyxoProof.WinDrag]::DragPath(($w - 14), 170, ($w - 14), 735)
  Start-Sleep -Seconds 3
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 600
  $null = Shot 'drag-after'
  $after = @(Cards)
  $visAfter = @(Visible-Cards)
  Beat ('  cards whose own position is inside the grid viewport after the drag: ' + $visAfter.Count)
  if ($visAfter.Count -gt 0) { Beat ('    from id ' + $visAfter[0].id + ' at y=' + $visAfter[0].y + ' to id ' + $visAfter[-1].id + ' at y=' + $visAfter[-1].y) }
  Beat ('  the last four ids the tree holds: ' + (($after | Select-Object -Last 4) -join ', '))
  Beat ('  ids 297, 298, 299, 300 present in the tree: ' + ((297 -in $after) -and (298 -in $after) -and (299 -in $after) -and (300 -in $after)))
  Beat ('  any element named scrollbar or thumb: ' + (@(Get-MainElements | Where-Object { $_.Name -and $_.Name -match '(?i)scroll|thumb' }).Count))
  $sc = @()
  if (Test-Path $appLog) { $sc = @(Get-Content $appLog | Where-Object { $_ -match '(?i)scroll' } | Select-Object -Last 6) }
  Beat ('  the app own lines that mention scrolling: ' + $sc.Count)
  foreach ($l in $sc) { Beat ('    ' + $l) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'gpuinfo') {
  Beat 'GI0: what this machine actually has for graphics, so the GPU and no-GPU lists rest on facts'
  foreach ($v in @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
    Beat ('  video controller: ' + $v.Name + ' | driver ' + $v.DriverVersion + ' | status ' + $v.Status + ' | adapter RAM ' + $v.AdapterRAM + ' | video mode ' + $v.VideoModeDescription)
  }
  foreach ($m in @(Get-CimInstance Win32_DesktopMonitor -ErrorAction SilentlyContinue)) { Beat ('  monitor: ' + $m.Name + ' | ' + $m.ScreenWidth + 'x' + $m.ScreenHeight) }
  Beat ('  PnP display adapters: ' + (@(Get-PnpDevice -Class Display -ErrorAction SilentlyContinue | ForEach-Object { $_.FriendlyName + ' [' + $_.Status + ']' }) -join '; '))
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1200
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds 12
  $pats = @('prism', 'pipeline', 'd3d', 'es2', 'sw', 'hardware', 'gpu', 'render', 'effect', 'vsync', 'fps', 'frame')
  foreach ($pat in $pats) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -match ('(?i)' + $pat) } | Select-Object -Last 4) }
    if ($hit.Count -gt 0) {
      Beat ('  app log lines matching [' + $pat + ']: ' + $hit.Count)
      foreach ($l in $hit) { Beat ('    ' + $l) }
    }
  }
  Beat ('  java processes: ' + ((App-Pids) -join ', '))
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'skinids') {
  Beat 'SI0: read the skins page and print what each card is called, so a skin can be chosen by its real id'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=skins"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 12
  $els = @(Get-MainElements)
  Beat ('  named elements on the skins page: ' + $els.Count)
  $i = 0
  Beat '  every name sitting in the card area (x > 250, 170 < y < 720), in reading order:'
  $cards = @()
  foreach ($e in $els) {
    if (-not $e.Name) { continue }
    if ($e.X -gt 250 -and $e.Y -gt 170 -and $e.Y -lt 720) { $cards += [pscustomobject]@{ y = $e.Y; x = $e.X; n = (Clean-Name $e.Name) } }
  }
  foreach ($c in ($cards | Sort-Object y, x)) { Beat ('    CARD ' + $c.x + ',' + $c.y + ' ' + $c.n) }
  foreach ($e in $els) {
    if (-not $e.Name) { continue }
    $nm = Clean-Name $e.Name
    if ($nm -match '(?i)skin|palette|style') {
      $i++
      if ($i -le 60) { Beat ('    SKIN [' + ($e.Type -replace 'ControlType\.', '') + '] ' + $nm + ' at ' + $e.X + ',' + $e.Y) }
    }
  }
  Beat ('  elements whose name mentions skin, palette or style: ' + $i)
  $all = @()
  foreach ($e in $els) { if ($e.Name) { $all += (Clean-Name $e.Name) } }
  Beat ('  the 40 names after the nav rail, in order: ' + (($all | Select-Object -Skip 40 -First 40) -join ' | '))
  $lg = @(); if (Test-Path $appLog) { $lg = @(Get-Content $appLog | Where-Object { $_ -match '(?i)skin' } | Select-Object -Last 8) }
  Beat ('  the app own skin lines: ' + $lg.Count)
  foreach ($l in $lg) { Beat ('    ' + $l) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'skincapture') {
  Beat 'SK2: sweep the Skins page - at every scroll position read the numbered cards that are on screen, keep each one not yet kept, record the id the app logs, capture, then scroll three Page Downs; repeat until twenty are kept or the pane stops moving'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=skins"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 12
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  $done = @{}
  $map = @()
  $names = @{}
  $still = 0
  for ($pass = 1; $pass -le 30; $pass++) {
    $els = @(Get-MainElements)
    foreach ($e in $els) {
      if ($e.Name -and $e.Name -match '^\d{2}\s+\S' -and $e.X -gt 250) { $names[$e.Name.Trim().Substring(0,2)] = $e.Name.Trim() }
    }
    $labels = @($els | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y, X)
    $keeps = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Keep this skin' -and $_.Y -gt 40 -and ($_.Y + $_.H) -lt 780 })
    Beat ('  pass ' + $pass + ': ' + $labels.Count + ' numbered card(s) on screen [' + (($labels | ForEach-Object { $_.Name }) -join ',') + '], ' + $keeps.Count + ' Keep button(s)')
    $kept = 0
    $pairs = @()
    $usedLabels = @{}
    foreach ($lab in ($labels | Sort-Object X)) {
      $dupKey = $lab.Name + '@' + $lab.X
      if ($usedLabels.ContainsKey($dupKey)) { continue }
      $usedLabels[$dupKey] = 1
      $band = @($keeps | Where-Object { $_.Y -ge ($lab.Y + 240) -and $_.Y -le ($lab.Y + 760) })
      if ($band.Count -eq 0) { continue }
      $rowLabels = @($labels | Where-Object { [math]::Abs($_.Y - $lab.Y) -lt 60 } | Sort-Object X)
      $rowLabels = @($rowLabels | Group-Object X | ForEach-Object { $_.Group[0] } | Sort-Object X)
      $idx = [array]::IndexOf(@($rowLabels | ForEach-Object { $_.X }), $lab.X)
      $bandSorted = @($band | Sort-Object X)
      if ($idx -lt 0 -or $idx -ge $bandSorted.Count) { continue }
      $pairs += [pscustomobject]@{ lab = $lab; k = $bandSorted[$idx]; rowCount = $rowLabels.Count; bandCount = $bandSorted.Count }
    }
    foreach ($pr in $pairs) {
      $lab = $pr.lab; $k = $pr.k
      $n = [int]$lab.Name
      if ($done.ContainsKey($n)) { continue }
      $before = @(); if (Test-Path $appLog) { $before = @(Get-Content $appLog | Where-Object { $_ -like '*skin applied*' }) }
      Beat ('    card ' + $lab.Name + ' at ' + $lab.X + ',' + $lab.Y + ': clicking [Keep this skin] at ' + $k.X + ',' + $k.Y)
      [DS]::Click($k.X + [int]($k.W / 2), $k.Y + [int]($k.H / 2))
      Start-Sleep -Seconds 4
      $after = @(); if (Test-Path $appLog) { $after = @(Get-Content $appLog | Where-Object { $_ -like '*skin applied*' }) }
      $newLine = ''
      if ($after.Count -gt $before.Count) { $newLine = $after[-1] }
      $slug = ''
      if ($newLine -match 'application skin applied: (\S+)') { $slug = $Matches[1] }
      Beat ('      log after the click: ' + $(if ($newLine) { $newLine } else { 'no new skin applied line' }))
      if ($slug) {
        $regN = @{ 'ryxo-nexus'=1; 'msi-overdrive'=2; 'obsidian-glass'=3; 'arctic-minimal'=4; 'cyberpunk-circuit'=5; 'aurora-flow'=6; 'graphite-pro'=7; 'royal-violet'=8; 'emerald-intelligence'=9; 'solar-flare'=10; 'midnight-terminal'=11; 'neo-blueprint'=12; 'soft-horizon'=13; 'quantum-interface'=14; 'titanium-edge'=15; 'retro-digital'=16; 'crimson-dominion'=17; 'oceanic-depth'=18; 'monochrome-studio'=19; 'holographic-infinity'=20 }
        if ($regN.ContainsKey($slug)) {
          if ($regN[$slug] -ne $n) { Beat ('      MISMATCH: card ' + $lab.Name + ' applied skin ' + $slug + ' which is number ' + $regN[$slug] + ' in the registry - not counted for this card') ; $slug = '' }
          else { Beat ('      registry check: ' + $slug + ' is number ' + $regN[$slug] + ', which is this card') }
        }
      }
      Hide-RunnerConsole
      Dismiss-OSDialogs
      Start-Sleep -Milliseconds 600
      $null = Shot ('skincard-' + $lab.Name)
      $done[$n] = 1
      $map += [pscustomobject]@{ n = $n; label = $lab.Name; slug = $slug; ok = $(if ($slug) { 'applied' } else { 'no new line' }) }
      $kept++
      $els = @(Get-MainElements)
      $keeps = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Keep this skin' -and $_.Y -gt 40 -and ($_.Y + $_.H) -lt 780 })
    }
    if ($kept -eq 0 -and $labels.Count -eq 0) { $still++ } else { $still = 0 }
    if ($still -ge 3) { Beat '  the pane stopped producing new cards; stopping the sweep'; break }
    $els = @(Get-MainElements)
    $lab0 = @($els | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y | Select-Object -First 1)
    $y0 = $(if ($lab0) { $lab0.Y } else { -999 })
    [DS]::Click(1235, 400)
    Start-Sleep -Milliseconds 300
    for ($q = 0; $q -lt 4; $q++) { [DS]::KeyDown(0x22); Start-Sleep -Milliseconds 60; [DS]::KeyUp(0x22); Start-Sleep -Milliseconds 220 }
    Start-Sleep -Milliseconds 600
    $els2 = @(Get-MainElements)
    $lab1 = @($els2 | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y | Select-Object -First 1)
    if ($lab0 -and $lab1 -and $lab1.Y -eq $y0) {
      Beat ('    Page Down did not move the pane (top card still at y=' + $y0 + '); dragging the scrollbar thumb instead')
      Add-Type -Namespace RyxoProof -Name WinDrag4 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, int e);
public static void DragPath(int x1, int y1, int x2, int y2) {
  SetCursorPos(x1, y1); System.Threading.Thread.Sleep(150);
  mouse_event(0x0002, 0, 0, 0, System.IntPtr.Zero); System.Threading.Thread.Sleep(150);
  for (int i = 1; i <= 10; i++) { SetCursorPos(x1 + (x2 - x1) * i / 10, y1 + (y2 - y1) * i / 10); System.Threading.Thread.Sleep(40); }
  System.Threading.Thread.Sleep(150); mouse_event(0x0004, 0, 0, 0, System.IntPtr.Zero); System.Threading.Thread.Sleep(250);
}
'@ -ErrorAction SilentlyContinue
      [RyxoProof.WinDrag4]::DragPath(1266, 250, 1266, 720)
      Start-Sleep -Milliseconds 700
    }
  }
  Beat '  the number, the label text and the skin id the app logged after keeping it:'
  foreach ($m in ($map | Sort-Object n)) { Beat ('    ' + ('{0:d2}' -f $m.n) + ' name[' + $(if ($names.ContainsKey(('{0:d2}' -f $m.n))) { $names[('{0:d2}' -f $m.n)] } else { '' }) + '] applied[' + $m.slug + '] ' + $m.ok) }
  Beat ('  kept and captured: ' + $map.Count + ' of 20; with an applied id: ' + @($map | Where-Object { $_.slug }).Count)
  Beat ('  not kept: ' + ((1..20 | Where-Object { -not $done.ContainsKey($_) }) -join ','))
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'skincapture2') {
  Beat 'SK3: sweep the Skins page upward from the bottom - at every scroll position read the numbered cards that are on screen, keep each one not yet kept, record the id the app logs, capture, then scroll three Page Downs; repeat until twenty are kept or the pane stops moving'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=skins"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  Start-Sleep -Seconds 12
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  [DS]::Click(1235, 400)
  Start-Sleep -Milliseconds 300
  [DS]::KeyDown(0x23); Start-Sleep -Milliseconds 80; [DS]::KeyUp(0x23)
  Start-Sleep -Seconds 2
  Beat '  pressed End once, so the sweep starts at the bottom of the page'
  $done = @{}
  $map = @()
  $names = @{}
  $still = 0
  for ($pass = 1; $pass -le 30; $pass++) {
    $els = @(Get-MainElements)
    foreach ($e in $els) {
      if ($e.Name -and $e.Name -match '^\d{2}\s+\S' -and $e.X -gt 250) { $names[$e.Name.Trim().Substring(0,2)] = $e.Name.Trim() }
    }
    $labels = @($els | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y, X)
    $keeps = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Keep this skin' -and $_.Y -gt 40 -and ($_.Y + $_.H) -lt 780 })
    Beat ('  pass ' + $pass + ': ' + $labels.Count + ' numbered card(s) on screen [' + (($labels | ForEach-Object { $_.Name }) -join ',') + '], ' + $keeps.Count + ' Keep button(s)')
    $kept = 0
    $pairs = @()
    $usedLabels = @{}
    foreach ($lab in ($labels | Sort-Object X)) {
      $dupKey = $lab.Name + '@' + $lab.X
      if ($usedLabels.ContainsKey($dupKey)) { continue }
      $usedLabels[$dupKey] = 1
      $band = @($keeps | Where-Object { $_.Y -ge ($lab.Y + 240) -and $_.Y -le ($lab.Y + 760) })
      if ($band.Count -eq 0) { continue }
      $rowLabels = @($labels | Where-Object { [math]::Abs($_.Y - $lab.Y) -lt 60 } | Sort-Object X)
      $rowLabels = @($rowLabels | Group-Object X | ForEach-Object { $_.Group[0] } | Sort-Object X)
      $idx = [array]::IndexOf(@($rowLabels | ForEach-Object { $_.X }), $lab.X)
      $bandSorted = @($band | Sort-Object X)
      if ($idx -lt 0 -or $idx -ge $bandSorted.Count) { continue }
      $pairs += [pscustomobject]@{ lab = $lab; k = $bandSorted[$idx]; rowCount = $rowLabels.Count; bandCount = $bandSorted.Count }
    }
    foreach ($pr in $pairs) {
      $lab = $pr.lab; $k = $pr.k
      $n = [int]$lab.Name
      if ($done.ContainsKey($n)) { continue }
      $before = @(); if (Test-Path $appLog) { $before = @(Get-Content $appLog | Where-Object { $_ -like '*skin applied*' }) }
      Beat ('    card ' + $lab.Name + ' at ' + $lab.X + ',' + $lab.Y + ': clicking [Keep this skin] at ' + $k.X + ',' + $k.Y)
      [DS]::Click($k.X + [int]($k.W / 2), $k.Y + [int]($k.H / 2))
      Start-Sleep -Seconds 4
      $after = @(); if (Test-Path $appLog) { $after = @(Get-Content $appLog | Where-Object { $_ -like '*skin applied*' }) }
      $newLine = ''
      if ($after.Count -gt $before.Count) { $newLine = $after[-1] }
      $slug = ''
      if ($newLine -match 'application skin applied: (\S+)') { $slug = $Matches[1] }
      Beat ('      log after the click: ' + $(if ($newLine) { $newLine } else { 'no new skin applied line' }))
      if ($slug) {
        $regN = @{ 'ryxo-nexus'=1; 'msi-overdrive'=2; 'obsidian-glass'=3; 'arctic-minimal'=4; 'cyberpunk-circuit'=5; 'aurora-flow'=6; 'graphite-pro'=7; 'royal-violet'=8; 'emerald-intelligence'=9; 'solar-flare'=10; 'midnight-terminal'=11; 'neo-blueprint'=12; 'soft-horizon'=13; 'quantum-interface'=14; 'titanium-edge'=15; 'retro-digital'=16; 'crimson-dominion'=17; 'oceanic-depth'=18; 'monochrome-studio'=19; 'holographic-infinity'=20 }
        if ($regN.ContainsKey($slug)) {
          if ($regN[$slug] -ne $n) { Beat ('      MISMATCH: card ' + $lab.Name + ' applied skin ' + $slug + ' which is number ' + $regN[$slug] + ' in the registry - not counted for this card') ; $slug = '' }
          else { Beat ('      registry check: ' + $slug + ' is number ' + $regN[$slug] + ', which is this card') }
        }
      }
      Hide-RunnerConsole
      Dismiss-OSDialogs
      Start-Sleep -Milliseconds 600
      $null = Shot ('skincard-' + $lab.Name)
      $done[$n] = 1
      $map += [pscustomobject]@{ n = $n; label = $lab.Name; slug = $slug; ok = $(if ($slug) { 'applied' } else { 'no new line' }) }
      $kept++
      $els = @(Get-MainElements)
      $keeps = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Keep this skin' -and $_.Y -gt 40 -and ($_.Y + $_.H) -lt 780 })
    }
    if ($kept -eq 0 -and $labels.Count -eq 0) { $still++ } else { $still = 0 }
    if ($still -ge 3) { Beat '  the pane stopped producing new cards; stopping the sweep'; break }
    $els = @(Get-MainElements)
    $lab0 = @($els | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y | Select-Object -First 1)
    $y0 = $(if ($lab0) { $lab0.Y } else { -999 })
    [DS]::Click(1235, 400)
    Start-Sleep -Milliseconds 300
    for ($q = 0; $q -lt 4; $q++) { [DS]::KeyDown(0x21); Start-Sleep -Milliseconds 60; [DS]::KeyUp(0x21); Start-Sleep -Milliseconds 220 }
    Start-Sleep -Milliseconds 600
    $els2 = @(Get-MainElements)
    $lab1 = @($els2 | Where-Object { $_.Name -and $_.Name.Trim() -match '^\d{2}$' -and $_.X -gt 250 -and $_.Y -gt 130 -and $_.Y -lt 745 } | Sort-Object Y | Select-Object -First 1)
    if ($lab0 -and $lab1 -and $lab1.Y -eq $y0) {
      Beat ('    Page Down did not move the pane (top card still at y=' + $y0 + '); dragging the scrollbar thumb instead')
      Add-Type -Namespace RyxoProof -Name WinDrag4 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, int e);
public static void DragPath(int x1, int y1, int x2, int y2) {
  SetCursorPos(x1, y1); System.Threading.Thread.Sleep(150);
  mouse_event(0x0002, 0, 0, 0, System.IntPtr.Zero); System.Threading.Thread.Sleep(150);
  for (int i = 1; i <= 10; i++) { SetCursorPos(x1 + (x2 - x1) * i / 10, y1 + (y2 - y1) * i / 10); System.Threading.Thread.Sleep(40); }
  System.Threading.Thread.Sleep(150); mouse_event(0x0004, 0, 0, 0, System.IntPtr.Zero); System.Threading.Thread.Sleep(250);
}
'@ -ErrorAction SilentlyContinue
      [RyxoProof.WinDrag4]::DragPath(1266, 250, 1266, 720)
      Start-Sleep -Milliseconds 700
    }
  }
  Beat '  the number, the label text and the skin id the app logged after keeping it:'
  foreach ($m in ($map | Sort-Object n)) { Beat ('    ' + ('{0:d2}' -f $m.n) + ' name[' + $(if ($names.ContainsKey(('{0:d2}' -f $m.n))) { $names[('{0:d2}' -f $m.n)] } else { '' }) + '] applied[' + $m.slug + '] ' + $m.ok) }
  Beat ('  kept and captured: ' + $map.Count + ' of 20; with an applied id: ' + @($map | Where-Object { $_.slug }).Count)
  Beat ('  not kept: ' + ((1..20 | Where-Object { -not $done.ContainsKey($_) }) -join ','))
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'autostartrun2') {
  Beat 'AR2: the javaw form of the autostart entry first, on a clean machine, with the memory readings around it, twice - then the launcher form for comparison'
  $cmd0 = Join-Path $appDir 'Ryxo.cmd'
  $javaw = Join-Path $appDir 'runtime\bin\javaw.exe'
  if (-not (Test-Path $javaw)) { Beat '  the step before this one did not install the package; stopping'; Beat 'done'; return }
  function Mem([string]$tag) {
    $os = Get-CimInstance Win32_OperatingSystem
    Beat ('  ' + $tag + ' free physical ' + [math]::Round($os.FreePhysicalMemory / 1024, 1) + ' MB of ' + [math]::Round($os.TotalVisibleMemorySize / 1024, 1) + ' MB; commit limit ' + [math]::Round($os.TotalVirtualMemorySize / 1024, 1) + ' MB; free virtual ' + [math]::Round($os.FreeVirtualMemory / 1024, 1) + ' MB')
  }
  function Run2([string]$label, [string]$line) {
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 6
    Beat ('  --- ' + $label + ': ' + $line + ' ---')
    Mem 'before'
    Beat ('    processes before: ' + @(App-Pids).Count)
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('cd /d C:\Windows && start "" ' + $line)) -WorkingDirectory 'C:\Windows' -PassThru | Out-Null
    Start-Sleep -Seconds 30
    $pids = @(App-Pids)
    Beat ('    processes after 30 s: ' + $pids.Count + ' [' + ($pids -join ', ') + ']')
    Mem 'after'
    $wins = @(App-Windows-List)
    foreach ($w in $wins) { Beat ('    window: hwnd ' + $w.Handle + ' class [' + $w.Class + '] title [' + $w.Title + '] rect ' + $w.Rect) }
    $app = @($wins | Where-Object { $_.Class -match 'GlassWndClass' -and $_.Title -match 'Ryxo' })
    $dlg = @($wins | Where-Object { $_.Title -match 'Java Virtual Machine Launcher' -or $_.Class -match '32770' })
    Beat ('    RYXO windows up: ' + $app.Count + '; a Java launcher dialog up: ' + $dlg.Count)
    $null = Shot ('ar2-' + $label)
  }
  Run2 'javaw-first' ('"' + $javaw + '" --tray --desktop-layer')
  Run2 'javaw-second' ('"' + $javaw + '" --tray --desktop-layer')
  Run2 'launcher-for-comparison' ('"' + $cmd0 + '" --tray')
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'autostartrun') {
  Beat 'AR0: with nothing running, launch each of the two command lines an autostart entry can hold, from a neutral working directory, and see which one starts the app'
  $cmd0 = Join-Path $appDir 'Ryxo.cmd'
  if (-not (Test-Path $cmd0)) { Beat '  the step before this one did not install the package; stopping'; Beat 'done'; return }
  $javaw = Join-Path $appDir 'runtime\bin\javaw.exe'
  Beat ('  launcher: ' + $cmd0 + ' present ' + (Test-Path $cmd0))
  Beat ('  javaw: ' + $javaw + ' present ' + (Test-Path $javaw))
  function Try-Launch([string]$label, [string]$line) {
    Beat ('  --- ' + $label + ': ' + $line + ' ---')
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Seconds 4
    Beat ('    processes before: ' + @(App-Pids).Count)
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('cd /d C:\Windows && start "" ' + $line)) -WorkingDirectory 'C:\Windows' -PassThru | Out-Null
    Start-Sleep -Seconds 25
    $pids = @(App-Pids)
    Beat ('    processes after 25 s: ' + $pids.Count + ' [' + ($pids -join ', ') + ']')
    $wins = @(App-Windows-List)
    foreach ($w in $wins) { Beat ('    window: hwnd ' + $w.Handle + ' class [' + $w.Class + '] title [' + $w.Title + '] rect ' + $w.Rect + ' visible ' + $w.Visible) }
    $main = $wins | Where-Object { $_.Title -match 'Ryxo - ' } | Select-Object -First 1
    $dock = @($wins | Where-Object { $_.Title -match 'RYXO Desktop Dock' })
    $dlg = @($wins | Where-Object { $_.Title -match 'Java Virtual Machine Launcher' -or $_.Class -match '32770' })
    Beat ('    the app main window is up: ' + [bool]$main)
    Beat ('    dock windows: ' + $dock.Count)
    Beat ('    a dialog window is up: ' + $dlg.Count)
    foreach ($d in $dlg) {
      Beat ('    reading the dialog text')
      $els = @(Get-MainElements)
      foreach ($e in $els) { if ($e.Name) { Beat ('      dialog element ' + $e.Type + ' [' + $e.Name + ']') } }
    }
    $null = Shot ('autostartrun-' + $label)
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 12)) { Beat ('      app log: ' + $l) } }
  }
  Try-Launch 'launcher-tray' ('"' + $cmd0 + '" --tray')
  Try-Launch 'javaw-tray-desktoplayer' ('"' + $javaw + '" --tray --desktop-layer')
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if (Has-Mode 'autostarttoggle') {
  Beat 'AT0: read the Run entry, flip the Settings switch off and back on, re-read the six locations and the settings file each time, then run the Run entry''s own command line'
  $cmd0 = Join-Path $appDir 'Ryxo.cmd'
  Beat ('  app folder: ' + $appDir + ' launcher present: ' + (Test-Path $cmd0))
  if (-not (Test-Path $cmd0)) { Beat '  the step before this one did not install the package; stopping'; Beat 'done'; return }
  $settingsPath = Join-Path $env:APPDATA 'Ryxo\settings-infinity.json'
  function Read-All([string]$tag) {
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $found = 0
    foreach ($k in @($runKey, 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')) {
      $exists = Test-Path $k
      Beat ('  ' + $tag + ' key ' + $k + ' exists: ' + $exists)
      if ($exists) { foreach ($n in (Get-Item $k).Property) { if ($n -match 'ryxo') { $found++; Beat ('  ' + $tag + ' ENTRY ' + $k + ' :: ' + $n + ' = ' + (Get-ItemProperty $k).$n) } } }
    }
    foreach ($d in @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'))) {
      if (Test-Path $d) { $n2 = @(Get-ChildItem $d -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'ryxo' }); Beat ('  ' + $tag + ' startup folder ' + $d + ': ' + $n2.Count + ' RYXO file(s)'); foreach ($f in $n2) { $found++; Beat ('  ' + $tag + ' STARTUPFILE ' + $f.FullName) } }
    }
    $t2 = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'ryxo' -or ($_.Actions | ForEach-Object { $_.Execute + ' ' + $_.Arguments }) -match 'ryxo' })
    Beat ('  ' + $tag + ' scheduled tasks naming RYXO: ' + $t2.Count)
    $found += $t2.Count
    Beat ('  ' + $tag + ' RYXO autostart entries in total: ' + $found)
    if (Test-Path $settingsPath) { foreach ($l in (Get-Content $settingsPath)) { if ($l -match 'autostart|signIn|startWith|StartWith') { Beat ('  ' + $tag + ' settings: ' + $l.Trim()) } } } else { Beat ('  ' + $tag + ' no settings file') }
    return $found
  }
  Read-All 'BEFORE' | Out-Null
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=89'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd0 + ' --nav=settings"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  settings window up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat 'done'; return }
  Start-Sleep -Seconds 12
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 800
  $null = Shot 'settings-page-before'
  $els = @(Get-MainElements)
  $tg = $els | Where-Object { $_.Name -and $_.Name -match '(?i)start ryxo when i sign in|autostart|start with windows' } | Select-Object -First 1
  Beat ('  the switch: ' + $(if ($tg) { '[' + $tg.Type + '] [' + $tg.Name + '] at ' + $tg.X + ',' + $tg.Y } else { 'not found' }))
  if (-not $tg) {
    foreach ($e in $els) { if ($e.Name -and $e.Type -match 'CheckBox|Toggle') { Beat ('    checkbox on the page: [' + $e.Name + '] at ' + $e.X + ',' + $e.Y) } }
    Beat 'done'; return
  }
  for ($i = 1; $i -le 2; $i++) {
    Beat ('  --- click ' + $i + ' on [' + $tg.Name + '] ---')
    [DS]::Click($tg.X + [int]($tg.W / 2), $tg.Y + [int]($tg.H / 2))
    Start-Sleep -Seconds 4
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Milliseconds 600
    $null = Shot ('settings-after-click-' + $i)
    $n = Read-All ('AFTER' + $i)
    Beat ('  AFTER' + $i + ' entries: ' + $n)
    $hit = @(); if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|run key' } | Select-Object -Last 6) }
    foreach ($l in $hit) { Beat ('    app log: ' + $l) }
    if ($hit.Count -eq 0) { Beat '    the app log gained no autostart line for this click' }
  }
  $runVal = ''
  $rk = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  if (Test-Path $rk) { if ((Get-Item $rk).Property -contains 'Ryxo') { $runVal = (Get-ItemProperty $rk).'Ryxo' } }
  Beat ('  the Run entry as it now reads: [' + $runVal + ']')
  if ($runVal) {
    Beat '  now running that exact command line, to see what Windows would start at sign-in'
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('start "" ' + $runVal)) -WorkingDirectory $appDir -PassThru | Out-Null
    Start-Sleep -Seconds 20
    $pids = @(App-Pids)
    Beat ('  processes after it: ' + $pids.Count + ' [' + ($pids -join ', ') + ']')
    $w = App-Window
    Beat ('  a main window is up: ' + [bool]$w + $(if ($w) { ' [' + $w.Name + '] ' + $w.X + ',' + $w.Y + ' ' + $w.W + 'x' + $w.H } else { '' }))
    $dw = @(App-Windows-List | Where-Object { $_.Title -match 'RYXO Desktop Dock' })
    Beat ('  dock windows: ' + $dw.Count)
    $null = Shot 'after-run-entry-launch'
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 25)) { Beat ('    app log: ' + $l) } }
  }
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir 'ryxo-autostart.log') -Force; Beat ('  copied the whole log to ' + (Join-Path $OutDir 'ryxo-autostart.log')) }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat 'done'
  return
}

if ($Autostart -or (Has-Mode 'autostart')) {
  Beat 'A0: the autostart path RYXO leaves on this machine, and the launch Windows would do at logon'
  Beat '  first, one ordinary run of the app, so anything it writes on a first run is in place before the search'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1200
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $awA = ''; $tA = 0
  while ($tA -lt 70 -and -not $awA) { Start-Sleep -Seconds 1; $tA++; $awA = App-Window }
  Beat ('  the app window came up after ' + $tA + ' s: ' + [bool]$awA + '; leaving it running 20 s so it can write what it writes')
  Start-Sleep -Seconds 20
  $sfA = Join-Path $env:APPDATA ('Ryxo\settings-' + $Edition + '.json')
  if (Test-Path $sfA) { Beat ('  the settings file after that run: ' + $sfA); foreach ($l in (Get-Content $sfA | Select-String -Pattern 'autostart|start' -CaseSensitive:$false)) { Beat ('    ' + $l.Line.Trim()) } } else { Beat '  no settings file after the run' }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  Beat '  now the search, with a first run behind us'
  Beat ('  installed edition file says: ' + (Edition-File))
  $found = @()
  $keys = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce','HKLM:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce')
  foreach ($k in $keys) {
    if (-not (Test-Path $k)) { Beat ('  [' + $k + '] does not exist'); continue }
    $props = Get-ItemProperty -Path $k
    $names = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })
    Beat ('  [' + $k + '] ' + $names.Count + ' value(s)')
    foreach ($n in $names) {
      if (("$($n.Name) $($n.Value)") -notmatch 'Ryxo') { continue }
      Beat ('    MATCH name [' + $n.Name + '] value [' + $n.Value + ']')
      $found += [pscustomobject]@{ kind = 'run-key'; source = $k; name = $n.Name; command = [string]$n.Value }
    }
  }
  foreach ($d in @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup'))) {
    if (-not (Test-Path $d)) { Beat ('  startup folder ' + $d + ' does not exist'); continue }
    $files = @(Get-ChildItem $d -File -ErrorAction SilentlyContinue)
    Beat ('  startup folder ' + $d + ': ' + $files.Count + ' file(s)')
    foreach ($f in $files) {
      Beat ('    file [' + $f.Name + '] ' + $f.Length + ' bytes')
      if ($f.Extension -eq '.lnk') {
        try {
          $sh = New-Object -ComObject WScript.Shell
          $ln = $sh.CreateShortcut($f.FullName)
          Beat ('      target [' + $ln.TargetPath + '] args [' + $ln.Arguments + '] wd [' + $ln.WorkingDirectory + ']')
          if (("$($f.Name) $($ln.TargetPath) $($ln.Arguments)") -notmatch 'Ryxo') {
            Beat '      this shortcut is not RYXO, so it is not counted'
            continue
          }
          $found += [pscustomobject]@{ kind = 'startup-shortcut'; source = $f.FullName; name = $f.Name; command = ('"' + $ln.TargetPath + '" ' + $ln.Arguments).Trim() }
        } catch { Beat ('      could not read the shortcut: ' + $_.Exception.Message) }
      }
    }
  }
  try {
    $tasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskName -match 'Ryxo' -or (@($_.Actions) | Where-Object { ("$($_.Execute) $($_.Arguments)") -match 'Ryxo' }) })
    Beat ('  scheduled tasks naming RYXO: ' + $tasks.Count)
    foreach ($t in $tasks) {
      Beat ('    task [' + $t.TaskPath + $t.TaskName + '] state [' + $t.State + ']')
      foreach ($a in @($t.Actions)) {
        Beat ('      execute [' + $a.Execute + '] args [' + $a.Arguments + '] wd [' + $a.WorkingDirectory + ']')
        $found += [pscustomobject]@{ kind = 'scheduled-task'; source = ($t.TaskPath + $t.TaskName); name = $t.TaskName; command = ('"' + $a.Execute + '" ' + $a.Arguments).Trim() }
      }
      foreach ($tr in @($t.Triggers)) { Beat ('      trigger [' + $tr.CimClass.CimClassName + '] enabled [' + $tr.Enabled + ']') }
    }
  } catch { Beat ('  could not read scheduled tasks: ' + $_.Exception.Message) }
  Beat ('  autostart entries found for RYXO: ' + $found.Count)
  $primary = $null
  foreach ($e in $found) {
    if ($e.kind -eq 'scheduled-task') { continue }
    if ($null -eq $primary) { $primary = $e }
  }
  if ($null -eq $primary -and $found.Count -gt 0) { $primary = $found[0] }
  if ($null -eq $primary) {
    Beat '  no autostart entry was found at all, so there is nothing to launch. That is the answer to the question.'
    Beat 'done'
    return
  }
  Beat ('  the entry that will be launched: kind [' + $primary.kind + '] name [' + $primary.name + '] command [' + $primary.command + ']')
  $exe = ''
  if ($primary.command -match '^\s*"([^"]+)"') { $exe = $matches[1] } elseif ($primary.command -match '^\s*(\S+)') { $exe = $matches[1] }
  $exe = [Environment]::ExpandEnvironmentVariables($exe)
  Beat ('  the program that entry names: [' + $exe + ']')
  Beat ('  it exists: ' + (Test-Path $exe))
  if (Test-Path $exe) {
    $fi = Get-Item $exe
    Beat ('  size ' + $fi.Length + ' bytes, last written ' + $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ', full path [' + $fi.FullName + ']')
    Beat ('  is it under the installed folder: ' + ($fi.FullName -like (Join-Path $env:LOCALAPPDATA 'Ryxo*')) + ' (installed folder is ' + (Join-Path $env:LOCALAPPDATA 'Ryxo') + ')')
    Beat ('  does the command mention a temp path: ' + ($primary.command -match '(?i)\\Temp\\|_temp|\\Downloads\\'))
  }
  foreach ($e in $found) {
    $p = ''
    if ($e.command -match '^\s*"([^"]+)"') { $p = $matches[1] } elseif ($e.command -match '^\s*(\S+)') { $p = $matches[1] }
    $p = [Environment]::ExpandEnvironmentVariables($p)
    Beat ('  path check for [' + $e.kind + ' ' + $e.name + ']: [' + $p + '] exists ' + (Test-Path $p))
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  Beat ('  nothing of RYXO is running before the launch: pids [' + ((App-Pids) -join ',') + ']')
  Beat '  A1: run that exact command line cold, the way the logon launch would, with no prior instance'
  $env:JAVA_TOOL_OPTIONS = $null
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $primary.command) -WorkingDirectory (Split-Path $exe) -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  window up ' + [bool]$aw + ' after ' + $t + ' s; pid(s) [' + ((App-Pids) -join ',') + ']')
  Start-Sleep -Seconds 6
  $ap = App-Pids
  Beat ('  process count after the launch: ' + @($ap).Count + ' pid(s) [' + ($ap -join ',') + ']')
  foreach ($p in $ap) {
    $pr = Get-Process -Id $p -ErrorAction SilentlyContinue
    if ($pr) { Beat ('    pid ' + $p + ' [' + $pr.ProcessName + '] started ' + $pr.StartTime.ToString('HH:mm:ss') + ' main window title [' + $pr.MainWindowTitle + ']') }
  }
  $titles = @()
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if (@($ap) -contains [int]$q[1]) { $titles += ('[' + $q[3] + '] ' + $q[4]) } }
  Beat ('  every top level window of the launched process: ' + ($titles -join ' | '))
  $th = 'unknown'
  $sf = Join-Path $env:APPDATA ('Ryxo\settings-' + $Edition + '.json')
  if (Test-Path $sf) { try { $th = (Get-Content $sf -Raw | ConvertFrom-Json).desktop.experience.theme } catch {} }
  Beat ('  theme in the settings file after the launch: [' + $th + ']')
  $lw = @(Layer-Windows)
  Beat ('  the layer on screen: [' + $lw[0] + '] / [' + $lw[1] + ']')
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 1
  $null = Shot ('autostart-' + $Edition)
  Beat ('  captured autostart-' + $Edition + '.png')
  Beat '  A2: run the same command line a second time, with the first instance already running'
  $before = @(App-Pids)
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $primary.command) -WorkingDirectory (Split-Path $exe) -PassThru | Out-Null
  Start-Sleep -Seconds 12
  $after = @(App-Pids)
  Beat ('  pids before the second launch [' + ($before -join ',') + '], after [' + ($after -join ',') + ']')
  Beat ('  a second instance was created: ' + ($after.Count -gt $before.Count) + ' (before ' + $before.Count + ', after ' + $after.Count + ')')
  $afterTitles = @()
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($after -contains [int]$q[1]) { $afterTitles += ('[' + $q[3] + '] ' + $q[4]) } }
  Beat ('  windows after the second launch: ' + ($afterTitles -join ' | '))
  $lw2 = @(Layer-Windows)
  Beat ('  the layer after the second launch: [' + $lw2[0] + '] / [' + $lw2[1] + ']')
  foreach ($pat in @('single instance', 'already running', 'focus', 'second instance', 'another copy')) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') } | Select-Object -Last 3) }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in $hit) { Beat ('      ' + $l) }
  }
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Beat '  this measures the launch path Windows would take at logon. It is not a logon test and not a boot test.'
  Beat 'done'
  return
}

if ([int]$HideAfter -gt 0) {
  $ha = [int]$HideAfter
  Beat ('H0: launch each theme with --hide-window-after=' + $ha + ' and shoot with the layer up and the main window hidden')
  Beat ('  the Windows wallpaper before anything starts: [' + (Wallpaper-Now) + ']')
  $records = @()
  foreach ($key in $keyList) {
    $k = $key.Trim().PadLeft(2, '0')
    $t0 = Get-Date
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
    Start-Sleep -Milliseconds 1200
    $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $k
    $argline = '"' + $cmd + '" --hide-window-after=' + $ha
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $argline) -WorkingDirectory $appDir -PassThru | Out-Null
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    $lw = @(Layer-Windows); $w = 0
    while ($w -lt 30 -and $lw[0] -eq '') { Start-Sleep -Milliseconds 500; $w++; $lw = @(Layer-Windows) }
    $waited = 0
    while ($waited -lt ($ha + 8)) { Start-Sleep -Seconds 1; $waited++ }
    $main = Get-MainWindowHwnd
    $lw2 = @(Layer-Windows)
    $ap = App-Pids
    $alive = @($ap | Where-Object { $null -ne (Get-Process -Id $_ -ErrorAction SilentlyContinue) })
    $wpNow = Wallpaper-Now
    $hash = 'none'
    if ($wpNow -and (Test-Path $wpNow)) { $hash = (Get-FileHash -Algorithm SHA256 -Path $wpNow).Hash.Substring(0, 16) }
    Beat ('  ' + $k + ': window up ' + [bool]$aw + ' after ' + $t + ' s; main window handle now ' + $main + ' (0 means hidden); app pid(s) [' + ($ap -join ',') + '] alive [' + ($alive -join ',') + ']')
    Beat ('  ' + $k + ': layer [' + $lw2[0] + '] / [' + $lw2[1] + ']; wallpaper [' + $wpNow + '] hash ' + $hash)
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Seconds 1
    $null = Shot ('theme-' + $Edition + '-' + $k)
    $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    Beat ('  ' + $k + ': captured theme-' + $Edition + '-' + $k + '.png in ' + $secs + ' s')
    $records += ($k + ' ' + $lw2[0] + ' ' + $hash + ' mainHidden=' + ($main -eq 0) + ' alive=' + ($alive.Count -gt 0) + ' secs=' + $secs)
    foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  }
  Beat '  the lines this build is being read for, over the whole log:'
  foreach ($pat in @('on screen', 'hide-window-after', 'transparency', 'see-through', 'composites', 'detached; desktop wallpaper is', 'closing the window ends the app', 'close request', 'was not found yet')) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') }) }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in ($hit | Select-Object -Last 3)) { Beat ('      ' + $l) }
  }
  Beat '  the records:'
  foreach ($r in $records) { Beat ('    ' + $r) }
  if (Test-Path $appLog) {
    Beat ('  the last 80 lines of the app log ' + $appLog + ', as it stands:')
    foreach ($l in (Get-Content $appLog | Select-Object -Last 80)) { Beat ('      ' + $l) }
  }
  Beat 'done'
  return
}

if ($MinimizeShot) {
  Add-Type -Namespace RyxoProof -Name WinShow -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
'@ -ErrorAction SilentlyContinue
  Beat 'N0: minimise the main window instead of closing it, and shoot while the layer is up'
  foreach ($key in $keyList) {
    $k = $key.Trim().PadLeft(2, '0')
    $null = Start-Theme $k
    $aw = ''; $t = 0
    while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
    Beat ('  theme ' + $k + ': the app window is up after ' + $t + ' s: ' + [bool]$aw)
    $lw = @(Layer-Windows); $w = 0
    while ($w -lt 30 -and $lw[0] -eq '') { Start-Sleep -Milliseconds 500; $w++; $lw = @(Layer-Windows) }
    Beat ('  theme ' + $k + ': the layer as soon as it is seen: dock [' + $lw[0] + '] widgets [' + $lw[1] + '], wallpaper [' + (Wallpaper-Now) + ']')
    $h = Get-MainWindowHwnd
    if ($h -ne 0) { $null = [RyxoProof.WinShow]::ShowWindow([IntPtr]$h, 6); Beat ('  theme ' + $k + ': minimised the main window hwnd ' + $h + ' (ShowWindow SW_MINIMIZE), visible now: ' + [RyxoProof.WinShow]::IsWindowVisible([IntPtr]$h)) }
    else { Beat ('  theme ' + $k + ': there was no main window to minimise') }
    Start-Sleep -Seconds 3
    $lw2 = @(Layer-Windows)
    Beat ('  theme ' + $k + ': the layer 3 s after the minimise: dock [' + $lw2[0] + '] widgets [' + $lw2[1] + ']')
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Seconds 1
    $lw3 = @(Layer-Windows)
    Beat ('  theme ' + $k + ': the layer at the moment of the shot: dock [' + $lw3[0] + '] widgets [' + $lw3[1] + ']')
    $null = Shot ('minimised-' + $k)
    Beat ('  captured minimised-' + $k + '.png')
    if (Test-Path $appLog) {
      $tail = @(Get-Content $appLog -Tail 25)
      Beat '  the app log tail at the shot:'
      foreach ($l in $tail) { Beat ('    ' + $l) }
      foreach ($pat in @('detached; desktop wallpaper is', 'appeared late and was placed', 'was not found yet')) {
        $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') })
        Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s) so far')
      }
    }
  }
  Beat 'done'
  return
}

if ($MarkerScan) {
  Beat 'M0: the files the app keeps, and every string in its jar that names a marker'
  Beat ('  files under ' + $appDir + ':')
  foreach ($f in @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
    Beat ('    ' + $f.FullName.Substring($appDir.Length) + '  ' + $f.Length + ' bytes  ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
  }
  Beat ('  files under ' + $cfg + ':')
  foreach ($f in @(Get-ChildItem $cfg -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
    Beat ('    ' + $f.FullName.Substring($cfg.Length) + '  ' + $f.Length + ' bytes  ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
  }
  foreach ($jar in @(Get-ChildItem $appDir -Recurse -File -Filter '*.jar' -ErrorAction SilentlyContinue)) {
    Beat ('  scanning ' + $jar.Name + ' (' + $jar.Length + ' bytes) for marker and safe-mode strings')
    try {
      Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
      $found = @{}
      $zip = [System.IO.Compression.ZipFile]::OpenRead($jar.FullName)
      $scanned = 0
      foreach ($entry in $zip.Entries) {
        if ($entry.FullName -notmatch '\.(class|properties|json|txt|xml|conf|cfg)$') { continue }
        if ($entry.Length -gt 4000000) { continue }
        $scanned = $scanned + 1
        try {
          $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::Latin1)
          $txt = $sr.ReadToEnd(); $sr.Close()
        } catch { continue }
        foreach ($m in [regex]::Matches($txt, '[A-Za-z0-9_./\\-]{0,40}marker[A-Za-z0-9_./\\-]{0,40}', 'IgnoreCase')) { $found[$m.Value + '  <- ' + $entry.FullName] = 1 }
        foreach ($m in [regex]::Matches($txt, 'safeMode[A-Za-z0-9_]{0,30}', 'IgnoreCase')) { $found[$m.Value + '  <- ' + $entry.FullName] = 1 }
        foreach ($m in [regex]::Matches($txt, 'safe[-_. ]mode[A-Za-z0-9_. -]{0,40}', 'IgnoreCase')) { $found[$m.Value + '  <- ' + $entry.FullName] = 1 }
      }
      $zip.Dispose()
      Beat ('    entries scanned inside the jar: ' + $scanned)
      Beat ('    distinct marker and safe-mode strings: ' + $found.Count)
      foreach ($h in ($found.Keys | Sort-Object | Select-Object -First 80)) { Beat ('      ' + $h) }
    } catch { Beat ('    the jar could not be read: ' + $_.Exception.Message) }
  }
  Beat 'done'
  return
}

if ($ThemeChange -ne '') {
  $target = $ThemeChange.Trim().PadLeft(2, '0')
  $from = (@($keyList)[0]).Trim().PadLeft(2, '0')
  Beat ('X0: change the theme on the running app, from ' + $from + ' to ' + $target + ', from the Themes grid')
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Milliseconds 1500
  $env:JAVA_TOOL_OPTIONS = '-Ddsx.desktopTheme=' + $from
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '" --nav=themes')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  the app window is up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) { Beat '  no window, stopping'; Beat 'done'; return }
  $lw = @(Layer-Windows); $w = 0
  while ($w -lt 40 -and $lw[0] -eq '') { Start-Sleep -Seconds 1; $w++; $lw = @(Layer-Windows) }
  $wp0 = Wallpaper-Now
  $h0 = 'none'; if ($wp0 -and (Test-Path $wp0)) { $h0 = (Get-FileHash -Algorithm SHA256 -Path $wp0).Hash.Substring(0, 16) }
  Beat ('  the layer before the change: dock [' + $lw[0] + '] widgets [' + $lw[1] + '], wallpaper [' + $wp0 + '] hash ' + $h0)
  Start-Sleep -Seconds 6
  $openBtn = $null
  foreach ($e in @(Get-MainElements)) { if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq 'Change theme')) { $openBtn = $e; break } }
  if ($null -ne $openBtn) {
    Beat ('  clicking the Change theme button at ' + $openBtn.X + ',' + $openBtn.Y + ' ' + $openBtn.W + 'x' + $openBtn.H + ' to open the grid')
    [DS]::Click($openBtn.X + [int]($openBtn.W / 2), $openBtn.Y + [int]($openBtn.H / 2))
    Start-Sleep -Seconds 4
  } else { Beat '  there is no button named Change theme on this page' }
  Beat '  every named element the Themes page exposes right now, in reading order:'
  $els0 = @(Get-MainElements)
  Beat ('    elements: ' + $els0.Count)
  foreach ($e in ($els0 | Sort-Object Y, X | Select-Object -First 60)) {
    Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name))
  }
  $card = $null
  for ($i = 0; $i -lt 150 -and ($null -eq $card); $i++) {
    foreach ($e in @(Get-MainElements)) {
      if (-not $e.Name) { continue }
      $nm = $e.Name.Trim()
      $isCard = ($nm -match ('^' + [int]$target + '\.')) -or ($nm -match ('^' + [int]$target + '\b')) -or ($nm -match ('#' + [int]$target + '\b')) -or ($nm -match ('\b' + [int]$target + '\.\s'))
      if ($isCard -and $e.Y -gt 60 -and (($e.Y + $e.H) -lt 700) -and $e.W -gt 40) { $card = $e; break }
    }
    if (($i % 10) -eq 0) { $nums = @(@(Get-MainElements) | Where-Object { $_.Name -and ($_.Name -match '^\s*\d{1,3}\.') } | ForEach-Object { [regex]::Match($_.Name, '^\s*(\d{1,3})').Groups[1].Value }); Beat ('    scroll ' + $i + ': numbered cards on screen now: ' + (($nums | Select-Object -First 8) -join ',')) }
    if ($null -eq $card) { [DS]::WheelOne(700, 420, -1); Start-Sleep -Milliseconds 800 }
  }
  $invoked = $false
  if ($null -eq $card) {
    $inv = Invoke-Element -regex ('^\s*' + [int]$target + '\.')
    if ($inv) {
      Beat ('  the card for ' + $target + ' never came on screen, so it was invoked through its accessibility action: [' + $inv + ']')
      $invoked = $true
    } else {
      Beat ('  the card for ' + $target + ' was not on screen and could not be invoked, so no change was made')
      Beat 'done'
      return
    }
  }
  if (-not $invoked) {
    Beat ('  the card: [' + (Clean-Name $card.Name) + '] at ' + $card.X + ',' + $card.Y + ' ' + $card.W + 'x' + $card.H + ', clicking its centre')
    [DS]::Click($card.X + [int]($card.W / 2), $card.Y + [int]($card.H / 2))
  }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  $t0 = Get-Date
  $lwA = @(Layer-Windows)
  $null = Shot ('theme-change-' + $from + '-to-' + $target + '-t0')
  Beat ('  shot at +' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 2) + ' s after the click: dock [' + $lwA[0] + '] widgets [' + $lwA[1] + ']')
  Start-Sleep -Milliseconds 500
  $lwB = @(Layer-Windows)
  $null = Shot ('theme-change-' + $from + '-to-' + $target + '-t05')
  Beat ('  shot at +' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 2) + ' s after the click: dock [' + $lwB[0] + '] widgets [' + $lwB[1] + ']')
  Start-Sleep -Seconds 10
  $lw2 = @(Layer-Windows)
  $wp1 = Wallpaper-Now
  $h1 = 'none'; if ($wp1 -and (Test-Path $wp1)) { $h1 = (Get-FileHash -Algorithm SHA256 -Path $wp1).Hash.Substring(0, 16) }
  Beat ('  10 s after the click: app pid(s) [' + ((App-Pids) -join ',') + ']; dock [' + $lw2[0] + '] widgets [' + $lw2[1] + ']')
  Beat ('  the wallpaper after the change: [' + $wp1 + '] hash ' + $h1 + ' (before: hash ' + $h0 + ')')
  Beat ('  same dock hwnd as before: ' + (($lw2[0].Split(' ')[0]) -eq ($lw[0].Split(' ')[0])) + '; same widget hwnd as before: ' + (($lw2[1].Split(' ')[0]) -eq ($lw[1].Split(' ')[0])))
  Beat '  the lines this build is being read for, counted over the whole log:'
  foreach ($pat in @('applied to the running layer in place', 'no window was closed', 'detached; desktop wallpaper is', 'RYXO Desktop Widgets shown', 'has no native window after 2000 ms', 'shown again, showing=')) {
    $hit = @()
    if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') }) }
    Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
    foreach ($l in ($hit | Select-Object -Last 4)) { Beat ('      ' + $l) }
  }
  if (Test-Path $appLog) {
    $lastW = @(Get-Content $appLog | Where-Object { $_ -match 'for the widgets' }) | Select-Object -Last 1
    if ($lastW) { Beat ('  the widget rectangle the app own log computed last: ' + $lastW.Trim()) }
  }
  Beat '  the app log tail, unedited:'
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 40)) { Beat ('    ' + $l) } }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 1
  $null = Shot ('theme-change-' + $from + '-to-' + $target)
  Beat ('  captured theme-change-' + $from + '-to-' + $target + '.png')

  # The desktop itself, with the theme applied from the grid and the app window taken out of the way: this is the
  # picture the roadmap asks for - the real Windows desktop, its own icons, with the theme's wallpaper behind them.
  Add-Type -Namespace RyxoProof -Name WinShow -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
'@ -ErrorAction SilentlyContinue
  Beat 'Y0: the real desktop with the theme on it, the app window taken out of the way'
  $hMain = Get-MainWindowHwnd
  Beat ('  the main window handle: ' + $hMain)
  if ($hMain -ne 0) {
    $null = [RyxoProof.WinShow]::ShowWindow([IntPtr]$hMain, 6)
    Start-Sleep -Seconds 2
    Beat ('  minimised with SW_MINIMIZE; the main window reports visible now: ' + [RyxoProof.WinShow]::IsWindowVisible([IntPtr]$hMain))
  }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 2
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo') { Beat ('    a RYXO window still on screen: hwnd ' + $q[0] + ' class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4] + ' visible ' + $q[5]) } }
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $lvCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ClassNameProperty, 'SysListView32')
    $lv = $rootEl.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $lvCond)
    if ($lv) {
      $items = @($lv.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition))
      Beat ('  desktop icon items read from the shell list view: ' + $items.Count)
      $names = @()
      foreach ($it in $items) { try { if ($it.Current.Name) { $names = $names + $it.Current.Name } } catch { } }
      if ($names.Count -gt 0) { Beat ('    the icons on the desktop: ' + (($names | Select-Object -First 12) -join ', ')) }
    } else { Beat '  no shell list view was found for the desktop icons' }
  } catch { Beat ('  the desktop icons could not be read: ' + $_.Exception.Message) }
  $wpM = Wallpaper-Now
  $hM = 'none'; if ($wpM -and (Test-Path $wpM)) { $hM = (Get-FileHash -Algorithm SHA256 -Path $wpM).Hash.Substring(0, 16) }
  Beat ('  the Windows wallpaper at the minimised shot: [' + $wpM + '] hash ' + $hM)
  $null = Shot ('desktop-theme-' + $target + '-minimised')
  Beat ('  captured desktop-theme-' + $target + '-minimised.png')
  Beat 'Y1: then close the app window and shoot again, to see whether the layer stays without it'
  $null = Close-MainWindow
  Start-Sleep -Seconds 4
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo') { Beat ('    a RYXO window after the close: hwnd ' + $q[0] + ' class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4] + ' visible ' + $q[5]) } }
  $wpC = Wallpaper-Now
  $hC = 'none'; if ($wpC -and (Test-Path $wpC)) { $hC = (Get-FileHash -Algorithm SHA256 -Path $wpC).Hash.Substring(0, 16) }
  Beat ('  the Windows wallpaper after the close: [' + $wpC + '] hash ' + $hC + ' (minimised hash ' + $hM + ', before the change ' + $h0 + ')')
  $null = Shot ('desktop-theme-' + $target + '-closed')
  Beat ('  captured desktop-theme-' + $target + '-closed.png')
  Beat 'done'
  return
}

$records = @()
foreach ($key in $keyList) {
  $t0 = Get-Date
  if ($key -notmatch '^\d{1,3}$') {
    Beat ('  the key [' + $key + '] is not a theme number, so this is a harness fault and nothing was launched for it')
    $records += ($key + ' HARNESS FAULT not a theme number')
    continue
  }
  $k = $key.Trim().PadLeft(2, '0')
  $null = Start-Theme $k
  $aw = ''; $t = 0
  while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('    the app window is up after ' + $t + ' s: ' + [bool]$aw)
  if (-not $aw) {
    Beat ('  ' + $k + ': NOT CAPTURED, no window came up in ' + $t + ' s')
    Beat ('    the app log at ' + $appLog + ' exists: ' + (Test-Path $appLog))
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 15)) { Beat ('    app log: ' + $l) } }
    foreach ($f in [DS]::Windows()) {
      $q = $f.Split('|')
      if ($q[3] -match 'Ryxo' -and $q[2] -eq '#32770') { Beat ('    a launcher box is on screen: class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4]) }
    }
    Beat ('    what JAVA_TOOL_OPTIONS held for this key: [' + $env:JAVA_TOOL_OPTIONS + ']')
    $records += ($k + ' NOT CAPTURED no window')
    continue
  }
  $want = Join-Path $wpDir ($k + '.jpg')
  $ok = $false; $w = 0; $hasFile = $false
  while ($w -lt 40) {
    Start-Sleep -Seconds 1; $w++
    if (-not $hasFile) { $hasFile = (Test-Path $want) }
    $now = Wallpaper-Now
    $lw = @(Layer-Windows)
    $layerUp = ($lw[0] -ne '')
    if ($layerUp -and $hasFile -and $now -eq $want) { $ok = $true; break }
    if ($layerUp -and (-not $hasFile) -and $w -ge 8) { $ok = $true; break }
  }
  $wpNow = Wallpaper-Now
  $hash = 'none'
  if ($wpNow -and (Test-Path $wpNow)) { $hash = (Get-FileHash -Algorithm SHA256 -Path $wpNow).Hash.Substring(0, 16) }
  $lw = @(Layer-Windows)
  if (-not $ok) { Beat ('  ' + $k + ': NOT CAPTURED after ' + $w + ' s, wallpaper [' + $wpNow + '], dock [' + $lw[0] + '], widgets [' + $lw[1] + ']'); $records += ($k + ' NOT CAPTURED ' + $wpNow); continue }
  $closed = Close-MainWindow
  if ($Watch) {
    $tc = Get-Date
    $watchWidgets = @()
    $watchDocks = @()
    foreach ($at in @(1, 3, 6)) {
      while (((Get-Date) - $tc).TotalSeconds -lt $at) { Start-Sleep -Milliseconds 200 }
      $lw = @(Layer-Windows)
      $ap = App-Pids
      $titles = @()
      $wl = [DS]::Windows()
      foreach ($f in $wl) {
        $q = $f.Split('|')
        if ($ap -contains [int]$q[1]) { $titles = $titles + ($q[3] + ' (' + $q[2] + ') ' + $q[4]) }
      }
      $alive = @($ap | Where-Object { $null -ne (Get-Process -Id $_ -ErrorAction SilentlyContinue) })
      $watchWidgets = $watchWidgets + ([string]$lw[1])
      $watchDocks = $watchDocks + ([string]$lw[0])
      Beat ('  +' + $at + ' s after the close: app pid(s) [' + ($ap -join ',') + '], still running [' + ($alive -join ',') + ']; dock [' + $lw[0] + '] widgets [' + $lw[1] + ']; ' + $titles.Count + ' window(s) of the app: ' + ($titles -join ' | '))
    }
    $wh = @($watchWidgets | ForEach-Object { if ($_ -ne '') { ($_ -split ' ')[0] } else { '' } })
    $sameHwnd = (($wh | Select-Object -Unique).Count -eq 1) -and ($wh[0] -ne '')
    $allPresent = (@($wh | Where-Object { $_ -ne '' }).Count -eq 3)
    $dh = @($watchDocks | ForEach-Object { if ($_ -ne '') { ($_ -split ' ')[0] } else { '' } })
    $dockSame = (($dh | Select-Object -Unique).Count -eq 1) -and ($dh[0] -ne '')
    $dockPresent = (@($dh | Where-Object { $_ -ne '' }).Count -eq 3)
    Beat ('  the widget window across the three reads: ' + ($wh -join ' / ') + ' - present in ' + @($wh | Where-Object { $_ -ne '' }).Count + ' of 3, same hwnd in all three: ' + $sameHwnd)
    Beat ('  the dock window across the three reads: ' + ($dh -join ' / ') + ' - present in ' + @($dh | Where-Object { $_ -ne '' }).Count + ' of 3, same hwnd in all three: ' + $dockSame)
    if ($allPresent -and $sameHwnd) { Beat '  WATCH VERDICT: a window titled RYXO Desktop Widgets was there at 1, 3 and 6 s and it was the same window each time' }
    elseif ($dockPresent -and $dockSame) { Beat '  WATCH VERDICT: no window titled RYXO Desktop Widgets exists in this build; the layer window (RYXO Desktop Dock) was there at 1, 3 and 6 s and it was the same window each time - the cards are drawn by it, so the picture decides' }
    else { Beat '  WATCH VERDICT: the layer window was NOT there, or not the same window, at 1, 3 and 6 s' }
    Beat '  the Windows event log, Application, errors and criticals in the last 10 minutes:'
    try {
      $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-10); Level = 1, 2 } -ErrorAction Stop)
      Beat ('    entries: ' + $ev.Count)
      foreach ($e in ($ev | Select-Object -First 10)) { Beat ('    ' + $e.TimeCreated.ToString('HH:mm:ss') + ' [' + $e.ProviderName + '] id ' + $e.Id + ' ' + (($e.Message -split "`n")[0])) }
    } catch { Beat ('    the event log could not be read: ' + $_.Exception.Message) }
    if (Test-Path $appLog) {
      $lastW = @(Get-Content $appLog | Where-Object { $_ -match 'for the widgets' }) | Select-Object -Last 1
      if ($lastW) {
        $mm = [regex]::Match($lastW, 'window (\d+)x(\d+) at desktop (\d+),(\d+) for the widgets')
        if ($mm.Success) { Beat ('  the widget rectangle the app own log computed for this theme: ' + $mm.Groups[1].Value + 'x' + $mm.Groups[2].Value + ' at ' + $mm.Groups[3].Value + ',' + $mm.Groups[4].Value + '   (log line: ' + $lastW.Trim() + ')') }
      }
      $lastD = @(Get-Content $appLog | Where-Object { $_ -match 'for the dock' }) | Select-Object -Last 1
      if ($lastD) {
        $md = [regex]::Match($lastD, 'window (\d+)x(\d+) at desktop (\d+),(\d+) for the dock')
        if ($md.Success) { Beat ('  the dock rectangle the app own log computed for this theme: ' + $md.Groups[1].Value + 'x' + $md.Groups[2].Value + ' at ' + $md.Groups[3].Value + ',' + $md.Groups[4].Value) }
      }
    }
    Beat '  the lines this build is being read for, counted over the whole log:'
    foreach ($pat in @('could not be built', 'has no native window after 2000 ms', 'shown again, showing=', 'applied to the running layer in place', 'detached; desktop wallpaper is', 'RYXO Desktop Widgets shown', 'widget surface window was not found yet')) {
      $hit = @()
      if (Test-Path $appLog) { $hit = @(Get-Content $appLog | Where-Object { $_ -like ('*' + $pat + '*') }) }
      Beat ('    [' + $pat + '] ' + $hit.Count + ' line(s)')
      foreach ($l in ($hit | Select-Object -Last 3)) { Beat ('      ' + $l) }
    }
    Beat '  the app log from the close onwards, unedited:'
    if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog -Tail 60)) { Beat ('    ' + $l) } } else { Beat '    there is no app log' }
    $tray = @(Get-TrayIcon)
    if ($tray.Count -gt 0) {
      Beat ('  the tray icon named for Ryxo: ' + $tray[0].Name + ' at ' + $tray[0].X + ',' + $tray[0].Y + ' ' + $tray[0].W + 'x' + $tray[0].H)
      [DS]::RightClickAt($tray[0].X + [int]($tray[0].W / 2), $tray[0].Y + [int]($tray[0].H / 2))
      Start-Sleep -Seconds 2
      $ap = App-Pids
      $menu = $null
      $menu = Find-App-Menu -ap $ap
      if ($menu -eq $null) { Beat '  the right-click opened no menu owned by the app' }
      else {
        Beat ('  the menu window: hwnd ' + $menu[0] + ' pid ' + $menu[1] + ' rect ' + $menu[4])
        $items = @()
        try {
          $mw = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr][int64]$menu[0])
          foreach ($el in $mw.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            $nm = $el.Current.Name; $r = $el.Current.BoundingRectangle
            if ($nm) { $items = $items + [pscustomobject]@{ Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }; Beat ('    menu item [' + $nm + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height) }
          }
        } catch { Beat ('  the menu could not be read: ' + $_.Exception.Message) }
        $open = @($items | Where-Object { $_.Name -match '(?i)open' }) | Select-Object -First 1
        if ($open) {
          Beat ('  clicking [' + $open.Name + '] to bring the window back from the tray')
          [DS]::LeftClickAt($open.X + [int]($open.W / 2), $open.Y + [int]($open.H / 2))
          Start-Sleep -Seconds 3
          $lw = @(Layer-Windows)
          Beat ('  3 s after Open RYXO: dock [' + $lw[0] + '] widgets [' + $lw[1] + ']; the main window: [' + (App-Window) + ']')
        } else { Beat '  no menu item named for Open was found' }
      }
    } else { Beat '  no tray icon named for Ryxo was found, so the reopen step could not run' }
  }
  Dismiss-Boxes
  Dismiss-OSDialogs
  Hide-RunnerConsole
  All-Windows-With-Process
  Start-Sleep -Seconds 2
  $mainLeft = ((Get-MainWindowHwnd) -eq 0)
  $shot = 'theme-' + $Edition + '-' + $k + '.png'
  Shot $shot
  Show-RunnerConsole
  $lw = @(Layer-Windows)
  $layer = 'no'
  if ($lw[0] -ne '' -or $lw[1] -ne '') { $layer = 'yes' }
  if (-not $mainLeft) { Beat ('  WARNING: the app window was still on screen when ' + $k + ' was captured') }
  if ($layer -eq 'no') { Beat ('  WARNING: ' + $k + ' was captured with no layer window') }
  $el = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  Beat ('  ' + $k + ': captured ' + $shot + ' in ' + $el + ' s; wallpaper [' + $wpNow + '] hash ' + $hash + '; dock [' + $lw[0] + ']; widgets [' + $lw[1] + ']')
  $records += ($k + ' CAPTURED ' + $shot + ' wp=' + $wpNow + ' hash=' + $hash + ' wpfile=' + $hasFile + ' layer=' + $layer + ' mainclosed=' + $mainLeft + ' dock[' + $lw[0] + '] widgets[' + $lw[1] + '] secs=' + $el)
}
if ($TrayExit) {
  Beat "X1: exit the app through the tray menu, so the exit is the application own exit and not a kill"
  $tray = @(Get-TrayIcon)
  if ($tray.Count -eq 0) {
    Beat '  no element named for Ryxo is exposed inside the notification area, so the tray is driven from the keyboard: Win+B, arrow keys until the focused icon is Ryxo, then Shift+F10'
    Press-Combo @([byte]0x5B) ([byte]0x42)
    Start-Sleep -Milliseconds 800
    $hit = $false
    for ($i = 0; $i -lt 30; $i++) {
      $nm = Focused-Name
      Beat ('    focused in the notification area: [' + $nm + ']')
      if ($nm -match '(?i)ryxo') { $hit = $true; break }
      Press-Key ([byte]0x25)
    }
    if (-not $hit) { Beat '  the keyboard walk never reached the Ryxo icon' }
    else {
      Press-Combo @([byte]0x10) ([byte]0x79)
      Start-Sleep -Seconds 2
      All-Windows-With-Process
      $ap = App-Pids
      $menu = Find-App-Menu -ap $ap
      if ($menu -eq $null) { Beat '  Shift+F10 opened no menu owned by the app' }
      else {
        Beat ('  the menu is up: hwnd ' + $menu[0] + ' pid ' + $menu[1] + ' rect ' + $menu[4])
        $items = @()
        try {
          $mw = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr][int64]$menu[0])
          foreach ($el in $mw.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            $nm2 = $el.Current.Name; $r = $el.Current.BoundingRectangle
            if ($nm2) { $items = $items + [pscustomobject]@{ Name = $nm2; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }; Beat ('    menu item [' + $nm2 + ']') }
          }
        } catch { Beat ('  the menu could not be read: ' + $_.Exception.Message) }
        $ex = @($items | Where-Object { $_.Name -match '(?i)^\s*(exit|quit|close ryxo)' }) | Select-Object -First 1
        if ($ex) {
          Beat ('  clicking [' + $ex.Name + ']')
          [DS]::LeftClickAt($ex.X + [int]($ex.W / 2), $ex.Y + [int]($ex.H / 2))
          for ($i = 0; $i -lt 20; $i++) { Start-Sleep -Seconds 1; if (@(App-Pids).Count -eq 0) { Beat ('  the app process was gone after ' + ($i + 1) + ' s'); break } }
        } else { Beat '  the menu was up but no item was named for Exit' }
      }
    }
  }
  else {
    Beat ('  the tray icon: ' + $tray[0].Name + ' at ' + $tray[0].X + ',' + $tray[0].Y + ' ' + $tray[0].W + 'x' + $tray[0].H)
    [DS]::RightClickAt($tray[0].X + [int]($tray[0].W / 2), $tray[0].Y + [int]($tray[0].H / 2))
    Start-Sleep -Seconds 2
    $ap = App-Pids
    $menu = $null
    $menu = Find-App-Menu -ap $ap
    All-Windows-With-Process
    if ($menu -eq $null) { Beat '  the right-click opened no menu owned by the app, so no tray exit could be done' }
    else {
      $items = @()
      try {
        $mw = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr][int64]$menu[0])
        foreach ($el in $mw.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = $el.Current.Name; $r = $el.Current.BoundingRectangle
          if ($nm) { $items = $items + [pscustomobject]@{ Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }; Beat ('    menu item [' + $nm + ']') }
        }
      } catch { Beat ('  the menu could not be read: ' + $_.Exception.Message) }
      $ex = @($items | Where-Object { $_.Name -match '(?i)^\s*(exit|quit|close ryxo)' }) | Select-Object -First 1
      if ($ex) {
        Beat ('  clicking [' + $ex.Name + ']')
        [DS]::LeftClickAt($ex.X + [int]($ex.W / 2), $ex.Y + [int]($ex.H / 2))
        $gone = $false
        for ($i = 0; $i -lt 20; $i++) { Start-Sleep -Seconds 1; if (@(App-Pids).Count -eq 0) { $gone = $true; Beat ('  the app process was gone after ' + ($i + 1) + ' s'); break } }
        if (-not $gone) { Beat '  the app process was still running 20 s after the tray exit' }
      } else { Beat '  no menu item named for Exit was found' }
    }
  }
  $sf = Join-Path $cfg ('settings-' + $Edition + '.json')
  Beat ('  the settings file after the tray exit: ' + $sf + ' exists ' + (Test-Path $sf))
  if (Test-Path $sf) { foreach ($l in @(Get-Content $sf)) { Beat ('    ' + $l) } }
  Beat '  every line of the app log that mentions safe mode:'
  if (Test-Path $appLog) {
    $sm = @(Get-Content $appLog | Where-Object { $_ -match '(?i)safe.?mode' })
    Beat ('    lines matching safe mode: ' + $sm.Count)
    foreach ($l in $sm) { Beat ('    ' + $l) }
    Beat '  the last 40 lines of the app log:'
    foreach ($l in @(Get-Content $appLog -Tail 40)) { Beat ('    ' + $l) }
  } else { Beat '    there is no app log' }
}
$rec = Join-Path $OutDir ('capture-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value $records
Beat ('  record written: ' + $rec)
Beat 'done'
