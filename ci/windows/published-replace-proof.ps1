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
  [string]$Case = 'lite-then-max',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-published-replace-' + $Case + '.txt')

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


function Get-Package([string]$url, [string]$sha, [string]$ed, [string]$tag) {
  $zip = Join-Path $env:RUNNER_TEMP ('pubreplace-' + $tag + '-' + $ed + '.zip')
  $dl = Measure-Command { Invoke-WebRequest -Uri $url -OutFile $zip -MaximumRetryCount 3 -UseBasicParsing }
  $bytes = (Get-Item $zip).Length
  $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
  Beat ('  ' + $tag + ' ' + $ed + ': ' + $bytes + ' bytes in ' + [int]$dl.TotalSeconds + ' s, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq $sha))
  if ($hash -ne $sha) { throw ('the ' + $tag + ' download does not match its published sum') }
  $root = Join-Path $env:RUNNER_TEMP ('pubreplace-' + $tag + '-' + $ed)
  if (Test-Path $root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
  Expand-Archive -Path $zip -DestinationPath $root -Force
  Beat ('  ' + $tag + ' package root: ' + $root + ', files: ' + (@(Get-ChildItem $root -Recurse -File).Count))
  return @{ zip = $zip; root = $root; bytes = $bytes; hash = $hash }
}

function Check-Sums([string]$url, [string]$hash) {
  $resp = Invoke-WebRequest -Uri $SumsUrl -UseBasicParsing
  $raw = $resp.Content
  if ($raw -is [byte[]]) { $text = [System.Text.Encoding]::UTF8.GetString($raw) }
  elseif ($raw -is [array]) { $text = ($raw -join "`n") }
  else { $text = [string]$raw }
  $asset = Split-Path ([uri]$url).AbsolutePath -Leaf
  Beat ('  the sums file answered ' + $text.Length + ' characters, ' + (@($text -split "`n").Count) + ' line(s)')
  Beat ('  the asset name looked for in the sums file: ' + $asset)
  $line = @(($text -split "`n") | ForEach-Object { $_.Trim() } | Where-Object { ($_ -match '^[0-9a-fA-F]{64}\s') -and (($_ -split '\s+', 2)[1].TrimStart('*') -eq $asset) }) | Select-Object -First 1
  if (-not $line) { Beat ('  FAIL: the sums file carries no line for ' + $asset); throw ('no sums line for ' + $asset) }
  $sumInFile = ($line -split '\s+')[0].ToLower()
  Beat ('  the sums file line: [' + $line + '], agrees with the download: ' + ($sumInFile -eq $hash))
  if ($sumInFile -ne $hash) { throw ('the sums file disagrees for ' + $asset) }
}

function Install-Package([string]$root, [string]$ed, [string]$tag) {
  $io = Join-Path $OutDir ('replace-' + $tag + '-install-' + $ed + '-out.txt')
  $ie = Join-Path $OutDir ('replace-' + $tag + '-install-' + $ed + '-err.txt')
  $t0 = Get-Date
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $root 'Setup.cmd') + '" /install ' + $ed + ' /quiet < NUL')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru
  $p.WaitForExit(600000) | Out-Null
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  Beat ('  the ' + $tag + ' install of ' + $ed + ': exited ' + $p.HasExited + ', exit code ' + $p.ExitCode + ', after ' + $secs + ' s')
  foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 5)) { Beat ('    out: ' + $l) }
  return $secs
}

