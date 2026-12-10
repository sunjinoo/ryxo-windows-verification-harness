<#
The trust chain on a real Windows install.

A package built from a branch arrives as a workflow artifact, never from a release. It is installed the way a buyer
installs it - the folder as it came out of the zip, Setup.cmd /install <edition> /quiet - and then the application's
own checks are driven on that installed copy with no JVM properties set anywhere.

One case per run, chosen by -Tamper, so each case gets a clean machine and its own record:

  none          the package exactly as it was built: the record must be present, parse, name the pinned key, verify
                against it, and the app must report the record as trusted
  modified      one field inside the record changed, signature left alone: the signature must fail
  otherkey      the same payload re-signed with a freshly generated Ed25519 key: it must fail, not verify against
                the pinned key
  badsig        one character of the signature changed: it must fail
  algmismatch   the algorithm field changed to one the record's signature is not: it must be refused
  missing       the record removed: it must be refused, not degraded
  engine        one engine file altered inside an Infinity package: the app must refuse it at run time

Nothing here asserts a pass. Every line is a reading: the bytes, the hash, the installer's exit code, the app's own
words, the process exit code, whether a window appeared, and the screen at that moment. When the build does not yet
expose a surface this script can drive, it says so and reports what the app did instead - it does not invent a result.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,          # the extracted package, exactly as the artifact carried it
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [ValidateSet('none', 'modified', 'otherkey', 'badsig', 'algmismatch', 'missing', 'engine')]
  [string]$Tamper = 'none',
  [string]$Source = ''                                   # provenance label: repository, run id, artifact name
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-trust-' + $Tamper + '.txt')
if (Test-Path $Hb) { Remove-Item $Hb -Force }

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Shot([string]$name) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $p = Join-Path $OutDir $name
    $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Beat ('  captured ' + $p)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}

function Sha256([string]$path) {
  if (-not (Test-Path $path)) { return '' }
  return (Get-FileHash $path -Algorithm SHA256).Hash.ToLower()
}

$appDir    = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfgDir    = Join-Path $env:APPDATA 'Ryxo'
$appLog    = Join-Path $cfgDir 'logs\ryxo.log'
$instLog   = Join-Path $env:LOCALAPPDATA 'Ryxo-install.log'
$recordNames = @('build-record.json', 'buildrecord.json', 'BUILD-RECORD.json')

function Find-Record([string]$dir) {
  foreach ($n in $recordNames) {
    $p = Join-Path $dir $n
    if (Test-Path $p) { return $p }
  }
  $hit = Get-ChildItem -Path $dir -Recurse -File -Depth 2 -ErrorAction SilentlyContinue |
    Where-Object { $recordNames -contains $_.Name.ToLower() } | Select-Object -First 1
  if ($hit) { return $hit.FullName }
  return $null
}

function Show-Record([string]$path) {
  if (-not $path) { Beat '  no build record anywhere in the package (looked for build-record.json at the root and two levels down)'; return }
  Beat ('  record: ' + $path + ', ' + (Get-Item $path).Length + ' bytes, sha256 ' + (Sha256 $path))
  try {
    $j = Get-Content $path -Raw | ConvertFrom-Json
    foreach ($p in $j.PSObject.Properties) {
      $v = [string]$p.Value
      if ($v.Length -gt 160) { $v = $v.Substring(0, 160) + '...(' + $v.Length + ' chars)' }
      Beat ('    ' + $p.Name + ' = ' + $v)
    }
  } catch { Beat ('  the record did not parse as JSON: ' + $_.Exception.Message) }
}

function Clean-State {
  Beat '  cleaning: stopping any Ryxo process, removing the install folder and the settings folder'
  Get-Process -Name 'Ryxo', 'javaw' -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch { } }
  Start-Sleep -Seconds 2
  foreach ($d in @($appDir, $cfgDir)) {
    if (Test-Path $d) { try { Remove-Item $d -Recurse -Force -ErrorAction Stop; Beat ('    removed ' + $d) } catch { Beat ('    could not remove ' + $d + ': ' + $_.Exception.Message) } }
  }
}

# ---------------------------------------------------------------- the case setup
Beat ('case: ' + $Tamper + '; edition ' + $Edition)
if ($Source) { Beat ('source: ' + $Source) }
Beat ('  the package folder: ' + $Root)
Beat ('  files in it: ' + (@(Get-ChildItem $Root -Recurse -File -ErrorAction SilentlyContinue).Count))
$setup = Join-Path $Root 'Setup.cmd'
Beat ('  Setup.cmd present: ' + (Test-Path $setup))
if (Test-Path $setup) { Beat ('  Setup.cmd sha256: ' + (Sha256 $setup)) }

$rec = Find-Record $Root
Show-Record $rec

