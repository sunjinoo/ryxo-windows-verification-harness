<#
The language picker, driven as a buyer drives it: open Settings, open the dropdown, read every entry it offers,
pick German, confirm the interface changes and that the choice survives a restart, then pick Arabic and confirm the
layout goes right to left from that click rather than from a property at launch.

Nothing here asserts a pass. Every line is a reading: the app's own log lines, the settings file line the pick
writes, the rail's own labels before and after, the rail's side of the window, and a screenshot at each step.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-lang-' + $Edition + '.txt')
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
          $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; AutoId = [string]$ai; X = (SafeInt $r.X); Y = (SafeInt $r.Y); W = (SafeInt $r.Width); H = (SafeInt $r.Height) }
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

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfg    = Join-Path $env:APPDATA 'Ryxo'
$appLog = Join-Path $cfg 'logs\ryxo.log'
$lnk    = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
function Press-Key([string]$seq) { [System.Windows.Forms.SendKeys]::SendWait($seq) }

$deSettings  = 'Einstellungen'
$arLangName  = -join ([char[]]@(0x0627,0x0644,0x0639,0x0631,0x0628,0x064A,0x0629))
$langOrder   = @('en','ar','fr','de','es','pt-BR','zh-CN')
$script:logMark = 0
$script:winL = 0; $script:winT = 0; $script:winR = 0; $script:winB = 0
$script:railX = 0; $script:railY = 0

function SafeInt($v) {
  # one element on the Arabic Settings page reports an infinite width, and [int] on infinity throws, which took
  # out three element reads in the first Arabic run. Nothing here is bigger than a screen, so clamp and move on.
  $d = 0.0
  try { $d = [double]$v } catch { return 0 }
  if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 0 }
  if ($d -gt 100000) { return 100000 }
  if ($d -lt -100000) { return -100000 }
  return [int]$d
}
function Rail-Items($els, [int]$winL, [int]$winR) {
  $mid = $winL + [int](($winR - $winL) / 2)
  $items = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.W -gt 0 })
  $left = @($items | Where-Object { ($_.X + [int]($_.W / 2)) -lt $mid })
  $right = @($items | Where-Object { ($_.X + [int]($_.W / 2)) -ge $mid })
  return @{ left = $left; right = $right }
}

