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
  [switch]$Quiet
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
    $setupArgs = @('/install', 'lite', '/quiet')
    Beat '2b: running Setup.cmd /install lite /quiet from inside the package, no stdin, network blocked'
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

Beat '3c: the working copy run on its own, on a fresh install, with nothing else in the chain'
$cfgDir = Join-Path $env:APPDATA 'Ryxo'
$copyPath = Join-Path $cfgDir 'ryxo-uninstall.cmd'
if (Test-Path $copyPath) {
  $c3out = Join-Path $OutDir 'copy-alone-output.txt'
  $c3err = Join-Path $OutDir 'copy-alone-error.txt'
  $c3line = '"' + $copyPath + '" /uninstall /quiet /from-copy'
  Beat ('  command: ' + $c3line)
  Beat ('  started from ' + $env:USERPROFILE + ', so its own folder is not its working directory')
  $c3 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $c3line) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $c3out -RedirectStandardError $c3err -PassThru -NoNewWindow
  $c3done = $c3.WaitForExit(180000)
  Beat ('  the copy on its own exited: ' + $c3done + ', exit code ' + $(if ($c3done) { $c3.ExitCode } else { 'still running' }))
  if (-not $c3done) { Stop-Tree $c3.Id 'the copy run on its own' }
  Show-TextCapped $c3out 'what the copy on its own printed, verbatim'
  Show-TextCapped $c3err 'its error stream, verbatim'
  Beat ('  install folder gone after the copy ran alone: ' + (-not (Test-Path $appDir)))
  Wait-For-CopyToGo $copyPath 20
} else {
  Beat ('  no working copy at ' + $copyPath + ', so this reading is not available')
}

Beat '3d: installing again from the package, so everything after this runs on a fresh install'
$reOut = Join-Path $OutDir 'reinstall-output.txt'
$reErr = Join-Path $OutDir 'reinstall-error.txt'
$re = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install lite /quiet')) -RedirectStandardOutput $reOut -RedirectStandardError $reErr -PassThru -NoNewWindow
$reDone = $re.WaitForExit(300000)
Beat ('  the second install exited: ' + $reDone + ', exit code ' + $(if ($reDone) { $re.ExitCode } else { 'still running' }))
if (-not $reDone) { Stop-Tree $re.Id 'the second install' }
Show-TextCapped $reOut 'what the second install printed, verbatim'
Show-TextCapped $reErr 'its error stream, verbatim'
$cfgAfterRe = @(Get-ChildItem $cfgDir -ErrorAction SilentlyContinue)
Beat ('  [' + $cfgDir + '] after the second install: ' + $cfgAfterRe.Count + ' entries: ' + (($cfgAfterRe | ForEach-Object { $_.Name + ' (' + $_.Length + ' bytes, ' + $_.LastWriteTime.ToString('HH:mm:ss') + ')' }) -join ', '))
Beat ('  the install folder is back: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))

Beat '3e: the same uninstall, launched from a copy of Setup.cmd that lives outside the install folder'
$outside = Join-Path $env:TEMP 'setup-outside.cmd'
$installedSetup = Join-Path $appDir 'Setup.cmd'
if (Test-Path $installedSetup) {
  Copy-Item $installedSetup $outside -Force
  Beat ('  copied the installed Setup.cmd to ' + $outside + ', ' + (Get-Item $outside).Length + ' bytes')
  $e3out = Join-Path $OutDir 'outside-output.txt'
  $e3err = Join-Path $OutDir 'outside-error.txt'
  $e3line = '"' + $outside + '" /uninstall /quiet'
  Beat ('  command: ' + $e3line)
  $e3 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $e3line) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $e3out -RedirectStandardError $e3err -PassThru -NoNewWindow
  $e3done = $e3.WaitForExit(180000)
  Beat ('  the outside launcher exited: ' + $e3done + ', exit code ' + $(if ($e3done) { $e3.ExitCode } else { 'still running' }))
  if (-not $e3done) { Stop-Tree $e3.Id 'the outside launcher' }
  Show-TextCapped $e3out 'what the outside launcher printed, verbatim'
  Show-TextCapped $e3err 'its error stream, verbatim'
  Beat ('  install folder gone after the outside launcher: ' + (-not (Test-Path $appDir)))
  Wait-For-CopyToGo $copyPath 20
  Remove-Item $outside -Force -ErrorAction SilentlyContinue
} else {
  Beat ('  no installed Setup.cmd at ' + $installedSetup + ', so this reading is not available')
}