if ($Tamper -eq 'missing') {
  if ($rec) { Remove-Item $rec -Force; Beat ('  removed the record: ' + $rec) } else { Beat '  there was no record to remove, so this case cannot show anything' }
}

if ($Tamper -eq 'modified' -or $Tamper -eq 'badsig' -or $Tamper -eq 'algmismatch') {
  if (-not $rec) {
    Beat '  no record to tamper with, so this case cannot show anything'
  } else {
    $raw = Get-Content $rec -Raw
    $j = $raw | ConvertFrom-Json
    $props = @($j.PSObject.Properties.Name)
    Beat ('  the record names these fields: ' + ($props -join ', '))

    # the signature field, whatever it is called
    $sigName = $props | Where-Object { $_ -match '(?i)^(sig|signature|sig_b64|signature_ed25519|ed25519|sigHex|signatureHex)$' } | Select-Object -First 1
    if (-not $sigName) { $sigName = $props | Where-Object { $_ -match '(?i)sig' } | Select-Object -First 1 }
    $algName = $props | Where-Object { $_ -match '(?i)^(alg|algorithm|sig_alg|signature_algorithm|scheme)$' } | Select-Object -First 1
    Beat ('  the field holding the signature looks like [' + $sigName + ']; the algorithm field looks like [' + $algName + ']')

    if ($Tamper -eq 'modified') {
      # change a value that is not the signature and not the algorithm
      $target = $props | Where-Object { $_ -ne $sigName -and $_ -ne $algName -and $j.$_ -is [string] -and ([string]$j.$_).Length -gt 0 } | Select-Object -First 1
      if ($target) {
        $old = [string]$j.$target
        $j.$target = $old + '-tampered'
        Beat ('  changed field [' + $target + '] from [' + $old + '] to [' + $j.$target + '], signature left as it was')
      } else { Beat '  no string field other than the signature to change; this case cannot show anything' }
    }
    if ($Tamper -eq 'badsig' -and $sigName) {
      $s = [string]$j.$sigName
      if ($s.Length -gt 8) {
        $mid = [int]($s.Length / 2)
        $c = $s[$mid]
        $repl = if ($c -eq 'A') { 'B' } else { 'A' }
        $j.$sigName = $s.Substring(0, $mid) + $repl + $s.Substring($mid + 1)
        Beat ('  changed one character of [' + $sigName + '] at position ' + $mid + ': [' + $c + '] -> [' + $repl + '], length unchanged at ' + $s.Length)
      } else { Beat '  the signature field is too short to alter; this case cannot show anything' }
    }
    if ($Tamper -eq 'algmismatch' -and $algName) {
      $old = [string]$j.$algName
      $j.$algName = 'rsa-sha256'
      Beat ('  changed [' + $algName + '] from [' + $old + '] to [rsa-sha256], signature left as it was')
    } elseif ($Tamper -eq 'algmismatch') { Beat '  the record has no algorithm field, so an algorithm mismatch cannot be built here' }

    ($j | ConvertTo-Json -Depth 12) | Set-Content -Path $rec -Encoding utf8
    Beat ('  the record now: ' + (Get-Item $rec).Length + ' bytes, sha256 ' + (Sha256 $rec))
  }
}

if ($Tamper -eq 'otherkey') {
  if (-not $rec) {
    Beat '  no record to re-sign, so this case cannot show anything'
  } else {
    # Re-sign the same payload with a key this build never pinned. The canonical form the build signs is not known to
    # this script, so it tries the two obvious ones and says which it used; if the app refuses for a reason other than
    # the key, the run reports that reason verbatim rather than calling the case a pass.
    $py = @'
import json, sys, base64, subprocess
rec = sys.argv[1]
j = json.load(open(rec, encoding='utf-8'))
sigk = None
for k in j:
    if k.lower() in ('sig','signature','sig_b64','signature_ed25519','ed25519','sighex','signaturehex'):
        sigk = k; break
if sigk is None:
    for k in j:
        if 'sig' in k.lower():
            sigk = k; break
orig = str(j.get(sigk, ''))
payload = {k: v for k, v in j.items() if k != sigk}
canon = json.dumps(payload, sort_keys=True, separators=(',', ':')).encode()
try:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives import serialization
except Exception as e:
    print('NO_CRYPTO ' + str(e)); sys.exit(0)
key = Ed25519PrivateKey.generate()
sig = key.sign(canon)
enc = 'hex' if (orig and all(c in '0123456789abcdefABCDEF' for c in orig)) else 'b64'
s = sig.hex() if enc == 'hex' else base64.b64encode(sig).decode()
j[sigk] = s
json.dump(j, open(rec, 'w', encoding='utf-8'), indent=2)
pub = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw).hex()
print('SIGNED field=' + str(sigk) + ' encoding=' + enc + ' canonical=sorted-json-without-the-signature-field newkey_public_hex=' + pub)
'@
    $pyPath = Join-Path $OutDir 'resign.py'
    Set-Content -Path $pyPath -Value $py -Encoding utf8
    Beat '  generating an Ed25519 key this build never saw and re-signing the record payload with it'
    $out = & python $pyPath $rec 2>&1
    $out | ForEach-Object { Beat ('    ' + $_) }
    Beat ('  the record now: ' + (Get-Item $rec).Length + ' bytes, sha256 ' + (Sha256 $rec))
  }
}

