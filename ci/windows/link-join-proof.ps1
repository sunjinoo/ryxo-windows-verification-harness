<#
What happens today, on a clean hosted Windows machine, with the package a person can download from the release page.

This is evidence about the published build, not about any freeze candidate and not a release gate. It downloads the
published asset by its public URL, prints its own byte count and sha256 next to the sum the release publishes, records
what the machine would show a person before the installer runs (SmartScreen and Defender state, and any window that
appears while the install runs), installs with the shipped command, launches, waits for the window, screenshots at
1920x1080, and removes it again with the package's own uninstaller.

The download here is made by a script, not by a browser, so Windows attaches no mark-of-the-web to it. The prompt a
browser download would raise therefore cannot appear on this path, and the log says so in its own words. Where the
mark-of-the-web case matters, it is run separately and labelled as such, because a file a person downloaded through a
browser does carry it.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Url = '',
  [string]$Sha256 = '',
  [string]$DeskUrl = '',
  [string]$DeskSha256 = '',
  [string]$SumsUrl = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-linkjoin-' + $Edition + '.txt')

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

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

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

function Pid-For([string]$pattern) {
  $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and ($_.MainWindowTitle -match $pattern) })
  if ($p.Count -gt 0) { return [int]$p[0].Id }
  return 0
}
function Get-Elements([int]$OnlyPid = 0) {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $pidsToRead = @(App-Pids)
    if ($OnlyPid -gt 0) { $pidsToRead = @($OnlyPid) }
    foreach ($q in $pidsToRead) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $q)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          $ct = ''
          try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $r = $el.Current.BoundingRectangle
          if (-not $nm) { continue }
          $out = $out + [pscustomobject]@{ El = $el; Name = [string]$nm; Type = [string]$ct; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}

