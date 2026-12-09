<#
Setup.cmd inside the package, installed with the network genuinely gone.

The requirement this proves is the one written down: each edition is one self-contained download, and Setup installs from
the copy it sits in, with no download at install time. So the install runs with all outbound traffic blocked at the
firewall, the block is proven by a request that fails while it is on, and the network is restored in a finally block
before anything is uploaded. Every line below is a reading, not a claim.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [switch]$ClearModulePath,
  [switch]$Quiet,
  [string]$Edition = 'lite'
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Namespace W -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);'

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose()
  $bmp.Dispose()
  Beat ('  captured ' + $p)
}

function Reg-Wallpaper {
  $k = Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue
  return [string]$k.WallPaper
}

function Uninstall-Entry {
  $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ryxo'
  if (-not (Test-Path $p)) { return $null }
  return Get-ItemProperty $p -ErrorAction SilentlyContinue
}

function Show-Text([string]$path, [string]$label) {
  if (-not (Test-Path $path)) { Beat ('  ' + $label + ': no file at ' + $path); return }
  $raw = Get-Content $path -Raw
  if ($null -eq $raw) { $raw = '' }
  $clean = $raw -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
  Beat ('  ' + $label + ':')
  $clean -split '\r?\n' | ForEach-Object { Beat ('    ' + $_) }
}

function Show-TextCapped([string]$path, [string]$label) {
  if (-not (Test-Path $path)) { Beat ('  ' + $label + ': no file at ' + $path); return }
  $raw = Get-Content $path -Raw
  if ($null -eq $raw) { $raw = '' }
  $clean = $raw -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
  $lines = @($clean -split '\r?\n')
  Beat ('  ' + $label + ' (' + $lines.Count + ' lines):')
  $printed = 0
  $i = 0
  while ($i -lt $lines.Count) {
    $j = $i
    while (($j + 1 -lt $lines.Count) -and ($lines[$j + 1] -eq $lines[$i])) { $j = $j + 1 }
    $run = $j - $i + 1
    if ($run -gt 5) {
      for ($k = 0; $k -lt 5; $k++) { Beat ('    ' + $lines[$i]) }
      Beat ('    ... that same line runs from line ' + ($i + 1) + ' to line ' + ($j + 1) + ': ' + $run + ' times')
      Beat ('    ... the last one: ' + $lines[$j])
      $printed = $printed + 7
    } else {
      for ($k = $i; $k -le $j; $k++) { Beat ('    ' + $lines[$k]) }
      $printed = $printed + $run
    }
    $i = $j + 1
    if ($printed -gt 300) {
      Beat ('    ... printing stopped here; the file has ' + $lines.Count + ' lines, and its last 40 are:')
      $tailStart = $lines.Count - 40
      if ($tailStart -lt 0) { $tailStart = 0 }
      for ($t = $tailStart; $t -lt $lines.Count; $t++) { Beat ('    ' + $lines[$t]) }
      break
    }
  }
}

function Stop-Tree([int]$rootPid, [string]$label) {
  $cmdBefore = @(Get-Process -Name cmd -ErrorAction SilentlyContinue).Count
  Beat ('  ' + $label + ': ending the process tree of pid ' + $rootPid + ', cmd processes now ' + $cmdBefore)
  try {
    $out = & taskkill /T /F /PID $rootPid 2>&1
    foreach ($l in @($out)) { Beat ('    taskkill: ' + [string]$l) }
  } catch {
    Beat ('    taskkill failed: ' + $_.Exception.Message)
  }
  Start-Sleep -Seconds 6
  $cmdAfter = @(Get-Process -Name cmd -ErrorAction SilentlyContinue).Count
  Beat ('  cmd processes after the kill: ' + $cmdAfter + ', so ' + ($cmdBefore - $cmdAfter) + ' were ended')
  $javaNow = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  Beat ('  java processes after the kill: ' + $javaNow.Count)
}

$script:probeTypesLoaded = $false
function Initialize-ProbeTypes {
  if ($script:probeTypesLoaded) { return $true }
  $code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class ProcCwd {
  [StructLayout(LayoutKind.Sequential)]
  public struct PBI {
    public IntPtr Reserved1;
    public IntPtr PebBaseAddress;
    public IntPtr Reserved2_0;
    public IntPtr Reserved2_1;
    public IntPtr UniqueProcessId;
    public IntPtr Reserved3;
  }
  [DllImport("ntdll.dll")]
  public static extern int NtQueryInformationProcess(IntPtr h, int cls, ref PBI pbi, int len, out int ret);
  [DllImport("kernel32.dll", SetLastError = true)]
  public static extern IntPtr OpenProcess(int access, bool inherit, int pid);
  [DllImport("kernel32.dll", SetLastError = true)]
  public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int size, out IntPtr read);
  [DllImport("kernel32.dll")]
  public static extern bool CloseHandle(IntPtr h);

  public static string Get(int pid) {
    IntPtr h = OpenProcess(0x1000 | 0x0010, false, pid);
    if (h == IntPtr.Zero) { return null; }
    try {
      PBI pbi = new PBI();
      int ret;
      if (NtQueryInformationProcess(h, 0, ref pbi, Marshal.SizeOf(pbi), out ret) != 0) { return null; }
      byte[] p8 = new byte[8];
      IntPtr got;
      if (!ReadProcessMemory(h, (IntPtr)(pbi.PebBaseAddress.ToInt64() + 0x20), p8, 8, out got)) { return null; }
      long parms = BitConverter.ToInt64(p8, 0);
      byte[] blk = new byte[0x48];
      if (!ReadProcessMemory(h, (IntPtr)parms, blk, blk.Length, out got)) { return null; }
      int len = (int)BitConverter.ToUInt16(blk, 0x38);
      long buf = BitConverter.ToInt64(blk, 0x40);
      if (len <= 0 || buf == 0) { return ""; }
      byte[] str = new byte[len];
      if (!ReadProcessMemory(h, (IntPtr)buf, str, len, out got)) { return null; }
      return Encoding.Unicode.GetString(str);
    } finally {
      CloseHandle(h);
    }
  }
}

