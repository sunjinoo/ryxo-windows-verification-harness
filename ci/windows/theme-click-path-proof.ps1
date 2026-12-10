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
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-clickpath-' + $Edition + '.txt')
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

function Dump([string]$tag) {
  $e = @(Get-Elements)
  Beat ('  ' + $tag + ': named elements ' + $e.Count)
  return $e
}
function Detail-Markers($e) {
  # The detail is swapped in inside ThemesView, so there is no view change to watch for.
  # What changes: the detail brings its own Back control and the grid's numbered theme cards go away.
  # A failure is written to the app log as "detail page failed".
  $back = @($e | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)back' })
  $cards = @($e | Where-Object { $_.Type -match 'Button' -and $_.Name -match '^\d{1,3}\.\s' })
  $builtin = @($e | Where-Object { $_.Name -match '(?i)BUILT-IN THEME' })
  Beat ('  detail state: Back-like buttons ' + $back.Count + ', numbered theme cards ' + $cards.Count + ', BUILT-IN THEME lines ' + $builtin.Count)
  foreach ($b in $back) { Beat ('    BACK ' + $b.Type + ' [' + (Clean-Name $b.Name) + '] ' + $b.W + 'x' + $b.H + ' at ' + $b.X + ',' + $b.Y) }
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)detail page failed' } | Select-Object -First 2)) { Beat ('    the log says: ' + $l) } }
  $ok = 0
  # A Back-like button exists on the grid page too, so it alone proves nothing.
  # The detail is on screen only when the numbered cards are gone AND the detail's own
  # lines are there, or when the app writes its failure line.
  if ($cards.Count -eq 0 -and $builtin.Count -ge 1) { $ok = 1 }
  if (Test-Path $appLog) { if (@(Get-Content $appLog | Where-Object { $_ -match '(?i)detail page failed' }).Count -gt 0) { $ok = -1 } }
  return $ok
}

Beat 'C1: put the display to 1280x800 before the app starts, so the window opens at that size'
Beat ('  ' + [DS]::SetMode(1280, 800))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen())

Beat 'C2: start the app the way a buyer does, from its Start menu shortcut'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$t0 = Get-Date
$sp = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 40 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
if (-not $aw) { Beat '  the app put no window up'; Beat 'done'; exit 0 }
$q = $aw.Split('|')
$r = $q[4].Split(',')
$left = [int]$r[0]; $top = [int]$r[1]; $right = [int]$r[2]; $bottom = [int]$r[3]
Beat ('  the window after ' + $t + ' s: hwnd ' + $q[0] + ', pid ' + $q[1] + ', title [' + $q[3] + '], rect ' + $q[4] + ' -> ' + ($right - $left) + 'x' + ($bottom - $top))
Start-Sleep -Seconds 4

