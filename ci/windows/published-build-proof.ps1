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
  [string]$Mode = 'quiet',
  [switch]$Motw
)
$ErrorActionPreference = 'Continue'
if (-not $Mode) { $Mode = 'quiet' }
$modePath = Join-Path (Get-Location) 'ci/fixtures/install-mode.json'
if (Test-Path $modePath) {
  $mf = Get-Content $modePath -Raw | ConvertFrom-Json
  if ($mf.mode) { $Mode = [string]$mf.mode }
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-published-' + $Edition + '.txt')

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
  } else {
    Beat ('  no sums url was given and the asset name [' + $leaf + '] carries no build number, so the release sums file cannot be found by name')
  }
}

Beat 'P1b: what this machine cannot test, said before any result below is read'
Beat ('  SmartScreen: SmartScreenEnabled reads [' + $ss.SmartScreenEnabled + ']; with no value set the SmartScreen decision never happens on this image')
Beat ('  Defender: RealTimeProtectionEnabled reads ' + $mpRtp + ' and the exclusion paths are [' + (@($prefPaths) -join ' | ') + ']')
Beat '  a script download leaves no Zone.Identifier stream, so the published-download path carries no mark-of-the-web on any machine'
Beat '  so this run cannot observe a SmartScreen prompt or a Defender detection: the install and launch results below are about the package own behaviour only, and an absent prompt here is not a clean-file result'