public static class WinList {
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")]
  public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern int GetWindowTextW(IntPtr hWnd, StringBuilder s, int max);
  [DllImport("user32.dll")]
  public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")]
  public static extern int GetWindowThreadProcessId(IntPtr hWnd, out int pid);

  private static List<string> items;
  private static bool Callback(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) { return true; }
    StringBuilder sb = new StringBuilder(512);
    GetWindowTextW(h, sb, 512);
    string t = sb.ToString();
    if (t.Length == 0) { return true; }
    int pid;
    GetWindowThreadProcessId(h, out pid);
    items.Add(pid.ToString() + "|" + t);
    return true;
  }
  public static string[] List() {
    items = new List<string>();
    EnumWindows(new EnumProc(Callback), IntPtr.Zero);
    return items.ToArray();
  }
}
'@
  try {
    Add-Type -TypeDefinition $code -Language CSharp -ErrorAction Stop
    $script:probeTypesLoaded = $true
  } catch {
    Beat ('  the cwd and window probes could not be compiled: ' + $_.Exception.Message)
    $script:probeTypesLoaded = $false
  }
  return $script:probeTypesLoaded
}

function Wait-For-CopyToGo([string]$copyPath, [int]$seconds) {
  $waited = 0
  while ((Test-Path $copyPath) -and ($waited -lt $seconds)) {
    Start-Sleep -Seconds 1
    $waited = $waited + 1
  }
  Beat ('  the fixed-name copy [' + $copyPath + '] gone after ' + $waited + ' s of waiting: ' + (-not (Test-Path $copyPath)))
}

