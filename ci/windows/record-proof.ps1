<#
An edition's own install, and its own word about its build record.

Lite carries no build record and no engine, so on Lite the record check and the engine checks never run. This script
is for an edition that does carry them: it installs the package as it ships, prints every line the installer wrote,
prints the installed state, then starts the app and prints what the app itself says about the record.

It does not decide whether the app is right. It prints the lines, and when no line claims the record was checked on
this machine it says so plainly, so that "the package carries a record" is never read as "the app validated one".
#>
param(
  [string]$Root = '',
  [string]$Edition = 'max',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-record-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$appLog = Join-Path $cfg 'logs\ryxo.log'
$setupLog = Join-Path $env:TEMP 'ryxo-setup.log'
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'

function Install-State {
  $ed = ''
  $edFile = Join-Path $appDir 'installed-edition.txt'
  if (Test-Path $edFile) { $ed = (@(Get-Content $edFile -ErrorAction SilentlyContinue) -join ' ') }
  $uninstallName = ''
  $unKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
  if (Test-Path $unKey) {
    foreach ($k in @(Get-ChildItem $unKey -ErrorAction SilentlyContinue)) {
      $dn = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).DisplayName
      if ($dn -and $dn -match '(?i)ryxo') { $uninstallName = [string]$dn }
    }
  }
  $jar = Join-Path $appDir 'lib\ryxo.jar'
  return [ordered]@{
    app_dir         = (Test-Path $appDir)
    installed_jar   = (Test-Path $jar)
    jar_bytes       = $(if (Test-Path $jar) { (Get-Item $jar).Length } else { 0 })
    jar_sha256      = $(if (Test-Path $jar) { (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower() } else { '' })
    edition_file    = $ed
    start_menu_link = (Test-Path $startMenu)
    uninstall_entry = $uninstallName
    staging_folder  = (Test-Path (Join-Path $env:LOCALAPPDATA 'Ryxo-staging'))
  }
}

function Show-State([string]$when) {
  $s = Install-State
  Beat ('  ' + $when + ': app folder ' + $s.app_dir + ', installed jar ' + $s.installed_jar + ' (' + $s.jar_bytes + ' bytes, ' + $s.jar_sha256 + '), edition file [' + $s.edition_file + '], start menu link ' + $s.start_menu_link + ', uninstall entry [' + $s.uninstall_entry + '], staging folder ' + $s.staging_folder)
  return $s
}

Beat ('K0: ' + [System.Environment]::OSVersion.VersionString + '; user ' + $env:USERNAME + '; edition asked for: ' + $Edition)
Beat ('  package root: ' + $Root)
Beat ('  files in the package: ' + (@(Get-ChildItem $Root -Recurse -File -ErrorAction SilentlyContinue).Count))
$rec = Join-Path $Root 'build-record.json'
Beat ('  build-record.json in the package: ' + (Test-Path $rec))
if (Test-Path $rec) {
  Beat '  the record the package carries, verbatim:'
  foreach ($l in @(Get-Content $rec -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
}
$jarRoot = Join-Path $Root 'lib\ryxo.jar'
if (Test-Path $jarRoot) {
  Beat ('  lib\ryxo.jar in the package: ' + (Get-Item $jarRoot).Length + ' bytes, ' + (Get-FileHash $jarRoot -Algorithm SHA256).Hash.ToLower())
} else {
  Beat '  lib\ryxo.jar is not in the package'
}
$null = Show-State 'at the start'

Beat 'K1: install the edition from the package, as it ships'
if (Test-Path $setupLog) { Remove-Item $setupLog -Force -ErrorAction SilentlyContinue }
$io = Join-Path $OutDir ('install-' + $Edition + '-out.txt')
$ie = Join-Path $OutDir ('install-' + $Edition + '-err.txt')
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
Beat '  every line the installer wrote:'
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    err: ' + $l) }
if (Test-Path $setupLog) {
  $dst = Join-Path $OutDir ('install-' + $Edition + '-log.txt')
  Copy-Item $setupLog $dst -Force
  Beat ('  the setup log, copied to ' + $dst + '; its lines:')
  foreach ($l in @(Get-Content $setupLog -ErrorAction SilentlyContinue)) { Beat ('    log: ' + $l) }
} else {
  Beat '  Setup wrote no log'
}
$after = Show-State 'after the install'
$reached8 = $false
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { if ($l -match '\[8/8\]') { $reached8 = $true } }
Beat ('  reached step 8/8: ' + $reached8 + '; exit code ' + $p.ExitCode)
if (-not ($p.ExitCode -eq 0 -and $reached8 -and $after.installed_jar)) {
  Beat '  THE PACKAGE DID NOT INSTALL, so nothing after this line was tested'
  Beat 'RESULT: NOT TESTED - the install did not complete'
  exit 1
}

Beat 'K2: start the app the way a buyer does, and read what it says about its own record'
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
$started = $false
if (Test-Path $startMenu) {
  $sp = Start-Process -FilePath $startMenu -PassThru
  $started = $true
  Beat ('  started from the Start menu shortcut: ' + $startMenu)
} else {
  $cmd = Join-Path $appDir 'Ryxo.cmd'
  if (Test-Path $cmd) {
    $sp = Start-Process -FilePath $cmd -PassThru
    $started = $true
    Beat ('  started from ' + $cmd + ' because there is no Start menu shortcut')
  }
}
if (-not $started) { Beat '  nothing to start: neither the shortcut nor Ryxo.cmd is there' }
Start-Sleep -Seconds 8
$wait = 0
while (-not (Test-Path $appLog) -and $wait -lt 40) { Start-Sleep -Seconds 2; $wait = $wait + 2 }
Start-Sleep -Seconds 12
Beat ('  the app log: ' + $appLog + ', present ' + (Test-Path $appLog))
$all = @()
if (Test-Path $appLog) {
  $all = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  $dstLog = Join-Path $OutDir ('app-log-' + $Edition + '.txt')
  Copy-Item $appLog $dstLog -Force
  Beat ('  the app log has ' + $all.Count + ' lines, copied to ' + $dstLog)
  Beat '  the first 25 lines, verbatim:'
  foreach ($l in ($all | Select-Object -First 25)) { Beat ('    ' + $l) }
  Beat '  every line that mentions the record, a signature, trust, a checksum or a build:'
  $hits = @($all | Where-Object { $_ -match '(?i)record|signature|sign|trust|checksum|sha|verif|validat|build' })
  if ($hits.Count -eq 0) {
    Beat '    none'
  } else {
    foreach ($l in $hits) { Beat ('    ' + $l) }
  }
}

Beat 'K3: what can be said from these readings'
if (-not (Test-Path $appLog)) {
  Beat '  the app wrote no log, so it said nothing about its record on this machine'
  Beat 'RESULT: install VERIFIED; the app''s record validation NOT TESTED - no app log was written'
} else {
  $claim = @($all | Where-Object { $_ -match '(?i)(record|build-record)' -and $_ -match '(?i)(ok|valid|verif|match|accept|checked|loaded|read)' })
  if ($claim.Count -gt 0) {
    Beat ('  the app wrote ' + $claim.Count + ' line(s) that join the record to a check; they are printed above, unedited')
    Beat 'RESULT: the app speaks about its record; read the lines above as written'
  } else {
    Beat '  NO LINE IN THE APP''S OWN OUTPUT JOINS THE BUILD RECORD TO A CHECK'
    Beat '  the package carries a record (see K0); these readings do not show the app validating it on this machine'
    Beat 'RESULT: install VERIFIED; record validation UNVERIFIED - nothing in the app''s output claims it'
  }
}
Beat 'K4: done; the app is left running and the machine is not cleaned, so the state can be read again'
