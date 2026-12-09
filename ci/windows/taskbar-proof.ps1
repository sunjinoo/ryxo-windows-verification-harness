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
  $ok = $false
  try { $ok = [TB]::Crash([int]$p) } catch { Beat ('    DebugBreakProcess failed: ' + $_.Exception.Message) }
  Beat ('  DebugBreakProcess on pid ' + $p + ' returned: ' + $ok)
}
Start-Sleep -Seconds 3
Beat ('  app processes after the crash: [' + ((App-Pids) -join ',') + ']')
$ev = @()
try { $ev = @(Get-WinEvent -FilterHashtable @{LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-4)} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'javaw|java\.exe|Java' }) } catch { }
Beat ('  Application event log entries mentioning java in the last 4 minutes: ' + $ev.Count)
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

Beat 'T8: this machine put back the way it was'
Reset-Clean '  T8'
Set-HideTaskbar $false
if ((TbVisible) -eq 'hidden') { Beat ('  the taskbar was still hidden, so the harness shows it: ' + [TB]::Show('Shell_TrayWnd')) }
foreach ($f in StateFiles) { Beat ('  removing the leftover state file ' + $f.FullName); Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
Beat ('  the taskbar at the end: ' + (TbProbe))
Beat ('  app processes at the end: ' + ((App-Pids) -join ','))
Beat ('  watchdog processes at the end: ' + ((Watchdogs | ForEach-Object { $_.ProcessId }) -join ','))
Beat 'done'
exit 0
