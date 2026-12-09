<#
  Does the plain start ever paint its dashboard?

  One start of Ryxo.cmd from a normal folder, screenshotted at 3, 10 and 25 seconds, with the app's window line recorded
  at each moment and a plain number for whether the window has painted: the share of pixels inside the client area that
  differ from the colour at its top-left corner. A blank white client area scores about 0 per cent; a drawn dashboard
  scores high. No guessing from one early picture.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$OutDir,
  [int[]]$AtSeconds = @(3, 10, 25)
)

$ErrorActionPreference = 'Continue'
$env:JAVA_TOOL_OPTIONS = '-Dprism.order=sw'
. (Join-Path $PSScriptRoot 'diag-lib.ps1')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class PW { [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c); }
"@

$heart = Join-Path $OutDir 'heartbeat.txt'
function Beat([string]$m) { Say $m; Add-Content -Path $heart -Value ("[{0}] {1}" -f (Now), $m) }

$logPath = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
function AppLines { if (Test-Path $logPath) { @(Get-Content $logPath) } else { @() } }

Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Remove-Item $logPath -Force -ErrorAction SilentlyContinue

# How much of the client area is not one flat colour, in the window's own rectangle.
function Measure-Paint([string]$png, [string]$title) {
  $row = @([DW]::Top() | Where-Object { $_ -cmatch '\|Ryxo ' -and $_ -notmatch '\|#32770\|' }) | Select-Object -First 1
  if (-not $row) { return [pscustomobject]@{ title = $title; window = 'NONE'; painted_percent = $null } }
  $f = $row.Split('|')
  $rc = ($f[5] -replace '^rect=', '').Split(',') | ForEach-Object { [int]$_ }
  $b = [System.Drawing.Bitmap]::FromFile($png)
  $x0 = [math]::Max(0, $rc[0] + 4); $y0 = [math]::Max(0, $rc[1] + 34)
  $x1 = [math]::Min($b.Width - 1, $rc[2] - 4); $y1 = [math]::Min($b.Height - 1, $rc[3] - 4)
  $base = $b.GetPixel($x0, $y0)
  $diff = 0; $n = 0
  for ($y = $y0; $y -le $y1; $y += 4) { for ($x = $x0; $x -le $x1; $x += 4) {
      $c = $b.GetPixel($x, $y)
      if ([math]::Abs($c.R - $base.R) + [math]::Abs($c.G - $base.G) + [math]::Abs($c.B - $base.B) -gt 24) { $diff++ }
      $n++
    } }
  $b.Dispose()
  $pct = if ($n -gt 0) { [math]::Round(100.0 * $diff / $n, 2) } else { 0 }
  return [pscustomobject]@{ title = $title; window = $row; rect = ($rc -join ','); painted_percent = $pct; client_area_pixels = $n }
}

$cmd = Join-Path $Root 'Ryxo.cmd'
if (-not (Test-Path $cmd)) { Beat "no Ryxo.cmd at [$Root]"; exit 1 }
Beat "starting Ryxo.cmd from [$Root]"
$t0 = Get-Date
Start-Process -FilePath $cmd -WorkingDirectory $Root | Out-Null
$result = @()
foreach ($at in ($AtSeconds | Sort-Object)) {
  $wait = $at - ((Get-Date) - $t0).TotalSeconds
  if ($wait -gt 0) { Start-Sleep -Seconds ([math]::Ceiling($wait)) }
  $shot = Save-Screen $OutDir ("plain-t{0:d2}.png" -f $at)
  $m = Measure-Paint $shot ("t$at")
  $result += [pscustomobject]@{ seconds = $at; window = $m.window; rect = $m.rect; painted_percent = $m.painted_percent; screenshot = $shot }
  Beat ("t{0}s: window {1}; rect {2}; painted {3}% of the client area" -f $at, $(if ($m.window -eq 'NONE') { 'NONE' } else { 'present' }), $m.rect, $m.painted_percent)
}
$lines = AppLines
$settingsFile = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
if (Test-Path $settingsFile) {
  Beat "settings the app used [$settingsFile], verbatim:"
  Get-Content $settingsFile | ForEach-Object { Beat ('  ' + $_) }
  Copy-Item $settingsFile (Join-Path $OutDir 'settings-lite.json.txt') -Force -ErrorAction SilentlyContinue
} else {
  Beat "no settings file at [$settingsFile]"
}
$fullLog = Join-Path $OutDir 'app-log-full.txt'
$lines | Set-Content -Path $fullLog -Encoding UTF8
$interesting = @($lines | Where-Object { $_ -cmatch 'starting on|window shown|dashboard|Exception|ERROR|desktop layer|settings loaded|background' })
Beat "app log lines of interest ($($interesting.Count)):"
$interesting | Select-Object -Last 25 | ForEach-Object { Beat ('  ' + $_) }
$result | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $OutDir 'plain-start.json') -Encoding UTF8
Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Beat 'done'
exit 0
