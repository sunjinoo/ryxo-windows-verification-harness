<#
Arabic (and any other) interface language, measured rather than eyeballed: start the installed edition with the
interface in the asked-for language, walk the main pages by their own rail items, and on every page record

  - where the rail sits: how many of its items are on the left half of the window and how many on the right,
  - which way the page's own text leans: how many named text elements sit nearer the right edge than the left,
  - whether any text is wider than the box that holds it, measured with the same font size the box is tall enough for,
  - whether any element is drawn outside the window.

Nothing here asserts a pass. Every line is a reading, and the screenshots are taken beside them.

The language is chosen with -Ddsx.lang, which DsxApp reads before the saved ui.language, so a fresh install starts in
the language asked for without a click. The app log's own line "language set to <code>" is printed as the proof that
the interface really is in that language for the run.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$Lang = 'ar',
  [string]$Pages = 'dashboard,themes,desktop,settings'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-rtl-' + $Edition + '-' + $Lang + '.txt')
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
  # The main window is the one whose title names the edition. The desktop layer carries a "RYXO Desktop Layer"
  # title on the same process and on a runner it is often the first window up, so the layer is never taken for
  # the window: the edition title wins, and anything without "Layer" in it is the fallback.
  $ap = App-Pids
  $all = @()
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { $all += $f }
  }
  foreach ($f in $all) { if ($f.Split('|')[3] -match 'Edition') { return $f } }
  foreach ($f in $all) { if ($f.Split('|')[3] -notmatch 'Layer') { return $f } }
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

# The rail's own labels in Arabic, built from code points so this file stays plain ASCII.
$arLabels = @{}
$arLabels['dashboard']   = -join ([char[]]@(0x0644,0x0648,0x062D,0x0629,0x0020,0x0627,0x0644,0x0646,0x0638,0x0627,0x0645))
$arLabels['themes']      = -join ([char[]]@(0x0645,0x062D,0x0631,0x0643,0x0020,0x0627,0x0644,0x062B,0x064A,0x0645,0x0627,0x062A))
$arLabels['themestudio'] = -join ([char[]]@(0x0627,0x0633,0x062A,0x0648,0x062F,0x064A,0x0648,0x0020,0x0627,0x0644,0x062B,0x064A,0x0645,0x0627,0x062A))
$arLabels['desktop']     = -join ([char[]]@(0x0633,0x0637,0x062D,0x0020,0x0627,0x0644,0x0645,0x0643,0x062A,0x0628))
$arLabels['assistant']   = -join ([char[]]@(0x0627,0x0644,0x0645,0x0633,0x0627,0x0639,0x062F,0x0020,0x0627,0x0644,0x0630,0x0643,0x064A))
$arLabels['settings']    = -join ([char[]]@(0x0627,0x0644,0x0625,0x0639,0x062F,0x0627,0x062F,0x0627,0x062A))
$arLabels['files']       = -join ([char[]]@(0x0645,0x0644,0x0641,0x0627,0x062A))
$enLabels = @{}
$enLabels['dashboard']   = 'Dashboard'
$enLabels['themes']      = 'Theme Engine'
$enLabels['themestudio'] = 'Theme Studio'
$enLabels['desktop']     = 'Desktop'
$enLabels['assistant']   = 'AI Assistant'
$enLabels['settings']    = 'Settings'
$enLabels['files']       = 'Files'

$bmpM = New-Object System.Drawing.Bitmap(8, 8)
$gM = [System.Drawing.Graphics]::FromImage($bmpM)

function Text-Width([string]$t, [int]$h) {
  if (-not $t) { return 0 }
  $size = [float]([math]::Max(8, [math]::Round($h * 0.72)))
  $f = New-Object System.Drawing.Font('Segoe UI', $size, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
  $m = $gM.MeasureString($t, $f)
  $f.Dispose()
  return [int][math]::Round($m.Width)
}

function Rail-Items($els, [int]$winL, [int]$winR) {
  $mid = $winL + [int](($winR - $winL) / 2)
  $items = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.W -gt 0 })
  $left = @($items | Where-Object { ($_.X + [int]($_.W / 2)) -lt $mid })
  $right = @($items | Where-Object { ($_.X + [int]($_.W / 2)) -ge $mid })
  return @{ left = $left; right = $right }
}

