<#
The installer, driven by input, and then its own uninstall.

Nothing here trusts what the installer says about itself. Every line printed below is a reading taken from the machine
after it ran: the folder, the shortcut, the registry entry, the wallpaper, the processes.
#>
param(
  [Parameter(Mandatory = $true)][string]$Url,
  [Parameter(Mandatory = $true)][string]$Sha256,
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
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

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$settings = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
$pidFile = Join-Path $env:APPDATA 'Ryxo\desktop-layer.pid'
$instLog = Join-Path $env:LOCALAPPDATA 'Ryxo-install.log'

Beat '0: before anything runs'
Beat ('  install folder [' + $appDir + '] exists: ' + (Test-Path $appDir))
Beat ('  start menu shortcut [' + $lnk + '] exists: ' + (Test-Path $lnk))
Beat ('  add or remove entry exists: ' + [bool](Uninstall-Entry))
Beat ('  wallpaper: ' + (Reg-Wallpaper))
$runBefore = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo: ' + [bool]($runBefore.PSObject.Properties.Name -contains 'Ryxo'))

$ProgressPreference = 'SilentlyContinue'
$inst = Join-Path $env:RUNNER_TEMP 'installer.cmd'
Invoke-WebRequest -Uri $Url -OutFile $inst -MaximumRetryCount 3
$h = (Get-FileHash $inst -Algorithm SHA256).Hash.ToLower()
Beat ('1: installer downloaded: bytes ' + (Get-Item $inst).Length + ', sha256 ' + $h)
Beat ('  matches the hash we were given: ' + ($h -eq $Sha256.ToLower()))

$in = Join-Path $env:RUNNER_TEMP 'answers.txt'
Set-Content -Path $in -Value @('1', 'Y', 'Y') -Encoding ASCII
$o = Join-Path $OutDir 'installer-output.txt'
$e = Join-Path $OutDir 'installer-error.txt'
Beat '2: running installer.cmd, typing 1 for Lite, then Y to start it now'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $inst + '"')) -RedirectStandardInput $in -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -NoNewWindow
$done = $p.WaitForExit(900000)
Beat ('  the installer exited on its own: ' + $done + ', exit code ' + $(if ($done) { $p.ExitCode } else { 'still running' }))
Show-Text $o 'what the installer printed, verbatim'
Show-Text $e 'its error stream, verbatim'

Beat '3: what landed in the install folder'
Beat ('  install folder exists: ' + (Test-Path $appDir))
if (Test-Path $appDir) {
  $files = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
  Beat ('  files under it: ' + $files.Count)
  Get-ChildItem $appDir -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.PSIsContainer) { Beat ('    ' + $_.Name + '\') } else { Beat ('    ' + $_.Name + ' (' + $_.Length + ' bytes)') }
  }
  Beat ('  Ryxo.cmd present: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
  Beat ('  installer.cmd copied into the folder: ' + (Test-Path (Join-Path $appDir 'installer.cmd')))
  $ed = Join-Path $appDir 'installed-edition.txt'
  if (Test-Path $ed) { Beat ('  installed-edition.txt: ' + ((Get-Content $ed) -join ' ')) }
}

Beat '4: the start menu entry'
Beat ('  shortcut exists: ' + (Test-Path $lnk))
if (Test-Path $lnk) {
  $sh = New-Object -ComObject WScript.Shell
  $sc = $sh.CreateShortcut($lnk)
  Beat ('    target: ' + $sc.TargetPath)
  Beat ('    arguments: ' + $sc.Arguments)
  Beat ('    working directory: ' + $sc.WorkingDirectory)
  Beat ('    icon: ' + $sc.IconLocation)
}

Beat '5: the add or remove entry'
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
Beat '  every uninstall entry whose display name mentions Ryxo:'
Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue | ForEach-Object {
  $x = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  if ($x.DisplayName -like '*Ryxo*') { Beat ('    ' + $_.PSChildName + ': ' + $x.DisplayName + ' | ' + $x.UninstallString) }
}
$runAfter = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo: ' + [bool]($runAfter.PSObject.Properties.Name -contains 'Ryxo'))

Beat '6: the app the installer started'
$win = $null
for ($i = 0; $i -lt 30; $i++) {
  $win = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like 'Ryxo*' } | Select-Object -First 1
  if ($win) { break }
  Start-Sleep -Seconds 2
}
if ($win) { Beat ('  window: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName) } else { Beat '  no Ryxo window appeared within 60 s' }
if (Test-Path $pidFile) { Beat ('  desktop-layer.pid: ' + ((Get-Content $pidFile) -join ' ')) } else { Beat '  desktop-layer.pid: not present' }
Beat ('  wallpaper while it runs: ' + (Reg-Wallpaper))
$console = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'hosted-compute-agent*' } | Select-Object -First 1
if ($console) { $null = [W.U]::ShowWindow($console.MainWindowHandle, 6); Beat '  runner console minimised for the shot' }
Start-Sleep -Seconds 2
Shot 'installed-running.png'

Beat '7: running the uninstall the way Add or remove programs does'
if ($u) {
  $us = [string]$u.UninstallString
  Beat ('  command: ' + $us)
  $uout = Join-Path $OutDir 'uninstall-output.txt'
  $uerr = Join-Path $OutDir 'uninstall-error.txt'
  $uin = Join-Path $env:RUNNER_TEMP 'uninstall-answers.txt'
  Set-Content -Path $uin -Value @('Y') -Encoding ASCII
  $up = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $us) -RedirectStandardInput $uin -RedirectStandardOutput $uout -RedirectStandardError $uerr -PassThru -NoNewWindow
  $udone = $up.WaitForExit(300000)
  Beat ('  the uninstall launcher exited: ' + $udone + ', exit code ' + $(if ($udone) { $up.ExitCode } else { 'still running' }))
  Show-Text $uout 'what the uninstall printed, verbatim'
  Show-Text $uerr 'its error stream, verbatim'
} else {
  Beat '  no UninstallString to run'
}

Beat '8: what the uninstall left behind'
$settled = $false
for ($i = 0; $i -lt 60; $i++) {
  if ((-not (Test-Path $appDir)) -and (-not (Test-Path $lnk)) -and (-not (Uninstall-Entry))) { $settled = $true; break }
  Start-Sleep -Seconds 3
}
Beat ('  install folder gone: ' + (-not (Test-Path $appDir)))
Beat ('  start menu shortcut gone: ' + (-not (Test-Path $lnk)))
Beat ('  add or remove entry gone: ' + (-not (Uninstall-Entry)))
$runEnd = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
Beat ('  Run key entry named Ryxo gone: ' + (-not ($runEnd.PSObject.Properties.Name -contains 'Ryxo')))
Beat ('  settings kept [' + $settings + ']: ' + (Test-Path $settings))
Beat ('  wallpaper now: ' + (Reg-Wallpaper))
$alive = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' })
Beat ('  java processes still running: ' + $alive.Count)
if (Test-Path $instLog) {
  Beat ('  install log [' + $instLog + '], last 20 lines:')
  Get-Content $instLog -Tail 20 | ForEach-Object { Beat ('    ' + $_) }
} else {
  Beat ('  no install log at ' + $instLog)
}
Beat ('  everything was removed without help: ' + $settled)
Shot 'after-uninstall.png'
Beat 'done'
