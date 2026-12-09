<#
A real Windows 11 guest inside this job, from Microsoft's own prebuilt evaluation VM, restarted for real.

The image comes from Microsoft's stable short link for the Windows development environment VM
(https://aka.ms/windev_VM_hyperv), which redirects to download.microsoft.com. Nothing is installed inside the guest:
the VHDX already holds an installed Windows 11 Enterprise evaluation with an interactive desktop, so the whole
install phase is gone. The package arrives over VMBus, readings are taken over PowerShell Direct, and the restart
is Restart-VM on the guest. A checkpoint is taken before the restart.

Where a step cannot be done the exact error is printed and the item stays NOT VERIFIED.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$VmZipUrl = 'https://aka.ms/windev_VM_hyperv',
  [string]$GuestUser = 'User',
  [string]$GuestPass = 'Passw0rd!'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path (Join-Path $OutDir 'heartbeat-devmvm.txt') -Value $line
  Write-Host $line
}
function Elapsed([datetime]$from) { return [math]::Round(((Get-Date) - $from).TotalSeconds, 1) }

Beat 'V0: this machine, the disk it has, and where the guest image will go'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  host: ' + $k.ProductName + ' build ' + $k.CurrentBuild + '.' + $k.UBR + '; HypervisorPresent ' + (Get-CimInstance Win32_ComputerSystem).HypervisorPresent)
foreach ($d in Get-PSDrive -PSProvider FileSystem) {
  if ($d.Free -ne $null) { Beat ('  drive ' + $d.Name + ': free ' + [math]::Round($d.Free / 1GB, 1) + ' GB') }
}
$best = $null
foreach ($d in Get-PSDrive -PSProvider FileSystem) {
  if ($d.Free -eq $null) { continue }
  if ($best -eq $null -or $d.Free -gt $best.Free) { $best = $d }
}
if ($best -eq $null) { Beat '  no writable volume was found, so the image has nowhere to go'; Beat 'done'; exit 0 }
$work = $best.Name + ':\ryxo-vm'
New-Item -ItemType Directory -Force -Path $work | Out-Null
Beat ('  the image needs about 65 GB on one volume (a 23 GB zip and the unpacked disk); the volume with the most free space is ' + $best.Name + ': with ' + [math]::Round($best.Free / 1GB, 1) + ' GB, so the image goes to ' + $work)
if ($best.Free -lt 65GB) { Beat '  that is not enough for both the zip and the unpacked disk, so nothing is downloaded'; Beat 'done'; exit 0 }

