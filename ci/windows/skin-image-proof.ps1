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
$Hb = Join-Path $OutDir ('heartbeat-skinimage-' + $Edition + '.txt')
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

function Click-Item($e, [string]$why) {
  if (-not $e) { Beat ('  nothing to click for ' + $why); return $false }
  $cx = $e.X + [int]($e.W / 2); $cy = $e.Y + [int]($e.H / 2)
  if ($cx -le 0 -or $cy -le 0 -or $e.W -le 0 -or $e.H -le 0) { Beat ('  [' + (Clean-Name $e.Name) + '] has no usable position, so no click was sent for ' + $why); return $false }
  Beat ('  clicking [' + (Clean-Name $e.Name) + '] #' + $e.AutoId + ' at ' + $cx + ',' + $cy + ' for ' + $why)
  [DS]::Click($cx, $cy)
  Start-Sleep -Seconds 3
  return $true
}

function Page-Images([string]$tag) {
  $e = @(Get-Elements)
  $imgs = @($e | Where-Object { $_.Type -match 'Image' })
  $sized = @($imgs | Where-Object { $_.W -gt 1 -and $_.H -gt 1 })
  Beat ('  ' + $tag + ': image nodes ' + $imgs.Count + ', of those with a real size ' + $sized.Count)
  foreach ($im in ($sized | Select-Object -First 12)) { Beat ('    IMAGE ' + $im.W + 'x' + $im.H + ' at ' + $im.X + ',' + $im.Y) }
  $ver = @($e | Where-Object { $_.Name -match 'Visually verified' })
  $sev = @($ver | Where-Object { $_.Name -match 'Visually verified\s+7\s*/\s*7' })
  $nocap = @($e | Where-Object { $_.Name -match 'No capture from the running application yet' })
  Beat ('  ' + $tag + ': lines saying "Visually verified" ' + $ver.Count + ', of those 7/7 ' + $sev.Count + ', lines saying "No capture from the running application yet" ' + $nocap.Count)
  return $e
}

function Log-Added([string]$tag) {
  if (-not (Test-Path $appLog)) { Beat ('  there is no app log at ' + $appLog); return }
  $now = (Get-Item $appLog).Length
  if ($now -gt $script:prev) {
    $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs.Position = $script:prev
    $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    Beat ('  ' + $tag + ': the app log grew by ' + ($now - $script:prev) + ' bytes')
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
    $script:prev = $now
  } else { Beat ('  ' + $tag + ': the app log did not change') }
}

Beat 'K5: the Application Skin Library page'
$els = @(Get-Elements)
$skins = $null
foreach ($e in $els) { if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and $e.Name.Trim() -eq 'Skins') { $skins = $e; break } }
if (-not $skins) { foreach ($e in $els) { if ($e.AutoId -eq 'nav-skins') { $skins = $e; break } } }
$null = Click-Item $skins 'the Skins rail item'
Log-Added 'after opening Skins'
Start-Sleep -Seconds 2
Shot ('skinimage-' + $Edition + '-1-library.png')
$els = @(Get-Elements)
Beat ('K6: the page as it stands, ' + $els.Count + ' named elements')
foreach ($e in ($els | Sort-Object Y, X)) {
  $t = $e.Type -replace 'ControlType\.', ''
  if ($t -eq 'Image') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' IMAGE'); continue }
  if ($e.Name -match '(?i)visually verified|captured views|no capture') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' [' + (Clean-Name $e.Name) + ']') }
}
$null = Page-Images 'the library page'

Beat 'K7: the library page scrolled through, a screenshot at each step'
$pg = $null; $pgArea = 0
try {
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::IsScrollPatternAvailableProperty, $true)
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $pc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $pc)) {
      foreach ($hit in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, $c)) {
        $rb = $hit.Current.BoundingRectangle; $area = [int]$rb.Width * [int]$rb.Height
        if ($area -gt $pgArea) { $pg = $hit; $pgArea = $area }
      }
    }
  }
} catch { Beat ('  the scrollable elements could not be read: ' + $_.Exception.Message) }
if ($pg) {
  $sp = $pg.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
  foreach ($pct in @(0, 25, 50, 75, 100)) {
    try { $sp.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); Start-Sleep -Seconds 2 } catch { }
    $vp = ''; try { $vp = $sp.Current.VerticalScrollPercent } catch { }
    Beat ('  SetScrollPercent asked for ' + $pct + ', the element now reads ' + $vp)
    Shot ('skinimage-' + $Edition + '-2-library-' + $pct + '.png')
    $null = Page-Images ('library at ' + $pct + ' percent')
  }
  try { $sp.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0) } catch { }
} else { Beat '  no scrollable element was found on the library page' }

Beat 'K8: the Theme Engine page, and one theme opened'
$els = @(Get-Elements)
$themes = $null
foreach ($e in $els) { if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and $e.Name.Trim() -eq 'Theme Engine') { $themes = $e; break } }
if (-not $themes) { foreach ($e in $els) { if ($e.AutoId -match '(?i)nav-theme') { $themes = $e; break } } }
$null = Click-Item $themes 'the Theme Engine rail item'
Log-Added 'after opening Theme Engine'
Start-Sleep -Seconds 2
Shot ('skinimage-' + $Edition + '-3-themes.png')

# the theme grid sits below the wallpaper section, so the page is scrolled until a numbered card is on screen
$pgT = $null; $pgTArea = 0
try {
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::IsScrollPatternAvailableProperty, $true)
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $pc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $pc)) {
      foreach ($hit in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, $c)) {
        $rb = $hit.Current.BoundingRectangle; $area = [int]$rb.Width * [int]$rb.Height
        if ($area -gt $pgTArea) { $pgT = $hit; $pgTArea = $area }
      }
    }
  }
} catch { }
$spT = $null
if ($pgT) { $spT = $pgT.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern) }