if ($Tamper -eq 'engine') {
  $eng = Get-ChildItem -Path $Root -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '(?i)engine' -and $_.Extension -match '(?i)^\.(jar|bin|dat|json|pak)$' } |
    Sort-Object Length -Descending | Select-Object -First 1
  if (-not $eng) {
    Beat '  no file in the package carries "engine" in its name with an engine-like extension; this case cannot show anything'
  } else {
    $before = Sha256 $eng.FullName
    Beat ('  the engine file: ' + $eng.FullName + ', ' + $eng.Length + ' bytes, sha256 ' + $before)
    $fs = [System.IO.File]::Open($eng.FullName, 'Append', 'Write')
    $fs.WriteByte(0x00); $fs.Close()
    $after = Sha256 $eng.FullName
    Beat ('  appended one byte; it is now ' + (Get-Item $eng.FullName).Length + ' bytes, sha256 ' + $after)
    Beat ('  the file changed: ' + ($before -ne $after))
  }
}

# ---------------------------------------------------------------- install, the way a buyer does it
Clean-State
Beat '1: install from the folder as it came out of the artifact'
$setupExit = $null
if (Test-Path $setup) {
  $so = Join-Path $OutDir ('install-out-' + $Tamper + '.txt')
  $se = Join-Path $OutDir ('install-err-' + $Tamper + '.txt')
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '"'), '/install', $Edition, '/quiet') `
        -WorkingDirectory $Root -RedirectStandardOutput $so -RedirectStandardError $se -PassThru -NoNewWindow
  if (-not $p.WaitForExit(600000)) { Beat '  the installer did not exit within ten minutes'; try { $p.Kill() } catch { } }
  $setupExit = $p.ExitCode
  Beat ('  the install exited with code ' + $setupExit)
  foreach ($f in @($so, $se)) {
    if (Test-Path $f) {
      Beat ('  ' + (Split-Path $f -Leaf) + ':')
      (Get-Content $f -Raw) -split '\r?\n' | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 25 | ForEach-Object { Beat ('    ' + ($_ -replace "$([char]27)\[[0-9;]*[A-Za-z]", '')) }
    }
  }
} else { Beat '  there is no Setup.cmd in the package, so nothing is installed and nothing below is a reading of an install' }
Beat ('  the install folder exists: ' + (Test-Path $appDir))
Beat ('  Ryxo.cmd in it: ' + (Test-Path (Join-Path $appDir 'Ryxo.cmd')))
if (Test-Path $instLog) {
  Beat ('  the installer log ' + $instLog + ', last 20 lines:')
  (Get-Content $instLog -Raw) -split '\r?\n' | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 20 | ForEach-Object { Beat ('    ' + $_) }
}
$recInstalled = Find-Record $appDir
Beat ('  a record in the install folder: ' + [bool]$recInstalled)
if ($recInstalled) { Show-Record $recInstalled }

# ---------------------------------------------------------------- the app's own checks
$exe = Join-Path $appDir 'Ryxo.exe'
if (-not (Test-Path $exe)) { $exe = Join-Path $appDir 'Ryxo.cmd' }
Beat ('2: the app surfaces, with no JVM properties set. The launcher used: ' + $exe)
Beat ('  JAVA_TOOL_OPTIONS set: ' + [bool]$env:JAVA_TOOL_OPTIONS + '; JDK_JAVA_OPTIONS set: ' + [bool]$env:JDK_JAVA_OPTIONS + '; _JAVA_OPTIONS set: ' + [bool]$_JAVA_OPTIONS)
Beat ('  JDK_JAVA_OPTIONS: [' + $env:JDK_JAVA_OPTIONS + ']')

$selfCheckText = ''
$selfCheckExit = $null
$selfCheckAnswered = $false
foreach ($flag in @('--self-check', '--trust-check', '--record-status')) {
  if (-not (Test-Path $exe)) { break }
  $sc = Join-Path $OutDir ('selfcheck-' + $Tamper + '-' + ($flag -replace '^-+', '') + '.txt')
  Beat ('  trying ' + $flag + ' with a 90 s limit')
  $sp = Start-Process -FilePath $exe -ArgumentList @($flag) -WorkingDirectory $appDir -RedirectStandardOutput $sc -RedirectStandardError ($sc + '.err') -PassThru -NoNewWindow
  $done = $sp.WaitForExit(90000)
  if (-not $done) { Beat '    it did not exit in 90 s, so it is not a headless check; killing it'; try { $sp.Kill() } catch { } }
  $selfCheckExit = if ($done) { $sp.ExitCode } else { 'timeout' }
  $txt = ''
  foreach ($f in @($sc, ($sc + '.err'))) { if (Test-Path $f) { $txt += (Get-Content $f -Raw) } }
  $selfCheckText = $txt
  $lines = @($txt -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
  Beat ('    exit code: ' + $selfCheckExit + '; lines printed: ' + $lines.Count)
  $lines | Select-Object -First 40 | ForEach-Object { Beat ('      ' + $_) }
  if ($lines.Count -gt 0 -and ($txt -match '(?i)record|trust|fingerprint|signature')) { $selfCheckAnswered = $true; Beat ('    ' + $flag + ' answered with the record state'); break }
  Beat ('    ' + $flag + ' did not answer with the record state')
}

Beat '3: a normal start, and the app log read for what it says about the record'
$logBefore = if (Test-Path $appLog) { (Get-Item $appLog).Length } else { 0 }
$appProc = $null
if (Test-Path $exe) {
  $appProc = Start-Process -FilePath $exe -WorkingDirectory $appDir -PassThru
  $shown = $false
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 500
    $appProc.Refresh()
    if ($appProc.HasExited) { break }
    if ($appProc.MainWindowHandle -ne 0) { $shown = $true; break }
  }
  $exitNote = ''
  if ($appProc.HasExited) { $exitNote = ', with code ' + $appProc.ExitCode }
  Beat ('  the app exited on its own: ' + $appProc.HasExited + $exitNote)
  Beat ('  a main window appeared: ' + $shown)
  Shot ('trust-' + $Tamper + '-after-start.png')
  if (-not $appProc.HasExited) {
    Start-Sleep -Seconds 6
    if (Test-Path $appLog) {
      $all = Get-Content $appLog -Raw
      $new = if ($all.Length -gt $logBefore) { $all.Substring([int]$logBefore) } else { $all }
      Beat '  the app log lines added by this start that mention the record, the key, the signature or trust:'
      $hits = @($new -split '\r?\n' | Where-Object { $_ -match '(?i)record|fingerprint|signature|trust|ed25519|pinned|engine' })
      if ($hits.Count -eq 0) { Beat '    none: the app log says nothing about a build record in this build' }
      $hits | ForEach-Object { Beat ('    ' + $_) }
      Beat '  the app log lines that read like a refusal:'
      $ref = @($new -split '\r?\n' | Where-Object { $_ -match '(?i)refus|reject|invalid|untrusted|not trusted|tamper|mismatch|denied' })
      if ($ref.Count -eq 0) { Beat '    none' }
      $ref | ForEach-Object { Beat ('    ' + $_) }
    } else { Beat ('  no app log at ' + $appLog) }
    Get-Process -Name 'Ryxo', 'javaw' -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch { } }
  }
}

# ---------------------------------------------------------------- what this run is
$verdict = 'READING ONLY'
if ($Tamper -eq 'none') {
  if ($selfCheckAnswered -and $selfCheckText -match '(?i)trusted=true') { $verdict = 'the app reports the record as trusted through its own check' }
  elseif ($selfCheckAnswered) { $verdict = 'the app answered its check but did not report the record as trusted; see the lines above' }
  else { $verdict = 'the app exposed no check this script can drive; nothing here proves the positive case yet' }
} else {
  $refused = ($selfCheckText -match '(?i)refus|reject|invalid|untrusted|tamper|mismatch|denied')
  if ($refused) { $verdict = 'refused, with the text above' }
  elseif ($appProc -and $appProc.HasExited) { $verdict = 'the app ended on its own; the lines above are what it said' }
  else { $verdict = 'the app did not refuse in words this script could read; that is not a pass for this case' }
}
Beat ('4: ' + $verdict)

$summary = [ordered]@{
  case = $Tamper
  edition = $Edition
  source = $Source
  package_folder = $Root
  setup_sha256 = (Sha256 $setup)
  install_exit = $setupExit
  record_in_package = $rec
  record_in_install = $recInstalled
  self_check_exit = $selfCheckExit
  self_check_answered = $selfCheckAnswered
  verdict = $verdict
  at = (Get-Date -Format 'o')
}
$summary | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $OutDir ('trust-' + $Tamper + '.json')) -Encoding utf8
Beat 'done'
