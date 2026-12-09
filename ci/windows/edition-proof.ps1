<#
One edition of the same package, end to end on a fresh machine state: installed with the network blocked, launched from
the Start menu entry, uninstalled through the Add or remove path with the app running, then installed again. Same shape
of readings as the Lite proof: exit codes, the package's own log lines, the disk, the process list, a screenshot.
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
  $printed = 0
  while ($i -lt $lines.Count -and $printed -lt 200) {
    Beat ('    ' + $lines[$i]); $i = $i + 1; $printed = $printed + 1
  }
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
$startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'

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
  Beat ('  ' + $label + ':')
  $j = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
  $w = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(wscript|cscript)\.exe$' -and $_.CommandLine -match 'launch-hidden' })
  Beat ('    java or javaw: ' + $j.Count + ' (' + (($j | ForEach-Object { $_.Id }) -join ', ') + '); wscript running launch-hidden.vbs: ' + $w.Count + ' (' + (($w | ForEach-Object { $_.ProcessId }) -join ', ') + ')')
  if (Test-Path $pidFile) { Beat ('    desktop-layer.pid: ' + ((Get-Content $pidFile) -join ' ')) }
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

Beat ('0: the state before ' + $Edition + ' is installed')
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path $setup))
if (Test-Path $setup) { Beat ('  Setup.cmd bytes: ' + (Get-Item $setup).Length + ', sha256 ' + (Get-FileHash $setup -Algorithm SHA256).Hash.ToLower()) }
Beat ('  install folder present before this edition: ' + (Test-Path $appDir))
if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt before: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }
Beat ('  add or remove entry before: ' + [bool](Uninstall-Entry) + '; shortcut before: ' + (Test-Path $lnk) + '; wallpaper before: ' + (Wallpaper))

