<#
  Does a local model file actually load and answer on this Windows machine, through the same
  llama.cpp build the product pins.

  Everything printed here is read from the machine: the memory it has, the bytes that arrived,
  the server's own log, the HTTP reply, and the process list afterwards. Nothing is inferred from
  an exit code, and a model that will not load is recorded as that finding rather than as a
  failure of the run.

  The file to test comes from ci/fixtures/model-files.json, because this workflow has no dispatch
  input left to carry a URL: -Key picks one candidate out of that file.
#>
[CmdletBinding()]
param(
  [string]$Key = '',
  [string]$OutDir = '',
  [string]$Question = 'Reply with exactly: the model loaded on Windows.',
  [int]$Port = 8099,
  [int]$ContextSize = 2048,
  [int]$Threads = 4,
  [int]$LoadTimeoutSeconds = 900,
  [int]$AnswerTimeoutSeconds = 600
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if (-not $OutDir) { $OutDir = Join-Path $env:RUNNER_TEMP 'shots' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$tag = 'default'
if ($Key) { $tag = $Key }
$recPath = Join-Path $OutDir ('modelload-record-' + $tag + '.txt')
$script:lines = New-Object System.Collections.ArrayList
$script:recPath = $recPath
function Save() { Set-Content -Path $script:recPath -Value $script:lines -Encoding utf8 }
function Beat([string]$m) {
  $l = '[' + (Get-Date).ToUniversalTime().ToString('HH:mm:ss.fff') + '] ' + $m
  Write-Host $l
  [void]$script:lines.Add($l)
  # written on every line, so an error further down cannot lose the readings already taken
  Save
}
function Say([string]$m) { Beat $m; Save }

function Fetch([string]$url, [string]$dst) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  & curl.exe -sSL --retry 3 --retry-delay 3 -o $dst $url
  $code = $LASTEXITCODE
  $sw.Stop()
  return [pscustomobject]@{ Code = $code; Seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1) }
}

Beat 'M1: the machine this was measured on'
$cs = Get-CimInstance Win32_ComputerSystem
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Beat ('  total physical memory: ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB (' + $cs.TotalPhysicalMemory + ' bytes)')
Beat ('  free physical memory at start: ' + [math]::Round($os.FreePhysicalMemory * 1KB / 1GB, 2) + ' GB')
Beat ('  processors: ' + $cs.NumberOfLogicalProcessors + ' logical, ' + $cs.NumberOfProcessors + ' socket(s), ' + $cpu.Name)
Beat ('  os: ' + $os.Caption + ' build ' + $os.BuildNumber)
Beat ('  disk free where the model will land: ' + [math]::Round((Get-PSDrive -Name ($env:RUNNER_TEMP.Substring(0,1))).Free / 1GB, 2) + ' GB on ' + $env:RUNNER_TEMP.Substring(0,1))

$fxPath = Join-Path (Get-Location) 'ci/fixtures/model-files.json'
if (-not (Test-Path $fxPath)) { Say 'M0: no ci/fixtures/model-files.json in this checkout, so there is no file to test'; exit 0 }
$fx = Get-Content $fxPath -Raw | ConvertFrom-Json
$cands = @($fx.candidates)
if ($cands.Count -eq 0) { Say 'M0: ci/fixtures/model-files.json lists no candidate, so there is no file to test'; exit 0 }
$pick = $null
if ($Key) { $pick = @($cands | Where-Object { $_.key -eq $Key })[0] }
if (-not $pick) { $pick = $cands[0] }
$shards = @($pick.files)
if ($shards.Count -eq 0 -and $pick.file) { $shards = @([pscustomobject]@{ name = $pick.file; bytes = $pick.bytes; sha256 = $pick.sha256 }) }
if ($shards.Count -eq 0) { Say ('M2: the candidate [' + $pick.key + '] names no file, so nothing was loaded'); exit 0 }
Beat ('M2: the model under test is [' + $pick.key + '], ' + $shards.Count + ' file(s), ' + $pick.bytes + ' bytes in all')
foreach ($sh in $shards) { Beat ('  shard ' + $sh.name + ', ' + $sh.bytes + ' bytes, sha256 ' + $sh.sha256) }
Beat ('  it comes from ' + $pick.base)

