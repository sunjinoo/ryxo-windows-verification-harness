<#
One edition of the same package, through every removal method the Lite proof uses: installed with the network blocked,
launched from the Start menu entry, removed four ways (the working copy alone, a launcher in %TEMP%, the Add or remove
path, and a second uninstall from the package) with the app running at the moment of each removal, then installed again.
Every line is a reading: an exit code, the package's own log, the disk, the registry, the process list, a screenshot.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$Edition,
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-' + $Edition + '.txt')

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] [' + $Edition + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir ($Edition + '-' + $name)
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p)
}

function Show-Text([string]$path, [string]$label) {
  if (-not (Test-Path $path)) { Beat ('  ' + $label + ': no file at ' + $path); return }
  $raw = [string](Get-Content $path -Raw)
  $clean = $raw -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
  $lines = @($clean -split '\r?\n')
  Beat ('  ' + $label + ' (' + $lines.Count + ' lines):')
  $i = 0
  while ($i -lt $lines.Count -and $i -lt 120) { Beat ('    ' + $lines[$i]); $i = $i + 1 }
  if ($i -lt $lines.Count) {
    Beat ('    ... stopped at line ' + $i + ' of ' + $lines.Count + '; the last 30 are:')
    $start = $lines.Count - 30
    if ($start -lt 0) { $start = 0 }
    for ($k = $start; $k -lt $lines.Count; $k++) { Beat ('    ' + $lines[$k]) }
  }
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$pidFile = Join-Path $env:APPDATA 'Ryxo\desktop-layer.pid'
$appLog = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
$setup = Join-Path $Root 'Setup.cmd'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$copy = Join-Path $cfg 'ryxo-uninstall.cmd'
$startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
$tmpLauncher = Join-Path $env:TEMP 'ryxo-uninstall-launcher.cmd'
$script:methods = @()

function Uninstall-Entry {
  $p = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Ryxo'
  if (-not (Test-Path $p)) { return $null }
  return Get-ItemProperty $p -ErrorAction SilentlyContinue
}

function Wallpaper {
  $k = Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue
  return [string]$k.WallPaper
}

function Wait-Javaw([int]$seconds) {
  for ($i = 0; $i -lt [int]($seconds / 2); $i++) {
    $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 })
    if ($p.Count -gt 0) { return $p[0] }
    Start-Sleep -Seconds 2
  }
  return $null
}

function Snapshot([string]$label) {
  $j = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  $w = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(wscript|cscript)\.exe$' -and $_.CommandLine -match 'launch-hidden' })
  Beat ('  ' + $label + ': java or javaw ' + $j.Count + ' (' + (($j | ForEach-Object { $_.Id }) -join ', ') + '), wscript running launch-hidden.vbs ' + $w.Count + ' (' + (($w | ForEach-Object { $_.ProcessId }) -join ', ') + ')')
}

function Install-Package([string]$label) {
  $script:n = $script:n + 1
  $o = Join-Path $OutDir ('install-' + $Edition + '-' + $script:n + '-output.txt')
  $e = Join-Path $OutDir ('install-' + $Edition + '-' + $script:n + '-error.txt')
  Beat ($label)
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(300000)
  $code = 'still running'
  if ($done) { $code = $p.ExitCode }
  Beat ('  install ' + $script:n + ' exited: ' + $done + ', exit code ' + $code)
  if (-not $done) { & taskkill /T /F /PID $p.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
  Show-Text $e ('install ' + $script:n + ' error stream, verbatim')
  Beat ('  [8/8] lines from that install:')
  if (Test-Path $o) {
    $lines = @(Get-Content $o -ErrorAction SilentlyContinue)
    $idx = 0
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '\[8/8\]') { $idx = $i; break } }
    for ($i = $idx; $i -lt [math]::Min($idx + 8, $lines.Count); $i++) { Beat ('    ' + ($lines[$i] -replace "$([char]27)\[[0-9;]*[A-Za-z]", '')) }
  }
  Beat ('  Ryxo.cmd in the install folder: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')) + '; the working copy beside the settings: ' + (Test-Path $copy))
  if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }
  return $code
}