function Measure-Page([string]$page, $els, [int]$winL, [int]$winT, [int]$winR, [int]$winB) {
  $ri = Rail-Items $els $winL $winR
  $bandL = -1; $bandR = -1
  if (@($ri.left).Count -gt 0) {
    $bandL = ($ri.left | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum
    $bandR = ($ri.left | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
  }
  $band2L = -1; $band2R = -1
  if (@($ri.right).Count -gt 0) {
    $band2L = ($ri.right | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum
    $band2R = ($ri.right | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
  }
  Beat ('  MEASURE ' + $page + ' [' + $Lang + ']: window ' + $winL + ',' + $winT + ' ' + ($winR - $winL) + 'x' + ($winB - $winT) + ', ' + ($winR - $winL) + ' px wide')
  Beat ('    rail: ' + @($ri.left).Count + ' of its items on the left half, ' + @($ri.right).Count + ' on the right half')
  if ($bandL -ge 0) { Beat ('    rail band on the left: x ' + $bandL + '..' + $bandR) }
  if ($band2L -ge 0) { Beat ('    rail band on the right: x ' + $band2L + '..' + $band2R) }
  $texts = @($els | Where-Object { $_.Type -match 'Text|Label' -and $_.Name -and $_.Name.Trim() -ne '' -and $_.W -gt 0 })
  $content = @()
  foreach ($t in $texts) {
    $c = $t.X + [int]($t.W / 2)
    $inRail = $false
    if ($bandL -ge 0 -and $c -ge ($bandL - 8) -and $c -le ($bandR + 8)) { $inRail = $true }
    if ($band2L -ge 0 -and $c -ge ($band2L - 8) -and $c -le ($band2R + 8)) { $inRail = $true }
    if (-not $inRail) { $content = $content + $t }
  }
  $right = 0; $leftc = 0; $full = 0; $tight = 0; $wide = @(); $out = @()
  foreach ($t in $content) {
    $lg = $t.X - $winL
    $rg = $winR - ($t.X + $t.W)
    if ($lg -lt 30 -and $rg -lt 30) { $full = $full + 1 }
    elseif ($rg -lt $lg - 20) { $right = $right + 1 }
    elseif ($lg -lt $rg - 20) { $leftc = $leftc + 1 }
    else { $tight = $tight + 1 }
    $tw = Text-Width $t.Name.Trim() $t.H
    if ($tw -gt ($t.W + 2)) { $wide = $wide + ('[' + (Clean-Name $t.Name) + '] says ' + $tw + ' px of text in ' + $t.W + ' px at y=' + $t.Y + ' x=' + $t.X) }
    if ($t.X -lt ($winL - 2) -or ($t.X + $t.W) -gt ($winR + 2) -or $t.Y -lt ($winT - 2) -or ($t.Y + $t.H) -gt ($winB + 2)) {
      $out = $out + ('[' + (Clean-Name $t.Name) + '] at y=' + $t.Y + ' x=' + $t.X + ' ' + $t.W + 'x' + $t.H)
    }
  }
  Beat ('    page text elements: ' + $content.Count + '; hugging the right edge: ' + $right + ', hugging the left edge: ' + $leftc + ', full width: ' + $full + ', in between: ' + $tight)
  Beat ('    text wider than the box that holds it: ' + $wide.Count)
  foreach ($w in ($wide | Select-Object -First 12)) { Beat ('      wider: ' + $w) }
  Beat ('    text drawn outside the window: ' + $out.Count)
  foreach ($o in ($out | Select-Object -First 12)) { Beat ('      outside: ' + $o) }
  return @{ right = $right; left = $leftc; full = $full; wide = $wide.Count; out = $out.Count; railLeft = @($ri.left).Count; railRight = @($ri.right).Count }
}


function Find-El([string]$name) {
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          if (-not $nm) { continue }
          $t = $nm.Trim()
          if ($t -eq $name -or $t.StartsWith($name)) {
            $ct = ''
            try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
            if ($ct -match 'ToggleButton|Button') { return $el }
          }
        }
      }
    }
  } catch { }
  return $null
}