$modelDir = Join-Path $env:RUNNER_TEMP ('model-' + $pick.key)
New-Item -ItemType Directory -Force -Path $modelDir | Out-Null
$modelPath = $null
$totalBytes = 0
$allGood = $true
foreach ($sh in $shards) {
  $dst = Join-Path $modelDir $sh.name
  $r = Fetch ($pick.base + $sh.name) $dst
  if ($r.Code -ne 0) { Say ('M2: the download of ' + $sh.name + ' failed, curl exit ' + $r.Code + ', so nothing was loaded'); exit 0 }
  $got = Get-Item $dst
  $gotHash = (Get-FileHash $dst -Algorithm SHA256).Hash.ToLower()
  $totalBytes = $totalBytes + $got.Length
  $sizeOk = ($got.Length -eq [int64]$sh.bytes)
  $givenHash = ([string]$sh.sha256).ToLower()
  if ($givenHash) {
    $hashOk = ($gotHash -eq $givenHash)
    if (-not ($sizeOk -and $hashOk)) { $allGood = $false }
    Beat ('  ' + $sh.name + ' downloaded in ' + $r.Seconds + ' s: ' + $got.Length + ' bytes, sha256 ' + $gotHash)
    Beat ('    bytes match: ' + $sizeOk + ', hash matches: ' + $hashOk)
  } else {
    # no hash was supplied for this shard: the measured one is the record, and it is not a mismatch
    Beat ('  ' + $sh.name + ' downloaded in ' + $r.Seconds + ' s: ' + $got.Length + ' bytes, sha256 ' + $gotHash)
    Beat ('    bytes match: ' + $sizeOk + '; no hash was given for this shard, so the hash above is the measurement')
  }
  if (-not $modelPath) { $modelPath = $dst }
}
Beat ('  the whole set is on disk: ' + $totalBytes + ' bytes against ' + $pick.bytes + ' given: ' + ($totalBytes -eq [int64]$pick.bytes) + ', every shard matched: ' + $allGood)
if (-not $allGood) { Beat '  a shard did not match what was given, and the load below is reported with that stated' }

$eng = $fx.engine
$engZip = Join-Path $env:RUNNER_TEMP 'llama-engine.zip'
$re = Fetch $eng.url $engZip
if ($re.Code -ne 0) { Say ('M3: the engine download failed, curl exit ' + $re.Code + ', so nothing was loaded'); exit 0 }
$engHash = (Get-FileHash $engZip -Algorithm SHA256).Hash.ToLower()
Beat ('M3: the engine: ' + (Get-Item $engZip).Length + ' bytes from ' + $eng.url + ', sha256 ' + $engHash + ', matches the pinned hash: ' + ($engHash -eq ([string]$eng.sha256).ToLower()))
$engDir = Join-Path $env:RUNNER_TEMP 'llama-engine'
if (Test-Path $engDir) { Remove-Item $engDir -Recurse -Force }
Expand-Archive -Path $engZip -DestinationPath $engDir -Force
$exe = @(Get-ChildItem $engDir -Recurse -File -Filter 'llama-server.exe')[0]
if (-not $exe) { Say 'M3: the engine zip carries no llama-server.exe, so nothing was loaded'; exit 0 }
Beat ('  the server program: ' + $exe.FullName + ' ' + $exe.Length + ' bytes')

$srvArgs = @('-m', $modelPath, '-c', "$ContextSize", '-t', "$Threads", '--port', "$Port")
Beat ('M4: starting it exactly as asked: llama-server.exe ' + ($srvArgs -join ' '))
$so = Join-Path $OutDir ('modelload-' + $tag + '-server-out.txt')
$se = Join-Path $OutDir ('modelload-' + $tag + '-server-err.txt')
$t0 = Get-Date
$p = Start-Process -FilePath $exe.FullName -ArgumentList $srvArgs -WorkingDirectory $exe.DirectoryName -RedirectStandardOutput $so -RedirectStandardError $se -PassThru -WindowStyle Hidden
Beat ('  pid ' + $p.Id + ' started at ' + $t0.ToUniversalTime().ToString('HH:mm:ss.fff') + 'Z')

