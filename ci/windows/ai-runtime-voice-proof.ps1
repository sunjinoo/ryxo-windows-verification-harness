<#
RYXO AI 11.8, two things nobody has run on Windows: the llama.cpp runtime card, and the voices.

Part A (runtime): open Models, find the card that names the llama.cpp runtime, press its install control, watch the
download, then open Coding and ask a real question. The proof is Coding answering, never a button that returned.

Part B (voice): open Voice, install the voice runtime when the page asks, choose a voice that is not the default
(Salma is the default), and make it speak an Arabic sentence and an English sentence. The proof is a WAV file on disk
from the chosen voice; this machine has no audio endpoint, so nothing can be heard here and the record says so.

Every line is a reading. A control is only pressed by its own name, found in a dump taken at that moment, and the page
header is read back after every navigation so one page is never mistaken for another.
#>
param(
  [string]$Url = '',
  [string]$Sha256 = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$Only = 'all'
)
$ErrorActionPreference = 'Continue'
$doRuntime = ($Only -ne 'voice')
$autoOnly = ($Only -eq 'auto')
$doVoice = ($Only -ne 'runtime')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-airv-' + $Edition + '.txt')
$Rec = Join-Path $OutDir ('airv-record-' + $Edition + '.txt')

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
function Rec([string]$m) { Add-Content -Path $Rec -Value $m }
function Clean-Name([string]$s) { if (-not $s) { return '' }; $t = ($s -replace '\s+', ' ').Trim(); if ($t.Length -gt 160) { return $t.Substring(0, 160) + '...' }; return $t }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.IO.Compression.FileSystem
$code = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class AV {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string t);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  public static void Click(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static string Screen() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
}
'@
Add-Type -TypeDefinition $code -ErrorAction SilentlyContinue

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
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle -match '(?i)ryxo ai' })) { return $_.MainWindowTitle }
  return ''
}
function Get-Els([int]$OnlyPid = 0) {
  $out = @()
  $script:Inf = 0
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $pids = @(App-Pids); if ($OnlyPid -gt 0) { $pids = @($OnlyPid) }
    foreach ($q in $pids) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, [int]$q)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''; try { $nm = $el.Current.Name } catch { }
          $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $x = 0; $y = 0; $wd = 0; $ht = 0
          try {
            $r = $el.Current.BoundingRectangle
            if ([double]::IsInfinity($r.X) -or [double]::IsInfinity($r.Width) -or [double]::IsNaN($r.Width)) { $script:Inf++ }
            else { $x = [int][math]::Round($r.X); $y = [int][math]::Round($r.Y); $wd = [int][math]::Round($r.Width); $ht = [int][math]::Round($r.Height) }
          } catch { }
          $out = $out + [pscustomobject]@{ El = $el; Name = [string]$nm; Type = [string]$ct; X = $x; Y = $y; W = $wd; H = $ht }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  return $out
}
function Show-Names([string]$label, $els, [int]$take) {
  $named = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' })
  Beat ('  ' + $label + ': ' + $els.Count + ' element(s), ' + $named.Count + ' with a name, ' + [int]$script:Inf + ' with an unbounded rectangle')
  foreach ($e in ($named | Sort-Object Y, X | Select-Object -First $take)) { Beat ('    [' + ($e.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $e.Name) + ' rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
}
function First-Named($els, [string]$pattern, [string]$typePattern) {
  $h = @($els | Where-Object { $_.Name -and ($_.Name -match $pattern) -and ((-not $typePattern) -or ($_.Type -match $typePattern)) })
  if ($h.Count -eq 0) { return $null }
  return ($h | Sort-Object Y, X)[0]
}
function Try-Press($el) {
  if (-not $el) { return $false }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return $true } catch { }
  return $false
}
function Set-Text($el, [string]$text) {
  if (-not $el) { return $false }
  try { $el.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text); return $true } catch { }
  return $false
}
function Nav([string]$label, [int]$apid) {
  $els = @(Get-Els $apid)
  $n = First-Named $els ('^\s*' + [regex]::Escape($label) + '\s*$') 'Button|ToggleButton'
  if (-not $n) { Beat ('  no button named [' + $label + '] on this window, so that page was NOT TESTED'); return @() }
  Beat ('  the [' + $label + '] button: rect ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H + ', pressed: ' + (Try-Press $n))
  Start-Sleep -Seconds 4
  $page = @(Get-Els $apid)
  $hdr = @($page | Where-Object { $_.Y -eq 40 -and $_.X -eq 285 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat ('  the page header now reads: [' + ($hdr -join ' | ') + ']')
  return $page
}
function Wavs {
  $dirs = @((Join-Path $env:APPDATA 'RYXO AI'), (Join-Path $env:LOCALAPPDATA 'Ryxo-AI'), (Join-Path $env:USERPROFILE 'Music'), (Join-Path $env:USERPROFILE 'Documents'))
  $found = @()
  foreach ($d in $dirs) { if (Test-Path $d) { $found = $found + @(Get-ChildItem $d -Recurse -File -Include '*.wav','*.mp3','*.ogg' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddMinutes(-40) }) } }
  return $found
}

Beat ('A0: RYXO AI ' + $Edition + ' on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$cs = Get-CimInstance Win32_ComputerSystem
Beat ('  ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor ' + $cs.HypervisorPresent + ', memory ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB, screen ' + [AV]::Screen())
$audio = @(Get-CimInstance Win32_SoundDevice -ErrorAction SilentlyContinue)
Beat ('  audio devices on this machine: ' + $audio.Count + ' (' + (($audio | ForEach-Object { $_.Name }) -join ' | ') + ')')
Rec ('edition ' + $Edition + ' audio devices ' + $audio.Count)

Beat 'A1: the package, and the start'
$pre = Join-Path $env:RUNNER_TEMP 'pkg'
$preLaunch = @(Get-ChildItem $pre -Recurse -File -Include 'ryxo-ai.bat','ryxo.bat' -ErrorAction SilentlyContinue)
$root = ''
if ((Test-Path $pre) -and $preLaunch.Count -gt 0) { $root = $pre; Beat ('  the download step already unpacked the package: ' + $pre + ', launcher ' + $preLaunch[0].FullName) }
$sw = [Diagnostics.Stopwatch]::StartNew()
if (-not $root) {
  Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'ai.zip') -UseBasicParsing -TimeoutSec 900
  $sw.Stop()
  $zip = Join-Path $env:RUNNER_TEMP 'ai.zip'
  $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
  Beat ('  downloaded in ' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
  $root = Join-Path $env:RUNNER_TEMP 'ai'
  if (Test-Path $root) { Remove-Item $root -Recurse -Force }
  Expand-Archive -Path $zip -DestinationPath $root -Force
} else { Beat '  the hash of the package was checked by the download step of this job' }
# 11.8 ships its own folder with ryxo-ai.bat and a bundled runtime, so the launcher is looked for by pattern
$bat = @(Get-ChildItem $root -Recurse -File -Include 'ryxo-ai.bat','ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
if ($bat.Count -eq 0) { $bat = @(Get-ChildItem $root -Recurse -File -Filter '*.bat' -ErrorAction SilentlyContinue | Sort-Object FullName) }
foreach ($b in $bat) { Beat ('  launcher found: ' + $b.FullName) }
if ($bat.Count -eq 0) { Beat 'FAILED: the package has no launcher bat, so nothing was started'; exit 0 }
$o = Join-Path $OutDir 'ai-out.txt'; $e = Join-Path $OutDir 'ai-err.txt'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName -RedirectStandardOutput $o -RedirectStandardError $e -PassThru | Out-Null
$t = 0; $up = ''
while ($t -lt 300 -and -not $up) {
  Start-Sleep -Seconds 2
  $t = $t + 2
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $ti = ''
    try { $ti = [string]$p.MainWindowTitle } catch { }
    if ($ti) { $up = $ti; break }
  }
  if (($t % 30) -eq 0) { Beat ('  ' + $t + ' s: java processes ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' }).Count + ', titled windows ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle }).Count + ', this app window [' + $up + ']') }
}
Beat ('  a window was up after ' + $t + ' s: [' + $up + ']')
$up = [bool]$up
if (-not $up) {
  # the launcher starts javaw, which writes nowhere. Run the same class with the console java and keep what it says,
  # and list every window and every java process on the machine, so a startup failure is a message and not a silence.
  Beat '  DIAG: no window, so the same command line is run with the console java and its output kept'
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { Beat ('    java process: pid ' + $p.Id + ' name ' + $p.ProcessName + ' title [' + $p.MainWindowTitle + ']') }
  foreach ($w in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle })) { Beat ('    window: pid ' + $w.Id + ' [' + $w.ProcessName + '] title [' + $w.MainWindowTitle + ']') }
  $dir = $bat[0].DirectoryName
  $jexe = Join-Path $dir 'runtime\bin\java.exe'
  $cp2 = 'ryxo-ai.jar;lib/*'
  if (-not (Test-Path $jexe)) { Beat ('  no bundled console java at ' + $jexe) }
  else {
    Beat ('  running: ' + $jexe + ' -cp "' + $cp2 + '" com.ryxo.ai.ui.Launcher')
    $so2 = Join-Path $OutDir 'diag-out.txt'
    $se2 = Join-Path $OutDir 'diag-err.txt'
    $p2 = Start-Process -FilePath $jexe -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', ('"' + $cp2 + '"'), 'com.ryxo.ai.ui.Launcher') -WorkingDirectory $dir -PassThru -RedirectStandardOutput $so2 -RedirectStandardError $se2
    Start-Sleep -Seconds 45
    Beat ('  the console java exited: ' + $p2.HasExited + $(if ($p2.HasExited) { ', exit code ' + $p2.ExitCode } else { '' }))
    foreach ($f in @(@('out', $so2), @('err', $se2))) {
      if (Test-Path $f[1]) { foreach ($l in @(Get-Content $f[1] -Tail 30)) { Beat ('    diag ' + $f[0] + ': ' + $l) } }
    }
    if (-not $p2.HasExited) { try { $p2.Kill() } catch { } }
  }
  Beat 'FAILED: no window, so nothing further in this job was tested'
  exit 0
}
$apid = 0
foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -and $_.MainWindowTitle -match '(?i)ryxo ai' })) { $apid = [int]$p.Id }
Beat ('  the AI process id: ' + $apid)
$page = @(Get-Els $apid)
$mx = First-Named $page '^maximize$' 'Button'
if ($mx) { Beat ('  maximised: ' + (Try-Press $mx)); Start-Sleep -Seconds 3 }
$null = Shot 'airv-0-start.png'
# the app own log from the start: the boot and stage lines are the start time main asks for
$logDir = Join-Path $env:APPDATA 'RYXO AI\logs'
Beat ('  the log folder: ' + $logDir + ', exists: ' + (Test-Path $logDir))
$lg = Join-Path $logDir 'ryxo-ai.log'
if (Test-Path $lg) {
  Beat ('  ryxo-ai.log, ' + (Get-Item $lg).Length + ' bytes, every line:')
  foreach ($l in @(Get-Content $lg)) { Beat ('    startlog: ' + $l) }
} else { Beat '  no ryxo-ai.log on this build' }
function Status-Bar([int]$apid) {
  return @(Get-Els $apid | Where-Object { $_.Name -and ($_.Name -match '(?i)offline|active model|no model is active|ready\.') } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
}

if ($doRuntime) {
  Beat 'A2: the runtime card on Models, then a real question on Coding'
  $page = Nav 'Models' $apid
  Show-Names 'the Models page' $page 400
  $rtCard = @($page | Where-Object { $_.Name -match '(?i)llama\.cpp runtime' } | ForEach-Object { '[' + ($_.Type -replace 'ControlType\.', '') + '] ' + (Clean-Name $_.Name) + ' rect ' + $_.X + ',' + $_.Y + ' ' + $_.W + 'x' + $_.H })
  Beat ('  lines on Models naming the llama.cpp runtime: ' + $rtCard.Count)
  foreach ($l in $rtCard) { Beat ('    runtime says: ' + $l) }
  $rt = First-Named $page '(?i)^install the llama\.cpp runtime' 'Button'
  if (-not $rt) { $rt = First-Named $page '(?i)install.*runtime' 'Button' }
  if ($rt) {
    Beat ('  the runtime install control: [' + (Clean-Name $rt.Name) + '] rect ' + $rt.X + ',' + $rt.Y + ' ' + $rt.W + 'x' + $rt.H)
    Beat ('  it was pressed: ' + (Try-Press $rt))
    for ($i = 0; $i -lt 60; $i++) {
      Start-Sleep -Seconds 10
      $st = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)runtime|MB|GB|%|install|ready|fail|error' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      if (($i % 3) -eq 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + (($st | Select-Object -First 6) -join ' | ')) }
      if (@($st | Where-Object { $_ -match '(?i)installed|ready' }).Count -gt 0 -and @($st | Where-Object { $_ -match '\d+ %' }).Count -eq 0) { break }
    }
    $null = Shot 'airv-1-runtime-after.png'
    $after = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)runtime' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    Beat ('  what Models says about the runtime after the press, ' + $after.Count + ' line(s):')
    foreach ($l in $after) { Beat ('    models says: ' + $l); Rec ('models ' + $l) }
  } else { Beat '  no control whose name installs the llama.cpp runtime was found on Models, so it was NOT TESTED' }

  # after the install the card offers "Check the runtime files": that is the app's own verification step, and a run
  # that skips it left Coding saying no model was active, so it is pressed here before anything else
  $chk = First-Named @(Get-Els $apid) '(?i)^check the runtime files' 'Button'
  if ($chk) {
    Beat ('  the runtime check control: [' + (Clean-Name $chk.Name) + '] rect ' + $chk.X + ',' + $chk.Y)
    Beat ('  it was pressed: ' + (Try-Press $chk))
    Start-Sleep -Seconds 15
    $ck = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)runtime|verified|missing|ok|fail' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    Beat ('  what the card says after the check, ' + $ck.Count + ' line(s):')
    foreach ($l in $ck) { Beat ('    check says: ' + $l) }
    $null = Shot 'airv-1a-runtime-checked.png'
  } else { Beat '  no [Check the runtime files] control appeared after the install' }

  Beat 'A2b: a runtime is not a model, so the Compact engine is installed and activated as well'
  $page = @(Get-Els $apid)
  $inst = First-Named $page '(?i)^install qwen2\.5-0\.5b' 'Button'
  if ($inst) {
    Beat ('  the model install control: [' + (Clean-Name $inst.Name) + '] rect ' + $inst.X + ',' + $inst.Y)
    Beat ('  it was pressed: ' + (Try-Press $inst))
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Seconds 10
      $st = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)installed|%|MB' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      if (($i % 3) -eq 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + (($st | Select-Object -First 4) -join ' | ')) }
      if (@($st | Where-Object { $_ -match '(?i)installed' }).Count -gt 0) { break }
    }
  } else { Beat '  no button named Install Qwen2.5-0.5B... was found, so no model was installed' }
  $page = @(Get-Els $apid)
  if ($Only -eq 'auto') { Beat '  the activate press is deliberately skipped in this case, to test auto-activation on a fresh install' }
  else {
    $use = First-Named $page '(?i)^use this engine' 'Button'
    if ($use) { Beat ('  the activate control: [' + (Clean-Name $use.Name) + '], pressed: ' + (Try-Press $use)); Start-Sleep -Seconds 10 }
    else { Beat '  no Use this engine control was found' }
  }
  $null = Shot 'airv-1b-model-active.png'
  # the three readings that decide whether activation recorded anything, or only looked like it did
  function Models-Log([string]$when) {
    $lg2 = Join-Path $env:APPDATA 'RYXO AI\logs\ryxo-ai.log'
    Beat ('  the [models] log lines ' + $when + ':')
    if (Test-Path $lg2) {
      $ml = @(Get-Content $lg2 | Where-Object { $_ -match '\[models\]' })
      Beat ('    [models] lines in the whole log: ' + $ml.Count)
      foreach ($l in $ml) { Beat ('    modelslog: ' + $l) }
    } else { Beat '    no ryxo-ai.log to read' }
  }
  Models-Log 'after the model install, before any activate press'
  Beat 'A2c: what activation actually recorded'
  $state = Join-Path $env:APPDATA 'RYXO AI\models\.state.json'
  Beat ('  ' + $state + ' exists: ' + (Test-Path $state))
  if (Test-Path $state) {
    $raw = ''
    try { $raw = Get-Content $state -Raw } catch { $raw = 'could not be read: ' + $_.Exception.Message }
    Beat ('  the whole file, ' + $raw.Length + ' characters:')
    foreach ($l in ($raw -split "`n")) { Beat ('    state: ' + $l.TrimEnd()) }
  }
  Models-Log 'after the activate press'
  $cardState = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)installed|active|error|missing|size|bytes|refus' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
  Beat '  the two lines that used to disagree, read at the same moment:'
  foreach ($l in @(Status-Bar $apid)) { Beat ('    status or page line: ' + $l) }
  Beat ('  the card state lines right after the activate press, ' + $cardState.Count + ' distinct:')
  foreach ($l in $cardState) { Beat ('    card: ' + $l) }
  $mdir = Join-Path $env:APPDATA 'RYXO AI\models'
  Beat ('  the models folder: ' + $mdir + ', exists: ' + (Test-Path $mdir))
  if (Test-Path $mdir) {
    foreach ($d in @(Get-ChildItem $mdir -Directory -ErrorAction SilentlyContinue)) {
      Beat ('    model folder: ' + $d.Name)
      foreach ($f in @(Get-ChildItem $d.FullName -File -Recurse -ErrorAction SilentlyContinue)) { Beat ('      file: ' + $f.Name + ' ' + $f.Length + ' bytes') }
    }
  }
  $page = Nav 'Coding' $apid
  Show-Names 'the Coding page' $page 400
  $q = $null
  foreach ($cand in @($page | Where-Object { $_.Type -match 'Edit|Document' })) { if (Set-Text $cand "Write a Python function that returns the sum of two numbers.") { $q = $cand; break } }
  Beat ('  a question field took the text: ' + [bool]$q)
  $ask = First-Named $page '(?i)^explain$|^ask$|^send$|^run$' 'Button'
  if ($ask) {
    Beat ('  the action control: [' + (Clean-Name $ask.Name) + '] rect ' + $ask.X + ',' + $ask.Y)
    Beat ('  it was pressed: ' + (Try-Press $ask))
    Start-Sleep -Seconds 20
    for ($i = 0; $i -lt 24; $i++) {
      Start-Sleep -Seconds 10
      $ans = @(Get-Els $apid | Where-Object { $_.Name -and $_.Name.Length -gt 30 -and $_.Name -match '(?i)def |return|python|runtime|model|error|cannot' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      if ($ans.Count -gt 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] answer-shaped lines: ' + $ans.Count) ; foreach ($a in $ans) { Beat ('      answer: ' + $a) } }
      if (@($ans | Where-Object { $_ -match '(?i)def |return' }).Count -gt 0) { break }
    }
    $null = Shot 'airv-2-coding-answer.png'
    $final = @(Get-Els $apid | Where-Object { $_.Name -and $_.Name.Length -gt 25 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
    Beat ('  the Coding page lines at the end, ' + $final.Count + ' distinct:')
    foreach ($l in $final) { Beat ('    coding says: ' + $l); Rec ('coding ' + $l) }
  } else { Beat '  no action button (Explain/Ask/Send) was found by name, so the question was NOT TESTED' }
}

if ($doVoice) {
  Beat 'B1: the voice page, the speech runtime, Kareem, and the two test sentences'
  $page = Nav 'Voice' $apid
  Show-Names 'the Voice page' $page 400
  # the speech runtime first, if the page is offering it
  $rt2 = First-Named $page '(?i)^install the speech runtime$' 'Button'
  if ($rt2) {
    Beat ('  the speech runtime control: [' + (Clean-Name $rt2.Name) + '] rect ' + $rt2.X + ',' + $rt2.Y)
    Beat ('  it was pressed: ' + (Try-Press $rt2))
    for ($i = 0; $i -lt 60; $i++) {
      Start-Sleep -Seconds 10
      $st = @(Get-Els $apid | Where-Object { $_.Name -match '(?i)runtime|MB|GB|%|installed|ready|fail' } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      if (($i % 3) -eq 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] ' + (($st | Select-Object -First 5) -join ' | ')) }
      if (@($st | Where-Object { $_ -match '(?i)installed|ready' }).Count -gt 0 -and @($st | Where-Object { $_ -match '\d+ %' }).Count -eq 0) { break }
    }
    $null = Shot 'airv-3-runtime.png'
  } else { Beat '  no Install the speech runtime control on the page, so either it is already installed or the page does not offer it' }

  # the Kareem row: download it if the row still offers a download, then use it
  $page = @(Get-Els $apid)
  $dl = First-Named $page '(?i)^kareem download the voice' 'Button'
  if ($dl) {
    Beat ('  the Kareem row, download: [' + (Clean-Name $dl.Name) + '] rect ' + $dl.X + ',' + $dl.Y)
    Beat ('  it was pressed: ' + (Try-Press $dl))
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Seconds 10
      $page = @(Get-Els $apid)
      if (First-Named $page '(?i)^kareem use this voice' 'Button') { Beat ('  the Kareem row now offers Use this voice after ' + (($i + 1) * 10) + ' s'); break }
      if (($i % 3) -eq 0) { Beat ('    [' + (Get-Date -Format 'HH:mm:ss') + '] waiting for the Kareem row to finish downloading') }
    }
  }
  $page = @(Get-Els $apid)
  $use = First-Named $page '(?i)^kareem use this voice' 'Button'
  if ($use) { Beat ('  the Kareem row, use: [' + (Clean-Name $use.Name) + '] rect ' + $use.X + ',' + $use.Y + ', pressed: ' + (Try-Press $use)); Start-Sleep -Seconds 5 }
  else { Beat '  no [Kareem Use this voice] control was found, so the voice may not be selected' }
  $null = Shot 'airv-4-voice-picked.png'

  foreach ($pair in @(@('arabic', 'Say a test sentence in Arabic'), @('english', 'Say a test sentence in English'))) {
    $lang = $pair[0]; $name = $pair[1]
    $page = @(Get-Els $apid)
    $say = First-Named $page ('(?i)^' + [regex]::Escape($name) + '$') 'Button'
    if ($say) {
      Beat ('  ' + $lang + ': the control [' + (Clean-Name $say.Name) + '] rect ' + $say.X + ',' + $say.Y)
      Beat ('  ' + $lang + ': it was pressed: ' + (Try-Press $say))
      Start-Sleep -Seconds 25
      $null = Shot ('airv-5-' + $lang + '.png')
      $w = @(Wavs)
      Beat ('  ' + $lang + ': audio files written in the last 40 minutes: ' + $w.Count)
      foreach ($f in $w) { Beat ('    audio ' + $f.FullName + ' ' + $f.Length + ' bytes, sha256 ' + (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()); Rec ('audio ' + $lang + ' ' + $f.FullName + ' ' + $f.Length) }
      $said = @(Get-Els $apid | Where-Object { $_.Name -and $_.Name.Length -gt 20 } | ForEach-Object { Clean-Name $_.Name } | Select-Object -Unique)
      Beat ('  ' + $lang + ': the page lines after the press, ' + $said.Count + ' distinct:')
      foreach ($l in $said) { Beat ('    says: ' + $l); Rec ($lang + ' says ' + $l) }
    } else {
      Beat ('  ' + $lang + ': no control named [' + $name + '] was found, so that sentence was NOT TESTED')
    }
  }
  $log = Join-Path $env:APPDATA 'RYXO AI'
  $lines = @()
  if (Test-Path $log) { $lines = @(Get-ChildItem $log -Recurse -File -Include '*.log' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Tail 400 } | Where-Object { $_ -match '(?i)voice|speak|spoke|audio|tts|wav' }) }
  Beat ('  app log lines naming voice, speech or audio: ' + $lines.Count)
  foreach ($l in ($lines | Select-Object -Last 25)) { Beat ('    log: ' + $l) }
}

Beat 'A9: the record'
foreach ($l in @(Get-Content $Rec -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
Beat 'done'
