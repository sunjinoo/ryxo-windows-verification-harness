<#
The Windows taskbar, hidden by the app and put back by a watchdog that is a separate process. Every line printed below
is a reading taken from this machine: a window handle and its visibility, a process id and its command line, a file and
its timestamp, a log line, a screenshot. Nothing here is inferred from a setting or from the code that reads it.
#>
param(
  [string]$Root = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-taskbar.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class TB {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("kernel32.dll")] public static extern IntPtr OpenThread(uint access, bool inherit, uint tid);
  [DllImport("kernel32.dll")] public static extern uint SuspendThread(IntPtr h);
  [DllImport("kernel32.dll")] public static extern uint ResumeThread(IntPtr h);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

  public static IntPtr Find(string cls) { return FindWindowW(cls, null); }
  public static bool Visible(IntPtr h) { return IsWindowVisible(h); }
  public static string Probe(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    RECT r; GetWindowRect(h, out r);
    return "handle " + h.ToInt64().ToString() + ", " + (IsWindowVisible(h) ? "visible" : "hidden") + ", rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
  public static string Hide(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    bool ok = ShowWindow(h, 0);
    return "ShowWindow(SW_HIDE) returned " + ok + ", the taskbar now reads " + (IsWindowVisible(h) ? "visible" : "hidden");
  }
  public static string Show(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    bool ok = ShowWindow(h, 5);
    return "ShowWindow(SW_SHOW) returned " + ok + ", the taskbar now reads " + (IsWindowVisible(h) ? "visible" : "hidden");
  }
  [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
  [DllImport("kernel32.dll")] public static extern bool DebugBreakProcess(IntPtr h);
  public static bool Crash(int pid) {
    IntPtr h = OpenProcess(0x1F0FFF, false, pid);
    if (h == IntPtr.Zero) { return false; }
    bool ok = DebugBreakProcess(h);
    CloseHandle(h);
    return ok;
  }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool repaint);
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static bool Move(IntPtr h, int x, int y, int w, int hh) { return MoveWindow(h, x, y, w, hh, true); }
  [DllImport("kernel32.dll")] public static extern IntPtr VirtualAllocEx(IntPtr h, IntPtr addr, UIntPtr size, uint type, uint protect);
  [DllImport("kernel32.dll")] public static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, UIntPtr size, out UIntPtr written);
  [DllImport("kernel32.dll")] public static extern IntPtr CreateRemoteThread(IntPtr h, IntPtr sa, UIntPtr stack, IntPtr start, IntPtr param, uint flags, out uint tid);
  [DllImport("ntdll.dll")] public static extern int NtUnmapViewOfSection(IntPtr h, IntPtr baseAddr);
  public static string Fault(int pid, int mode, long imageBase) {
    IntPtr h = OpenProcess(0x1F0FFF, false, pid);
    if (h == IntPtr.Zero) { return "OpenProcess failed, error " + Marshal.GetLastWin32Error(); }
    if (mode == 1) {
      IntPtr mem = VirtualAllocEx(h, IntPtr.Zero, (UIntPtr)16, 0x3000, 0x40);
      if (mem == IntPtr.Zero) { CloseHandle(h); return "VirtualAllocEx failed, error " + Marshal.GetLastWin32Error(); }
      byte[] code = new byte[] { 0x0F, 0x0B, 0xCC, 0xCC };
      UIntPtr wrote;
      bool ok = WriteProcessMemory(h, mem, code, (UIntPtr)code.Length, out wrote);
      uint tid;
      IntPtr th = CreateRemoteThread(h, IntPtr.Zero, UIntPtr.Zero, mem, IntPtr.Zero, 0, out tid);
      CloseHandle(h);
      return "an illegal instruction (UD2) placed at 0x" + mem.ToInt64().ToString("X") + " and run on a new thread " + tid + ": WriteProcessMemory " + ok + ", CreateRemoteThread " + (th != IntPtr.Zero);
    }
    int rc = NtUnmapViewOfSection(h, new IntPtr(imageBase));
    CloseHandle(h);
    return "NtUnmapViewOfSection on the image base 0x" + imageBase.ToString("X") + " returned 0x" + rc.ToString("X");
  }
  public static int Suspend(uint tid) {
    IntPtr h = OpenThread(0x0002, false, tid);
    if (h == IntPtr.Zero) { return -1; }
    uint n = SuspendThread(h); CloseHandle(h); return (int)n;
  }
  public static int Resume(uint tid) {
    IntPtr h = OpenThread(0x0002, false, tid);
    if (h == IntPtr.Zero) { return -1; }
    uint n = ResumeThread(h); CloseHandle(h); return (int)n;
  }
  private static List<string> items;
  private static bool Cb(IntPtr h, IntPtr l) {
    StringBuilder t = new StringBuilder(512); GetWindowTextW(h, t, 512);
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    items.Add(h.ToInt64().ToString() + "|" + pid.ToString() + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + (IsWindowVisible(h) ? "visible" : "hidden"));
    return true;
  }
  public static string[] List() {
    items = new List<string>();
    EnumWindows(new EnumProc(Cb), IntPtr.Zero);
    return items.ToArray();
  }
}

