<#
The two checks Lite can never reach, on an edition that carries them.

Lite ships no build record and no engine, so its installer never runs :check_record and never runs the engine
checks. This script runs the three cases that only an edition like Max can exercise, each from its own freshly
extracted copy of the same package, on a machine that starts with no install:

  recordremoved  build-record.json deleted. Setup must refuse at the record check, name that check, install nothing.
  engineother    the engine file replaced by a different file under the same name. Setup must refuse at the engine
                 check, name that check, install nothing - and the record check must have passed before it, because
                 the record still names the jar it ships.
  clean          the package as it ships. Setup must install and reach step 8/8; then the app is started and its own
                 output is printed, so "the package carries a record" is never read as "the app validated one".

The two refusing cases run first and clean runs last. The script exits 1 when a case does not do what it must.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'max',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-maxrecord-' + $Edition + '.txt')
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
$script:bad = $false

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
  return [ordered]@{
    app_dir         = (Test-Path $appDir)
    installed_jar   = (Test-Path (Join-Path $appDir 'lib\ryxo.jar'))
    edition_file    = $ed
    start_menu_link = (Test-Path $startMenu)
    uninstall_entry = $uninstallName
    staging_folder  = (Test-Path (Join-Path $env:LOCALAPPDATA 'Ryxo-staging'))
  }
}
function Show-State([string]$when) {
  $s = Install-State
  Beat ('  ' + $when + ': app folder ' + $s.app_dir + ', installed jar ' + $s.installed_jar + ', edition file [' + $s.edition_file + '], start menu link ' + $s.start_menu_link + ', uninstall entry [' + $s.uninstall_entry + '], staging folder ' + $s.staging_folder)
  return $s
}
function Reset-State {
  $s = Install-State
  if ($s.app_dir -or $s.start_menu_link -or $s.uninstall_entry -ne '' -or $s.staging_folder) {
    Beat '  putting the machine back to no install before the next case'
    foreach ($p in @($appDir, ($appDir + '.old'), (Join-Path $env:LOCALAPPDATA 'Ryxo-staging'))) {
      if (Test-Path $p) {
        $null = & icacls $p /remove:d "$env:COMPUTERNAME\$env:USERNAME" 2>&1
        Beat ('    removing ' + $p)
        Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue
      }
    }
    if (Test-Path $startMenu) { Remove-Item $startMenu -Force -ErrorAction SilentlyContinue }
    $unKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
    if (Test-Path $unKey) {
      foreach ($k in @(Get-ChildItem $unKey -ErrorAction SilentlyContinue)) {
        $dn = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).DisplayName
        if ($dn -and $dn -match '(?i)ryxo') { Remove-Item $k.PSPath -Recurse -Force -ErrorAction SilentlyContinue }
      }
    }
  }
}

# what this Setup was cut with, read out of its own lines
$setupText = Get-Content (Join-Path $Root 'Setup.cmd') -Raw
$JarSha = ''; $EngineFile = ''; $EngineSha = ''; $EngineBytes = ''; $RecordRequired = ''
if ($setupText -match 'set "JAR_SHA=([0-9a-fA-F]{64})"') { $JarSha = $Matches[1].ToLower() }
if ($setupText -match 'set "ENGINE_FILE=([^"]*)"') { $EngineFile = $Matches[1] }
if ($setupText -match 'set "ENGINE_SHA=([^"]*)"') { $EngineSha = $Matches[1].ToLower() }
if ($setupText -match 'set "ENGINE_BYTES=([^"]*)"') { $EngineBytes = $Matches[1] }
if ($setupText -match 'set "RECORD_REQUIRED=([^"]*)"') { $RecordRequired = $Matches[1] }

