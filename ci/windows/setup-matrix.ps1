<#
The package's own installer, tested rather than trusted.

Four cases, each from its own freshly extracted copy of the same package, on a machine that starts with no install
of the app:

  flipped   lib\ryxo.jar with one byte changed inside it. Setup must refuse it and must install nothing.
  otherjar  lib\ryxo.jar replaced by a different jar under the same name, with a build record beside it that names
            that jar, so the record cannot be the reason for a refusal. Setup must refuse it on the jar checksum
            and must install nothing.
  removed   lib\ryxo.jar deleted. Setup must refuse it and must install nothing.
  step5     a file standing where the install folder would go and another where its .old backup would go, so the
            step 5 move cannot succeed. This is the only case that reaches the failure after the copy is made, and
            it is the only way to see which line Setup prints about the partial copy it leaves behind.
  clean     the package as it ships. Setup must install and reach step 8/8.

The refusing cases run first, so the machine is clean when they are judged, and the installing case runs last so
nothing has to be uninstalled afterwards. Each case prints its exit code and the exact lines Setup printed.
The script exits 1 when any case's outcome contradicts what it must be, so a green job means every case behaved.

Nothing here asserts a pass; every line is a reading, and the exit code is the one verdict.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-setupmatrix-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$setupLog = Join-Path $env:TEMP 'ryxo-setup.log'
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