function Is-Selected($el) {
  if (-not $el) { return $false }
  try {
    $p = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
    return [bool]$p.Current.IsSelected
  } catch { return $false }
}

function Activate-El($el, [string]$why) {
  if (-not $el) { return $false }
  try {
    $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Beat ('  ' + $why + ': selected through the accessibility action, not a coordinate')
    return $true
  } catch { }
  try {
    $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Beat ('  ' + $why + ': invoked through the accessibility action, not a coordinate')
    return $true
  } catch { }
  return $false
}


# ---------------------------------------------------------------- the window frame, driven as a person drives it
$Hb = Join-Path $OutDir ('heartbeat-frame-' + $Edition + '.txt')
# The page is the app's own "Window Frames" page: every frame family that is not the one in use carries a
# "Use for this theme" button, so the change is made the way a buyer makes it - open the page, press the button,
# look at the window, restart, look again.

function Open-FramesPage {
  for ($i = 0; $i -lt 16; $i++) { [DS]::WheelOne($script:railX, $script:railY, -1) }
  Start-Sleep -Milliseconds 400
  $el = $null
  for ($step = 0; $step -lt 22; $step++) {
    $el = Find-El 'Window chrome'
    if ($el) { break }
    [DS]::WheelOne($script:railX, $script:railY, 1)
    Start-Sleep -Milliseconds 350
  }
  if (-not $el) { Beat '  [Window chrome] never appeared in the rail'; return $false }
  $sigBefore = (@(Get-Elements | ForEach-Object { $_.Name.Trim() }) -join '|')
  $ok = Activate-El $el 'window frames'
  if (-not $ok) {
    $r = $el.Current.BoundingRectangle
    $cx = [int]($r.X + $r.Width / 2); $cy = [int]($r.Y + $r.Height / 2)
    Beat ('  no accessibility action on it; clicking its centre at ' + $cx + ',' + $cy)
    [DS]::Click($cx, $cy)
  }
  for ($k = 0; $k -lt 25; $k++) {
    Start-Sleep -Seconds 2
    $sigNow = (@(Get-Elements | ForEach-Object { $_.Name.Trim() }) -join '|')
    if ($sigNow -ne $sigBefore) { break }
  }
  Start-Sleep -Seconds 3
  return $true
}

