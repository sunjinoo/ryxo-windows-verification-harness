<#
The trust chain on a real Windows install, driven by the application's own self-check.

A package built from a branch arrives as a workflow artifact, never from a release. It is installed the way a buyer
installs it - the folder as it came out of the artifact, Setup.cmd /install <edition> /quiet - and then Ryxo.exe
--self-check is run on that installed copy with no JVM properties set. The app prints one line per fact with the prefix
ryxo-check: and exits 0 trusted, 1 refused, 2 no record.

One case per invocation, so each gets a clean machine and its own copy of the package:

  none          the package exactly as it was built
  modified      one signed field changed, signature left alone: the signature must fail
  otherkey      the record's key and signature both replaced by a freshly generated Ed25519 pair: the record verifies
                against its own key but that key is not the pinned one, so it must be refused
  badsig        one character of the signature changed: it must fail
  algclaim      an "algorithm":"rsa-sha256" claim added to the record, key and signature untouched: the app derives the
                algorithm from the key it finds, so this must still verify as Ed25519 and be trusted
  rsakey        the record's key replaced by an RSA SubjectPublicKeyInfo and the signature by an RSA signature over the
                same canonical body, everything else valid: the app must refuse it, proving RSA is no fallback
  missing       the record removed: it must be refused as no record, exit 2
  engine        one byte appended to lib\ryxo.jar, so the running jar no longer hashes to the record's jar_sha256:
                the app's engine lines and its refusal are the evidence

The record's own key fingerprint is computed here, independently of the app: SHA-256 over the key's DER bytes, 64
lowercase hex. That value is printed next to the app's pinned fingerprint and the app's record fingerprint, so the
three can be compared in one encoding.

Nothing here asserts a pass. Every line is a reading: the bytes, the hashes, the installer's exit code, the app's own
words, the process exit code, and the screen at that moment. Where the build does not yet expose a surface, the run
says so and reports what the app did instead.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,          # the extracted package, exactly as the artifact carried it
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [ValidateSet('none', 'modified', 'otherkey', 'badsig', 'algclaim', 'rsakey', 'missing', 'engine')]
  [string]$Tamper = 'none',
  [string]$Source = ''                                   # provenance label: repository, run id, artifact name, case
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

function Fingerprint([string]$b64der) {
  # SHA-256 over the key's DER bytes, 64 lowercase hex - the encoding the build pins.
  try {
    $der = [Convert]::FromBase64String($b64der)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $h = $sha.ComputeHash($der)
    return (($h | ForEach-Object { $_.ToString('x2') }) -join '')
  } catch { return ('could not decode the key: ' + $_.Exception.Message) }
}

$appDir  = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfgDir  = Join-Path $env:APPDATA 'Ryxo'
$appLog  = Join-Path $cfgDir 'logs\ryxo.log'
$instLog = Join-Path $env:LOCALAPPDATA 'Ryxo-install.log'
$recordNames = @('build-record.json')

function Find-Record([string]$dir) {
  foreach ($n in $recordNames) {
    $p = Join-Path $dir $n
    if (Test-Path $p) { return $p }
  }
  $hit = Get-ChildItem -Path $dir -Recurse -File -Depth 2 -ErrorAction SilentlyContinue |
    Where-Object { $_.Name.ToLower() -eq 'build-record.json' } | Select-Object -First 1
  if ($hit) { return $hit.FullName }
  return $null
}