Beat '3f: installing again after the outside launcher, so the five steps still run on a fresh install'
$reOut = Join-Path $OutDir 'reinstall2-output.txt'
$reErr = Join-Path $OutDir 'reinstall2-error.txt'
$re = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install lite /quiet')) -RedirectStandardOutput $reOut -RedirectStandardError $reErr -PassThru -NoNewWindow
$reDone = $re.WaitForExit(300000)
Beat ('  the second install exited: ' + $reDone + ', exit code ' + $(if ($reDone) { $re.ExitCode } else { 'still running' }))
if (-not $reDone) { Stop-Tree $re.Id 'the second install' }
Show-TextCapped $reOut 'what the second install printed, verbatim'
Show-TextCapped $reErr 'its error stream, verbatim'
$cfgAfterRe = @(Get-ChildItem $cfgDir -ErrorAction SilentlyContinue)
Beat ('  [' + $cfgDir + '] after the second install: ' + $cfgAfterRe.Count + ' entries: ' + (($cfgAfterRe | ForEach-Object { $_.Name + ' (' + $_.Length + ' bytes, ' + $_.LastWriteTime.ToString('HH:mm:ss') + ')' }) -join ', '))
Beat ('  the install folder is back: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))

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

Beat '7: the app, from the copy Setup installed'
$win = Wait-JavaWindow 10
if ($win) {
  Beat ('  a java window was already up when Setup finished, so Setup started it: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName)
} else {
  Beat '  no java window within 10 s of Setup finishing, so Setup did not leave the app running'
}
$cmd = Join-Path $appDir 'Ryxo.cmd'
$elsewhere = 'C:\Users\runneradmin'

Beat '  attempt A: the Start menu entry, the way a buyer opens it'
if (Test-Path $lnk) {
  $null = Stop-Dialogs
  try {
    $lp = Start-Process -FilePath $lnk -PassThru
    Beat ('    started the shortcut, pid ' + $lp.Id + ', working directory comes from the shortcut: ' + $appDir)
  } catch {
    Beat ('    starting the shortcut failed: ' + $_.Exception.Message)
  }
  $winA = Wait-JavaWindow 45
  Report-Attempt $winA
  if ($winA -and (-not $win)) { $win = $winA }
} else {
  Beat '    no shortcut to start'
}

if ($win) {
  Beat '  stopping the copy attempt A started, so attempt B is a start from nothing'
  foreach ($jp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })) {
    try { $jp.Kill() } catch { }
  }
  for ($i = 0; $i -lt 20; $i++) {
    if (-not (Test-Path $pidFile)) { break }
    Start-Sleep -Seconds 2
  }
  if (Test-Path $pidFile) { Beat ('  desktop-layer.pid still there after stopping it: ' + ((Get-Content $pidFile) -join ' ')) } else { Beat '  desktop-layer.pid gone after stopping it' }
  $win = $null
}

Beat ('  attempt B: the installed launcher with the working directory set to ' + $elsewhere)
Beat '    this is the condition the old code failed under: the runtime check resolved against the current directory'
if (Test-Path $cmd) {
  $null = Stop-Dialogs
  $lp = Start-Process -FilePath $cmd -WorkingDirectory $elsewhere -PassThru
  Beat ('    started ' + $cmd + ' from ' + $elsewhere + ', pid ' + $lp.Id)
  $winB = Wait-JavaWindow 60
  Report-Attempt $winB
  if ($winB -and (-not $win)) { $win = $winB }
} else {
  Beat ('    no Ryxo.cmd at ' + $cmd)
}