function Report-Cwds([string]$label, [string]$folder) {
  Beat ('  ' + $label + ': which processes have a current directory inside ' + $folder)
  if (-not (Initialize-ProbeTypes)) { Beat '    not available'; return }
  $root = $folder.TrimEnd('\')
  $inside = 0
  $unread = 0
  $all = @(Get-Process -ErrorAction SilentlyContinue)
  foreach ($pr in $all) {
    $cwd = $null
    try { $cwd = [ProcCwd]::Get($pr.Id) } catch { $cwd = $null }
    if ($null -eq $cwd) { $unread = $unread + 1; continue }
    if ($cwd -and ($cwd.TrimEnd('\') -ieq $root -or $cwd.StartsWith($root, [StringComparison]::OrdinalIgnoreCase))) {
      Beat ('    inside it: ' + $pr.Id + ' ' + $pr.ProcessName + ' cwd=[' + $cwd + ']')
      $inside = $inside + 1
    }
  }
  Beat ('    processes with a cwd inside it: ' + $inside + ' of ' + $all.Count + '; cwd not readable: ' + $unread)
}

function Report-Windows([string]$label) {
  Beat ('  ' + $label + ': every visible window on the desktop, with the process that owns it')
  if (-not (Initialize-ProbeTypes)) { Beat '    not available'; return }
  $rows = @()
  try { $rows = [WinList]::List() } catch { Beat ('    the window list failed: ' + $_.Exception.Message); return }
  Beat ('    visible windows: ' + $rows.Count)
  foreach ($r in $rows) {
    $bits = $r -split '\|', 2
    $wid = [int]$bits[0]
    $pname = '?'
    $cmd = ''
    try {
      $wp = Get-CimInstance Win32_Process -Filter ('ProcessId = ' + $wid) -ErrorAction SilentlyContinue
      if ($wp) { $pname = $wp.Name; $cmd = [string]$wp.CommandLine }
    } catch { }
    $mark = ''
    if ($bits[1] -match 'RYXO|Ryxo') { $mark = '   <== a RYXO window' }
    Beat ('    ' + $wid + ' ' + $pname + ' | ' + $bits[1] + $mark)
    if ($mark -and $cmd) { Beat ('        its command line: ' + $cmd) }
  }
}

function Report-ProcessList([string]$label) {
  Beat ('  ' + $label + ': every cmd, java and javaw process with its command line')
  $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(cmd|java|javaw|conhost)\.exe$' })
  Beat ('    how many: ' + $procs.Count)
  foreach ($pr in $procs) {
    Beat ('    ' + $pr.ProcessId + ' ' + $pr.Name + ' parent ' + $pr.ParentProcessId + ' :: ' + [string]$pr.CommandLine)
  }
}

function Setup-Log-Paths {
  $out = @()
  foreach ($d in @($env:TEMP, $env:RUNNER_TEMP, (Join-Path $env:LOCALAPPDATA 'Temp'), 'C:\Windows\Temp')) {
    if ($d) {
      $p = Join-Path $d 'ryxo-setup.log'
      if ($out -notcontains $p) { $out += $p }
    }
  }
  return $out
}

function Show-SetupLog([string]$label) {
  $cands = Setup-Log-Paths
  $found = @($cands | Where-Object { Test-Path $_ })
  if ($found.Count -eq 0) {
    Beat ('  ' + $label + ': no ryxo-setup.log at ' + ($cands -join ' ; '))
    $recent = @()
    foreach ($d in @($env:TEMP, $env:RUNNER_TEMP, (Join-Path $env:LOCALAPPDATA 'Temp'))) {
      if ($d -and (Test-Path $d)) {
        $recent += @(Get-ChildItem $d -Filter '*.log' -File -ErrorAction SilentlyContinue |
          Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-20) } |
          ForEach-Object { $_.FullName })
      }
    }
    if ($recent.Count -gt 0) { Beat ('  logs written in the last 20 minutes: ' + ($recent -join ' ; ')) }
    else { Beat '  no .log file was written in the last 20 minutes' }
    return
  }
  foreach ($p in $found) {
    Beat ('  ' + $label + ' [' + $p + '] ' + (Get-Item $p).Length + ' bytes, verbatim:')
    $raw = Get-Content $p -Raw
    if ($null -eq $raw) { $raw = '' }
    $clean = $raw -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
    $clean -split '\r?\n' | ForEach-Object { Beat ('    ' + $_) }
    $dest = Join-Path $OutDir ('ryxo-setup-' + ($p -replace '[^A-Za-z0-9]', '_') + '.log')
    Copy-Item $p $dest -Force -ErrorAction SilentlyContinue
  }
}

function Probe-Network([string]$label) {
  $ok = $false
  $detail = ''
  try {
    $r = Invoke-WebRequest -Uri 'https://api.github.com/zen' -TimeoutSec 12 -UseBasicParsing
    $ok = $true
    $detail = 'HTTP ' + $r.StatusCode + ' ' + $r.Content
  } catch {
    $detail = $_.Exception.Message
  }
  Beat ('  ' + $label + ': reachable=' + $ok + ' (' + $detail + ')')
  return $ok
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$settings = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
$pidFile = Join-Path $env:APPDATA 'Ryxo\desktop-layer.pid'
$instLog = Join-Path $env:LOCALAPPDATA 'Ryxo-install.log'
$setup = Join-Path $Root 'Setup.cmd'

Beat '0: the package we are installing from, and the machine before anything runs'
Beat ('  package root: ' + $Root)
Beat ('  Setup.cmd present in the package: ' + (Test-Path $setup))
if (Test-Path $setup) {
  Beat ('  Setup.cmd bytes: ' + (Get-Item $setup).Length + ', sha256 ' + (Get-FileHash $setup -Algorithm SHA256).Hash.ToLower())
}
Beat ('  install folder exists: ' + (Test-Path $appDir))
Beat ('  start menu shortcut exists: ' + (Test-Path $lnk))
Beat ('  add or remove entry exists: ' + [bool](Uninstall-Entry))
Beat ('  wallpaper: ' + (Reg-Wallpaper))
$runBefore = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo: ' + [bool]($runBefore.PSObject.Properties.Name -contains 'Ryxo'))
Report-Windows '0b: the desktop before anything in this run has started'
foreach ($sp in (Setup-Log-Paths)) {
  if (Test-Path $sp) {
    Remove-Item $sp -Force -ErrorAction SilentlyContinue
    Beat ('  removed a stale log at ' + $sp + ', so anything read later is this run')
  }
}
Beat '  network before the block:'
$null = Probe-Network '  github reachable'

$in = Join-Path $env:RUNNER_TEMP 'answers.txt'
$answers = @('1') + @('Y') * 30
Set-Content -Path $in -Value $answers -Encoding ASCII
$o = Join-Path $OutDir 'installer-output.txt'
$e = Join-Path $OutDir 'installer-error.txt'
$blocked = $false
$installed = $false
try {
  Beat '1: blocking all outbound traffic at the firewall'
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Block -ErrorAction Stop
  $blocked = $true
  Start-Sleep -Seconds 2
  Beat '  network with the block on (this request has to fail for the install to prove anything):'
  $still = Probe-Network '  github reachable'

  Beat '2: what the Windows PowerShell a child process gets can see, before and after clearing PSModulePath'
  $probe = & powershell -NoProfile -Command "if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { 'Get-FileHash available' } else { 'Get-FileHash MISSING' }"
  Beat ('  with the environment this step passes down: ' + ($probe -join ' '))
  $savedModulePath = $env:PSModulePath
  if ($ClearModulePath) {
    Remove-Item Env:\PSModulePath -ErrorAction SilentlyContinue
    Beat '  PSModulePath removed for this run, which is what a buyer double-clicking Setup gets'
  } else {
    Beat '  PSModulePath left exactly as this step has it, nothing cleared'
  }
  $probe2 = & powershell -NoProfile -Command "if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) { 'Get-FileHash available' } else { 'Get-FileHash MISSING' }"
  Beat ('  after that, a child Windows PowerShell sees: ' + ($probe2 -join ' '))

  $setupArgs = @()
  if ($Quiet) {
    $setupArgs = @('/install', $Edition, '/quiet')
    Beat ('2b: running Setup.cmd /install ' + $Edition + ' /quiet from inside the package, no stdin, network blocked')
  } else {
    Beat '2b: running Setup.cmd through its menu, with 1 typed for Lite and Y to start it now, network blocked'
  }
  $argLine = ('"' + $setup + '"')
  foreach ($a in $setupArgs) { $argLine = $argLine + ' ' + $a }
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $argLine) -RedirectStandardInput $in -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $waited = 0
  $printedOut = 0
  $printedErr = 0
  while ((-not $p.HasExited) -and ($waited -lt 300)) {
    Start-Sleep -Seconds 5
    $waited = $waited + 5
    try {
      if (Test-Path $o) {
        $linesOut = @(Get-Content $o -ErrorAction SilentlyContinue)
        while ($printedOut -lt $linesOut.Count) {
          if ($printedOut -lt 1500) { Beat ('    [setup] ' + $linesOut[$printedOut]) }
          $printedOut = $printedOut + 1
        }
      }
      if (Test-Path $e) {
        $linesErr = @(Get-Content $e -ErrorAction SilentlyContinue)
        while ($printedErr -lt $linesErr.Count) { Beat ('    [setup err] ' + $linesErr[$printedErr]); $printedErr = $printedErr + 1 }
      }
    } catch { }
    if (($waited % 30) -eq 0) { Beat ('  Setup is still running at ' + $waited + ' s') }
  }
  $exitedOnItsOwn = $p.HasExited
  if (-not $exitedOnItsOwn) {
    Beat '  Setup did not exit within 300 s, so it is being stopped; a hang is a reading too'
    Stop-Tree $p.Id 'the install launcher'
  }
  $done = $exitedOnItsOwn
  Beat ('  Setup exited on its own: ' + $done + ', exit code ' + $(if ($p.HasExited) { $p.ExitCode } else { 'not readable' }))
  $setupExit = -1
  if ($p.HasExited) { $setupExit = $p.ExitCode }
  $installed = Test-Path (Join-Path $appDir 'Ryxo.cmd')
  Beat ('  Ryxo.cmd in the install folder while the network is still blocked: ' + $installed)
  if ($savedModulePath) { $env:PSModulePath = $savedModulePath }
} finally {
  Beat '3: restoring the network'
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Allow -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
  $back = Probe-Network '  github reachable again'
  Beat ('  the block was on for the whole install: ' + $blocked + '; the network is back: ' + $back)
}

Show-TextCapped $o 'what Setup printed, verbatim'
Show-TextCapped $e 'its error stream, verbatim'
if (Test-Path $instLog) {
  Beat ('  install log [' + $instLog + '], verbatim:')
  Get-Content $instLog | ForEach-Object { Beat ('    ' + $_) }
}
Show-SetupLog 'the log Setup writes, after the install attempt'

Beat '3b: the settings folder the uninstall needs, before the app has ever run'
$cfg = Join-Path $env:APPDATA 'Ryxo'
if (Test-Path $cfg) {
  $cfgItems = @(Get-ChildItem $cfg -ErrorAction SilentlyContinue)
  Beat ('  [' + $cfg + '] exists with ' + $cfgItems.Count + ' entries:')
  foreach ($ci in $cfgItems) {
    $kind = 'file'
    if ($ci.PSIsContainer) { $kind = 'dir ' }
    Beat ('    ' + $kind + ' ' + $ci.Name + '  ' + $ci.Length + ' bytes  ' + $ci.LastWriteTime.ToString('HH:mm:ss.fff'))
  }
  $uc = Join-Path $cfg 'ryxo-uninstall.cmd'
  if (Test-Path $uc) {
    Beat ('  ryxo-uninstall.cmd is there: True, ' + (Get-Item $uc).Length + ' bytes, ' + (Get-Item $uc).LastWriteTime.ToString('HH:mm:ss.fff'))
  } else {
    Beat ('  ryxo-uninstall.cmd is there: False, looked for ' + $uc)
  }
} else {
  Beat ('  [' + $cfg + '] does not exist, so the install left no way to remove itself from there')
}
if ($setupExit -ne 0) {
  Beat ('  the install exited ' + $setupExit + ', so nothing after this point is attempted')
  Beat 'done'
  exit 0
}

Beat '4: what landed in the install folder'
Beat ('  install folder exists: ' + (Test-Path $appDir))
if (Test-Path $appDir) {
  $files = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
  Beat ('  files under it: ' + $files.Count)
  Get-ChildItem $appDir -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.PSIsContainer) { Beat ('    ' + $_.Name + '\') } else { Beat ('    ' + $_.Name + ' (' + $_.Length + ' bytes)') }
  }
  Beat ('  Ryxo.cmd present: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
  $ed = Join-Path $appDir 'installed-edition.txt'
  if (Test-Path $ed) { Beat ('  installed-edition.txt: ' + ((Get-Content $ed) -join ' ')) }
  Beat ('  Setup.cmd copied into the folder: ' + (Test-Path (Join-Path $appDir 'Setup.cmd')))
}

Beat '4b: the runtime the launcher looks for'
$javaw = Join-Path $appDir 'runtime\bin\javaw.exe'
Beat ('  ' + $javaw + ' exists: ' + (Test-Path $javaw))
foreach ($sub in @('assets', 'bin', 'lib', 'runtime')) {
  $pk = Join-Path $Root $sub
  $inst = Join-Path $appDir $sub
  $pcount = -1
  $icount = -1
  if (Test-Path $pk) { $pcount = @(Get-ChildItem $pk -Recurse -File -ErrorAction SilentlyContinue).Count }
  if (Test-Path $inst) { $icount = @(Get-ChildItem $inst -Recurse -File -ErrorAction SilentlyContinue).Count }
  Beat ('  ' + $sub + ': ' + $pcount + ' files in the package, ' + $icount + ' in the install folder')
}
$rbin = Join-Path $appDir 'runtime\bin'
if (Test-Path $rbin) {
  $rb = @(Get-ChildItem $rbin -ErrorAction SilentlyContinue)
  Beat ('  runtime\bin holds ' + $rb.Count + ' entries:')
  $rb | ForEach-Object { Beat ('    ' + $_.Name) }
} else {
  Beat ('  no runtime\bin in the install folder at all')
}
$plib = Join-Path $appDir 'lib'
if (Test-Path $plib) {
  Beat '  lib in the install folder:'
  Get-ChildItem $plib -ErrorAction SilentlyContinue | ForEach-Object { Beat ('    ' + $_.Name + ' (' + $_.Length + ' bytes)') }
}

Beat '5: the start menu entry'
Beat ('  shortcut exists: ' + (Test-Path $lnk))
if (Test-Path $lnk) {
  $sh = New-Object -ComObject WScript.Shell
  $sc = $sh.CreateShortcut($lnk)
  Beat ('    target: ' + $sc.TargetPath)
  Beat ('    arguments: ' + $sc.Arguments)
  Beat ('    working directory: ' + $sc.WorkingDirectory)
  Beat ('    icon: ' + $sc.IconLocation)
}

Beat '6: the add or remove entry'
$u = Uninstall-Entry
if ($u) {
  Beat ('    DisplayName: ' + $u.DisplayName)
  Beat ('    DisplayVersion: ' + $u.DisplayVersion)
  Beat ('    Publisher: ' + $u.Publisher)
  Beat ('    InstallLocation: ' + $u.InstallLocation)
  Beat ('    DisplayIcon: ' + $u.DisplayIcon)
  Beat ('    UninstallString: ' + $u.UninstallString)
} else {
  Beat '    nothing under HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ryxo'
}
$runAfter = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo: ' + [bool]($runAfter.PSObject.Properties.Name -contains 'Ryxo'))
$runVal = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Ryxo
Beat ('  the Run value itself: ' + [string]$runVal)

function Minimise-Consoles {
  $n = 0
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
    try {
      if ($p.MainWindowHandle -ne 0 -and $p.MainWindowTitle -match 'Host|GitHub|Console|pwsh') {
        $null = [W.U]::ShowWindow($p.MainWindowHandle, 6)
        $n = $n + 1
      }
    } catch { }
  }
  return $n
}

function Stop-Dialogs {
  $d = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'wscript' -or $_.ProcessName -eq 'cscript' })
  foreach ($x in $d) { try { $x.Kill() } catch { } }
  return $d.Count
}

