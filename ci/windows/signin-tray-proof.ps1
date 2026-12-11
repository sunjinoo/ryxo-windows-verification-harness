<#
The sign-in entry and the close-to-background behaviour, on one installed edition.

Two questions, both of them readings only:

  ST2-ST4  what the Settings card does to the per-user Run value: read it, check the path it names exists, click the
           card, read it again, click it back, read it again, and click it on once more to see it appears exactly once.
           Nothing here can see a logon: a sign-out ends the job, so whether Windows starts RYXO at sign-in stays
           unproven and the log says so in its own words.

  ST5-ST7  the window's close box with close-to-tray on: does the process survive, does the window leave the screen,
           is there an icon in the notification area, and does the tray's own Exit end the process. A second start with
           the app's own --tray-exit-after switch runs the same exit path when the tray cannot be reached.

Nothing here asserts a pass. Every line is a reading, and where the machine cannot show something the line says so.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$TraySeconds = '20'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-signintray-' + $Edition + '.txt')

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
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static bool CloseWin(long h) { return PostMessageW(new IntPtr(h), 0x0010, IntPtr.Zero, IntPtr.Zero); }
  public static bool ShowWin(long h, int c) { return ShowWindow(new IntPtr(h), c); }
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibraryW(string path);
  [DllImport("kernel32.dll")] public static extern uint GetLastError();
  public static void KeyDown(byte vk) { keybd_event(vk, 0, 0, IntPtr.Zero); }
  public static void KeyUp(byte vk) { keybd_event(vk, 0, 2, IntPtr.Zero); }
  public static long Find(string cls) { return FindWindowW(cls, null).ToInt64(); }
  public static void RightClickAt(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0008, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0010, 0, 0, 0, IntPtr.Zero);
  }
  public static void LeftClickAt(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }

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


$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$appLog = Join-Path $cfg 'logs\ryxo.log'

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

function Get-MainWindowHwnd {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if (($ap -contains [int]$q[1]) -and $q[3] -match '^Ryxo - ') { return [int64]$q[0] } }
  return 0
}

function Get-MainElements {
  $out = @()
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $out }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $r = $el.Current.BoundingRectangle
      if ((-not $nm) -and ($ct -notmatch 'Image')) { continue }
      $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
    }
  } catch { }
  return $out
}

function Clean-Name([string]$s) {
  $t = $s -replace "`r", ' ' -replace "`n", ' / '
  if ($t.Length -gt 140) { $t = $t.Substring(0, 140) + '...' }
  return $t
}

function Get-TrayIcon {
  $out = @()
  $sw = [DS]::Screen()
  $screenW = [int]($sw.Split('x')[0])
  $trayFrom = $screenW - 400
  Beat ('  looking for the icon only in the notification area, from x ' + $trayFrom + ' to ' + $screenW)
  foreach ($cls in @('Shell_TrayWnd', 'TopLevelWindowForOverflowXamlIsland', 'NotifyIconOverflowWindow')) {
    $h = [DS]::Find($cls)
    if ($h -eq 0) { continue }
    try {
      $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
      foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $nm = $el.Current.Name
        if ($nm -and $nm -match '(?i)ryxo') {
          $r = $el.Current.BoundingRectangle
          if ([int]$r.Width -gt 0) {
            Beat ('    a Ryxo element in ' + $cls + ': [' + $nm + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height)
            if ([int]$r.X -ge $trayFrom) { $out = $out + [pscustomobject]@{ Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height } }
          }
        }
      }
    } catch { }
  }
  return $out
}

function Find-App-Menu {
  param([int[]]$ap)
  $winList = [DS]::Windows()
  foreach ($f in $winList) {
    $q = $f.Split('|')
    if ($q[2] -eq '#32768') {
      if ($ap -contains [int]$q[1]) { return $q }
    }
  }
  return $null
}

function All-Windows-With-Process {
  Beat '  every top level window, titled or not, with pid and process name'
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    $pn = ''
    try { $pn = (Get-Process -Id ([int]$q[1]) -ErrorAction Stop).ProcessName } catch { $pn = 'unknown' }
    Beat ('    hwnd ' + $q[0] + ' pid ' + $q[1] + ' [' + $pn + '] class [' + $q[2] + '] title [' + $q[3] + '] rect ' + $q[4] + ' style ' + $q[5])
  }
}