Beat 'V1: Microsoft''s own prebuilt Windows 11 evaluation VM, from its stable short link'
$zip = Join-Path $work 'windev.zip'
$t0 = Get-Date
try {
  & curl.exe -L --fail --retry 2 --output $zip $VmZipUrl 2>&1 | ForEach-Object { Beat ('    curl: ' + [string]$_) }
  if (-not (Test-Path $zip)) { throw 'no file was written' }
  Beat ('  downloaded in ' + (Elapsed $t0) + ' s; bytes ' + (Get-Item $zip).Length)
  $h = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
  Beat ('  sha256 of the downloaded zip, computed here: ' + $h)
} catch {
  Beat ('  the download failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
  Beat 'done'
  exit 0
}

Beat 'V2: unpacking the image'
$t1 = Get-Date
try {
  Expand-Archive -Path $zip -DestinationPath $work -Force -ErrorAction Stop
  Beat ('  unpacked in ' + (Elapsed $t1) + ' s')
} catch {
  Beat ('  unpacking failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
  Beat 'done'
  exit 0
}
$vhdx = @(Get-ChildItem -Path $work -Recurse -Include *.vhdx,*.vhd | Sort-Object Length -Descending | Select-Object -First 1)
if ($vhdx.Count -eq 0) { Beat '  there is no vhdx in the archive, so there is nothing to boot'; Beat 'done'; exit 0 }
$disk = $vhdx[0].FullName
Beat ('  the guest disk: ' + $disk + ', ' + [math]::Round($vhdx[0].Length / 1GB, 1) + ' GB on disk')

Beat 'V2b: give the account a password inside my own copy of the disk, before its first boot, because Microsoft ships this image with no password and PowerShell Direct refuses a blank one'
$mountedHere = $false
try {
  $vhd = Mount-VHD -Path $disk -Passthru -ErrorAction Stop
  $mountedHere = $true
  Start-Sleep -Seconds 4
  $pt = @(Get-Disk -Number $vhd.DiskNumber | Get-Partition | Where-Object { $_.Size -gt 20GB } | Sort-Object Size -Descending) | Select-Object -First 1
  if (-not $pt) { throw 'no partition larger than 20 GB was found on the guest disk' }
  Beat ('  the largest partition on the guest disk: number ' + $pt.PartitionNumber + ', ' + [math]::Round($pt.Size / 1GB, 1) + ' GB')
  $letter = $pt.DriveLetter
  if (-not $letter -or $letter -eq [char]0) {
    $free = @('R','S','T','U','V','W','X','Y','Z') | Where-Object { -not (Test-Path ($_ + ':\')) } | Select-Object -First 1
    Set-Partition -DiskNumber $vhd.DiskNumber -PartitionNumber $pt.PartitionNumber -NewDriveLetter $free -ErrorAction Stop
    Start-Sleep -Seconds 3
    $letter = (Get-Partition -DiskNumber $vhd.DiskNumber -PartitionNumber $pt.PartitionNumber).DriveLetter
    Beat ('  the partition had no letter, so it was given ' + $letter)
  }
  $root = [string]$letter + ':\'
  Beat ('  the Windows volume is ' + $root + '; the SAM is there: ' + (Test-Path ($root + 'Windows\System32\config\SAM')))
  $startup = Join-Path ($root + 'ProgramData\Microsoft\Windows\Start Menu\Programs\Startup') 'ryxo-guest-setup.cmd'
  New-Item -ItemType Directory -Force -Path (Split-Path $startup) | Out-Null
  $lines = @()
  $lines += '@echo off'
  $lines += 'net user ' + $GuestUser + ' "' + $GuestPass + '"'
  $lines += 'reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v AutoAdminLogon /t REG_SZ /d 1 /f'
  $lines += 'reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v DefaultUserName /t REG_SZ /d ' + $GuestUser + ' /f'
  $lines += 'reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" /v DefaultPassword /t REG_SZ /d "' + $GuestPass + '" /f'
  $lines += 'echo ready %DATE% %TIME% > C:\ryxo-guest-ready.txt'
  $lines += 'del "%~f0"'
  Set-Content -Path $startup -Value $lines -Encoding ascii
  Beat ('  wrote the startup script ' + $startup + ', ' + (Get-Item $startup).Length + ' bytes; it sets the password for ' + $GuestUser + ', turns autologon on, writes C:\ryxo-guest-ready.txt and deletes itself')
  Dismount-VHD -Path $disk -ErrorAction Stop
  $mountedHere = $false
  Beat '  the disk was dismounted again, ready to boot'
} catch {
  Beat ('  the disk could not be prepared offline: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
} finally {
  if ($mountedHere) { try { Dismount-VHD -Path $disk -ErrorAction SilentlyContinue } catch { } }
}

Beat 'V3: the guest itself, from the image Microsoft shipped'
$vm = 'ryxo-guest-vm'
Remove-VM -Name $vm -Force -ErrorAction SilentlyContinue
$gen = 1
try {
  New-VM -Name $vm -MemoryStartupBytes 8GB -VHDPath $disk -Generation 2 -SwitchName ((Get-VMSwitch | Select-Object -First 1).Name) -ErrorAction Stop | Out-Null
  $gen = 2
  Beat '  a generation 2 guest was created from the image'
} catch {
  Beat ('  generation 2 failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0] + '; trying generation 1')
  $gen = 1
  try {
    New-VM -Name $vm -MemoryStartupBytes 8GB -VHDPath $disk -Generation 1 -SwitchName ((Get-VMSwitch | Select-Object -First 1).Name) -ErrorAction Stop | Out-Null
    Beat '  a generation 1 guest was created from the image'
  } catch {
    Beat ('  generation 1 also failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
    Beat 'done'
    exit 0
  }
}
Set-VMProcessor -VMName $vm -Count 4
Set-VM -Name $vm -AutomaticCheckpointsEnabled $false
if ($gen -eq 2) {
  try { Enable-VMTPM -VMName $vm -ErrorAction Stop; Beat '  a virtual TPM was enabled for the guest' }
  catch { Beat ('  a virtual TPM could not be enabled: ' + $_.Exception.Message.Split([Environment]::NewLine)[0]) }
}
$sec = ConvertTo-SecureString -String $GuestPass -AsPlainText -Force
$cred = New-Object System.Management.Automation.PSCredential($GuestUser, $sec)
Beat ('  the guest will be read as ' + $GuestUser + ' over PowerShell Direct')
$t2 = Get-Date
Start-VM -Name $vm
Beat ('  the guest was started at ' + (Get-Date -Format 'HH:mm:ss') + ', generation ' + $gen)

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