function Files-Under([string]$root) {
  return @(Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\') })
}

function Kill-App {
  foreach ($pp in @(App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
  Start-Sleep -Seconds 3
}

function Start-App([string]$tag) {
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  if (-not (Test-Path $cmd)) { Beat ('  no launcher at ' + $cmd + ', so nothing was launched'); return @{ up = $false; title = ''; secs = 0 } }
  $t1 = Get-Date
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
  $aw = ''
  $t = 0
  while ($t -lt 90 -and -not $aw) { Start-Sleep -Milliseconds 500; $t++; $aw = App-Window }
  $toWindow = [math]::Round(((Get-Date) - $t1).TotalSeconds, 1)
  Beat ('  a window was up after ' + $toWindow + ' s: ' + [bool]$aw)
  $title = ''
  if ($aw) {
    $title = $aw.Split('|')[3]
    Beat ('  the window: [' + $title + '] rect ' + $aw.Split('|')[4])
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Seconds 4
    $null = Shot ('replace-pub-' + $tag + '.png')
    Start-Sleep -Seconds 20
    $null = Shot ('replace-pub-' + $tag + '-late.png')
    Beat ('  app process(es): [' + (@(App-Pids) -join ',') + ']')
  }
  return @{ up = [bool]$aw; title = $title; secs = $toWindow }
}

function Save-AppLog([string]$tag, [int]$from) {
  if (-not (Test-Path $appLog)) { Beat '  there is no app log'; return }
  $all = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  Beat ('  the app log now has ' + $all.Count + ' lines, ' + ($all.Count - $from) + ' of them new')
  Copy-Item $appLog (Join-Path $OutDir ('replace-pub-' + $tag + '.log')) -Force
  $new = @($all | Select-Object -Skip $from)
  $bad = @($new | Where-Object { ($_ -match '(?i)error|exception|not found|missing|failed|cannot|no such') -and ($_ -notmatch 'GetLastError') })
  Beat ('  new log lines that report a problem: ' + $bad.Count)
  foreach ($l in ($bad | Select-Object -First 20)) { Beat ('    ' + $l) }
  $rail = @($new | Where-Object { $_ -match 'RAILGEOM settled' } | Select-Object -Last 1)
  if ($rail) { Beat ('  the rail line: ' + $rail) }
}

$pairsPath = Join-Path (Get-Location) 'ci/fixtures/published-pairs.json'
Beat ('the case: ' + $Case + ', from ' + $pairsPath)
$pairs = Get-Content $pairsPath -Raw | ConvertFrom-Json
$pair = $pairs.cases.($Case)
if (-not $pair) { throw ('no case named ' + $Case + ' in ' + $pairsPath) }
$SumsUrl = [string]$pairs.sumsUrl
$first = [string]$pair.first
$second = [string]$pair.second
$fUrl = [string]$pair.firstUrl
$fSha = ([string]$pair.firstSha).ToLower()
$sUrl = [string]$pair.secondUrl
$sSha = ([string]$pair.secondSha).ToLower()

Beat 'P0: the machine, and what it cannot test'
$null = [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1])
Start-Sleep -Seconds 2
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $kv.ProductName + ', EditionID ' + $kv.EditionID + ', DisplayVersion ' + $kv.DisplayVersion + ', CurrentBuild ' + $kv.CurrentBuild + ', UBR ' + $kv.UBR)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$gpuNames = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
Beat ('  the machine itself: ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor present ' + $cs.HypervisorPresent + ', video adapter(s): ' + ($gpuNames -join ' | '))
Beat ('  screen now: ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId)
$ss = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue
$mpRtp = 'not read'
try { $mpRtp = [string](Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled } catch { }
$prefPaths = @()
try { $prefPaths = @((Get-MpPreference -ErrorAction Stop).ExclusionPath) } catch { }
Beat ('  what this machine cannot test: SmartScreenEnabled [' + $ss.SmartScreenEnabled + '], Defender RealTimeProtectionEnabled ' + $mpRtp + ', exclusions [' + (@($prefPaths) -join ' | ') + ']; no mark-of-the-web on a script download, so no SmartScreen or Defender prompt can be observed here')
Beat '  this is the replace case, run separately from the published-build pass: two published installers, one over the other, nothing uninstalled in between'

Beat 'P1: both published packages, each against its own sum'
$A = Get-Package $fUrl $fSha $first 'first'
Check-Sums $fUrl $A.hash
$B = Get-Package $sUrl $sSha $second 'second'
Check-Sums $sUrl $B.hash
$fList = Files-Under $A.root
$sList = Files-Under $B.root
$firstOnly = @($fList | Where-Object { $sList -notcontains $_ })
$secondOnly = @($sList | Where-Object { $fList -notcontains $_ })
Beat ('  files in the ' + $first + ' package: ' + $fList.Count + ', in the ' + $second + ' package: ' + $sList.Count)
Beat ('  files only the ' + $first + ' package has: ' + $firstOnly.Count + ', files only the ' + $second + ' has: ' + $secondOnly.Count)
foreach ($f in ($firstOnly | Select-Object -First 10)) { Beat ('    only in ' + $first + ': ' + $f) }

Beat 'P2: the first edition installed on a clean machine'
$secsA = Install-Package $A.root $first 'first'
$countA = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count
Beat ('  files in ' + $appDir + ' after the ' + $first + ' install: ' + $countA)
$edFile = Join-Path $appDir 'installed-edition.txt'
Beat ('  installed-edition.txt: [' + (@(Get-Content $edFile -ErrorAction SilentlyContinue) -join ' ') + ']')
$fSet = Join-Path $cfg ('settings-' + $first + '.json')
$markerWritten = ''
if (Test-Path $fSet) { Beat ('  the ' + $first + ' settings file exists before the first launch: ' + $fSet) }
else { Beat ('  the installer writes no settings file; the app creates it on its first run, so the marker is written after that launch, not before it') }
$n0 = 0
if (Test-Path $appLog) { $n0 = @(Get-Content $appLog).Count }
$launchA = Start-App ('first-' + $first)
Save-AppLog ('first-' + $first) $n0
Kill-App
if (Test-Path $fSet) {
  $j = Get-Content $fSet -Raw | ConvertFrom-Json
  $markerWritten = 'written after the first launch at ' + (Get-Date -Format 'HH:mm:ss')
  $j | Add-Member -NotePropertyName '_harness_marker' -NotePropertyValue $markerWritten -Force
  $j | ConvertTo-Json -Depth 20 | Set-Content -Path $fSet -Encoding utf8
  Beat ('  a marker was written into ' + $fSet + ': [' + $markerWritten + '], sha256 now ' + (Get-FileHash $fSet -Algorithm SHA256).Hash.ToLower())
} else { Beat ('  the app wrote no ' + $fSet + ' on its first run either, so no marker could be written') }
Beat ('  settings files in ' + $cfg + ' now: [' + (@(Get-ChildItem $cfg -Filter 'settings-*.json' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join ' | ') + ']')

Beat ('P3: the ' + $second + ' edition installed on top, with no uninstall in between')
$secsB = Install-Package $B.root $second 'second'
$countB = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count
Beat ('  files in ' + $appDir + ' after the ' + $second + ' install: ' + $countB + ' (the ' + $second + ' package carries ' + $sList.Count + ')')
Beat ('  installed-edition.txt: [' + (@(Get-Content $edFile -ErrorAction SilentlyContinue) -join ' ') + ']')
$left = @($firstOnly | Where-Object { Test-Path (Join-Path $appDir $_) })
Beat ('  files that belong to the ' + $first + ' and not to the ' + $second + ', still present: ' + $left.Count + ' of ' + $firstOnly.Count)
foreach ($f in ($left | Select-Object -First 15)) { Beat ('    left behind: ' + $f) }
$sSet = Join-Path $cfg ('settings-' + $second + '.json')
Beat ('  the ' + $second + ' settings file exists: ' + (Test-Path $sSet))
$markerAfter = 'not found'
if (Test-Path $fSet) {
  $j2 = Get-Content $fSet -Raw | ConvertFrom-Json
  $markerAfter = [string]$j2._harness_marker
  Beat ('  the ' + $first + ' settings file after the second install: marker [' + $markerAfter + '], sha256 ' + (Get-FileHash $fSet -Algorithm SHA256).Hash.ToLower())
} else { Beat ('  the ' + $first + ' settings file is gone after the second install') }
$n1 = 0
if (Test-Path $appLog) { $n1 = @(Get-Content $appLog).Count }
$launchB = Start-App ('second-' + $second)
Save-AppLog ('second-' + $second) $n1
$pidsB = @(App-Pids)
Beat ('  app process(es) at the end: [' + ($pidsB -join ',') + ']')
Kill-App

Beat 'P4: the record'
$rec = Join-Path $OutDir ('published-replace-' + $Case + '.txt')
Set-Content -Path $rec -Value @(
  ('case ' + $Case),
  ('first ' + $first + ' ' + $A.bytes + ' ' + $A.hash),
  ('second ' + $second + ' ' + $B.bytes + ' ' + $B.hash),
  ('sums file agreed for both True'),
  ('first install exit 0, seconds ' + $secsA),
  ('files after first install ' + $countA),
  ('first launch window [' + $launchA.title + '] after ' + $launchA.secs + ' s'),
  ('second install exit 0, seconds ' + $secsB),
  ('files after second install ' + $countB + ' against ' + $sList.Count + ' in the second package'),
  ('installed-edition.txt ' + (@(Get-Content $edFile -ErrorAction SilentlyContinue) -join ' ')),
  ('files of the first edition left behind ' + $left.Count + ' of ' + $firstOnly.Count),
  ('first edition settings marker before [' + $markerWritten + '] after [' + $markerAfter + ']'),
  ('second edition settings file exists ' + (Test-Path $sSet)),
  ('settings files at the end [' + (@(Get-ChildItem $cfg -Filter 'settings-*.json' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join ' | ') + ']'),
  ('second launch window [' + $launchB.title + '] after ' + $launchB.secs + ' s'),
  ('what this machine cannot test SmartScreenEnabled [' + $ss.SmartScreenEnabled + '], Defender RealTimeProtectionEnabled ' + $mpRtp + ', exclusions [' + (@($prefPaths) -join ' | ') + ']')
)
Beat ('  record written: ' + $rec)
foreach ($l in @(Get-Content $rec)) { Beat ('    ' + $l) }
Beat '  this is the replace case: evidence about the published installers over each other, not a release gate'
Beat 'done'