function Show-Record([string]$path) {
  if (-not $path) { Beat '  no build-record.json anywhere in the package'; return }
  Beat ('  record: ' + $path + ', ' + (Get-Item $path).Length + ' bytes, sha256 ' + (Sha256 $path))
  try {
    $j = Get-Content $path -Raw | ConvertFrom-Json
    foreach ($p in $j.PSObject.Properties) {
      $v = [string]$p.Value
      if ($v.Length -gt 120) { $v = $v.Substring(0, 120) + '...(' + $v.Length + ' chars)' }
      Beat ('    ' + $p.Name + ' = ' + $v)
    }
    if ($j.publicKey) { Beat ('    the record key fingerprint, computed here: ' + (Fingerprint $j.publicKey)) }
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

if ($Tamper -eq 'engine') {
  $jar = Get-ChildItem -Path $Root -Recurse -File -Filter 'ryxo.jar' -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $jar) { $jar = Get-ChildItem -Path $Root -Recurse -File -Filter '*.jar' -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 1 }
  if (-not $jar) {
    Beat '  no jar in the package, so the engine case cannot show anything'
  } else {
    $before = Sha256 $jar.FullName
    Beat ('  the running jar: ' + $jar.FullName + ', ' + $jar.Length + ' bytes, sha256 ' + $before)
    if ($rec) {
      $j = Get-Content $rec -Raw | ConvertFrom-Json
      Beat ('  the record says jar_sha256 ' + $j.jar_sha256)
      Beat ('  before the change they match: ' + ($before -eq ([string]$j.jar_sha256).ToLower()))
    }
    $fs = [System.IO.File]::Open($jar.FullName, 'Append', 'Write'); $fs.WriteByte(0x00); $fs.Close()
    $after = Sha256 $jar.FullName
    Beat ('  appended one byte; the jar is now ' + (Get-Item $jar.FullName).Length + ' bytes, sha256 ' + $after)
    Beat ('  the jar changed: ' + ($before -ne $after))
  }
}

if ($Tamper -eq 'modified' -or $Tamper -eq 'badsig' -or $Tamper -eq 'algclaim') {
  if (-not $rec) {
    Beat '  no record to tamper with, so this case cannot show anything'
  } else {
    $raw = Get-Content $rec -Raw
    $j = $raw | ConvertFrom-Json
    $props = @($j.PSObject.Properties.Name)
    Beat ('  the record names these fields: ' + ($props -join ', '))

    if ($Tamper -eq 'modified') {
      $target = $props | Where-Object { $_ -ne 'signature' -and $_ -ne 'publicKey' -and $j.$_ -is [string] -and ([string]$j.$_).Length -gt 0 } | Select-Object -First 1
      if ($target) {
        $old = [string]$j.$target
        $j.$target = $old + '-tampered'
        Beat ('  changed signed field [' + $target + '] from [' + $old + '] to [' + $j.$target + '], signature left as it was')
      } else { Beat '  no signed string field to change; this case cannot show anything' }
    }
    if ($Tamper -eq 'badsig') {
      $s = [string]$j.signature
      if ($s.Length -gt 8) {
        $mid = [int]($s.Length / 2)
        $c = $s[$mid]
        $repl = if ($c -eq 'A') { 'B' } else { 'A' }
        $j.signature = $s.Substring(0, $mid) + $repl + $s.Substring($mid + 1)
        Beat ('  changed one character of [signature] at position ' + $mid + ': [' + $c + '] -> [' + $repl + '], length unchanged at ' + $s.Length)
      } else { Beat '  the signature field is too short to alter; this case cannot show anything' }
    }
    if ($Tamper -eq 'algclaim') {
      $j | Add-Member -NotePropertyName 'algorithm' -NotePropertyValue 'rsa-sha256' -Force
      Beat '  added an algorithm claim the format has no field for: [algorithm] = rsa-sha256; key and signature untouched'
      Beat '  the accepted answer is that the app ignores it as an unknown field and verifies Ed25519 from the key it finds'
    }

    ($j | ConvertTo-Json -Depth 12) | Set-Content -Path $rec -Encoding utf8
    Beat ('  the record now: ' + (Get-Item $rec).Length + ' bytes, sha256 ' + (Sha256 $rec))
  }
}

if ($Tamper -eq 'otherkey') {
  if (-not $rec) {
    Beat '  no record to re-sign, so this case cannot show anything'
  } else {
    # The signed body is exactly these five keys in this order, no whitespace, Ed25519, base64. A fresh key pair
    # replaces both the record's key and its signature, so the record verifies against itself but not against the
    # key the build pinned.
    $py = @'
import json, sys, base64
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization
rec = sys.argv[1]
j = json.load(open(rec, encoding='utf-8'))
body = json.dumps({k: j[k] for k in ['product','edition','version','source_commit','jar_sha256']}, separators=(',',':'))
key = Ed25519PrivateKey.generate()
sig = key.sign(body.encode('utf-8'))
der = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
j['publicKey'] = base64.b64encode(der).decode()
j['signature'] = base64.b64encode(sig).decode()
json.dump(j, open(rec, 'w', encoding='utf-8'), indent=2)
print('SIGNED body=' + body)
print('NEWKEY_der_b64=' + j['publicKey'])
'@
    $pyPath = Join-Path $OutDir 'resign.py'
    Set-Content -Path $pyPath -Value $py -Encoding utf8
    Beat '  generating an Ed25519 key this build never pinned and re-signing the exact signed body with it'
    $out = & python $pyPath $rec 2>&1
    $out | ForEach-Object { Beat ('    ' + $_) }
    Beat ('  the record now: ' + (Get-Item $rec).Length + ' bytes, sha256 ' + (Sha256 $rec))
    Show-Record $rec
  }
}

if ($Tamper -eq 'rsakey') {
  if (-not $rec) {
    Beat '  no record to re-key, so this case cannot show anything'
  } else {
    # A real RSA key and a real RSA signature over the same canonical body, so nothing about this record is malformed:
    # it is simply not Ed25519, and the app must not fall back to it.
    $py2 = @'
import json, sys, base64
from cryptography.hazmat.primitives.asymmetric import rsa, padding
from cryptography.hazmat.primitives import hashes, serialization
rec = sys.argv[1]
j = json.load(open(rec, encoding='utf-8'))
body = json.dumps({k: j[k] for k in ['product','edition','version','source_commit','jar_sha256']}, separators=(',',':'))
key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
sig = key.sign(body.encode('utf-8'), padding.PKCS1v15(), hashes.SHA256())
der = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
j['publicKey'] = base64.b64encode(der).decode()
j['signature'] = base64.b64encode(sig).decode()
json.dump(j, open(rec, 'w', encoding='utf-8'), indent=2)
print('SIGNED body=' + body)
print('RSAKEY der_b64_len=' + str(len(j['publicKey'])) + ' signature_b64_len=' + str(len(j['signature'])))
'@
    $py2Path = Join-Path $OutDir 'rsakey.py'
    Set-Content -Path $py2Path -Value $py2 -Encoding utf8
    Beat '  generating an RSA 2048 key, signing the same canonical body with RSA PKCS#1 v1.5 and SHA-256, and putting that key and signature in the record'
    $out2 = & python $py2Path $rec 2>&1
    $out2 | ForEach-Object { Beat ('    ' + $_) }
    Beat ('  the record now: ' + (Get-Item $rec).Length + ' bytes, sha256 ' + (Sha256 $rec))
    Show-Record $rec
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

# ---------------------------------------------------------------- the app's own check
$exe = Join-Path $appDir 'Ryxo.exe'
if (-not (Test-Path $exe)) { $exe = Join-Path $appDir 'Ryxo.cmd' }
Beat '2: Ryxo.exe --self-check on the installed copy, with no JVM properties set'
Beat ('  the launcher used: ' + $exe + '; it exists: ' + (Test-Path $exe))
Beat ('  JAVA_TOOL_OPTIONS: [' + $env:JAVA_TOOL_OPTIONS + ']; JDK_JAVA_OPTIONS: [' + $env:JDK_JAVA_OPTIONS + ']; _JAVA_OPTIONS: [' + $_JAVA_OPTIONS + ']')

$check = @{}
$checkExit = $null
$checkText = ''
if (Test-Path $exe) {
  $sc = Join-Path $OutDir ('selfcheck-' + $Tamper + '.txt')
  if ($exe -match '\.cmd$') {
    $sp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $exe + '"'), '--self-check') -WorkingDirectory $appDir `
          -RedirectStandardOutput $sc -RedirectStandardError ($sc + '.err') -PassThru -NoNewWindow
  } else {
    $sp = Start-Process -FilePath $exe -ArgumentList @('--self-check') -WorkingDirectory $appDir `
          -RedirectStandardOutput $sc -RedirectStandardError ($sc + '.err') -PassThru -NoNewWindow
  }
  $done = $sp.WaitForExit(120000)
  if (-not $done) { Beat '  --self-check did not exit within 120 s'; try { $sp.Kill() } catch { } }
  $checkExit = if ($done) { $sp.ExitCode } else { 'timeout' }
  foreach ($f in @($sc, ($sc + '.err'))) { if (Test-Path $f) { $checkText += (Get-Content $f -Raw) } }
  $lines = @($checkText -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
  Beat ('  the exit code: ' + $checkExit + ' (0 trusted, 1 refused, 2 no record); lines printed: ' + $lines.Count)
  foreach ($l in $lines) {
    Beat ('    ' + $l)
    if ($l -match '^\s*ryxo-check:\s*([a-z0-9 _]+?)\s*=\s*(.*)$') { $check[$Matches[1].Trim()] = $Matches[2].Trim() }
    elseif ($l -match '^\s*ryxo-check:\s*([a-z0-9 _]+?)\s*:\s*(.*)$') { $check[$Matches[1].Trim()] = $Matches[2].Trim() }
    elseif ($l -match '^\s*ryxo-check:\s*([a-z0-9 _]+?)\s+(.*)$') { $check[$Matches[1].Trim()] = $Matches[2].Trim() }
  }
  Beat ('  the fields read from the check: ' + (($check.Keys | Sort-Object) -join ', '))
} else { Beat '  there is no launcher in the install folder, so the check could not be run' }

# ---------------------------------------------------------------- the fingerprints, in one encoding
$pinned = $check['pinned key fingerprint']
$recFp  = $check['record key fingerprint']
$mine   = ''
if ($recInstalled) {
  try { $mine = Fingerprint ((Get-Content $recInstalled -Raw | ConvertFrom-Json).publicKey) } catch { }
}
Beat '2b: the three fingerprints, one encoding (SHA-256 over the key DER, lowercase hex)'
Beat ('  the app says the pinned key is: ' + $pinned)
Beat ('  the app says the record key is: ' + $recFp)
Beat ('  computed here from the record on disk: ' + $mine)
if ($pinned -and $mine) { Beat ('  the pinned key and the installed record key are the same: ' + ($pinned -eq $mine)) }

# ---------------------------------------------------------------- a normal start, as a fact
Beat '3: a normal start, to report what the window does in this case (a fact, not a pass or fail)'
$logBefore = if (Test-Path $appLog) { (Get-Item $appLog).Length } else { 0 }
$appProc = $null
$shown = $false
if (Test-Path $exe) {
  $appProc = Start-Process -FilePath $exe -WorkingDirectory $appDir -PassThru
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
    Start-Sleep -Seconds 5
    if (Test-Path $appLog) {
      $all = Get-Content $appLog -Raw
      $new = if ($all.Length -gt $logBefore) { $all.Substring([int]$logBefore) } else { $all }
      Beat '  the app log lines added by this start that mention the record, the key, the signature or trust:'
      $hits = @($new -split '\r?\n' | Where-Object { $_ -match '(?i)record|fingerprint|signature|trust|ed25519|pinned|engine' })
      if ($hits.Count -eq 0) { Beat '    none' }
      $hits | ForEach-Object { Beat ('    ' + $_) }
    }
    Get-Process -Name 'Ryxo', 'javaw' -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch { } }
  }
}