Beat ('F0: this machine and the package, edition asked for: ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen() + '; package root: ' + $Root)

Beat 'F1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)

Beat 'F2: start it as a buyer does, with nothing on the command line'
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$sp = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
if ($aw -eq '') { Beat '  no app window appeared within 90 s'; Beat 'DONE'; return }
Start-Sleep -Seconds 8
$q = $aw.Split('|'); $r = $q[4].Split(',')
$winL = [int]$r[0]; $winT = [int]$r[1]; $winR = [int]$r[2]; $winB = [int]$r[3]
$rectBefore = $q[4]
Beat ('  the app window: hwnd ' + $q[0] + ', pid ' + $q[1] + ', title [' + $q[3] + '], rect ' + $rectBefore)
[DS]::Focus([long]$q[0]) | Out-Null
Start-Sleep -Milliseconds 700
$script:railX = $winL + 70
$script:railY = $winT + [int](($winB - $winT) / 2)

Beat 'F3: open the Window chrome page and read what it shows before any change'
$opened = Open-FramesPage
if (-not $opened) { Beat '  the page could not be opened, so nothing about the frame is measured'; Beat 'DONE'; return }
Shot ('frame-' + $Edition + '-1-before.png')
Dump-Page 'the Window Frames page before the change' 'frames-before' | Out-Null
$elsB = @(Get-Elements)
$useB = @($elsB | Where-Object { $_.Name -like 'Use for this theme*' })
$backB = @($elsB | Where-Object { $_.Name -like 'Back to this theme*' })
$inUseB = @($elsB | Where-Object { $_.Name -like '*In use*' })
Beat ('  buttons offering "Use for this theme": ' + $useB.Count + '; "Back to this theme own frame": ' + $backB.Count + '; "In use" badges: ' + $inUseB.Count)
$inUseName = ''
foreach ($e in $elsB) { if ($e.Name -like '*In use*') { $inUseName = $e.Name } }
Beat ('  the family the page says is in use, as it prints it: [' + $inUseName + ']')

Beat 'F4: press "Use for this theme" on a family that is not the one in use'
if ($useB.Count -eq 0) { Beat '  there is no "Use for this theme" button, so nothing can be changed from the page'; Beat 'DONE'; return }
# The gallery is a scroll pane, so a button that exists in the tree can sit at 0,0 with no size until it is
# scrolled into view. A press at those coordinates lands on nothing, which is what an earlier run did and then
# reported as "the frame did not change". So the button is chosen by where it actually is, and the page is
# scrolled until one of them is inside the window.
function Find-Scrollable($winL, $winT, $winR, $winB) {
  # The gallery on this page is a scroll pane, and its tiles report 0,0 until they are inside the viewport. So the
  # pane itself is what gets scrolled, found by asking every element whether it supports the scroll pattern.
  $best = $null; $bestArea = 0
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        try {
          $sp = $el.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
          if (-not $sp) { continue }
          $rr = $el.Current.BoundingRectangle
          if ($rr.Width -lt 60 -or $rr.Height -lt 60) { continue }
          if ($rr.X -lt $winL -or $rr.Y -lt $winT -or ($rr.X + $rr.Width) -gt $winR -or ($rr.Y + $rr.Height) -gt $winB) { continue }
          $area = $rr.Width * $rr.Height
          if ($area -gt $bestArea) { $bestArea = $area; $best = $el }
        } catch { }
      }
    }
  }
  return $best
}

function Usable-UseButton($winL, $winT, $winR, $winB) {
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($pid2 in (App-Pids)) {
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $nm = ''
        try { $nm = $el.Current.Name } catch { }
        if (-not $nm) { continue }
        if (-not $nm.Trim().StartsWith('Use for this theme')) { continue }
        $ct = ''
        try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
        if ($ct -notmatch 'Button') { continue }
        $rr = $el.Current.BoundingRectangle
        if ($rr.Width -gt 6 -and $rr.Height -gt 6 -and $rr.Y -gt ($winT + 70) -and ($rr.Y + $rr.Height) -lt ($winB - 40) -and $rr.X -gt ($winL + 200) -and ($rr.X + $rr.Width) -lt ($winR - 10)) { return $el }
      }
    }
  }
  return $null
}

$pane = Find-Scrollable $winL $winT $winR $winB
if ($pane) {
  $pr = $pane.Current.BoundingRectangle
  Beat ('  the page has a scrollable pane at ' + [int]$pr.X + ',' + [int]$pr.Y + ' ' + [int]$pr.Width + 'x' + [int]$pr.Height)
} else {
  Beat '  no scrollable pane was found on the page'
}