function Staging-Report([string]$name) {
  # what a refusal left on disk: the step 4 refusal happens after the package has been copied to Ryxo-staging
  $st = Join-Path $env:LOCALAPPDATA 'Ryxo-staging'
  if (-not (Test-Path $st)) { Beat ('  staging folder after ' + $name + ': absent'); return }
  $files = @(Get-ChildItem $st -Recurse -File -ErrorAction SilentlyContinue)
  $bytes = 0
  foreach ($f in $files) { $bytes += $f.Length }
  Beat ('  staging folder after ' + $name + ': PRESENT at ' + $st + ', ' + $files.Count + ' files, ' + $bytes + ' bytes')
  $top = @(Get-ChildItem $st -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  Beat ('    top level: ' + ($top -join ', '))
  $sj = Join-Path $st 'lib\ryxo.jar'
  if (Test-Path $sj) {
    Beat ('    the jar inside it: ' + (Get-FileHash $sj -Algorithm SHA256).Hash.ToLower() + ', ' + (Get-Item $sj).Length + ' bytes')
  } else {
    Beat '    no lib\ryxo.jar inside it'
  }
  foreach ($f in ($files | Sort-Object Length -Descending | Select-Object -First 8)) {
    Beat ('    ' + ($f.FullName.Substring($st.Length)) + ' ' + $f.Length + ' bytes')
  }
}

function Reset-State {
  # puts the machine back to no install, whatever the case before it left, so the next case is judged from nothing
  $s = Install-State
  if ($s.app_dir -or $s.start_menu_link -or $s.uninstall_entry -ne '' -or $s.staging_folder) {
    Beat '  putting the machine back to no install before the next case'
    foreach ($p in @($appDir, ($appDir + '.old'), (Join-Path $env:LOCALAPPDATA 'Ryxo-staging'))) {
      if (Test-Path $p) {
        # a case may have denied this account delete on the path; lift that first or the removal cannot happen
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
    $null = Show-State 'after the removal'
  }
}

function Run-Case([string]$name, [string]$tamper, [string]$expect, $expectExit) {
  Beat ('================================================================ case ' + $name + ' (' + $expect + ')')
  $work = Join-Path $env:RUNNER_TEMP ('case-' + $name)
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  Copy-Item -Path $Root -Destination $work -Recurse -Force
  $jar = Join-Path $work 'lib\ryxo.jar'
  Beat ('  a fresh copy of the package: ' + $work)
  Beat ('  files in the copy: ' + (@(Get-ChildItem $work -Recurse -File).Count))
  if ($tamper -eq 'flipped') {
    if (-not (Test-Path $jar)) { Beat '  the jar is not in the package, so this case cannot be set up'; $script:bad = $true; return }
    $before = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    $bytes = [System.IO.File]::ReadAllBytes($jar)
    $off = [int]($bytes.Length / 2)
    $old = $bytes[$off]
    $bytes[$off] = [byte]($old -bxor 0xFF)
    [System.IO.File]::WriteAllBytes($jar, $bytes)
    $after = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    Beat ('  one byte inside lib\ryxo.jar flipped at offset ' + $off + ' of ' + $bytes.Length + ': 0x' + $old.ToString('x2') + ' -> 0x' + $bytes[$off].ToString('x2'))
    Beat ('  the jar before: ' + $before)
    Beat ('  the jar after:  ' + $after)
  }
  if ($tamper -eq 'otherjar') {
    if (-not (Test-Path $jar)) { Beat '  the jar is not in the package, so this case cannot be set up'; $script:bad = $true; return }
    $donor = @(Get-ChildItem (Join-Path $work 'lib') -Filter '*.jar' -File | Where-Object { $_.Name -ne 'ryxo.jar' } | Sort-Object Length -Descending | Select-Object -First 1)
    if ($donor.Count -eq 0) { Beat '  no other jar in lib to put in its place, so this case cannot be set up'; $script:bad = $true; return }
    $orig = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    Copy-Item $donor[0].FullName $jar -Force
    $now = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    Beat ('  lib\ryxo.jar replaced by ' + $donor[0].Name + ', under the same name')
    Beat ('  the jar before: ' + $orig + ' (' + (Get-Item $donor[0].FullName).Length + ' bytes for the donor)')
    Beat ('  the jar after:  ' + $now + ' (' + (Get-Item $jar).Length + ' bytes)')
    $rec = [ordered]@{
      product = 'RYXO'; edition = $Edition.ToLower(); version = '2.0.0'; source_commit = 'test-case-otherjar'
      jar_sha256 = $now; publicKey = ''; signature = ''
    }
    $recPath = Join-Path $work 'build-record.json'
    ($rec | ConvertTo-Json -Compress) | Set-Content -Path $recPath -Encoding utf8 -NoNewline
    Beat ('  a build record written beside it naming that jar: ' + $recPath)
    Beat ('    ' + (Get-Content $recPath -Raw))
    Beat '    the record is not signed: this case tests the installer''s jar check, not the app''s trust chain'
  }
  if ($tamper -eq 'recordnames') {
    # the gap between the two checks: the record satisfies the record check because it names JAR_SHA,
    # while the jar on disk is a different file. Only the jar checksum can refuse this.
    if (-not (Test-Path $jar)) { Beat '  the jar is not in the package, so this case cannot be set up'; $script:bad = $true; return }
    $donor = @(Get-ChildItem (Join-Path $work 'lib') -Filter '*.jar' -File | Where-Object { $_.Name -ne 'ryxo.jar' } | Sort-Object Length -Descending | Select-Object -First 1)
    if ($donor.Count -eq 0) { Beat '  no other jar in lib to put in its place, so this case cannot be set up'; $script:bad = $true; return }
    $orig = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    $setupText = Get-Content (Join-Path $work 'Setup.cmd') -Raw
    $cutWith = ''
    if ($setupText -match 'set "JAR_SHA=([0-9a-fA-F]{64})"') { $cutWith = $Matches[1].ToLower() }
    Copy-Item $donor[0].FullName $jar -Force
    $now = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
    Beat ('  lib\ryxo.jar replaced by ' + $donor[0].Name + ', under the same name')
    Beat ('  the jar before: ' + $orig)
    Beat ('  the jar after:  ' + $now)
    Beat ('  the checksum this Setup was cut with, read from its own line: ' + $cutWith)
    if ($cutWith -eq '') { Beat '  Setup.cmd does not carry a readable JAR_SHA, so this case cannot be set up'; $script:bad = $true; return }
    $rec = [ordered]@{
      product = 'RYXO'; edition = $Edition.ToLower(); version = '2.0.0'; source_commit = 'test-case-recordnames'
      jar_sha256 = $cutWith; publicKey = ''; signature = ''
    }
    $recPath = Join-Path $work 'build-record.json'
    ($rec | ConvertTo-Json -Compress) | Set-Content -Path $recPath -Encoding utf8 -NoNewline
    Beat ('  a build record beside it naming the checksum the Setup was cut with, so the record check is satisfied: ' + $recPath)
  }
  if ($tamper -eq 'removed') {
    if (Test-Path $jar) {
      $before = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
      Remove-Item $jar -Force
      Beat ('  lib\ryxo.jar removed; it was ' + $before)
    } else {
      Beat '  lib\ryxo.jar was already absent'
    }
    Beat ('  lib\ryxo.jar is there now: ' + (Test-Path $jar))
    Beat ('  files in the copy after the removal: ' + (@(Get-ChildItem $work -Recurse -File).Count))
  }
  $preSeeded = $false
  if ($tamper -eq 'step5') {
    # :promote renames an existing install folder aside before it moves the copy in, so a folder seeded at that path
    # is simply moved out of the way and the install goes through. Two files in those two paths cannot be renamed
    # aside and cannot receive a folder, so the move fails on the spot and the failure branch after the copy runs.
    # A file standing at the install path is not enough: :promote moves it aside and installs (measured, run
    # 48691985075). What stops both halves of :promote is a permission the account does not have: deleting the
    # folder (the rename aside) and adding a child to it (moving the staged copy in). No lock, no timing.
    $preSeeded = $true
    $oldPath = $appDir + '.old'
    foreach ($p in @($appDir, $oldPath)) {
      if (Test-Path $p) {
        $null = & icacls $p /remove:d "$env:COMPUTERNAME\$env:USERNAME" 2>&1
        Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue
      }
    }
    New-Item -ItemType Directory -Path $appDir -Force | Out-Null
    Set-Content -Path (Join-Path $appDir 'installed-edition.txt') -Value 'a previous installation, left here by the case' -Encoding ascii
    $me = "$env:COMPUTERNAME\$env:USERNAME"
    $aclOut = (& icacls $appDir /inheritance:r /grant:r "${me}:(OI)(CI)F" /deny "${me}:(DE,WD,AD)" 2>&1 | Out-String).Trim()
    Beat ('  the install folder is there with a previous installation in it: ' + $appDir)
    Beat ('  this account is denied delete and add-child on it: ' + $me)
    Beat ('    icacls: ' + $aclOut)
    Beat '  so the rename aside cannot happen and the staged copy cannot be moved in; the failure after the copy is what runs'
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
  foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue) + @(Get-Content $setupLog -ErrorAction SilentlyContinue)) {
    if ($l -match 'partial copy') { Beat ('  the line about the partial copy, verbatim: ' + $l) }
  }
  $afterState = Show-State 'after the install'
  Staging-Report $name
  $reached8 = $false
  foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { if ($l -match '\[8/8\]') { $reached8 = $true } }
  $installed = ($afterState.installed_jar -or $afterState.start_menu_link -or $afterState.edition_file -ne '' -or $afterState.uninstall_entry -ne '')
  if (-not $preSeeded) { $installed = ($installed -or $afterState.app_dir) }
  Beat ('  reached step 8/8: ' + $reached8 + '; exit code ' + $p.ExitCode + '; anything installed: ' + $installed)
  if ($name -eq 'clean') {
    if ($p.ExitCode -eq 0 -and $reached8 -and $afterState.installed_jar) {
      Beat '  RESULT clean: installed, and the log reached step 8/8'
    } else {
      Beat '  RESULT clean: THE PACKAGE AS IT SHIPS DID NOT INSTALL - see the lines above'
      $script:bad = $true
    }
  } else {
    if ($installed) {
      if ($preSeeded) {
        Beat ('  RESULT ' + $name + ': IT INSTALLED over the state this case set up, so the failure this case exists to reach was not reached')
      } else {
        Beat ('  RESULT ' + $name + ': REFUSED BUT SOMETHING WAS INSTALLED - the check fails open, which is a failure')
      }
      $script:bad = $true
    } else {
      Beat ('  RESULT ' + $name + ': refused, and nothing was installed')
    }
  }
  if ($null -ne $expectExit) {
    if ($p.ExitCode -eq $expectExit) {
      Beat ('  the exit code is the one sent for this case: ' + $expectExit)
    } else {
      Beat ('  THE EXIT CODE IS NOT THE ONE SENT FOR THIS CASE: expected ' + $expectExit + ', got ' + $p.ExitCode + ' - the lines above say what it did instead')
      $script:bad = $true
    }
  }
  if ($name -ne 'clean') { Reset-State }
  if (Test-Path $work) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Beat 'the Setup.cmd matrix: what the package''s own installer does with a good jar, a changed jar, a different jar and no jar'
Beat ('  package root: ' + $Root + '; edition: ' + $Edition)
Beat ('  Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Beat ('  the machine: ' + [System.Environment]::OSVersion.VersionString + '; user ' + $env:USERNAME)
$null = Show-State 'at the start'

Run-Case 'flipped'  'flipped'  'must be refused on the jar checksum at step 2 and must install nothing' 3
Run-Case 'otherjar' 'otherjar' 'a different jar under the same name, with a record naming it, must be refused on the jar checksum and must install nothing' 3
Run-Case 'recordnames' 'recordnames' 'a different jar under the same name, with a record that satisfies the record check, must be refused on the jar checksum and must install nothing' 3
Run-Case 'removed'  'removed'  'must be refused at step 1 and must install nothing' 2
Run-Case 'step5'    'step5'    'must be refused at step 5, with the copy made and then dealt with, and must install nothing' 6
Run-Case 'clean'    ''         'must install and reach step 8/8' 0

if ($script:bad) {
  Beat 'MATRIX FAILED: at least one case behaved against what it must be; the job ends as a failure'
  exit 1
}
Beat 'matrix done: every case behaved as it must'