Beat 'P2: download the published asset by its public url and check it against the published sum'
$zip = Join-Path $env:RUNNER_TEMP ('published-' + $Edition + '.zip')
$dl = Measure-Command { Invoke-WebRequest -Uri $Url -OutFile $zip -MaximumRetryCount 3 -UseBasicParsing }
$bytes = (Get-Item $zip).Length
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded in ' + [int]$dl.TotalSeconds + ' s: ' + $bytes + ' bytes, sha256 ' + $hash)
Beat ('  the sum this run was given: ' + $Sha256 + ', matches: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$sumsChecked = $false
$sumsAgree = $null
$sumsFetched = $false
if ($SumsUrl) {
  try {
    $sumsResp = Invoke-WebRequest -Uri $SumsUrl -UseBasicParsing
    $sumsFetched = $true
    $sumsText = ''
    if ($sumsResp.Content -is [byte[]]) { $sumsText = [System.Text.Encoding]::UTF8.GetString($sumsResp.Content) } else { $sumsText = [string]$sumsResp.Content }
    Beat ('  the published sums file [' + $SumsUrl + '], whole:')
    foreach ($l in ($sumsText -split "`n")) { if ($l.Trim()) { Beat ('    ' + $l.Trim()) } }
    $assetName = Split-Path ([uri]$Url).AbsolutePath -Leaf
    Beat ('  the asset name looked for in the sums file: ' + $assetName)
    $line = @(($sumsText -split "`n") | ForEach-Object { $_.Trim() } | Where-Object { ($_ -match '^[0-9a-fA-F]{64}\s') -and (($_ -split '\s+', 2)[1].TrimStart('*') -eq $assetName) }) | Select-Object -First 1
    if ($line) {
      $sumInFile = ($line -split '\s+')[0].ToLower()
      Beat ('  the sums file line for this asset: [' + $line + ']')
      Beat ('  the sums file sum matches what was downloaded: ' + ($sumInFile -eq $hash))
      $sumsChecked = $true
      $sumsAgree = ($sumInFile -eq $hash)
    } else {
      Beat ('  FAIL: the sums file carries no line for ' + $assetName + ', so the published sum could not be cross-checked; that makes this record a failure, not a blank')
      $sumsChecked = $false
    }
  } catch {
    $sumsFetched = $false
    Beat ('  the release publishes no sums file at ' + $SumsUrl + ' yet: the fetch failed (' + $_.Exception.Message + ')')
    Beat '  so the only integrity reference this run has is the digest it was given, and that is what the sum matched line above compares'
  }
}
$zone = 'none'
try { $zone = (@(Get-Item -Path $zip -Stream Zone.Identifier -ErrorAction Stop).Stream) -join ' ' } catch { $zone = 'no Zone.Identifier stream: a script download sets no mark-of-the-web' }
Beat ('  mark-of-the-web on the downloaded file: ' + $zone)
$det1 = 0
try { $det1 = @(Get-MpThreatDetection -ErrorAction Stop).Count } catch { }
Beat ('  Defender threat detections after the download: ' + $det1)

Beat 'P3: install it with the shipped command, watching for any prompt while it runs'
$root = Join-Path $env:RUNNER_TEMP ('published-' + $Edition)
if (Test-Path $root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
Expand-Archive -Path $zip -DestinationPath $root -Force
Beat ('  the package root: ' + $root + ', files: ' + (@(Get-ChildItem $root -Recurse -File).Count) + ', Setup.cmd present: ' + (Test-Path (Join-Path $root 'Setup.cmd')))
$checkOut = Join-Path $OutDir ('published-check-' + $Edition + '-out.txt')
$checkErr = Join-Path $OutDir ('published-check-' + $Edition + '-err.txt')
$checkExe = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $root 'Setup.cmd') + '" /check < NUL')) -WorkingDirectory $root -RedirectStandardOutput $checkOut -RedirectStandardError $checkErr -PassThru
$checkExe.WaitForExit(120000) | Out-Null
Beat ('  Setup.cmd /check exited: ' + $checkExe.HasExited + ', exit code ' + $checkExe.ExitCode)
$checkMeaning = 'not one of the documented codes (0 ok, 2 not a complete package, 3 the jar does not match the value Setup was cut with, 4 certutil did not run)'
if ($checkExe.ExitCode -eq 0) { $checkMeaning = 'ok' }
elseif ($checkExe.ExitCode -eq 2) { $checkMeaning = 'FINDING: not a complete package' }
elseif ($checkExe.ExitCode -eq 3) { $checkMeaning = 'FINDING: the jar does not match the value Setup was cut with, so the package record and its own jar disagree' }
elseif ($checkExe.ExitCode -eq 4) { $checkMeaning = 'FINDING: certutil did not run' }
Beat ('  that exit code means: ' + $checkMeaning)
foreach ($l in @(Get-Content $checkOut -ErrorAction SilentlyContinue)) { Beat ('    check: ' + $l) }
foreach ($l in @(Get-Content $checkErr -ErrorAction SilentlyContinue)) { Beat ('    check err: ' + $l) }
$checkText = (@(Get-Content $checkOut -ErrorAction SilentlyContinue) -join "`n")
$frozenCommit = ''
$frozenVersion = ''
$frozenPath = Join-Path (Get-Location) 'ci/fixtures/frozen-commit.json'
if (Test-Path $frozenPath) {
  $fz = Get-Content $frozenPath -Raw | ConvertFrom-Json
  $frozenCommit = [string]$fz.commit
  $frozenVersion = [string]$fz.version
}
if ($frozenCommit) {
  Beat ('  the commit this run expects: [' + $frozenCommit + ']')
  Beat ('  /check printed that commit: ' + ($checkText -match [regex]::Escape($frozenCommit)))
  Beat ('  /check named this edition (' + $Edition + '): ' + ($checkText -match [regex]::Escape($Edition)))
  if ($frozenVersion) { Beat ('  /check named the expected version (' + $frozenVersion + '): ' + ($checkText -match [regex]::Escape($frozenVersion))) }
} else {
  Beat '  no frozen commit is recorded in ci/fixtures/frozen-commit.json, so the /check output above is a reading and not a comparison'
}
$brec = Get-ChildItem $root -Recurse -File -Filter 'build-record*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($brec) {
  Beat ('  the record file in the package: ' + $brec.Name + ' ' + $brec.Length + ' bytes, sha256 ' + (Get-FileHash $brec.FullName -Algorithm SHA256).Hash.ToLower())
  Beat '  its content, verbatim, so the commit it names is a reading and not a guess:'
  foreach ($l in @(Get-Content $brec.FullName -ErrorAction SilentlyContinue | Select-Object -First 40)) { Beat ('    record: ' + $l) }
} else { Beat '  the package carries no build-record file' }