$target = Usable-UseButton $winL $winT $winR $winB
for ($try = 0; -not $target -and $try -lt 18; $try++) {
  if ($pane) {
    try {
      $sp = $pane.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
      $sp.Scroll([System.Windows.Automation.ScrollAmount]::LargeIncrement, [System.Windows.Automation.ScrollAmount]::NoAmount)
      Beat ('  scrolled the gallery down one page: vertical position ' + [int]$sp.Current.VerticalScrollPercent + '%')
    } catch { Beat ('  the pane would not scroll: ' + $_.Exception.Message); break }
  } else {
    [DS]::WheelOne([int](($winL + $winR) / 2), [int](($winT + $winB) / 2), 1)
  }
  Start-Sleep -Milliseconds 900
  $target = Usable-UseButton $winL $winT $winR $winB
}
if (-not $target) {
  Beat '  no "Use for this theme" button ever reported a usable rectangle inside the page; the page tree is dumped above'
  Beat 'DONE'; return
}
$tr = $target.Current.BoundingRectangle
$tcx = [int]($tr.X + $tr.Width / 2); $tcy = [int]($tr.Y + $tr.Height / 2)
Beat ('  the button to press is at ' + [int]$tr.X + ',' + [int]$tr.Y + ' ' + [int]$tr.Width + 'x' + [int]$tr.Height)
Beat ('  pressing the button at ' + $tcx + ',' + $tcy)
[DS]::Click($tcx, $tcy)
Start-Sleep -Seconds 8
$aw2 = App-Window; $q2 = $aw2.Split('|'); $rectAfter = $q2[4]
Beat ('  the window rect after the press: ' + $rectAfter + ' (before: ' + $rectBefore + ')')
Shot ('frame-' + $Edition + '-2-after.png')
Dump-Page 'the Window chrome page after the change' 'frames-after' | Out-Null
$elsA = @(Get-Elements)
$useA = @($elsA | Where-Object { $_.Name -like 'Use for this theme*' })
$backA = @($elsA | Where-Object { $_.Name -like 'Back to this theme*' })
Beat ('  after the press: "Use for this theme" buttons ' + $useA.Count + ' (was ' + $useB.Count + '), "Back to this theme own frame" ' + $backA.Count + ' (was ' + $backB.Count + ')')
$inUseA = @($elsA | Where-Object { $_.Name -like '*In use*' })
Beat ('  "In use" badges now: ' + $inUseA.Count + ' (was ' + $inUseB.Count + ')')
foreach ($e in $inUseA) { Beat ('    badge: [' + (Clean-Name $e.Name) + '] at ' + $e.X + ',' + $e.Y) }

Beat 'F5: the choice across a restart'
foreach ($pp in @(App-Pids)) { Stop-Process -Id $pp -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 6
$sp2 = Start-Process -FilePath $lnk -PassThru
$aw3 = ''; $t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw3 = App-Window; if ($aw3 -ne '') { break } }
if ($aw3 -eq '') { Beat '  the app did not come back within 90 s'; Beat 'DONE'; return }
Start-Sleep -Seconds 8
$q3 = $aw3.Split('|'); $r3 = $q3[4].Split(',')
$winL = [int]$r3[0]; $winT = [int]$r3[1]; $winR = [int]$r3[2]; $winB = [int]$r3[3]
$script:railX = $winL + 70; $script:railY = $winT + [int](($winB - $winT) / 2)
Beat ('  the window after the restart: rect ' + $q3[4])
Shot ('frame-' + $Edition + '-3-after-restart.png')
if (Open-FramesPage) {
  $elsR = @(Get-Elements)
  $backR = @($elsR | Where-Object { $_.Name -like 'Back to this theme*' })
  $inUseR = ''
  foreach ($e in $elsR) { if ($e.Name -like '*In use*') { $inUseR = $e.Name } }
  Beat ('  after the restart the page offers "Back to this theme own frame": ' + $backR.Count + ' (it is only there when a family was chosen)')
  Beat ('  the family the page says is in use after the restart: [' + $inUseR + ']')
  Shot ('frame-' + $Edition + '-4-after-restart-page.png')
}

Beat 'F6: what the settings files hold about the frame, and the app log'
$setDir = Join-Path $env:APPDATA 'Ryxo'
Get-ChildItem $setDir -Filter '*.json' -ErrorAction SilentlyContinue | ForEach-Object {
  $hit = Select-String -Path $_.FullName -Pattern 'chrome','frame' -ErrorAction SilentlyContinue
  if ($hit) { foreach ($h in $hit) { Beat ('  ' + $_.Name + ': ' + $h.Line.Trim()) } }
}
if (Test-Path $appLog) { foreach ($l in (Get-Content $appLog -ErrorAction SilentlyContinue)) { if ($l.Trim() -ne '') { Beat ('  log: ' + $l) } } } else { Beat '  there is no app log' }
Beat ('  the app is still running: pids ' + (@(App-Pids) -join ','))
Beat 'DONE'
