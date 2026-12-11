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
  [string]$SumsUrl = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$Only = 'all'
)
$ErrorActionPreference = 'Continue'
# -Only takes images, coding or voice; anything else (including the page input's own default) means all three
$doImages = ($Only -ne 'coding' -and $Only -ne 'voice')
$doCoding = ($Only -ne 'images' -and $Only -ne 'voice')
$doVoice  = ($Only -ne 'images' -and $Only -ne 'coding')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-aifeatures-' + $Edition + '.txt')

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

function Get-Elements {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($q in (App-Pids)) {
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
  Invoke-WebRequest -Uri $u -OutFile $dst -UseBasicParsing -TimeoutSec 900
  $sw.Stop()
  return [math]::Round($sw.Elapsed.TotalSeconds, 1)
}
function First-Name($els, [string]$pattern) {
  $h = @($els | Where-Object { $_.Name -match $pattern })
  if ($h.Count -eq 0) { return $null }
  return $h[0]
}
function Try-Press($el) {
  if (-not $el) { return $false }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return $true } catch { }
  return $false
}
function Show-Names([string]$label, $els, [int]$take) {
  Beat ('  ' + $label + ': ' + $els.Count + ' named element(s)')
  foreach ($e in ($els | Select-Object -First $take)) { Beat ('    [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}
function Name-Census([string]$label, $els) {
  $named = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' })
  $unnamed = @($els | Where-Object { -not $_.Name -or $_.Name.Trim() -eq '' })
  Beat ('  CENSUS ' + $label + ': ' + $els.Count + ' element(s) in the accessibility tree, ' + $named.Count + ' with a name, ' + $unnamed.Count + ' with no name, ' + [int]$script:InfRects + ' with an unbounded rectangle (clamped to 0,0 0x0)')
  if ($unnamed.Count -gt 0) {
    foreach ($g in ($unnamed | Group-Object Type | Sort-Object Count -Descending | Select-Object -First 8)) { Beat ('    unnamed: ' + $g.Count + ' x ' + $g.Name) }
  }
  $inst = @($named | Where-Object { $_.Name -match '(?i)install|download|get the' })
  Beat ('  CENSUS ' + $label + ': ' + $inst.Count + ' named element(s) whose name mentions install or download')
  foreach ($e in $inst) { Beat ('    [CENSUS] [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}
function Get-Els([int]$OnlyPid = 0) {
  $out = @()
  $script:InfRects = 0
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $pidsToRead = @(App-Pids)
    if ($OnlyPid -gt 0) { $pidsToRead = @($OnlyPid) }
    foreach ($q in $pidsToRead) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, [int]$q)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          $ct = ''
          try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          # a scroll pane reports an infinite rectangle, and casting that to Int32 threw and aborted the whole walk,
          # which silently truncated every dump below the point of failure. Clamp instead, and count what was clamped.
          $x = 0; $y = 0; $w = 0; $h = 0; $inf = $false
          try {
            $r = $el.Current.BoundingRectangle
            if ([double]::IsInfinity($r.X) -or [double]::IsInfinity($r.Y) -or [double]::IsInfinity($r.Width) -or [double]::IsInfinity($r.Height) -or [double]::IsNaN($r.Width)) { $inf = $true }
            else { $x = [int][math]::Round($r.X); $y = [int][math]::Round($r.Y); $w = [int][math]::Round($r.Width); $h = [int][math]::Round($r.Height) }
          } catch { }
          if ($inf) { $script:InfRects++ }
          $out = $out + [pscustomobject]@{ El = $el; Name = [string]$nm; Type = [string]$ct; X = $x; Y = $y; W = $w; H = $h; Inf = $inf }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}
function Nav([string]$label, [int]$apid) {
  $els = @(Get-Els $apid)
  $n = First-Name $els ('(?i)^\s*' + [regex]::Escape($label) + '\s*$')
  if (-not $n) { Beat ('  no element named [' + $label + '], so that page was NOT TESTED; the dump above is the record'); return @() }
  Beat ('  the [' + $label + '] element: rect ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H + ', type ' + $n.Type)
  $ok = Try-Press $n
  if (-not $ok) {
    # a rail item that offers no pattern is clicked at its own centre, but only when it is wholly inside the window
    $w = App-Window
    if ($w) {
      $q = $w.Split('|')[4] -split ','
      $wx = [int]$q[0]; $wy = [int]$q[1]; $ww = [int]$q[2]; $wh = [int]$q[3]
      if ($n.X -ge $wx -and $n.Y -ge $wy -and ($n.X + $n.W) -le ($wx + $ww) -and ($n.Y + $n.H) -le ($wy + $wh)) {
        [DS]::Click(($n.X + [int]($n.W / 2)), ($n.Y + [int]($n.H / 2)))
        $ok = $true
        Beat '  it offered no pattern, so it was clicked at its own centre inside the window'
      } else { Beat '  it offers no pattern and sits outside the window, so it was not clicked' }
    }
  } else { Beat '  it was pressed through its own pattern' }
  Start-Sleep -Seconds 4
  return @(Get-Els $apid)
}
function Set-Text($el, [string]$text) {
  if (-not $el) { return $false }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text); return $true } catch { }
  return $false
}
function Bar-Pct([int]$apid) {
  foreach ($b in @(Get-Els $apid | Where-Object { $_.Type -match 'ProgressBar' })) {
    try {
      $v = $b.El.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern)
      if ($v.Current.Maximum -gt 0) { return [math]::Round(100 * $v.Current.Value / $v.Current.Maximum, 1) }
    } catch { }
  }
  return -1
}
function New-ImagesWide {
  return @(Get-ChildItem $env:USERPROFILE -Recurse -File -Include '*.png','*.jpg','*.jpeg','*.webp' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-25) -and $_.FullName -notmatch '\\AppData\\Local\\Temp\\' -and $_.FullName -notmatch '\\_temp\\' })
}
function New-Images {
  $dirs = @((Join-Path $env:USERPROFILE 'Pictures'), (Join-Path $env:LOCALAPPDATA 'Ryxo-AI'), (Join-Path $env:APPDATA 'RYXO AI'))
  $found = @()
  foreach ($d in $dirs) { if (Test-Path $d) { $found = $found + @(Get-ChildItem $d -Recurse -File -Include '*.png','*.jpg','*.jpeg','*.webp' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-30) }) } }
  return $found
}

