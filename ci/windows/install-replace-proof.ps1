<#
Install one edition over an existing installation of the same edition: the previous package first, then the new one on
top of it, with a file-by-file record of the install folder and the user data before and after.

This is the replace case. The package installed first is an older build, cut from an older tag: it is a fixture, not a
release candidate, so its own behaviour is recorded only as far as it proves that it installed and wrote its settings,
and none of it is reported as the product's behaviour. Both builds say version 2.0.0 - 2.0.0 is the first release - so
what this run shows is install-over-existing with genuinely different code underneath, which the report calls
"upgrade from an older build, same version". It is not a version migration, and nothing here calls it one.

Nothing here asserts a pass. Every line is a reading: a manifest of relative path, size and sha256 per file, a diff
between the two manifests, and the settings and user-data files with their hashes before and after.
#>
param(
  [string]$OldRoot = '',
  [string]$NewRoot = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-replace-' + $Edition + '.txt')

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

function Clean-Name([string]$s) {
  $t = $s -replace "`r", ' ' -replace "`n", ' / '
  if ($t.Length -gt 140) { $t = $t.Substring(0, 140) + '...' }
  return $t
}


function Short([string]$h) { if ($h -and $h.Length -ge 16) { return $h.Substring(0, 16) } return [string]$h }

function Manifest([string]$dir, [string]$outFile) {
  $rows = @()
  if (Test-Path $dir) {
    foreach ($f in @(Get-ChildItem $dir -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
      $rel = $f.FullName
      if ($rel.StartsWith($dir)) { $rel = $rel.Substring($dir.Length).TrimStart('\') }
      $h = 'unreadable'
      try { $h = (Get-FileHash -Algorithm SHA256 -Path $f.FullName -ErrorAction Stop).Hash.ToLower() } catch { }
      $rows = $rows + [pscustomobject]@{ Rel = $rel; Size = $f.Length; Sha = $h }
    }
  }
  Set-Content -Path $outFile -Value @($rows | ForEach-Object { $_.Rel + '|' + $_.Size + '|' + $_.Sha })
  return $rows
}

function Diff-Manifests($old, $new, [string]$tag, [string]$prefix) {
  $o = @{}
  foreach ($r in $old) { $o[$r.Rel] = $r }
  $n = @{}
  foreach ($r in $new) { $n[$r.Rel] = $r }
  $added = @(); $removed = @(); $changed = @(); $same = 0
  foreach ($k in $n.Keys) {
    if (-not $o.ContainsKey($k)) { $added = $added + $k }
    elseif ($o[$k].Sha -ne $n[$k].Sha) { $changed = $changed + $k }
    else { $same = $same + 1 }
  }
  foreach ($k in $o.Keys) { if (-not $n.ContainsKey($k)) { $removed = $removed + $k } }
  Beat ('  ' + $tag + ': files before ' + $old.Count + ', after ' + $new.Count + ', unchanged ' + $same + ', changed ' + $changed.Count + ', added ' + $added.Count + ', removed ' + $removed.Count)
  foreach ($k in @($changed | Sort-Object)) { Beat ('    ' + $prefix + ' changed: ' + $k + ' (' + (Short $o[$k].Sha) + ' -> ' + (Short $n[$k].Sha) + ')') }
  foreach ($k in @($added | Sort-Object)) { Beat ('    ' + $prefix + ' added: ' + $k) }
  foreach ($k in @($removed | Sort-Object)) { Beat ('    ' + $prefix + ' removed: ' + $k) }
  return [pscustomobject]@{ Same = $same; Changed = $changed.Count; Added = $added.Count; Removed = $removed.Count }
}

function Jars-In([string]$dir) {
  $out = @()
  if (-not (Test-Path $dir)) { return $out }
  foreach ($f in @(Get-ChildItem $dir -Recurse -File -Filter '*.jar' -ErrorAction SilentlyContinue | Sort-Object FullName)) {
    $out = $out + [pscustomobject]@{ Rel = $f.Name; Size = $f.Length; Sha = (Get-FileHash -Algorithm SHA256 -Path $f.FullName).Hash.ToLower() }
  }
  return $out
}

Beat ('R0: the two packages, before either is installed. edition: ' + $Edition)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 2
Beat ('  screen now: ' + [DS]::Screen())
Beat ('  old package root: ' + $OldRoot + ', files: ' + (@(Get-ChildItem $OldRoot -Recurse -File -ErrorAction SilentlyContinue).Count) + ', Setup.cmd present: ' + (Test-Path (Join-Path $OldRoot 'Setup.cmd')))
Beat ('  new package root: ' + $NewRoot + ', files: ' + (@(Get-ChildItem $NewRoot -Recurse -File -ErrorAction SilentlyContinue).Count) + ', Setup.cmd present: ' + (Test-Path (Join-Path $NewRoot 'Setup.cmd')))
if (-not (Test-Path (Join-Path $OldRoot 'Setup.cmd'))) { Beat '  the old package root has no Setup.cmd, so there is nothing to install first'; Beat 'done'; return }
if (-not (Test-Path (Join-Path $NewRoot 'Setup.cmd'))) { Beat '  the new package root has no Setup.cmd, so there is nothing to install over it'; Beat 'done'; return }
foreach ($pm in @('lib\PresentMon.exe', 'PresentMon.exe')) {
  Beat ('  ' + $pm + ' in the old package: ' + (Test-Path (Join-Path $OldRoot $pm)) + ', in the new package: ' + (Test-Path (Join-Path $NewRoot $pm)) + ' - the older fixture predates the bundling, so its absence there is expected and is not a defect')
}
Beat '  the package installed first is a fixture from an older tag: not a release candidate, and its own behaviour is not reported as the product behaviour'
foreach ($r in @(Get-ChildItem $OldRoot -Recurse -File -Filter 'build-record.json' -ErrorAction SilentlyContinue | Select-Object -First 1)) {
  Beat ('  old build record, whole file:')
  foreach ($l in @(Get-Content $r.FullName -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
}
foreach ($r in @(Get-ChildItem $NewRoot -Recurse -File -Filter 'build-record.json' -ErrorAction SilentlyContinue | Select-Object -First 1)) {
  Beat ('  new build record, whole file:')
  foreach ($l in @(Get-Content $r.FullName -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
}
$oldJars = @(Jars-In $OldRoot)
$newJars = @(Jars-In $NewRoot)
Beat ('  jar files inside the old package: ' + $oldJars.Count)
foreach ($j in $oldJars) { Beat ('    old ' + $j.Rel + ' ' + $j.Size + ' bytes sha256 ' + $j.Sha) }
Beat ('  jar files inside the new package: ' + $newJars.Count)
foreach ($j in $newJars) { Beat ('    new ' + $j.Rel + ' ' + $j.Size + ' bytes sha256 ' + $j.Sha) }
foreach ($r in @(Get-ChildItem $OldRoot -Recurse -File -Filter 'build-record.json' -ErrorAction SilentlyContinue | Select-Object -First 1)) { Beat ('  old build record: ' + $r.FullName + ' sha256 ' + (Get-FileHash -Algorithm SHA256 -Path $r.FullName).Hash.ToLower()) }
foreach ($r in @(Get-ChildItem $NewRoot -Recurse -File -Filter 'build-record.json' -ErrorAction SilentlyContinue | Select-Object -First 1)) { Beat ('  new build record: ' + $r.FullName + ' sha256 ' + (Get-FileHash -Algorithm SHA256 -Path $r.FullName).Hash.ToLower()) }

Beat 'R1: install the old package first, as it ships'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 2
$io = Join-Path $OutDir 'replace-install-old-out.txt'
$ie = Join-Path $OutDir 'replace-install-old-err.txt'
$p1 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $OldRoot 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the old install exited with code ' + $p1.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 8)) { Beat ('    out: ' + $l) }
$cmd = Join-Path $appDir 'Ryxo.cmd'
Beat ('  the install folder is ' + $appDir + ', launcher present: ' + (Test-Path $cmd))
Beat ('  installed-edition.txt after the old install: [' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')
Beat ('  version markers left by the old install:')
foreach ($vf in @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)version|build-record|installed-edition' } | Select-Object -First 8)) { Beat ('    ' + $vf.Name + ' ' + $vf.Length + ' bytes: [' + ((@(Get-Content $vf.FullName -ErrorAction SilentlyContinue | Select-Object -First 3)) -join ' / ') + ']') }
if (-not (Test-Path $cmd)) { Beat '  the old package did not install, so the replace case cannot run'; Beat 'done'; return }

Beat 'R2: the install folder and the user data as the old install leaves them'
$oldMan = @(Manifest $appDir (Join-Path $OutDir 'replace-manifest-old.txt'))
Beat ('  files in the install folder: ' + $oldMan.Count + ', manifest written to ' + (Join-Path $OutDir 'replace-manifest-old.txt'))
$oldCfg = @(Manifest $cfg (Join-Path $OutDir 'replace-userdata-old.txt'))
Beat ('  files under ' + $cfg + ': ' + $oldCfg.Count)
foreach ($r in $oldCfg) { Beat ('    user data: ' + $r.Rel + ' ' + $r.Size + ' bytes sha256 ' + (Short $r.Sha)) }
Beat 'R3: one run of the old install, so it writes whatever it writes on a first run'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
$aw = ''; $t = 0
while ($t -lt 80 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  a window was up after ' + $t + ' s: ' + [bool]$aw)
Start-Sleep -Seconds 10
$null = Shot 'replace-old-running.png'
$sf = Join-Path $cfg ('settings-' + $Edition + '.json')
Beat ('  the settings file: ' + $sf + ' exists: ' + (Test-Path $sf))
if (Test-Path $sf) {
  Beat ('    its sha256 before the replace: ' + (Get-FileHash -Algorithm SHA256 -Path $sf).Hash.ToLower())
  foreach ($l in @(Get-Content $sf)) { Beat ('    before: ' + $l.Trim()) }
}
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
Start-Sleep -Seconds 4
Beat ('  app process(es) still running before the replace: [' + ((App-Pids) -join ',') + '] - empty means nothing of the old install is holding a file open')
$oldCfg2 = @(Manifest $cfg (Join-Path $OutDir 'replace-userdata-before.txt'))
Beat ('  files under ' + $cfg + ' after that run: ' + $oldCfg2.Count)
foreach ($r in $oldCfg2) { Beat ('    user data before: ' + $r.Rel + ' ' + $r.Size + ' bytes sha256 ' + (Short $r.Sha)) }

Beat 'R4: install the new package over the existing installation, the same way'
$io2 = Join-Path $OutDir 'replace-install-new-out.txt'
$ie2 = Join-Path $OutDir 'replace-install-new-err.txt'
$p2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $NewRoot 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io2 -RedirectStandardError $ie2 -PassThru -Wait
Beat ('  the new install exited with code ' + $p2.ExitCode)
foreach ($l in @(Get-Content $io2 -ErrorAction SilentlyContinue | Select-Object -Last 12)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie2 -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    err: ' + $l) }
Beat ('  installed-edition.txt after the new install: [' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')
Beat ('  app process(es) during the replace: [' + ((App-Pids) -join ',') + ']')

Beat ('  version markers after the new install:')
foreach ($vf in @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)version|build-record|installed-edition' } | Select-Object -First 8)) { Beat ('    ' + $vf.Name + ' ' + $vf.Length + ' bytes: [' + ((@(Get-Content $vf.FullName -ErrorAction SilentlyContinue | Select-Object -First 3)) -join ' / ') + ']') }
Beat '  both builds carry version 2.0.0, so this is install over an existing installation with different code underneath, not a version migration'

Beat 'R5: the install folder after the replace, against the old one'
$newMan = @(Manifest $appDir (Join-Path $OutDir 'replace-manifest-new.txt'))
$d = Diff-Manifests $oldMan $newMan 'install folder' 'file'
$newJarsInstalled = @(Jars-In $appDir)
Beat ('  jar files now in the install folder: ' + $newJarsInstalled.Count)
foreach ($j in $newJarsInstalled) { Beat ('    installed ' + $j.Rel + ' ' + $j.Size + ' bytes sha256 ' + $j.Sha) }
$matchOld = 0; $matchNew = 0
foreach ($j in $newJarsInstalled) { if (@($oldJars | Where-Object { $_.Sha -eq $j.Sha }).Count -gt 0) { $matchOld++ }; if (@($newJars | Where-Object { $_.Sha -eq $j.Sha }).Count -gt 0) { $matchNew++ } }
Beat ('  installed jars whose sha256 matches the old package: ' + $matchOld + ', matches the new package: ' + $matchNew + ', installed jars: ' + $newJarsInstalled.Count)
if ($newJarsInstalled.Count -gt 0 -and $matchNew -eq $newJarsInstalled.Count -and $matchOld -eq 0) { Beat '  the installed jar is the new package own jar: the files were replaced, not left over' }
elseif ($matchOld -gt 0) { Beat '  at least one installed jar still matches the old package, so the replace left old bytes in place' }

Beat 'R6: the settings and the user data after the replace'
$newCfg = @(Manifest $cfg (Join-Path $OutDir 'replace-userdata-after.txt'))
$d2 = Diff-Manifests $oldCfg2 $newCfg 'user data' 'userdata'
if (Test-Path $sf) {
  Beat ('    the settings file sha256 after the replace: ' + (Get-FileHash -Algorithm SHA256 -Path $sf).Hash.ToLower())
  foreach ($l in @(Get-Content $sf)) { Beat ('    after: ' + $l.Trim()) }
} else { Beat ('  there is no settings file at ' + $sf + ' after the replace') }
$kept = 0; $lost = 0
foreach ($r in $oldCfg2) { if (@($newCfg | Where-Object { $_.Rel -eq $r.Rel }).Count -gt 0) { $kept++ } else { $lost++ } }
Beat ('  user-data files present before the replace: ' + $oldCfg2.Count + ', still present after: ' + $kept + ', gone after: ' + $lost)
foreach ($r in $oldCfg2) { if (@($newCfg | Where-Object { $_.Rel -eq $r.Rel }).Count -eq 0) { Beat ('    gone after the replace: ' + $r.Rel) } }

Beat 'R7: the app from the replaced installation'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '"')) -WorkingDirectory $appDir -PassThru | Out-Null
$aw = ''; $t = 0
while ($t -lt 80 -and -not $aw) { Start-Sleep -Seconds 1; $t++; $aw = App-Window }
Beat ('  a window was up after ' + $t + ' s: ' + [bool]$aw)
$pids = @(App-Pids)
Beat ('  app process(es): [' + ($pids -join ',') + ']')
if ($aw) {
  Hide-RunnerConsole
  Dismiss-OSDialogs
  Start-Sleep -Seconds 3
  $null = Shot 'replace-new-running.png'
}
if (Test-Path $appLog) {
  Beat '  the last 30 lines of the app log after the replace, unedited:'
  foreach ($l in @(Get-Content $appLog -Tail 30)) { Beat ('    ' + $l) }
  Copy-Item $appLog (Join-Path $OutDir ('ryxo-replace-' + $Edition + '.log')) -Force
  Beat ('  the whole log copied to ' + (Join-Path $OutDir ('ryxo-replace-' + $Edition + '.log')))
} else { Beat '  there is no app log' }
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
$rec = Join-Path $OutDir ('replace-record-' + $Edition + '.txt')
Set-Content -Path $rec -Value @(
  'edition ' + $Edition,
  'old install exit ' + $p1.ExitCode,
  'new install exit ' + $p2.ExitCode,
  'install folder files old ' + $oldMan.Count + ' new ' + $newMan.Count,
  'install folder unchanged ' + $d.Same + ' changed ' + $d.Changed + ' added ' + $d.Added + ' removed ' + $d.Removed,
  'installed jars ' + $newJarsInstalled.Count + ' matching new package ' + $matchNew + ' matching old package ' + $matchOld,
  'user data files before ' + $oldCfg2.Count + ' kept ' + $kept + ' lost ' + $lost,
  'user data unchanged ' + $d2.Same + ' changed ' + $d2.Changed + ' added ' + $d2.Added + ' removed ' + $d2.Removed,
  'app window after the replace ' + [bool]$aw
)
Beat ('  record written: ' + $rec)
Beat '  this run is the replace case: an older build installed first, the new package installed over it. Both say 2.0.0, so the report calls it "upgrade from an older build, same version" and never a version migration. The older build is a fixture, and none of its own behaviour is reported as the product behaviour.'
Beat 'done'
