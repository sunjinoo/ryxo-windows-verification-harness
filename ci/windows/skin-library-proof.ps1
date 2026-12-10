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
  [string]$ApplyCards = ''   # comma list of card numbers to apply, e.g. 07,08,11,12,16
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-skins-' + $Edition + '.txt')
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

Beat 'K2: what the installed jar carries, so the package side and the page side stay separate readings'
$jar = Join-Path $appDir 'lib\ryxo.jar'
if (Test-Path $jar) {
  Beat ('  the installed jar: ' + $jar + ', ' + (Get-Item $jar).Length + ' bytes')
  try {
    $z = [System.IO.Compression.ZipFile]::OpenRead($jar)
    $all = @($z.Entries)
    Beat ('  entries in the jar: ' + $all.Count)
    foreach ($pat in @('capture', 'skin', 'preview', 'manifest')) {
      $hits = @($all | Where-Object { $_.FullName -match ('(?i)' + $pat) })
      Beat ('  entries whose path mentions ' + $pat + ': ' + $hits.Count)
      foreach ($h in ($hits | Sort-Object FullName | Select-Object -First 4)) { Beat ('    ' + $h.FullName + '  ' + $h.Length + ' bytes') }
    }
    $groups = @($all | Group-Object { ($_.FullName -split '/')[0] } | Sort-Object Count -Descending)
    foreach ($grp in ($groups | Select-Object -First 12)) { Beat ('  jar top-level folder [' + $grp.Name + ']: ' + $grp.Count + ' entries') }
    $man = @($all | Where-Object { $_.FullName -match '(?i)manifest\.txt' } | Select-Object -First 1)
    if ($man.Count -gt 0) {
      $tmp = Join-Path $env:TEMP ('manifest-' + $Edition + '.txt')
      [System.IO.Compression.ZipFileExtensions]::ExtractToFile($man[0], $tmp, $true)
      $ml = @(Get-Content $tmp -ErrorAction SilentlyContinue)
      Beat ('  the manifest ' + $man[0].FullName + ' has ' + $ml.Count + ' lines; the first 40:')
      foreach ($l in ($ml | Select-Object -First 40)) { Beat ('    manifest: ' + $l) }
    } else { Beat '  no manifest.txt in the jar' }
    $z.Dispose()
  } catch { Beat ('  the jar could not be read: ' + $_.Exception.Message) }
} else { Beat ('  there is no jar at ' + $jar) }

Beat 'K3: start the app the way a buyer does'
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$t0 = Get-Date
$sp = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
if ($aw -eq '') { Beat '  no app window appeared within 90 s'; Beat 'done'; return }
Beat ('  the window handle exists after ' + $t + ' s')
$tw = 0; $shown = $false
while ($tw -lt 120) {
  Start-Sleep -Seconds 1; $tw = $tw + 1
  if (Test-Path $appLog) {
    $hits = @(Select-String -Path $appLog -Pattern 'window shown|RAILGEOM settled|RAILGEOM startup' -ErrorAction SilentlyContinue)
    if ($hits.Count -ge 2) { $shown = $true; break }
  }
}
Beat ('  the app said its window was shown after ' + $tw + ' s more: ' + $shown + '; ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s from the start menu click')
$q = $aw.Split('|'); $r = $q[4].Split(',')
$left = [int]$r[0]; $top = [int]$r[1]; $right = [int]$r[2]; $bottom = [int]$r[3]
Beat ('  the app window: hwnd ' + $q[0] + ', pid ' + $q[1] + ', rect ' + $q[4])
Start-Sleep -Seconds 4
[DS]::Focus([long]$q[0]) | Out-Null
Start-Sleep -Milliseconds 500
Beat ('  foreground: ' + [DS]::Foreground())
Shot ('skin-' + $Edition + '-0-dashboard.png')
$prev = 0
if (Test-Path $appLog) { $prev = (Get-Item $appLog).Length }

Beat 'K4: the rail, as it is listed'
$els = @(Get-Elements)
foreach ($e in ($els | Where-Object { $_.Type -match 'ToggleButton|Button' } | Sort-Object Y, X)) {
  Beat ('  nav candidate: ' + $e.W + 'x' + $e.H + ' at ' + $e.X + ',' + $e.Y + ' #' + $e.AutoId + ' [' + (Clean-Name $e.Name) + ']')
}

