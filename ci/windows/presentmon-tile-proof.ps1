# The tile itself, on the Windows screen, with a window that presents frames and no GPU in the machine.
#
#   presentmon-tile-proof.ps1 -Root <expanded package> -OutDir <dir> -Edition lite
#
# Three things have to be true before this proves anything: the app's own capture must start because a profiled program
# is running (so the profile goes into the app's own hardware-monitor.json, read from the source: {"profiles":[{exe:...}]}),
# the presenting window must be the profiled one, and the screenshots must be of the whole window.
param(
  [string]$Root = (Join-Path $env:RUNNER_TEMP 'pkg'),
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Edition = 'lite',
  [string]$Lang = 'en'
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
function Say($m) { Write-Host $m }

$exe = Join-Path $env:RUNNER_TEMP 'warp-present.exe'
if (-not (Test-Path $exe)) { throw 'warp-present.exe is not built; the presentmon job builds it' }

# The app's own monitor file, with one profile naming the presenting window.
$data = Join-Path $env:APPDATA 'Ryxo'
New-Item -ItemType Directory -Force -Path $data | Out-Null
# A shipped package ignores -Ddsx.lang (DsxApp reads it through BuildFlags.testProperty, which answers with the fallback
# unless the build is a test build), so the language it actually reads is written before the first start. Without this
# every capture of this card was English whatever language was asked for.
$settingsFile = Join-Path $data ('settings-' + $Edition + '.json')
Set-Content -Path $settingsFile -Value ('{"ui.language":"' + $Lang + '"}') -Encoding utf8
Say ('language asked for: ' + $Lang + ' -> ' + (Get-Content $settingsFile -Raw))
$monitor = Join-Path $data 'hardware-monitor.json'
$json = '{"alerts":[],"profiles":[{"exe":"warp-present.exe","name":"warp present","enabled":true}]}'
Set-Content -Path $monitor -Value $json -Encoding utf8
Say ("monitor file: " + $monitor + " -> " + (Get-Content $monitor -Raw))

# The presenting window first, so the app finds it running when it starts.
$wp = Start-Process -FilePath $exe -ArgumentList @('40') -PassThru -NoNewWindow -RedirectStandardOutput (Join-Path $OutDir 'warp-tile.txt')
Start-Sleep -Seconds 2
Say ("warp-present pid " + $wp.Id + " running: " + (-not $wp.HasExited))

# The app, on the page that carries the tile.
$cmd = Join-Path $Root 'Ryxo.cmd'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cmd + '" --nav=gaming')) -WorkingDirectory $Root | Out-Null
$app = $null
for ($i = 0; $i -lt 80; $i++) {
  Start-Sleep -Milliseconds 500
  $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 })
  if ($p.Count -gt 0) { $app = $p[0]; break }
}
if (-not $app) { throw 'the app never opened a window' }
Say ("app: pid " + $app.Id + " title [" + $app.MainWindowTitle + "]")

function Shot($name) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $f = Join-Path $OutDir $name
  $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png)
  Say ("shot: " + $f + "  " + (Get-Item $f).Length + " bytes")
}

# The window may open on the Dashboard; open Gaming by its rail entry if the edition has one.
Start-Sleep -Seconds 3
Shot 'tile-1-early.png'
Say 'app log, capture lines:'
$logDir = Join-Path $env:APPDATA 'Ryxo\logs'
$logs = @(Get-ChildItem $logDir -Include *.log -Recurse -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
if ($logs.Count -gt 0) {
  Select-String -Path $logs[0].FullName -Pattern 'frame capture|PresentMon|profile' -ErrorAction SilentlyContinue |
    Select-Object -Last 20 | ForEach-Object { Say ("  " + $_.Line) }
} else { Say '  no app log' }

Start-Sleep -Seconds 12
Shot 'tile-2-settled.png'
Say 'app log, capture lines after the settle:'
if ($logs.Count -gt 0) {
  Select-String -Path $logs[0].FullName -Pattern 'frame capture|PresentMon|profile' -ErrorAction SilentlyContinue |
    Select-Object -Last 30 | ForEach-Object { Say ("  " + $_.Line) }
}
Say 'monitor file after the run:'
Get-Content $monitor -Raw -ErrorAction SilentlyContinue | ForEach-Object { Say ("  " + $_) }
if (-not $wp.HasExited) { try { $wp.Kill() } catch { } }
Get-Content (Join-Path $OutDir 'warp-tile.txt') -ErrorAction SilentlyContinue | ForEach-Object { Say ("  warp: " + $_) }
exit 0