Beat 'C3: the Theme Engine page, at the top'
$els = @(Get-Elements)
$nav = $null
foreach ($e in $els) { if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and $e.Name.Trim() -eq 'Theme Engine') { $nav = $e; break } }
if ($nav) { [DS]::Click($nav.X + [int]($nav.W / 2), $nav.Y + [int]($nav.H / 2)); Start-Sleep -Seconds 3 } else { Beat '  no Theme Engine rail button' }
$pg = $null; $area0 = 0
try {
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::IsScrollPatternAvailableProperty, $true)
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $pc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $pc)) {
      foreach ($hit in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, $c)) {
        $rb = $hit.Current.BoundingRectangle; $a = [int]$rb.Width * [int]$rb.Height
        if ($a -gt $area0) { $pg = $hit; $area0 = $a }
      }
    }
  }
} catch { }
if ($pg) { try { $pg.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0); Start-Sleep -Seconds 2 } catch { } }
$els = @(Get-Elements)
$before = ((($els | ForEach-Object { $_.Type + '|' + $_.Name }) | Sort-Object) -join "`n")
$m0 = Detail-Markers $els
$card = $null; $pic = $null; $atPct = -1
foreach ($pct in @(0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100)) {
  if ($pg) { try { $pg.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); Start-Sleep -Seconds 2 } catch { } }
  $e = @(Get-Elements)
  $c1 = $null
  foreach ($x in $e) { if ($x.Type -match 'Button' -and $x.W -ge 150 -and $x.Name -match '^\d{1,3}\.\s' -and $x.Y -ge ($top + 120) -and ($x.Y + $x.H) -le ($bottom - 20)) { $c1 = $x; break } }
  if ($c1) {
    $p1 = $null
    foreach ($im in @($e | Where-Object { $_.Type -match 'Image' -and $_.W -ge 100 -and $_.H -ge 50 -and $_.X -ge $c1.X -and $_.X -le ($c1.X + $c1.W) -and $_.Y -ge $c1.Y -and ($_.Y + $_.H) -le ($c1.Y + $c1.H) } | Sort-Object Y, X)) { $p1 = $im; break }
    if ($p1) { $card = $c1; $pic = $p1; $atPct = $pct; break }
  }
}
if (-not $card) { Beat '  no theme card with a mockup came on screen at any scroll position'; Beat 'done'; exit 0 }
Beat ('  at ' + $atPct + ' percent scroll the first theme card is [' + (Clean-Name $card.Name) + '] ' + $card.W + 'x' + $card.H + ' at ' + $card.X + ',' + $card.Y)
Beat ('  the mockup inside that card: ' + $pic.W + 'x' + $pic.H + ' at ' + $pic.X + ',' + $pic.Y)
Beat 'C4: click the middle of the mockup, which is the only thing a person can click to open the detail'
Shot ('clickpath-' + $Edition + '-1-grid.png')
$cx = 0; $cy = 0
if ($pic) { $cx = $pic.X + [int]($pic.W / 2); $cy = $pic.Y + [int]($pic.H / 2) } else { $cx = $card.X + [int]($card.W / 2); $cy = $card.Y + [int]($card.H / 2) }
Beat ('  clicking at ' + $cx + ',' + $cy + ' in a window at ' + $q[4] + ' (' + ($right - $left) + 'x' + ($bottom - $top) + ')')
[DS]::Click($cx, $cy)
Start-Sleep -Seconds 4
Shot ('clickpath-' + $Edition + '-2-after-click.png')
$els2 = @(Get-Elements)
$after = ((($els2 | ForEach-Object { $_.Type + '|' + $_.Name }) | Sort-Object) -join "`n")
$changed = ($after -ne $before)
$m1 = Detail-Markers $els2
Beat ('  the page changed: ' + $changed + ' (elements before ' + $els.Count + ', after ' + $els2.Count + '); detail markers before ' + $m0 + ', after ' + $m1)
if (Test-Path $appLog) {
  $now = (Get-Item $appLog).Length
  Beat ('  the app log is ' + $now + ' bytes')
  foreach ($l in @(Get-Content $appLog | Select-Object -Last 8)) { Beat ('    log: ' + $l) }
}
if ($m1 -gt 0) { Beat '  RESULT: the click opened the theme detail' } else { Beat '  RESULT: the click did not open the theme detail' }