Beat 'K5: open the Application Skin Library page'
$nav = @($els | Where-Object { $_.AutoId -eq 'nav-skins' }) | Select-Object -First 1
if (-not $nav) { $nav = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.Name -match '(?i)^\s*skins\s*$' }) | Select-Object -First 1 }
if ($nav) {
  $cx = $nav.X + [int]($nav.W / 2); $cy = $nav.Y + [int]($nav.H / 2)
  Beat ('  clicking the rail item [' + (Clean-Name $nav.Name) + '] #' + $nav.AutoId + ' at ' + $cx + ',' + $cy)
  [DS]::Click($cx, $cy)
  Start-Sleep -Seconds 2
} else { Beat '  no rail item named Skins and none with automation id nav-skins was found' }
if (Test-Path $appLog) {
  $now = (Get-Item $appLog).Length
  Beat ('  after the click the log is ' + $now + ' bytes, ' + ($now - $prev) + ' added')
  if ($now -gt $prev) {
    $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev
    $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
    $prev = $now
  }
}
Start-Sleep -Seconds 2
Shot ('skin-' + $Edition + '-1-page.png')
$els = Dump-Page 'K6: the page as it stands after the click' 'page 1'
$seen = @{}
foreach ($e in $els) { if ($e.Name) { $seen[$e.Name] = 1 } }

function Page-Scroll {
  $found = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $sp = $null
          if ($el.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern, [ref]$sp)) {
            if ($sp -and $sp.Current.VerticallyScrollable) {
              $r = $el.Current.BoundingRectangle
              $found = $found + [pscustomobject]@{ El = $el; Pat = $sp; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
            }
          }
        }
      }
    }
  } catch { }
  return (@($found | Sort-Object W -Descending) | Select-Object -First 1)
}

$pg = Page-Scroll
$cxp = $left + [int](($right - $left) * 0.6); $cyp = [int](($top + $bottom) / 2)
if ($pg) {
  Beat ('  the page scroll element: ' + $pg.W + 'x' + $pg.H + ' at ' + $pg.X + ',' + $pg.Y + ', vertical percent now ' + $pg.Pat.Current.VerticalScrollPercent)
} else { Beat '  no vertically scrollable element was found on the page; the wheel will be used instead' }
for ($pct = 0; $pct -le 100; $pct = $pct + 20) {
  $moved = 'no scroll element'
  if ($pg) {
    try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); $moved = 'SetScrollPercent asked for ' + $pct + ', the element now reads ' + $pg.Pat.Current.VerticalScrollPercent } catch { $moved = 'SetScrollPercent ' + $pct + ' failed: ' + $_.Exception.Message }
    Start-Sleep -Seconds 2
    if ($pg.Pat.Current.VerticalScrollPercent -lt ($pct - 1)) {
      for ($n = 1; $n -le 12; $n++) { [DS]::WheelOne($cxp, $cyp, -1) }
      Start-Sleep -Seconds 2
      $moved = $moved + '; then twelve wheel notches, the element now reads ' + $pg.Pat.Current.VerticalScrollPercent
    }
  } else {
    for ($n = 1; $n -le 12; $n++) { [DS]::WheelOne($cxp, $cyp, -1) }
    Start-Sleep -Seconds 2
    $moved = 'twelve wheel notches at ' + $cxp + ',' + $cyp
  }
  Beat ('K6.' + $pct + ': ' + $moved)
  Shot ('skin-' + $Edition + '-page-' + $pct + '.png')
  $els = @(Get-Elements)
  $on = @($els | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 40) } | Sort-Object Y, X)
  foreach ($e in $on) { Beat ('    card ' + $e.Name + ' is on screen at y=' + $e.Y) }
  if ($on.Count -eq 0) { Beat '    no card number is on screen at this scroll position' }
}