$card = $null; $cardImg = $null; $atPct = -1
foreach ($pct in @(0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100)) {
  if ($spT) { try { $spT.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); Start-Sleep -Seconds 2 } catch { } }
  $e = @(Get-Elements)
  $win = $null
  foreach ($wd in [DS]::Windows()) { $f = $wd.Split('|'); if ($f[1] -eq $q[1] -and $f[3] -match 'Ryxo') { $win = $f } }
  $topY = 150; $botY = 950
  if ($win) { $r2 = $win[4].Split(','); $topY = [int]$r2[1] + 60; $botY = [int]$r2[3] - 60 }
  $cands = @($e | Where-Object { $_.Name -match '^\d{1,3}\.\s' -and $_.Y -ge $topY -and $_.Y -le $botY -and $_.W -gt 60 })
  if ($cands.Count -gt 0) {
    $card = $cands[0]; $atPct = $pct
    $imgs = @($e | Where-Object { $_.Type -match 'Image' -and $_.W -ge 100 -and $_.H -ge 60 -and [math]::Abs($_.Y - $card.Y) -le 170 -and [math]::Abs($_.X - $card.X) -le 130 } | Sort-Object Y, X)
    if ($imgs.Count -gt 0) { $cardImg = $imgs[0] }
    break
  }
}
if ($card) {
  Beat ('  a theme card is on screen at ' + $atPct + ' percent scroll: [' + (Clean-Name $card.Name) + '] at ' + $card.X + ',' + $card.Y + '; its picture: ' + ($(if ($cardImg) { $cardImg.W.ToString() + 'x' + $cardImg.H.ToString() + ' at ' + $cardImg.X + ',' + $cardImg.Y } else { 'none found' })))
  Shot ('skinimage-' + $Edition + '-4-theme-grid.png')
  $before = ((@(Get-Elements) | ForEach-Object { $_.Type + '|' + $_.Name } | Sort-Object) -join "`n")
  $n0 = @(Get-Elements).Count
  if ($cardImg) { $null = Click-Item $cardImg 'the theme card picture' } else { $null = Click-Item $card 'the theme card name' }
  Log-Added 'after clicking the theme card'
  Start-Sleep -Seconds 2
  Shot ('skinimage-' + $Edition + '-5-theme-detail.png')
  $els2 = @(Get-Elements)
  $after = (($els2 | ForEach-Object { $_.Type + '|' + $_.Name } | Sort-Object) -join "`n")
  $opened = ($after -ne $before)
  Beat ('  the page changed after clicking the card: ' + $opened + ' (named elements before ' + $n0 + ', after ' + $els2.Count + ')')
  if (-not $opened) {
    Beat '  nothing opened on the picture, so the card name is clicked'
    $null = Click-Item $card 'the theme card name'
    Log-Added 'after clicking the theme card name'
    Start-Sleep -Seconds 2
    Shot ('skinimage-' + $Edition + '-5b-theme-detail-by-name.png')
    $els3 = @(Get-Elements)
    $after3 = (($els3 | ForEach-Object { $_.Type + '|' + $_.Name } | Sort-Object) -join "`n")
    $opened = ($after3 -ne $before)
    Beat ('  the page changed after clicking the name: ' + $opened + ' (named elements ' + $els3.Count + ')')
    if ($opened) { $els2 = $els3 }
  }
  Beat 'K9: what the theme detail shows'
  $null = Page-Images 'the theme detail'
  $big = @($els2 | Where-Object { $_.Type -match 'Image' -and $_.W -ge 200 -and $_.H -ge 100 } | Sort-Object Y, X)
  Beat ('  pictures of 200 by 100 or larger on the detail: ' + $big.Count)
  foreach ($b in $big) { Beat ('    BIG IMAGE ' + $b.W + 'x' + $b.H + ' at ' + $b.X + ',' + $b.Y) }
  $words = @($els2 | Where-Object { $_.Name -match '(?i)capture|preview|drawn|real|screenshot|edition' })
  Beat ('  text elements mentioning capture, preview, drawn, real, screenshot or edition: ' + $words.Count)
  foreach ($x in ($words | Select-Object -First 30)) { Beat ('    ' + $x.W + 'x' + $x.H + ' at ' + $x.X + ',' + $x.Y + ' [' + (Clean-Name $x.Name) + ']') }
  Beat '  every named element on the page after the click, in reading order'
  foreach ($e in ($els2 | Sort-Object Y, X)) {
    $t = $e.Type -replace 'ControlType\.', ''
    if ($t -eq 'Image') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' IMAGE'); continue }
    if ($e.Name) { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t + ' [' + (Clean-Name $e.Name) + ']') }
  }
} else { Beat '  no numbered theme card came on screen at any scroll position' }

Beat 'K10: the app log about skins, captures and previews'
if (Test-Path $appLog) {
  $hits = @(Select-String -Path $appLog -Pattern '(?i)skin|capture|preview|theme' -ErrorAction SilentlyContinue)
  Beat ('  app log lines matching skin, capture, preview or theme: ' + $hits.Count)
  foreach ($l in ($hits | Select-Object -Last 60)) { Beat ('    ' + $l.Line) }
  $dst = Join-Path $OutDir ('ryxo-app-log-' + $Edition + '.txt')
  Copy-Item $appLog $dst -Force
  Beat ('  the whole app log copied to ' + $dst)
} else { Beat '  there is no app log' }

Beat 'K11: done; the app stopped'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | ForEach-Object { Beat ('  taskkill the app: ' + [string]$_) } }
Beat ('  app processes left: ' + (App-Pids).Count)
Beat 'done'