function Start-App([string]$label) {
  Beat ($label)
  if (-not (Test-Path $lnk)) { Beat '  no start menu shortcut, so the app cannot be started'; return $false }
  $lp = Start-Process -FilePath $lnk -PassThru
  Beat ('  started the Start menu shortcut, pid ' + $lp.Id)
  $win = Wait-Javaw 60
  if ($win) { Beat ('  a java window: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName) } else { Beat '  no java window within 60 s' }
  Start-Sleep -Seconds 5
  Snapshot '  with the app up'
  Beat ('  wallpaper while it runs: ' + (Wallpaper))
  $j = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  $w = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(wscript|cscript)\.exe$' -and $_.CommandLine -match 'launch-hidden' })
  Beat ('  app is up with javaw and the launcher script both live: ' + (($j.Count -gt 0) -and ($w.Count -gt 0)))
  return (($j.Count -gt 0) -and ($w.Count -gt 0))
}

function Run-Removal([string]$label, [string]$cmdline, [string]$stem) {
  Beat ($label)
  Beat ('  command: ' + $cmdline)
  Snapshot '  before it starts'
  $o = Join-Path $OutDir ($stem + '-output.txt')
  $e = Join-Path $OutDir ($stem + '-error.txt')
  $t0 = Get-Date
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $cmdline) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(300000)
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  $code = 'still running'
  if ($done) { $code = $p.ExitCode }
  Beat ('  it exited: ' + $done + ' after ' + $secs + ' s, exit code ' + $code)
  if (-not $done) { & taskkill /T /F /PID $p.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
  Show-Text $o 'what it printed, verbatim'
  Show-Text $e 'its error stream, verbatim'
  $raw = ''
  if (Test-Path $o) { $raw = [string](Get-Content $o -Raw) }
  Beat ('  "stopped the running copy" printed ' + ([regex]::Matches($raw, 'stopped the running copy')).Count + ' times; "trying again" printed ' + ([regex]::Matches($raw, 'trying again')).Count + ' times')
  $waited = 0
  while ((Test-Path $appDir) -and ($waited -lt 60)) { Start-Sleep -Seconds 1; $waited = $waited + 1 }
  Beat ('  the install folder was gone ' + $waited + ' s after it returned: ' + (-not (Test-Path $appDir)))
  $script:methods += ($stem + ': exit code ' + $code + ', ' + $secs + ' s')
  return $code
}

function Read-Leftovers([string]$label) {
  Beat ($label)
  Beat ('  install folder gone: ' + (-not (Test-Path $appDir)))
  Beat ('  start menu shortcut gone: ' + (-not (Test-Path $lnk)))
  Beat ('  add or remove entry gone: ' + (-not (Uninstall-Entry)))
  $runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
  Beat ('  Run value gone: ' + (-not ($runEnd.PSObject.Properties.Name -contains 'Ryxo')) + ', value now: [' + [string]$runEnd.Ryxo + ']')
  $su = @(Get-ChildItem $startup -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
  Beat ('  Startup entry gone: ' + ($su.Count -eq 0))
  Beat ('  wallpaper now: ' + (Wallpaper))
  Beat ('  settings folder kept [' + $cfg + ']: ' + (Test-Path $cfg))
  $cw = 0
  while ((Test-Path $copy) -and ($cw -lt 20)) { Start-Sleep -Seconds 1; $cw = $cw + 1 }
  Beat ('  the working copy gone after ' + $cw + ' s of waiting: ' + (-not (Test-Path $copy)))
  Beat ('  the temp launcher is there: ' + (Test-Path $tmpLauncher))
  Snapshot '  after the removal'
}

Beat 'M: the machine, read from it'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
Beat ('  registry ProductName: ' + $k.ProductName)
Beat ('  DisplayVersion: ' + $k.DisplayVersion + '; CurrentBuild: ' + $k.CurrentBuild + '; UBR: ' + $k.UBR + '; EditionID: ' + $k.EditionID)
$osM = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
Beat ('  Win32_OperatingSystem: ' + $osM.Caption + ', version ' + $osM.Version + ', build ' + $osM.BuildNumber)
Beat ('  session: this process session id ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
$sc = @([System.Windows.Forms.Screen]::AllScreens)
Beat ('  monitors: ' + $sc.Count + ' (' + (($sc | ForEach-Object { $_.DeviceName + ' ' + $_.Bounds.Width + 'x' + $_.Bounds.Height }) -join ', ') + ')')
$vcs = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
Beat ('  video controllers: ' + $vcs.Count + ' (' + (($vcs | ForEach-Object { $_.Name }) -join '; ') + '); a real GPU: ' + (($vcs | Where-Object { $_.Name -notmatch 'Basic|Hyper-V|Remote|Standard' }).Count -gt 0))

$script:n = 0
Beat ('0: the state before ' + $Edition + ' is installed')
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path $setup))
if (Test-Path $setup) { Beat ('  Setup.cmd bytes: ' + (Get-Item $setup).Length + ', sha256 ' + (Get-FileHash $setup -Algorithm SHA256).Hash.ToLower()) }
Beat ('  install folder present: ' + (Test-Path $appDir))
if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt before: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }
Beat ('  add or remove entry before: ' + [bool](Uninstall-Entry) + '; wallpaper before: ' + (Wallpaper))

$blocked = $false
try {
  Beat '1: blocking all outbound traffic, then the first install'
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Block -ErrorAction Stop
  $blocked = $true
  Start-Sleep -Seconds 2
  $ok = $false
  try { $null = Invoke-WebRequest -Uri 'https://api.github.com/zen' -TimeoutSec 12 -UseBasicParsing; $ok = $true } catch { }
  Beat ('  with the block on, github reachable: ' + $ok + ' (this has to be False for the install to prove anything)')
  $i1 = Install-Package ('  Setup.cmd /install ' + $Edition + ' /quiet, network blocked')
} finally {
  Beat '2: restoring the network'
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Allow -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  $back = $false
  try { $null = Invoke-WebRequest -Uri 'https://api.github.com/zen' -TimeoutSec 12 -UseBasicParsing; $back = $true } catch { }
  Beat ('  the block was on for the install: ' + $blocked + '; the network is back: ' + $back)
}

Beat '3: what landed'
Beat ('  files under the install folder: ' + @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count)
if (Test-Path $lnk) {
  $sh = New-Object -ComObject WScript.Shell
  $sc2 = $sh.CreateShortcut($lnk)
  Beat ('  shortcut target: ' + $sc2.TargetPath + ', working directory: ' + $sc2.WorkingDirectory)
}
$u = Uninstall-Entry
if ($u) { Beat ('  DisplayName: ' + $u.DisplayName + '; UninstallString: ' + $u.UninstallString) } else { Beat '  no add or remove entry' }
Beat ('  Run value: [' + [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Ryxo + ']')

Beat '4: removal 1 of 4, the working copy beside the settings run on its own, with the app running'
if (Start-App '  starting the app from the Start menu entry') {
  $r1 = Run-Removal '  the copy alone, /uninstall /quiet /from-copy' ('"' + $copy + '" /uninstall /quiet /from-copy') ('removal1-copy-alone-' + $Edition)
  Read-Leftovers '  what removal 1 left behind'
} else { Beat '  the app did not come up, so removal 1 was not attempted' }

Beat '5: removal 2 of 4, a launcher copied into TEMP, with the app running'
if ((Install-Package '  installing again from the package') -eq 0) {
  if (Start-App '  starting the app again') {
    $outside = Join-Path $env:TEMP ('setup-outside-' + $Edition + '.cmd')
    Copy-Item (Join-Path $appDir 'Setup.cmd') $outside -Force
    Beat ('  copied the installed Setup.cmd to ' + $outside + ', ' + (Get-Item $outside).Length + ' bytes')
    $r2 = Run-Removal '  the launcher in TEMP, /uninstall /quiet' ('"' + $outside + '" /uninstall /quiet') ('removal2-temp-launcher-' + $Edition)
    Read-Leftovers '  what removal 2 left behind'
    Remove-Item $outside -Force -ErrorAction SilentlyContinue
  } else { Beat '  the app did not come up, so removal 2 was not attempted' }
} else { Beat '  the install did not return 0, so removal 2 was not attempted' }

Beat '6: removal 3 of 4, the Add or remove path, with the app running'
if ((Install-Package '  installing again from the package') -eq 0) {
  if (Start-App '  starting the app again') {
    $u = Uninstall-Entry
    if ($u) {
      $us = [string]$u.UninstallString
      Beat ('  the UninstallString, which is what Add or remove programs runs: ' + $us)
      $r3 = Run-Removal '  the Add or remove path' $us ('removal3-add-or-remove-' + $Edition)
      Shot 'after-removal-3.png'
      Read-Leftovers '  what removal 3 left behind'
    } else { Beat '  no add or remove entry to run' }
  } else { Beat '  the app did not come up, so removal 3 was not attempted' }
} else { Beat '  the install did not return 0, so removal 3 was not attempted' }

Beat '7: removal 4 of 4, the package launcher, a second uninstall with nothing installed'
if (Test-Path $setup) {
  $r4 = Run-Removal '  the package launcher, second uninstall' ('"' + $setup + '" /uninstall /quiet') ('removal4-second-' + $Edition)
  Read-Leftovers '  what the second uninstall left behind'
} else { Beat ('  no Setup.cmd in the package at ' + $setup) }

Beat '8: installing the same edition again, to show the round repeats'
$i9 = Install-Package '  installing from the package again'
Beat ('  Ryxo.cmd is back: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt now: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }

Beat '9: the four removal methods, side by side'
foreach ($m in $script:methods) { Beat ('  ' + $m) }
Beat 'done'
exit 0
