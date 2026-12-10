<#
Which call actually pushes a desktop theme onto the Windows desktop.

Install the edition, read the wallpaper and the app settings before anything starts, launch the app with nothing set,
dump every named element the Desktop page exposes, open the DESKTOP EXPERIENCE combo box and list its items, then relaunch
with -Ddsx.deskTheme set to a desktop theme that is not the first one, read the wallpaper again, press the Apply button of
that card, and read the wallpaper and the app log a third time. The screen is captured with the app window hidden, so the
wallpaper itself is what the picture shows.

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
  [string]$Screen = '1920x1080'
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


function Settings-Dump([string]$tag) {
  Beat ('  ' + $tag + ': the app settings on disk')
  $files = @()
  if (Test-Path $cfg) {
    $files = @(Get-ChildItem $cfg -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -lt 400000 -and $_.Extension -match '^\.(json|properties|conf|txt)$' } | Sort-Object Length | Select-Object -First 6)
  }
  if ($files.Count -eq 0) { Beat '    no settings file under the app config folder'; return }
  foreach ($f in $files) {
    Beat ('    file: ' + $f.FullName + ' (' + $f.Length + ' bytes, written ' + $f.LastWriteTime.ToString('HH:mm:ss') + ')')
    foreach ($l in @(Get-Content $f.FullName -ErrorAction SilentlyContinue | Select-Object -First 80)) { Beat ('      ' + (Clean-Name $l)) }
  }
}

function Wallpaper-Folder([string]$tag) {
  if (Test-Path $wpDir) {
    Beat ('  ' + $tag + ': the app wallpaper folder holds ' + @(Get-ChildItem $wpDir -File).Count + ' files')
    foreach ($f in @(Get-ChildItem $wpDir -File | Sort-Object LastWriteTime -Descending | Select-Object -First 4)) { Beat ('    ' + $f.Name + ' ' + $f.Length + ' bytes ' + $f.LastWriteTime.ToString('HH:mm:ss')) }
  } else { Beat ('  ' + $tag + ': there is no app wallpaper folder') }
}

function Launch-App([string]$prop, [string]$nav) {
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
  if ($prop) { $env:JAVA_TOOL_OPTIONS = $prop } else { Remove-Item Env:\JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue }
  $line = '"' + $cmd + '"'
  if ($nav) { $line = $line + ' ' + $nav }
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $line) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 60 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('    the app window is up after ' + $t + ' s: ' + [bool]$aw + ' (JAVA_TOOL_OPTIONS [' + $env:JAVA_TOOL_OPTIONS + '])')
  if ($aw) { Start-Sleep -Seconds 8 }
  return [bool]$aw
}

function Log-Tail([string]$pattern, [int]$n) {
  if (-not (Test-Path $appLog)) { Beat '    there is no app log'; return }
  $m = @(Get-Content $appLog | Where-Object { $_ -match $pattern })
  Beat ('    app log lines matching /' + $pattern + '/: ' + $m.Count)
  foreach ($l in @($m | Select-Object -Last $n)) { Beat ('      ' + $l) }
}

Beat 'P0: the Windows wallpaper before the app is started at all'
Wallpaper-Read | Out-Null
$wpDir = Join-Path $env:APPDATA 'Ryxo\wallpapers'
Wallpaper-Folder 'P0'
Settings-Dump 'P0b'

