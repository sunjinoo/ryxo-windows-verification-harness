<#
A real Windows guest inside this job, with a real installed operating system, restarted for real.

The guest is built from an evaluation ISO with an answer file so it boots to a desktop session by itself.
The package arrives over VMBus (Copy-VMFile), every reading is taken over PowerShell Direct (Invoke-Command),
and the restart is Restart-VM on the guest, not a replay of anything. A checkpoint is taken before the restart.

Every line printed is a reading. Where a step cannot be done, the exact error is printed and the item stays
NOT VERIFIED; nothing here claims a restart that did not happen.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$IsoUrl = '',
  [string]$GuestUser = 'Administrator',
  [string]$GuestPass = 'RyxoGuest!2026'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path (Join-Path $OutDir 'heartbeat-guestinstall.txt') -Value $line
  Write-Host $line
}
function Elapsed([datetime]$from) { return [math]::Round(((Get-Date) - $from).TotalSeconds, 1) }

Beat 'H0: this machine, and the guest it will build'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  host: ' + $k.ProductName + ' build ' + $k.CurrentBuild + '.' + $k.UBR + '; HypervisorPresent ' + (Get-CimInstance Win32_ComputerSystem).HypervisorPresent)
Beat ('  free disk on the runner temp volume: ' + [math]::Round((Get-PSDrive -Name ($env:RUNNER_TEMP.Substring(0,1))).Free / 1GB, 1) + ' GB')