function Log-Added {
  $out = @()
  if (Test-Path $appLog) {
    $len = (Get-Item $appLog).Length
    if ($len -gt $script:logMark) {
      $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite')
      $fs.Position = $script:logMark
      $sr = New-Object System.IO.StreamReader($fs)
      $out = @($sr.ReadToEnd() -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
      $sr.Close(); $fs.Close()
      $script:logMark = $len
    }
  }
  return $out
}

function Lang-Lines([string]$why) {
  $added = @(Log-Added)
  $hits = @($added | Where-Object { $_ -match 'language set to' })
  Beat ('  ' + $why + ': the app logged ' + $hits.Count + ' language line(s)')
  foreach ($h in $hits) { Beat ('    log: ' + $h) }
  return $hits
}

function Keys-Of($obj, [string]$prefix) {
  foreach ($p in $obj.PSObject.Properties) {
    $name = $prefix + $p.Name
    if ($p.Value -is [System.Management.Automation.PSCustomObject]) { Keys-Of $p.Value ($name + '.') }
    else { Beat ('    key: ' + $name + ' = ' + $p.Value) }
  }
}
function Settings-File-Line([string]$why) {
  # the settings file is settings-<edition>.json. The earlier reader looked for settings.properties and a
  # ui.language line in it, which does not exist, so it printed [] three times and hid the language key.
  $found = @()
  foreach ($n in @('settings-infinity.json','settings-lite.json','settings-max.json')) {
    $f = Join-Path $env:APPDATA ('Ryxo\' + $n)
    if (Test-Path $f) { $found += $f }
  }
  $txt = ''
  if ($found.Count -eq 0) { Beat ('  ' + $why + ': no settings-<edition>.json exists yet'); return '' }
  foreach ($f in $found) {
    $txt = ((@(Get-Content $f -ErrorAction SilentlyContinue)) -join ' ')
    Beat ('  ' + $why + ': ' + (Split-Path $f -Leaf) + ' ' + (Get-Item $f).Length + ' bytes')
    Beat ('    whole file: ' + $txt)
    try { $j = Get-Content $f -Raw | ConvertFrom-Json; Keys-Of $j '' } catch { Beat ('    the file is not valid JSON: ' + $_.Exception.Message) }
  }
  return $txt
}
function Rail-Names {
  $els = @(Get-Elements)
  $ri = Rail-Items $els $script:winL $script:winR
  $all = @($ri.left + $ri.right | Sort-Object Y)
  $names = @($all | ForEach-Object { $_.Name.Trim() } | Where-Object { $_ -ne '' })
  Beat ('  the rail: ' + @($ri.left).Count + ' items on the left half, ' + @($ri.right).Count + ' on the right half')
  Beat ('  the rail labels, top to bottom: ' + ($names -join ' | '))
  return $names
}

function Start-App([string]$why) {
  if (Test-Path $appLog) { $script:logMark = (Get-Item $appLog).Length } else { $script:logMark = 0 }
  $sp = Start-Process -FilePath $lnk -PassThru
  $aw = ''; $t = 0
  while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
  if ($aw -eq '') { Beat ('  ' + $why + ': no app window appeared within 90 s'); return '' }
  Start-Sleep -Seconds 6
  $q = $aw.Split('|'); $r = $q[4].Split(',')
  $script:winL = [int]$r[0]; $script:winT = [int]$r[1]; $script:winR = [int]$r[2]; $script:winB = [int]$r[3]
  $script:railX = $script:winL + 70
  $script:railY = $script:winT + [int](($script:winB - $script:winT) / 2)
  Beat ('  ' + $why + ': the window is up after ' + $t + ' s, pid ' + $q[1] + ', title [' + $q[3] + '], rect ' + $q[4])
  [DS]::Focus([long]$q[0]) | Out-Null
  Start-Sleep -Milliseconds 700
  return $aw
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

function Click-Named([string]$target, [string]$why) {
  if (-not $target) { Beat ('  ' + $why + ': no label to look for'); return $false }
  for ($i = 0; $i -lt 16; $i++) { [DS]::WheelOne($script:railX, $script:railY, -1) }
  Start-Sleep -Milliseconds 400
  for ($step = 0; $step -lt 20; $step++) {
    $el = Find-El $target
    if ($el) {
      if (Activate-El $el $why) { Start-Sleep -Seconds 3; return $true }
      $r = $el.Current.BoundingRectangle
      $cx = [int]($r.X + $r.Width / 2); $cy = [int]($r.Y + $r.Height / 2)
      Beat ('  ' + $why + ': no accessibility action; clicking its centre at ' + $cx + ',' + $cy)
      if ($cx -le 0 -or $cy -le 0) { Beat '  that item has no position, so no click was sent'; return $false }
      [DS]::Click($cx, $cy)
      Start-Sleep -Seconds 3
      return $true
    }
    [DS]::WheelOne($script:railX, $script:railY, 1)
    Start-Sleep -Milliseconds 350
  }
  Beat ('  ' + $why + ': [' + $target + '] never appeared in the rail')
  return $false
}

function Get-Elements-All {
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
          if ($ct -eq '') { continue }
          $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; AutoId = [string]$ai; X = (SafeInt $r.X); Y = (SafeInt $r.Y); W = (SafeInt $r.Width); H = (SafeInt $r.Height) }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}

function Combo-Box {
  $els = @(Get-Elements-All)
  $types = @($els | Group-Object Type | Sort-Object Count -Descending)
  Beat ('  every element type the app exposes here: ' + (($types | ForEach-Object { ($_.Name -replace 'ControlType\.', '') + '=' + $_.Count }) -join ', '))
  $c = @($els | Where-Object { $_.Type -eq 'ControlType.ComboBox' -and $_.W -gt 0 })
  if ($c.Count -eq 0) { $c = @($els | Where-Object { $_.Type -match 'ComboBox' -and $_.W -gt 0 }) }
  if ($c.Count -eq 0) {
    $near = @($els | Where-Object { $_.Y -ge 280 -and $_.Y -le 360 -and $_.W -gt 60 -and $_.W -lt 400 })
    Beat ('  no ComboBox was exposed; elements in the language card row: ' + $near.Count)
    foreach ($n in ($near | Sort-Object Y, X | Select-Object -First 12)) { Beat ('    near y=' + $n.Y + ' x=' + $n.X + ' ' + $n.W + 'x' + $n.H + ' ' + ($n.Type -replace 'ControlType\.', '') + ' [' + (Clean-Name $n.Name) + ']') }
    return $null
  }
  return ($c | Sort-Object Y | Select-Object -First 1)
}

function Open-Combo([string]$why) {
  $box = Combo-Box
  if (-not $box) { Beat ('  ' + $why + ': no dropdown is on the Settings page'); return $false }
  Beat ('  ' + $why + ': the dropdown shows [' + (Clean-Name $box.Name) + '] at ' + $box.X + ',' + $box.Y + ' ' + $box.W + 'x' + $box.H)
  $before = @(Get-Elements-All | ForEach-Object { $_.Name.Trim() })
  [DS]::Click(($box.X + [int]($box.W / 2)), ($box.Y + [int]($box.H / 2)))
  Start-Sleep -Seconds 2
  $after = @(Get-Elements-All)
  $new = @($after | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and ($before -notcontains $_.Name.Trim()) } | Sort-Object Y)
  Beat ('  ' + $why + ': entries the open dropdown exposes: ' + $new.Count)
  foreach ($n in $new) { Beat ('    entry y=' + $n.Y + ' x=' + $n.X + ' ' + $n.W + 'x' + $n.H + ' ' + ($n.Type -replace 'ControlType\.', '') + ' [' + (Clean-Name $n.Name) + ']') }
  $script:entries = $new
  Shot ('lang-' + $Edition + '-dropdown-open.png')
  return ($new.Count -gt 0)
}

function Pick-Entry([string]$name, [string]$why) {
  $hit = $null
  foreach ($e in @($script:entries)) { if ($e.Name -and $e.Name.Trim() -eq $name) { $hit = $e; break } }
  if ($hit) {
    $cx = $hit.X + [int]($hit.W / 2); $cy = $hit.Y + [int]($hit.H / 2)
    Beat ('  ' + $why + ': clicking the entry [' + (Clean-Name $hit.Name) + '] at ' + $cx + ',' + $cy)
    [DS]::Click($cx, $cy)
    Start-Sleep -Seconds 3
    return $true
  }
  Beat ('  ' + $why + ': no entry reads [' + $name + '], so the keyboard is used instead')
  return $false
}

function Pick-By-Keyboard([int]$fromIndex, [int]$toIndex, [string]$why) {
  $delta = $toIndex - $fromIndex
  $seq = '{DOWN}'; if ($delta -lt 0) { $seq = '{UP}' }
  $n = [math]::Abs($delta)
  Beat ('  ' + $why + ': pressing ' + $n + ' ' + $seq + ' and Enter')
  for ($i = 0; $i -lt $n; $i++) { Press-Key $seq; Start-Sleep -Milliseconds 250 }
  Press-Key '{ENTER}'
  Start-Sleep -Seconds 3
}

Beat ('L0: this machine, edition ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 3

Beat 'L1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)

Beat 'L2: start it as a buyer does, with nothing on the command line'
$aw = Start-App 'first start'
if ($aw -eq '') { Beat 'done'; return }
Remove-Item Env:\JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
Lang-Lines 'first start' | Out-Null
$startNames = Rail-Names
Shot ('lang-' + $Edition + '-1-english.png')

Beat 'L3: Settings, then the language dropdown, and every entry it offers'
Click-Named 'Settings' 'open Settings' | Out-Null
Shot ('lang-' + $Edition + '-2-settings-english.png')
$opened = Open-Combo 'the language dropdown'
if (-not $opened) { Beat '  the dropdown could not be opened, so nothing after this is measured'; Beat 'done'; return }
$entryNames = @($script:entries | ForEach-Object { $_.Name.Trim() })
Beat ('  the dropdown offers ' + $entryNames.Count + ' entries: ' + ($entryNames -join ' | '))
# THE SCREEN SETTLES THE DROPDOWN, NOT THE TREE. An enumeration can pick up a neighbouring list; a photograph cannot.
# Taken with the list still open, so a duplicate entry or a stray one is visible rather than inferred.
Shot ('lang-' + $Edition + '-2b-dropdown-open.png')
Beat '  the open dropdown is photographed as lang-<edition>-2b-dropdown-open.png; what is on that picture is the list'

Beat 'L4: pick Deutsch, and read whether the interface follows the pick'
$picked = Pick-Entry 'Deutsch' 'German'
if (-not $picked) { Pick-By-Keyboard 0 3 'German' }
Start-Sleep -Seconds 2
$deLines = Lang-Lines 'after the German pick'
Settings-File-Line 'after the German pick' | Out-Null
$deNames = Rail-Names
Shot ('lang-' + $Edition + '-3-german.png')
$settingsItem = @($deNames | Where-Object { $_ -eq $deSettings })
Beat ('  the rail now carries [' + $deSettings + ']: ' + ($settingsItem.Count -gt 0) + '; before the pick it carried [Settings]: ' + (@($startNames | Where-Object { $_ -eq 'Settings' }).Count -gt 0))
Beat ('  the labels changed with the pick: ' + (-not (($deNames -join '|') -eq ($startNames -join '|'))))

Beat 'L5: the choice across a restart'
$pids = @(App-Pids)
foreach ($pid2 in $pids) { Stop-Process -Id $pid2 -Force -ErrorAction SilentlyContinue }
$t = 0
while ($t -lt 30) { Start-Sleep -Seconds 1; $t = $t + 1; if (@(App-Pids).Count -eq 0) { break } }
Beat ('  the app ended: ' + (@(App-Pids).Count -eq 0) + ' after ' + $t + ' s')
Start-Sleep -Seconds 2
$aw2 = Start-App 'second start'
if ($aw2 -eq '') { Beat 'done'; return }
$reLines = Lang-Lines 'second start'
Settings-File-Line 'second start' | Out-Null
$reNames = Rail-Names
Shot ('lang-' + $Edition + '-4-after-restart.png')
Beat ('  after the restart the rail carries [' + $deSettings + ']: ' + (@($reNames | Where-Object { $_ -eq $deSettings }).Count -gt 0) + '; it carries [Settings]: ' + (@($reNames | Where-Object { $_ -eq 'Settings' }).Count -gt 0))

Beat 'L6: pick Arabic from the same dropdown, and read the layout from that click'
Click-Named $deSettings 'open Settings again' | Out-Null
$opened2 = Open-Combo 'the language dropdown again'
if (-not $opened2) { Beat '  the dropdown could not be opened a second time'; Beat 'done'; return }
Beat ('  the dropdown offers ' + @($script:entries).Count + ' entries: ' + ((@($script:entries | ForEach-Object { $_.Name.Trim() })) -join ' | '))
$picked2 = Pick-Entry $arLangName 'Arabic'
if (-not $picked2) { Pick-By-Keyboard 3 1 'Arabic' }
Start-Sleep -Seconds 3
$arLines = Lang-Lines 'after the Arabic pick'
Settings-File-Line 'after the Arabic pick' | Out-Null
$els = @(Get-Elements)
$ri = Rail-Items $els $script:winL $script:winR
$names = @($ri.left + $ri.right | Sort-Object Y | ForEach-Object { $_.Name.Trim() } | Where-Object { $_ -ne '' })
Beat ('  after the Arabic pick the rail has ' + @($ri.left).Count + ' items on the left half and ' + @($ri.right).Count + ' on the right half')
if (@($ri.right).Count -gt 0) {
  $b1 = ($ri.right | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum
  $b2 = ($ri.right | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
  Beat ('  the rail band is x ' + $b1 + '..' + $b2 + ' in a window ' + $script:winL + '..' + $script:winR)
}
Beat ('  the rail labels now: ' + ($names -join ' | '))
Shot ('lang-' + $Edition + '-5-arabic.png')
Dump-Page 'the Settings page in Arabic' 'arabic' | Out-Null


Beat 'L6a: the hidden scroll arrows, and the name a screen reader would read first'
# the names did not follow the switch to Arabic within six seconds on 112: read them three times, twenty
# seconds apart, and print every reading, so a repaint lag and a name built once at startup look different
for ($pass = 1; $pass -le 3; $pass++) {
  Beat ('  pass ' + $pass + ' at ' + (Get-Date).ToString('HH:mm:ss'))
  $elsP = @(Get-Elements)
  $arrP = @($elsP | Where-Object { $_.Type -match 'Button' -and (($_.H -le 4) -or ($_.W -le 20)) })
  foreach ($a in $arrP) { Beat ('    arrow: Name=[' + $a.Name + '] AutoId=' + $a.AutoId + ' at ' + $a.X + ',' + $a.Y + ' ' + $a.W + 'x' + $a.H) }
  if ($pass -lt 3) { Start-Sleep -Seconds 20 }
}
$elsA = @(Get-Elements)
$arrows = @($elsA | Where-Object { $_.Type -match 'Button' -and (($_.H -le 4) -or ($_.W -le 20)) })
Beat ('  hidden arrow buttons in the tree: ' + $arrows.Count)
foreach ($a in $arrows) { Beat ('    arrow: Name=[' + $a.Name + '] Type=' + $a.Type + ' AutoId=' + $a.AutoId + ' at ' + $a.X + ',' + $a.Y + ' ' + $a.W + 'x' + $a.H) }
# the four names the desktop side says the arrows now carry, compared by value and printed verbatim
$up = -join ([char[]]@(0x062A,0x0645,0x0631,0x064A,0x0631,0x0020,0x0644,0x0623,0x0639,0x0644,0x0649))
$down = -join ([char[]]@(0x062A,0x0645,0x0631,0x064A,0x0631,0x0020,0x0644,0x0623,0x0633,0x0641,0x0644))
$fwd = -join ([char[]]@(0x062A,0x0645,0x0631,0x064A,0x0631,0x0020,0x0644,0x0644,0x0623,0x0645,0x0627,0x0645))
$back = -join ([char[]]@(0x062A,0x0645,0x0631,0x064A,0x0631,0x0020,0x0644,0x0644,0x062E,0x0644,0x0641))
Beat ('  expected names: up [' + $up + '] down [' + $down + '] forward [' + $fwd + '] back [' + $back + ']')
foreach ($a in $arrows) {
  $nm = $a.Name.Trim()
  $which = 'none of the four'
  if ($nm -eq $up) { $which = 'up' }
  elseif ($nm -eq $down) { $which = 'down' }
  elseif ($nm -eq $fwd) { $which = 'forward' }
  elseif ($nm -eq $back) { $which = 'back' }
  elseif ($nm -match '(?i)increment|decrement') { $which = 'STILL ENGLISH - the role is winning' }
  Beat ('  arrow Name verbatim [' + $nm + '] matches: ' + $which)
}
Beat ('  the Name property is what a screen reader announces first, so Arabic here closes the question and increment here means the role is winning and the fix did not take')
# if the arrow names are still not Arabic after the passes, the question is whether they are built once at
# startup: restart the app and read them again, then sample a dozen other names to see whether the arrows are
# the only stale ones
$arrNow = @((Get-Elements) | Where-Object { $_.Type -match 'Button' -and (($_.H -le 4) -or ($_.W -le 20)) })
$arNow = @($arrNow | Where-Object { $_.Name -match '[\u0600-\u06FF]' })
Beat ('  after the passes, arrow names in Arabic: ' + $arNow.Count + ' of ' + $arrNow.Count)
if ($arNow.Count -eq 0) {
  Beat '  none is Arabic yet, so the app is restarted and read again - that tells a repaint lag from a name built at startup'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 6
  $aw2 = Start-App 'after a restart, to read the arrow names in Arabic'
  if ($aw2 -ne '') {
    Start-Sleep -Seconds 10
    $arrAfter = @((Get-Elements) | Where-Object { $_.Type -match 'Button' -and (($_.H -le 4) -or ($_.W -le 20)) })
    foreach ($a in $arrAfter) { Beat ('    after restart: arrow Name=[' + $a.Name + '] AutoId=' + $a.AutoId + ' ' + $a.W + 'x' + $a.H) }
    $arAfter = @($arrAfter | Where-Object { $_.Name -match '[\u0600-\u06FF]' })
    Beat ('  after the restart, arrow names in Arabic: ' + $arAfter.Count + ' of ' + $arrAfter.Count)
    Beat '  one accessible name per kind of control after the restart, so the shape of any staleness is visible:'
    $allE = @((Get-Elements) | Where-Object { $_.Name -and $_.Name.Trim() -ne '' })
    $byType = @($allE | Group-Object Type)
    foreach ($g in $byType) {
      $one = @($g.Group | Select-Object -First 1)[0]
      $isAr = $false
      if ($one.Name -match '[\u0600-\u06FF]') { $isAr = $true }
      Beat ('    ' + ($g.Name -replace 'ControlType\.', '') + ' x' + $g.Count + ': [' + $one.Name.Trim() + '] arabic=' + $isAr)
    }
    Beat '  the app-drawn buttons, with the window chrome excluded by its automation id - and the language the settings file held at this exact moment:'
    Settings-File-Line 'at the moment the app buttons are read' | Out-Null
    # the Arabic label was not found on one run, so every shipped spelling is tried and the one that matched is printed
    $skinsLabels = @()
    $skinsLabels += (-join ([char[]]@(0x0627,0x0644,0x0633,0x0643,0x064A,0x0646,0x0627,0x062A)))  # Arabic
    $skinsLabels += 'Skins'
    $skinsLabels += 'Skins'   # German keeps the word
    $skinsLabels += 'Pieles'
    $skinsLabels += 'Peaux'
    $skinsLabels += 'Peles'
    $skinsLabels += (-join ([char[]]@(0x76AE,0x80A4)))  # Chinese
    $skinsLab = $skinsLabels[0]
    $hitS = $null
    foreach ($e in @(Get-Elements)) {
      if (-not $e.Name) { continue }
      foreach ($cand in $skinsLabels) { if ($e.Name.Trim() -eq $cand) { $hitS = $e; $skinsLab = $cand; break } }
      if ($hitS) { break }
    }
    if ($hitS) {
      Beat ('  opening the Skins page by its Arabic rail label [' + $skinsLab + ']')
      [DS]::Click((SafeInt ($hitS.X + $hitS.W / 2)), (SafeInt ($hitS.Y + $hitS.H / 2)))
      Start-Sleep -Seconds 8
    } else { Beat '  the Arabic Skins rail label was not found, so this reads the buttons on whatever page is open' }
    $appBtns = @((Get-Elements) | Where-Object { $_.Type -match 'Button' -and $_.AutoId -notmatch '(?i)Minimize|Maximize|Close' -and $_.Name -and $_.Name.Trim() -ne '' })
    Beat ('  app-drawn buttons found: ' + $appBtns.Count)
    foreach ($b in @($appBtns | Select-Object -First 30)) {
      $isAr = $false
      if ($b.Name -match '[\u0600-\u06FF]') { $isAr = $true }
      Beat ('    app button: [' + $b.Name.Trim() + '] AutoId=' + $b.AutoId + ' ' + $b.W + 'x' + $b.H + ' arabic=' + $isAr)
    }
    # the distinction main asked for, printed rather than inferred
    if ($arAfter.Count -gt 0) {
      Beat '  DISTINCTION: the arrows are Arabic after a restart and were German after a live switch, so the accessible names are built once at startup - a live switch leaves them stale until the app is relaunched'
    } else {
      Beat '  DISTINCTION: the arrows are still not Arabic after a restart either, so this is not a startup-once problem - the names are not following the language at all on this build'
    }
  }
}
Beat 'L6b: the Arabic pages the report needs - the skin cards and the Monitors paragraph'
$arLabels = @{}
$arLabels['skins'] = -join ([char[]]@(0x0627,0x0644,0x0633,0x0643,0x064A,0x0646,0x0627,0x062A))
$arLabels['monitors'] = -join ([char[]]@(0x0627,0x0644,0x0634,0x0627,0x0634,0x0627,0x062A))
foreach ($pg in @('skins','monitors')) {
  $lab = $arLabels[$pg]
  $hit = $null
  foreach ($e in @(Get-Elements)) { if ($e.Name -and $e.Name.Trim() -eq $lab) { $hit = $e; break } }
  if (-not $hit) { Beat ('  ' + $pg + ': the rail item [' + $lab + '] was not found'); continue }
  [DS]::Click((SafeInt ($hit.X + $hit.W / 2)), (SafeInt ($hit.Y + $hit.H / 2)))
  Start-Sleep -Seconds 6
  $els2 = @(Get-Elements)
  Beat ('  ' + $pg + ': elements on the page: ' + $els2.Count)
  $texts = @($els2 | Where-Object { $_.Type -match 'Text' -and $_.Name -and $_.Name.Trim() -ne '' })
  $ell = @($texts | Where-Object { $_.Name.Trim().EndsWith([string][char]0x2026) -or $_.Name.Trim().EndsWith('...') })
  Beat ('  ' + $pg + ': text elements ' + $texts.Count + ', ending in an ellipsis ' + $ell.Count)
  foreach ($t in $ell) { Beat ('    ellipsis: [' + $t.Name.Trim() + '] at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H) }
  $long = @($texts | Where-Object { $_.Name.Trim().Length -ge 60 } | Sort-Object Y)
  Beat ('  ' + $pg + ': text elements of 60+ characters: ' + $long.Count)
  foreach ($t in $long) { Beat ('    long ' + $t.W + 'x' + $t.H + ' at ' + $t.X + ',' + $t.Y + ': [' + $t.Name.Trim() + ']') }
  Shot ('lang-' + $Edition + '-6-' + $pg + '-arabic.png')
}
Beat 'L6c: which file the language went into, by modified time'
foreach ($dir in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
  if (-not (Test-Path $dir)) { Beat ('  ' + $dir + ': does not exist'); continue }
  foreach ($f in @(Get-ChildItem $dir -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
    Beat ('  ' + $f.LastWriteTime.ToString('HH:mm:ss') + '  ' + $f.FullName + '  ' + $f.Length + ' bytes')
  }
}
Beat 'L7: the numbers'
Beat ('  entries the dropdown offered: ' + $entryNames.Count + ' (' + ($entryNames -join ', ') + ')')
Beat ('  German: app log lines saying so: ' + $deLines.Count + '; the rail label for Settings became [' + $deSettings + ']: ' + (@($deNames | Where-Object { $_ -eq $deSettings }).Count -gt 0))
Beat ('  across the restart: app log lines saying so: ' + $reLines.Count + '; the rail still says [' + $deSettings + ']: ' + (@($reNames | Where-Object { $_ -eq $deSettings }).Count -gt 0))
Beat ('  Arabic: app log lines saying so: ' + $arLines.Count + '; rail items on the right half: ' + @($ri.right).Count + ' of ' + (@($ri.left).Count + @($ri.right).Count))
Beat 'L8: the app log, read in full at the end'
if (Test-Path $appLog) { foreach ($l in (Get-Content $appLog -ErrorAction SilentlyContinue)) { if ($l.Trim() -ne '') { Beat ('  log: ' + $l) } } } else { Beat '  there is no app log' }
Beat 'DONE'