Beat 'P1: first launch, nothing set on the command line'
if (-not (Launch-App '' '--nav=desktop')) { Beat '  no window came up, stopping here'; Beat 'done'; return }
Beat 'P1a: the Desktop page, every named element it exposes, in reading order (images left out)'
$els = @(Get-Elements)
Beat ('    elements: ' + $els.Count)
foreach ($e in ($els | Sort-Object Y, X)) {
  $t = $e.Type -replace 'ControlType\.', ''
  if ($t -eq 'Image') { continue }
  Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t + ' [' + (Clean-Name $e.Name) + ']')
}
$pick = ''
$cb = @($els | Where-Object { $_.Type -match 'ComboBox' }) | Select-Object -First 1
if ($cb) {
  Beat ('P1b: the combo box is ' + $cb.W + 'x' + $cb.H + ' at ' + $cb.X + ',' + $cb.Y + ', reading [' + (Clean-Name $cb.Name) + ']; opening it')
  [DS]::Click($cb.X + [int]($cb.W / 2), $cb.Y + [int]($cb.H / 2))
  Start-Sleep -Seconds 3
  $els2 = @(Get-Elements)
  $items = @($els2 | Where-Object { $_.Type -match 'ListItem|ComboBoxItem' } | Sort-Object Y, X)
  Beat ('    items in the open list: ' + $items.Count)
  foreach ($i in $items) { Beat ('      item [' + (Clean-Name $i.Name) + '] at ' + $i.X + ',' + $i.Y) }
  $keys = @($items | ForEach-Object { ($_.Name -split '\s+')[0] } | Where-Object { $_ -match '^\d{2}$' } | Sort-Object -Unique)
  Beat ('    the keys in that list: ' + ($keys -join ', '))
  if ($keys.Count -ge 2) { $pick = $keys[1] } elseif ($keys.Count -eq 1) { $pick = $keys[0] }
  Beat ('    the key this run uses next: [' + $pick + ']')
  [DS]::Click($cb.X + [int]($cb.W / 2), $cb.Y + [int]($cb.H / 2))
  Start-Sleep -Seconds 1
} else { Beat 'P1b: there is no combo box on the Desktop page' }
Settings-Dump 'P1c'
Beat 'P1d: the wallpaper while the app is up, nothing applied in this session'
Wallpaper-Read | Out-Null
Wallpaper-Folder 'P1d'

if ($pick) {
  Beat ('P2: second launch with -Ddsx.deskTheme=' + $pick)
  if (-not (Launch-App ('-Ddsx.deskTheme=' + $pick) '--nav=desktop')) { Beat '  no window came up, stopping here'; Beat 'done'; return }
  Beat 'P2a: the wallpaper right after the app is up, before any button is pressed'
  Wallpaper-Read | Out-Null
  Wallpaper-Folder 'P2a'
  Log-Tail '(?i)wallpaper|desktop layer|desktop theme' 12
  Beat 'P2b: the Desktop page elements, and which Apply buttons it has'
  $els3 = @(Get-Elements)
  $cb2 = @($els3 | Where-Object { $_.Type -match 'ComboBox' }) | Select-Object -First 1
  if ($cb2) { Beat ('    the combo box now reads [' + (Clean-Name $cb2.Name) + ']') }
  foreach ($b in @($els3 | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name -match '(?i)apply' } | Sort-Object Y, X)) {
    Beat ('    apply button [' + (Clean-Name $b.Name) + '] ' + $b.W + 'x' + $b.H + ' at ' + $b.X + ',' + $b.Y)
  }
  $ap = $null
  if ($cb2) {
    $below = @($els3 | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Apply this theme' -and $_.Y -ge ($cb2.Y - 40) } | Sort-Object Y, X)
    if ($below.Count -gt 0) { $ap = $below[0] }
  }
  if (-not $ap) { $ap = @($els3 | Where-Object { $_.Type -match 'Button' -and $_.Name -and $_.Name.Trim() -eq 'Apply this theme' } | Sort-Object Y, X) | Select-Object -First 1 }
  if ($ap) {
    Beat ('    pressing [' + (Clean-Name $ap.Name) + '] ' + $ap.W + 'x' + $ap.H + ' at ' + $ap.X + ',' + $ap.Y + ', the one under the combo box')
    [DS]::Click($ap.X + [int]($ap.W / 2), $ap.Y + [int]($ap.H / 2))
    Start-Sleep -Seconds 10
    Beat 'P2c: the wallpaper after pressing it'
    Wallpaper-Read | Out-Null
    Wallpaper-Folder 'P2c'
    Log-Tail '(?i)wallpaper|desktop layer|desktop theme' 14
  } else { Beat '    there is no Apply this theme button on the Desktop page' }
  Settings-Dump 'P2d'
  Beat 'P2e: the app windows on screen right before the capture'
  App-Windows-List
  $h = Get-MainWindowHwnd
  if ($h -ne 0) { [DS]::ShowWindow([IntPtr]$h, 0) | Out-Null; Start-Sleep -Seconds 5 }
  Shot ('desk-theme-' + $Edition + '-key' + $pick + '.png')
  if ($h -ne 0) { [DS]::ShowWindow([IntPtr]$h, 5) | Out-Null }
}
Beat 'done'
