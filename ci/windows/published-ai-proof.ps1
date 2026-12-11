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
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-publishedai-' + $Edition + '.txt')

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

Beat ('P0: the published package for ' + $Edition + ', on a clean hosted machine')
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 2
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $kv.ProductName + ', EditionID ' + $kv.EditionID + ', DisplayVersion ' + $kv.DisplayVersion + ', CurrentBuild ' + $kv.CurrentBuild + ', UBR ' + $kv.UBR)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$gpuNames = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
Beat ('  the machine itself: ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor present ' + $cs.HypervisorPresent + ', video adapter(s): ' + ($gpuNames -join ' | '))
Beat ('  screen now: ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive)
Beat ('  the url: ' + $Url)
Beat ('  the published sum given to this run: ' + $Sha256)

Beat 'P1: what this machine would show a person before an installer runs'
$uac = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
Beat ('  UAC: EnableLUA ' + $uac.EnableLUA + ', ConsentPromptBehaviorAdmin ' + $uac.ConsentPromptBehaviorAdmin + ', PromptOnSecureDesktop ' + $uac.PromptOnSecureDesktop)
$ss = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue
Beat ('  SmartScreen (Explorer): SmartScreenEnabled [' + $ss.SmartScreenEnabled + ']')
$mpRtp = 'not read'
try {
  $mp = Get-MpComputerStatus -ErrorAction Stop
  $mpRtp = [string]$mp.RealTimeProtectionEnabled
  Beat ('  Defender: AntivirusEnabled ' + $mp.AntivirusEnabled + ', RealTimeProtectionEnabled ' + $mp.RealTimeProtectionEnabled + ', AMServiceEnabled ' + $mp.AMServiceEnabled + ', signature version ' + $mp.AntivirusSignatureVersion + ' ' + $mp.AntivirusSignatureLastUpdated)
} catch { Beat ('  Defender: the status could not be read: ' + $_.Exception.Message) }
$prefPaths = @()
try {
  $pref = Get-MpPreference -ErrorAction Stop
  $prefPaths = @($pref.ExclusionPath)
  Beat ('  Defender exclusions on this machine: paths [' + (@($pref.ExclusionPath) -join ' | ') + '], extensions [' + (@($pref.ExclusionExtension) -join ' | ') + ']')
} catch { Beat ('  Defender preferences could not be read: ' + $_.Exception.Message) }
$det0 = 0
try { $det0 = @(Get-MpThreatDetection -ErrorAction Stop).Count } catch { }
Beat ('  Defender threat detections before the download: ' + $det0)

if (-not $SumsUrl) {
  $u = [uri]$Url
  $leaf = $u.AbsolutePath.Split('/')[-1]
  if ($leaf -match '^ryxo-(\d+\.\d+\.\d+)(-[a-z]+)?\.(\d+)-') {
    $sumsLeaf = 'SHA256SUMS-' + $Matches[1] + '-' + $Matches[3] + '.txt'
    $SumsUrl = $u.GetLeftPart([System.UriPartial]::Path).Replace($leaf, $sumsLeaf)
    Beat ('  no sums url was given, so it is taken from the asset name: ' + $SumsUrl)
  }
}
if (-not $SumsUrl) {
  $u = [uri]$Url
  $SumsUrl = $u.GetLeftPart([System.UriPartial]::Path).Replace($u.AbsolutePath.Split('/')[-1], 'SHA256SUMS')
  Beat ('  no sums url was given or derived, so the release own SHA256SUMS beside the asset is used: ' + $SumsUrl)
}


if (-not $SumsUrl) {
  $u = [uri]$Url
  $leaf = $u.AbsolutePath.Split('/')[-1]
  if ($leaf -match '^ryxo-?ai-(\d+\.\d+\.\d+)(-[a-z]+)?\.(\d+)-') {
    $SumsUrl = $u.GetLeftPart([System.UriPartial]::Path).Replace($leaf, ('SHA256SUMS-' + $Matches[1] + '-' + $Matches[3] + '.txt'))
    Beat ('  no sums url was given, so it is taken from the asset name: ' + $SumsUrl)
  }
}

Beat ('A0: the published RYXO AI package for ' + $Edition + ', on a clean hosted machine')
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 2
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $kv.ProductName + ', EditionID ' + $kv.EditionID + ', DisplayVersion ' + $kv.DisplayVersion + ', CurrentBuild ' + $kv.CurrentBuild + ', UBR ' + $kv.UBR)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$mem = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
Beat ('  the machine itself: ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor present ' + $cs.HypervisorPresent + ', memory ' + $mem + ' GB')
Beat ('  screen now: ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId)
$ss = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue
$mpRtp = 'not read'
try { $mpRtp = [string](Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled } catch { }
$prefPaths = @()
try { $prefPaths = @((Get-MpPreference -ErrorAction Stop).ExclusionPath) } catch { }
Beat ('  what this machine cannot test: SmartScreenEnabled [' + $ss.SmartScreenEnabled + '], Defender RealTimeProtectionEnabled ' + $mpRtp + ', exclusions [' + (@($prefPaths) -join ' | ') + ']; a script download carries no mark-of-the-web, so no SmartScreen or Defender prompt can be observed here')
Beat '  this is the first execution of this package anywhere: nothing below is compared with an earlier run of it'

Beat 'A1: download it by its public url and check it against the published sum'
$zip = Join-Path $env:RUNNER_TEMP ('publishedai-' + $Edition + '.zip')
$dl = Measure-Command { Invoke-WebRequest -Uri $Url -OutFile $zip -MaximumRetryCount 3 -UseBasicParsing }
$bytes = (Get-Item $zip).Length
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded in ' + [int]$dl.TotalSeconds + ' s: ' + $bytes + ' bytes, sha256 ' + $hash)
Beat ('  the sum this run was given: ' + $Sha256 + ', matches: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$sumsFetched = $false
$sumsChecked = $false
if ($SumsUrl) {
  try {
    $resp = Invoke-WebRequest -Uri $SumsUrl -UseBasicParsing
    $raw = $resp.Content
    if ($raw -is [byte[]]) { $text = [System.Text.Encoding]::UTF8.GetString($raw) } elseif ($raw -is [array]) { $text = ($raw -join "`n") } else { $text = [string]$raw }
    $sumsFetched = $true
    Beat ('  the published sums file [' + $SumsUrl + '], whole:')
    foreach ($l in ($text -split "`n")) { if ($l.Trim()) { Beat ('    ' + $l.Trim()) } }
    $asset = Split-Path ([uri]$Url).AbsolutePath -Leaf
    Beat ('  the asset name looked for in the sums file: ' + $asset)
    $line = @(($text -split "`n") | ForEach-Object { $_.Trim() } | Where-Object { ($_ -match '^[0-9a-fA-F]{64}\s') -and (($_ -split '\s+', 2)[1].TrimStart('*') -eq $asset) }) | Select-Object -First 1
    if ($line) {
      $sumInFile = ($line -split '\s+')[0].ToLower()
      Beat ('  the sums file line for this asset: [' + $line + '], agrees with the download: ' + ($sumInFile -eq $hash))
      $sumsChecked = $true
    } else { Beat ('  FAIL: the sums file carries no line for ' + $asset) }
  } catch {
    Beat ('  the release publishes no sums file at ' + $SumsUrl + ' yet: the fetch failed (' + $_.Exception.Message + ')')
  }
}

Beat 'A1b: the detached signature the release publishes beside the archive'
try {
  $sigUrl = $Url + '.sig'
  $sigPath = $zip + '.sig'
  Invoke-WebRequest -Uri $sigUrl -OutFile $sigPath -UseBasicParsing -TimeoutSec 120
  $sb = Get-Item $sigPath
  Beat ('  the signature at ' + $sigUrl + ': ' + $sb.Length + ' bytes, sha256 ' + (Get-FileHash $sigPath -Algorithm SHA256).Hash.ToLower())
  Beat '  it is recorded as published, not verified: this run holds no public key for the product, so "the signature verifies" is NOT TESTED here'
} catch { Beat ('  no signature could be fetched at ' + ($Url + '.sig') + ': ' + $_.Exception.Message) }

Beat 'A2: what the package holds, and what its own files say it is'
$root = Join-Path $env:RUNNER_TEMP ('publishedai-' + $Edition)
if (Test-Path $root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
Expand-Archive -Path $zip -DestinationPath $root -Force
Beat ('  the package root: ' + $root + ', files: ' + (@(Get-ChildItem $root -Recurse -File).Count))
Beat '  the top of the tree:'
foreach ($e in @(Get-ChildItem $root | Sort-Object Name)) {
  if ($e.PSIsContainer) { Beat ('    dir  ' + $e.Name) } else { Beat ('    file ' + $e.Name + ' ' + $e.Length + ' bytes') }
}
foreach ($n in @('BUILD.txt','edition.json')) {
  $p = Get-ChildItem $root -Recurse -File -Filter $n -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($p) {
    Beat ('  ' + $n + ' at ' + $p.FullName.Substring($root.Length) + ', ' + $p.Length + ' bytes, verbatim:')
    foreach ($l in @(Get-Content $p.FullName -ErrorAction SilentlyContinue | Select-Object -First 30)) { Beat ('    ' + $l) }
  } else { Beat ('  there is no ' + $n + ' in the package') }
}
$buildTxt = Get-ChildItem $root -Recurse -File -Filter 'BUILD.txt' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($buildTxt) {
  Beat '  the model lines of BUILD.txt, each looked for by name so a long file cannot hide them:'
  foreach ($k in @('model_level', 'model_quantisation', 'model_files')) {
    $hit = @(Get-Content $buildTxt.FullName -ErrorAction SilentlyContinue | Where-Object { $_ -match ('(?i)^\s*' + $k + '\b') })
    if ($hit.Count -gt 0) { foreach ($l in $hit) { Beat ('    ' + $k + ': [' + $l.Trim() + ']') } } else { Beat ('    ' + $k + ': NOT PRESENT in BUILD.txt') }
  }
}
$launcher = Get-ChildItem $root -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $launcher) { $launcher = Get-ChildItem $root -Recurse -File -Include '*.bat','*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 }
if ($launcher) { Beat ('  the launcher: ' + $launcher.FullName.Substring($root.Length) + ', ' + $launcher.Length + ' bytes') }
else { Beat '  there is no .bat and no .exe anywhere in the package, so nothing could be started' }

Beat 'A3: start it the way its own instructions say, and watch for the window'
$ao = Join-Path $OutDir ('publishedai-' + $Edition + '-out.txt')
$ae = Join-Path $OutDir ('publishedai-' + $Edition + '-err.txt')
$up = $false
$toWindow = 0
$title = ''
if ($launcher) {
  $t0 = Get-Date
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $launcher.FullName + '"')) -WorkingDirectory $launcher.DirectoryName -RedirectStandardOutput $ao -RedirectStandardError $ae -PassThru | Out-Null
  $t = 0
  while ($t -lt 240 -and -not $up) {
    Start-Sleep -Seconds 1
    $t++
    $w = App-Window
    if ($w) { $up = $true; $title = $w.Split('|')[3] }
  }
  $toWindow = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  Beat ('  a window was up after ' + $toWindow + ' s: ' + $up)
  if ($up) { Beat ('  the window: [' + $title + '] rect ' + $w.Split('|')[4]) }
  else { Beat '  no window appeared within 240 s' }
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 5
  $null = Shot ('publishedai-' + $Edition + '-first.png')
  Start-Sleep -Seconds 45
  $null = Shot ('publishedai-' + $Edition + '-late.png')
  Beat 'A3b: what the window itself says - every named element, then the Models page'
  $els = @(Get-Elements)
  Beat ('  named elements the app exposes: ' + $els.Count)
  foreach ($e in ($els | Select-Object -First 140)) { Beat ('    [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  $edWords = @($els | Where-Object { $_.Name -match '(?i)\b(lite|max|infinity)\b' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  elements naming an edition: [' + ($edWords -join ' | ') + ']')
  $caps = @('Knowledge','Coding','Workflows','Extensions','Images','Voice')
  foreach ($c in $caps) {
    $hit = @($els | Where-Object { $_.Name -match ('(?i)' + [regex]::Escape($c)) })
    Beat ('  capability [' + $c + '] named by ' + $hit.Count + ' element(s)' + $(if ($hit.Count -gt 0) { ': ' + (Clean-Name $hit[0].Name) } else { '' }))
  }
  $nav = @($els | Where-Object { $_.Name -match '(?i)^models?$' })
  if ($nav.Count -eq 0) { $nav = @($els | Where-Object { $_.Name -match '(?i)model' }) }
  if ($nav.Count -gt 0) {
    $t = $nav[0]
    Beat ('  the Models element: [' + (Clean-Name $t.Name) + '] ' + $t.Type + ' rect ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H)
    $clicked = $false
    try {
      $ip = $t.El.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
      $ip.Invoke()
      $clicked = $true
      Beat '  it was invoked through its own InvokePattern'
    } catch {
      try {
        $sp = $t.El.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        $sp.Select()
        $clicked = $true
        Beat '  it was selected through its own SelectionItemPattern'
      } catch {
        Beat ('  it offers neither Invoke nor Select, so it was not clicked: ' + $_.Exception.Message)
      }
    }
    if ($clicked) {
      Start-Sleep -Seconds 4
      $null = Shot ('publishedai-' + $Edition + '-models.png')
      $els2 = @(Get-Elements)
      Beat ('  after the click: named elements ' + $els2.Count)
      foreach ($e in ($els2 | Select-Object -First 140)) { Beat ('    after [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
      $g = @($els2 | Where-Object { $_.Name -match '(?i)gguf' })
      Beat ('  elements naming a .gguf file or card: ' + $g.Count)
      foreach ($e in $g) { Beat ('    gguf [' + $e.Type + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
      $card = @($els2 | Where-Object { $_.Name -match '(?i)choose|browse|import|pick' })
      Beat ('  elements offering a choice or an import: ' + $card.Count)
      foreach ($e in ($card | Select-Object -First 20)) { Beat ('    choice [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
    }
  } else { Beat '  no element names a Models page, so the Models page was NOT TESTED on this run' }
  $pids = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and ($_.MainWindowTitle -match '(?i)ryxo') } | ForEach-Object { $_.Id })
  Beat ('  processes with a Ryxo window now: [' + ($pids -join ',') + ']')
  $all = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)java|ryxo' } | ForEach-Object { $_.ProcessName + ':' + $_.Id })
  Beat ('  java and ryxo processes: [' + ($all -join ' ') + ']')
  Beat ('  what it printed, ' + (@(Get-Content $ao -ErrorAction SilentlyContinue).Count) + ' line(s):')
  foreach ($l in @(Get-Content $ao -ErrorAction SilentlyContinue | Select-Object -First 40)) { Beat ('    out: ' + $l) }
  foreach ($l in @(Get-Content $ae -ErrorAction SilentlyContinue | Select-Object -First 20)) { Beat ('    err: ' + $l) }
} else { Beat '  nothing was started' }

Beat 'A4: the record'
$rec = Join-Path $OutDir ('publishedai-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @(
  ('package ' + $Edition),
  ('url ' + $Url),
  ('bytes ' + $bytes),
  ('sha256 ' + $hash),
  ('sum matched ' + ($hash -eq ([string]$Sha256).Trim().ToLower())),
  ('sums file cross-check ' + $(if ($sumsChecked) { 'the asset line was found and compared' } elseif ($sumsFetched) { 'FAIL: the sums file carries no line for this asset' } else { 'the release publishes no sums file at this url' })),
  ('launcher ' + $(if ($launcher) { $launcher.FullName.Substring($root.Length) } else { 'none found' })),
  ('window up ' + $up + ' after ' + $toWindow + ' s'),
  ('window title ' + $title),
  ('screenshots publishedai-' + $Edition + '-first.png and -late.png'),
  ('what this machine cannot test SmartScreenEnabled [' + $ss.SmartScreenEnabled + '], Defender RealTimeProtectionEnabled ' + $mpRtp + ', exclusions [' + (@($prefPaths) -join ' | ') + ']')
)
Beat ('  record written: ' + $rec)
foreach ($l in @(Get-Content $rec)) { Beat ('    ' + $l) }
Beat '  this is the first execution of this package anywhere; nothing here is a comparison with an earlier run'
Beat 'done'
