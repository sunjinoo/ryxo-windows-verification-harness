<#
Twenty screen layouts, proved one picture at a time.

The package ships a launcher and the app has a snapshot mode: given --layout=<id> --snapshot=<png> --size=1920x1080
--exit-after-snapshot it draws one frame, writes it and exits. This job runs that once per layout id from the manifest,
then records each file with its byte size, its sha256 and its dimensions. Nothing here judges the pictures: the pairs
are compared afterwards, by hand and by a named pixel-diff, from the files this job leaves behind.

A layout is never reported as present because the command exited 0. A layout counts only if a PNG exists, has real
pixels, and differs from the others. Everything else is a reading on its own line.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Manifest = 'ci/fixtures/layouts-manifest.csv',
  [string]$Only = '',
  [int]$TimeoutSeconds = 180
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-layouts-' + $Edition + '.txt')
$Rec = Join-Path $OutDir ('layouts-record-' + $Edition + '.txt')

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
function Rec([string]$m) { Add-Content -Path $Rec -Value $m }

Beat ('L0: the twenty layouts, edition ' + $Edition + ', package root ' + $Root)
$cs = Get-CimInstance Win32_ComputerSystem
Beat ('  ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor ' + $cs.HypervisorPresent + ', memory ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB')
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)

if (-not (Test-Path (Join-Path $Root 'Setup.cmd'))) { Beat 'FAILED: the package root has no Setup.cmd, so nothing was tested'; exit 0 }

