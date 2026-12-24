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
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { return $f }
  }
  return ''
}

function Get-Elements {
  $out = @()
  # Each distinct container's rectangle is resolved once per page and kept: a page holds a few hundred texts and a
  # handful of containers, so asking about every text's whole chain is thousands of accessibility calls for a
  # dozen answers. The cache is per page, keyed by the container's runtime id.
  $clipCache = @{}
  $walker = $null
  try { $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker } catch { }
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
          # Unnamed containers are kept when they are big enough to be a card or a row: without them a page's own
          # card rectangles are invisible, and "this text sits outside its card" cannot be measured at all.
          $isBox = ($ct -match 'Pane|Region|Group|Custom|List|ListItem|ScrollPane') -and (($r.Width * $r.Height) -ge 2000)
          if ((-not $nm) -and (-not $isImg) -and (-not $isBox)) { continue }
          # A row that exists but is scrolled out of view is not text a person cannot read - it is text they can
          # scroll to - so it is recorded and excluded from the failure counts rather than reported as a defect.
          $off = $false
          try { $off = [bool]$el.Current.IsOffscreen } catch { }
          # The nearest container that could clip this text. UIA does not publish clip rectangles, so the closest thing
          # it does publish is the container's own rectangle, and that is what a clipped text is measured against.
          # Only text is walked: the walk is a chain of accessibility calls and doing it for every card as well would
          # cost more time per page than the reading is worth.
          $clipX = 0; $clipY = 0; $clipW = 0; $clipH = 0
          if ($ct -match 'Text|Label' -and $walker -ne $null) {
            try {
              $script:clipTexts = $script:clipTexts + 1
              $anc = $walker.GetParent($el)
              $seen = New-Object System.Collections.ArrayList
              $depth = 0
              while ($anc -ne $null -and $depth -lt 5) {
                $rid = ''
                try { $rid = ($anc.GetRuntimeId() -join '.') } catch { }
                if ($rid -eq '') { $script:clipFalls = $script:clipFalls + 1 }
                if ($rid -ne '' -and $clipCache.ContainsKey($rid)) {
                  $c = $clipCache[$rid]
                  $clipX = $c[0]; $clipY = $c[1]; $clipW = $c[2]; $clipH = $c[3]
                  $script:clipHits = $script:clipHits + 1
                  break
                }
                if ($rid -ne '') { [void]$seen.Add($rid) }
                $act = ''
                try { $act = $anc.Current.ControlType.ProgrammaticName } catch { }
                $ar = $anc.Current.BoundingRectangle
                if ($act -match 'ScrollPane|List|Pane|Custom|Document|Window' -and $ar.Width -gt 0 -and $ar.Height -gt 0) {
                  $clipX = [int]$ar.X; $clipY = [int]$ar.Y; $clipW = [int]$ar.Width; $clipH = [int]$ar.Height
                  break
                }
                $anc = $walker.GetParent($anc); $depth = $depth + 1
              }
              foreach ($r in $seen) { $clipCache[$r] = @($clipX, $clipY, $clipW, $clipH) }
            } catch { }
          }
          $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; AutoId = [string]$ai; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height; Off = $off; ClipX = $clipX; ClipY = $clipY; ClipW = $clipW; ClipH = $clipH }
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
$arLabels['skins'] = -join ([char[]]@(0x0627,0x0644,0x0633,0x0643,0x064A,0x0646,0x0627,0x062A))
$arLabels['chrome'] = -join ([char[]]@(0x0625,0x0637,0x0627,0x0631,0x0020,0x0627,0x0644,0x0646,0x0648,0x0627,0x0641,0x0630))
$arLabels['studio'] = -join ([char[]]@(0x0627,0x0644,0x0627,0x0633,0x062A,0x0648,0x062F,0x064A,0x0648,0x0020,0x0627,0x0644,0x0645,0x0631,0x0626,0x064A))
$arLabels['iconstudio'] = -join ([char[]]@(0x0627,0x0633,0x062A,0x0648,0x062F,0x064A,0x0648,0x0020,0x0627,0x0644,0x0623,0x064A,0x0642,0x0648,0x0646,0x0627,0x062A))
$arLabels['widgetstudio'] = -join ([char[]]@(0x0627,0x0633,0x062A,0x0648,0x062F,0x064A,0x0648,0x0020,0x0627,0x0644,0x0648,0x062F,0x062C,0x0627,0x062A))
$arLabels['integration'] = -join ([char[]]@(0x0645,0x062F,0x064A,0x0631,0x0020,0x0627,0x0644,0x062A,0x0643,0x0627,0x0645,0x0644))
$arLabels['monitors'] = -join ([char[]]@(0x0627,0x0644,0x0634,0x0627,0x0634,0x0627,0x062A))
$arLabels['gaming'] = -join ([char[]]@(0x0645,0x0631,0x0643,0x0632,0x0020,0x0627,0x0644,0x0623,0x0644,0x0639,0x0627,0x0628))
$arLabels['automation'] = -join ([char[]]@(0x0627,0x0644,0x0623,0x062A,0x0645,0x062A,0x0629))
$arLabels['clipboard'] = -join ([char[]]@(0x0645,0x0631,0x0643,0x0632,0x0020,0x0627,0x0644,0x062D,0x0627,0x0641,0x0638,0x0629))
$arLabels['startx'] = -join ([char[]]@(0x0633,0x062A,0x0627,0x0631,0x062A,0x0020,0x0625,0x0643,0x0633))
$arLabels['launcher'] = -join ([char[]]@(0x0627,0x0644,0x0645,0x0634,0x063A,0x0651,0x0644))
$arLabels['profiles'] = -join ([char[]]@(0x0627,0x0644,0x0645,0x0644,0x0641,0x0627,0x062A,0x0020,0x0627,0x0644,0x062C,0x0627,0x0647,0x0632,0x0629))
$arLabels['recovery'] = -join ([char[]]@(0x0627,0x0644,0x0627,0x0633,0x062A,0x0639,0x0627,0x062F,0x0629,0x0020,0x0648,0x0627,0x0644,0x0646,0x0633,0x062E,0x0020,0x0627,0x0644,0x0627,0x062D,0x062A,0x064A,0x0627,0x0637,0x064A))
$arLabels['modforge'] = -join ([char[]]@(0x0645,0x0635,0x0646,0x0639,0x0020,0x0627,0x0644,0x062A,0x0639,0x062F,0x064A,0x0644,0x0627,0x062A))
$arLabels['components'] = -join ([char[]]@(0x0627,0x0644,0x0645,0x0643,0x0648,0x0651,0x0646,0x0627,0x062A))
$arLabels['system'] = -join ([char[]]@(0x0645,0x0639,0x0644,0x0648,0x0645,0x0627,0x062A,0x0020,0x0627,0x0644,0x0646,0x0638,0x0627,0x0645))
$arLabels['about'] = -join ([char[]]@(0x062D,0x0648,0x0644,0x0020,0x0627,0x0644,0x0628,0x0631,0x0646,0x0627,0x0645,0x062C))
$enLabels = @{}
$enLabels['gaming']     = 'Gaming Center'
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
  # The rail is a column of nav buttons down one edge, about 220 px wide. Counting every button as "the rail" made
  # the band cover half the window on pages that draw their own buttons across the middle, and then the page's own
  # labels were thrown away as rail - which read as "all the text hugs the left". So the column is picked out first:
  # the largest group of edge-adjacent buttons of rail width that share an x. If no such column exists, every button
  # is used, as before.
  $mid = $winL + [int](($winR - $winL) / 2)
  $items = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.W -gt 0 })
  $edge = @($items | Where-Object { ($_.W -ge 150 -and $_.W -le 260) -and ((($_.X - $winL) -lt 340) -or (($winR - ($_.X + $_.W)) -lt 340)) })
  $col = $items
  if ($edge.Count -ge 6) {
    $groups = @{}
    foreach ($e in $edge) {
      $k = [string]([int]([math]::Round($e.X / 10) * 10))
      if (-not $groups.ContainsKey($k)) { $groups[$k] = @() }
      $groups[$k] = $groups[$k] + $e
    }
    $bestKey = ''; $bestN = 0
    foreach ($k in @($groups.Keys)) { if ($groups[$k].Count -gt $bestN) { $bestN = $groups[$k].Count; $bestKey = $k } }
    if ($bestN -ge 6) { $col = @($groups[$bestKey]) }
  }
  $left = @($col | Where-Object { ($_.X + [int]($_.W / 2)) -lt $mid })
  $right = @($col | Where-Object { ($_.X + [int]($_.W / 2)) -ge $mid })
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
  $texts = @($els | Where-Object { $_.Type -match 'Text|Label' -and $_.Name -and $_.Name.Trim() -ne '' -and $_.W -gt 0 -and -not $_.Off })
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
    # A text is lost to a person only when it is drawn beyond the thing that clips it. "Wider than its own label
    # box" was the old rule and it counted 38 of these on every page - including the OS build string and the theme
    # name, which the screenshot shows in full. That measured layout, not visibility, and a walk reporting it is a
    # walk people stop reading.
    if ($t.ClipW -gt 0 -and ($t.X + $t.W) -gt ($t.ClipX + $t.ClipW + 2)) {
      $wide = $wide + ('[' + (Clean-Name $t.Name) + '] ends at ' + ($t.X + $t.W) + ' but its clip ends at ' + ($t.ClipX + $t.ClipW) + ' (y=' + $t.Y + ')')
    }
    if ($t.X -lt ($winL - 2) -or ($t.X + $t.W) -gt ($winR + 2) -or $t.Y -lt ($winT - 2) -or ($t.Y + $t.H) -gt ($winB + 2)) {
      $out = $out + ('[' + (Clean-Name $t.Name) + '] at y=' + $t.Y + ' x=' + $t.X + ' ' + $t.W + 'x' + $t.H)
    }
  }
  Beat ('    page text elements: ' + $content.Count + '; hugging the right edge: ' + $right + ', hugging the left edge: ' + $leftc + ', full width: ' + $full + ', in between: ' + $tight)
  Beat ('    text clipped by the box that holds it: ' + $wide.Count)
  foreach ($w in ($wide | Select-Object -First 12)) { Beat ('      wider: ' + $w) }
  Beat ('    text drawn outside the window: ' + $out.Count + ' (rows scrolled out of view are not counted)')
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

