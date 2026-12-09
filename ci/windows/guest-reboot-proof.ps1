<#
Can this GitHub-hosted Windows machine host a Windows guest, and can that guest be restarted inside the job?

This is the one authorised attempt at a genuine restart. It reads what the machine actually offers, tries to
make a hypervisor available, and if the machine cannot host a guest it says so and stops. Nothing here claims a
restart that did not happen.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path (Join-Path $OutDir 'heartbeat-guest.txt') -Value $line
  Write-Host $line
}

Beat 'G0: what this machine is, and whether anything here can host a guest'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
Beat ('  HypervisorPresent: ' + $cs.HypervisorPresent + '; manufacturer ' + $cs.Manufacturer + '; model ' + $cs.Model)
$pr = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
Beat ('  processor: ' + $pr.Name)
Beat ('  VirtualizationFirmwareEnabled: ' + $pr.VirtualizationFirmwareEnabled + '; SecondLevelAddressTranslationExtensions: ' + $pr.SecondLevelAddressTranslationExtensions + '; VMMonitorModeExtensions: ' + $pr.VMMonitorModeExtensions)
Beat ('  this session: ' + (Get-Process -Id $PID).SessionId + '; UserInteractive ' + [Environment]::UserInteractive)
Beat ('  running as: ' + [Security.Principal.WindowsIdentity]::GetCurrent().Name)

Beat 'G1: the hypervisor features the image has, read from the registry and the feature service'
foreach ($f in @('Microsoft-Hyper-V', 'Microsoft-Hyper-V-All', 'Microsoft-Hyper-V-Hypervisor', 'Microsoft-Hyper-V-Management-PowerShell', 'Containers', 'VirtualMachinePlatform')) {
  $st = 'not read'
  try {
    $o = Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction Stop
    $st = [string]$o.State
  } catch { $st = 'not present: ' + $_.Exception.Message.Split([Environment]::NewLine)[0] }
  Beat ('  ' + $f + ': ' + $st)
}
foreach ($svc in @('vmcompute', 'vmms', 'HvHost')) {
  $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
  if ($s -eq $null) { Beat ('  service ' + $svc + ': absent') } else { Beat ('  service ' + $svc + ': ' + $s.Status + ', start type ' + $s.StartType) }
}
$hv = Get-Command Get-VMHost -ErrorAction SilentlyContinue
Beat ('  the Hyper-V PowerShell module is present: ' + ($hv -ne $null))
foreach ($exe in @('qemu-system-x86_64.exe', 'VBoxManage.exe', 'vmrun.exe')) {
  $c = Get-Command $exe -ErrorAction SilentlyContinue
  Beat ('  ' + $exe + ': ' + $(if ($c -eq $null) { 'not on PATH' } else { $c.Source }))
}
Beat ('  bcdedit hypervisorlaunchtype:')
& bcdedit /enum '{current}' 2>&1 | ForEach-Object { if ($_ -match 'hypervisorlaunchtype|identifier|description') { Beat ('    ' + [string]$_) } }

Beat 'G2: the one attempt, made by asking for the hypervisor feature itself'
$r = $null
try {
  $r = Enable-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Hyper-V-Hypervisor' -All -NoRestart -ErrorAction Stop
  Beat ('  Enable-WindowsOptionalFeature returned: RestartNeeded ' + $r.RestartNeeded)
} catch {
  Beat ('  Enable-WindowsOptionalFeature failed: ' + $_.Exception.Message.Split([Environment]::NewLine)[0])
}
$after = 'not read'
try { $after = [string](Get-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Hyper-V-Hypervisor' -ErrorAction Stop).State } catch { $after = 'not read: ' + $_.Exception.Message.Split([Environment]::NewLine)[0] }
Beat ('  Microsoft-Hyper-V-Hypervisor now reads: ' + $after)
$bcd = @(& bcdedit /enum '{current}' 2>&1)
$hl = @($bcd | Where-Object { $_ -match 'hypervisorlaunchtype' })
Beat ('  hypervisorlaunchtype after the attempt: ' + $(if ($hl.Count -gt 0) { $hl[0].Trim() } else { 'no such line' }))

Beat 'G3: what that means for a guest, said plainly'
if ($after -eq 'Enabled' -and $hl.Count -gt 0 -and ($hl[0] -match 'auto|on')) {
  Beat '  the hypervisor feature reads Enabled and the boot entry asks for it, but this machine has not been restarted since it was enabled, so no guest can be created in this job'
} else {
  Beat '  a guest cannot be created in this job: the hypervisor is not running here and enabling it needs a restart of this machine, which ends the job'
}
Beat ('  HypervisorPresent at the end: ' + (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).HypervisorPresent)
Beat '  nothing was restarted, and no restart is claimed'
Beat 'done'