Beat '  the Add or remove programs entry: what it launches'
$u = Uninstall-Entry
if ($u) {
  Beat ('    DisplayIcon: ' + $u.DisplayIcon)
  Beat ('    UninstallString: ' + $u.UninstallString)
  Beat '    it has no launch action of its own; its only action is that uninstall, which step 8 runs'
} else {
  Beat '    no Add or remove entry'
}

$appLog = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
Start-Sleep -Seconds 5
if (Test-Path $appLog) {
  Beat ('  the app own log [' + $appLog + '] ' + (Get-Item $appLog).Length + ' bytes, last 60 lines:')
  Get-Content $appLog -Tail 60 | ForEach-Object { Beat ('    ' + $_) }
} else { Beat ('  no app log at ' + $appLog) }
$cfgDir = Join-Path $env:APPDATA 'Ryxo'
if (Test-Path $cfgDir) {
  Beat ('  what is in ' + $cfgDir + ':')
  Get-ChildItem $cfgDir -ErrorAction SilentlyContinue | ForEach-Object { Beat ('    ' + $_.Name) }
} else {
  Beat ('  no settings folder at ' + $cfgDir)
}
$minimised = Minimise-Consoles
Beat ('  console windows minimised for the shot: ' + $minimised)
Start-Sleep -Seconds 3
Shot 'installed-running.png'
if (-not $win) {
  Beat '  the app did not open, so nothing after this point is attempted'
  Beat 'done'
  exit 0
}

Beat '8: running the uninstall the way Add or remove programs does, with the app running'
$runPre = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Ryxo
Beat ('  the Run value just before the uninstall: [' + [string]$runPre + ']')
$startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
$startupPre = @(Get-ChildItem $startup -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
if ($startupPre.Count -gt 0) {
  Beat ('  Startup folder just before the uninstall [' + $startup + ']: ' + (($startupPre | ForEach-Object { $_.Name }) -join ', '))
} else {
  Beat ('  Startup folder just before the uninstall [' + $startup + ']: nothing named Ryxo')
}
if ($u) {
  $us = [string]$u.UninstallString
  Beat ('  command: ' + $us)
  Report-Cwds '8a: before the uninstall' $appDir
  $uout = Join-Path $OutDir 'uninstall-output.txt'
  $uerr = Join-Path $OutDir 'uninstall-error.txt'
  $up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $us) -RedirectStandardOutput $uout -RedirectStandardError $uerr -PassThru -NoNewWindow
  $udone = $up.WaitForExit(300000)
  Beat ('  the uninstall launcher exited: ' + $udone + ', exit code ' + $(if ($udone) { $up.ExitCode } else { 'still running' }))
  if (-not $udone) { Stop-Tree $up.Id 'the uninstall launcher' }
  Show-TextCapped $uout 'what the uninstall printed, verbatim'
  Beat '  its error stream below can only contain the launcher and the copy: the app was started by this script with no redirection, so its own output goes to the job log, not here'
  Show-TextCapped $uerr 'its error stream, verbatim'
  Report-Cwds '8b: right after the uninstall returned' $appDir
} else {
  Beat '  no UninstallString to run'
}