function Clean-Name([string]$t) {
  $u = $t -replace "`r", ' ' -replace "`n", ' / '
  if ($u.Length -gt 160) { $u = $u.Substring(0, 160) + '...' }
  return $u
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

function Hide-RunnerConsole {
  foreach ($q in @(Runner-Console-Windows)) {
    $null = [DS]::ShowWin([int64]$q[0], 0)
    Beat ('  hid the runner terminal [' + $q[3] + '] hwnd ' + $q[0] + ' so no console is in the picture')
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


function Prompts-Seen([int]$seconds, [string]$tag) {
  $seen = @()
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt $seconds) {
    foreach ($f in [DS]::Windows()) {
      $q = $f.Split('|')
      $title = $q[3]
      if ($title -and ($title -match '(?i)smartscreen|windows protected|user account control|security warning|defender|unknown publisher')) {
        if (@($seen | Where-Object { $_ -eq $title }).Count -eq 0) {
          $seen = $seen + $title
          Beat ('    ' + $tag + ': a window appeared: [' + $title + '] class [' + $q[2] + '] pid ' + $q[1] + ' rect ' + $q[4])
          $null = Shot ($tag + '-prompt-' + $seen.Count + '.png')
        }
      }
    }
    Start-Sleep -Milliseconds 400
  }
  if ($seen.Count -eq 0) { Beat ('    ' + $tag + ': 0 prompt windows observed in ' + $seconds + ' s; this image cannot raise a SmartScreen or Defender prompt at all, so this number is not evidence about warnings') }
  return $seen
}


function Fetch([string]$u, [string]$dst) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Invoke-WebRequest -Uri $u -OutFile $dst -UseBasicParsing -TimeoutSec 600
  $sw.Stop()
  return [math]::Round($sw.Elapsed.TotalSeconds, 1)
}
function Find-Name($els, [string]$pattern) { return @($els | Where-Object { $_.Name -match $pattern }) }
function First-Name($els, [string]$pattern) {
  $hits = @(Find-Name $els $pattern)
  if ($hits.Count -eq 0) { return $null }
  return $hits[0]
}
function Try-Invoke($el) {
  if (-not $el) { return $false }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return $true } catch { }
  return $false
}
function Show-Names([string]$label, $els, [int]$take) {
  Beat ('  ' + $label + ': ' + $els.Count + ' named element(s)')
  foreach ($e in ($els | Select-Object -First $take)) { Beat ('    [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}

Beat ('L0: two products on one machine, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$null = [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1])
$cs = Get-CimInstance Win32_ComputerSystem
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  ' + $kv.ProductName + ' build ' + $kv.CurrentBuild + '.' + $kv.UBR + ', ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor present ' + $cs.HypervisorPresent + ', memory ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB')
Beat ('  screen ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId)
Beat '  this is the first time these two packages have been run together anywhere; nothing below is compared with an earlier joint run'

Beat 'L1: both packages, by their public urls'
$aiZip = Join-Path $env:RUNNER_TEMP 'link-ai.zip'
$dZip = Join-Path $env:RUNNER_TEMP 'link-desk.zip'
$aSec = Fetch $Url $aiZip
$aBytes = (Get-Item $aiZip).Length
$aHash = (Get-FileHash $aiZip -Algorithm SHA256).Hash.ToLower()
Beat ('  RYXO AI: ' + $Url)
Beat ('    ' + $aSec + ' s, ' + $aBytes + ' bytes, sha256 ' + $aHash + ', matches the sum given: ' + ($aHash -eq ([string]$Sha256).Trim().ToLower()))
$dSec = Fetch $DeskUrl $dZip
$dBytes = (Get-Item $dZip).Length
$dHash = (Get-FileHash $dZip -Algorithm SHA256).Hash.ToLower()
Beat ('  RYXO Desktop: ' + $DeskUrl)
Beat ('    ' + $dSec + ' s, ' + $dBytes + ' bytes, sha256 ' + $dHash + ', matches the sum given: ' + ($dHash -eq ([string]$DeskSha256).Trim().ToLower()))
$aiRoot = Join-Path $env:RUNNER_TEMP 'link-ai'
$dRoot = Join-Path $env:RUNNER_TEMP 'link-desk'
foreach ($r in @($aiRoot, $dRoot)) { if (Test-Path $r) { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue } }
Expand-Archive -Path $aiZip -DestinationPath $aiRoot -Force
Expand-Archive -Path $dZip -DestinationPath $dRoot -Force
Beat ('  unpacked: AI ' + (@(Get-ChildItem $aiRoot -Recurse -File).Count) + ' files, Desktop ' + (@(Get-ChildItem $dRoot -Recurse -File).Count) + ' files')
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue)
if ($aiBat.Count -eq 0) { $aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Include '*.bat' -ErrorAction SilentlyContinue) }
$setup = @(Get-ChildItem $dRoot -Recurse -File -Filter 'Setup.cmd' -ErrorAction SilentlyContinue)
Beat ('  the AI launcher: ' + $(if ($aiBat.Count -gt 0) { $aiBat[0].FullName } else { 'NOT FOUND' }))
Beat ('  the Desktop installer: ' + $(if ($setup.Count -gt 0) { $setup[0].FullName } else { 'NOT FOUND' }))

Beat 'L1b: the negative reading first - RYXO AI on a machine with no Desktop installed at all'
function Start-AI {
  if ($aiBat.Count -eq 0) { return $false }
  $o = Join-Path $OutDir 'linkjoin-ai-run-out.txt'
  $e = Join-Path $OutDir 'linkjoin-ai-run-err.txt'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName -RedirectStandardOutput $o -RedirectStandardError $e -PassThru | Out-Null
  $t = 0
  $up2 = $false
  while ($t -lt 180 -and -not $up2) { Start-Sleep -Seconds 1; $t++; $w2 = App-Window; if ($w2 -and $w2.Split('|')[3] -match '(?i)ryxo ai') { $up2 = $true } }
  Beat ('  a RYXO AI window was up after ' + $t + ' s: ' + $up2)
  if ($up2) { Hide-RunnerConsole; Dismiss-OSDialogs; Start-Sleep -Seconds 6 }
  return $up2
}
function Open-AI-LinkSection([string]$tag) {
  $apid = Pid-For '(?i)ryxo ai'
  Beat ('  the AI process id: ' + $apid)
  $e0 = @(Get-Elements $apid)
  $mx = First-Name $e0 '(?i)^maximize$'
  if ($mx) { Beat ('  the AI window is maximised, the way a person would: ' + (Try-Invoke $mx)); Start-Sleep -Seconds 3 }
  $e1 = @(Get-Elements $apid)
  $st = First-Name $e1 '(?i)^settings$'
  if (-not $st) { Beat '  no Settings element in the AI window, so the section was NOT TESTED'; return $null }
  Beat ('  the Settings element: [' + (Clean-Name $st.Name) + '] rect ' + $st.X + ',' + $st.Y)
  Beat ('  it was opened: ' + (Try-Invoke $st))
  Start-Sleep -Seconds 4
  $e2 = @(Get-Elements $apid)
  $null = Shot ('linkjoin-ai-settings-' + $tag + '.png')
  $lb = First-Name $e2 '(?i)link to ryxo desktop'
  if (-not $lb) { Beat '  no Link to RYXO Desktop element, so the press was NOT TESTED'; Show-Names 'the section' $e2 140; return $null }
  Beat ('  the link element: [' + (Clean-Name $lb.Name) + '] rect ' + $lb.X + ',' + $lb.Y)
  Beat ('  it was pressed with nothing chosen: ' + (Try-Invoke $lb))
  Start-Sleep -Seconds 5
  $e3 = @(Get-Elements $apid)
  $null = Shot ('linkjoin-ai-after-link-' + $tag + '.png')
  $lines = @($e3 | Where-Object { $_.Name -match '(?i)linked to|not installed|no ryxo|link file|nothing yet|found' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what the section says after the press (' + $tag + '), ' + $lines.Count + ' distinct line(s):')
  foreach ($l in $lines) { Beat ('    says: ' + $l) }
  return $e3
}
$aiUp0 = Start-AI
if ($aiUp0) {
  $null = Open-AI-LinkSection 'no-desktop'
  Beat '  the negative reading is taken; the AI app is now closed so the machine has no AI running when Desktop installs'
  foreach ($q in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle -match '(?i)ryxo ai' })) { & taskkill /f /t /pid $q.Id 2>&1 | Out-Null }
  Start-Sleep -Seconds 4
}

Beat 'L2: install RYXO Desktop Lite with its own Setup.cmd'
$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
if ($setup.Count -gt 0) {
  $dOut = Join-Path $OutDir 'linkjoin-desk-install-out.txt'
  $dErr = Join-Path $OutDir 'linkjoin-desk-install-err.txt'
  $t0 = Get-Date
  # the edition named here must be the one the package carries: Setup.cmd refuses another by design
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup[0].FullName + '" /install ' + $Edition + ' /quiet < NUL')) -WorkingDirectory $setup[0].DirectoryName -RedirectStandardOutput $dOut -RedirectStandardError $dErr -PassThru
  $null = $p.WaitForExit(600000)
  Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode + ', after ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s')
  foreach ($l in @(Get-Content $dOut -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    out: ' + $l) }
  foreach ($l in @(Get-Content $dErr -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    err: ' + $l) }
  $landed = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
  Beat ('  files in ' + $appDir + ' after the install: ' + $landed.Count)
  Beat ('  the launcher is there: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
} else { Beat '  there was no Setup.cmd in the Desktop package, so nothing was installed' }

Beat 'L3: run RYXO Desktop once, so it writes its own link file'
$deskCmd = Join-Path $appDir 'Ryxo.cmd'
$deskUp = $false
if (Test-Path $deskCmd) {
  $dRunOut = Join-Path $OutDir 'linkjoin-desk-run-out.txt'
  $dRunErr = Join-Path $OutDir 'linkjoin-desk-run-err.txt'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $deskCmd + '"')) -WorkingDirectory $appDir -RedirectStandardOutput $dRunOut -RedirectStandardError $dRunErr -PassThru | Out-Null
  $t = 0
  while ($t -lt 120 -and -not $deskUp) { Start-Sleep -Seconds 1; $t++; $w = App-Window; if ($w) { $deskUp = $true } }
  Beat ('  a Desktop window was up after ' + $t + ' s: ' + $deskUp + $(if ($deskUp) { ', window [' + $w.Split('|')[3] + '] rect ' + $w.Split('|')[4] } else { '' }))
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 15
  $null = Shot 'linkjoin-desk-running.png'
} else { Beat '  there is no launcher to run, so Desktop wrote nothing and the rest of this test is about that' }

Beat 'L3a: the link file, with nothing pressed at all'
function Find-LinkFile([string]$label) {
  $hits = @()
  foreach ($base in @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'Ryxo'), $dRoot)) {
    if (Test-Path $base) { $hits = $hits + @(Get-ChildItem -Path $base -Recurse -File -Filter 'ryxo-link.json' -ErrorAction SilentlyContinue) }
  }
  foreach ($base in @($env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData, $env:USERPROFILE)) {
    if (Test-Path $base) { $hits = $hits + @(Get-ChildItem -Path $base -Depth 1 -File -Filter 'ryxo-link.json' -ErrorAction SilentlyContinue) }
  }
  Beat ('  ' + $label + ': ' + $hits.Count + ' ryxo-link.json file(s) on this machine')
  foreach ($h in $hits) { Beat ('    at ' + $h.FullName + ', ' + $h.Length + ' bytes, written ' + $h.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')) }
  return $hits
}
# the startup write lands a few seconds after the window, so the search is repeated for up to 25 s
# rather than read once at the instant the window appears
$hitsBefore = @()
$tWait = Get-Date
for ($k = 1; $k -le 13; $k++) {
  $hitsBefore = @(Find-LinkFile ('before any press, attempt ' + $k))
  if ($hitsBefore.Count -gt 0) { break }
  Start-Sleep -Seconds 2
}
Beat ('  it took ' + [math]::Round(((Get-Date) - $tWait).TotalSeconds, 1) + ' s of waiting after the window for the file to appear')
if ($hitsBefore.Count -eq 0) {
  Beat '  NOTHING PRESSED AND NO FILE: Desktop did not write ryxo-link.json at startup on this build'
} else {
  Beat '  WITH NOTHING PRESSED THE FILE IS THERE: this is the startup write working'
  Beat '  its whole contents, verbatim:'
  foreach ($l in @(Get-Content $hitsBefore[0].FullName -ErrorAction SilentlyContinue)) { Beat ('    link: ' + $l) }
}
$deskPid = Pid-For '(?i)ryxo - .*edition'
Beat ('  the Desktop process id: ' + $deskPid)

$outboxEarly = $null
if ($hitsBefore.Count -gt 0) {
  try { $lj0 = Get-Content $hitsBefore[0].FullName -Raw | ConvertFrom-Json; if ($lj0.shared.outbox) { $outboxEarly = [string]$lj0.shared.outbox } } catch { }
}
$probeName = 'linkprobe-' + (Get-Date -Format 'HHmmss') + '.txt'
$probePlaced = $false
if ($outboxEarly) {
  New-Item -ItemType Directory -Force -Path $outboxEarly | Out-Null
  $probePath = Join-Path $outboxEarly $probeName
  Set-Content -Path $probePath -Value @('PLACED BY THE HARNESS, NOT BY RYXO DESKTOP.', 'This file stands in for a file Desktop would share.', 'Sentinel sentence: the harbour at Alexandria opens at six.')
  $probePlaced = $true
  Beat ('  PLACED BY THE HARNESS BEFORE AI STARTED: ' + $probePath + ', ' + (Get-Item $probePath).Length + ' bytes, sha256 ' + (Get-FileHash $probePath -Algorithm SHA256).Hash.ToLower())
  Beat '  it is a harness stand-in for Desktop sharing a file, and this line is the record that the harness put it there'
} else { Beat '  no outbox path was known before AI started, so the probe was not placed early' }

Beat 'L3b: press Desktop own "Link to RYXO AI" button, then look for the file again'
Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, int e);' -Name Mouse -Namespace Harness -ErrorAction SilentlyContinue
function q3title([string]$t) { return ($t -replace '\|', '/') }
function Click-Inside($el, $win) {
  # only a rectangle wholly inside the window is clicked, and the point is its own centre
  if (-not $el -or -not $win) { return $false }
  $q = $win.Split('|')[4] -split ','
  $wx = [int]$q[0]; $wy = [int]$q[1]; $ww = [int]$q[2]; $wh = [int]$q[3]
  if ($el.X -lt $wx -or $el.Y -lt $wy -or ($el.X + $el.W) -gt ($wx + $ww) -or ($el.Y + $el.H) -gt ($wy + $wh)) { return $false }
  if ($el.W -le 0 -or $el.H -le 0) { return $false }
  $cx = [int]($el.X + $el.W / 2); $cy = [int]($el.Y + $el.H / 2)
  [System.Windows.Forms.Cursor]::Position = (New-Object System.Drawing.Point($cx, $cy))
  Start-Sleep -Milliseconds 300
  [Harness.Mouse]::mouse_event(2, 0, 0, 0, 0)
  Start-Sleep -Milliseconds 80
  [Harness.Mouse]::mouse_event(4, 0, 0, 0, 0)
  return $true
}
$dwin = App-Window
$dels = @(Get-Elements $deskPid)
Show-Names 'the Desktop window, every named element' $dels 140
$dbtn = First-Name $dels '(?i)link to ryxo ai'
if (-not $dbtn) { $dbtn = First-Name $dels '(?i)link' }
if ($dbtn) {
  Beat ('  the button: [' + (Clean-Name $dbtn.Name) + '] ' + $dbtn.Type + ' rect ' + $dbtn.X + ',' + $dbtn.Y + ' ' + $dbtn.W + 'x' + $dbtn.H)
  $inv = Try-Invoke $dbtn
  Beat ('  it was pressed through its own pattern: ' + $inv)
  if (-not $inv) {
    $clicked = Click-Inside $dbtn $dwin
    Beat ('  it was clicked at its own centre inside the window instead: ' + $clicked)
  }
  Start-Sleep -Seconds 6
  $null = Shot 'linkjoin-desk-after-link.png'
  $dels2 = @(Get-Elements $deskPid)
  $said = @($dels2 | Where-Object { $_.Name -match '(?i)link|ryxo ai|found|not installed|wrote|written|linked|no ' })
  Beat ('  what Desktop says after the press, ' + $said.Count + ' line(s):')
  foreach ($e in $said) { Beat ('    desk said [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
} else {
  Beat '  no element on this Desktop page names a link button; the Integration Manager page is opened and read next'
  $im = First-Name $dels '(?i)integration manager'
  if ($im) {
    Beat ('  the Integration Manager element: [' + (Clean-Name $im.Name) + '] ' + $im.Type + ' rect ' + $im.X + ',' + $im.Y + ' ' + $im.W + 'x' + $im.H)
    $okIm = Try-Invoke $im
    Beat ('  it was opened through its own pattern: ' + $okIm)
    if (-not $okIm) { Beat ('  it was clicked at its own centre inside the window instead: ' + (Click-Inside $im $dwin)) }
    Start-Sleep -Seconds 5
    $null = Shot 'linkjoin-desk-integration.png'
    $dels3 = @(Get-Elements $deskPid)
    Show-Names 'the Integration Manager page' $dels3 140
    $dbtn2 = First-Name $dels3 '(?i)link to ryxo ai'
    if (-not $dbtn2) { $dbtn2 = First-Name $dels3 '(?i)link' }
    if ($dbtn2) {
      Beat ('  the link button on that page: [' + (Clean-Name $dbtn2.Name) + '] ' + $dbtn2.Type + ' rect ' + $dbtn2.X + ',' + $dbtn2.Y + ' ' + $dbtn2.W + 'x' + $dbtn2.H)
      $ok3 = Try-Invoke $dbtn2
      Beat ('  it was pressed through its own pattern: ' + $ok3)
      if (-not $ok3) { Beat ('  it was clicked at its own centre inside the window instead: ' + (Click-Inside $dbtn2 $dwin)) }
      Start-Sleep -Seconds 6
      $null = Shot 'linkjoin-desk-after-link.png'
      $dels4 = @(Get-Elements $deskPid)
      $said2 = @($dels4 | Where-Object { $_.Name -match '(?i)link|ryxo ai|found|not installed|wrote|written|linked|no ' })
      Beat ('  what Desktop says after the press, ' + $said2.Count + ' line(s):')
      foreach ($e in $said2) { Beat ('    desk said [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
    } else { Beat '  the Integration Manager page has no element naming a link button either' }
  } else { Beat '  there is no Integration Manager element on the Desktop window' }
}

Beat 'L3c: nav items that sit below the window bottom, which a person on this screen cannot click'
$dwNow = App-Window
if ($dwNow) {
  $qq = $dwNow.Split('|')[4] -split ','
  $wb = [int]$qq[1] + [int]$qq[3]
  $below = @($dels | Where-Object { $_.Type -match 'Button' -and $_.Y -gt $wb })
  Beat ('  the window ends at y=' + $wb + '; buttons below that: ' + $below.Count)
  foreach ($e in $below) { Beat ('    below the edge [' + (Clean-Name $e.Name) + '] rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}

Beat 'L4: the link file Desktop wrote, found on disk'
$linkHits = @()
# the app data folders, recursively, plus the roots a stray copy could sit in: a whole-profile recursive
# search costs three minutes on this image and finds nothing the app folders do not
$searchBases = @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'Ryxo'), $dRoot)
Beat ('  searched recursively under: ' + ($searchBases -join ' | '))
foreach ($base in $searchBases) {
  if (Test-Path $base) { $linkHits = $linkHits + @(Get-ChildItem -Path $base -Recurse -File -Filter 'ryxo-link.json' -ErrorAction SilentlyContinue) }
}
Beat ('  also checked, one level deep: ' + $env:LOCALAPPDATA + ' | ' + $env:APPDATA + ' | ' + $env:ProgramData + ' | ' + $env:USERPROFILE)
foreach ($base in @($env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData, $env:USERPROFILE)) {
  if (Test-Path $base) { $linkHits = $linkHits + @(Get-ChildItem -Path $base -Depth 1 -File -Filter 'ryxo-link.json' -ErrorAction SilentlyContinue) }
}
$anyLinkJson = @()
foreach ($base in @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'Ryxo'))) {
  if (Test-Path $base) { $anyLinkJson = $anyLinkJson + @(Get-ChildItem -Path $base -Recurse -File -Include '*link*.json','*.json' -ErrorAction SilentlyContinue) }
}
Beat ('  any json file at all under the two Ryxo data folders: ' + $anyLinkJson.Count)
foreach ($j in ($anyLinkJson | Select-Object -First 15)) { Beat ('    json ' + $j.FullName + ' ' + $j.Length + ' bytes') }
$linkPath = $null
if ($linkHits.Count -gt 0) {
  $linkPath = $linkHits[0].FullName
  Beat ('  ryxo-link.json files on this machine: ' + $linkHits.Count)
  foreach ($h in $linkHits) { Beat ('    at ' + $h.FullName + ', ' + $h.Length + ' bytes, written ' + $h.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')) }
  Beat ('  its whole contents, verbatim:')
  foreach ($l in @(Get-Content $linkPath -ErrorAction SilentlyContinue)) { Beat ('    link: ' + $l) }
} else {
  Beat '  NO ryxo-link.json anywhere under LOCALAPPDATA, APPDATA or the user profile: Desktop wrote none, so the AI half has nothing to find'
}

Beat 'L5: run RYXO AI Lite'
$aiUp = $false
if ($aiBat.Count -gt 0) {
  $aiOut = Join-Path $OutDir 'linkjoin-ai-run-out.txt'
  $aiErr = Join-Path $OutDir 'linkjoin-ai-run-err.txt'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName -RedirectStandardOutput $aiOut -RedirectStandardError $aiErr -PassThru | Out-Null
  $t = 0
  while ($t -lt 180 -and -not $aiUp) { Start-Sleep -Seconds 1; $t++; $w = App-Window; if ($w -and $w.Split('|')[3] -match '(?i)ryxo ai') { $aiUp = $true } }
  Beat ('  a RYXO AI window was up after ' + $t + ' s: ' + $aiUp)
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 8
  $null = Shot 'linkjoin-ai-first.png'
} else { Beat '  there is no AI launcher, so nothing was started' }

$aiPid = Pid-For '(?i)ryxo ai'
Beat ('  the AI process id: ' + $aiPid)
$elsAll = @(Get-Elements $aiPid)
$maxBtn = First-Name $elsAll '(?i)^maximize$'
if ($maxBtn) {
  Beat ('  the AI window is maximised before its nav is read, the way a person would: ' + (Try-Invoke $maxBtn))
  Start-Sleep -Seconds 3
  $null = Shot 'linkjoin-ai-maximised.png'
}
Beat 'L6: Settings, and the RYXO Desktop section, read by name'
$els = @(Get-Elements $aiPid)
# the sidebar list runs past the window bottom at 1920x1080 (Settings sat at y=1121 with the window ending
# at 955), so the sidebar is scrolled and re-read before anything is clicked
$sidebar = First-Name $els '(?i)^desktop$'
$scrollAt = $null
if ($sidebar) { $scrollAt = @([int]($sidebar.X + [math]::Max(10, [int]($sidebar.W / 2))), [int]($sidebar.Y + 10)) }
if ($scrollAt) {
  for ($k = 1; $k -le 6; $k++) {
    [System.Windows.Forms.Cursor]::Position = (New-Object System.Drawing.Point($scrollAt[0], $scrollAt[1]))
    Start-Sleep -Milliseconds 200
    [System.Windows.Forms.SendKeys]::SendWait('{PGDN}')
    Start-Sleep -Milliseconds 400
  }
  Start-Sleep -Seconds 1
  $null = Shot 'linkjoin-ai-sidebar-scrolled.png'
  $els = @(Get-Elements $aiPid)
  Beat ('  the sidebar was scrolled with PgDn over ' + $scrollAt[0] + ',' + $scrollAt[1] + ', and the tree read again: ' + $els.Count + ' named elements')
} else { Beat '  there was no Desktop nav element to aim a scroll at, so the sidebar was not scrolled' }
Show-Names 'before any click' $els 120
$setBtn = First-Name $els '(?i)^settings$'
if (-not $setBtn) { $setBtn = First-Name $els '(?i)settings' }
if ($setBtn) {
  Beat ('  the Settings element: [' + (Clean-Name $setBtn.Name) + '] ' + $setBtn.Type + ' rect ' + $setBtn.X + ',' + $setBtn.Y + ' ' + $setBtn.W + 'x' + $setBtn.H)
  $ok = Try-Invoke $setBtn
  Beat ('  it was opened: ' + $ok + ' (through its own pattern, not a coordinate click)')
  Start-Sleep -Seconds 4
  $els = @(Get-Elements $aiPid)
  $null = Shot 'linkjoin-ai-settings.png'
  Show-Names 'after opening Settings' $els 140
  $desk = Find-Name $els '(?i)desktop'
  Beat ('  elements naming RYXO Desktop: ' + $desk.Count)
  foreach ($e in ($desk | Select-Object -First 25)) { Beat ('    desktop [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  $linkBtn = First-Name $els '(?i)link'
  if ($linkBtn) {
    Beat ('  the link element: [' + (Clean-Name $linkBtn.Name) + '] ' + $linkBtn.Type + ' rect ' + $linkBtn.X + ',' + $linkBtn.Y + ' ' + $linkBtn.W + 'x' + $linkBtn.H)
    $ok2 = Try-Invoke $linkBtn
    Beat ('  it was pressed with nothing chosen: ' + $ok2)
    Start-Sleep -Seconds 5
    $els = @(Get-Elements $aiPid)
    $null = Shot 'linkjoin-ai-after-link.png'
    Show-Names 'after pressing the link button' $els 140
    $listed0 = @($els | Where-Object { $_.Name -match ('(?i)' + [regex]::Escape($probeName)) })
    Beat ('  elements naming the probe file ' + $probeName + ': ' + $listed0.Count)
    foreach ($e in $listed0) { Beat ('    probe [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
    $said = @($els | Where-Object { $_.Name -match '(?i)not installed|not found|could not|found|linked|no desktop|desktop is|link' })
    Beat ('  what the section says now, ' + $said.Count + ' line(s):')
    foreach ($e in $said) { Beat ('    said [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
  } else { Beat '  no element names a link button, so the link was NOT TESTED; the dump above is the record' }
} else { Beat '  no element names Settings, so the Desktop section was NOT TESTED; the dump above is the record' }

Beat 'L7: a file placed in Desktop shared/outbox by this harness'
$outbox = $null
if ($linkPath) {
  try {
    $lj = Get-Content $linkPath -Raw | ConvertFrom-Json
    if ($lj.shared.outbox) { $outbox = [string]$lj.shared.outbox }
    Beat ('  the outbox the link file names: [' + $outbox + ']')
  } catch { Beat ('  the link file could not be parsed: ' + $_.Exception.Message) }
}
if ($probePlaced) { Beat ('  the probe is already in the outbox from before AI started: ' + $probeName) }
elseif ($outbox) {
  New-Item -ItemType Directory -Force -Path $outbox | Out-Null
  $probePath = Join-Path $outbox $probeName
  Set-Content -Path $probePath -Value @('PLACED BY THE HARNESS, NOT BY RYXO DESKTOP.', 'This file stands in for a file Desktop would share.', 'Sentinel sentence: the harbour at Alexandria opens at six.')
  Beat ('  PLACED BY THE HARNESS: ' + $probePath + ', ' + (Get-Item $probePath).Length + ' bytes, sha256 ' + (Get-FileHash $probePath -Algorithm SHA256).Hash.ToLower())
  Beat '  it is a harness stand-in for Desktop sharing a file, and this line is the record that the harness put it there'
} else { Beat '  there is no outbox path to place a file in, so step 3 was NOT TESTED' }

Beat 'L8: refresh the section and read whether the file is listed'
$els = @(Get-Elements $aiPid)
$ref = First-Name $els '(?i)refresh'
if ($ref) {
  Beat ('  the refresh element: [' + (Clean-Name $ref.Name) + '] ' + $ref.Type)
  Beat ('  it was pressed: ' + (Try-Invoke $ref))
  Start-Sleep -Seconds 5
  $els = @(Get-Elements $aiPid)
  $null = Shot 'linkjoin-ai-after-refresh.png'
  $listed = Find-Name $els ('(?i)' + [regex]::Escape($probeName))
  Beat ('  elements naming ' + $probeName + ': ' + $listed.Count)
  foreach ($e in $listed) { Beat ('    listed [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  Show-Names 'the section after the refresh' $els 140
} else { Beat '  no element names Refresh; the dump before this line is what the section shows, and the listing was NOT TESTED' }

Beat 'L9: press that file and look for it in AI Documents'
$els = @(Get-Elements $aiPid)
$fileBtn = First-Name $els ('(?i)' + [regex]::Escape($probeName))
if ($fileBtn) {
  Beat ('  the file element: [' + (Clean-Name $fileBtn.Name) + '] ' + $fileBtn.Type)
  Beat ('  it was pressed: ' + (Try-Invoke $fileBtn))
  Start-Sleep -Seconds 8
  $els = @(Get-Elements $aiPid)
  $null = Shot 'linkjoin-ai-after-file.png'
  Show-Names 'after pressing the file' $els 160
  $docHits = @($els | Where-Object { $_.Name -match '(?i)hash|passage|document|sentinel|alexandria' })
  Beat ('  elements naming a hash, a passage or a document: ' + $docHits.Count)
  foreach ($e in $docHits) { Beat ('    doc [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
} else { Beat '  the file was not listed, so its button could not be pressed and this step was NOT TESTED' }

Beat 'L10: send a file from AI into Desktop inbox'
$inbox = $null
if ($linkPath) { try { $lj2 = Get-Content $linkPath -Raw | ConvertFrom-Json; if ($lj2.shared.inbox) { $inbox = [string]$lj2.shared.inbox } } catch { } }
Beat ('  the inbox the link file names: [' + $inbox + ']')
# the send control wants a document chosen first: the Documents page is opened, a row is selected,
# and only then is Send a file to RYXO Desktop pressed
$els = @(Get-Elements $aiPid)
$docsBtn = First-Name $els '(?i)^documents$'
if ($docsBtn) {
  Beat ('  the Documents nav element: [' + (Clean-Name $docsBtn.Name) + '] rect ' + $docsBtn.X + ',' + $docsBtn.Y)
  Beat ('  it was opened: ' + (Try-Invoke $docsBtn))
  Start-Sleep -Seconds 4
  $null = Shot 'linkjoin-ai-documents.png'
  $els = @(Get-Elements $aiPid)
  Show-Names 'the Documents page' $els 160
  $row = First-Name $els ('(?i)' + [regex]::Escape($probeName))
  if (-not $row) { $row = First-Name $els '(?i)\.txt' }
  if ($row) {
    Beat ('  the document row: [' + (Clean-Name $row.Name) + '] ' + $row.Type + ' rect ' + $row.X + ',' + $row.Y)
    Beat ('  it was selected: ' + (Try-Invoke $row))
    Start-Sleep -Seconds 2
    $els = @(Get-Elements $aiPid)
  } else { Beat '  no row naming the document was found on the Documents page' }
} else { Beat '  no Documents nav element was found, so the send was attempted without choosing a document first' }
$send = @($els | Where-Object { $_.Name -match '(?i)send|share|export|to desktop' })
Beat ('  elements naming a send or share: ' + $send.Count)
foreach ($e in ($send | Select-Object -First 15)) { Beat ('    send [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
if ($send.Count -gt 0) {
  $sendBtn = @($send | Where-Object { $_.Type -match 'Button' })
  $pick = $null
  if ($sendBtn.Count -gt 0) { $pick = $sendBtn[0] } else { $pick = $send[0] }
  Beat ('  the send element that was pressed: [' + (Clean-Name $pick.Name) + '] ' + $pick.Type)
  # the send control opens a native file picker, and InvokePattern blocks on a modal dialog for minutes,
  # so it is clicked at its own centre and the dialog is driven by hand
  $aiWin = $null
  foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ([int]$q[1] -eq $aiPid -and $q[2] -ne '#32770') { $aiWin = $f } }
  $clickedSend = Click-Inside $pick $aiWin
  Beat ('  it was clicked at its own centre inside the AI window instead of invoked: ' + $clickedSend)
  $dlg = $null
  for ($i = 0; $i -lt 20 -and -not $dlg; $i++) {
    foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[2] -eq '#32770') { $dlg = $q } }
    if (-not $dlg) { Start-Sleep -Seconds 1 }
  }
  if ($dlg) {
    Beat ('  a file dialog appeared: [' + $q3title($dlg[3]) + '] class ' + $dlg[2] + ' pid ' + $dlg[1] + ' rect ' + $dlg[4])
    $null = Shot 'linkjoin-ai-send-dialog.png'
    $null = [DS]::SetForegroundWindow([int64]$dlg[0])
    Start-Sleep -Milliseconds 800
    $typed = $probePath
    if (-not $typed) { $typed = $probeName }
    [System.Windows.Forms.SendKeys]::SendWait($typed)
    Start-Sleep -Milliseconds 800
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    Beat ('  the probe path was typed into it and Enter pressed: ' + $typed)
    Start-Sleep -Seconds 8
  } else { Beat '  no file dialog appeared within 20 s of the press, so the send could not be completed' }
  $null = Shot 'linkjoin-ai-after-send.png'
  $elsAfter = @(Get-Elements $aiPid)
  $sent = @($elsAfter | Where-Object { $_.Name -match '(?i)sent|shared|to ryxo desktop|inbox' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what AI says after the send, ' + $sent.Count + ' distinct line(s):')
  foreach ($l in $sent) { Beat ('    sent says: ' + $l) }
}
if ($inbox -and (Test-Path $inbox)) {
  $in = @(Get-ChildItem $inbox -File -ErrorAction SilentlyContinue)
  Beat ('  files now in the Desktop inbox: ' + $in.Count)
  foreach ($f in $in) { Beat ('    inbox: ' + $f.Name + ' ' + $f.Length + ' bytes, sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()) }
} elseif ($inbox) { Beat ('  the inbox folder does not exist at ' + $inbox + ', so nothing could land there') }
else { Beat '  no inbox path is known, so the landing could not be checked' }
$null = Shot 'linkjoin-desk-after-send.png'
Beat 'L10b: Desktop own page again, now that AI has been running and has written its file'
$dpid2 = Pid-For '(?i)ryxo - .*edition'
if ($dpid2 -gt 0) {
  $de = @(Get-Elements $dpid2)
  $im2 = First-Name $de '(?i)integration manager'
  if ($im2) { Beat ('  Integration Manager opened again: ' + (Try-Invoke $im2)); Start-Sleep -Seconds 3 }
  $de2 = @(Get-Elements $dpid2)
  $lk = First-Name $de2 '(?i)link to ryxo ai'
  if ($lk) { Beat ('  its Link to RYXO AI pressed again: ' + (Try-Invoke $lk)); Start-Sleep -Seconds 5 }
  $de3 = @(Get-Elements $dpid2)
  $null = Shot 'linkjoin-desk-after-ai-running.png'
  $dlines = @($de3 | Where-Object { $_.Name -match '(?i)from ryxo ai|linked|not installed|no linked app|link file' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what Desktop says now, ' + $dlines.Count + ' distinct line(s):')
  foreach ($l in $dlines) { Beat ('    desk says: ' + $l) }
} else { Beat '  the Desktop window is gone, so its page could not be read again' }
$dw = App-Window
Beat ('  the Desktop window now: [' + $(if ($dw) { $dw.Split('|')[3] + '] rect ' + $dw.Split('|')[4] } else { 'no Ryxo window' }) + ']')
Show-Names 'what Desktop shows' @(Get-Elements $deskPid) 120

Beat 'L11: the record'
$rec = Join-Path $OutDir ('linkjoin-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @(
  ('ai url ' + $Url),
  ('ai sha256 ' + $aHash + ', matches the sum given ' + ($aHash -eq ([string]$Sha256).Trim().toLower())),
  ('desktop url ' + $DeskUrl),
  ('desktop sha256 ' + $dHash + ', matches the sum given ' + ($dHash -eq ([string]$DeskSha256).Trim().ToLower())),
  ('link file ' + $(if ($linkPath) { $linkPath } else { 'NONE FOUND' })),
  ('outbox ' + $(if ($outbox) { $outbox } else { 'unknown' })),
  ('inbox ' + $(if ($inbox) { $inbox } else { 'unknown' })),
  ('probe placed by the harness ' + $(if ($outbox) { $probeName } else { 'none' })),
  ('desktop window up ' + $deskUp),
  ('ai window up ' + $aiUp),
  ('what this machine cannot test: SmartScreenEnabled [' + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -Name SmartScreenEnabled -ErrorAction SilentlyContinue).SmartScreenEnabled + ']; a script download carries no mark-of-the-web')
)
Beat ('  record written: ' + $rec)
foreach ($l in @(Get-Content $rec)) { Beat ('    ' + $l) }
Beat 'done'
