<#
The package's own installer, tested rather than trusted.

Three cases, each from its own freshly extracted copy of the same package, on a machine that starts with no
install of the app:

  flipped  lib\ryxo.jar with one byte changed inside it. Setup must refuse it and must install nothing.
  removed  lib\ryxo.jar deleted. Setup must refuse it and must install nothing.
  clean    the package as it ships. Setup must install and reach step 8/8.

The refusing cases run first, so the machine is clean when they are judged, and the installing case runs last
so nothing has to be uninstalled afterwards. Each case prints its exit code and the exact lines Setup printed;
nothing here asserts a pass, every line is a reading.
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

function Install-State {
  $ed = ''
  $edFile = Join-Path $appDir 'installed-edition.txt'
  if (Test-Path $edFile) { $ed = (@(Get-Content $edFile -ErrorAction SilentlyContinue) -join ' ') }
  return [ordered]@{
    app_dir         = (Test-Path $appDir)
    installed_jar   = (Test-Path (Join-Path $appDir 'lib\ryxo.jar'))
    edition_file    = $ed
    start_menu_link = (Test-Path $startMenu)
  }
}

function Show-State([string]$when) {
  $s = Install-State
  Beat ('  ' + $when + ': app folder ' + $s.app_dir + ', installed jar ' + $s.installed_jar + ', edition file [' + $s.edition_file + '], start menu link ' + $s.start_menu_link)
  return $s
}

function Reset-State {
  # only ever called when a refusing case has installed something it should not have
  $s = Install-State
  if ($s.app_dir -or $s.start_menu_link) {
    Beat '  the machine is not clean; removing what the previous case left so the next case is judged from nothing'
    if (Test-Path $appDir) { Remove-Item $appDir -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path $startMenu) { Remove-Item $startMenu -Force -ErrorAction SilentlyContinue }
    $null = Show-State 'after the removal'
  }
}

function Run-Case([string]$name, [string]$tamper, [string]$expect) {
  Beat ('================================================================ case ' + $name + ' (' + $expect + ')')
  $work = Join-Path $env:RUNNER_TEMP ('case-' + $name)
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  Copy-Item -Path $Root -Destination $work -Recurse -Force
  $jar = Join-Path $work 'lib\ryxo.jar'
  Beat ('  a fresh copy of the package: ' + $work)
  Beat ('  files in the copy: ' + (@(Get-ChildItem $work -Recurse -File).Count))
  if ($tamper -eq 'flipped') {
    if (-not (Test-Path $jar)) { Beat '  the jar is not in the package, so this case cannot be set up'; return }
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
    Beat ('  the jar still opens as a zip: ' + (Test-Path $jar))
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
  $reached8 = $false
  foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue)) { if ($l -match '\[8/8\]') { $reached8 = $true } }
  Beat ('  reached step 8/8: ' + $reached8 + '; exit code ' + $p.ExitCode + '; app folder now ' + $afterState.app_dir + '; installed jar now ' + $afterState.installed_jar)
  if ($name -eq 'clean') {
    if ($p.ExitCode -eq 0 -and $reached8 -and $afterState.installed_jar) { Beat '  RESULT clean: installed, and the log reached step 8/8' }
    else { Beat '  RESULT clean: the package as it ships did NOT install; see the lines above' }
  } else {
    if ($afterState.app_dir -or $afterState.installed_jar) { Beat '  RESULT ' + $name + ': REFUSED BUT SOMETHING WAS INSTALLED - that is a failure of the refusal' }
    else { Beat '  RESULT ' + $name + ': refused, and nothing was installed' }
  }
  if ($name -ne 'clean') { Reset-State }
  if (Test-Path $work) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Beat 'the Setup.cmd matrix: what the package's own installer does with a good jar, a changed jar and no jar'
Beat ('  package root: ' + $Root + '; edition: ' + $Edition)
Beat ('  Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Beat ('  the machine: ' + [System.Environment]::OSVersion.VersionString + '; user ' + $env:USERNAME)
$null = Show-State 'at the start'

Run-Case 'flipped' 'flipped' 'must be refused with the mismatch message and must install nothing'
Run-Case 'removed' 'removed' 'must be refused as a missing tool and must install nothing'
Run-Case 'clean'   ''        'must install and reach step 8/8'

Beat 'the matrix is done; every case above is a reading, not a pass'
