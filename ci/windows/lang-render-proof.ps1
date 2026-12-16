<#
The four languages nobody has looked at yet: Spanish, French, Brazilian Portuguese and Chinese, each rendered on a
real Windows image with Segoe UI and whatever CJK fallback the image has.

Nothing here asserts a pass. For each language it prints, as readings:
  - the window title and the About line, verbatim;
  - the text elements the page exposes: how many, how many end in an ellipsis, how many are clipped by their own
    container (width within a pixel of the parent's and the string ending mid-word cannot be told from geometry, so
    what is measured is the ellipsis and the per-character advance);
  - the per-character advance for the strings in that language, because the app asks for Segoe UI and ships no font
    of its own: Chinese in Segoe UI has to fall back to a system CJK face, and if the face is missing the string
    still exists in the accessibility tree with the right characters while the screen shows boxes. A width far below
    the median advance is the measurable trace of that, and every outlier is printed with its string so the reader
    can look at the screenshot and decide;
  - the resolved font family if the automation can see it, and an explicit line when it cannot, rather than an
    implication that the fallback worked.
Each language is measured on the page the app opens on, so the four are comparable with each other. The Arabic
figures were taken on the Skins page and are not comparable with these; that is said here so nobody lines them up.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Langs = 'es,fr,pt-br,zh-cn'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-render-' + $Edition + '.txt')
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
$script:win = $null

function App-Window {
  # the first window whose title starts with Ryxo was "RYXO Desktop Dock" on the French and Chinese starts, and
  # both languages were measured on a dock instead of the interface. Every candidate is printed, and the largest
  # window wins, because the interface is the big one.
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cands = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    if ($n -notmatch '(?i)ryxo') { continue }
    $r = $null; try { $r = $w.Current.BoundingRectangle } catch { }
    $area = 0
    if ($r) { $area = (SafeInt $r.Width) * (SafeInt $r.Height) }
    # area alone is not a discriminator: a desktop layer covers exactly the same rectangle as the window.
    # The app's own window is titled "Ryxo - <something> Edition"; a layer or a dock is titled "RYXO Desktop ...".
    $score = 0
    if ($n -match '(?i)^ryxo\s*-\s*.+edition') { $score = 2 } elseif ($n -notmatch '(?i)^ryxo\s+desktop') { $score = 1 }
    $cands += [pscustomobject]@{ Win = $w; Title = $n; Area = $area; Score = $score }
  }
  foreach ($c in $cands) {
    # every candidate gets its element count, so a run where the picker chose wrong is obviously wrong in the log
    # instead of quietly plausible: the interface has hundreds of elements, a dock has tens
    $n = -1
    try { $n = $c.Win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition).Count } catch { }
    Beat ('  a Ryxo window is up: [' + $c.Title + '] area ' + $c.Area + ', elements ' + $n + ', title score ' + $c.Score)
  }
  if ($cands.Count -eq 0) { return $null }
  $best = @($cands | Sort-Object Score, Area -Descending)[0]
  Beat ('  the window chosen to measure: [' + $best.Title + '] area ' + $best.Area + ' score ' + $best.Score)
  return $best.Win
}

function Get-Els {
  if (-not $script:win) { return @() }
  $out = @()
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { return @() }
  foreach ($e in $all) {
    $nm = ''; $ct = ''; $ai = ''
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    try { $ai = [string]$e.Current.AutomationId } catch { }
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $w = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $w = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; AutoId = $ai; X = $x; Y = $y; W = $w; H = $h }
  }
  return $out
}

function Settings-Language {
  $f = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $f)) { Beat ('  the settings file does not exist yet: ' + $f); return '' }
  $j = $null
  try { $j = Get-Content $f -Raw | ConvertFrom-Json } catch { Beat ('  the settings file is not JSON'); return '' }
  $lang = ''
  try { $lang = [string]$j.ui.language } catch { }
  Beat ('  settings: ' + (Split-Path $f -Leaf) + ' ' + (Get-Item $f).Length + ' bytes, ui.language = [' + $lang + ']')
  return $lang
}

function Set-Language([string]$want) {
  $f = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $f)) { Beat '  no settings file to edit yet'; return $false }
  $j = $null
  try { $j = Get-Content $f -Raw | ConvertFrom-Json } catch { Beat '  the settings file is not JSON'; return $false }
  if (-not $j.ui) { $j | Add-Member -NotePropertyName ui -NotePropertyValue ([pscustomobject]@{}) -Force }
  if ($j.ui.PSObject.Properties['language']) { $j.ui.language = $want } else { $j.ui | Add-Member -NotePropertyName language -NotePropertyValue $want -Force }
  ($j | ConvertTo-Json -Depth 8) | Set-Content -Path $f -Encoding UTF8
  Beat ('  ui.language set to [' + $want + '] before the next start')
  return $true
}