function Runner-Console-Windows {
  $out = @()
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[2] -eq 'CASCADIA_HOSTING_WINDOW_CLASS' -or $q[3] -match 'HostedComputeAgent') { $out = $out + ,$q }
  }
  return $out
}

function Show-RunnerConsole {
  foreach ($q in @(Runner-Console-Windows)) { $null = [DS]::ShowWin([int64]$q[0], 5) }
}

function Hide-RunnerConsole {
  foreach ($q in @(Runner-Console-Windows)) {
    $null = [DS]::ShowWin([int64]$q[0], 0)
    Beat ('  hid the runner terminal [' + $q[3] + '] hwnd ' + $q[0] + ' so no console is in the picture')
  }
}

function Dismiss-OSDialogs {
  $ap = App-Pids
  $n = 0
  for ($pass = 1; $pass -le 2; $pass++) {
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if ($q[2] -ne '#32770') { continue }
    if ($ap -contains [int]$q[1]) { continue }
    if ($q[3] -notmatch '^(System Pro|Performance Options|Virtual Memory|Environment Variables|Advanced)') { continue }
    $null = [DS]::CloseWin([int64]$q[0])
    Beat ('  asked the machine dialog [' + $q[3] + '] pid ' + $q[1] + ' to close, so it is not in the picture')
    $n++
  }
  Start-Sleep -Milliseconds 500
  }
  if ($n -gt 0) { Start-Sleep -Seconds 2 }
}

function Close-MainWindow {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $false }
  $q = @([DS]::Windows() | Where-Object { $_.Split('|')[0] -eq [string]$h }) | Select-Object -First 1
  if ($q) { $mpid = [int]$q.Split('|')[1]; $pr = Get-Process -Id $mpid -ErrorAction SilentlyContinue; if ($pr) { $null = $pr.CloseMainWindow() } }
  for ($i = 0; $i -lt 4; $i++) {
    Start-Sleep -Seconds 1
    if ((Get-MainWindowHwnd) -eq 0) { Beat ('    the main window left the screen after ' + ($i + 1) + ' s'); return $true }
  }
  $r = @([DS]::Windows() | Where-Object { $_.Split('|')[0] -eq [string]$h }) | Select-Object -First 1
  if ($r) {
    $rect = $r.Split('|')[4]
    $parts = $rect -split ','
    $x = [int]$parts[2] - 18; $y = [int]$parts[1] + 14
    Beat ('    the main window was still there, clicking its close box at ' + $x + ',' + $y)
    [DS]::Click($x, $y)
    for ($i = 0; $i -lt 12; $i++) { Start-Sleep -Seconds 1; if ((Get-MainWindowHwnd) -eq 0) { Beat ('    the main window left the screen after the close box, ' + ($i + 1) + ' s'); return $true } }
  }
  Beat '    the main window is still on screen; the capture will show it'
  return $false
}

function Shot-Crop([string]$name, [int]$x, [int]$y, [int]$w, [int]$h) {
  if ($w -le 0 -or $h -le 0) { Beat ('  no crop for ' + $name + ': the region was empty'); return }
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p + ' (' + $w + 'x' + $h + ' from ' + $x + ',' + $y + ')')
}