function Wait-JavaWindow([int]$seconds) {
  $w = $null
  for ($i = 0; $i -lt [int]($seconds / 2); $i++) {
    $w = Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($w) { break }
    Start-Sleep -Seconds 2
  }
  return $w
}

function Report-Attempt($w) {
  $jws = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 })
  if ($jws.Count -gt 0) {
    foreach ($j in $jws) { Beat ('    a java window: ' + $j.Id + '|' + $j.MainWindowTitle + '|' + $j.ProcessName) }
  } else {
    Beat '    no java window'
    $dl = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 -and $_.ProcessName -ne 'java' -and $_.ProcessName -ne 'javaw' -and $_.MainWindowTitle -match 'RYXO|Ryxo' })
    if ($dl.Count -gt 0) {
      foreach ($d in $dl) { Beat ('    a window that is not the app: ' + $d.Id + '|' + $d.MainWindowTitle + '|' + $d.ProcessName) }
    } else {
      Beat '    no dialog window either'
    }
  }
  $dash = @($jws | Where-Object { $_.MainWindowTitle -like 'Ryxo - *Edition*' })
  if ($dash.Count -gt 0) {
    Beat ('    a dashboard window is among them: ' + (($dash | ForEach-Object { [string]$_.Id + '|' + $_.MainWindowTitle }) -join ' ; '))
  } else {
    Beat '    no dashboard window among them'
  }
  if (Test-Path $pidFile) { Beat ('    desktop-layer.pid: ' + ((Get-Content $pidFile) -join ' ')) } else { Beat '    desktop-layer.pid: not present' }
  Beat ('    wallpaper: ' + (Reg-Wallpaper))
}

