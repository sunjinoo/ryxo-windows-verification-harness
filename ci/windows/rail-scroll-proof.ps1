<#
One size, one edition, and the app's own log read in full.

The earlier settings runs printed only the last fifteen lines that matched a pattern, so a SCROLL or RAILWHEEL line
written earlier in the same run could not be read. This script does the opposite: it copies the app's whole log into
the artifact folder, and after every single wheel notch it prints the bytes the app appended, verbatim.

Three notches, two seconds apart, cursor inside the rail at x = window left + 120. Then every top-level window with
its rect, style hex, extended style hex, the click-through bit 0x20, the layered bit 0x80000 and whether it is visible.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-railscroll.txt'
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class RS {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
    public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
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
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

  public static string SetMode(int w, int h) {
    DEVMODE t = new DEVMODE(); t.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    int i = 0; bool found = false;
    while (true) {
      DEVMODE q = new DEVMODE(); q.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettingsW(null, i, ref q)) { break; }
      if (q.dmPelsWidth == w && q.dmPelsHeight == h) { t = q; found = true; break; }
      i = i + 1;
    }
    if (!found) { return "the driver does not report " + w + "x" + h; }
    t.dmFields = 0x80000 | 0x100000;
    int rc = ChangeDisplaySettingsW(ref t, 0);
    return "ChangeDisplaySettings to " + w + "x" + h + " returned " + rc + " (0 means applied), screen now " + GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
  }
  public static string Screen() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
  public static void Wheel(int x, int y, int notches) {
    SetCursorPos(x, y);
    for (int i = 0; i < Math.Abs(notches); i++) { mouse_event(0x0800, 0, 0, (notches < 0 ? -120 : 120), IntPtr.Zero); }
  }
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static bool Focus(long h) { return SetForegroundWindow(new IntPtr(h)); }
  public static void WheelOne(int x, int y, int dir) {
    SetCursorPos(x, y);
    mouse_event(0x0800, 0, 0, (dir < 0 ? -120 : 120), IntPtr.Zero);
  }
  private static List<string> all;
  private static bool Cb(IntPtr h, IntPtr l) {
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    long style = GetWindowLongPtr(h, -16).ToInt64();
    long ex = GetWindowLongPtr(h, -20).ToInt64();
    all.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + style.ToString("X8") + "|" + ex.ToString("X8") + "|" + (IsWindowVisible(h) ? "visible" : "hidden"));
    return true;
  }
  public static string[] All() {
    all = new List<string>();
    EnumWindows(new EnumProc(Cb), IntPtr.Zero);
    return all.ToArray();
  }
}
'@
Add-Type -TypeDefinition $code -ReferencedAssemblies System.Drawing

function Shot([string]$name) {
  $sc = [DS.RS]::Screen().Split('x')
  $b = New-Object System.Drawing.Bitmap([int]$sc[0], [int]$sc[1])
  $g = [System.Drawing.Graphics]::FromImage($b)
  $g.CopyFromScreen(0, 0, 0, 0, $b.Size)
  $p = Join-Path $OutDir $name
  $b.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $b.Dispose()
  Beat ('  captured ' + $p)
}

Beat 'X0: this machine, the package, and where the app keeps its log'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  screen: ' + [DS.Screen]::Screen())
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
$log = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
$stateDir = Join-Path $env:APPDATA 'Ryxo'
Beat ('  the app log will be at: ' + $log)

Beat 'X1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    out: ' + $l) }

Beat 'X2: the desktop at 1280x800'
Beat ('  ' + [DS.Screen]::SetMode(1280, 800))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS.Screen]::Screen())