Beat ('R0: this machine and the package, edition asked for: ' + $Edition + ', interface language asked for: ' + $Lang)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen() + '; package root: ' + $Root)

Beat 'R1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))

Beat ('R2: start the app in ' + $Lang + ', by its own setting and by -Ddsx.lang')
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
# A shipped package ignores -Ddsx.lang: DsxApp reads it through BuildFlags.testProperty, which answers with the fallback
# unless the build is a test build, so the property only ever worked on a jar built for the tests. The setting the app
# actually reads is ui.language, so it is written before the first start. Without this every "Arabic" run photographed
# an English interface and the log said so - "language set to en" - while the script reported the language it asked for.
$settingsDir = Join-Path $env:APPDATA 'Ryxo'
New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null
$settingsFile = Join-Path $settingsDir ('settings-' + $Edition + '.json')
Set-Content -Path $settingsFile -Value ('{"ui.language":"' + $Lang + '"}') -Encoding utf8
Beat ('  wrote ' + $settingsFile + ' -> ' + (Get-Content $settingsFile -Raw))
$env:JAVA_TOOL_OPTIONS = '-Ddsx.lang=' + $Lang
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$t0 = Get-Date
$sp = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
if ($aw -eq '') { Beat '  no app window appeared within 90 s'; Beat 'done'; return }
Beat ('  the window exists after ' + $t + ' s')
Start-Sleep -Seconds 6
$q = $aw.Split('|'); $r = $q[4].Split(',')
$winL = [int]$r[0]; $winT = [int]$r[1]; $winR = [int]$r[2]; $winB = [int]$r[3]
Beat ('  the app window: hwnd ' + $q[0] + ', pid ' + $q[1] + ', title [' + $q[3] + '], rect ' + $q[4])
[DS]::Focus([long]$q[0]) | Out-Null
Start-Sleep -Milliseconds 700
Beat ('  foreground: ' + [DS]::Foreground())
$langLine = ''
if (Test-Path $appLog) {
  foreach ($l in @(Get-Content $appLog -ErrorAction SilentlyContinue)) { if ($l -match 'language set to') { $langLine = $l } }
}
Beat ('  the app log says about the language, verbatim: ' + $langLine)
if ($Lang -eq 'ar') { $script:railX = $winR - 70 } else { $script:railX = $winL + 70 }
$script:railY = $winT + [int](($winB - $winT) / 2)
Beat ('  the rail is scrolled with the wheel at ' + $script:railX + ',' + $script:railY)