Beat '9: what the uninstall left behind'
$waited = 0
for ($i = 0; $i -lt 60; $i++) {
  if (-not (Test-Path $appDir)) { break }
  Start-Sleep -Seconds 3
  $waited = $waited + 3
}
Beat ('  waited ' + $waited + ' s for the install folder to go, then read the disk again')
Report-Cwds '9a: at the moment of the folder reading' $appDir
Report-Windows '9b: the desktop at that moment'
Report-ProcessList '9c: the process list at that moment'
$settled = (-not (Test-Path $appDir)) -and (-not (Test-Path $lnk)) -and (-not (Uninstall-Entry))
Beat ('  install folder gone: ' + (-not (Test-Path $appDir)))
Beat ('  start menu shortcut gone: ' + (-not (Test-Path $lnk)))
Beat ('  add or remove entry gone: ' + (-not (Uninstall-Entry)))
$runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo gone: ' + (-not ($runEnd.PSObject.Properties.Name -contains 'Ryxo')))
$runLeft = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Ryxo
Beat ('  Run value after removal: [' + [string]$runLeft + ']')
$startupPost = @(Get-ChildItem $startup -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
if ($startupPost.Count -gt 0) {
  Beat ('  Startup folder after the uninstall: ' + (($startupPost | ForEach-Object { $_.Name }) -join ', '))
} else {
  Beat '  Startup folder after the uninstall: nothing named Ryxo'
}
Beat ('  settings kept [' + $settings + ']: ' + (Test-Path $settings))
Beat ('  wallpaper now: ' + (Reg-Wallpaper))
$alive = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
Beat ('  java processes still running: ' + $alive.Count)
Beat ('  cmd processes at this point: ' + @(Get-Process -Name cmd -ErrorAction SilentlyContinue).Count)
Beat '  processes whose command line still mentions the install folder:'
$refs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and ($_.CommandLine -match [regex]::Escape($appDir)) })
if ($refs.Count -eq 0) {
  Beat '    none'
} else {
  foreach ($r in $refs) { Beat ('    ' + $r.ProcessId + ' ' + $r.Name + ' :: ' + $r.CommandLine) }
}
if (Test-Path $instLog) {
  Beat ('  install log after the uninstall, last 25 lines:')
  Get-Content $instLog -Tail 25 | ForEach-Object { Beat ('    ' + $_) }
}
$fixedCopy = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
Beat ('  the fixed-name copy [' + $fixedCopy + '] right after the uninstall is there: ' + (Test-Path $fixedCopy) + $(if (Test-Path $fixedCopy) { ', ' + (Get-Item $fixedCopy).Length + ' bytes, ' + (Get-Item $fixedCopy).LastWriteTime.ToString('HH:mm:ss') } else { '' }))
Wait-For-CopyToGo $fixedCopy 20
Beat ('  everything was removed without help: ' + $settled)
Beat '10: uninstalling again when nothing is installed'
$pkgSetup = Join-Path $Root 'Setup.cmd'
Beat ('  the installed Setup.cmd is gone: ' + (-not (Test-Path (Join-Path $appDir 'Setup.cmd'))))
if (Test-Path $pkgSetup) {
  $u2out = Join-Path $OutDir 'uninstall2-output.txt'
  $u2err = Join-Path $OutDir 'uninstall2-error.txt'
  Beat ('  command: ' + $pkgSetup + ' /uninstall /quiet')
  $p2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $pkgSetup + '" /uninstall /quiet')) -RedirectStandardOutput $u2out -RedirectStandardError $u2err -PassThru -NoNewWindow
  $d2 = $p2.WaitForExit(120000)
  Beat ('  it exited: ' + $d2 + ', exit code ' + $(if ($d2) { $p2.ExitCode } else { 'still running' }))
  if (-not $d2) { Stop-Tree $p2.Id 'the second uninstall launcher' }
  Show-TextCapped $u2out 'what it printed, verbatim'
  Show-TextCapped $u2err 'its error stream, verbatim'
} else {
  Beat ('  no Setup.cmd in the package at ' + $pkgSetup)
}
Beat ('  install folder still gone: ' + (-not (Test-Path $appDir)))
if (Test-Path $appDir) {
  $left = @(Get-ChildItem $appDir -ErrorAction SilentlyContinue)
  Beat ('  it still holds ' + $left.Count + ' entries at the top: ' + (($left | ForEach-Object { $_.Name }) -join ', '))
  $leftFiles = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
  Beat ('  and ' + $leftFiles.Count + ' files under it')
}
Beat ('  start menu shortcut gone after both: ' + (-not (Test-Path $lnk)))
Beat ('  add or remove entry gone after both: ' + (-not (Uninstall-Entry)))
$startupBoth = @(Get-ChildItem $startup -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
if ($startupBoth.Count -gt 0) {
  Beat ('  Startup folder after both uninstalls: ' + (($startupBoth | ForEach-Object { $_.Name }) -join ', '))
} else {
  Beat '  Startup folder after both uninstalls: nothing named Ryxo'
}
$runEnd2 = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo gone after both: ' + (-not ($runEnd2.PSObject.Properties.Name -contains 'Ryxo')))
$javaLeft = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
Beat ('  java processes still running after both: ' + $javaLeft.Count)
Beat ('  wallpaper after both uninstalls: ' + (Reg-Wallpaper))
$cfgNow = Join-Path $env:APPDATA 'Ryxo'
if (Test-Path $cfgNow) {
  $strays = @(Get-ChildItem $cfgNow -Filter 'ryxo-uninstall-*.cmd' -ErrorAction SilentlyContinue)
  if ($strays.Count -gt 0) {
    foreach ($st in $strays) { Beat ('  a leftover uninstall copy: ' + $st.Name + ' (' + $st.Length + ' bytes)') }
  } else {
    Beat '  no ryxo-uninstall-*.cmd left in the settings folder'
  }
  Beat ('  what is in ' + $cfgNow + ' now: ' + ((Get-ChildItem $cfgNow -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join ', '))
  $fixedAfterBoth = Join-Path $cfgNow 'ryxo-uninstall.cmd'
  Beat ('  the fixed-name copy [' + $fixedAfterBoth + '] after both uninstalls is there: ' + (Test-Path $fixedAfterBoth) + $(if (Test-Path $fixedAfterBoth) { ', ' + (Get-Item $fixedAfterBoth).Length + ' bytes, ' + (Get-Item $fixedAfterBoth).LastWriteTime.ToString('HH:mm:ss') } else { '' }))
} else {
  Beat ('  no settings folder at ' + $cfgNow)
}
Beat '  can a copy be made into that folder at all:'
$probeSrc = Join-Path $Root 'Setup.cmd'
$probeDst = Join-Path $cfgNow 'probe-copy.cmd'
if ((Test-Path $probeSrc) -and (Test-Path $cfgNow)) {
  try {
    Copy-Item $probeSrc $probeDst -Force -ErrorAction Stop
    Beat ('    copied ' + $probeSrc + ' to ' + $probeDst + ': ' + (Test-Path $probeDst) + ', ' + (Get-Item $probeDst).Length + ' bytes')
  } catch {
    Beat ('    the copy failed: ' + $_.Exception.Message)
  }
} else {
  Beat '    not attempted: package Setup.cmd present ' + (Test-Path $probeSrc) + ', settings folder present ' + (Test-Path $cfgNow)
}
$probeCmd = Join-Path $OutDir 'probe-copy-result.txt'
$probeLine = ''
if (Test-Path $probeDst) { $probeLine = 'exists, ' + (Get-Item $probeDst).Length + ' bytes' } else { $probeLine = 'does not exist' }
Set-Content -Path $probeCmd -Value ('probe copy into the settings folder: ' + $probeLine)
Beat ('    probe result: ' + $probeLine)
if (Test-Path $appLog) {
  Beat '  the app own log, last 15 lines:'
  Get-Content $appLog -Tail 15 | ForEach-Object { Beat ('    ' + $_) }
} else { Beat ('  no app log at ' + $appLog) }
Shot 'after-uninstall.png'
Show-SetupLog 'the log Setup writes, after the uninstall'
Beat '11: the two last things, read once more'
$fixedFinal = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
Wait-For-CopyToGo $fixedFinal 20
Beat ('  at the very end, the fixed-name copy is there: ' + (Test-Path $fixedFinal))
$tmpLauncher = Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd'
Beat ('  the temp launcher [' + $tmpLauncher + '] is there: ' + (Test-Path $tmpLauncher) + $(if (Test-Path $tmpLauncher) { ', ' + (Get-Item $tmpLauncher).Length + ' bytes, ' + (Get-Item $tmpLauncher).LastWriteTime.ToString('HH:mm:ss') } else { '' }))
$tmpAny = @(Get-ChildItem $env:TEMP -Filter 'ryxo-uninstall*' -ErrorAction SilentlyContinue)
Beat ('  anything named ryxo-uninstall* in TEMP: ' + $tmpAny.Count + $(if ($tmpAny.Count -gt 0) { ' (' + (($tmpAny | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes' }) -join ', ') + ')' } else { '' }))
Beat '11b: removing the install folder by hand, with rmdir'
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
Beat 'done'
exit 0