Beat 'X3: start the app the way a buyer does, and wait for its window'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
if (-not (Test-Path $lnk)) { Beat ('  there is no start menu shortcut at ' + $lnk); Beat 'done'; exit 0 }
$sp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut, pid ' + $sp.Id)
$win = $null; $t = 0
while ($t -lt 60) {
  Start-Sleep -Seconds 1; $t = $t + 1
  $win = @([DS.RS]::All() | Where-Object { $_ -match 'GlassWndClass' -and $_ -match 'Ryxo' } | Select-Object -First 1)
  if ($win.Count -gt 0 -and $win[0]) { break }
}
if (-not $win -or -not $win[0]) { Beat '  no app window appeared within 60 s'; Beat 'done'; exit 0 }
$q = $win[0].Split('|'); $r = $q[4].Split(',')
$left = [int]$r[0]; $top = [int]$r[1]; $right = [int]$r[2]; $bottom = [int]$r[3]
Beat ('  the app window after ' + $t + ' s: hwnd ' + $q[0] + ', pid ' + $q[1] + ', class ' + $q[2] + ', title ' + $q[3] + ', rect ' + $q[4])
Beat ('  window style ' + $q[5] + ', extended style ' + $q[6] + ', ' + $q[7])
Start-Sleep -Seconds 6
$settled = @([DS.RS]::All() | Where-Object { $_ -match 'GlassWndClass' -and $_ -match 'Ryxo' } | Select-Object -First 1)
if ($settled -and $settled[0]) {
  $q2 = $settled[0].Split('|'); $r2 = $q2[4].Split(',')
  Beat ('  the window once it settled: rect ' + $q2[4] + ', style ' + $q2[5] + ', extended style ' + $q2[6] + ', ' + $q2[7])
  $left = [int]$r2[0]; $top = [int]$r2[1]; $right = [int]$r2[2]; $bottom = [int]$r2[3]
}
Shot 'x3-dashboard.png'

Beat 'X3b: the app SURFACES block it writes at show, verbatim, before anything is touched'
if (Test-Path $log) {
  $sn = @(Select-String -Path $log -Pattern 'SURFACES')
  Beat ('  ' + $sn.Count + ' lines in the app log contain SURFACES')
  foreach ($l in $sn) { Beat ('    ' + $l.Line) }
} else { Beat '  the app log is not there yet' }

Beat 'X4: every top-level window on the desktop, with rect, style, click-through, layered, visible'
foreach ($w in [DS.RS]::All()) {
  $f = $w.Split('|')
  $ex = [Convert]::ToInt64($f[6], 16)
  $st = [Convert]::ToInt64($f[5], 16)
  $ct = if (($ex -band 0x20) -ne 0) { 'click-through' } else { 'not-click-through' }
  $ly = if (($ex -band 0x80000) -ne 0) { 'layered' } else { 'not-layered' }
  Beat ('  class [' + $f[2] + '] title [' + $f[3] + '] pid ' + $f[1] + ' rect ' + $f[4] + ' style ' + $f[5] + ' exstyle ' + $f[6] + ' ' + $ct + ' ' + $ly + ' ' + $f[7])
}

Beat 'X5: the app log as it stands before any wheel event'
$before = 0
if (Test-Path $log) {
  $before = (Get-Item $log).Length
  Beat ('  the log is ' + $before + ' bytes at ' + (Get-Item $log).LastWriteTime.ToString('HH:mm:ss.fff'))
  Beat ('  lines in it that contain SCROLL or RAILWHEEL, before the notches: ' + @(Select-String -Path $log -Pattern 'SCROLL|RAILWHEEL' -SimpleMatch:$false).Count)
  foreach ($l in @(Select-String -Path $log -Pattern 'SCROLL|RAILWHEEL')) { Beat ('    before: ' + $l.Line) }
} else { Beat ('  there is no log yet at ' + $log) }

