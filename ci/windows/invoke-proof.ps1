<#
UIA InvokePattern, not coordinates. Invoke the wallpaper tile, read the apply button's state, invoke apply, then look at every
top-level window on the desktop for a modal dialog. Then the same invoke method on the rail and the header buttons for the
studio question. Nothing here presses by screen coordinates.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-invoke.txt'
$Rec = Join-Path $OutDir 'invoke-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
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

function App-Win([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  $best = $null; $bestArea = 0
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)^ryxo\s*-\s') { $best = $w; $bestArea = $area }
  }
  return $best
}
function All-Windows([string]$tag) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
  Beat ('  every top-level window on the desktop (' + $tag + '): ' + $all.Count)
  $rows = @()
  foreach ($w in $all) {
    $n=''; $cls=''; $ct=''; $pid2=0; $r=$null
    try { $n = $w.Current.Name } catch { }
    try { $cls = $w.Current.ClassName } catch { }
    try { $ct = $w.Current.ControlType.ProgrammaticName } catch { }
    try { $pid2 = $w.Current.ProcessId } catch { }
    try { $r = $w.Current.BoundingRectangle } catch { }
    if (-not $n) { continue }
    $rows += [pscustomobject]@{ El = $w; Name = $n; Class = $cls; Type = ($ct -replace 'ControlType\.', ''); Pid = $pid2; W = [int]$r.Width; H = [int]$r.Height }
  }
  foreach ($r0 in $rows) {
    Beat ('    pid ' + $r0.Pid + ' ' + $r0.Type + ' [' + $r0.Name + '] class ' + $r0.Class + ' ' + $r0.W + 'x' + $r0.H)
    if ($r0.Type -match 'Dialog|Window' -and $r0.Name -match '(?i)ryxo|wallpaper|confirm|apply|set') {
      $kids = $r0.El.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
      $i = 0
      foreach ($k in $kids) {
        $i++; if ($i -gt 40) { break }
        $kn=''; $kt=''; try { $kn = $k.Current.Name } catch { }; try { $kt = $k.Current.ControlType.ProgrammaticName } catch { }
        if ($kn) { Beat ('      inside: ' + ($kt -replace 'ControlType\.', '') + ' [' + $kn + ']') }
      }
    }
  }
  return $rows
}
function Find-El($win, [string]$name, [string]$types) {
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($e in $all) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n.Trim() -eq $name -and ($t -replace 'ControlType\.', '') -match $types) { return $e }
  }
  return $null
}
function Invoke-El($el, [string]$label) {
  if (-not $el) { Beat ('  invoke ' + $label + ': element not found'); return $false }
  $en = $null; try { $en = $el.Current.IsEnabled } catch { }
  $p = $null
  try { $p = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern) } catch { }
  if (-not $p) {
    Beat ('  invoke ' + $label + ': no InvokePattern (enabled=' + $en + '), trying SelectionItemPattern')
    try { $sp = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern); $sp.Select(); Beat ('  selected ' + $label + ' via SelectionItemPattern'); return $true } catch { Beat ('  invoke ' + $label + ': no usable pattern'); return $false }
  }
  $p.Invoke()
  Beat ('  invoked ' + $label + ' via InvokePattern (enabled was ' + $en + ')')
  Start-Sleep -Seconds 2
  return $true
}
function Header($win) {
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $best = $null; $bestH = 0
  foreach ($e in $all) {
    $n=''; $t=''; $r=$null
    try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
    if ($n -and ($t -replace 'ControlType\.', '') -eq 'Text' -and [double]$r.Top -lt 160 -and [double]$r.Left -gt 240 -and [double]$r.Height -gt $bestH) { $best = $n; $bestH = [double]$r.Height }
  }
  if ($best) { return $best } else { return '(none)' }
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('invoke-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}

Beat ('I0: InvokePattern, the tile, the apply, the dialog, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'inv.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'inv.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())
$root = Join-Path $env:RUNNER_TEMP 'inv'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'invoke-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $procId = 0; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id; if ($x) { $w = $x; $procId = $pp.Id; Beat ('  frame after ' + $t + ' s, [' + $x.Current.Name + '], pid ' + $pp.Id); break } } }
if (-not $w) { Beat '  no frame window'; Rec 'no frame'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3

Beat 'I1: open Theme engine by InvokePattern'
Invoke-El (Find-El $w 'Theme Engine' 'Button') 'Theme Engine rail item' | Out-Null
Start-Sleep -Seconds 2
Beat ('  header now [' + (Header $w) + ']')
$btnBefore = Find-El $w 'Set as desktop wallpaper' 'Button'
if ($btnBefore) { Beat ('  the apply button before the tile: enabled=' + $btnBefore.Current.IsEnabled + ', offscreen=' + $btnBefore.Current.IsOffscreen) } else { Beat '  the apply button is not on the page yet' }
Capture 'page'

Beat 'I2: invoke the wallpaper tile'
$tile = Find-El $w '4K wallpapers' 'Button'
if (-not $tile) { $tile = Find-El $w '4K wallpapers' 'Text' }
Invoke-El $tile 'the 4K wallpapers tile' | Out-Null
Start-Sleep -Seconds 3
$btnAfter = Find-El $w 'Set as desktop wallpaper' 'Button'
if ($btnAfter) { Beat ('  the apply button after the tile: enabled=' + $btnAfter.Current.IsEnabled + ', offscreen=' + $btnAfter.Current.IsOffscreen) } else { Beat '  the apply button is not on the page after the tile' }
Capture 'after-tile'

Beat 'I3: invoke Set as desktop wallpaper, then look at every window on the desktop'
$regBefore = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Beat ('  registry before: ' + $regBefore)
$before = Get-Date
$btn = Find-El $w 'Set as desktop wallpaper' 'Button'
Invoke-El $btn 'Set as desktop wallpaper' | Out-Null
Start-Sleep -Seconds 3
$winRows = All-Windows 'right after the invoke'
Capture 'after-invoke'
$dlg = $winRows | Where-Object { $_.Pid -eq $procId -and $_.Type -match 'Dialog' } | Select-Object -First 1
if (-not $dlg) { $dlg = $winRows | Where-Object { $_.Name -match '(?i)wallpaper|confirm|set as' -and $_.Type -match 'Dialog|Window' } | Select-Object -First 1 }
if ($dlg) {
  Beat ('  a dialog window: [' + $dlg.Name + '] class ' + $dlg.Class)
  $ok = Find-El $dlg.El 'OK' 'Button'
  if (-not $ok) { $ok = Find-El $dlg.El 'Ok' 'Button' }
  if (-not $ok) { $ok = Find-El $dlg.El 'Yes' 'Button' }
  Invoke-El $ok 'the dialog OK' | Out-Null
  Start-Sleep -Seconds 8
  Capture 'after-ok'
} else { Beat '  no dialog window appeared anywhere on the desktop' }
Start-Sleep -Seconds 4
$regAfter = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Beat ('  registry after: ' + $regAfter)
if ($regAfter -and (Test-Path $regAfter)) { $f = Get-Item $regAfter; $img = [System.Drawing.Image]::FromFile($f.FullName); Beat ('    ' + $f.FullName + ', ' + $f.Length + ' bytes, ' + $img.Width + 'x' + $img.Height + ' px, sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()); $img.Dispose() }
$p2 = $null
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p2 = $c[0].FullName; break } } }
if ($p2) {
  Beat '  the log since before the invoke:'
  foreach ($l in @(Get-Content $p2 -ErrorAction SilentlyContinue | Select-Object -Last 200)) {
    if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') { $ts = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null); if ($ts -ge $before.AddSeconds(-2)) { Beat ('    ' + $l) } }
  }
}

Beat 'I4: the rail and the header, by InvokePattern, for the studio question'
foreach ($pg in @('Skins', 'Desktop', 'Dashboard', 'Theme Engine')) {
  $el = Find-El $w $pg 'Button'
  if (-not $el) { Beat ('  no rail button named [' + $pg + ']'); continue }
  Invoke-El $el ('rail ' + $pg) | Out-Null
  Start-Sleep -Seconds 2
  Beat ('  after rail ' + $pg + ' the header reads [' + (Header $w) + ']')
}
foreach ($b in @('Layout', 'Customise', 'Change theme', 'Studio', 'Visual Studio')) {
  $el = Find-El $w $b 'Button|MenuButton|ToggleButton|SplitButton|Hyperlink|Text'
  if (-not $el) { Beat ('  no control named [' + $b + '] on this page'); continue }
  Invoke-El $el ($b) | Out-Null
  Start-Sleep -Seconds 2
  Beat ('  after invoking ' + $b + ' the header reads [' + (Header $w) + ']')
  Capture ('after-' + ($b -replace ' ', '-'))
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