public static class DK {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct STARTUPINFO {
    public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
    public int dwX; public int dwY; public int dwXSize; public int dwYSize; public int dwXCountChars; public int dwYCountChars;
    public int dwFillAttribute; public int dwFlags; public short wShowWindow; public short cbReserved2;
    public IntPtr lpReserved2; public IntPtr hStdInput; public IntPtr hStdOutput; public IntPtr hStdError;
  }
  [StructLayout(LayoutKind.Sequential)]
  public struct PROCESS_INFORMATION { public IntPtr hProcess; public IntPtr hThread; public int dwProcessId; public int dwThreadId; }
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr CreateDesktopW(string name, string device, IntPtr devmode, int flags, uint access, IntPtr sa);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  public static string Launch(string exe, string args, string desktop, string cwd) {
    IntPtr d = CreateDesktopW(desktop, null, IntPtr.Zero, 0, 0x01FF, IntPtr.Zero);
    if (d == IntPtr.Zero) { return "CreateDesktop for " + desktop + " failed, error " + Marshal.GetLastWin32Error(); }
    STARTUPINFO si = new STARTUPINFO();
    si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
    si.lpDesktop = "winsta0\\" + desktop;
    PROCESS_INFORMATION pi;
    string cmd = "\"" + exe + "\" " + args;
    bool ok = CreateProcessW(exe, cmd, IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, cwd, ref si, out pi);
    if (!ok) { return "CreateProcess on desktop " + desktop + " failed, error " + Marshal.GetLastWin32Error(); }
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    return "CreateProcess on desktop " + desktop + " returned true, pid " + pi.dwProcessId;
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p)
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$settings = Join-Path $cfg 'settings-lite.json'
$appLog = Join-Path $cfg 'logs\ryxo.log'

function TbProbe { return [TB]::Probe('Shell_TrayWnd') }
function TbVisible {
  $h = [TB]::Find('Shell_TrayWnd')
  if ($h -eq [IntPtr]::Zero) { return 'no taskbar window' }
  if ([TB]::Visible($h)) { return 'visible' }
  return 'hidden'
}
function App-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -notmatch 'TaskbarWatchdog') } | ForEach-Object { [int]$_.ProcessId })
}
function Watchdogs {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and $_.CommandLine -match 'TaskbarWatchdog' })
}
function StateFiles {
  return @(Get-ChildItem -Path $cfg -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'taskbar' })
}
function LogGrep([string]$label, [string]$pattern) {
  Beat $label
  if (-not (Test-Path $appLog)) { Beat '  there is no app log on this machine'; return }
  $lines = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  $hit = @($lines | Where-Object { $_ -match $pattern })
  Beat ('  ' + $hit.Count + ' app log lines match /' + $pattern + '/, the last of them:')
  $from = [math]::Max(0, $hit.Count - 12)
  for ($i = $from; $i -lt $hit.Count; $i++) { Beat ('    ' + $hit[$i]) }
}
function Dump-State {
  $sf = StateFiles
  Beat ('  the state files the app and the watchdog keep: ' + $sf.Count)
  foreach ($f in $sf) {
    Beat ('  ' + $f.FullName + ' (' + $f.Length + ' bytes, written ' + $f.LastWriteTime.ToString('HH:mm:ss.fff') + '), verbatim:')
    foreach ($l in @(Get-Content $f.FullName -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
  }
}
function Set-HideTaskbar([bool]$on) {
  Beat ('  writing ui.hideTaskbar = ' + $on + ' into ' + $settings)
  if (-not (Test-Path $settings)) { Beat '  there is no settings file on this machine, so nothing was written'; return }
  try { $j = Get-Content $settings -Raw | ConvertFrom-Json } catch { Beat ('  the settings file is not JSON: ' + $_.Exception.Message); return }
  if (-not ($j.PSObject.Properties.Name -contains 'ui')) { $j | Add-Member -NotePropertyName ui -NotePropertyValue (New-Object psobject) -Force }
  $j.ui | Add-Member -NotePropertyName hideTaskbar -NotePropertyValue $on -Force
  $j | ConvertTo-Json -Depth 12 | Set-Content -Path $settings -Encoding utf8
  $back = Get-Content $settings -Raw | ConvertFrom-Json
  Beat ('  read back from the file: ui.hideTaskbar = ' + $back.ui.hideTaskbar + '; keys kept: ' + (($back.PSObject.Properties.Name) -join ','))
}
function Start-App([string]$label) {
  Beat $label
  if (-not (Test-Path $lnk)) { Beat '  there is no start menu shortcut, so the app cannot be started'; return $false }
  $lp = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the Start menu shortcut, pid ' + $lp.Id)
  $t = 0
  while ($t -lt 45) {
    Start-Sleep -Seconds 1
    $t = $t + 1
    $w = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowTitle })
    if ($w.Count -gt 0) { Beat ('  a java window after ' + $t + ' s: ' + $w[0].Id + '|' + $w[0].MainWindowTitle); return $true }
  }
  Beat '  no java window within 45 s'
  return $false
}
function Stop-App([string]$label) {
  Beat $label
  $pids = App-Pids
  if ($pids.Count -eq 0) { Beat '  no app process was running'; return }
  $closed = 0
  foreach ($f in [TB]::List()) {
    $p = $f.Split('|')
    if ($pids -contains [int]$p[1]) {
      if ($p[5] -eq 'visible') {
        if ([TB]::PostMessageW([IntPtr][int64]$p[0], 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)) { $closed = $closed + 1 }
      }
    }
  }
  Beat ('  WM_CLOSE sent to ' + $closed + ' visible windows of the app')
  $t = 0
  while ($t -lt 25) {
    if ((App-Pids).Count -eq 0) { break }
    Start-Sleep -Seconds 1
    $t = $t + 1
  }
  if ((App-Pids).Count -gt 0) {
    Beat ('  still running after ' + $t + ' s, so it is killed: ' + ((App-Pids) -join ','))
    foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
    Start-Sleep -Seconds 2
  } else {
    Beat ('  the app exited on its own ' + $t + ' s after the close')
  }
}
function Kill-Watchdogs([string]$label) {
  $w = Watchdogs
  Beat ($label + ': ' + $w.Count + ' watchdog process(es)')
  foreach ($p in $w) {
    Beat ('  killing watchdog pid ' + $p.ProcessId + ', its command line verbatim: ' + $p.CommandLine)
    & taskkill /f /pid $p.ProcessId 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) }
  }
}
function App-Window {
  $ap = App-Pids
  foreach ($f in [TB]::List()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { return $f }
  }
  return ''
}
function Start-AppCmd([string]$cmdPath, [string]$label) {
  Beat $label
  if (-not (Test-Path $cmdPath)) { Beat ('  there is no ' + $cmdPath); return $false }
  $lp = Start-Process -FilePath $cmdPath -PassThru
  Beat ('  started ' + $cmdPath + ', launcher pid ' + $lp.Id)
  $t = 0
  while ($t -lt 45) {
    Start-Sleep -Seconds 1
    $t = $t + 1
    $w = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowTitle })
    if ($w.Count -gt 0) { Beat ('  a java window after ' + $t + ' s: ' + $w[0].Id + '|' + $w[0].MainWindowTitle); return $true }
  }
  Beat '  no java window within 45 s'
  return $false
}
function State-Snapshot([string]$label) {
  Beat ($label)
  $sf = StateFiles
  if ($sf.Count -eq 0) {
    Beat '  state file: absent'
  } else {
    foreach ($f in $sf) {
      $body = ''
      try { $body = ((Get-Content $f.FullName -Raw) -replace '\s+', ' ').Trim() } catch { $body = 'unreadable' }
      Beat ('  state file: present, ' + $f.FullName + ', ' + $f.Length + ' bytes, written ' + $f.LastWriteTime.ToString('HH:mm:ss.fff') + ', content: ' + $body)
    }
  }
  $wd = Watchdogs
  if ($wd.Count -eq 0) { Beat '  watchdog processes: none' } else { foreach ($p in $wd) { Beat ('  watchdog process: pid ' + $p.ProcessId + ', started ' + $p.CreationDate + ', parent ' + $p.ParentProcessId) } }
  Beat ('  taskbar: ' + (TbProbe))
  $ap = App-Pids
  if ($ap.Count -eq 0) { Beat '  app processes: none' } else { Beat ('  app processes: ' + ($ap -join ',')) }
}
function Reset-Clean([string]$label) {
  Beat ($label + ': putting the machine into a known state before the next case')
  State-Snapshot '  before the reset'
  Kill-Watchdogs '  no watchdog'
  Stop-App '  no app'
  if ((TbVisible) -eq 'hidden') { Beat ('  the taskbar was hidden, so the harness shows it: ' + [TB]::Show('Shell_TrayWnd')) }
  foreach ($f in StateFiles) { Beat ('  removing the state file ' + $f.FullName); Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 2
  State-Snapshot '  after the reset, which is the state the next case starts from'
}

function Watch-Hide([int]$limitSec) {
  Beat ('  watching for up to ' + $limitSec + ' s, sampling every 100 ms: the state file, the watchdog process, the taskbar')
  $t0 = Get-Date
  $s1 = $null; $s2 = $null; $s3 = $null
  while (((Get-Date) - $t0).TotalSeconds -lt $limitSec) {
    $el = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2)
    if (-not $s1) {
      $sf = StateFiles
      if ($sf.Count -gt 0) { $s1 = $el; Beat ('  +' + $el + ' s the state file is there: ' + (($sf | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes' }) -join '; ')) }
    }
    if (-not $s2) {
      $wd = Watchdogs
      if ($wd.Count -gt 0) { $s2 = $el; Beat ('  +' + $el + ' s the watchdog process is there: pid ' + (($wd | ForEach-Object { $_.ProcessId }) -join ',')) }
    }
    if ((TbVisible) -eq 'hidden') { $s3 = $el; Beat ('  +' + $el + ' s the taskbar reads hidden: ' + (TbProbe)); break }
    Start-Sleep -Milliseconds 100
  }
  Beat ('  order as sampled: state file at ' + $s1 + ' s, watchdog at ' + $s2 + ' s, taskbar hidden at ' + $s3 + ' s')
  return $s3
}
function Watchdog-Alive([string]$label) {
  Beat $label
  $wd = Watchdogs
  if ($wd.Count -eq 0) { Beat '  no watchdog process is running'; return }
  foreach ($p in $wd) {
    $pr = Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
    Beat ('  watchdog pid ' + $p.ProcessId + ', alive right now: ' + ($pr -ne $null) + ', started ' + $p.CreationDate + ', parent pid ' + $p.ParentProcessId)
    Beat ('  its command line, verbatim: ' + $p.CommandLine)
  }
  $a = @(StateFiles | ForEach-Object { $_.Name + '@' + $_.LastWriteTime.ToString('HH:mm:ss.fff') })
  Start-Sleep -Seconds 4
  $b = @(StateFiles | ForEach-Object { $_.Name + '@' + $_.LastWriteTime.ToString('HH:mm:ss.fff') })
  Beat ('  the state files now: ' + ($a -join '; '))
  Beat ('  the state files 4 s later: ' + ($b -join '; '))
  Beat ('  so something other than the app is writing them: ' + (($a -join ';') -ne ($b -join ';')))
}
function Wait-TaskbarVisible([int]$limitSec, [string]$label) {
  $t0 = Get-Date
  $when = $null
  $t = 0
  while ($t -lt $limitSec) {
    if ((TbVisible) -eq 'visible') { $when = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
    Start-Sleep -Milliseconds 250
    $t = $t + 0.25
  }
  Beat ('  ' + $label + ': the taskbar reads visible again after ' + $when + ' s, and now reads: ' + (TbProbe))
  return $when
}
function Dump-WatchdogLogs {
  $dir = Join-Path $cfg 'logs'
  if (-not (Test-Path $dir)) { Beat '  there is no log folder'; return }
  $files = @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue)
  Beat ('  files in the app log folder: ' + (($files | ForEach-Object { $_.Name }) -join ', '))
  foreach ($f in $files) {
    $lines = @(Get-Content $f.FullName -ErrorAction SilentlyContinue | Where-Object { $_ -match 'watchdog|taskbar|restored' })
    if ($lines.Count -gt 0) {
      Beat ('  ' + $f.Name + ', the last lines that mention the watchdog or the taskbar:')
      $from = [math]::Max(0, $lines.Count - 10)
      for ($i = $from; $i -lt $lines.Count; $i++) { Beat ('    ' + $lines[$i]) }
    }
  }
}

Beat 'T0: this machine, and the taskbar before anything runs'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName)
Beat ('  DisplayVersion: ' + $k.DisplayVersion + '; CurrentBuild: ' + $k.CurrentBuild + '; UBR: ' + $k.UBR + '; EditionID: ' + $k.EditionID)
Beat ('  session: this process session id ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  the taskbar right now: ' + (TbProbe))
Beat ('  app processes right now: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes right now: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Beat ('  the settings file: ' + $settings + ', present: ' + (Test-Path $settings))
Beat ('  the app log: ' + $appLog + ', present: ' + (Test-Path $appLog))
Beat ('  the package root: ' + $Root)

Beat 'T1: the setting off, the app running, and what the taskbar does'
Reset-Clean '  T1'
State-Snapshot '  T1 before'
Set-HideTaskbar $false
Start-App '  starting the app with ui.hideTaskbar off' | Out-Null
Start-Sleep -Seconds 12
Beat ('  the taskbar 12 s in: ' + (TbProbe))
Beat ('  state files now: ' + (StateFiles).Count)
Beat ('  watchdog processes now: ' + (Watchdogs).Count)
LogGrep '  what the app logged about the taskbar with the setting off' 'taskbar'
Stop-App '  stopping the app'
Start-Sleep -Seconds 3
Beat ('  the taskbar after that close: ' + (TbProbe))

Beat 'T2: the setting on, and the order the guard does its work in'
Reset-Clean '  T2'
State-Snapshot '  T2 before'
Set-HideTaskbar $true
Start-App '  starting the app with the setting on' | Out-Null
$hiddenAt = Watch-Hide 60
if ($null -eq $hiddenAt) { Beat '  the taskbar was never hidden within 60 s' }
Beat ('  the taskbar read back on its own: ' + (TbProbe))
Beat ('  Shell_TrayWnd visibility, asked directly: ' + (TbVisible))
Dump-State
Watchdog-Alive '  the watchdog: is it alive, and is it writing'
LogGrep '  what the app logged about the taskbar with the setting on' 'taskbar'
Shot 'taskbar-hidden.png'

Beat 'T2b: the app hidden and healthy for 130 s, watched every second, to show the watchdog does not fire while it is alive'
State-Snapshot '  the state the sustained window starts from'
$t0 = Get-Date
$samples = 0
$bad = 0
$firstHb = $null
$lastHb = $null
$wdLost = 0
while (((Get-Date) - $t0).TotalSeconds -lt 130) {
  $samples = $samples + 1
  $v = TbVisible
  $sf = StateFiles
  $wd = Watchdogs
  $ap = App-Pids
  $hb = ''
  if ($sf.Count -gt 0) { try { $hb = [string]((Get-Content $sf[0].FullName -Raw | ConvertFrom-Json).heartbeat) } catch { $hb = 'unreadable' } }
  if ($null -eq $firstHb) { $firstHb = $hb }
  $lastHb = $hb
  if ($v -ne 'hidden') { $bad = $bad + 1; Beat ('  at +' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s the taskbar read ' + $v + ' while the app was alive: ' + (TbProbe)) }
  if ($wd.Count -eq 0) { $wdLost = $wdLost + 1 }
  if (($samples % 15) -eq 0) {
    Beat ('  +' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 0) + ' s: taskbar ' + $v + ', watchdog [' + (($wd | ForEach-Object { $_.ProcessId }) -join ',') + '], app [' + ($ap -join ',') + '], heartbeat ' + $hb)
  }
  Start-Sleep -Seconds 1
}
Beat ('  samples taken: ' + $samples)
Beat ('  samples where the taskbar was not hidden: ' + $bad)
Beat ('  samples with no watchdog process: ' + $wdLost)
Beat ('  heartbeat at the start: ' + $firstHb + '; at the end: ' + $lastHb + '; it advanced: ' + ($firstHb -ne $lastHb))
Beat ('  the app was alive for the whole window: ' + (((App-Pids).Count -gt 0)))
State-Snapshot '  the state the sustained window ends in'

Beat 'T3: the app closed properly while the taskbar is hidden'
State-Snapshot '  T3 before, the app hidden and healthy'
Stop-App '  closing the app'
Wait-TaskbarVisible 60 'after a clean close'
Beat ('  watchdog processes after the clean close: ' + (Watchdogs).Count)
Beat ('  state files after the clean close: ' + (StateFiles).Count)
State-Snapshot '  T3 after'
LogGrep '  what the app and the watchdog logged about the close' 'taskbar|watchdog|restored'
Dump-WatchdogLogs
Shot 'taskbar-restored-clean.png'

Beat 'T4: the app killed hard while the taskbar is hidden, and the watchdog on its own'
Reset-Clean '  T4'
State-Snapshot '  T4 before'
Set-HideTaskbar $true
Start-App '  starting the app again' | Out-Null
$h4 = Watch-Hide 60
Beat ('  the taskbar before the kill: ' + (TbProbe))
$pids = App-Pids
Beat ('  app pids: ' + ($pids -join ','))
Beat ('  watchdog pids before the kill, which are deliberately left running: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
foreach ($p in $pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app: ' + [string]$_) } }
Beat ('  watchdog pids right after the app was killed: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Wait-TaskbarVisible 90 'after a hard kill'
State-Snapshot '  T4 after'
Beat ('  watchdog processes after the kill: ' + (Watchdogs).Count)
Beat ('  state files after the kill: ' + (StateFiles).Count)
LogGrep '  what the watchdog logged about the kill' 'watchdog|taskbar|restored'
Dump-WatchdogLogs
Shot 'taskbar-restored-after-kill.png'

Beat 'T4b: the app crashes, which is a different death from the kill above'
Reset-Clean '  T4b'
State-Snapshot '  T4b before'
Set-HideTaskbar $true
Start-App '  starting the app again' | Out-Null
$h4b = Watch-Hide 60
Beat ('  the taskbar before the crash: ' + (TbProbe))
$pids = App-Pids
Beat ('  app pids: ' + ($pids -join ','))
Beat ('  watchdog pids before the crash, deliberately left running: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
foreach ($p in $pids) {
  $base = 0
  try { $base = [int64](Get-Process -Id $p).MainModule.BaseAddress } catch { Beat ('    the image base could not be read: ' + $_.Exception.Message) }
  Beat ('  the image base of pid ' + $p + ': 0x' + $base.ToString('X'))
  try { Beat ('  fault 1: ' + [TB]::Fault([int]$p, 1, $base)) } catch { Beat ('  fault 1 threw: ' + $_.Exception.Message) }
}
Start-Sleep -Seconds 8
Beat ('  app processes 8 s after the fault: [' + ((App-Pids) -join ',') + ']')
if ((App-Pids).Count -gt 0) {
  foreach ($p in App-Pids) {
    $base = 0
    try { $base = [int64](Get-Process -Id $p).MainModule.BaseAddress } catch { }
    try { Beat ('  the process survived that, so fault 2: ' + [TB]::Fault([int]$p, 2, $base)) } catch { Beat ('  fault 2 threw: ' + $_.Exception.Message) }
  }
  Start-Sleep -Seconds 8
  Beat ('  app processes 8 s after fault 2: [' + ((App-Pids) -join ',') + ']')
}
foreach ($f in @(Get-ChildItem -Path $appDir -Filter 'hs_err_pid*.log' -Recurse -File -ErrorAction SilentlyContinue)) {
  Beat ('  the runtime left its own crash report: ' + $f.FullName + ', ' + $f.Length + ' bytes, written ' + $f.LastWriteTime.ToString('HH:mm:ss.fff'))
  $hl = @(Get-Content $f.FullName -TotalCount 6 -ErrorAction SilentlyContinue)
  foreach ($l in $hl) { Beat ('    ' + $l) }
}
$ev = @()
try { $ev = @(Get-WinEvent -FilterHashtable @{LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-4)} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'javaw|java\.exe|Java' }) } catch { }
Beat ('  Application event log entries mentioning java in the last 4 minutes: ' + $ev.Count)
$wer = @()
try { $wer = @(Get-WinEvent -FilterHashtable @{LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-4)} -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq 1000 -or $_.Id -eq 1001 }) } catch { }
Beat ('  Application Error records (event 1000 or 1001) in the last 4 minutes: ' + $wer.Count)
foreach ($w in $wer) { Beat ('    ' + $w.TimeCreated.ToString('HH:mm:ss') + ' id ' + $w.Id + ': ' + (($w.Message -split "`n")[0])) }
$n = [math]::Min(5, $ev.Count)
for ($i = 0; $i -lt $n; $i++) {
  $m = ($ev[$i].Message -split "`n")[0]
  Beat ('    ' + $ev[$i].TimeCreated.ToString('HH:mm:ss') + ' id ' + $ev[$i].Id + ' provider ' + $ev[$i].ProviderName + ': ' + $m)
}
Wait-TaskbarVisible 90 'after the crash'
State-Snapshot '  T4b after'
LogGrep '  what was logged about the crash' 'watchdog|taskbar|restored'
Dump-WatchdogLogs
Shot 'taskbar-restored-after-crash.png'

Beat 'T5: the app hung while the taskbar is hidden'
Reset-Clean '  T5'
State-Snapshot '  T5 before'
Set-HideTaskbar $true
Start-App '  starting the app again' | Out-Null
$h5 = Watch-Hide 60
$pids = App-Pids
Beat ('  suspending every thread of: ' + ($pids -join ','))
$n = 0
foreach ($p in $pids) {
  $pr = Get-Process -Id $p -ErrorAction SilentlyContinue
  if ($pr) { foreach ($th in $pr.Threads) { if ([TB]::Suspend($th.Id) -ge 0) { $n = $n + 1 } } }
}
Beat ('  threads suspended: ' + $n)
Beat ('  the app is still alive with every thread suspended: ' + ((App-Pids) -join ','))
$t0 = Get-Date
$when = $null
$t = 0
while ($t -lt 180) {
  if ((TbVisible) -eq 'visible') { $when = [math]::Round(((Get-Date) - $t0).TotalSeconds, 2); break }
  Start-Sleep -Milliseconds 500
  $t = $t + 0.5
}
Beat ('  after the hang: the taskbar reads visible again after ' + $when + ' s, and now reads: ' + (TbProbe))
Beat ('  the app was still suspended when that was read: ' + ((App-Pids) -join ','))
State-Snapshot '  T5 after'
LogGrep '  what the watchdog logged about the hang' 'watchdog|taskbar|restored|hung'
Dump-WatchdogLogs
foreach ($p in App-Pids) {
  $pr = Get-Process -Id $p -ErrorAction SilentlyContinue
  if ($pr) { foreach ($th in $pr.Threads) { $null = [TB]::Resume($th.Id) } }
}
Start-Sleep -Seconds 3
Stop-App '  stopping the app after the hang test'

Beat 'T6: Windows restarted while the taskbar was hidden, the Run value path'
Reset-Clean '  T6'
State-Snapshot '  T6 before'
Set-HideTaskbar $true
Start-App '  starting the app again' | Out-Null
$h6 = Watch-Hide 60
Beat ('  the taskbar before the restart simulation: ' + (TbProbe))
Kill-Watchdogs '  killing the watchdog first, so that nothing can put the taskbar back by itself'
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
Start-Sleep -Seconds 6
Beat ('  the taskbar now, with the app and the watchdog both gone: ' + (TbProbe))
Beat ('  app processes now: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes now: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Dump-State
$run = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat '  every Run value this user has, verbatim:'
foreach ($nm in $run.PSObject.Properties.Name) { if ($nm -notlike 'PS*') { Beat ('    ' + $nm + ' = [' + [string]$run.$nm + ']') } }
$restore = $null
foreach ($nm in $run.PSObject.Properties.Name) { if ($nm -notlike 'PS*' -and ([string]$run.$nm) -match 'restore-if-hidden') { $restore = [string]$run.$nm; Beat ('  the sign-in restore entry is the value named ' + $nm) } }
if ($restore) {
  Beat ('  running that entry point exactly as it is written: ' + $restore)
  $o = Join-Path $OutDir 'taskbar-signin-output.txt'
  $e = Join-Path $OutDir 'taskbar-signin-error.txt'
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $restore) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(120000)
  Beat ('  it exited: ' + $done + ', exit code ' + $p.ExitCode)
  if (Test-Path $o) { Beat '  what it printed, verbatim:'; foreach ($l in @(Get-Content $o -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
  if (Test-Path $e) { Beat '  its error stream, verbatim:'; foreach ($l in @(Get-Content $e -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
  Wait-TaskbarVisible 90 'after the sign-in replay'
  State-Snapshot '  T6 after the replay'
  Beat ('  watchdog processes after the replay: ' + (Watchdogs).Count)
  Beat ('  state files after the replay: ' + (StateFiles).Count)
  Dump-WatchdogLogs
} else {
  Beat '  no Run value names restore-if-hidden, so the sign-in path was not attempted here'
}
Shot 'taskbar-after-signin-replay.png'

Beat 'T7: the refusal paths, attempted by running the app at a low integrity level'
Beat '  A low integrity process cannot write into the medium integrity settings folder, and cannot touch another process window.'
Reset-Clean '  T7'
Set-HideTaskbar $true
$target = Join-Path $appDir 'Ryxo.cmd'
if (Test-Path $target) {
  $o = Join-Path $OutDir 'low-integrity-output.txt'
  $e = Join-Path $OutDir 'low-integrity-error.txt'
  $p = Start-Process -FilePath 'runas.exe' -ArgumentList @('/trustlevel:0x20000', ('"' + $target + '"')) -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(90000)
  Beat ('  runas /trustlevel:0x20000 exited: ' + $done + ', exit code ' + $p.ExitCode)
  if (Test-Path $o) { Beat '  what it printed, verbatim:'; foreach ($l in @(Get-Content $o -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
  if (Test-Path $e) { Beat '  its error stream, verbatim:'; foreach ($l in @(Get-Content $e -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) } }
  Start-Sleep -Seconds 25
  Beat ('  the taskbar after the low integrity attempt: ' + (TbProbe))
  Beat ('  app processes after it: ' + ((App-Pids) -join ','))
  State-Snapshot '  T7 after'
  LogGrep '  what the app logged about the taskbar from the low integrity attempt' 'taskbar|watchdog'
} else {
  Beat ('  there is no ' + $target + ', so this attempt was not made')
}
Stop-App '  stopping whatever is left of the app'
Kill-Watchdogs '  and any watchdog'
if ((TbVisible) -eq 'hidden') { Beat ('  the harness puts the taskbar back itself: ' + [TB]::Show('Shell_TrayWnd')) }

Beat 'T7b: the watchdog cannot start while the app keeps running, a deliberate injection the app does not know about'
Beat '  route 1: a javaw.exe first on the PATH the app inherits that is not a runnable program, so the child cannot be created'
Reset-Clean '  T7b route 1'
State-Snapshot '  T7b route 1 before'
$stubDir = Join-Path $env:TEMP 'ryxo-bad-javaw'
New-Item -ItemType Directory -Force -Path $stubDir | Out-Null
$stub = Join-Path $stubDir 'javaw.exe'
Set-Content -Path $stub -Value 'this file is named javaw.exe and is not a program' -Encoding ascii
Beat ('  the stub: ' + $stub + ', ' + (Get-Item $stub).Length + ' bytes of plain text, so CreateProcess cannot run it')
Beat ('  javaw.exe as this shell resolves it before the injection: ' + (((Get-Command javaw.exe -All -ErrorAction SilentlyContinue) | ForEach-Object { $_.Source }) -join '; '))
$savedPath = $env:PATH
$env:PATH = $stubDir + ';' + $savedPath
Beat ('  javaw.exe as this shell resolves it after the injection: ' + (((Get-Command javaw.exe -All -ErrorAction SilentlyContinue) | ForEach-Object { $_.Source }) -join '; '))
Set-HideTaskbar $true
Start-App '  starting the app with the setting on, so it hides the taskbar and starts the watchdog' | Out-Null
$hE = Watch-Hide 60
Start-Sleep -Seconds 8
Beat ('  the taskbar after the attempt: ' + (TbProbe))
State-Snapshot '  T7b route 1 after the attempt'
LogGrep '  what the app logged about the watchdog it could not start' 'taskbar|watchdog|restored|could not|failed|exception'
Dump-WatchdogLogs
$env:PATH = $savedPath
Beat ('  the PATH is put back, and javaw.exe now resolves to: ' + (((Get-Command javaw.exe -All -ErrorAction SilentlyContinue) | ForEach-Object { $_.Source }) -join '; '))
Shot 'taskbar-watchdog-failed-route1.png'
$route1Worked = ((Watchdogs).Count -eq 0)
Beat ('  route 1 left no watchdog process at all, so the injection took effect: ' + $route1Worked)

$aw = App-Window
if ($aw -ne '') {
  $q = $aw.Split('|')
  Beat ('  the app window: hwnd ' + $q[0] + ', class ' + $q[2] + ', title ' + $q[3] + ', rect ' + $q[4])
  $wr = $q[4].Split(',')
  $w0 = [int]$wr[0]; $w1 = [int]$wr[1]; $w2 = [int]$wr[2]; $w3 = [int]$wr[3]
  Beat ('  making the window taller than the screen and moving it up, so the last sidebar item is fully on screen')
  Beat ('  MoveWindow to ' + $w0 + ',' + ($w1 - 140) + ' size ' + ($w2 - $w0) + 'x' + 900 + ' returned ' + ([TB]::Move([IntPtr][int64]$q[0], $w0, ($w1 - 140), ($w2 - $w0), 900)))
  Start-Sleep -Seconds 2
  $aw2 = App-Window
  if ($aw2 -ne '') { Beat ('  the window now: ' + ($aw2.Split('|'))[4]) }
  Shot 'settings-page-before-click.png'
  $clickX = $w0 + 72
  $clickY = ($w1 - 140) + 705
  Beat ('  clicking the sidebar item that sat below Recovery and Backup, at ' + $clickX + ',' + $clickY)
  try { [TB]::Click($clickX, $clickY) } catch { Beat ('    the click failed: ' + $_.Exception.Message) }
  Start-Sleep -Seconds 4
  Shot 'settings-page-after-click.png'
  LogGrep '  what the app logged after that click' 'settings|taskbar|watchdog'
} else { Beat '  there is no app window left to look at, so the settings page was not opened' }

if (-not $route1Worked) {
  Beat '  route 2: a copy of the same installed build whose lib\ryxo.jar has the watchdog class taken out, so the child cannot find its main class'
  Reset-Clean '  T7b route 2'
  State-Snapshot '  T7b route 2 before'
  $copy = Join-Path $env:SystemDrive 'ryxo-watchdog-fail'
  if (Test-Path $copy) { Remove-Item -Path $copy -Recurse -Force -ErrorAction SilentlyContinue }
  Copy-Item -Path $appDir -Destination $copy -Recurse -Force
  Beat ('  copied ' + $appDir + ' to ' + $copy + ', which is ' + ((Get-ChildItem -Path $copy -Recurse -File | Measure-Object).Count) + ' files')
  $jar = Join-Path $copy 'lib\ryxo.jar'
  $stripped = Join-Path $copy 'lib\ryxo-stripped.jar'
  $skipName = 'com/dsx/desktop/taskbar/TaskbarWatchdog.class'
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zin = [System.IO.Compression.ZipFile]::OpenRead($jar)
    $zout = [System.IO.Compression.ZipFile]::Open($stripped, 'Create')
    $kept = 0
    $dropped = 0
    foreach ($e in $zin.Entries) {
      if ($e.FullName -eq $skipName) { $dropped = $dropped + 1; continue }
      $ne = $zout.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
      $is = $e.Open(); $os = $ne.Open(); $is.CopyTo($os); $os.Dispose(); $is.Dispose()
      $kept = $kept + 1
    }
    $zout.Dispose(); $zin.Dispose()
    Beat ('  the copy of the jar keeps ' + $kept + ' entries and drops ' + $dropped + ': ' + $skipName)
    Move-Item -Path $stripped -Destination $jar -Force
    Beat ('  the jar in the copy is now ' + (Get-Item $jar).Length + ' bytes, and the shipped bytes are untouched')
  } catch { Beat ('  the jar surgery failed: ' + $_.Exception.Message) }
  Set-HideTaskbar $true
  Start-AppCmd (Join-Path $copy 'Ryxo.cmd') ('  starting the copy from ' + $copy) | Out-Null
  Start-Sleep -Seconds 20
  Beat ('  the taskbar after the copy started: ' + (TbProbe))
  State-Snapshot '  T7b route 2 after the attempt'
  LogGrep '  what the copy logged about the watchdog it could not start' 'taskbar|watchdog|restored|could not|failed|exception|ClassNotFound|NoClassDef'
  Dump-WatchdogLogs
  Shot 'taskbar-watchdog-failed-route2.png'
  Stop-App '  stopping the copy'
  Kill-Watchdogs '  and any watchdog it started'
  if ((TbVisible) -eq 'hidden') { Beat ('  the harness puts the taskbar back itself: ' + [TB]::Show('Shell_TrayWnd')) }
  $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $rv = Get-ItemProperty $runKey -ErrorAction SilentlyContinue
  foreach ($nm in $rv.PSObject.Properties.Name) {
    if ($nm -notlike 'PS*' -and ([string]$rv.$nm) -match 'ryxo-watchdog-fail') {
      Beat ('  the copy wrote a Run value that points at it, so the harness removes it: ' + $nm + ' = [' + [string]$rv.$nm + ']')
      Remove-ItemProperty -Path $runKey -Name $nm -Force -ErrorAction SilentlyContinue
    }
  }
  Remove-Item -Path $copy -Recurse -Force -ErrorAction SilentlyContinue
  Beat ('  the copy is removed: ' + (-not (Test-Path $copy)))
} else { Beat '  route 2 was not needed: route 1 already kept the watchdog from starting' }

Beat 'T7c: there is no taskbar at all, so hiding cannot succeed'
Beat '  the shell is stopped, so Shell_TrayWnd does not exist, and the app is started with the setting on'
Reset-Clean '  T7c'
State-Snapshot '  T7c before'
$wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$arsOld = $null
try {
  $arsOld = (Get-ItemProperty -Path $wl -Name AutoRestartShell -ErrorAction Stop).AutoRestartShell
  Beat ('  Winlogon AutoRestartShell was ' + $arsOld + '; it is set to 0 for this case so the shell stays down until the harness starts it again')
  Set-ItemProperty -Path $wl -Name AutoRestartShell -Value 0 -Type DWord -ErrorAction Stop
  Beat ('  read back: ' + (Get-ItemProperty -Path $wl -Name AutoRestartShell).AutoRestartShell)
} catch { Beat ('  AutoRestartShell could not be changed: ' + $_.Exception.Message) }
Beat ('  explorer.exe pids before: ' + ((Get-Process explorer -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) -join ','))
foreach ($ep in @(Get-Process explorer -ErrorAction SilentlyContinue)) {
  Beat ('  stopping explorer pid ' + $ep.Id)
  try { $ep | Stop-Process -Force } catch { Beat ('    ' + $_.Exception.Message) }
}
$t = 0
while ($t -lt 30) {
  if ((TbVisible) -eq 'no taskbar window') { break }
  Start-Sleep -Seconds 1
  $t = $t + 1
}
Beat ('  the taskbar with the shell stopped, after ' + $t + ' s: ' + (TbProbe))
Beat ('  explorer.exe pids now: ' + ((Get-Process explorer -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) -join ','))
Set-HideTaskbar $true
Start-App '  starting the app with the setting on and no taskbar to find' | Out-Null
Start-Sleep -Seconds 14
State-Snapshot '  T7c with the app running and no taskbar present'
LogGrep '  what the app logged when there was no taskbar to hide' 'taskbar|watchdog|could not|failed|absent|no taskbar'
Beat ('  the app processes: ' + ((App-Pids) -join ','))
Beat ('  the app window: ' + (App-Window))
Shot 'taskbar-absent-app-running.png'
Stop-App '  stopping the app'
if ($null -ne $arsOld) {
  try { Set-ItemProperty -Path $wl -Name AutoRestartShell -Value $arsOld -Type DWord -ErrorAction Stop; Beat ('  Winlogon AutoRestartShell put back to ' + (Get-ItemProperty -Path $wl -Name AutoRestartShell).AutoRestartShell) } catch { Beat ('  AutoRestartShell could not be put back: ' + $_.Exception.Message) }
}
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Beat '  starting explorer.exe again'; Start-Process explorer.exe }
$t = 0
while ($t -lt 90) {
  if ((TbVisible) -ne 'no taskbar window') { break }
  Start-Sleep -Seconds 1
  $t = $t + 1
}
Beat ('  the taskbar after the shell came back, ' + $t + ' s later: ' + (TbProbe))
State-Snapshot '  T7c after'

Beat 'T7d: the taskbar exists but is not reachable from the app process, so the same call fails the other way'
Beat '  the app is started on its own desktop, where FindWindow cannot see this desktop taskbar at all'
Reset-Clean '  T7d'
State-Snapshot '  T7d before'
Set-HideTaskbar $true
$appExe = Join-Path $appDir 'runtime\bin\javaw.exe'
$appArgs = '-Dfile.encoding=UTF-8 -cp "' + (Join-Path $appDir 'lib') + '\*" com.dsx.ui.Main'
Beat ('  the command, verbatim: "' + $appExe + '" ' + $appArgs)
try { Beat ('  ' + [DK]::Launch($appExe, $appArgs, 'RyxoProofDesk', $appDir)) } catch { Beat ('  the launch call itself failed: ' + $_.Exception.Message) }
Start-Sleep -Seconds 18
Beat ('  the taskbar on this desktop: ' + (TbProbe))
State-Snapshot '  T7d with the app on its own desktop'
LogGrep '  what the app logged about the taskbar from the other desktop' 'taskbar|watchdog|could not|failed|absent'
Beat ('  the app processes: ' + ((App-Pids) -join ','))
foreach ($p in App-Pids) { & taskkill /f /pid $p 2>&1 | ForEach-Object { Beat ('    taskkill the app on the other desktop: ' + [string]$_) } }
Start-Sleep -Seconds 3
State-Snapshot '  T7d after'
Kill-Watchdogs '  and any watchdog'

Beat 'T8: this machine put back the way it was'
Reset-Clean '  T8'
Set-HideTaskbar $false
if ((TbVisible) -eq 'hidden') { Beat ('  the taskbar was still hidden, so the harness shows it: ' + [TB]::Show('Shell_TrayWnd')) }
foreach ($f in StateFiles) { Beat ('  removing the leftover state file ' + $f.FullName); Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
Beat ('  the taskbar at the end: ' + (TbProbe))
Beat ('  app processes at the end: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes at the end: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
$runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat '  every Run value this user has at the end, verbatim:'
foreach ($nm in $runEnd.PSObject.Properties.Name) { if ($nm -notlike 'PS*') { Beat ('    ' + $nm + ' = [' + [string]$runEnd.$nm + ']') } }
Beat 'done'
exit 0