$appLog = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
$copyFixed = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
$startupDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
$tmpLauncher = Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd'
$script:removals = @()
$script:installN = 0

function Snapshot-RyxoProcesses([string]$label) {
  Beat ('  ' + $label + ':')
  $rows = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(java|javaw|wscript|cscript)\.exe$' })
  Beat ('    java, javaw and script-host processes: ' + $rows.Count)
  foreach ($r in $rows) { Beat ('    ' + $r.ProcessId + ' ' + $r.Name + ' parent ' + $r.ParentProcessId + ' :: ' + [string]$r.CommandLine) }
  if (Test-Path $pidFile) { Beat ('    desktop-layer.pid: ' + ((Get-Content $pidFile) -join ' ')) } else { Beat '    desktop-layer.pid: not present' }
}

function Install-Package([string]$label) {
  Beat ($label)
  $script:installN = $script:installN + 1
  $o = Join-Path $OutDir ('install-' + $script:installN + '-output.txt')
  $e = Join-Path $OutDir ('install-' + $script:installN + '-error.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(300000)
  $code = 'still running'
  if ($done) { $code = $p.ExitCode }
  Beat ('  install number ' + $script:installN + ' exited: ' + $done + ', exit code ' + $code)
  if (-not $done) { Stop-Tree $p.Id 'the install' }
  Show-TextCapped $o 'what the install printed, verbatim'
  Show-TextCapped $e 'its error stream, verbatim'
  Beat ('  Ryxo.cmd in the install folder: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
  Beat ('  the fixed-name uninstall copy is there: ' + (Test-Path $copyFixed))
  return $code
}

function Start-App([string]$label) {
  Beat ($label)
  $already = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  if ($already.Count -eq 0) { $null = Stop-Dialogs }
  if (-not (Test-Path $lnk)) { Beat ('  no start menu shortcut at ' + $lnk + ', so the app cannot be started the way a buyer starts it'); return $false }
  $lp = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the Start menu shortcut, pid ' + $lp.Id + ', its working directory is the install folder')
  $win = Wait-JavaWindow 60
  if ($win) { Beat ('  a java window: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName) } else { Beat '  no java window within 60 s' }
  $vbs = @()
  for ($i = 0; $i -lt 30; $i++) {
    $vbs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(wscript|cscript)\.exe$' -and $_.CommandLine -match 'launch-hidden' })
    if ($vbs.Count -gt 0) { break }
    Start-Sleep -Seconds 2
  }
  Beat ('  the app own bin\launch-hidden.vbs running under wscript: ' + $vbs.Count)
  foreach ($v in $vbs) { Beat ('    ' + $v.ProcessId + ' ' + $v.Name + ' :: ' + [string]$v.CommandLine) }
  $j = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  Beat ('  javaw or java processes: ' + $j.Count + ' (' + (($j | ForEach-Object { $_.Id }) -join ', ') + ')')
  Beat ('  wallpaper while it runs: ' + (Reg-Wallpaper))
  Beat ('  app is up with javaw and the launcher script both live: ' + (($j.Count -gt 0) -and ($vbs.Count -gt 0)))
  return (($j.Count -gt 0) -and ($vbs.Count -gt 0))
}

function Run-Removal([string]$label, [string]$cmdline, [string]$stem) {
  Beat ($label)
  Beat ('  command: ' + $cmdline)
  $out = Join-Path $OutDir ($stem + '-output.txt')
  $err = Join-Path $OutDir ($stem + '-error.txt')
  Snapshot-RyxoProcesses 'before it starts'
  $t0 = Get-Date
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $cmdline) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -NoNewWindow
  $done = $p.WaitForExit(300000)
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  $code = 'still running'
  if ($done) { $code = $p.ExitCode }
  Beat ('  it exited: ' + $done + ' after ' + $secs + ' s, exit code ' + $code)
  if (-not $done) { Stop-Tree $p.Id 'the removal' }
  Show-TextCapped $out 'what it printed, verbatim'
  Show-TextCapped $err 'its error stream, verbatim'
  $rawOut = ''
  if (Test-Path $out) { $rawOut = [string](Get-Content $out -Raw) }
  $tries = ([regex]::Matches($rawOut, 'trying again')).Count
  Beat ('  the uninstaller printed "trying again" ' + $tries + ' times, so rd needed its retries: ' + ($tries -gt 0))
  $stopped = ([regex]::Matches($rawOut, 'stopped the running copy')).Count
  $none = ([regex]::Matches($rawOut, 'no running copy to stop')).Count
  Beat ('  its own line about the running copy: stopped=' + $stopped + ', nothing-to-stop=' + $none)
  $ulog = Join-Path $env:TEMP 'ryxo-setup.log'
  if (Test-Path $ulog) {
    Copy-Item $ulog (Join-Path $OutDir ($stem + '-setup.log')) -Force -ErrorAction SilentlyContinue
    Beat ('  the uninstaller own log [' + $ulog + '], verbatim:')
    Get-Content $ulog | ForEach-Object { Beat ('    ' + $_) }
  } else {
    Beat ('  no uninstaller log at ' + $ulog)
  }
  Snapshot-RyxoProcesses 'right after it returned'
  $waited = 0
  while ((Test-Path $appDir) -and ($waited -lt 60)) { Start-Sleep -Seconds 1; $waited = $waited + 1 }
  Beat ('  the install folder was gone ' + $waited + ' s after it returned: ' + (-not (Test-Path $appDir)))
  $script:removals += ($stem + ': exit code ' + $code + ', ran ' + $secs + ' s, folder gone ' + $waited + ' s after return')
  return $code
}

function Read-Leftovers([string]$label) {
  Beat ($label)
  Beat ('  install folder gone: ' + (-not (Test-Path $appDir)))
  if (Test-Path $appDir) {
    $left = @(Get-ChildItem $appDir -ErrorAction SilentlyContinue)
    $lf = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
    Beat ('    it still holds ' + $left.Count + ' entries at the top and ' + $lf.Count + ' files: ' + (($left | ForEach-Object { $_.Name }) -join ', '))
  }
  Beat ('  start menu shortcut gone: ' + (-not (Test-Path $lnk)))
  $desk = @()
  foreach ($d in @((Join-Path $env:USERPROFILE 'Desktop'), 'C:\Users\Public\Desktop')) {
    if (Test-Path $d) { $desk += @(Get-ChildItem $d -Filter '*Ryxo*' -ErrorAction SilentlyContinue | ForEach-Object { $d + '\' + $_.Name }) }
  }
  Beat ('  desktop shortcut gone: ' + ($desk.Count -eq 0) + ', Ryxo items on either desktop: ' + $desk.Count + $(if ($desk.Count -gt 0) { ' (' + ($desk -join ', ') + ')' } else { '' }))
  Beat ('  add or remove entry gone: ' + (-not (Uninstall-Entry)))
  $runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
  Beat ('  Run value gone: ' + (-not ($runEnd.PSObject.Properties.Name -contains 'Ryxo')) + ', the value now: [' + [string]$runEnd.Ryxo + ']')
  $su = @(Get-ChildItem $startupDir -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
  Beat ('  Startup entry gone: ' + ($su.Count -eq 0) + ', [' + $startupDir + '] holds ' + $su.Count + ' named Ryxo')
  Beat ('  wallpaper now: ' + (Reg-Wallpaper))
  Beat ('  settings kept [' + $settings + ']: ' + (Test-Path $settings))
  Beat ('  the fixed-name copy [' + $copyFixed + '] right after the removal is there: ' + (Test-Path $copyFixed) + $(if (Test-Path $copyFixed) { ', ' + (Get-Item $copyFixed).Length + ' bytes, ' + (Get-Item $copyFixed).LastWriteTime.ToString('HH:mm:ss.fff') } else { '' }))
  Wait-For-CopyToGo $copyFixed 20
  Beat ('  ryxo-uninstall.cmd gone within 20 s: ' + (-not (Test-Path $copyFixed)))
  Beat ('  the temp launcher [' + $tmpLauncher + '] is there: ' + (Test-Path $tmpLauncher) + $(if (Test-Path $tmpLauncher) { ', ' + (Get-Item $tmpLauncher).Length + ' bytes, ' + (Get-Item $tmpLauncher).LastWriteTime.ToString('HH:mm:ss.fff') } else { '' }))
  $tmpAny = @(Get-ChildItem $env:TEMP -Filter 'ryxo-uninstall*' -ErrorAction SilentlyContinue)
  Beat ('  anything named ryxo-uninstall* in TEMP: ' + $tmpAny.Count + $(if ($tmpAny.Count -gt 0) { ' (' + (($tmpAny | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes' }) -join ', ') + ')' } else { '' }))
  $j = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  $w = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(wscript|cscript)\.exe$' -and $_.CommandLine -match 'launch-hidden' })
  Beat ('  java or javaw processes left: ' + $j.Count + ' (' + (($j | ForEach-Object { $_.Id }) -join ', ') + '), wscript running launch-hidden.vbs left: ' + $w.Count + ' (' + (($w | ForEach-Object { $_.ProcessId }) -join ', ') + ')')
  $refs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and ($_.CommandLine -match [regex]::Escape($appDir)) })
  if ($refs.Count -eq 0) { Beat '  no process command line mentions the install folder' } else { foreach ($r in $refs) { Beat ('    ' + $r.ProcessId + ' ' + $r.Name + ' :: ' + $r.CommandLine) } }
  if (Test-Path $appLog) { Beat '  the app own log, last 15 lines:'; Get-Content $appLog -Tail 15 | ForEach-Object { Beat ('    ' + $_) } } else { Beat ('  no app log at ' + $appLog) }
}

Beat '6b: any desktop shortcut, before the app is started'
$deskBefore = @()
foreach ($d in @((Join-Path $env:USERPROFILE 'Desktop'), 'C:\Users\Public\Desktop')) {
  if (Test-Path $d) { $deskBefore += @(Get-ChildItem $d -Filter '*Ryxo*' -ErrorAction SilentlyContinue | ForEach-Object { $d + '\' + $_.Name }) }
}
Beat ('  Ryxo items on the user desktop or the public desktop: ' + $deskBefore.Count + $(if ($deskBefore.Count -gt 0) { ' (' + ($deskBefore -join ', ') + ')' } else { ' (the package makes no desktop shortcut)' }))

Beat '7: starting the app the way a buyer does, and leaving it running for the first removal'
$appUp = Start-App '  from the Start menu shortcut'
if (-not $appUp) {
  Beat '  the app is not running with both javaw and the launcher script live, so no removal is tested with it running'
  Beat 'done'
  exit 0
}
$minimised = Minimise-Consoles
Beat ('  console windows minimised for the shot: ' + $minimised)
Start-Sleep -Seconds 2
Shot 'app-running-before-removal.png'

Beat '8: removal 1 of 4, the working copy in the settings folder run on its own, with the app still running'
if (Test-Path $copyFixed) {
  $rc1 = Run-Removal '  the copy alone, /uninstall /quiet /from-copy' ('"' + $copyFixed + '" /uninstall /quiet /from-copy') 'removal1-copy-alone'
  Shot 'after-removal-1.png'
  Read-Leftovers '9: what removal 1 left behind'
} else {
  Beat ('  no working copy at ' + $copyFixed + ', so this removal is not available')
}

Beat '10: removal 2 of 4, a launcher copied into TEMP, on a fresh install with the app running'
$i2 = Install-Package '  installing again from the package'
$up2 = Start-App '  starting the app again'
if ($up2) {
  $outside = Join-Path $env:TEMP 'setup-outside.cmd'
  Copy-Item (Join-Path $appDir 'Setup.cmd') $outside -Force
  Beat ('  copied the installed Setup.cmd to ' + $outside + ', ' + (Get-Item $outside).Length + ' bytes')
  $rc2 = Run-Removal '  the launcher in TEMP, /uninstall /quiet' ('"' + $outside + '" /uninstall /quiet') 'removal2-temp-launcher'
  Shot 'after-removal-2.png'
  Read-Leftovers '  what removal 2 left behind'
  Remove-Item $outside -Force -ErrorAction SilentlyContinue
} else {
  Beat '  the app is not running with both javaw and the launcher script live, so removal 2 is not tested'
}

Beat '11: removal 3 of 4, the Add or remove path, on a fresh install with the app running'
$i3 = Install-Package '  installing again from the package'
$up3 = Start-App '  starting the app again'
if ($up3) {
  $u = Uninstall-Entry
  if ($u) {
    $us = [string]$u.UninstallString
    Beat ('  the UninstallString, which is what Add or remove programs runs: ' + $us)
    Report-Cwds '11a: before the removal' $appDir
    $rc3 = Run-Removal '  the Add or remove path' $us 'removal3-add-or-remove'
    Report-Cwds '11b: right after it returned' $appDir
    Shot 'after-removal-3.png'
    Read-Leftovers '12: what removal 3 left behind'
  } else {
    Beat '  no Add or remove entry to run'
  }
} else {
  Beat '  the app is not running with both javaw and the launcher script live, so removal 3 is not tested'
}

Beat '13: removal 4 of 4, the package launcher, a second uninstall with nothing installed'
$pkgSetup = Join-Path $Root 'Setup.cmd'
if (Test-Path $pkgSetup) {
  $rc4 = Run-Removal '  the package launcher, second uninstall' ('"' + $pkgSetup + '" /uninstall /quiet') 'removal4-second'
  Read-Leftovers '  what the second uninstall left behind'
} else {
  Beat ('  no Setup.cmd in the package at ' + $pkgSetup)
}

Beat '14: a fresh install and a removal once more, to show it repeats'
$i5 = Install-Package '  installing from the package again'
$up5 = Start-App '  starting the app again'
if ($up5) {
  if (Test-Path $copyFixed) {
    $rc5 = Run-Removal '  the copy alone again, /uninstall /quiet /from-copy' ('"' + $copyFixed + '" /uninstall /quiet /from-copy') 'removal5-repeat'
    Read-Leftovers '  what the repeat removal left behind'
  } else {
    Beat ('  no working copy at ' + $copyFixed + ', so the repeat removal is not available')
  }
} else {
  Beat '  the app is not running with both javaw and the launcher script live, so the repeat removal is not tested'
}

Beat '15: the last things, read once more'
Beat ('  the temp launcher [' + $tmpLauncher + '] is there: ' + (Test-Path $tmpLauncher) + $(if (Test-Path $tmpLauncher) { ', ' + (Get-Item $tmpLauncher).Length + ' bytes, ' + (Get-Item $tmpLauncher).LastWriteTime.ToString('HH:mm:ss.fff') } else { '' }))
$tmpAny2 = @(Get-ChildItem $env:TEMP -Filter 'ryxo-uninstall*' -ErrorAction SilentlyContinue)
Beat ('  anything named ryxo-uninstall* in TEMP: ' + $tmpAny2.Count + $(if ($tmpAny2.Count -gt 0) { ' (' + (($tmpAny2 | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes' }) -join ', ') + ')' } else { '' }))
Beat ('  the settings folder [' + (Join-Path $env:APPDATA 'Ryxo') + '] holds: ' + ((Get-ChildItem (Join-Path $env:APPDATA 'Ryxo') -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join ', '))
Shot 'final-desktop.png'
Show-SetupLog 'the log Setup writes, at the end'
Beat '16: removing the install folder by hand, with rmdir'
if (Test-Path $appDir) {
  $rdOut = & cmd /c ('rmdir "' + $appDir + '" 2>&1')
  $rdCode = $LASTEXITCODE
  Beat ('  rmdir exit code: ' + $rdCode)
  if (@($rdOut).Count -eq 0) {
    Beat '    rmdir said nothing'
  } else {
    foreach ($l in @($rdOut)) { Beat ('    rmdir: ' + [string]$l) }
  }
  Beat ('  the folder is there after rmdir: ' + (Test-Path $appDir))
} else {
  Beat '  not attempted: the install folder is already gone'
}
Beat '17: every removal, side by side'
foreach ($r in $script:removals) { Beat ('  ' + $r) }
Beat 'done'
exit 0