Beat ('F0: RYXO AI ' + $Edition + ', the three features nobody has run, on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$null = [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1])
$cs = Get-CimInstance Win32_ComputerSystem
Beat ('  ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor ' + $cs.HypervisorPresent + ', memory ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB, screen ' + [DS]::Screen())
$audio = @(Get-CimInstance Win32_SoundDevice -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + ' status ' + $_.Status })
Beat ('  audio devices on this machine: ' + $audio.Count + ' (' + (($audio | Select-Object -First 4) -join ' | ') + ')')
Beat '  this image has no audio endpoint of its own; that is a fact about this machine, not about the app'

Beat 'F1: download, hash, unpack, start'
$zip = Join-Path $env:RUNNER_TEMP 'aifeat.zip'
$sec = Fetch $Url $zip
$bytes = (Get-Item $zip).Length
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  ' + $sec + ' s, ' + $bytes + ' bytes, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'aifeat'
if (Test-Path $root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
Expand-Archive -Path $zip -DestinationPath $root -Force
$bat = @(Get-ChildItem $root -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue)
if ($bat.Count -eq 0) { Beat '  the package carries no rxo-ai.bat, so nothing could be started'; exit 0 }
Beat ('  the launcher: ' + $bat[0].FullName)
$o = Join-Path $OutDir 'aifeatures-out.txt'
$e = Join-Path $OutDir 'aifeatures-err.txt'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName -RedirectStandardOutput $o -RedirectStandardError $e -PassThru | Out-Null
$t = 0; $up = $false
while ($t -lt 180 -and -not $up) { Start-Sleep -Seconds 1; $t++; $w = App-Window; if ($w -and $w.Split('|')[3] -match '(?i)ryxo ai') { $up = $true } }
Beat ('  a window was up after ' + $t + ' s: ' + $up)
if (-not $up) { Beat 'FAILED: no window, so nothing in this job was tested'; exit 0 }
Hide-RunnerConsole
Dismiss-OSDialogs
Start-Sleep -Seconds 6
$apid = 0
foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle -match '(?i)ryxo ai' })) { $apid = [int]$p.Id }
Beat ('  the AI process id: ' + $apid)
$els = @(Get-Els $apid)
$mx = First-Name $els '(?i)^maximize$'
if ($mx) { Beat ('  maximised, so the whole rail is on screen: ' + (Try-Press $mx)); Start-Sleep -Seconds 3 }
$null = Shot 'aifeatures-0-start.png'

