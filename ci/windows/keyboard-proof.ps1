<#
Keyboard, not pointer. Focus a control through UI Automation (focus works even where Invoke does not) and press Space and
Enter with keybd_event, so a press cannot miss because of coordinates. First the tile and the apply button with the dialog
sweep, then the rail and the studio entry points.
#>
param(
  [string]$Url = '', [string]$Sha256 = '', [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-kbd.txt'
$Rec = Join-Path $OutDir 'kbd-record.txt'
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

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class KB {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, IntPtr dwExtraInfo);
  public static void Tap(byte vk) {
    keybd_event(vk, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60);
    keybd_event(vk, 0, 2, IntPtr.Zero); System.Threading.Thread.Sleep(120);
  }
  public static void Space() { Tap(0x20); }
  public static void Enter() { Tap(0x0D); }
  public static void Tab() { Tap(0x09); }
}
"@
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
function Find-El($win, [string]$name, [string]$types) {
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($e in $all) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n.Trim() -eq $name -and ($t -replace 'ControlType\.', '') -match $types) { return $e }
  }
  return $null
}
function Names($win) {
  $out = @()
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; try { $n = $e.Current.Name } catch { }; if ($n) { $out += $n.Trim() }
  }
  return $out
}
function Header($win) {
  $best = $null; $bestH = 0
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; $r=$null
    try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
    if ($n -and ($t -replace 'ControlType\.', '') -eq 'Text' -and [double]$r.Top -lt 160 -and [double]$r.Left -gt 240 -and [double]$r.Height -gt $bestH) { $best = $n; $bestH = [double]$r.Height }
  }
  if ($best) { return $best } else { return '(none)' }
}
function Focus-Press($el, [string]$label) {
  if (-not $el) { Beat ('  ' + $label + ': element not found'); return $false }
  $en = $null; try { $en = $el.Current.IsEnabled } catch { }
  try { $el.SetFocus(); Beat ('  focused ' + $label + ' (enabled=' + $en + ')') } catch { Beat ('  could not focus ' + $label + ': ' + $_.Exception.Message); return $false }
  Start-Sleep -Milliseconds 400
  [KB]::Space()
  Start-Sleep -Milliseconds 600
  [KB]::Enter()
  Start-Sleep -Seconds 2
  Beat ('  pressed Space then Enter on ' + $label)
  return $true
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('kbd-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Windows-Sweep([string]$tag) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
  Beat ('  every top-level window on the desktop (' + $tag + '): ' + $all.Count)
  $rows = @()
  foreach ($w in $all) {
    $n=''; $cls=''; $ct=''; $pid2=0; $r=$null
    try { $n = $w.Current.Name } catch { }; try { $cls = $w.Current.ClassName } catch { }; try { $ct = $w.Current.ControlType.ProgrammaticName } catch { }
    try { $pid2 = $w.Current.ProcessId } catch { }; try { $r = $w.Current.BoundingRectangle } catch { }
    if (-not $n) { continue }
    $rows += [pscustomobject]@{ El = $w; Name = $n; Class = $cls; Type = ($ct -replace 'ControlType\.', ''); Pid = $pid2; W = [int]$r.Width; H = [int]$r.Height }
  }
  foreach ($r0 in $rows) {
    Beat ('    pid ' + $r0.Pid + ' ' + $r0.Type + ' [' + $r0.Name + '] class ' + $r0.Class + ' ' + $r0.W + 'x' + $r0.H)
    if ($r0.Type -match 'Dialog') {
      foreach ($k in $r0.El.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $kn=''; $kt=''; try { $kn = $k.Current.Name } catch { }; try { $kt = $k.Current.ControlType.ProgrammaticName } catch { }
        if ($kn) { Beat ('      in the dialog: ' + ($kt -replace 'ControlType\.', '') + ' [' + $kn + ']') }
      }
    }
  }
  return $rows
}

Beat ('K0: keyboard presses, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'kbd.zip') -UseBasicParsing -TimeoutSec 900
$zip = Join-Path $env:RUNNER_TEMP 'kbd.zip'
Beat ('  downloaded: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower())
$root = Join-Path $env:RUNNER_TEMP 'kbd'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$setup = Join-Path $root 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'kbd-install.txt')
Beat ('  install exit code: ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $procId = 0; $t = 0
while ($t -lt 150 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id; if ($x) { $w = $x; $procId = $pp.Id; Beat ('  frame after ' + $t + ' s, [' + $x.Current.Name + '], pid ' + $pp.Id); break } } }
if (-not $w) { Beat '  no frame window'; Rec 'no frame'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 3

Beat 'K1: the rail, by keyboard'
$h0 = Header $w
Beat ('  the page before any press: [' + $h0 + ']')
foreach ($pg in @('Theme Engine', 'Skins', 'Desktop', 'Dashboard')) {
  $el = Find-El $w $pg 'Button'
  if (-not $el) { Beat ('  no rail button [' + $pg + ']'); continue }
  Focus-Press $el ('rail ' + $pg) | Out-Null
  Beat ('  after ' + $pg + ' the header reads [' + (Header $w) + ']')
  Rec ('rail ' + $pg + ' -> ' + (Header $w))
  Capture ('rail-' + ($pg -replace ' ', '-'))
}

Beat 'K2: the tile, by keyboard'
$el = Find-El $w 'Theme Engine' 'Button'
Focus-Press $el 'rail Theme Engine' | Out-Null
Start-Sleep -Seconds 2
$namesBefore = Names $w
$hadSection = ($namesBefore | Where-Object { $_ -match '(?i)BUNDLED WALLPAPERS' }).Count -gt 0
Beat ('  the BUNDLED WALLPAPERS heading present before the tile press: ' + $hadSection)
$tile = Find-El $w '4K wallpapers' 'Button'
Focus-Press $tile 'the 4K wallpapers tile' | Out-Null
Start-Sleep -Seconds 3
$namesAfter = Names $w
$hasCaption = ($namesAfter | Where-Object { $_ -match '(?i)Reading from the package' }).Count -gt 0
Beat ('  the caption present after the tile press: ' + $hasCaption)
Beat ('  names gained: ' + (($namesAfter | Where-Object { $namesBefore -notcontains $_ } | Select-Object -First 8) -join ' | '))
Capture 'after-tile'
$btn = Find-El $w 'Set as desktop wallpaper' 'Button'
if ($btn) { Beat ('  the apply button: enabled=' + $btn.Current.IsEnabled + ', offscreen=' + $btn.Current.IsOffscreen) } else { Beat '  the apply button is not on the page' }

Beat 'K3: Fit, by its own element'
$fit = Find-El $w 'Fit' 'Button|MenuButton|ToggleButton|Text|ComboBox'
if ($fit) {
  Beat ('  Fit control: type ' + ($fit.Current.ControlType.ProgrammaticName -replace 'ControlType\.', '') + ' enabled=' + $fit.Current.IsEnabled)
  Focus-Press $fit 'Fit' | Out-Null
  Capture 'after-fit'
} else { Beat '  no Fit control found' }

Beat 'K4: the apply, by keyboard, with the dialog sweep'
$regBefore = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Beat ('  registry before: ' + $regBefore)
$before = Get-Date
$btn = Find-El $w 'Set as desktop wallpaper' 'Button'
$pressed = Focus-Press $btn 'Set as desktop wallpaper'
Start-Sleep -Seconds 2
$rows = Windows-Sweep 'after the keyboard press'
$dlg = $rows | Where-Object { $_.Type -match 'Dialog' } | Select-Object -First 1
if ($dlg) {
  Beat ('  a dialog appeared: [' + $dlg.Name + ']')
  $ok = Find-El $dlg.El 'OK' 'Button'
  if (-not $ok) { $ok = Find-El $dlg.El 'Ok' 'Button' }
  if (-not $ok) { $ok = Find-El $dlg.El 'Yes' 'Button' }
  Focus-Press $ok 'the dialog OK' | Out-Null
  Start-Sleep -Seconds 6
  Capture 'after-ok'
} else { Beat '  no dialog window appeared after the keyboard press' }
Start-Sleep -Seconds 4
$regAfter = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
Beat ('  registry after: ' + $regAfter)
Rec ('registry after ' + $regAfter)
if ($regAfter -and (Test-Path $regAfter)) { $f = Get-Item $regAfter; $img = [System.Drawing.Image]::FromFile($f.FullName); Beat ('    ' + $f.FullName + ', ' + $f.Length + ' bytes, ' + $img.Width + 'x' + $img.Height + ' px, sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()); $img.Dispose() }
$p2 = $null
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p2 = $c[0].FullName; break } } }
if ($p2) {
  Beat '  the log since before the press:'
  foreach ($l in @(Get-Content $p2 -ErrorAction SilentlyContinue | Select-Object -Last 200)) {
    if ($l -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') { $ts = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null); if ($ts -ge $before.AddSeconds(-2)) { Beat ('    ' + $l) } }
  }
}

Beat 'K5: the studio entry point, by keyboard'
foreach ($pg in @('Skins', 'Desktop', 'Theme Engine')) {
  $el = Find-El $w $pg 'Button'
  Focus-Press $el ('rail ' + $pg) | Out-Null
  $h = Header $w
  Beat ('  page ' + $pg + ' header [' + $h + ']')
  $hn = ($h -replace '[^A-Za-z]', '').ToLower()
  $pn = ($pg -replace '[^A-Za-z]', '').ToLower()
  $aliases = @{ 'skins' = 'applicationskinlibrary'; 'desktop' = 'desktopcustomisation'; 'themeengine' = 'themeengine' }
  $okTitle = ($hn -like ('*' + $pn + '*')) -or ($aliases.ContainsKey($pn) -and $hn -like ('*' + $aliases[$pn] + '*'))
  if (-not $okTitle) { Beat ('  the title did not change to ' + $pg + ', so nothing on it is pressed'); continue }
  $rail = @('Minimize','Maximize','Close','Dashboard','Theme Engine','Skins','Desktop','Window chrome','Files','Automation','Clipboard Center','Start X','Launcher','Profiles','Recovery & Backup','System Info','Settings','About','increment','decrement','Change theme')
  $btnNames = @()
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and ($t -replace 'ControlType\.', '') -match 'Button|MenuButton|ToggleButton|SplitButton|Hyperlink' -and $rail -notcontains $n.Trim()) { $btnNames += $n.Trim() }
  }
  $btnNames = @($btnNames | Sort-Object -Unique)
  $studioish = @($btnNames | Where-Object { $_ -match '(?i)studio|editor|customise|layout|canvas|advanced|forge|workshop' })
  $rest = @($btnNames | Where-Object { $_ -notmatch '(?i)studio|editor|customise|layout|canvas|advanced|forge|workshop' })
  $ordered = @($studioish) + @($rest)
  Beat ('    ' + $btnNames.Count + ' non-rail controls on ' + $pg + '; pressing ' + [Math]::Min(18, $ordered.Count) + ' of them: ' + (($ordered | Select-Object -First 18) -join ' | '))
  $k = 0
  foreach ($b in $ordered) {
    if ($k -ge 18) { break }
    $k++
    $e2 = Find-El $w $b 'Button|MenuButton|ToggleButton|SplitButton|Hyperlink'
    if (-not $e2) { continue }
    $hBefore = Header $w
    Focus-Press $e2 ('on ' + $pg + ': ' + $b) | Out-Null
    $hAfter = Header $w
    Beat ('    pressed [' + $b + '] -> header [' + $hAfter + ']')
    Rec ('press ' + $b + ' on ' + $pg + ' -> ' + $hAfter)
    if ($hAfter -ne $hBefore) {
      Capture ('view-' + ($pg -replace ' ', '-') + '-' + ($b -replace '[^A-Za-z0-9]', '-'))
      foreach ($e3 in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $n3=''; try { $n3 = $e3.Current.Name } catch { }
        if ($n3 -and $n3 -match '(?i)canvas|snap|layer|undo|redo|save layout|studio') { Beat ('      view control: ' + $n3) }
      }
      # go back to the page and carry on
      Focus-Press (Find-El $w $pg 'Button') ('rail ' + $pg) | Out-Null
      Start-Sleep -Seconds 1
    }
  }
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