# ---------------------------------------------------------------- what this run read
$verdict = 'READING ONLY'
$refusal = $check['refusal']
switch ($Tamper) {
  'none' {
    if ($check['record trusted'] -eq 'true' -and $check['signature verified'] -eq 'true' -and $pinned -and $pinned -eq $mine) {
      $verdict = 'the app reports the record present, the signature verified against the pinned key, and the record trusted, and the pinned fingerprint matches the record on disk'
    } else {
      $verdict = 'the app did not report all of: present, signature verified, trusted, pinned fingerprint matching the record'
    }
  }
  'missing' {
    if ($checkExit -eq 2) { $verdict = 'exit code 2, no record: the app refused as it said it would' }
    else { $verdict = 'exit code ' + $checkExit + ', not the documented 2 for no record' }
  }
  'algclaim' {
    if ($checkExit -eq 0 -and $check['record trusted'] -eq 'true' -and $check['signature verified'] -eq 'true') {
      $verdict = 'the app ignored the unknown algorithm claim and verified Ed25519 from the key: the accepted answer'
    } else {
      $verdict = 'the app did not verify this record (exit ' + $checkExit + '); reported as it happened, not scored'
      if ($refusal) { $verdict = $verdict + '; it said: ' + $refusal }
    }
  }
  default {
    if ($checkExit -eq 1) { $verdict = 'exit code 1, refused' } else { $verdict = 'exit code ' + $checkExit + ', not the documented 1 for a refusal' }
    if ($refusal) { $verdict = $verdict + '; the refusal sentence: ' + $refusal }
  }
}
if ($Tamper -ne 'none' -and $Tamper -ne 'missing' -and $Tamper -ne 'algclaim' -and $checkExit -eq 0) {
  $verdict = 'the app exited 0 and did not refuse this case; that is a finding, not a pass'
}
Beat ('4: ' + $verdict)
Beat ('  the window appeared in this case: ' + $shown + ' (reported as a fact)')

$summary = [ordered]@{
  case = $Tamper
  edition = $Edition
  source = $Source
  package_folder = $Root
  setup_sha256 = (Sha256 $setup)
  install_exit = $setupExit
  record_in_package = $rec
  record_in_install = $recInstalled
  self_check_exit = $checkExit
  self_check = $check
  pinned_fingerprint = $pinned
  record_fingerprint = $recFp
  computed_fingerprint = $mine
  refusal = $refusal
  window_appeared = $shown
  verdict = $verdict
  at = (Get-Date -Format 'o')
}
$summary | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir ('trust-' + $Tamper + '.json')) -Encoding utf8
Beat 'done'