Beat 'K7: every card, paired by position, with the lines that belong to it'
if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0) } catch { }; Start-Sleep -Seconds 2 }
$final = @(Get-Elements)
$nums = @($final | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 } | Sort-Object Y, X)
$byNum = @{}
foreach ($nEl in $nums) { if (-not $byNum.ContainsKey($nEl.Name)) { $byNum[$nEl.Name] = $nEl } }
Beat ('  card numbers the page exposes: ' + $byNum.Count + ' (' + (($byNum.Keys | Sort-Object) -join ', ') + ')')
foreach ($num in ($byNum.Keys | Sort-Object)) {
  $c = $byNum[$num]
  $own = @($final | Where-Object { $_.X -ge ($c.X - 30) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) -and $_.Name })
  $nm = @($own | Where-Object { $_.Y -le ($c.Y + 40) -and $_.Type -match 'Text' } | Sort-Object Y, X | ForEach-Object { $_.Name } | Select-Object -Unique)
  $count = @($own | Where-Object { $_.Name -match 'Visually verified' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  $nocap = @($own | Where-Object { $_.Name -match 'No capture' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  $views = @($own | Where-Object { $_.Name -match 'Captured views' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  Beat ('  card ' + $num + ': names [' + (($nm | Select-Object -First 3) -join ' / ') + ']')
  Beat ('    count lines: [' + ($count -join ' | ') + ']; no-capture lines: [' + ($nocap -join ' | ') + ']')
  if ($views.Count -gt 0) { Beat ('    ' + $views[0]) }
}
$verAll = @($final | Where-Object { $_.Name -match 'Visually verified' })
Beat ('  at the end: lines saying "Visually verified": ' + $verAll.Count + ', of those 7/7: ' + @($verAll | Where-Object { $_.Name -match 'Visually verified\s+7\s*/\s*7' }).Count)

Beat 'K7b: the Preview button on every card, one card at a time, with a screenshot of what it opens'
$done = @{}
for ($pct = 0; $pct -le 100; $pct = $pct + 20) {
  if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { }; Start-Sleep -Seconds 2 }
  $els = @(Get-Elements)
  $vis = @($els | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 60) } | Sort-Object Y, X)
  foreach ($c in $vis) {
    if ($done.ContainsKey($c.Name)) { continue }
    $pb = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*preview\s*$' -and $_.X -ge ($c.X - 40) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) }) | Select-Object -First 1
    if (-not $pb) {
      $near = @($els | Where-Object { $_.Type -match 'Button' -and $_.X -ge ($c.X - 40) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) } | ForEach-Object { $_.Name })
      Beat ('  card ' + $c.Name + ': no Preview button inside the card; the buttons there are [' + (($near | Select-Object -Unique) -join ', ') + ']')
      $done[$c.Name] = 1
      continue
    }
    $px = $pb.X + [int]($pb.W / 2); $py = $pb.Y + [int]($pb.H / 2)
    Beat ('  card ' + $c.Name + ': clicking Preview at ' + $px + ',' + $py + ' (button ' + $pb.W + 'x' + $pb.H + ' at ' + $pb.X + ',' + $pb.Y + ')')
    [DS]::Click($px, $py)
    Start-Sleep -Seconds 3
    Shot ('skin-' + $Edition + '-preview-' + $c.Name + '.png')
    foreach ($wd in [DS]::Windows()) {
      $f = $wd.Split('|')
      if ($f[1] -eq $q[1]) { Beat ('    app window now: class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4]) }
    }
    $e2 = @(Get-Elements)
    $imgs = @($e2 | Where-Object { $_.Type -match 'Image' })
    Beat ('    image nodes now: ' + $imgs.Count)
    foreach ($im in ($imgs | Select-Object -First 10)) { Beat ('      IMAGE ' + $im.W + 'x' + $im.H + ' at ' + $im.X + ',' + $im.Y) }
    foreach ($t in @($e2 | Where-Object { $_.Name -match '(?i)preview|capture|\.png|close|of 7|view ' } | Select-Object -First 25)) { Beat ('      now: ' + $t.W + 'x' + $t.H + ' at ' + $t.X + ',' + $t.Y + ' [' + (Clean-Name $t.Name) + ']') }
    if (Test-Path $appLog) {
      $now2 = (Get-Item $appLog).Length
      if ($now2 -gt $prev) {
        $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev
        $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
        foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('      added: ' + $l) } }
        $prev = $now2
      } else { Beat '      the app log did not change' }
    }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Start-Sleep -Seconds 1
    $after = @([DS]::Windows() | Where-Object { $_.Split('|')[1] -eq $q[1] -and $_.Split('|')[3] -match 'Ryxo' })
    Beat ('    app windows after Escape: ' + $after.Count)
    $done[$c.Name] = 1
  }
}
Beat ('  cards whose Preview was exercised: ' + $done.Count + ' (' + (($done.Keys | Sort-Object) -join ', ') + ')')

Beat 'K7c: applying a named set of cards, one at a time, and reading the line the app writes for each'
if ($ApplyCards -and $ApplyCards.Trim() -ne '') {
  $want = @($ApplyCards -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
  Beat ('  the cards asked for: ' + ($want -join ', '))
  $applied = @{}
  foreach ($n in $want) {
    # phase 1: find the card's number on screen, and the button that belongs to its column
    $colx = $null; $btn = $null; $pct0 = $null
    for ($pct = 0; $pct -le 100 -and -not $colx; $pct = $pct + 10) {
      if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { }; Start-Sleep -Seconds 2 }
      $els = @(Get-Elements)
      $c = @($els | Where-Object { $_.Name -eq $n -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 60) }) | Select-Object -First 1
      if (-not $c) { continue }
      $ccx = $c.X + [int]($c.W / 2)
      $col = @($els | Where-Object { $_.Type -match 'Text|Label' -and $_.Name.Trim() -ne '' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) -le 190 -and $_.Y -ge ($c.Y - 30) -and $_.Y -le ($c.Y + 520) })
      Beat ('  card ' + $n + ' at scroll ' + $pct + '%: the number node ' + $c.W + 'x' + $c.H + ' at ' + $c.X + ',' + $c.Y + ', and the lines in its column:')
      foreach ($t in ($col | Select-Object -First 12)) { Beat ('    [' + $t.Name + '] at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H) }
      $b1 = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) -le 200 }) | Sort-Object { [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) } | Select-Object -First 1
      if (-not $b1) { Beat ('    no Apply button in this card''s column at scroll ' + $pct + '%'); continue }
      $colx = $ccx; $btn = $b1; $pct0 = $pct
    }
    if (-not $btn) { Beat ('  card ' + $n + ': never came on screen with an Apply button in its own column, so nothing was clicked for it'); continue }
    # phase 2: scroll in small steps until that button is inside the visible pane, then click it
    $pct = $pct0
    $guard = 0
    while ($btn -and ($btn.Y -lt $top -or ($btn.Y + $btn.H) -gt $bottom) -and $pct -lt 100 -and $guard -lt 25) {
      $pct = [math]::Min(100, $pct + 3)
      $guard++
      if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { }; Start-Sleep -Seconds 1 }
      $els2 = @(Get-Elements)
      $btn = @($els2 | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 }) | Select-Object -First 1
    }
    if (-not $btn -or $btn.Y -lt $top -or ($btn.Y + $btn.H) -gt $bottom) {
      Beat ('  card ' + $n + ': its Apply button could not be brought inside the visible pane (pane ' + $top + '..' + $bottom + '); nothing was clicked')
      continue
    }
    $ax = $btn.X + [int]($btn.W / 2); $ay = $btn.Y + [int]($btn.H / 2)
    Beat ('  card ' + $n + ': clicking Apply at ' + $ax + ',' + $ay + ' (button ' + $btn.W + 'x' + $btn.H + ' at ' + $btn.X + ',' + $btn.Y + ', centre x ' + $ax + ' against the column ' + $colx + ', scroll ' + $pct + '%)')
    [DS]::Click($ax, $ay)
    Start-Sleep -Seconds 4
    Shot ('skin-' + $Edition + '-applied-' + $n + '.png')
    $applied[$n] = 1
    if (Test-Path $appLog) {
      $now3 = (Get-Item $appLog).Length
      if ($now3 -gt $prev) {
        $fs2 = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs2.Position = $prev
        $sr2 = New-Object System.IO.StreamReader($fs2); $add2 = $sr2.ReadToEnd(); $sr2.Close(); $fs2.Close()
        $ap = @($add2 -split "`r?`n" | Where-Object { $_.Trim() -ne '' -and $_ -match '(?i)skin|notification' })
        if ($ap.Count -eq 0) { Beat '    the app log did not mention a skin after this click' }
        foreach ($l in $ap) { Beat ('    added: ' + $l) }
        $prev = $now3
      } else { Beat '    the app log did not change after this click' }
    }
  }
  Beat ('  cards applied: ' + $applied.Count + ' of ' + $want.Count + ' (' + (($applied.Keys | Sort-Object) -join ', ') + ')')
  if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0) } catch { }; Start-Sleep -Seconds 1 }
} else { Beat '  no cards were named, so nothing was applied in this run' }

Beat 'K8: what the app itself logged about skins and captures'
if (Test-Path $appLog) {
  $hits = @(Select-String -Path $appLog -Pattern '(?i)skin|capture|preview|manifest' -ErrorAction SilentlyContinue)
  Beat ('  app log lines matching skin, capture, preview or manifest: ' + $hits.Count)
  foreach ($l in ($hits | Select-Object -Last 60)) { Beat ('    ' + $l.Line) }
  $dst = Join-Path $OutDir ('ryxo-app-log-' + $Edition + '.txt')
  Copy-Item $appLog $dst -Force
  Beat ('  the whole app log, ' + @(Get-Content $appLog).Count + ' lines, copied to ' + $dst)
} else { Beat '  there is no app log' }

Beat 'K9: done; the app left running for the screenshot, the machine put back'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | ForEach-Object { Beat ('  taskkill the app: ' + [string]$_) } }
Beat ('  app processes left: ' + (App-Pids).Count)
Beat 'done'