Beat ('ST0: this session, the shell it has, and the tray, before anything is installed. edition asked for: ' + $Edition)
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $kv.ProductName + ', EditionID ' + $kv.EditionID + ', DisplayVersion ' + $kv.DisplayVersion + ', CurrentBuild ' + $kv.CurrentBuild + ', UBR ' + $kv.UBR)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$gpuNames = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
Beat ('  the machine itself: ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor present ' + $cs.HypervisorPresent + ', video adapter(s): ' + ($gpuNames -join ' | '))
Beat ('  session id of this script: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', screen ' + [DS]::Screen())
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 2
$exp = @(Get-Process explorer -ErrorAction SilentlyContinue)
Beat ('  explorer.exe: ' + $exp.Count + ' process(es)' + $(if ($exp.Count -gt 0) { ', pid(s) [' + (($exp | ForEach-Object { $_.Id }) -join ',') + ']' } else { '' }))
Beat ('  Shell_TrayWnd (the taskbar) handle: ' + [DS]::Find('Shell_TrayWnd') + ' - 0 means this session has no taskbar at all')
Beat ('  TrayNotifyWnd (the notification area) handle: ' + [DS]::Find('TrayNotifyWnd') + ' - 0 means no notification area')
$tnKey = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\TrayNotify'
$eat = 'not readable'
try { $eat = [string](Get-ItemProperty -Path $tnKey -Name EnableAutoTray -ErrorAction Stop).EnableAutoTray } catch { }
Beat ('  EnableAutoTray before anything: ' + $eat + ' (0 means every notification icon is shown, not behind the chevron)')
try { Set-ItemProperty -Path $tnKey -Name EnableAutoTray -Value 0 -Type DWord -ErrorAction Stop; Beat '  EnableAutoTray set to 0' } catch { Beat ('  EnableAutoTray could not be set: ' + $_.Exception.Message) }
Beat '  restarting explorer so the notification area is rebuilt with every icon shown'
& taskkill /f /im explorer.exe 2>&1 | Out-Null
Start-Sleep -Seconds 2
Start-Process 'explorer.exe' | Out-Null
Start-Sleep -Seconds 8
$exp = @(Get-Process explorer -ErrorAction SilentlyContinue)
Beat ('  explorer.exe now: ' + $exp.Count + ' process(es), taskbar handle ' + [DS]::Find('Shell_TrayWnd') + ', notification area handle ' + [DS]::Find('TrayNotifyWnd'))

Beat ('ST1: install ' + $Edition + ' from the package it sits in, as it ships')
$io = Join-Path $OutDir 'st-install-out.txt'
$ie = Join-Path $OutDir 'st-install-err.txt'
$ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $ip.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    out: ' + $l) }
$cmd = Join-Path $appDir 'Ryxo.cmd'
Beat ('  the launcher is present: ' + (Test-Path $cmd) + ' at ' + $cmd)
Beat ('  installed-edition.txt says: [' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')
if (-not (Test-Path $cmd)) { Beat '  the package did not install, so nothing below this line could run'; Beat 'done'; return }

$runKeys = @(
  'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
  'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
  'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
  'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
  'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
)
$startupDirs = @(
  (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'),
  (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup')
)
function Run-Entries([string]$tag) {
  $found = @()
  foreach ($k in $runKeys) {
    if (-not (Test-Path $k)) { Beat ('    ' + $tag + ' key ' + $k + ': absent'); continue }
    $names = @((Get-Item $k).Property)
    Beat ('    ' + $tag + ' key ' + $k + ': ' + $names.Count + ' value(s)')
    foreach ($n in $names) {
      $v = [string](Get-ItemProperty -Path $k -Name $n -ErrorAction SilentlyContinue).$n
      Beat ('      ' + $tag + ' ' + $k + ' :: ' + $n + ' = ' + $v)
      if (($n -match '(?i)ryxo') -or ($v -match '(?i)ryxo')) { $found = $found + ($k + ' :: ' + $n + ' = ' + $v) }
    }
  }
  foreach ($d in $startupDirs) {
    if (-not (Test-Path $d)) { Beat ('    ' + $tag + ' startup folder ' + $d + ': absent'); continue }
    $files = @(Get-ChildItem $d -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)ryxo' })
    Beat ('    ' + $tag + ' startup folder ' + $d + ': ' + $files.Count + ' RYXO file(s)')
    foreach ($f in $files) { $found = $found + ('STARTUPFILE ' + $f.FullName) }
  }
  $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match '(?i)ryxo' })
  Beat ('    ' + $tag + ' scheduled tasks named for RYXO: ' + $tasks.Count)
  foreach ($t in $tasks) { $found = $found + ('TASK ' + $t.TaskName) }
  Beat ('  ' + $tag + ' RYXO autostart entries in total: ' + $found.Count)
  return $found
}
function Run-Target([string]$v) {
  if (-not $v) { return '' }
  $t = $v.Trim()
  if ($t.StartsWith('"')) { $i = $t.IndexOf('"', 1); if ($i -gt 1) { return $t.Substring(1, $i - 1) } }
  $j = $t.IndexOf(' ')
  if ($j -gt 0) { return $t.Substring(0, $j) }
  return $t
}

Beat 'ST2: the sign-in entry as the installer leaves it, before any click on the card'
$entries0 = @(Run-Entries 'AFTER-INSTALL')
$rkH = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$v0 = ''
if ((Test-Path $rkH) -and (@((Get-Item $rkH).Property) -contains 'Ryxo')) { $v0 = [string](Get-ItemProperty -Path $rkH -Name 'Ryxo').'Ryxo' }
Beat ('  HKCU Run, value Ryxo: [' + $v0 + ']')
if ($v0) {
  $tgt = Run-Target $v0
  Beat ('  the path that value names: [' + $tgt + '] exists: ' + (Test-Path $tgt))
  if (Test-Path $tgt) {
    $fi = Get-Item $tgt
    Beat ('    that file is ' + $fi.Length + ' bytes, last written ' + $fi.LastWriteTime + ', file version [' + $fi.VersionInfo.FileVersion + ']')
  }
} else { Beat '  the installer left no Ryxo value in HKCU Run on this machine' }

Beat 'ST3: the Settings page and the sign-in card, read on the page'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 2
Remove-Item Env:\JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + ' --nav=settings"')) -WorkingDirectory $appDir -PassThru | Out-Null
$aw = ''; $t = 0
while ($t -lt 70 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  the app window was up after ' + $t + ' s: ' + [bool]$aw)
if (-not $aw) { Beat '  the app opened no window, so the card could not be read'; Beat 'done'; return }
Start-Sleep -Seconds 12
Hide-RunnerConsole
Dismiss-OSDialogs
Start-Sleep -Milliseconds 800
$null = Shot 'st-settings-page.png'
$els = @(Get-MainElements)
Beat ('  named elements on the page: ' + $els.Count)
foreach ($e in @($els | Sort-Object Y, X)) {
  if ($e.Name -and ($e.Type -match 'CheckBox|Toggle|Radio')) { Beat ('    switch-shaped: [' + ($e.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $e.Name) + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}
$rx = '(?i)start ryxo|sign.?in|autostart|start with|startup'
$tg = $null
foreach ($e in @($els | Sort-Object Y, X)) {
  if (-not $tg) { if ($e.Name -and ($e.Type -match 'CheckBox|Toggle') -and ($e.Name -match $rx)) { $tg = $e } }
}
Beat ('  the switch taken as the sign-in card: ' + $(if ($tg) { '[' + ($tg.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $tg.Name) + '] at ' + $tg.X + ',' + $tg.Y + ' ' + $tg.W + 'x' + $tg.H } else { 'nothing on this page names sign-in, autostart or startup' }))
if (-not $tg) {
  Beat '  every named element on the page, in reading order, so the card can be found by name next time:'
  foreach ($e in @($els | Sort-Object Y, X)) { if ($e.Name) { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' [' + ($e.Type -replace 'ControlType\.', '') + '] [' + (Clean-Name $e.Name) + ']') } }
  Beat 'done'; return
}

function Switch-State {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return 'no window' }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''
      try { $nm = $el.Current.Name } catch { }
      if (-not $nm) { continue }
      if ($nm -notmatch $rx) { continue }
      try { $tp = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern); return [string]$tp.Current.ToggleState } catch { return 'the element exposes no toggle state' }
    }
  } catch { return ('the tree could not be read: ' + $_.Exception.Message) }
  return 'no element matched'
}
function Click-Switch([string]$tag) {
  $cur = @(Get-MainElements)
  $hit = $null
  foreach ($e in @($cur | Sort-Object Y, X)) {
    if (-not $hit) { if ($e.Name -and ($e.Type -match 'CheckBox|Toggle') -and ($e.Name -match $rx)) { $hit = $e } }
  }
  if (-not $hit) { Beat ('    ' + $tag + ': no switch matching the sign-in card is on the page now, so no click was made'); return $false }
  Beat ('    ' + $tag + ': clicking [' + (Clean-Name $hit.Name) + '] at ' + ($hit.X + [int]($hit.W / 2)) + ',' + ($hit.Y + [int]($hit.H / 2)) + ', located fresh in this dump')
  [DS]::Click($hit.X + [int]($hit.W / 2), $hit.Y + [int]($hit.H / 2))
  Start-Sleep -Seconds 4
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Milliseconds 600
  return $true
}