Beat 'X6: three real notches, two seconds apart, cursor inside the rail at x = window left + 120'
$cx = $left + 120; $cy = [int](($top + $bottom) / 2)
Beat ('  the cursor goes to ' + $cx + ',' + $cy + ' (window left ' + $left + ', window rect ' + $left + ',' + $top + ',' + $right + ',' + $bottom + ')')
$prev = $before
for ($i = 1; $i -le 3; $i++) {
  $tn = Get-Date
  [DS.RS]::WheelOne($cx, $cy, -1)
  Beat ('  notch ' + $i + ' sent at ' + $tn.ToString('HH:mm:ss.fff') + ' (deltaY -120)')
  Start-Sleep -Seconds 2
  $now = 0
  if (Test-Path $log) { $now = (Get-Item $log).Length }
  Beat ('  the log is now ' + $now + ' bytes, ' + ($now - $prev) + ' bytes added since the notch')
  if ($now -gt $prev) {
    $fs = [System.IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
    $fs.Position = $prev
    $sr = New-Object System.IO.StreamReader($fs)
    $added = $sr.ReadToEnd()
    $sr.Close(); $fs.Close()
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
  } else { Beat '    added: nothing' }
  $prev = $now
  Shot ('x6-notch-' + $i + '.png')
}

Beat 'X6b: every SCROLL and RAILWHEEL line in the log so far, verbatim, whole path included'
if (Test-Path $log) {
  $sc = @(Select-String -Path $log -Pattern 'SCROLL|RAILWHEEL')
  Beat ('  ' + $sc.Count + ' lines match SCROLL or RAILWHEEL after the three notches')
  foreach ($l in $sc) { Beat ('    ' + $l.Line) }
}

Beat 'X7: Tab once, then Page Down three times, with the app window focused'
[DS.RS]::Focus([long]$q[0]) | Out-Null
Start-Sleep -Milliseconds 500
$prev2 = 0
if (Test-Path $log) { $prev2 = (Get-Item $log).Length }
[System.Windows.Forms.SendKeys]::SendWait('{TAB}')
Beat ('  Tab sent at ' + (Get-Date -Format 'HH:mm:ss.fff'))
Start-Sleep -Seconds 2
$now2 = 0; if (Test-Path $log) { $now2 = (Get-Item $log).Length }
Beat ('  the log is now ' + $now2 + ' bytes, ' + ($now2 - $prev2) + ' bytes added since Tab')
if ($now2 -gt $prev2) {
  $fs = [System.IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev2
  $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
  foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
}
$prev2 = $now2
for ($k = 1; $k -le 3; $k++) {
  [System.Windows.Forms.SendKeys]::SendWait('{PGDN}')
  Beat ('  Page Down ' + $k + ' sent at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  Start-Sleep -Seconds 2
  $now3 = 0; if (Test-Path $log) { $now3 = (Get-Item $log).Length }
  Beat ('  the log is now ' + $now3 + ' bytes, ' + ($now3 - $prev2) + ' bytes added since that press')
  if ($now3 -gt $prev2) {
    $fs = [System.IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev2
    $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
  }
  $prev2 = $now3
}
Shot 'x7-after-keys.png'
Beat '  where the Settings item is now, read from the accessibility tree'
try {
  Add-Type -AssemblyName UIAutomationClient
  Add-Type -AssemblyName UIAutomationTypes
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  $found = $false
  foreach ($ap in @(Get-Process javaw, java -ErrorAction SilentlyContinue)) {
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $ap.Id)
    foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($el.Current.ControlType.ProgrammaticName -match 'Button' -and $el.Current.Name -match '^\s*Settings\s*$') {
          $r = $el.Current.BoundingRectangle
          $found = $true
          Beat ('    Settings button at y ' + [int]$r.Y + ' h ' + [int]$r.Height + ', x ' + [int]$r.X + '; the app window bottom is ' + $bottom + ': ' + $(if (([int]$r.Y + [int]$r.Height) -le $bottom) { 'inside the window now' } else { 'still below the visible edge' }))
        }
      }
    }
  }
  if (-not $found) { Beat '    no Button named Settings was found in the app tree' }
} catch { Beat ('    the accessibility tree could not be read: ' + $_.Exception.Message) }

Beat 'X8: the whole log copied out, so it survives this runner'
if (Test-Path $log) {
  $dst = Join-Path $OutDir 'ryxo-app-log.txt'
  Copy-Item $log $dst -Force
  Beat ('  copied ' + (Get-Item $dst).Length + ' bytes to ' + $dst)
  $all = @(Select-String -Path $log -Pattern 'SCROLL|RAILWHEEL|RAILKEY|SURFACES')
  Beat ('  the whole log: ' + @(Get-Content $log).Count + ' lines, ' + $all.Count + ' of them contain SCROLL, RAILWHEEL, RAILKEY or SURFACES')
  foreach ($l in $all) { Beat ('    whole-log: ' + $l.Line) }
  Beat '  the last 25 lines of the whole log, verbatim:'
  foreach ($l in @(Get-Content $log | Select-Object -Last 25)) { Beat ('    tail: ' + $l) }
} else { Beat '  there is no log to copy' }

Beat 'X9: every top-level window again, after the notches and the keys'
foreach ($w in [DS.RS]::All()) {
  $f = $w.Split('|')
  $ex = [Convert]::ToInt64($f[6], 16)
  $ct = if (($ex -band 0x20) -ne 0) { 'click-through' } else { 'not-click-through' }
  $ly = if (($ex -band 0x80000) -ne 0) { 'layered' } else { 'not-layered' }
  Beat ('  class [' + $f[2] + '] title [' + $f[3] + '] pid ' + $f[1] + ' rect ' + $f[4] + ' style ' + $f[5] + ' exstyle ' + $f[6] + ' ' + $ct + ' ' + $ly + ' ' + $f[7])
}
Shot 'x9-after.png'
Beat 'done'