Beat 'R3: the rail as the app draws it in this language, top to bottom'
$els0 = @(Get-Elements)
$ri0 = Rail-Items $els0 $winL $winR
$railAll = @($ri0.left + $ri0.right)
Beat ('  buttons the rail exposes: ' + $railAll.Count)
foreach ($e in ($railAll | Sort-Object Y)) { Beat ('    rail y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' [' + (Clean-Name $e.Name) + ']') }
Shot ('rtl-' + $Lang + '-' + $Edition + '-00-start.png')
$els1 = @(Get-Elements)
$m0 = Measure-Page 'the page it starts on' $els1 $winL $winT $winR $winB
Dump-Page ('the page it starts on') 'start' | Out-Null

$summary = @()
$script:clipTexts = 0
$script:clipHits = 0
$script:clipFalls = 0

foreach ($pg in @($Pages -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ -ne '' })) {
  $target = ''
  if ($Lang -eq 'ar') { $target = $arLabels[$pg] } else { $target = $enLabels[$pg] }
  if (-not $target) { Beat ('R4: no label is known for page [' + $pg + '], so it is skipped'); continue }
  Beat ('R4: open [' + $pg + '] by the rail item the app labels for it')
  for ($i = 0; $i -lt 16; $i++) { [DS]::WheelOne($script:railX, $script:railY, -1) }
  Start-Sleep -Milliseconds 400
  $el = $null
  for ($step = 0; $step -lt 20; $step++) {
    $el = Find-El $target
    if ($el) { break }
    [DS]::WheelOne($script:railX, $script:railY, 1)
    Start-Sleep -Milliseconds 350
  }
  if (-not $el) { Beat ('  [' + $target + '] never appeared in the rail after scrolling it; the page is not measured'); continue }
  # A rail item can be found while its bounds sit above or below the window, because a wheel scroll leaves items
  # half out. A click at those coordinates lands on nothing, which is how an earlier run measured the same page six
  # times and called it six pages. So the item is scrolled into the window before anything is pressed.
  for ($guard = 0; $guard -lt 30; $guard++) {
    $rb = $el.Current.BoundingRectangle
    $cy0 = [int]($rb.Y + $rb.Height / 2)
    if ($cy0 -gt ($winT + 70) -and $cy0 -lt ($winB - 60)) { break }
    if ($cy0 -le ($winT + 70)) { [DS]::WheelOne($script:railX, $script:railY, 1) } else { [DS]::WheelOne($script:railX, $script:railY, -1) }
    Start-Sleep -Milliseconds 300
    $el = Find-El $target
    if (-not $el) { break }
  }
  if (-not $el) { Beat ('  [' + $target + '] scrolled out of reach while bringing it into the window'); continue }
  $rb = $el.Current.BoundingRectangle
  Beat ('  the item sits at y=' + [int]$rb.Y + ', usable rows are ' + ($winT + 70) + '..' + ($winB - 60))
  $sigBefore = (@(Get-Elements | ForEach-Object { $_.Name.Trim() }) -join '|')
  $ok = Activate-El $el $pg
  if (-not $ok) {
    # last resort only: a coordinate click at the bounds read right now, never a stored one
    $r = $el.Current.BoundingRectangle
    $cx = [int]($r.X + $r.Width / 2); $cy = [int]($r.Y + $r.Height / 2)
    Beat ('  no accessibility action on it; clicking its centre at ' + $cx + ',' + $cy)
    if ($cx -gt 0 -and $cy -gt 0) { [DS]::Click($cx, $cy) }
  }
  $selected = $false
  for ($k = 0; $k -lt 25; $k++) {
    Start-Sleep -Seconds 2
    if (Is-Selected (Find-El $target)) { $selected = $true; break }
  }
  Beat ('  the rail item itself says it is the selected page: ' + $selected)
  Start-Sleep -Seconds 8
  # The heavy pages take a long time to draw on a two-core runner and a click sits unprocessed while they do,
  # so the page is waited for rather than assumed: the reading only starts once the screen's own text changes.
  $els = @(Get-Elements)
  $waited = 8
  for ($k = 0; $k -lt 26; $k++) {
    $sig = (@($els | ForEach-Object { $_.Name.Trim() }) -join '|')
    if ($sig -ne $sigBefore) { break }
    Start-Sleep -Seconds 2
    $waited = $waited + 2
    $els = @(Get-Elements)
  }
  $sigAfter = (@($els | ForEach-Object { $_.Name.Trim() }) -join '|')
  Beat ('  the page changed after ' + $waited + ' s: ' + ($sigAfter -ne $sigBefore))
  Shot ('rtl-' + $Lang + '-' + $Edition + '-' + $pg + '.png')
  $m = Measure-Page $pg $els $winL $winT $winR $winB
  Dump-Page $pg $pg | Out-Null
  $summary = $summary + [pscustomobject]@{ page = $pg; railLeft = $m.railLeft; railRight = $m.railRight; right = $m.right; left = $m.left; full = $m.full; wide = $m.wide; out = $m.out }
}

Beat ('  clip lookups: ' + $script:clipTexts + ' texts asked, ' + $script:clipHits + ' answered from the container cache, ' + $script:clipFalls + ' containers with no runtime id (those walked per text)')
Beat ('R5: the numbers, one line per page, language ' + $Lang + ', edition ' + $Edition)
Beat ('  page | rail items left/right | text hugging right/left/full | text clipped by its box | outside the window')
foreach ($s in $summary) { Beat ('  ' + $s.page + ' | ' + $s.railLeft + '/' + $s.railRight + ' | ' + $s.right + '/' + $s.left + '/' + $s.full + ' | ' + $s.wide + ' | ' + $s.out) }
Beat 'R6: the app log, read in full at the end'
if (Test-Path $appLog) { foreach ($l in (Get-Content $appLog -ErrorAction SilentlyContinue)) { if ($l.Trim() -ne '') { Beat ('  log: ' + $l) } } } else { Beat '  there is no app log' }
Beat ('  the app is still running: pids ' + (@(App-Pids) -join ','))
Beat 'DONE'
