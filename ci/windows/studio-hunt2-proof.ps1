<#
Find the studios. The rail has none, but a studio can open from a button inside a page, so this presses every button on
Theme engine, Skins and Desktop one at a time, reads the app's own "view shown:" log line after each press, and records
which view each button opens. Anything that opens a studio gets its controls dumped and a screenshot, and the layout
controls are looked for by name. Then the same sweep on a jar swapped to infinity, to see whether the studio is edition-gated.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-studios2.txt'
$Rec = Join-Path $OutDir 'studios2-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.IO.Compression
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

$script:logPath = $null
function Log-Path {
  if ($script:logPath) { return $script:logPath }
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
    if (Test-Path $base) {
      $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
      if ($c.Count -gt 0) { $script:logPath = $c[0].FullName; return $script:logPath }
    }
  }
  return $null
}
function Log-Since([datetime]$since) {
  $p = Log-Path
  if (-not $p) { return @() }
  $out = @()
  foreach ($l in @(Get-Content $p -ErrorAction SilentlyContinue | Select-Object -Last 400)) {
    if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') {
      $ts = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null)
      if ($ts -ge $since.AddSeconds(-1)) { $out += $l }
    }
  }
  return $out
}
function Win-Of([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)
  $best = $null; $bestArea = 0
  foreach ($w in $all) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)^ryxo\s*-\s') { $best = $w; $bestArea = $area }
  }
  if ($best) { return $best }
  return $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $c)
}
function Elems($win) {
  $out = @()
  if (-not $win) { return $out }
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    $i++; if ($i -gt 900) { break }
    $nm = ''; $ct = ''; $r = $null
    try { $nm = $e.Current.Name } catch { }
    try { $ct = $e.Current.ControlType.ProgrammaticName } catch { }
    try { $r = $e.Current.BoundingRectangle } catch { }
    if ($nm) { $out += [pscustomobject]@{ Name = $nm; Type = ($ct -replace 'ControlType\.', ''); X = [int]$r.Left; Y = [int]$r.Top; W = [int]$r.Width; H = [int]$r.Height } }
  }
  return $out
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('studio2-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Header($win) {
  $els = Elems $win
  $h = $els | Where-Object { $_.Type -eq 'Text' -and $_.Y -lt 160 -and $_.X -gt 240 -and $_.W -gt 40 } | Sort-Object H -Descending | Select-Object -First 1
  if ($h) { return $h.Name }
  return '(none)'
}
function Press-Elem($el) {
  if (-not $el) { return $false }
  [DS]::Click($el.X + [int]($el.W / 2), $el.Y + [int]($el.H / 2))
  return $true
}
function Press-Named($win, [string]$name) {
  $els = Elems $win
  $el = $els | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq $name } | Select-Object -First 1
  if (-not $el) { return $false }
  Press-Elem $el | Out-Null; Start-Sleep -Seconds 2
  return $true
}

$rail = @('Minimize', 'Maximize', 'Close', 'Dashboard', 'Theme Engine', 'Skins', 'Desktop', 'Window chrome', 'Files', 'Automation', 'Clipboard Center', 'Start X', 'Launcher', 'Profiles', 'Recovery & Backup', 'System Info', 'Settings', 'About', 'increment', 'decrement', 'Change theme')
$studioWords = '(?i)studio|editor|customise|customize|advanced|workshop|forge|canvas|layout|widget|icon|compose|builder'