Beat 'C4b: if that did not open it, try the other ways a person could click the same card'
$ways = @()
$ways += @{ n = 'a second single click on the same point'; x = $cx; y = $cy; d = $false }
$ways += @{ n = 'a double click on the same point'; x = $cx; y = $cy; d = $true }
$ways += @{ n = 'a single click 30 px right and 20 px down inside the mockup'; x = ($cx + 30); y = ($cy + 20); d = $false }
if ($card) { $ways += @{ n = 'a single click on the card name text'; x = ($card.X + [int]($card.W / 2)); y = ($card.Y + $card.H - 8); d = $false } }
foreach ($w in $ways) {
  if ($m1 -gt 0) { break }
  [DS]::Click($w.x, $w.y)
  if ($w.d) { Start-Sleep -Milliseconds 120; [DS]::Click($w.x, $w.y) }
  Start-Sleep -Seconds 4
  $ee = @(Get-Elements); $mm = Detail-Markers $ee
  Beat ('  ' + $w.n + ' at ' + $w.x + ',' + $w.y + ': detail markers ' + $mm + ', elements ' + $ee.Count)
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Select-Object -Last 4)) { Beat ('    log: ' + $l) } }
  if ($mm -gt 0) { Beat ('  RESULT: ' + $w.n + ' opened the theme detail'); $m1 = $mm }
}
Beat 'C4c: the card has keyboard focus after those clicks, so try the keys a person would press on it'
foreach ($k in @(@{ n = 'Enter'; k = '{ENTER}' }, @{ n = 'Space'; k = ' ' })) {
  if ($m1 -gt 0) { break }
  if ($card) { [DS]::Focus([int64]$q[0]) | Out-Null }
  Start-Sleep -Milliseconds 400
  [System.Windows.Forms.SendKeys]::SendWait($k.k)
  Start-Sleep -Seconds 4
  $ee2 = @(Get-Elements); $mm2 = Detail-Markers $ee2
  Beat ('  pressing ' + $k.n + ' on the focused card: detail markers ' + $mm2 + ', elements ' + $ee2.Count)
  if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Select-Object -Last 4)) { Beat ('    log: ' + $l) } }
  if ($mm2 -gt 0) { Beat ('  RESULT: pressing ' + $k.n + ' on the focused card opened the theme detail'); $m1 = $mm2 }
}
Shot ('clickpath-' + $Edition + '-2b-after-ways.png')
if ($m1 -eq 0) { Beat '  RESULT: none of those clicks opened the theme detail on this edition' }

Beat 'C5: the Theme Studio page, everything on it, from a fresh start'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 3
$sp3 = Start-Process -FilePath $lnk -PassThru
$aw3 = ''; $t3 = 0
while ($t3 -lt 40 -and -not $aw3) { Start-Sleep -Seconds 1; $t3++; $aw3 = App-Window }
Beat ('  the app window exists again after ' + $t3 + ' s: [' + $aw3 + ']')
Start-Sleep -Seconds 5
$els = @(Get-Elements)
$nav = $null
foreach ($e in $els) { if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and $e.Name.Trim() -eq 'Theme Studio') { $nav = $e; break } }
if ($nav) {
  Beat ('  clicking the Theme Studio rail item at ' + ($nav.X + [int]($nav.W / 2)) + ',' + ($nav.Y + [int]($nav.H / 2)) + ' (' + $nav.W + 'x' + $nav.H + ')')
  [DS]::Click($nav.X + [int]($nav.W / 2), $nav.Y + [int]($nav.H / 2))
  Start-Sleep -Seconds 5
} else { Beat '  no Theme Studio rail button was found' }
Shot ('clickpath-' + $Edition + '-3-studio.png')
$els3 = @(Get-Elements)
Beat ('  the studio page: named elements ' + $els3.Count)
$rail = @($els3 | Where-Object { $_.X -lt 500 })
$content = @($els3 | Where-Object { $_.X -ge 500 })
Beat ('  elements in the rail: ' + $rail.Count + '; elements in the content area: ' + $content.Count)
foreach ($e in ($content | Sort-Object Y, X)) {
  $t2 = $e.Type -replace 'ControlType\.', ''
  Beat ('    content: y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t2 + ' [' + (Clean-Name $e.Name) + ']')
}
if ($content.Count -eq 0) { Beat '  the content area holds nothing at all: no text, no picture, no control' }
Beat '  the app log after opening the studio:'
if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Select-Object -Last 12)) { Beat ('    log: ' + $l) } }

Beat 'C6: done; the app stopped'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Beat ('  app processes left: ' + (App-Pids).Count)
Beat 'done'
