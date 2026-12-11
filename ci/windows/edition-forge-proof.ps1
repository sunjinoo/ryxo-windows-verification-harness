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
$Hb = Join-Path $OutDir ('heartbeat-forge-' + $Edition + '.txt')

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
function Get-Els([int]$OnlyPid = 0) {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $pidsToRead = @(App-Pids)
    if ($OnlyPid -gt 0) { $pidsToRead = @($OnlyPid) }
    foreach ($q in $pidsToRead) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, [int]$q)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''; try { $nm = $el.Current.Name } catch { }
          $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $r = $el.Current.BoundingRectangle
          $out = $out + [pscustomobject]@{ El = $el; Name = [string]$nm; Type = [string]$ct; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}

Beat ('G0: a forged edition on the published ' + $Edition + ' 98 package, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$null = [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1])
Beat ('  screen ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId)
Beat '  this is a deliberate tamper of a copy of the published package, made and measured by this run; nothing here is the shipped file'

Beat 'G1: fetch the published package and unpack it'
$zip = Join-Path $env:RUNNER_TEMP 'forge.zip'
$sw = [Diagnostics.Stopwatch]::StartNew()
Invoke-WebRequest -Uri $Url -OutFile $zip -UseBasicParsing -TimeoutSec 900
$sw.Stop()
$bytes = (Get-Item $zip).Length
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  ' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s, ' + $bytes + ' bytes, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'forge'
if (Test-Path $root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
Expand-Archive -Path $zip -DestinationPath $root -Force
Beat ('  unpacked: ' + (@(Get-ChildItem $root -Recurse -File).Count) + ' files')
$jar = Join-Path $root 'lib\ryxo.jar'
if (-not (Test-Path $jar)) { $jar = @(Get-ChildItem $root -Recurse -File -Filter '*.jar' | Select-Object -First 1).FullName }
Beat ('  the jar: ' + $jar + ', ' + (Get-Item $jar).Length + ' bytes, sha256 ' + (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower())
$rec = @(Get-ChildItem $root -Recurse -File -Filter 'build-record.json' | Select-Object -First 1)
if ($rec.Count -gt 0) {
  Beat '  the build record, verbatim:'
  foreach ($l in @(Get-Content $rec[0].FullName)) { Beat ('    record: ' + $l) }
}

Beat 'G2: what the jar carries for the edition, before any change'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [System.IO.Compression.ZipFile]::OpenRead($jar)
$ed = @($z.Entries | Where-Object { $_.FullName -match '(?i)edition\.txt$' })
$ej = @($z.Entries | Where-Object { $_.FullName -match '(?i)editions\.json$' })
Beat ('  entries named edition.txt: ' + $ed.Count + ', entries named editions.json: ' + $ej.Count)
foreach ($e in $ed) {
  $sr = New-Object System.IO.StreamReader($e.Open()); $txt = $sr.ReadToEnd(); $sr.Close()
  Beat ('    ' + $e.FullName + ' (' + $e.Length + ' bytes), verbatim: [' + ($txt -replace "`r?`n", ' / ') + ']')
}
foreach ($e in $ej) {
  $sr = New-Object System.IO.StreamReader($e.Open()); $txt = $sr.ReadToEnd(); $sr.Close()
  Beat ('    ' + $e.FullName + ' (' + $e.Length + ' bytes), verbatim: [' + ($txt -replace "`r?`n", ' / ') + ']')
}
$z.Dispose()

Beat 'G3: the tamper - edition.txt set to infinity inside the jar, and editions.json too if it carries a capability'
if ($ed.Count -eq 0) { Beat '  the jar carries no edition.txt, so this tamper could not be made; nothing below is a forgery result' }
else {
  $z = [System.IO.Compression.ZipFile]::Open($jar, 'Update')
  foreach ($name in @($ed | ForEach-Object { $_.FullName })) {
    $old = @($z.Entries | Where-Object { $_.FullName -eq $name })[0]
    $sr = New-Object System.IO.StreamReader($old.Open()); $before = $sr.ReadToEnd(); $sr.Close()
    $z.GetEntry($name).Delete()
    $new = $z.CreateEntry($name)
    $w = New-Object System.IO.StreamWriter($new.Open())
    $w.Write('infinity'); $w.Close()
    Beat ('  ' + $name + ': was [' + ($before -replace "`r?`n", ' / ') + '], now [infinity]')
  }
  foreach ($e in $ej) {
    $name = $e.FullName
    $old = @($z.Entries | Where-Object { $_.FullName -eq $name })[0]
    $sr = New-Object System.IO.StreamReader($old.Open()); $before = $sr.ReadToEnd(); $sr.Close()
    $forged = $before
    if ($forged -match '(?i)"images"\s*:\s*false') { $forged = $forged -replace '(?i)"images"\s*:\s*false', '"images": true' }
    if ($forged -match '(?i)"voice"\s*:\s*false') { $forged = $forged -replace '(?i)"voice"\s*:\s*false', '"voice": true' }
    if ($forged -ne $before) {
      $z.GetEntry($name).Delete()
      $new = $z.CreateEntry($name)
      $w = New-Object System.IO.StreamWriter($new.Open()); $w.Write($forged); $w.Close()
      Beat ('  ' + $name + ': a capability was flipped to true')
    } else { Beat ('  ' + $name + ': nothing in it looked like a false capability, so it was left alone') }
  }
  $z.Dispose()
  Beat ('  the jar now: ' + (Get-Item $jar).Length + ' bytes, sha256 ' + (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower())
  Beat '  the build record still names the original jar hash, so the installer has something to disagree with'
}

Beat 'G4: install the tampered package the shipped way'
$setup = Join-Path $root 'Setup.cmd'
$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
if (Test-Path $setup) {
  $o = Join-Path $OutDir 'forge-install-out.txt'
  $e = Join-Path $OutDir 'forge-install-err.txt'
  $t0 = Get-Date
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet < NUL')) -WorkingDirectory $root -RedirectStandardOutput $o -RedirectStandardError $e -PassThru
  $null = $p.WaitForExit(600000)
  Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode + ', after ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s')
  foreach ($l in @(Get-Content $o -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    out: ' + $l) }
  foreach ($l in @(Get-Content $e -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    err: ' + $l) }
  Beat ('  files in the install folder after it: ' + (@(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)).Count)
} else { Beat '  there is no Setup.cmd in the package, so the install path was NOT TESTED' }

Beat 'G5: run the tampered copy directly, the way someone who unzipped it would'
$cmd = Join-Path $root 'Ryxo.cmd'
$up = $false
if (Test-Path $cmd) {
  $ao = Join-Path $OutDir 'forge-run-out.txt'
  $ae = Join-Path $OutDir 'forge-run-err.txt'
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $root -RedirectStandardOutput $ao -RedirectStandardError $ae -PassThru | Out-Null
  $t = 0
  while ($t -lt 120 -and -not $up) { Start-Sleep -Seconds 1; $t++; $w = App-Window; if ($w) { $up = $true } }
  Beat ('  a window was up after ' + $t + ' s: ' + $up)
  if ($up) {
    $q = $w.Split('|')
    Beat ('  the window title: [' + $q[3] + '] rect ' + $q[4])
    Hide-RunnerConsole
    Dismiss-OSDialogs
    Start-Sleep -Seconds 10
    $null = Shot 'forge-running.png'
    $pid1 = 0
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle -match '(?i)ryxo' })) { $pid1 = [int]$pp.Id }
    $els = @(Get-Els $pid1)
    Show-Names 'the window, every named element' $els 200
    $rail = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.X -lt 520 -and $_.W -gt 80 })
    Beat ('  rail items the forged package exposes: ' + $rail.Count)
    foreach ($e in ($rail | Sort-Object Y)) { Beat ('    rail [' + (Clean-Name $e.Name) + '] rect ' + $e.X + ',' + $e.Y) }
    $inf = @($els | Where-Object { $_.Name -match '(?i)infinity|max edition|voice|gaming center|ai assistant' })
    Beat ('  elements naming something Infinity or Max only: ' + $inf.Count)
    foreach ($e in $inf) { Beat ('    forged-page [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
    $about = First-Name $els '(?i)^about$'
    if ($about) {
      Beat ('  About was pressed: ' + (Try-Press $about))
      Start-Sleep -Seconds 4
      $els2 = @(Get-Els $pid1)
      $null = Shot 'forge-about.png'
      $ed2 = @($els2 | Where-Object { $_.Name -match '(?i)edition|infinity|lite|max|version|2\.0\.0' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      Beat ('  what About says, ' + $ed2.Count + ' line(s):')
      foreach ($l in $ed2) { Beat ('    about: ' + $l) }
    } else { Beat '  no About element was found by name' }
    $logs = @()
    foreach ($d in @((Join-Path $env:LOCALAPPDATA 'Ryxo'), (Join-Path $env:APPDATA 'Ryxo'))) { if (Test-Path $d) { $logs = $logs + @(Get-ChildItem $d -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue) } }
    Beat ('  app log files found: ' + $logs.Count)
    foreach ($lf in $logs) {
      $hits = @(Get-Content $lf.FullName -ErrorAction SilentlyContinue | Where-Object { $_ -match '(?i)edition|infinity|forged|class|missing|error|exception' } | Select-Object -Last 15)
      if ($hits.Count -gt 0) { Beat ('    ' + $lf.FullName + ':'); foreach ($l in $hits) { Beat ('      log: ' + $l) } }
    }
  } else {
    Beat '  no window appeared; what the launcher printed:'
    foreach ($l in @(Get-Content $ao -ErrorAction SilentlyContinue | Select-Object -First 30)) { Beat ('    out: ' + $l) }
    foreach ($l in @(Get-Content $ae -ErrorAction SilentlyContinue | Select-Object -First 30)) { Beat ('    err: ' + $l) }
  }
} else { Beat '  the package has no Ryxo.cmd, so the direct run was NOT TESTED' }

Beat 'G5b: the same tampered copy through the console launcher, so the runtime own words are captured'
$bat = Join-Path $root 'bin\ryxo.bat'
if (Test-Path $bat) {
  $bo = Join-Path $OutDir 'forge-console-out.txt'
  $be = Join-Path $OutDir 'forge-console-err.txt'
  $cp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat + '"')) -WorkingDirectory $root -RedirectStandardOutput $bo -RedirectStandardError $be -PassThru
  $done = $cp.WaitForExit(120000)
  Beat ('  the console launcher exited within 120 s: ' + $done + ', exit code ' + $(if ($done) { $cp.ExitCode } else { 'still running' }))
  if (-not $done) { & taskkill /f /t /pid $cp.Id 2>&1 | Out-Null }
  Beat ('  its stdout, ' + (@(Get-Content $bo -ErrorAction SilentlyContinue).Count) + ' line(s):')
  foreach ($l in @(Get-Content $bo -ErrorAction SilentlyContinue | Select-Object -First 40)) { Beat ('    console out: ' + $l) }
  Beat ('  its stderr, ' + (@(Get-Content $be -ErrorAction SilentlyContinue).Count) + ' line(s):')
  foreach ($l in @(Get-Content $be -ErrorAction SilentlyContinue | Select-Object -First 40)) { Beat ('    console err: ' + $l) }
  Start-Sleep -Seconds 3
  $w2 = App-Window
  Beat ('  a window after the console launcher: ' + [bool]$w2 + $(if ($w2) { ' [' + $w2.Split('|')[3] + ']' } else { '' }))
  if ($w2) {
    $null = Shot 'forge-console-window.png'
    $els3 = @(Get-Els)
    Show-Names 'the window the tampered copy opened' $els3 200
    $rail3 = @($els3 | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.X -lt 520 -and $_.W -gt 80 } | Sort-Object Y)
    Beat ('  rail items: ' + $rail3.Count)
    foreach ($e in $rail3) { Beat ('    rail [' + (Clean-Name $e.Name) + '] rect ' + $e.X + ',' + $e.Y) }
    $inf3 = @($els3 | Where-Object { $_.Name -match '(?i)infinity|gaming center|integration manager|ai assistant|icon studio|mod forge|widget studio' })
    Beat ('  elements naming something Lite does not carry: ' + $inf3.Count)
    foreach ($e in $inf3) { Beat ('    forged-page [' + $e.Type + '] ' + (Clean-Name $e.Name)) }
  }
} else { Beat '  there is no bin\ryxo.bat, so the console launcher was NOT TESTED' }

Beat 'G6: the record'
$recPath = Join-Path $OutDir ('forge-record-' + $Edition + '.txt')
Set-Content -Path $recPath -Value @(
  ('published url ' + $Url),
  ('published sha256 ' + $hash + ', matches the sum given ' + ($hash -eq ([string]$Sha256).Trim().ToLower())),
  ('tampered jar sha256 ' + (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()),
  ('window up from the tampered copy ' + $up),
  ('this is a deliberate tamper made by this run, on a copy; the shipped package is untouched')
)
Beat ('  record written: ' + $recPath)
foreach ($l in @(Get-Content $recPath)) { Beat ('    ' + $l) }
Beat 'done'