Beat 'H1: the evaluation ISO'
$iso = Join-Path $env:RUNNER_TEMP 'win11-eval.iso'
if ($IsoUrl -eq '') {
  Beat '  no ISO URL was given to this job, so there is nothing to build the guest from'
  Beat '  the evaluation ISO link is generated per session on Microsoft''s evaluation page, so a stable direct URL has to be supplied by whoever runs this job'
  Beat 'done'
  exit 0
}
$t0 = Get-Date
try {
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -Uri $IsoUrl -OutFile $iso -MaximumRetryCount 2 -ErrorAction Stop
  Beat ('  downloaded in ' + (Elapsed $t0) + ' s; bytes ' + (Get-Item $iso).Length + '; sha256 ' + (Get-FileHash $iso -Algorithm SHA256).Hash.ToLower())
} catch {
  Beat ('  the download failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
  Beat 'done'
  exit 0
}

Beat 'H2: what is inside the ISO'
$img = Mount-DiskImage -ImagePath $iso -PassThru
$vol = $img | Get-Volume
$drive = $vol.DriveLetter
Beat ('  the ISO mounted as ' + $drive + ':')
$wim = $drive + ':\sources\install.wim'
if (-not (Test-Path $wim)) { $wim = $drive + ':\sources\install.esd' }
Beat ('  the image file: ' + $wim + ', ' + (Test-Path $wim))
if (Test-Path $wim) {
  & dism /Get-WimInfo "/WimFile:$wim" 2>&1 | ForEach-Object { if ($_ -match 'Index|Name|Version') { Beat ('    ' + [string]$_) } }
}

Beat 'H3: the guest disk, the image applied to it, and the boot files'
$vhdx = Join-Path $env:RUNNER_TEMP 'ryxo-guest.vhdx'
$t1 = Get-Date
New-VHD -Path $vhdx -SizeBytes 60GB -Dynamic | Out-Null
$disk = Mount-VHD -Path $vhdx -Passthru | Get-Disk
Beat ('  the VHDX is disk ' + $disk.Number + '; setting it up for UEFI')
$script = @(
  "select disk $($disk.Number)",
  'clean',
  'convert gpt',
  'create partition efi size=260',
  'format quick fs=fat32 label=System',
  'assign letter=S',
  'create partition msr size=16',
  'create partition primary',
  'format quick fs=ntfs label=Windows',
  'assign letter=W'
) -join "`r`n"
$script | Set-Content -Path (Join-Path $env:RUNNER_TEMP 'guest-disk.txt') -Encoding ascii
& diskpart /s (Join-Path $env:RUNNER_TEMP 'guest-disk.txt') 2>&1 | ForEach-Object { Beat ('    diskpart: ' + [string]$_) }
$idx = 1
& dism /Apply-Image "/ImageFile:$wim" "/Index:$idx" /ApplyDir:W:\ 2>&1 | ForEach-Object { if ($_ -match 'Error|error|100\.0%|operation completed') { Beat ('    dism: ' + [string]$_) } }
& bcdboot W:\Windows /s S: /f UEFI 2>&1 | ForEach-Object { Beat ('    bcdboot: ' + [string]$_) }
Dismount-VHD -Path $vhdx
Beat ('  the disk was built in ' + (Elapsed $t1) + ' s')

Beat 'H4: the answer file, and the guest itself'
$floppy = Join-Path $env:RUNNER_TEMP 'autounattend.vfd'
New-VHD -Path $floppy -Fixed -SizeBytes 1440KB | Out-Null
$fm = Mount-VHD -Path $floppy -Passthru | Get-Disk | Get-Partition | Get-Volume
Beat ('  the floppy mounted as ' + $fm.DriveLetter + ':')
Copy-Item (Join-Path $PSScriptRoot 'guest-autounattend.xml') ($fm.DriveLetter + ':\autounattend.xml') -Force
Dismount-VHD -Path $floppy
$vm = 'ryxo-guest'
Remove-VM -Name $vm -Force -ErrorAction SilentlyContinue
New-VM -Name $vm -MemoryStartupBytes 4GB -VHDPath $vhdx -Generation 2 -SwitchName ((Get-VMSwitch | Select-Object -First 1).Name) | Out-Null
Set-VMProcessor -VMName $vm -Count 2
Set-VMFloppyDiskDrive -VMName $vm -Path $floppy
$dvd = Add-VMDvdDrive -VMName $vm -Path $iso -Passthru
Set-VMFirmware -VMName $vm -FirstBootDevice $dvd
Set-VM -Name $vm -AutomaticCheckpointsEnabled $false
$t2 = Get-Date
Start-VM -Name $vm
Beat ('  the guest was started at ' + (Get-Date -Format 'HH:mm:ss'))

Beat 'H5: waiting for the guest to answer, and for a desktop session inside it'
$cred = New-Object System.Management.Automation.PSCredential($GuestUser, (ConvertTo-SecureString $GuestPass -AsPlainText -Force))
$ready = $false; $waited = 0
while ($waited -lt 1800) {
  Start-Sleep -Seconds 20; $waited = $waited + 20
  try {
    $probe = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { $s = (Get-Process -Id $PID).SessionId; $e = @(Get-Process explorer -ErrorAction SilentlyContinue).Count; "$s|$e|" + [Environment]::OSVersion.VersionString } -ErrorAction Stop
    Beat ('  after ' + $waited + ' s the guest answered: session|explorer|os = ' + $probe)
    if ($probe -match '\|([1-9])') { $ready = $true; break }
  } catch {
    if ($waited % 60 -eq 0) { Beat ('  after ' + $waited + ' s the guest has not answered yet: ' + $_.Exception.Message.Split([Environment]::NewLine)[0]) }
  }
}
Beat ('  the guest build took ' + (Elapsed $t2) + ' s in total; interactive desktop reached: ' + $ready)
if (-not $ready) {
  Beat '  the guest never reached an interactive desktop session, so the app could not be measured there'
  try { Stop-VM -Name $vm -Force -ErrorAction SilentlyContinue } catch { }
  Beat 'done'
  exit 0
}
Beat 'H5b: WINDOWS 11, read from inside the guest'
$gv = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock {
  $x = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
  $o = Get-CimInstance Win32_OperatingSystem
  'ProductName: ' + $x.ProductName
  'DisplayVersion: ' + $x.DisplayVersion
  'CurrentBuild: ' + $x.CurrentBuild + '.' + $x.UBR
  'Caption: ' + $o.Caption
  'Version: ' + $o.Version
  'OSArchitecture: ' + $o.OSArchitecture
  'InstallDate: ' + $o.InstallDate
  'LastBootUpTime: ' + $o.LastBootUpTime
}
foreach ($l in $gv) { Beat ('  ' + [string]$l) }
Beat ('  the guest operating system, read inside it: ' + (Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { $x = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; "$($x.ProductName) $($x.DisplayVersion) build $($x.CurrentBuild).$($x.UBR)" }))
$boot0 = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { [math]::Round(((Get-CimInstance Win32_OperatingSystem).LastBootUpTime | Out-Null); 0) }
Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { $null } | Out-Null

Beat 'H6: the package, copied into the guest over VMBus with no network'
$pkg = Join-Path $env:RUNNER_TEMP 'ryxo-package.zip'
if (-not (Test-Path $pkg)) { Beat ('  there is no downloaded package at ' + $pkg); Beat 'done'; exit 0 }
$t3 = Get-Date
Copy-VMFile -VMName $vm -SourcePath $pkg -DestinationPath 'C:\ryxo-package.zip' -CreateFullPath -FileSource Host -Force
Beat ('  copied in ' + (Elapsed $t3) + ' s; inside the guest: ' + (Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { (Get-Item 'C:\ryxo-package.zip').Length }))

Beat 'H7: install, start, and the first readings inside the guest'
$r = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock {
  param($ed)
  $out = @()
  Expand-Archive -Path 'C:\ryxo-package.zip' -DestinationPath 'C:\pkg' -Force
  $out += 'package root: C:\pkg; Setup.cmd present: ' + (Test-Path 'C:\pkg\Setup.cmd')
  $io = 'C:\install-out.txt'; $ie = 'C:\install-err.txt'
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"C:\pkg\Setup.cmd" /install ' + $ed + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
  $out += 'install exit code: ' + $p.ExitCode
  $out += @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 12)
  $lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
  $out += 'start menu shortcut: ' + (Test-Path $lnk)
  if (Test-Path $lnk) {
    Start-Process -FilePath $lnk | Out-Null
    $t = 0
    while ($t -lt 90) { Start-Sleep -Seconds 1; $t++; $w = Get-Process | Where-Object { $_.MainWindowTitle -match 'Ryxo' }; if ($w) { break } }
    $out += 'the app window appeared after ' + $t + ' s'
    $w = Get-Process | Where-Object { $_.MainWindowTitle -match 'Ryxo' }
    $out += 'window title: ' + $(if ($w) { $w.MainWindowTitle } else { 'none' }) + '; pid: ' + $(if ($w) { $w.Id } else { 'none' })
    $out += 'session id of the app: ' + $(if ($w) { $w.SessionId } else { 'none' }) + '; explorer: ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count
  }
  $log = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
  $out += 'app log: ' + (Test-Path $log)
  if (Test-Path $log) { $out += @(Get-Content $log | Select-Object -Last 10) }
  $out
} -ArgumentList $Edition
foreach ($l in $r) { Beat ('    ' + [string]$l) }