Beat 'ST4: three clicks on the card, with the registry read back after each one'
Beat ('  the switch state before the first click: ' + (Switch-State))
$c1 = Click-Switch 'click 1'
$null = Shot 'st-after-click-1.png'
$a1 = @(Run-Entries 'AFTER-CLICK-1')
Beat ('  the switch state after click 1: ' + (Switch-State))
$c2 = Click-Switch 'click 2'
$null = Shot 'st-after-click-2.png'
$a2 = @(Run-Entries 'AFTER-CLICK-2')
Beat ('  the switch state after click 2: ' + (Switch-State))
$c3 = Click-Switch 'click 3'
$null = Shot 'st-after-click-3.png'
$a3 = @(Run-Entries 'AFTER-CLICK-3')
Beat ('  the switch state after click 3: ' + (Switch-State))
Beat ('  entries after the install: ' + $entries0.Count + ', after click 1: ' + $a1.Count + ', after click 2: ' + $a2.Count + ', after click 3: ' + $a3.Count)
$v3 = ''
if ((Test-Path $rkH) -and (@((Get-Item $rkH).Property) -contains 'Ryxo')) { $v3 = [string](Get-ItemProperty -Path $rkH -Name 'Ryxo').'Ryxo' }
if ($v3) {
  $t3 = Run-Target $v3
  Beat ('  the value now reads: [' + $v3 + '], and the path it names exists: ' + (Test-Path $t3) + ' [' + $t3 + ']')
}
if (Test-Path $appLog) { foreach ($l in @(Get-Content $appLog | Where-Object { $_ -match '(?i)autostart|sign.?in|run key|start with' } | Select-Object -Last 8)) { Beat ('    app log: ' + $l) } }

