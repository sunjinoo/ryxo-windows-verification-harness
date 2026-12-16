<#
The silent-fallback question, settled by the screen rather than by the source.

The text layer says an unrecognised language key logs a warning, sets a fallback note and raises a notice at startup:
"The saved language ({0}) is not in this build, so English is in use." The measurements say no notice appears and
nothing is written. One of those is wrong.

So this starts the app with a deliberately bad key and records, in order: every Ryxo window and its title at one
second and at three seconds after the window first appears; every element whose text mentions the key, the word
language, or "not in this build"; the launcher log and the app log from the moment of the start; and whether the
launch wrote anything to stdout or stderr. If the banner appears, its text and its timing are printed. If nothing
appears, that is printed plainly rather than left as an absence.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$BadKey = 'pt-br'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-notice-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

function SafeInt($v) {
  $d = 0.0
  try { $d = [double]$v } catch { return 0 }
  if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 0 }
  if ($d -gt 100000) { return 100000 }
  if ($d -lt -100000) { return -100000 }
  return [int]$d
}
$script:appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$script:appData = Join-Path $env:APPDATA 'Ryxo'

function Ryxo-Windows {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $out = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    if ($n -match '(?i)ryxo') { $out += $w }
  }
  return $out
}
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('notice-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
function Report-State([string]$tag) {
  $ws = @(Ryxo-Windows)
  Beat ('  ' + $tag + ': Ryxo windows up: ' + $ws.Count)
  foreach ($w in $ws) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    Beat ('    window [' + $n + ']')
    try {
      foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $en = ''; try { $en = [string]$e.Current.Name } catch { }
        if (-not $en) { continue }
        if ($en -match '(?i)' + [regex]::Escape($BadKey) -or $en -match '(?i)language|sprache|idioma|langue|语言|not in this build|English is in use') {
          $ct = ''; try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
          Beat ('      element ' + ($ct -replace 'ControlType\.', '') + ': [' + $en + ']')
        }
      }
    } catch { Beat ('      the tree could not be read: ' + $_.Exception.Message) }
  }
}

Beat ('N0: installing ' + $Edition)
$setup = Join-Path $Root 'Setup.cmd'
if (-not (Test-Path $setup)) { Beat '  no Setup.cmd at the package root'; Beat 'DONE'; return }
$io = Join-Path $OutDir 'notice-install-out.txt'; $ie = Join-Path $OutDir 'notice-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)

Beat 'N1: one start so the settings file exists, then stop'
Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
Start-Sleep -Seconds 25
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { try { $pp.Kill() } catch { } }
Start-Sleep -Seconds 5

Beat ('N2: write the bad key [' + $BadKey + '] into the settings file, then start with the output captured')
$f = Join-Path $script:appData ('settings-' + $Edition + '.json')
if (-not (Test-Path $f)) { Beat ('  no settings file at ' + $f + ', so nothing can be written'); Beat 'DONE'; return }
$j = Get-Content $f -Raw | ConvertFrom-Json
if (-not $j.ui) { $j | Add-Member -NotePropertyName ui -NotePropertyValue ([pscustomobject]@{}) -Force }
if ($j.ui.PSObject.Properties['language']) { $j.ui.language = $BadKey } else { $j.ui | Add-Member -NotePropertyName language -NotePropertyValue $BadKey -Force }
($j | ConvertTo-Json -Depth 8) | Set-Content -Path $f -Encoding UTF8
Beat ('  the settings file now says ui.language = [' + $BadKey + ']; whole file: ' + ((@(Get-Content $f)) -join ' '))
$logFile = Join-Path $script:appData ('logs\ryxo.log')
$before = 0
if (Test-Path $logFile) { $before = @(Get-Content $logFile -ErrorAction SilentlyContinue).Count }
$lo = Join-Path $OutDir 'notice-launch-out.txt'; $le = Join-Path $OutDir 'notice-launch-err.txt'
$lp = Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir -PassThru -RedirectStandardOutput $lo -RedirectStandardError $le
Beat ('  the launcher started, pid ' + $lp.Id)

$seen = $false
$t = 0
while ($t -lt 40 -and -not $seen) {
  Start-Sleep -Seconds 1; $t++
  if (@(Ryxo-Windows).Count -gt 0) { $seen = $true; Beat ('  a Ryxo window appeared at ' + $t + ' s') }
}
Report-State ('N3 at ' + $t + ' s, the first second the window is up')
Shot ('1s')
Start-Sleep -Seconds 2
Report-State 'N4 three seconds after the window came up'
Shot ('3s')
Start-Sleep -Seconds 6
Report-State 'N5 nine seconds after the window came up'
Shot ('9s')

Beat 'N6: what the launch wrote to stdout and stderr'
foreach ($pair in @(@($lo, 'stdout'), @($le, 'stderr'))) {
  if (Test-Path $pair[0]) {
    $lines = @(Get-Content $pair[0] -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' })
    Beat ('  ' + $pair[1] + ': ' + $lines.Count + ' non-empty line(s)')
    foreach ($l in @($lines | Select-Object -First 20)) { Beat ('    ' + $pair[1] + ': ' + $l) }
  } else { Beat ('  ' + $pair[1] + ': no file was written') }
}

Beat 'N7: the app log from the moment of the start'
if (Test-Path $logFile) {
  $all = @(Get-Content $logFile -ErrorAction SilentlyContinue)
  Beat ('  the log has ' + $all.Count + ' line(s) now, ' + $before + ' before the start')
  foreach ($l in @($all | Select-Object -Skip $before | Select-Object -First 40)) { Beat ('    log: ' + $l) }
  foreach ($l in @($all | Where-Object { $_ -match '(?i)language|fallback|notice|english' } | Select-Object -Last 10)) { Beat ('    log matching language: ' + $l) }
} else { Beat '  there is no app log' }

foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { try { $pp.Kill() } catch { } }
Beat 'DONE'