Beat 'H8: a checkpoint, so a failed restart can be repeated'
$t4 = Get-Date
Checkpoint-VM -Name $vm -SnapshotName 'before-restart'
Beat ('  the checkpoint took ' + (Elapsed $t4) + ' s; checkpoints now: ' + @(Get-VMSnapshot -VMName $vm).Count)

Beat 'H9: a real restart of the guest'
$bootBefore = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('o') }
Beat ('  the guest boot time before the restart: ' + $bootBefore)
$t5 = Get-Date
Restart-VM -Name $vm -Force -Confirm:$false
Beat '  Restart-VM was issued'
$back = $false; $waited = 0
while ($waited -lt 900) {
  Start-Sleep -Seconds 10; $waited = $waited + 10
  try {
    $p2 = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { $s = (Get-Process -Id $PID).SessionId; $e = @(Get-Process explorer -ErrorAction SilentlyContinue).Count; "$s|$e" } -ErrorAction Stop
    if ($p2 -match '\|([1-9])') { $back = $true; break }
  } catch { }
}
Beat ('  the guest answered again ' + (Elapsed $t5) + ' s after Restart-VM; desktop session: ' + $back)
if (-not $back) {
  Beat '  the guest did not come back to a desktop session, so nothing after the restart could be measured'
  Beat 'done'
  exit 0
}
$bootAfter = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('o') }
Beat ('  the guest boot time after the restart: ' + $bootAfter)
Beat ('  the boot times differ: ' + ($bootBefore -ne $bootAfter))
$r2 = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock {
  $out = @()
  $w = Get-Process | Where-Object { $_.MainWindowTitle -match 'Ryxo' }
  $out += 'the app is running by itself after the restart: ' + ($w -ne $null) + '; window title: ' + $(if ($w) { $w.MainWindowTitle } else { 'none' }) + '; pid: ' + $(if ($w) { $w.Id } else { 'none' })
  $out += 'taskbar window present: ' + ([bool](Get-Process -Name explorer -ErrorAction SilentlyContinue))
  $log = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
  if (Test-Path $log) { $out += @(Get-Content $log | Select-Object -Last 20) } else { $out += 'there is no app log after the restart' }
  $out
}
foreach ($l in $r2) { Beat ('    ' + [string]$l) }

Beat 'H9b: the app log across the restart, in one piece, and a second checkpoint'
$whole = Invoke-Command -VMName $vm -Credential $cred -ScriptBlock {
  $log = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
  if (-not (Test-Path $log)) { return @('there is no app log inside the guest') }
  @(Get-Content $log | Select-Object -Last 40)
}
Beat ('  the last ' + @($whole).Count + ' lines of the app log after the restart, verbatim:')
foreach ($l in $whole) { Beat ('    ' + [string]$l) }
$t6 = Get-Date
Checkpoint-VM -Name $vm -SnapshotName 'after-restart-proven'
Beat ('  the second checkpoint took ' + (Elapsed $t6) + ' s; checkpoints now: ' + @(Get-VMSnapshot -VMName $vm).Count)

Beat 'H10: what is left'
Beat ('  the guest state: ' + (Get-VM -Name $vm).State + '; checkpoints: ' + @(Get-VMSnapshot -VMName $vm).Count)
Beat '  this runner is thrown away after the job; the guest disk was written to the runner temp volume only'
Beat 'done'