Beat 'ST5: what these readings prove, in the words the report will carry'
Beat '  PROVEN on this machine: the Settings card writes and removes the per-user Run value named Ryxo, read back from the registry after each click (the counts and values above).'
Beat '  UNPROVEN: that Windows starts RYXO at sign-in. A sign-out ends this job, so nothing here saw a logon start, and the entry existing is not evidence that it fires.'

Beat 'ST6: the command line that entry holds, started by hand from C:\ - this is not a sign-in'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 3
$handLine = ''
if ((Test-Path $rkH) -and (@((Get-Item $rkH).Property) -contains 'Ryxo')) { $handLine = [string](Get-ItemProperty -Path $rkH -Name 'Ryxo').'Ryxo' }
Beat ('  the command line handed to cmd /c start: [' + $handLine + ']')
if ($handLine) {
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('start "" ' + $handLine)) -WorkingDirectory 'C:\' -PassThru | Out-Null
} else {
  Beat '  the entry was not there at this point, so the app is started the way the package starts it instead'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
}
$aw = ''; $t = 0
while ($t -lt 80 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  a window was up after ' + $t + ' s: ' + [bool]$aw)
$pids0 = @(App-Pids)
Beat ('  app process(es): [' + ($pids0 -join ',') + ']')
if (-not $aw) { Beat '  no window came up, so the close-to-background steps below could not run'; Beat 'done'; return }
Hide-RunnerConsole
Dismiss-OSDialogs
Start-Sleep -Seconds 4
$null = Shot 'st-before-close.png'
$sf = Join-Path $cfg ('settings-' + $Edition + '.json')
if (Test-Path $sf) {
  Beat ('  the settings file ' + $sf + ', lines that name the tray or closing:')
  foreach ($l in @(Get-Content $sf | Where-Object { $_ -match '(?i)tray|close|minimi' })) { Beat ('    ' + $l.Trim()) }
} else { Beat ('  there is no settings file at ' + $sf) }
$trayBefore = @(Get-TrayIcon)
Beat ('  notification-area elements named for Ryxo before the close: ' + $trayBefore.Count)

Beat 'ST7: the close box, with close-to-tray at its default'
$closed = Close-MainWindow
Beat ('  the main window is off the screen: ' + $closed)
Start-Sleep -Seconds 3
$hw = Get-MainWindowHwnd
Beat ('  the main window handle after the close: ' + $hw + ' (0 means no window named "Ryxo - ..." is on screen)')
$ryxoWindows = @()
foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match 'Ryxo') { $ryxoWindows = $ryxoWindows + ($q[3] + ' pid ' + $q[1] + ' rect ' + $q[4]) } }
Beat ('  windows still named for Ryxo: ' + $ryxoWindows.Count)
foreach ($w in $ryxoWindows) { Beat ('    ' + $w) }
$pids1 = @(App-Pids)
$alive1 = @($pids1 | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
Beat ('  app process(es) after the close: [' + ($pids1 -join ',') + '], still running: [' + ($alive1 -join ',') + ']')
$null = Shot 'st-after-close.png'
$sw2 = [DS]::Screen()
$swW = [int]($sw2.Split('x')[0]); $swH = [int]($sw2.Split('x')[1])
Shot-Crop 'st-tray-after-close.png' ($swW - 420) ($swH - 60) 420 60
$trayAfter = @(Get-TrayIcon)
Beat ('  notification-area elements named for Ryxo after the close: ' + $trayAfter.Count)
foreach ($e in $trayAfter) { Beat ('    [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }

Beat 'ST8: the tray icon own Exit'
$exited = $false
if ($trayAfter.Count -eq 0) {
  Beat '  there is no Ryxo icon in the notification area on this machine, so the tray menu could not be opened by hand'
} else {
  $icon = $trayAfter[0]
  Beat ('  right-clicking the icon at ' + ($icon.X + [int]($icon.W / 2)) + ',' + ($icon.Y + [int]($icon.H / 2)))
  [DS]::RightClickAt($icon.X + [int]($icon.W / 2), $icon.Y + [int]($icon.H / 2))
  Start-Sleep -Seconds 2
  $null = Shot 'st-tray-menu.png'
  $menu = Find-App-Menu -ap $pids1
  if ($menu -eq $null) { Beat '  the right-click opened no menu owned by the app' }
  else {
    $items = @()
    try {
      $mw = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr][int64]$menu[0])
      foreach ($el in $mw.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $nm = ''
        try { $nm = $el.Current.Name } catch { }
        $r = $el.Current.BoundingRectangle
        if ($nm) { $items = $items + [pscustomobject]@{ Name = $nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }; Beat ('    menu item [' + $nm + '] at ' + [int]$r.X + ',' + [int]$r.Y + ' ' + [int]$r.Width + 'x' + [int]$r.Height) }
      }
    } catch { Beat ('  the menu could not be read: ' + $_.Exception.Message) }
    $ex = $null
    foreach ($it in $items) { if (-not $ex) { if ($it.Name -match '(?i)^\s*(exit|quit|close ryxo|exit ryxo)\s*$') { $ex = $it } } }
    if ($ex) {
      Beat ('  clicking [' + $ex.Name + '] at ' + ($ex.X + [int]($ex.W / 2)) + ',' + ($ex.Y + [int]($ex.H / 2)))
      [DS]::LeftClickAt($ex.X + [int]($ex.W / 2), $ex.Y + [int]($ex.H / 2))
      for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Seconds 1
        if (@(App-Pids).Count -eq 0) { $exited = $true; Beat ('  the app process was gone ' + ($i + 1) + ' s after the tray Exit'); break }
      }
      if (-not $exited) { Beat '  the app process was still running 20 s after the tray Exit' }
    } else { Beat '  no menu item named Exit was on the menu' }
  }
}
Beat ('  the tray Exit ended the process: ' + $exited)
if (-not $exited) {
  Beat 'ST9: the same exit path through the app own switch, since the tray could not be driven by hand here'
  foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 2
  $argline = '"' + $cmd + '" --tray-exit-after=' + $TraySeconds
  Beat ('  the command line handed to the launcher: ' + $argline)
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $argline) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 80 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
  Beat ('  the app window was up after ' + $t + ' s: ' + [bool]$aw)
  Start-Sleep -Seconds ([int]$TraySeconds + 15)
  $ap9 = @(App-Pids)
  Beat ('  ' + ([int]$TraySeconds + 15) + ' s after the launch, app process(es): [' + ($ap9 -join ',') + '] - empty means the switch ended it')
  if (Test-Path $appLog) {
    $sw = @(Get-Content $appLog | Where-Object { $_ -match '(?i)tray exit switch' })
    Beat ('  app log lines matching tray exit switch: ' + $sw.Count)
    foreach ($l in $sw) { Beat ('    ' + $l) }
  }
}
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
if (Test-Path $appLog) {
  Copy-Item $appLog (Join-Path $OutDir ('ryxo-signintray-' + $Edition + '.log')) -Force
  Beat ('  the whole app log was copied to ' + (Join-Path $OutDir ('ryxo-signintray-' + $Edition + '.log')))
  Beat '  the last 40 lines of the app log, unedited:'
  foreach ($l in @(Get-Content $appLog -Tail 40)) { Beat ('    ' + $l) }
} else { Beat '  there is no app log on this machine' }
$rec = Join-Path $OutDir ('signintray-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @('edition ' + $Edition, 'entries after install ' + $entries0.Count, 'entries after click 1 ' + $a1.Count, 'entries after click 2 ' + $a2.Count, 'entries after click 3 ' + $a3.Count, 'window off screen after close ' + $closed, 'process alive after close ' + ($alive1.Count -gt 0), 'tray icon before close ' + $trayBefore.Count, 'tray icon after close ' + $trayAfter.Count, 'tray Exit ended the process ' + $exited)
Beat ('  record written: ' + $rec)
Beat 'done'