$o = Join-Path $OutDir ('install-' + $Edition + '-output.txt')
$e = Join-Path $OutDir ('install-' + $Edition + '-error.txt')
$blocked = $false
try {
  Beat ('1: blocking all outbound traffic, then Setup.cmd /install ' + $Edition + ' /quiet')
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Block -ErrorAction Stop
  $blocked = $true
  Start-Sleep -Seconds 2
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
  $done = $p.WaitForExit(300000)
  $code = 'still running'
  if ($done) { $code = $p.ExitCode }
  Beat ('  the install exited: ' + $done + ', exit code ' + $code)
  if (-not $done) { & taskkill /T /F /PID $p.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
} finally {
  Beat '2: restoring the network'
  Set-NetFirewallProfile -Profile Domain, Public, Private -DefaultOutboundAction Allow -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  $ok = $false
  try { $null = Invoke-WebRequest -Uri 'https://api.github.com/zen' -TimeoutSec 12 -UseBasicParsing; $ok = $true } catch { }
  Beat ('  the block was on for the install: ' + $blocked + '; the network is back: ' + $ok)
}
Show-Text $o 'what the install printed, verbatim'
Show-Text $e 'its error stream, verbatim'

Beat '3: what landed'
Beat ('  install folder present: ' + (Test-Path $appDir) + '; Ryxo.cmd present: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
if (Test-Path $appDir) { Beat ('  files under it: ' + @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count) }
if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }
if (Test-Path $lnk) {
  $sh = New-Object -ComObject WScript.Shell
  $sc = $sh.CreateShortcut($lnk)
  Beat ('  shortcut target: ' + $sc.TargetPath + ', working directory: ' + $sc.WorkingDirectory)
}
$u = Uninstall-Entry
if ($u) { Beat ('  DisplayName: ' + $u.DisplayName + '; UninstallString: ' + $u.UninstallString) } else { Beat '  no add or remove entry' }
Beat ('  Run value: [' + [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Ryxo + ']')
Beat ('  the fixed-name uninstall copy is there: ' + (Test-Path (Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd')))

Beat '4: launching it from the Start menu entry'
if (-not (Test-Path $lnk)) { Beat '  no shortcut, so the launch is not available'; Beat 'done'; exit 0 }
$lp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the shortcut, pid ' + $lp.Id)
$win = Wait-Javaw 60
if ($win) { Beat ('  a java window: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName) } else { Beat '  no java window within 60 s' }
Start-Sleep -Seconds 6
Snapshot '  the processes with the app up'
Beat ('  wallpaper while it runs: ' + (Wallpaper))
if (Test-Path $appLog) {
  Beat ('  the app own log, last 25 lines:')
  Get-Content $appLog -Tail 25 | ForEach-Object { Beat ('    ' + $_) }
} else { Beat ('  no app log at ' + $appLog) }
Shot 'running.png'

Beat '5: uninstalling through the Add or remove path, with the app running'
$u = Uninstall-Entry
if ($u) {
  $us = [string]$u.UninstallString
  Beat ('  command: ' + $us)
  $uo = Join-Path $OutDir ('uninstall-' + $Edition + '-output.txt')
  $ue = Join-Path $OutDir ('uninstall-' + $Edition + '-error.txt')
  $t0 = Get-Date
  $up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $us) -WorkingDirectory $env:USERPROFILE -RedirectStandardOutput $uo -RedirectStandardError $ue -PassThru -NoNewWindow
  $udone = $up.WaitForExit(300000)
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  $ucode = 'still running'
  if ($udone) { $ucode = $up.ExitCode }
  Beat ('  the uninstall exited: ' + $udone + ' after ' + $secs + ' s, exit code ' + $ucode)
  if (-not $udone) { & taskkill /T /F /PID $up.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
  Show-Text $uo 'what it printed, verbatim'
  Show-Text $ue 'its error stream, verbatim'
  $raw = ''
  if (Test-Path $uo) { $raw = [string](Get-Content $uo -Raw) }
  Beat ('  "trying again" printed: ' + ([regex]::Matches($raw, 'trying again')).Count + ' times')
  Beat ('  "stopped the running copy" printed: ' + ([regex]::Matches($raw, 'stopped the running copy')).Count + ' times')
  $waited = 0
  while ((Test-Path $appDir) -and ($waited -lt 60)) { Start-Sleep -Seconds 1; $waited = $waited + 1 }
  Beat ('  the install folder was gone ' + $waited + ' s after it returned: ' + (-not (Test-Path $appDir)))
} else { Beat '  no UninstallString to run' }

Beat '6: what the uninstall left'
Beat ('  install folder gone: ' + (-not (Test-Path $appDir)))
if (Test-Path $appDir) { Beat ('    it still holds ' + @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count + ' files') }
Beat ('  start menu shortcut gone: ' + (-not (Test-Path $lnk)))
Beat ('  add or remove entry gone: ' + (-not (Uninstall-Entry)))
$runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run value gone: ' + (-not ($runEnd.PSObject.Properties.Name -contains 'Ryxo')) + ', value now: [' + [string]$runEnd.Ryxo + ']')
$su = @(Get-ChildItem $startup -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Ryxo' })
Beat ('  Startup entry gone: ' + ($su.Count -eq 0))
Beat ('  wallpaper now: ' + (Wallpaper))
Snapshot '  the processes after the uninstall'
$copy = Join-Path $env:APPDATA 'Ryxo\ryxo-uninstall.cmd'
$cw = 0
while ((Test-Path $copy) -and ($cw -lt 20)) { Start-Sleep -Seconds 1; $cw = $cw + 1 }
Beat ('  the fixed-name uninstall copy gone after ' + $cw + ' s of waiting: ' + (-not (Test-Path $copy)))
Shot 'after-uninstall.png'

Beat '7: installing the same edition again'
$o2 = Join-Path $OutDir ('reinstall-' + $Edition + '-output.txt')
$e2 = Join-Path $OutDir ('reinstall-' + $Edition + '-error.txt')
$p2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $o2 -RedirectStandardError $e2 -PassThru -NoNewWindow
$d2 = $p2.WaitForExit(300000)
$c2 = 'still running'
if ($d2) { $c2 = $p2.ExitCode }
Beat ('  the second install exited: ' + $d2 + ', exit code ' + $c2)
if (-not $d2) { & taskkill /T /F /PID $p2.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
Show-Text $o2 'what the second install printed, verbatim'
Show-Text $e2 'its error stream, verbatim'
Beat ('  Ryxo.cmd is back: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
if (Test-Path (Join-Path $appDir 'installed-edition.txt')) { Beat ('  installed-edition.txt now: ' + ((Get-Content (Join-Path $appDir 'installed-edition.txt')) -join ' ')) }
Beat 'done'
exit 0