$io = Join-Path $OutDir ('published-install-' + $Edition + '-out.txt')
$ie = Join-Path $OutDir ('published-install-' + $Edition + '-err.txt')
$t0 = Get-Date
$argTail = '/install ' + $Edition + ' /quiet < NUL'
$answerFile = $null
if ($Mode -eq 'minimal') {
  $answerFile = Join-Path $env:RUNNER_TEMP 'answer-minimal.txt'
  # Setup.cmd only shows its menu when it is given no switch at all ("a person double-clicked the
  # file"), so /install would skip the question and take Complete. The answers, in order: 1 on the
  # menu (install), 1 on the mode question (Minimal), n to "Start it now".
  # They go in as the child's stdin stream, not as a < "path" redirect inside the cmd /c string:
  # that string already carries the quoted script path, and a second pair of quotes made cmd
  # reject the whole line (exit 1, no output, "The filename, directory name, or volume label
  # syntax is incorrect.") before Setup.cmd ran at all.
  Set-Content -Path $answerFile -Value @('1', '1', 'n')
  $argTail = ''
  Beat ('  the install is asked for Minimal the way a person does it: Setup.cmd with no switch, then 1 on the menu and 1 on the mode question, fed as the child stdin stream')
}
$spSplat = @{
  FilePath = 'cmd.exe'
  ArgumentList = @('/c', ('"' + (Join-Path $root 'Setup.cmd') + '" ' + $argTail))
  WorkingDirectory = $root
  RedirectStandardOutput = $io
  RedirectStandardError = $ie
  PassThru = $true
}
if ($answerFile) { $spSplat['RedirectStandardInput'] = $answerFile }
$p = Start-Process @spSplat
$exitAt = $null
$watchUntil = (Get-Date).AddSeconds(8)
$seen = @()
while ((Get-Date) -lt $watchUntil) {
  if (-not $exitAt -and $p.HasExited) { $exitAt = Get-Date }
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    $title = $q[3]
    if ($title -and ($title -match '(?i)smartscreen|windows protected|user account control|security warning|defender|unknown publisher')) {
      if (@($seen | Where-Object { $_ -eq $title }).Count -eq 0) {
        $seen = $seen + $title
        Beat ('    install-' + $Edition + ': a window appeared: [' + $title + '] class [' + $q[2] + '] pid ' + $q[1] + ' rect ' + $q[4])
        $null = Shot ('install-' + $Edition + '-prompt-' + $seen.Count + '.png')
      }
    }
  }
  Start-Sleep -Milliseconds 400
}
if (-not $exitAt -and $p.HasExited) { $exitAt = Get-Date }
$p.WaitForExit(600000) | Out-Null
if (-not $exitAt) { $exitAt = Get-Date }
$secs = [math]::Round(($exitAt - $t0).TotalSeconds, 1)
Beat ('  the prompt watch ran for 8 s; the install itself took ' + $secs + ' s from start to exit, which is the number the record keeps')
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode + ', after ' + $secs + ' s')
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 10)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Select-Object -Last 5)) { Beat ('    err: ' + $l) }
Beat ('  prompt windows observed during the install: ' + $seen.Count + ' (this image cannot raise SmartScreen or Defender prompts; see P1b)' + $(if ($seen.Count -gt 0) { ' [' + ($seen -join ' | ') + ']' } else { '' }))
$landed = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
Beat ('  files in ' + $appDir + ' after the install: ' + $landed.Count + ', bytes ' + (($landed | Measure-Object -Property Length -Sum).Sum))
Beat '  what is at the top of it:'
foreach ($e in @(Get-ChildItem $appDir -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 15)) {
  if ($e.PSIsContainer) { Beat ('    dir  ' + $e.Name) } else { Beat ('    file ' + $e.Name + ' ' + $e.Length + ' bytes') }
}
$expectPath = Join-Path (Get-Location) 'ci/fixtures/expected-installs.json'
$expectCount = 0
if (Test-Path $expectPath) {
  $ex = Get-Content $expectPath -Raw | ConvertFrom-Json
  if ($Mode -eq 'minimal') { $expectCount = [int]$ex.minimal } else { $expectCount = [int]$ex.$Edition }
}
$expectLabel = 'a Complete install'
if ($Mode -eq 'minimal') { $expectLabel = 'a Minimal install' }
if ($expectCount -gt 0) {
  Beat ('  the install folder holds ' + $landed.Count + ' files against the ' + $expectCount + ' ' + $expectLabel + ' should land for ' + $Edition + ': ' + ($landed.Count -eq $expectCount))
} else { Beat ('  no expected count is recorded for ' + $Edition + ' in this mode, so the count above is a reading and not a comparison') }
$reqPaths = @('Ryxo.cmd', 'bin\ryxo.bat', 'runtime\bin\java.exe', 'runtime\bin\javaw.exe', 'runtime\bin\server\jvm.dll', 'lib\ryxo.jar', 'build-record.json', 'build-record.txt', 'install-modes.cmd', 'assets\renders\theme-1.jpg')
$reqMissing = @()
foreach ($r in $reqPaths) {
  if (Test-Path (Join-Path $appDir $r)) { Beat ('    required path present: ' + $r) } else { $reqMissing = $reqMissing + $r; Beat ('    REQUIRED PATH MISSING: ' + $r) }
}
$leftOut = @(Get-Content $io -ErrorAction SilentlyContinue | Where-Object { $_ -match 'leaving out' })
Beat ('  install log lines saying "leaving out": ' + $leftOut.Count + $(if ($leftOut.Count -gt 0) { ' - on a Complete install any of these is a finding: [' + ($leftOut -join ' | ') + ']' } else { '' }))
$cmd = Join-Path $appDir 'Ryxo.cmd'
Beat ('  launcher present: ' + (Test-Path $cmd) + ', installed-edition.txt: [' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')
$det2 = 0
try { $det2 = @(Get-MpThreatDetection -ErrorAction Stop).Count } catch { }
Beat ('  Defender threat detections after the install: ' + $det2)

Beat 'P4: launch it and time the window'
if (-not (Test-Path $cmd)) { Beat '  there is no launcher, so nothing could be launched'; }
else {
  $t1 = Get-Date
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''; $t = 0
  while ($t -lt 90 -and -not $aw) { Start-Sleep -Milliseconds 500; $t++; $aw = App-Window }
  $toWindow = [math]::Round(((Get-Date) - $t1).TotalSeconds, 1)
  Beat ('  a window was up after ' + $toWindow + ' s: ' + [bool]$aw)
  if ($aw) {
    Beat ('  the window: [' + $aw.Split('|')[3] + '] rect ' + $aw.Split('|')[4])
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Seconds 4
    $null = Shot ('published-' + $Edition + '-running.png')
    $pids = @(App-Pids)
    Beat ('  app process(es): [' + ($pids -join ',') + ']')
    Start-Sleep -Seconds 20
    $null = Shot ('published-' + $Edition + '-running-late.png')
    Beat ('  a second capture 20 s later: published-' + $Edition + '-running-late.png, so a counter that fills slowly is not read as one that never fills')

  Beat 'P4b: every sidebar nav item, and whether it is inside the window at this screen size'
  try {
    Add-Type -AssemblyName UIAutomationClient -ErrorAction SilentlyContinue
    Add-Type -AssemblyName UIAutomationTypes -ErrorAction SilentlyContinue
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $els = @()
    foreach ($q in @(App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, [int]$q)
      foreach ($win in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          $ct = ''
          try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          if (-not $nm -or $ct -notmatch 'Button') { continue }
          $r = $el.Current.BoundingRectangle
          $els = $els + [pscustomobject]@{ Name = [string]$nm; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
    $wr = $null
    foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if (($q[3] -match '(?i)ryxo') -and ($q[2] -ne '#32770')) { $wr = $q[4] } }
    Beat ('  the window rect: [' + $wr + ']')
    $bottom = 0
    if ($wr) { $parts = $wr -split ','; $bottom = [int]$parts[1] + [int]$parts[3] }
    $side = @($els | Where-Object { $_.X -lt 520 -and $_.W -gt 100 })
    Beat ('  buttons in the left column (the nav): ' + $side.Count + ', window bottom y=' + $bottom)
    $outside = 0
    foreach ($e in $side) {
      $inside = ($e.Y + $e.H) -le $bottom
      if (-not $inside) { $outside++ }
      Beat ('    nav [' + $e.Name + '] rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + ', inside the window: ' + $inside)
    }
    Beat ('  nav items that fall below the window edge: ' + $outside)
  } catch { Beat ('  the accessibility tree could not be read for the sidebar check: ' + $_.Exception.Message) }
  }
  if (Test-Path $appLog) {
    Beat '  the app log, first 20 lines of this start and the last 10:'
    foreach ($l in @(Get-Content $appLog -Tail 10)) { Beat ('    ' + $l) }
    Copy-Item $appLog (Join-Path $OutDir ('published-' + $Edition + '.log')) -Force
  } else { Beat '  there is no app log' }
}

Beat 'P5: remove it again with the package own uninstaller'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 3
$uc = Join-Path $cfg 'ryxo-uninstall.cmd'
$regUninstall = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ryxo'
$regRun = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$runEntry = @(Get-ItemProperty -Path $regRun -Name 'Ryxo' -ErrorAction SilentlyContinue).Count -gt 0
Beat ('  before the removal: install folder ' + (Test-Path $appDir) + ', launcher ' + (Test-Path $cmd) + ', Start menu shortcut ' + (Test-Path $lnk) + ', Add-or-remove entry ' + (Test-Path $regUninstall) + ', Run entry ' + $runEntry)
$removed = $false
if (Test-Path $uc) {
  Beat ('  the uninstaller: ' + $uc + ' ' + (Get-Item $uc).Length + ' bytes')
  $uo = Join-Path $OutDir ('published-uninstall-' + $Edition + '-out.txt')
  $ue = Join-Path $OutDir ('published-uninstall-' + $Edition + '-err.txt')
  $t2 = Get-Date
  $up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $uc + '" /uninstall /quiet /from-copy < NUL')) -RedirectStandardOutput $uo -RedirectStandardError $ue -PassThru
  $unTimedOut = $false
  while (-not $up.HasExited -and ((Get-Date) - $t2).TotalSeconds -lt 180) { Start-Sleep -Seconds 1 }
  if (-not $up.HasExited) {
    $unTimedOut = $true
    Beat ('  the uninstaller had not exited after ' + [math]::Round(((Get-Date) - $t2).TotalSeconds, 1) + ' s, so it is recorded as not finishing rather than as a success; its window and output are captured, then it is ended')
    $null = Shot ('published-' + $Edition + '-uninstall-stuck.png')
    foreach ($f in [DS]::Windows()) { $q = $f.Split('|'); if ($q[3] -match '(?i)ryxo|setup|uninstall|console') { Beat ('    window while the uninstaller sat there: [' + $q[3] + '] class ' + $q[2] + ' pid ' + $q[1]) } }
    & taskkill /f /t /pid $up.Id 2>&1 | Out-Null
    Start-Sleep -Seconds 3
  }
  Beat ('  the uninstaller exited: ' + $up.HasExited + ', exit code ' + $up.ExitCode + ', after ' + [math]::Round(((Get-Date) - $t2).TotalSeconds, 1) + ' s, timed out: ' + $unTimedOut)
  if (Test-Path $uo) { foreach ($l in @(Get-Content $uo -ErrorAction SilentlyContinue | Select-Object -Last 40)) { Beat ('    out: ' + $l) } }
  if (Test-Path $uo) { foreach ($l in @(Get-Content $uo -ErrorAction SilentlyContinue | Where-Object { $_ -match '(?i)remov|delet|left|gone|\[[0-9]/[0-9]\]' } | Select-Object -First 60)) { Beat ('    removal step: ' + $l) } }
  Start-Sleep -Seconds 2
  $removed = -not (Test-Path $cmd)
  Beat ('  the launcher is gone after the uninstall: ' + $removed)
  Beat ('  the install folder itself is gone: ' + (-not (Test-Path $appDir)))
  Beat ('  the Start menu shortcut is gone: ' + (-not (Test-Path $lnk)))
  Beat ('  the Add-or-remove entry is gone: ' + (-not (Test-Path $regUninstall)))
  $runAfter = @(Get-ItemProperty -Path $regRun -Name 'Ryxo' -ErrorAction SilentlyContinue).Count -gt 0
  Beat ('  the Run entry is gone: ' + (-not $runAfter))
  $left = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
  Beat ('  files left in the install folder: ' + $left.Count)
  foreach ($l in ($left | Select-Object -First 10)) { Beat ('    left: ' + $l.Name) }
} else { Beat ('  there is no uninstaller at ' + $uc + ', so the removal was not attempted') }

if ($Motw) {
  Beat 'P6: the same file with the mark-of-the-web a browser download would leave, as a separate labelled case'
  $mzip = Join-Path $env:RUNNER_TEMP ('published-motw-' + $Edition + '.zip')
  Copy-Item $zip $mzip -Force
  $z = "[ZoneTransfer]`r`nZoneId=3`r`nReferrerUrl=https://github.com/sunjinoo/ryxo-downloads/releases/tag/v2.0.0`r`n"
  Set-Content -Path $mzip -Stream Zone.Identifier -Value $z -Encoding ascii
  $zread = (@(Get-Item -Path $mzip -Stream Zone.Identifier).Stream) -join ' '
  Beat ('  the mark-of-the-web was written by hand: ' + $zread)
  $mroot = Join-Path $env:RUNNER_TEMP ('published-motw-' + $Edition)
  if (Test-Path $mroot) { Remove-Item $mroot -Recurse -Force -ErrorAction SilentlyContinue }
  Expand-Archive -Path $mzip -DestinationPath $mroot -Force
  $mo = Join-Path $OutDir ('published-motw-install-' + $Edition + '-out.txt')
  $me = Join-Path $OutDir ('published-motw-install-' + $Edition + '-err.txt')
  $mp2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $mroot 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $mo -RedirectStandardError $me -PassThru
  $seen2 = @(Prompts-Seen 10 ('motw-' + $Edition))
  $mp2.WaitForExit(600000) | Out-Null
  Beat ('  the marked install exited: ' + $mp2.HasExited + ', exit code ' + $mp2.ExitCode)
  foreach ($l in @(Get-Content $mo -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    out: ' + $l) }
  Beat ('  prompt windows observed with the mark-of-the-web: ' + $seen2.Count + ' (this image cannot raise SmartScreen or Defender prompts; see P1b)' + $(if ($seen2.Count -gt 0) { ' [' + ($seen2 -join ' | ') + ']' } else { '' }))
  Beat '  this case exists because a script download leaves no mark-of-the-web; it is not the published download path, it is the browser one'
}

Beat 'P7: the record'
$rec = Join-Path $OutDir ('published-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @(
  ('package ' + $Edition),
  ('url ' + $Url),
  ('bytes ' + $bytes),
  ('sha256 ' + $hash),
  ('published sum given ' + $Sha256),
  ('sum matched ' + ($hash -eq ([string]$Sha256).Trim().ToLower())),
  ('sums file cross-check ' + $(if ($sumsChecked) { 'the asset line was found in the sums file and compared' } else { 'FAIL: the sums file carries no line for this asset' })),
  ('sums file agreed with the download ' + $(if ($null -ne $sumsAgree) { $sumsAgree } else { 'not compared' })),
  ('mark-of-the-web on the script download ' + $zone),
  ('install mode requested ' + $Mode),
  ('install exit ' + $(if ($p) { $p.ExitCode } else { 'not run' })),
  ('install seconds ' + $(if ($secs) { $secs } else { 'not run' })),
  ('Setup.cmd /check exit ' + $checkExe.ExitCode + ' (' + $checkMeaning + '), printed the frozen commit ' + $(if ($frozenCommit) { [string]($checkText -match [regex]::Escape($frozenCommit)) } else { 'no frozen commit given' }) + ', named this edition ' + [string]($checkText -match [regex]::Escape($Edition))),
  ('prompt windows observed during install ' + $seen.Count + ' (this image cannot raise a SmartScreen or Defender prompt; an absent prompt is not a clean-file result)'),
  ('what this machine cannot test SmartScreenEnabled [' + $ss.SmartScreenEnabled + '], Defender RealTimeProtectionEnabled ' + $mpRtp + ', exclusions [' + (@($prefPaths) -join ' | ') + '], no mark-of-the-web on a script download'),
  ('window up ' + [bool]$aw + ' after ' + $toWindow + ' s'),
  ('screenshot published-' + $Edition + '-running.png'),
  ('screenshot 20 s later published-' + $Edition + '-running-late.png'),
  ('uninstall attempted ' + (Test-Path $uc)),
  ('uninstall timed out after 180 s ' + $(if ($null -ne $unTimedOut) { $unTimedOut } else { 'not run' })),
  ('files landed ' + $landed.Count + ' against ' + $expectCount + ' expected, required paths missing ' + $reqMissing.Count + ', leaving-out lines ' + $leftOut.Count),
  ('launcher gone after uninstall ' + $removed),
  ('defender detections before/after download/after install ' + $det0 + '/' + $det1 + '/' + $det2)
)
Beat ('  record written: ' + $rec)
foreach ($l in @(Get-Content $rec)) { Beat ('    ' + $l) }
Beat '  this run is evidence about the published build, not about any freeze candidate, and it is not a release gate'
if ($SumsUrl -and $sumsFetched -and -not $sumsChecked) { throw 'the published sums file carried no line for this asset, so the published sum was never cross-checked and this record does not count' }
if ($SumsUrl -and $sumsAgree -eq $false) { throw 'the published sums file disagrees with the downloaded bytes, so this record does not count' }
Beat 'done'