function Sweep($win, [string]$page, [string]$tag) {
  if (-not (Press-Named $win $page)) { Beat ('  page [' + $page + ']: no rail button'); return }
  Start-Sleep -Seconds 2
  $hdr = Header $win
  Beat ('  page [' + $page + '] opened, header [' + $hdr + ']')
  if ($page -ne 'Theme Engine' -and $hdr -notmatch '(?i)' + ($page -replace ' ', '')) { Beat ('  the title did not change to ' + $page + ' (reads [' + $hdr + ']), so this page was not reached; nothing on it is pressed'); return }
  if (Press-Named $win 'Customise') { Start-Sleep -Seconds 2; Beat ('  pressed [Customise] first -> header [' + (Header $win) + ']'); Capture ($tag + '-customise') }
  Capture ($tag + '-page')
  $els = Elems $win
  $btns = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -and $_.W -gt 0 } | ForEach-Object { $_.Name.Trim() } | Sort-Object -Unique)
  $cands = @($btns | Where-Object { $rail -notcontains $_ })
  Beat ('  page [' + $page + ']: ' + $btns.Count + ' distinct buttons, ' + $cands.Count + ' beyond the rail: ' + ($cands -join ' | '))
  $ordered = @($cands | Where-Object { $_ -match $studioWords }) + @($cands | Where-Object { $_ -notmatch $studioWords })
  $n = 0
  foreach ($b in $ordered) {
    if ($n -ge 22) { Beat '  stopping this page at 22 presses'; break }
    $n++
    $els2 = Elems $win
    $el = $els2 | Where-Object { $_.Type -match 'Button' -and $_.Name.Trim() -eq $b } | Select-Object -First 1
    if (-not $el) { Beat ('    [' + $b + ']: not on the page any more, skipped'); continue }
    $before = Get-Date
    Press-Elem $el | Out-Null
    Start-Sleep -Milliseconds 1800
    $views = @(Log-Since $before | Where-Object { $_ -match '(?i)view shown|view:|studio|layout|canvas' } | ForEach-Object { ($_ -replace '^[\d\-]+ [\d:]+ ', '').Trim() })
    $h2 = Header $win
    Beat ('    pressed [' + $b + '] -> header [' + $h2 + ']')
    foreach ($v in ($views | Select-Object -First 4)) { Beat ('      log: ' + $v) }
    if ($h2 -ne $hdr -or ($views | Where-Object { $_ -match '(?i)studio' })) {
      $safe = ($b -replace '[^A-Za-z0-9]', '_')
      Capture ($tag + '-' + $safe)
      $els3 = Elems $win
      $has = @()
      foreach ($w2 in @('canvas', 'snap', 'layer', 'undo', 'redo', 'save layout', 'save', 'grid')) {
        if ($els3 | Where-Object { $_.Name -match ('(?i)' + $w2) }) { $has += $w2 }
      }
      Beat ('      controls matching canvas/snap/layer/undo/redo/save/grid: ' + $(if ($has.Count) { $has -join ', ' } else { 'none' }))
      foreach ($e in ($els3 | Where-Object { $_.Name -match '(?i)canvas|snap|layer|undo|redo|save|grid|panel' } | Select-Object -First 25)) { Beat ('        ' + $e.Type + ' [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
      Rec ('press ' + $b + ' on ' + $page + ' -> ' + $h2)
      if (-not (Press-Named $win $page)) { Beat '  could not return to the page' }
      Start-Sleep -Seconds 1
    }
  }
}

Beat ('V0: the studio hunt, corrected, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'st.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'st.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())
$root = Join-Path $env:RUNNER_TEMP 'st'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$srcJar = Join-Path $root 'lib\ryxo.jar'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'studios-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$instJar = Join-Path $inst 'lib\ryxo.jar'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Beat ('  installed jar sha256 ' + (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower())
$t0 = Get-Date
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + ']'); break } } }
if (-not $w) { Beat '  no window'; Rec 'no window'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3
Capture 'lite-dashboard'
Beat ('  log file: ' + (Log-Path))
Sweep $w 'Theme Engine' 'lite-theme'
Sweep $w 'Skins' 'lite-skins'
Sweep $w 'Desktop' 'lite-desktop'
Beat ('  files written since the start of the Lite sweep:')
foreach ($f in @(Get-ChildItem (Join-Path $env:APPDATA 'Ryxo') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $t0 })) {
  $px = ''
  if ($f.Extension -match '(?i)^\.(png|jpg|jpeg)$') { try { $img = [System.Drawing.Image]::FromFile($f.FullName); $px = ', ' + $img.Width + 'x' + $img.Height; $img.Dispose() } catch { } }
  Beat ('    ' + $f.FullName + ', ' + $f.Length + ' bytes' + $px)
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Start-Sleep -Seconds 4

Beat 'U1: the same sweep on a jar whose edition.txt says infinity'
$tamper = Join-Path $env:RUNNER_TEMP 'studio-inf.jar'
if (Test-Path $tamper) { Remove-Item $tamper -Force }
$in = [System.IO.Compression.ZipFile]::OpenRead($srcJar); $out = [System.IO.Compression.ZipFile]::Open($tamper, 'Create')
foreach ($e in $in.Entries) {
  $ne = $out.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
  $ne.LastWriteTime = $e.LastWriteTime
  $os = $ne.Open()
  if ($e.FullName -eq 'edition.txt') { $b = [System.Text.Encoding]::UTF8.GetBytes('infinity'); $os.Write($b, 0, $b.Length) }
  else { $s2 = $e.Open(); $s2.CopyTo($os); $s2.Close() }
  $os.Close()
}
$out.Dispose(); $in.Dispose()
Copy-Item -Path $tamper -Destination $instJar -Force
Beat ('  installed jar sha256 now ' + (Get-FileHash $instJar -Algorithm SHA256).Hash.ToLower())
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w2 = $null; $t = 0
while ($t -lt 150 -and -not $w2) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = Win-Of $pp.Id; if ($x) { $w2 = $x; Beat ('  window after ' + $t + ' s, title [' + $x.Current.Name + ']'); break } } }
if ($w2) {
  [DS]::Focus($w2.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3
  Capture 'infinity-dashboard'
  Sweep $w2 'Theme Engine' 'inf-theme'
  Sweep $w2 'Skins' 'inf-skins'
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