function Start-App([string]$why) {
  $entry = Join-Path $script:appDir 'Ryxo.cmd'
  if (-not (Test-Path $entry)) { Beat ('  no Ryxo.cmd in ' + $script:appDir); return $null }
  Start-Process -FilePath $entry -WorkingDirectory $script:appDir | Out-Null
  $t = 0
  while ($t -lt 120) {
    Start-Sleep -Seconds 4; $t += 4
    $w = App-Window
    if ($w) {
      $script:win = $w
      $n = ''; try { $n = $w.Current.Name } catch { }
      Beat ('  window is up after ' + $t + ' s, title [' + $n + '] (' + $why + ')')
      Start-Sleep -Seconds 8
      return $w
    }
  }
  Beat '  no window within 120 s'
  return $null
}

function Stop-App {
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { try { $pp.Kill() } catch { } }
  Start-Sleep -Seconds 5
}

function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    # Windows filenames are case-insensitive: pt-br and pt-BR wrote the same file and the artifact kept only the
    # last one. Every tag is sanitised so two languages can never collide on disk.
    $safe = ($tag -replace '[^A-Za-z0-9_-]', '_')
    $f = Join-Path $OutDir ('render-' + $safe + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}

Beat ('R0: installing ' + $Edition + ' from ' + $Root)
$setup = Join-Path $Root 'Setup.cmd'
if (-not (Test-Path $setup)) { Beat '  the package has no Setup.cmd at its root'; Beat 'DONE'; return }
$io = Join-Path $OutDir 'render-install-out.txt'
$ie = Join-Path $OutDir 'render-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 10)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 6)) { Beat ('    err: ' + $l) }

Beat 'R1: one start so the settings file exists, then stop'
$w = Start-App 'first start, to create the settings file'
if (-not $w) { Beat '  the app did not start, so nothing below can run'; Beat 'DONE'; return }
Settings-Language | Out-Null
Stop-App

foreach ($lang in ($Langs -split ',')) {
  $lang = $lang.Trim()
  Beat ('R2: language [' + $lang + ']')
  Set-Language $lang | Out-Null
  $w = Start-App ('a start in ' + $lang)
  if (-not $w) { Beat ('  the app did not start in ' + $lang + ', so nothing is measured for it'); continue }
  Settings-Language | Out-Null
  $title = ''; try { $title = $w.Current.Name } catch { }
  Beat ('  the window title in [' + $lang + ']: [' + $title + ']')
  $els = @(Get-Els)
  $texts = @($els | Where-Object { $_.Type -match 'Text' -and $_.Name -and $_.Name.Trim() -ne '' })
  $ell = @($texts | Where-Object { $_.Name.Trim().EndsWith([string][char]0x2026) -or $_.Name.Trim().EndsWith('...') })
  Beat ('  text elements: ' + $texts.Count + ', ending in an ellipsis: ' + $ell.Count)
  foreach ($t in @($ell | Select-Object -First 12)) { Beat ('    ellipsis: [' + $t.Name.Trim() + '] ' + $t.W + 'x' + $t.H) }
  $about = @($texts | Where-Object { $_.Name -match '(?i)edition|إصدار|edición|édition|edição|版本' })
  foreach ($a in @($about | Select-Object -First 6)) { Beat ('  the About line in [' + $lang + ']: [' + $a.Name.Trim() + ']') }
  # per-character advance: the measurable trace of a font that has no glyph for the characters in the string
  $adv = @()
  foreach ($t in $texts) {
    $len = $t.Name.Trim().Length
    if ($len -ge 4 -and $t.W -gt 0) { $adv += [pscustomobject]@{ Per = [math]::Round($t.W / $len, 2); Name = $t.Name.Trim(); W = $t.W; H = $t.H; Len = $len } }
  }
  if ($adv.Count -gt 0) {
    $med = ($adv | Sort-Object Per | Select-Object -Skip ([int]($adv.Count / 2)) -First 1).Per
    Beat ('  per-character advance: median ' + $med + ' px over ' + $adv.Count + ' string(s)')
    $low = @($adv | Where-Object { $_.Per -lt ($med * 0.5) } | Sort-Object Per)
    Beat ('  strings whose advance is under half the median, which is where a missing glyph would show: ' + $low.Count)
    foreach ($l in @($low | Select-Object -First 15)) { Beat ('    narrow: ' + $l.Per + ' px/char over ' + $l.Len + ' chars, ' + $l.W + 'x' + $l.H + ': [' + $l.Name + ']') }
  } else { Beat '  no string was long enough to measure an advance' }
  Shot ('lang-' + $lang)
  Beat ('  the accessibility tree does not expose the resolved font family, so nothing here says which face drew these characters - the screenshot is the evidence for that')
  Stop-App
}
Beat 'DONE'