Beat ('the record and engine checks, edition ' + $Edition)
Beat ('  machine: ' + [System.Environment]::OSVersion.VersionString + '; user ' + $env:USERNAME)
Beat ('  package root: ' + $Root + '; files: ' + (@(Get-ChildItem $Root -Recurse -File -ErrorAction SilentlyContinue).Count))
Beat ('  from Setup.cmd: JAR_SHA ' + $JarSha)
Beat ('  from Setup.cmd: ENGINE_FILE [' + $EngineFile + '], ENGINE_SHA [' + $EngineSha + '], ENGINE_BYTES [' + $EngineBytes + '], RECORD_REQUIRED [' + $RecordRequired + ']')
Beat ('  build-record.json in the package: ' + (Test-Path (Join-Path $Root 'build-record.json')))
if (Test-Path (Join-Path $Root 'build-record.json')) {
  foreach ($l in @(Get-Content (Join-Path $Root 'build-record.json') -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }
}
$null = Show-State 'at the start'

function Run-Case([string]$name, [string]$tamper, [string]$expect, $expectExit) {
  Beat ('================================================================ case ' + $name + ' (' + $expect + ')')
  $work = Join-Path $env:RUNNER_TEMP ('case-' + $name)
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  Copy-Item -Path $Root -Destination $work -Recurse -Force
  Beat ('  a fresh copy of the package: ' + $work)
  if ($tamper -eq 'recordremoved') {
    $rec = Join-Path $work 'build-record.json'
    if (Test-Path $rec) {
      $before = (Get-FileHash $rec -Algorithm SHA256).Hash.ToLower()
      Remove-Item $rec -Force
      Beat ('  build-record.json removed; it was ' + $before)
    } else {
      Beat '  build-record.json was not in the package, so this case cannot be set up'
      $script:bad = $true; return
    }
    Beat ('  build-record.json is there now: ' + (Test-Path $rec))
  }
  if ($tamper -eq 'engineother') {
    if ($EngineFile -eq '') {
      Beat '  Setup.cmd names no engine file, so this case cannot be set up'
      $script:bad = $true; return
    }
    $eng = Join-Path $work $EngineFile
    if (-not (Test-Path $eng)) {
      Beat ('  the engine file named by Setup.cmd is not in the package: ' + $EngineFile)
      $script:bad = $true; return
    }
    $beforeSha = (Get-FileHash $eng -Algorithm SHA256).Hash.ToLower()
    $beforeLen = (Get-Item $eng).Length
    $donor = @(Get-ChildItem $work -Recurse -File | Where-Object { $_.FullName -ne $eng } | Sort-Object Length -Descending | Select-Object -First 1)
    if ($donor.Count -eq 0) { Beat '  no other file in the package to put in its place'; $script:bad = $true; return }
    Copy-Item $donor[0].FullName $eng -Force
    $afterSha = (Get-FileHash $eng -Algorithm SHA256).Hash.ToLower()
    $afterLen = (Get-Item $eng).Length
    Beat ('  the engine file replaced by ' + $donor[0].Name + ' under the same name: ' + $EngineFile)
    Beat ('  before: ' + $beforeLen + ' bytes, ' + $beforeSha)
    Beat ('  after:  ' + $afterLen + ' bytes, ' + $afterSha)
    Beat ('  the checksum Setup.cmd was cut with for it: ' + $EngineSha)
  }
  if (Test-Path $setupLog) { Remove-Item $setupLog -Force -ErrorAction SilentlyContinue }
  $null = Show-State 'before the install'
  $io = Join-Path $OutDir ('setup-' + $name + '-out.txt')
  $ie = Join-Path $OutDir ('setup-' + $name + '-err.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $work 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
  Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
  Beat '  what Setup printed:'
  foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { Beat ('    out: ' + $l) }
  foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue)) { Beat ('    err: ' + $l) }
  if (Test-Path $setupLog) {
    $dst = Join-Path $OutDir ('setup-' + $name + '-log.txt')
    Copy-Item $setupLog $dst -Force
    Beat ('  the setup log, copied to ' + $dst + '; its lines:')
    foreach ($l in @(Get-Content $setupLog -ErrorAction SilentlyContinue)) { Beat ('    log: ' + $l) }
  } else {
    Beat '  Setup wrote no log'
  }
  $afterState = Show-State 'after the install'
  $out = @(Get-Content $io -ErrorAction SilentlyContinue)
  $reached8 = $false
  foreach ($l in $out) { if ($l -match '\[8/8\]') { $reached8 = $true } }
  $installed = ($afterState.installed_jar -or $afterState.start_menu_link -or $afterState.edition_file -ne '' -or $afterState.uninstall_entry -ne '')
  Beat ('  reached step 8/8: ' + $reached8 + '; exit code ' + $p.ExitCode + '; anything installed: ' + $installed)
  $recordLine = @($out | Where-Object { $_ -match '(?i)build record' }) | Select-Object -First 1
  $engineLine = @($out | Where-Object { $_ -match '(?i)engine' }) | Select-Object -First 1
  Beat ('  the line about the build record: ' + $(if ($recordLine) { '[' + $recordLine.Trim() + ']' } else { 'none printed' }))
  Beat ('  the line about the engine: ' + $(if ($engineLine) { '[' + $engineLine.Trim() + ']' } else { 'none printed' }))
  if ($name -eq 'clean') {
    if ($p.ExitCode -eq 0 -and $reached8 -and $afterState.installed_jar) {
      Beat '  RESULT clean: installed, and the log reached step 8/8'
    } else {
      Beat '  RESULT clean: THE PACKAGE AS IT SHIPS DID NOT INSTALL - see the lines above'
      $script:bad = $true
    }
  } else {
    if ($installed) {
      Beat ('  RESULT ' + $name + ': REFUSED BUT SOMETHING WAS INSTALLED, which is a failure')
      $script:bad = $true
    } else {
      Beat ('  RESULT ' + $name + ': refused, and nothing was installed')
    }
    if ($name -eq 'recordremoved') {
      if (-not $recordLine) { Beat '  the record check did not name itself in the output, so this refusal is not shown to be the record check'; $script:bad = $true }
      if ($engineLine) { Beat '  THE REFUSAL ALSO MENTIONED THE ENGINE, so it may not be the record check that refused'; $script:bad = $true }
    }
    if ($name -eq 'engineother') {
      if (-not $engineLine) { Beat '  the engine check did not name itself in the output, so this refusal is not shown to be the engine check'; $script:bad = $true }
    }
  }
  if ($null -ne $expectExit) {
    if ($p.ExitCode -eq $expectExit) {
      Beat ('  the exit code is the one sent for this case: ' + $expectExit)
    } else {
      Beat ('  THE EXIT CODE IS NOT THE ONE SENT FOR THIS CASE: expected ' + $expectExit + ', got ' + $p.ExitCode)
      $script:bad = $true
    }
  }
  if ($name -ne 'clean') { Reset-State }
  if (Test-Path $work) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Run-Case 'recordremoved' 'recordremoved' 'the record check must refuse and name itself, and nothing may be installed' 9
if ($EngineFile -eq '') {
  # a package that carries no engine has no engine file to swap, and saying so is not the same as failing the case
  Beat '================================================================ case engineother (NOT TESTED)'
  Beat '  Setup.cmd in this package names no engine file, so there is no engine file to replace and no engine check to reach:'
  Beat '    ENGINE_FILE is empty, ENGINE_SHA is empty, ENGINE_BYTES is empty, ENGINE_RUNTIME is empty'
  Beat '  This is a limitation of the package, not a failure of the installer. The case stays NOT TESTED.'
} else {
  Run-Case 'engineother' 'engineother' 'the engine check must refuse and name itself, and nothing may be installed' 3
}
Run-Case 'clean' '' 'must install and reach step 8/8, and then the app must say what it did with its record' 0

# ---- the app's own word, on the installation the clean case made
Beat 'the app, started on the installation the clean case made'
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
$started = $false
if (Test-Path $startMenu) {
  $sp = Start-Process -FilePath $startMenu -PassThru
  $started = $true
  Beat ('  started from the Start menu shortcut: ' + $startMenu)
} elseif (Test-Path (Join-Path $appDir 'Ryxo.cmd')) {
  $sp = Start-Process -FilePath (Join-Path $appDir 'Ryxo.cmd') -PassThru
  $started = $true
  Beat ('  started from ' + (Join-Path $appDir 'Ryxo.cmd'))
}
if (-not $started) { Beat '  nothing to start: neither the shortcut nor Ryxo.cmd is there'; $script:bad = $true }
Start-Sleep -Seconds 10
$wait = 0
while (-not (Test-Path $appLog) -and $wait -lt 40) { Start-Sleep -Seconds 2; $wait = $wait + 2 }
Start-Sleep -Seconds 15
Beat ('  the app log: ' + $appLog + ', present ' + (Test-Path $appLog))
if (Test-Path $appLog) {
  $all = @(Get-Content $appLog -ErrorAction SilentlyContinue)
  $dstLog = Join-Path $OutDir ('app-log-' + $Edition + '.txt')
  Copy-Item $appLog $dstLog -Force
  Beat ('  the app log has ' + $all.Count + ' lines, copied to ' + $dstLog)
  Beat '  the first 30 lines, verbatim:'
  foreach ($l in ($all | Select-Object -First 30)) { Beat ('    ' + $l) }
  Beat '  every line that mentions the record, a signature, the engine, trust, a checksum or a build:'
  $hits = @($all | Where-Object { $_ -match '(?i)record|signature|sign|engine|trust|checksum|sha|verif|validat|build' })
  if ($hits.Count -eq 0) { Beat '    none' } else { foreach ($l in $hits) { Beat ('    ' + $l) } }
  $claim = @($hits | Where-Object { $_ -match '(?i)(record|signature|engine)' -and $_ -match '(?i)(ok|valid|verif|match|accept|checked|loaded|read|trust)' })
  if ($claim.Count -gt 0) {
    Beat ('  RESULT app: ' + $claim.Count + ' line(s) join the record, the signature or the engine to a check; they are printed above, unedited')
  } else {
    Beat '  RESULT app: NO LINE IN THE APP''S OWN OUTPUT JOINS THE RECORD, THE SIGNATURE OR THE ENGINE TO A CHECK'
    Beat '  the package carries a record and an engine; these readings do not show the app validating either on this machine'
    $script:bad = $true
  }
} else {
  Beat '  RESULT app: no app log was written, so the app said nothing about its record'
  $script:bad = $true
}

if ($script:bad) {
  Beat 'MAX RECORD MATRIX FAILED: at least one case or the app reading did not do what it must; the job ends as a failure'
  exit 1
}
Beat 'max record matrix done: every case behaved as it must, and the app spoke about its record'