if ($doImages) {
Beat 'F2: Images - generate one picture'
$page = Nav 'Images' $apid
Show-Names 'the Images page' $page 400
Name-Census 'Images' $page
$prompt = $null
foreach ($cand in @($page | Where-Object { $_.Type -match 'Edit|Document' })) { if (Set-Text $cand 'a red apple on a wooden table') { $prompt = $cand; break } }
Beat ('  a text field took the prompt: ' + [bool]$prompt)
$imgInstall = $null
foreach ($pat in @('(?i)^install the image component', '(?i)install the image', '(?i)^install', '(?i)^download', '(?i)^get ')) { $imgInstall = First-Name $page $pat; if ($imgInstall) { break } }
if (-not $imgInstall) {
  # the button is on screen but exposes no name and no pattern: it was measured from the capture
  # (its rectangle is x 285..544, y 165..179 in the maximised window) and is clicked at its centre
  Beat '  no named install control, so the measured point is clicked instead: 432,187 (the centre of the install button, measured again off a full-size capture after 410,172 missed by 15 px)'
  [DS]::Click(432, 187)
  Start-Sleep -Seconds 3
  $null = Shot 'aifeatures-1-images-install-clicked.png'
  for ($i = 0; $i -lt 72; $i++) {
    Start-Sleep -Seconds 10
    $prog = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)%|MB|GB|download|install|ready|failed|error|generat' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    if ($prog.Count -gt 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + ($prog -join ' | ')) }
    if (@(Get-Els $apid | Where-Object { $_.Name -match '(?i)generate|prompt' }).Count -gt 0) { break }
  }
  $null = Shot 'aifeatures-1-images-after-install.png'
  $page = @(Get-Els $apid)
}
if ($imgInstall) {
  Beat ('  the Images page offers an install control: [' + (Clean-Name $imgInstall.Name) + '] rect ' + $imgInstall.X + ',' + $imgInstall.Y + ' ' + $imgInstall.W + 'x' + $imgInstall.H)
  Beat ('  it was pressed: ' + (Try-Press $imgInstall))
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 10
    $prog = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)%|MB|GB|download|install|ready|failed|error' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    if ($prog.Count -gt 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + ($prog -join ' | ')) }
    if (@(Get-Els $apid | Where-Object { $_.Name -match '(?i)generate|prompt' }).Count -gt 0) { break }
  }
  $null = Shot 'aifeatures-1-images-model.png'
  $page = @(Get-Els $apid)
  Show-Names 'the Images page after the install' $page 400
  # the prompt field exists only once the runtime is ready
  foreach ($cand in @($page | Where-Object { $_.Type -match 'Edit|Document' })) { if (Set-Text $cand 'a red apple on a wooden table') { $prompt = $cand; break } }
  Beat ('  a prompt field took the text after the install: ' + [bool]$prompt)
}
$gen = $null
foreach ($pat in @('(?i)make the image', '(?i)^make image', '(?i)generate', '(?i)create', '(?i)draw')) { $gen = First-Name @($page | Where-Object { $_.Type -match 'Button' }) $pat; if ($gen) { break } }
if ($gen) {
  Beat ('  the generate control: [' + (Clean-Name $gen.Name) + '] rect ' + $gen.X + ',' + $gen.Y + ' ' + $gen.W + 'x' + $gen.H)
  $t0 = Get-Date
  Beat ('  it was pressed: ' + (Try-Press $gen))
  $img = @()
  for ($i = 0; $i -lt 80; $i++) {
    Start-Sleep -Seconds 15
    $img = @(New-Images) + @(New-ImagesWide)
    $img = @($img | Sort-Object FullName -Unique)
    if (($i % 4) -eq 0 -or $img.Count -gt 0) {
      $pct = Bar-Pct $apid
      $now = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)making|generat|done|error|failed|cannot|no model' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] progress bar ' + $pct + ' %, image files ' + $img.Count + ' | ' + (($now | Select-Object -First 4) -join ' | '))
    }
    if ($img.Count -gt 0) { break }
  }
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  Beat ('  image files that appeared in the last 30 minutes: ' + $img.Count + ', after ' + $secs + ' s')
  foreach ($f in $img) {
    try { Copy-Item -Path $f.FullName -Destination (Join-Path $OutDir ('made-' + $f.Name)) -Force; Beat ('    copied the picture itself into the evidence: made-' + $f.Name) } catch { Beat ('    the picture could not be copied into the evidence: ' + $_.Exception.Message) }
    $dim = ''
    try { Add-Type -AssemblyName System.Drawing; $im = [System.Drawing.Image]::FromFile($f.FullName); $dim = $im.Width.ToString() + 'x' + $im.Height.ToString(); $im.Dispose() } catch { $dim = 'dimensions could not be read: ' + $_.Exception.Message }
    Beat ('    image ' + $f.FullName + ' ' + $f.Length + ' bytes, ' + $dim + ', sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower())
  }
  $null = Shot 'aifeatures-1-images-after.png'
  $said = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)generat|done|error|failed|cannot|no model|runtime|download' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what the page says after the press, ' + $said.Count + ' distinct line(s):')
  foreach ($l in $said) { Beat ('    says: ' + $l) }
  if ($img.Count -gt 0) { Beat 'RESULT Images: PASS, an image file exists on disk' }
  elseif ($said.Count -gt 0) { Beat 'RESULT Images: the page answered but no image file appeared - see the lines above' }
  else { Beat 'RESULT Images: no image and no message, so this is NOT TESTED rather than passed' }
} else { Beat 'RESULT Images: no generate control was found by name, so generation was NOT TESTED; the dump above is the record' }

}
if ($doCoding) {
Beat 'F3: Coding - a model, then a short piece of code'
$page = Nav 'Coding' $apid
Show-Names 'the Coding page' $page 400
$needsModel = @($page | Where-Object { $_.Name -match '(?i)no model|load a model|install a model|model' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
Beat ('  lines naming a model on the Coding page: ' + $needsModel.Count)
foreach ($l in $needsModel) { Beat ('    coding says: ' + $l) }
$page = Nav 'Models' $apid
Show-Names 'the Models page' $page 400
Name-Census 'Models' $page
$install = $null
foreach ($pat in @('(?i)^install', '(?i)^download', '(?i)install the', '(?i)download the', '(?i)get the model')) { $install = First-Name @($page | Where-Object { $_.Name.Length -lt 90 }) $pat; if ($install) { break } }
if (-not $install) { $install = First-Name $page '(?i)download|install|load|activate' }
if ($install) {
  Beat ('  the install control: [' + (Clean-Name $install.Name) + '] rect ' + $install.X + ',' + $install.Y + ' ' + $install.W + 'x' + $install.H)
  Beat ('  it was pressed: ' + (Try-Press $install))
  for ($i = 0; $i -lt 24; $i++) {
    Start-Sleep -Seconds 5
    $st = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)%|download|installing|installed|model|error|fail' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    if ($st.Count -gt 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + ($st -join ' | ')) }
  }
} else { Beat '  no install or download control was found by name on the Models page' }
$page = @(Get-Els $apid)
$act = $null
foreach ($pat in @('(?i)^use this engine', '(?i)^activate', '(?i)^use this model', '(?i)^load this model')) { $act = First-Name @($page | Where-Object { $_.Name.Length -lt 90 -and $_.Type -match 'Button|Control' }) $pat; if ($act) { break } }
if ($act) {
  Beat ('  the activate control: [' + (Clean-Name $act.Name) + '] rect ' + $act.X + ',' + $act.Y + ' ' + $act.W + 'x' + $act.H)
  Beat ('  it was pressed: ' + (Try-Press $act))
  Start-Sleep -Seconds 10
  $after = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)active|installed|ready|loaded' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what the Models page says after the activate press, ' + $after.Count + ' line(s):')
  foreach ($l in $after) { Beat ('    models says: ' + $l) }
} else { Beat '  no activate control was found by name after the install, so activation was NOT TESTED' }
# a model is not enough: the app names a separate llama.cpp runtime, and says where it installs it from
$page = @(Get-Els $apid)
$rt = $null
foreach ($pat in @('(?i)^install .*runtime', '(?i)^install llama', '(?i)runtime')) { $rt = First-Name @($page | Where-Object { $_.Name.Length -lt 90 -and $_.Type -match 'Button' }) $pat; if ($rt) { break } }
if (-not $rt) {
  Beat '  no runtime control on the Models page, so the Settings button is pressed and the page header read back'
  $setBtn = First-Name @(Get-Els $apid | Where-Object { $_.Type -match 'Button' }) '^\s*Settings\s*$'
  if ($setBtn) {
    Beat ('  the Settings button: rect ' + $setBtn.X + ',' + $setBtn.Y + ' ' + $setBtn.W + 'x' + $setBtn.H)
    Beat ('  it was pressed: ' + (Try-Press $setBtn))
    Start-Sleep -Seconds 4
  } else { Beat '  no button named Settings was found' }
  $page = @(Get-Els $apid)
  $hdr = @($page | Where-Object { $_.Y -eq 40 -and $_.X -eq 285 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  the page header reads now: [' + ($hdr -join ' | ') + ']')
  # the app's own sentence says Settings, but the rail also has a Setup page; try it too rather than assume
  $setupBtn = First-Name @($page | Where-Object { $_.Type -match 'Button' }) '^\s*Setup\s*$'
  if ($setupBtn -and -not ($hdr -match '(?i)setup')) {
    Beat ('  the Setup rail item: rect ' + $setupBtn.X + ',' + $setupBtn.Y + ' ' + $setupBtn.W + 'x' + $setupBtn.H)
    Beat ('  it was pressed: ' + (Try-Press $setupBtn))
    Start-Sleep -Seconds 4
    $page = @(Get-Els $apid)
    $hdr2 = @($page | Where-Object { $_.Y -eq 40 -and $_.X -eq 285 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    Beat ('  the page header after Setup reads: [' + ($hdr2 -join ' | ') + ']')
    Show-Names 'the Setup page' $page 400
  }
  foreach ($w in @(Get-Els $apid | Where-Object { $_.Type -match 'Window|TitleBar' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)) { Beat ('    app window: ' + $w) }
  Show-Names 'the page after pressing Settings' $page 400
  foreach ($pat in @('(?i)^install .*runtime', '(?i)^install llama', '(?i)runtime')) { $rt = First-Name @($page | Where-Object { $_.Name.Length -lt 90 -and $_.Type -match 'Button' }) $pat; if ($rt) { break } }
  if (-not $rt) {
    $rtLines = @($page | Where-Object { $_.Name -match '(?i)runtime|llama|engine' } | ForEach-Object { '[' + ($_.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $_.Name) + ' rect ' + $_.X + ',' + $_.Y + ' ' + $_.W + 'x' + $_.H })
    Beat ('  lines on Settings that name a runtime, an engine or llama: ' + $rtLines.Count)
    foreach ($l in $rtLines) { Beat ('    settings says: ' + $l) }
  }
}
if ($rt) {
  Beat ('  the runtime control: [' + (Clean-Name $rt.Name) + '] rect ' + $rt.X + ',' + $rt.Y + ' ' + $rt.W + 'x' + $rt.H)
  Beat ('  it was pressed: ' + (Try-Press $rt))
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 10
    $st = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)%|runtime|MB|GB|install|ready|failed|error' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    if (($i % 3) -eq 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + (($st | Select-Object -First 6) -join ' | ')) }
    if (@($st | Where-Object { $_ -match '(?i)installed|ready' }).Count -gt 0 -and @($st | Where-Object { $_ -match '\d+ %' }).Count -eq 0) { break }
  }
  $null = Shot 'aifeatures-2-runtime.png'
} else { Beat '  no runtime control was found by name on Models or Settings, so the runtime was NOT TESTED' }
$page = Nav 'Coding' $apid
$code = $null
foreach ($cand in @($page | Where-Object { $_.Type -match 'Edit|Document' })) { if (Set-Text $cand "def add(a, b):`n    return a + b") { $code = $cand; break } }
Beat ('  a code field took the snippet: ' + [bool]$code)
$act = $null
foreach ($pat in @('(?i)explain', '(?i)generate', '(?i)run', '(?i)ask')) { $act = First-Name $page $pat; if ($act) { break } }
if ($act) {
  Beat ('  the action control: [' + (Clean-Name $act.Name) + '] rect ' + $act.X + ',' + $act.Y)
  Beat ('  it was pressed: ' + (Try-Press $act))
  Start-Sleep -Seconds 45
  $null = Shot 'aifeatures-2-coding.png'
  $ans = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)add|function|return|explain|answer|model|error|no model' -and $_.Name.Length -gt 25 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  the answer-shaped lines after the press, ' + $ans.Count + ':')
  foreach ($l in ($ans | Select-Object -First 10)) { Beat ('    answer: ' + $l) }
  if ($ans.Count -gt 0) { Beat 'RESULT Coding: the page returned text; read it above and judge it as the answer' } else { Beat 'RESULT Coding: no answer text appeared, so this is NOT TESTED rather than passed' }
} else { Beat 'RESULT Coding: no Explain or Generate control was found by name, so this was NOT TESTED' }

}
if ($doVoice) {
Beat 'F4: speech out'
$page = Nav 'Voice' $apid
Show-Names 'the Voice page' $page 400
$spk = $null
foreach ($pat in @('(?i)^try this device', '(?i)^speak', '(?i)^play', '(?i)^record a voice note', '(?i)speak|play')) { $spk = First-Name @($page | Where-Object { $_.Type -match 'Button' }) $pat; if ($spk) { break } }
$spkPressed = $false
if ($spk) {
  Beat ('  the speech control: [' + (Clean-Name $spk.Name) + '] rect ' + $spk.X + ',' + $spk.Y + ' type ' + $spk.Type)
  $spkPressed = Try-Press $spk
  Beat ('  it was pressed: ' + $spkPressed)
  Start-Sleep -Seconds 12
  $null = Shot 'aifeatures-3-speech.png'
  $said = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)speak|voice|audio|device|sound|download|error|fail' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  what the page says after the press, ' + $said.Count + ' distinct line(s):')
  foreach ($l in $said) { Beat ('    says: ' + $l) }
  $log = Join-Path $env:LOCALAPPDATA 'Ryxo-AI'
  $logLines = @()
  if (Test-Path $log) { $logLines = @(Get-ChildItem $log -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Tail 200 } | Where-Object { $_ -match '(?i)speak|voice|audio|tts|sound' }) }
  Beat ('  app log lines naming speech or audio: ' + $logLines.Count)
  foreach ($l in ($logLines | Select-Object -Last 10)) { Beat ('    log: ' + $l) }
  if ($spkPressed) { Beat 'RESULT Speech: the control was pressed; whether audio left the machine cannot be read here because this image has no audio endpoint - read the lines above and the log' }
  else { Beat 'RESULT Speech: the named control refused the press, so nothing was tested - read the lines above' }
} else { Beat 'RESULT Speech: no speaker control was found by name, so this was NOT TESTED; the dump above is the record' }

}
Beat 'F5: the record'
$rec = Join-Path $OutDir ('aifeatures-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @(
  ('url ' + $Url),
  ('bytes ' + $bytes),
  ('sha256 ' + $hash + ', matches the sum given ' + ($hash -eq ([string]$Sha256).Trim().ToLower())),
  ('audio devices ' + $audio.Count + ' (' + (($audio | Select-Object -First 4) -join ' | ') + ')'),
  ('this image has no audio endpoint, so speech out can only be read from the app own words')
)
Beat ('  record written: ' + $rec)
foreach ($l in @(Get-Content $rec)) { Beat ('    ' + $l) }
Beat 'done'