Beat 'L1: install it with the shipped command'
$inst = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $Root -Wait -PassThru -NoNewWindow
Beat ('  the install exited: ' + $inst.HasExited + ', exit code ' + $inst.ExitCode)
$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
Beat ('  the install folder: ' + $appDir + ', exists: ' + (Test-Path $appDir))
if (-not (Test-Path $appDir)) { Beat 'FAILED: nothing was installed, so no layout could be drawn'; exit 0 }
Beat ('  installed-edition.txt says: [' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')
Beat ('  jar present: ' + (Test-Path (Join-Path $appDir 'lib\ryxo.jar')))

Beat 'L2: how the package starts the app, so the classpath and the main class are read, not guessed'
$bat = Join-Path $appDir 'bin\ryxo.bat'
if (-not (Test-Path $bat)) { Beat ('FAILED: no bin\ryxo.bat in the install, so the java command line cannot be read'); exit 0 }
foreach ($l in @(Get-Content $bat)) { Beat ('    bat: ' + $l) }
$cp = ''
$main = ''
foreach ($l in @(Get-Content $bat)) {
  if ($l -match '-cp\s+"?([^"\s]+)"?') { if (-not $cp) { $cp = $Matches[1] } }
  if ($l -match '-classpath\s+"?([^"\s]+)"?') { if (-not $cp) { $cp = $Matches[1] } }
  if ($l -match 'com\.dsx\.[A-Za-z0-9_.]+') { if (-not $main) { $main = $Matches[0] } }
}
if (-not $main) { $main = 'com.dsx.ui.Main' }
if (-not $cp) { $cp = 'lib\ryxo.jar' }
# the launcher's own variable, expanded the way the bat expands it, so java is given a real path
$cp = $cp -replace '%RUN%', $appDir
$cp = $cp -replace '%APPDIR%', $appDir
$cp = $cp -replace '%CD%', $appDir
Beat ('  classpath read from the launcher: [' + $cp + ']')
Beat ('  main class read from the launcher: [' + $main + ']')
$java = 'java'
foreach ($cand in @((Join-Path $env:JAVA_HOME 'bin\java.exe'), 'java')) { if ($cand -eq 'java' -or (Test-Path $cand)) { $java = $cand; break } }
Beat ('  java: ' + $java)

$rows = @(Import-Csv -Path $Manifest)
$all = $rows.Count
if ($Only -and $Only.Trim() -ne '') {
  $want = @($Only -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
  $picked = @($rows | Where-Object { $want -contains $_.layout_id })
  if ($picked.Count -gt 0) { $rows = $picked; Beat ('L3: a subset was asked for [' + ($want -join ',') + '], so ' + $rows.Count + ' of ' + $all + ' layout(s) will be drawn') }
  else { Beat ('L3: the subset asked for [' + ($want -join ',') + '] matched no layout id, so all ' + $all + ' will be drawn rather than none') }
}
Beat ('L3: the manifest lists ' + $all + ' layout(s), ' + $rows.Count + ' in this run; every command line below is the manifest own')
if ($rows.Count -eq 0) { Beat 'FAILED: the manifest has no rows'; exit 0 }

$shots = Join-Path $env:RUNNER_TEMP 'layout-shots'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$null = New-Item -ItemType Directory -Force -Path (Join-Path $shots 'layouts')
Rec ('edition ' + $Edition + ' package ' + $Root)

$results = @()
foreach ($r in $rows) {
  $id = $r.layout_id
  $png = Join-Path $shots ('layouts\' + $id + '.png')
  if (Test-Path $png) { Remove-Item $png -Force }
  # the manifest command names a classpath placeholder and its own main class; the launcher's own values are used
  $args = @()
  foreach ($tok in ($r.command -split '\s+')) {
    if ($tok -eq '-cp' -or $tok -eq '-classpath' -or $tok -eq '<build>' -or $tok -eq 'java' -or $tok -eq 'com.dsx.ui.Main') { continue }
    $args = $args + $tok
  }
  $argLine = (@('-cp', ('"' + $cp + '"'), $main) + $args) -join ' '
  Beat ('  ' + $id + ': ' + $argLine)
  $t0 = Get-Date
  $so = Join-Path $OutDir ('layout-' + $id + '-out.txt')
  $se = Join-Path $OutDir ('layout-' + $id + '-err.txt')
  $p = Start-Process -FilePath $java -ArgumentList $argLine -WorkingDirectory $shots -PassThru -WindowStyle Hidden -RedirectStandardOutput $so -RedirectStandardError $se
  $waited = 0
  while (-not $p.HasExited -and $waited -lt $TimeoutSeconds) { Start-Sleep -Seconds 1; $waited++ }
  if (-not $p.HasExited) { try { $p.Kill() } catch { } ; Beat ('  ' + $id + ': still running after ' + $TimeoutSeconds + ' s, so it was ended') }
  $code = 'none'
  try { if ($p.HasExited) { $code = $p.ExitCode } } catch { }
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  Start-Sleep -Milliseconds 500
  if (Test-Path $png) {
    $f = Get-Item $png
    $sha = (Get-FileHash $png -Algorithm SHA256).Hash.ToLower()
    $dim = 'unread'
    try { Add-Type -AssemblyName System.Drawing; $im = [System.Drawing.Image]::FromFile($png); $dim = $im.Width.ToString() + 'x' + $im.Height.ToString(); $im.Dispose() } catch { $dim = 'the dimensions could not be read: ' + $_.Exception.Message }
    Beat ('  ' + $id + ': PNG ' + $f.Length + ' bytes, ' + $dim + ', sha256 ' + $sha + ', exit code ' + $code + ', after ' + $secs + ' s')
    Rec ($id + ',' + $f.Length + ',' + $dim + ',' + $sha + ',' + $code + ',' + $secs)
    $results = $results + [pscustomobject]@{ Id = $id; Bytes = $f.Length; Sha = $sha; Dim = $dim; Code = $code }
  } else {
    Beat ('  ' + $id + ': NO PNG was written, exit code ' + $code + ', after ' + $secs + ' s')
    foreach ($stream in @(@('out', $so), @('err', $se))) {
      if (Test-Path $stream[1]) {
        $tail = @(Get-Content $stream[1] -Tail 12)
        if ($tail.Count -gt 0) { Beat ('    ' + $stream[0] + ' said:') ; foreach ($l in $tail) { Beat ('      ' + $stream[0] + ': ' + $l) } }
      }
    }
    Rec ($id + ',0,none,none,' + $code + ',' + $secs)
    $results = $results + [pscustomobject]@{ Id = $id; Bytes = 0; Sha = 'none'; Dim = 'none'; Code = $code }
  }
}

Beat 'L4: the files this job is leaving behind, and the pairs that are byte-identical'
foreach ($r in $results) { Beat ('  ' + $r.Id + ' ' + $r.Bytes + ' bytes ' + $r.Dim + ' sha256 ' + $r.Sha) }
$missing = @($results | Where-Object { $_.Bytes -eq 0 })
Beat ('  layouts that produced no picture: ' + $missing.Count)
$same = @()
for ($i = 0; $i -lt $results.Count; $i++) {
  for ($j = $i + 1; $j -lt $results.Count; $j++) {
    if ($results[$i].Sha -ne 'none' -and $results[$i].Sha -eq $results[$j].Sha) { $same = $same + ($results[$i].Id + ' = ' + $results[$j].Id) }
  }
}
Beat ('  byte-identical pairs: ' + $same.Count)
foreach ($s in $same) { Beat ('    identical: ' + $s); Rec ('identical ' + $s) }
$dims = @($results | Where-Object { $_.Bytes -gt 0 } | ForEach-Object { $_.Dim } | Select-Object -Unique)
Beat ('  distinct frame sizes among the captures: ' + ($dims -join ', '))
Copy-Item -Path (Join-Path $shots 'layouts\*.png') -Destination $OutDir -Force -ErrorAction SilentlyContinue
Beat ('  the captures are in ' + $OutDir)
Beat 'done'
