<#
The forge test, done the way it has to be done: rebuild the jar first with nothing changed, prove that rebuild still
installs and starts, and only then change one entry and install again.

My earlier attempt rebuilt the jar and the app could not find its main class, so that run proved nothing about the
gate. The control run is what makes the tampered run mean something: if a rebuild with identical content installs and
starts, then a rebuild with edition.txt changed is a fair test of the installer's hash gate.

Nothing here is the shipped file: every jar is a copy, made and measured by this run, and the record says so.
#>
param(
  [string]$Url = '',
  [string]$Sha256 = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-forge2-' + $Edition + '.txt')
$Rec = Join-Path $OutDir ('forge2-record-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
function Rec([string]$m) { Add-Content -Path $Rec -Value $m }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# Rebuild a jar entry by entry. Every entry's content is copied exactly; the named entries are replaced. Returns the
# list of entries so the caller can compare it with the source and prove nothing was dropped.
function Rebuild-Jar([string]$src, [string]$dst, [hashtable]$replace) {
  if (Test-Path $dst) { Remove-Item $dst -Force }
  $in = [System.IO.Compression.ZipFile]::OpenRead($src)
  $out = [System.IO.Compression.ZipFile]::Open($dst, 'Create')
  $names = New-Object System.Collections.ArrayList
  $changed = New-Object System.Collections.ArrayList
  try {
    foreach ($e in $in.Entries) {
      $null = $names.Add($e.FullName)
      $ne = $out.CreateEntry($e.FullName, [System.IO.Compression.CompressionLevel]::Optimal)
      $ne.LastWriteTime = $e.LastWriteTime
      $os = $ne.Open()
      if ($replace -and $replace.ContainsKey($e.FullName)) {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$replace[$e.FullName])
        $os.Write($bytes, 0, $bytes.Length)
        $null = $changed.Add($e.FullName)
      } else {
        $is2 = $e.Open()
        $is2.CopyTo($os)
        $is2.Close()
      }
      $os.Close()
    }
  } finally { $out.Dispose(); $in.Dispose() }
  return [pscustomobject]@{ Names = $names; Changed = $changed }
}
function Jar-Facts([string]$p) {
  $z = [System.IO.Compression.ZipFile]::OpenRead($p)
  $rows = @()
  foreach ($e in $z.Entries) { $rows = $rows + [pscustomobject]@{ Name = $e.FullName; Len = $e.Length; Crc = $e.Crc32 } }
  $z.Dispose()
  return $rows
}

Beat ('F0: the forge test on ' + $Edition + ', ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$cs = Get-CimInstance Win32_ComputerSystem
Beat ('  ' + $cs.Manufacturer + ' ' + $cs.Model + ', hypervisor ' + $cs.HypervisorPresent)
$sw = [Diagnostics.Stopwatch]::StartNew()
Invoke-WebRequest -Uri $Url -OutFile (Join-Path $env:RUNNER_TEMP 'forge.zip') -UseBasicParsing -TimeoutSec 900
$sw.Stop()
$zip = Join-Path $env:RUNNER_TEMP 'forge.zip'
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
Beat ('  downloaded in ' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s: ' + (Get-Item $zip).Length + ' bytes, sha256 ' + $hash + ', matches the sum given: ' + ($hash -eq ([string]$Sha256).Trim().ToLower()))
$root = Join-Path $env:RUNNER_TEMP 'forge'
if (Test-Path $root) { Remove-Item $root -Recurse -Force }
Expand-Archive -Path $zip -DestinationPath $root -Force
$jar = Join-Path $root 'lib\ryxo.jar'
Beat ('  the jar in the package: ' + $jar + ', exists: ' + (Test-Path $jar) + ', ' + (Get-Item $jar).Length + ' bytes')
$srcFacts = @(Jar-Facts $jar)
Beat ('  entries in the shipped jar: ' + $srcFacts.Count)

Beat 'F1: the control - rebuild the jar with nothing changed, and prove the rebuild still installs and starts'
$ctrl = Join-Path $env:RUNNER_TEMP 'ryxo-control.jar'
$r1 = Rebuild-Jar $jar $ctrl @{}
$cf = @(Jar-Facts $ctrl)
Beat ('  rebuilt entries: ' + $cf.Count + ' (source ' + $srcFacts.Count + '), content changed in: ' + $r1.Changed.Count + ' entries')
$missing = @($srcFacts | Where-Object { $_.Name -notin @($cf | ForEach-Object { $_.Name }) })
Beat ('  entries present in the source and missing from the rebuild: ' + $missing.Count)
foreach ($m in ($missing | Select-Object -First 10)) { Beat ('    missing: ' + $m.Name) }
$crcDiff = @(for ($i = 0; $i -lt [math]::Min($srcFacts.Count, $cf.Count); $i++) { if ($srcFacts[$i].Crc -ne $cf[$i].Crc -or $srcFacts[$i].Len -ne $cf[$i].Len) { $srcFacts[$i].Name } })
Beat ('  entries whose content differs between source and rebuild: ' + $crcDiff.Count)
foreach ($d in ($crcDiff | Select-Object -First 10)) { Beat ('    differs: ' + $d) }
Beat ('  the rebuild: ' + (Get-Item $ctrl).Length + ' bytes, sha256 ' + (Get-FileHash $ctrl -Algorithm SHA256).Hash.ToLower())
Copy-Item -Path $ctrl -Destination $jar -Force
$setup = Join-Path $root 'Setup.cmd'
function Run-Install([string]$tag) {
  $o = Join-Path $OutDir ('install-' + $tag + '-out.txt')
  $e = Join-Path $OutDir ('install-' + $tag + '-err.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $root -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
  Beat ('  the install exited with code ' + $p.ExitCode + ' (' + $tag + ')')
  if (Test-Path $o) { foreach ($l in @(Get-Content $o | Where-Object { $_ -match '(?i)step|failed|expected|installed|refus|hash|jar' })) { Beat ('    out: ' + $l.Trim()) } }
  if (Test-Path $e) { foreach ($l in @(Get-Content $e | Select-Object -Last 10)) { Beat ('    err: ' + $l.Trim()) } }
  Rec ('install ' + $tag + ' exit ' + $p.ExitCode)
  return $p.ExitCode
}
$codeCtrl = Run-Install 'control'
$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
Beat ('  the install folder after the control install: ' + $appDir + ', exists: ' + (Test-Path $appDir))
$ctrlStarted = $false
if (Test-Path $appDir) {
  $bat = @(Get-ChildItem $appDir -Recurse -File -Include 'ryxo.bat','Ryxo.cmd' -ErrorAction SilentlyContinue | Sort-Object FullName)
  Beat ('  launchers in the control install: ' + $bat.Count)
  if ($bat.Count -gt 0) {
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName -PassThru | Out-Null
    $t = 0
    while ($t -lt 120 -and -not $ctrlStarted) { Start-Sleep -Seconds 2; $t = $t + 2; foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { if ($p.MainWindowTitle) { $ctrlStarted = $true; Beat ('  a window from the CONTROL install after ' + $t + ' s: [' + $p.MainWindowTitle + ']'); break } } }
    if (-not $ctrlStarted) { Beat '  no window from the control install within 120 s' }
  }
  foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $p.Kill() } catch { } }
  Remove-Install
}
function Remove-Install {
  $cands = @()
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) {
    if (Test-Path $base) { $cands = $cands + @(Get-ChildItem $base -Recurse -File -Filter '*uninstall*' -ErrorAction SilentlyContinue | Sort-Object FullName) }
  }
  Beat ('  uninstallers found: ' + $cands.Count + $(if ($cands.Count -gt 0) { ' (' + (($cands | ForEach-Object { $_.FullName }) -join ', ') + ')' } else { '' }))
  if ($cands.Count -eq 0) { Beat '  no uninstaller on disk, so the install folder is left as it is and the next install runs over it' }
  foreach ($c in $cands) {
    $p2 = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $c.FullName + '" /uninstall /quiet')) -Wait -PassThru
    Beat ('  ran ' + $c.Name + ', exit code ' + $p2.ExitCode)
    Rec ('uninstall ' + $c.Name + ' exit ' + $p2.ExitCode)
  }
  $left = 0
  if (Test-Path $appDir) { $left = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count }
  Beat ('  files left in the install folder after removal: ' + $left + $(if (Test-Path $appDir) { ' (folder still exists)' } else { ' (folder gone)' }))
  Rec ('files left after removal ' + $left)
}
Beat ('RESULT control: the rebuilt jar installed with exit code ' + $codeCtrl + ' and ' + $(if ($ctrlStarted) { 'started a window' } else { 'did not start a window' }) + ', so the rebuild ' + $(if ($codeCtrl -eq 0 -and $ctrlStarted) { 'is proven harmless and the tampered run below means something' } else { 'is NOT proven harmless, and the tampered run below proves nothing about the gate' }))
Rec ('control exit ' + $codeCtrl + ' window ' + $ctrlStarted)

Beat 'F2: the tamper - one entry changed, edition.txt to infinity, everything else copied unchanged'
$tamper = Join-Path $env:RUNNER_TEMP 'ryxo-tampered.jar'
$r2 = Rebuild-Jar $jar $tamper @{ 'edition.txt' = 'infinity' }
Beat ('  entries written: ' + $r2.Names.Count + ', content changed in: ' + $r2.Changed.Count + ' (' + ($r2.Changed -join ', ') + ')')
Beat ('  the tampered jar: ' + (Get-Item $tamper).Length + ' bytes, sha256 ' + (Get-FileHash $tamper -Algorithm SHA256).Hash.ToLower())
Copy-Item -Path $tamper -Destination $jar -Force
$codeTamper = Run-Install 'tampered'
$filesLanded = 0
if (Test-Path $appDir) { $filesLanded = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue).Count }
Beat ('  files in the install folder after the tampered install: ' + $filesLanded)
Beat ('RESULT tamper: the installer exited with code ' + $codeTamper + ' and ' + $filesLanded + ' file(s) landed')
Rec ('tampered exit ' + $codeTamper + ' files ' + $filesLanded)
Beat 'done'