$up = $false
$peak = 0
$exitedEarly = $false
while (((Get-Date) - $t0).TotalSeconds -lt $LoadTimeoutSeconds) {
  if ($p.HasExited) { $exitedEarly = $true; break }
  try {
    $pr = Get-Process -Id $p.Id -ErrorAction Stop
    if ($pr.PeakWorkingSet64 -gt $peak) { $peak = $pr.PeakWorkingSet64 }
  } catch { }
  try {
    $h = Invoke-WebRequest -Uri ('http://127.0.0.1:' + $Port + '/health') -TimeoutSec 3 -UseBasicParsing
    if ($h.StatusCode -eq 200) { $up = $true; break }
  } catch { }
  Start-Sleep -Seconds 2
}
$loadSeconds = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
Beat ('  the port answered: ' + $up + ' after ' + $loadSeconds + ' s from process start')
if ($exitedEarly) { Beat ('  the process exited before the port answered, exit code ' + $p.ExitCode) }

$logLines = @()
foreach ($f in @($se, $so)) { if (Test-Path $f) { $logLines = $logLines + @(Get-Content $f -ErrorAction SilentlyContinue) } }
$loadLine = @($logLines | Where-Object { $_ -match '(?i)load time\s*=' } | Select-Object -Last 1)
if ($loadLine.Count -gt 0) { Beat ('  the server own load line: ' + $loadLine[0]) } else { Beat '  the server printed no "load time" line' }

if ($up) {
  $body = @{ model = 'local'; messages = @(@{ role = 'user'; content = $Question }); temperature = 0; max_tokens = 64 } | ConvertTo-Json -Depth 8
  Beat ('M5: one question, as given: ' + $Question)
  $answer = $null
  try {
    $resp = Invoke-RestMethod -Uri ('http://127.0.0.1:' + $Port + '/v1/chat/completions') -Method Post -ContentType 'application/json' -Body $body -TimeoutSec $AnswerTimeoutSeconds
    $answer = [string]$resp.choices[0].message.content
  } catch {
    Beat ('  the request itself failed: ' + $_.Exception.Message)
  }
  if ($null -ne $answer) {
    Beat ('  the answer came back ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s after the process started')
    Beat '  the answer, verbatim, between the markers:'
    Beat ('  >>>' + $answer + '<<<')
    Beat ('  the answer was empty: ' + [string]::IsNullOrWhiteSpace($answer))
  } else {
    Beat '  no answer came back at all'
  }
} else {
  Beat 'M5: nothing to ask, because the port never answered'
}

Start-Sleep -Seconds 2
$still = -not $p.HasExited
try { $pr = Get-Process -Id $p.Id -ErrorAction Stop; if ($pr.PeakWorkingSet64 -gt $peak) { $peak = $pr.PeakWorkingSet64 } } catch { }
$exitNote = ''
if (-not $still) { $exitNote = ', exit code ' + $p.ExitCode }
Beat ('M6: the process stayed up: ' + $still + $exitNote)
Beat ('  peak working set: ' + [math]::Round($peak / 1MB, 1) + ' MB')
$osAfter = Get-CimInstance Win32_OperatingSystem
Beat ('  free physical memory after the load: ' + [math]::Round($osAfter.FreePhysicalMemory * 1KB / 1GB, 2) + ' GB')
$tail = @($logLines | Where-Object { $_ -match '(?i)error|failed|out of memory|not enough|abort|load time|model size|n_ctx|listening' } | Select-Object -Last 25)
foreach ($l in $tail) { Beat ('  server: ' + $l) }
foreach ($f in @($se, $so)) {
  if (Test-Path $f) {
    Beat ('  the last 15 lines of ' + (Split-Path $f -Leaf) + ':')
    foreach ($l in @(Get-Content $f | Select-Object -Last 15)) { Beat ('    ' + $l) }
  }
}

if ($still) { & taskkill /f /t /pid $p.Id 2>&1 | Out-Null; Beat '  the server was ended by the harness after the readings above' }

if ($up -and $null -ne $answer) { Beat 'RESULT: the model loaded and answered on this machine' }
elseif ($up) { Beat 'RESULT: the model loaded but no answer came back' }
else { Beat 'RESULT: the model did not load on this machine' }
Save
exit 0
