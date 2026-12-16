<#
The Theme Studio's "take a part from a theme" path, driven as a person drives it.

The text layer tried this headlessly: it selected the source theme in the dropdown, fired the button's handler in
code, waited for the rebuild, and the composition line still read that nothing had been taken. That is a statement
about their harness, not about the button, and the gap between firing an event and clicking a control is exactly the
gap that hid three faults today. So this clicks.

Nothing here asserts a pass. Every line is a reading, and it is written so that a click which lands on nothing still
leaves the control list behind for the next attempt:
  - the settings file's ui.language at the same instant as the names are read, because 112 is a frozen commit and the
    language in it decides what every label is;
  - the full list of items the source dropdown offers, before anything is picked;
  - the composition line before the click, then the click, then the same line again;
  - if the line does not change, the whole panel's text is dumped, because a part that landed somewhere unexpected is
    still a part that landed and it changes what the defect is;
  - the element list before and after, so the controls are recoverable from the artifact alone.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Lang = 'de'
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-studio-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$win32 = @'
using System;
using System.Runtime.InteropServices;
public static class W32 {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  public const uint DOWN = 0x0002, UP = 0x0004;
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(120); mouse_event(DOWN, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(UP, 0, 0, 0, IntPtr.Zero); }
}
'@
try { Add-Type -TypeDefinition $win32 -ErrorAction Stop } catch { }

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
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    if ($n -match '(?i)^ryxo') { return $w }
  }
  return $null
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
    $r = $null
    try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $w = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $w = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; AutoId = $ai; X = $x; Y = $y; W = $w; H = $h }
  }
  return $out
}

function Dump-Els([string]$tag) {
  $els = @(Get-Els)
  Beat ('  ' + $tag + ': elements ' + $els.Count)
  $byType = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' } | Group-Object Type)
  foreach ($g in $byType) { Beat ('    ' + ($g.Name -replace 'ControlType\.', '') + ' x' + $g.Count) }
  foreach ($e in @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.W -gt 0 -and $_.H -gt 0 } | Select-Object -First 120)) {
    Beat ('    el ' + ($e.Type -replace 'ControlType\.', '') + ' [' + $e.Name.Trim() + '] ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H)
  }
}

function Combos-Live {
  $out = @()
  if (-not $script:win) { return @() }
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { return @() }
  foreach ($e in $all) {
    $isCombo = $false
    try { if ($e.Current.ControlType.ProgrammaticName -match 'ComboBox') { $isCombo = $true } } catch { }
    if ($isCombo) { $out += $e }
  }
  return $out
}
function Combo-Value($e) {
  # the seven dropdowns expose no Name at all, so the only way to know what is selected is the value pattern
  try {
    $vp = $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    return [string]$vp.Current.Value
  } catch { return '<the value pattern is not available>' }
}
function Beat-Combo-Values([string]$tag) {
  $cs = @(Combos-Live)
  Beat ('  ' + $tag + ': ' + $cs.Count + ' ComboBox element(s) and their own values:')
  $i = 0
  foreach ($c in $cs) {
    $i++
    $v = Combo-Value $c
    $ai = ''; try { $ai = $c.Current.AutomationId } catch { }
    Beat ('    combo ' + $i + ' AutoId=' + $ai + ' value=[' + $v + ']')
  }
}
function Crop-Shot([string]$tag, [int]$x, [int]$y, [int]$w, [int]$h) {
  # a person can see whether the dropdown now shows a theme name; the value pattern may not be implemented at all,
  # so the picture is the cheaper proof and the two together also say something about the ComboBox's accessibility
  try {
    $pad = 40
    $rx = [Math]::Max(0, $x - $pad); $ry = [Math]::Max(0, $y - $pad)
    $rw = [Math]::Min($w + (2 * $pad), 1200); $rh = [Math]::Min($h + (2 * $pad), 400)
    $bmp = New-Object System.Drawing.Bitmap($rw, $rh)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($rx, $ry, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('studio-' + $tag + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  crop saved: ' + $f + ' (' + $rw + 'x' + $rh + ' from ' + $rx + ',' + $ry + ')')
  } catch { Beat ('  the crop could not be taken: ' + $_.Exception.Message) }
}
function Empty-Name-Census([string]$tag) {
  Settings-Language | Out-Null
  # a control a screen reader can reach but cannot name is worse than one that names itself in the wrong language
  $els = @(Get-Els)
  $kinds = @('Button', 'ComboBox', 'Edit', 'CheckBox', 'RadioButton', 'TabItem', 'ListItem', 'Slider', 'MenuItem', 'Hyperlink')
  Beat ('  ' + $tag + ': interactive controls by kind, total and how many have no accessible name:')
  foreach ($k in $kinds) {
    $all = @($els | Where-Object { $_.Type -match $k })
    if ($all.Count -eq 0) { continue }
    $empty = @($all | Where-Object { -not $_.Name -or $_.Name.Trim() -eq '' })
    Beat ('    ' + $k + ': ' + $all.Count + ' total, ' + $empty.Count + ' with no name')
  }
}
function Click-El($el) {
  $cx = SafeInt ($el.X + $el.W / 2); $cy = SafeInt ($el.Y + $el.H / 2)
  Beat ('    clicking [' + $el.Name + '] at ' + $cx + ',' + $cy)
  try { [W32]::Click($cx, $cy) } catch { Beat ('    the click threw: ' + $_.Exception.Message) }
}

function Settings-Language {
  $f = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $f)) { Beat ('  the settings file does not exist yet: ' + $f); return '' }
  $j = $null
  try { $j = Get-Content $f -Raw | ConvertFrom-Json } catch { Beat ('  the settings file is not JSON: ' + $_.Exception.Message); return '' }
  $lang = ''
  try { $lang = [string]$j.ui.language } catch { }
  Beat ('  the settings file right now: ' + $f + ' (' + (Get-Item $f).Length + ' bytes), ui.language = [' + $lang + ']')
  return $lang
}

function Set-Language([string]$want) {
  # the app writes ui.language into settings-<edition>.json, so it can be set before a start the same way the pick
  # would set it. The file has to exist first, which means one start and one clean stop.
  $f = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $f)) { Beat '  no settings file to edit yet'; return $false }
  $j = $null
  try { $j = Get-Content $f -Raw | ConvertFrom-Json } catch { Beat '  the settings file is not JSON, so it is not edited'; return $false }
  if (-not $j.ui) { $j | Add-Member -NotePropertyName ui -NotePropertyValue ([pscustomobject]@{}) -Force }
  if ($j.ui.PSObject.Properties['language']) { $j.ui.language = $want } else { $j.ui | Add-Member -NotePropertyName language -NotePropertyValue $want -Force }
  ($j | ConvertTo-Json -Depth 8) | Set-Content -Path $f -Encoding UTF8
  Beat ('  ui.language set to [' + $want + '] in ' + $f + ' before the next start')
  return $true
}

function Start-App([string]$why) {
  $entry = Join-Path $script:appDir 'Ryxo.cmd'
  if (-not (Test-Path $entry)) { Beat ('  no Ryxo.cmd in ' + $script:appDir); return $null }
  Beat ('  starting ' + $entry + ' (' + $why + ')')
  Start-Process -FilePath $entry -WorkingDirectory $script:appDir | Out-Null
  $t = 0
  while ($t -lt 120) {
    Start-Sleep -Seconds 4; $t += 4
    $w = App-Window
    if ($w) {
      $script:win = $w
      $n = ''; try { $n = $w.Current.Name } catch { }
      Beat ('  window is up after ' + $t + ' s: [' + $n + ']')
      Start-Sleep -Seconds 6
      return $w
    }
  }
  Beat ('  no window within 120 s')
  return $null
}

function Stop-App {
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { try { $pp.Kill(); Beat ('  closed ' + $pp.ProcessName + ' pid ' + $pp.Id) } catch { } }
  Start-Sleep -Seconds 5
}

Beat ('S0: installing ' + $Edition + ' from ' + $Root)
$setup = Join-Path $Root 'Setup.cmd'
if (-not (Test-Path $setup)) { Beat '  the package has no Setup.cmd at its root'; Beat 'DONE'; return }
$io = Join-Path $OutDir 'studio-install-out.txt'
$ie = Join-Path $OutDir 'studio-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 12)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 6)) { Beat ('    err: ' + $l) }
Beat ('  installed-edition.txt: [' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' ') + ']')

Beat 'S1: one start so the settings file exists, then stop'
$w = Start-App 'first start, to create the settings file'
if (-not $w) { Beat '  the app did not start, so nothing below can run'; Beat 'DONE'; return }
Settings-Language | Out-Null
Stop-App

Beat ('S2: set ui.language to ' + $Lang + ' and start again')
Set-Language $Lang | Out-Null
$w = Start-App ('a start in ' + $Lang)
if (-not $w) { Beat '  the app did not start in the asked-for language'; Beat 'DONE'; return }
Settings-Language | Out-Null
Dump-Els 'S2 after the start'

Beat 'S3: open the Theme Studio from the rail'
$els = @(Get-Els)
$studio = $null
foreach ($e in $els) {
  if ($e.Name -and $e.Name -match '(?i)^(themen-studio|theme-studio)$') { $studio = $e; break }
}
if (-not $studio) {
  Beat '  no rail item matching Theme-Studio or Themen-Studio was found; the rail carries:'
  foreach ($e in @($els | Where-Object { $_.W -gt 100 -and $_.H -ge 24 -and $_.Name } | Select-Object -First 40)) { Beat ('    rail candidate [' + $e.Name + '] ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H) }
  Beat 'DONE'
  return
}
Click-El $studio
Start-Sleep -Seconds 8
Dump-Els 'S3 after opening the Theme Studio'

Beat 'S4: find the source selector by its own value, not by its position'
Beat-Combo-Values 'before anything is touched'
$srcIdx = -1
$cs = @(Combos-Live)
$i = 0
foreach ($c in $cs) {
  $i++
  $v = Combo-Value $c
  # the source selector is the one whose value is the prompt about taking a part from a theme
  if ($v -match '(?i)teil|part|parte|partie|部件') { $srcIdx = $i; Beat ('  the source selector is combo ' + $i + ' (value [' + $v + '])') }
}
if ($srcIdx -lt 1) { Beat '  no ComboBox carries the take-a-part prompt, so the source selector cannot be identified'; Beat 'DONE'; return }
$srcEl = $cs[$srcIdx - 1]
$srcAuto = $srcEl.Current.AutomationId
$box = $null
foreach ($e in @(Get-Els)) { if ($e.AutoId -eq $srcAuto) { $box = $e; break } }
if (-not $box) { Beat '  the source selector has no geometry, so it cannot be clicked'; Beat 'DONE'; return }
# the panel scrolls: on the first attempt the source selector sat at y=1206 in a 768-tall window, the click landed
# on nothing, and the only list item in the tree was the system menu. Scroll until it is inside the window.
$wr = $null; try { $wr = $script:win.Current.BoundingRectangle } catch { }
$winBottom = 700
if ($wr) { $winBottom = (SafeInt $wr.Y) + (SafeInt $wr.Height) - 60 }
Beat ('  the source selector is at y=' + $box.Y + '; the window bottom for clicking is ' + $winBottom)
$tries = 0
while ($box.Y -gt $winBottom -and $tries -lt 12) {
  $tries++
  try { [W32]::SetCursorPos(600, 500); [W32]::mouse_event(0x0800, 0, 0, -360, [IntPtr]::Zero) } catch { }
  Start-Sleep -Seconds 2
  $box = $null
  foreach ($e in @(Get-Els)) { if ($e.AutoId -eq $srcAuto) { $box = $e; break } }
  if (-not $box) { break }
  Beat ('  after scroll ' + $tries + ' the source selector is at y=' + $box.Y)
}
if (-not $box) { Beat '  the source selector disappeared while scrolling'; Beat 'DONE'; return }
if ($box.Y -gt $winBottom) { Beat ('  the source selector never came inside the window (' + $box.Y + ' > ' + $winBottom + '), so it is not clicked'); Beat 'DONE'; return }
Click-El $box
Start-Sleep -Seconds 3
$items = @((Get-Els) | Where-Object { $_.Type -match 'ListItem|MenuItem' -and $_.W -gt 0 -and $_.H -gt 0 -and $_.Name -and $_.Name.Trim() -ne '' })
Beat ('  the open source dropdown offers ' + $items.Count + ' visible entr(ies):')
foreach ($it in $items) { Beat ('    item [' + $it.Name.Trim() + '] at ' + $it.X + ',' + $it.Y + ' ' + $it.W + 'x' + $it.H) }
if ($items.Count -eq 0) { Beat '  the source dropdown opened and exposed no visible items - that is the finding'; Beat 'DONE'; return }
$want = $items[0]
foreach ($it in $items) { if ($it.Name -match '(?i)neon|glass|black') { $want = $it; break } }
Beat ('  picking [' + $want.Name.Trim() + '] in the source selector')
Click-El $want
Start-Sleep -Seconds 4
Beat-Combo-Values 'after the pick'
$nowSrc = Combo-Value $cs[$srcIdx - 1]
Beat ('  the source selector now reads [' + $nowSrc + ']; the pick took: ' + (-not ($nowSrc -match '(?i)teil|part|parte|partie|部件')))
Crop-Shot 'source-after-pick' $box.X $box.Y $box.W $box.H
Empty-Name-Census 'the studio panel'

Beat 'S5: the composition line before the click'
$els = @(Get-Els)
$before = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Type -match 'Text' })
foreach ($t in $before) { if ($t.Name -match '(?i)teil|übernommen|uebernommen|keine') { Beat ('    line before: [' + $t.Name.Trim() + ']') } }

Beat 'S6: find the take-the-colours control, whatever control type the app exposes it as'
$els = @(Get-Els)
$hits = @($els | Where-Object { $_.Name -and $_.Name -match '(?i)bernimm|bernehmen|farben' })
Beat ('  elements whose name mentions take, apply or colours: ' + $hits.Count)
foreach ($h in $hits) { Beat ('    candidate ' + ($h.Type -replace 'ControlType\.', '') + ' [' + $h.Name.Trim() + '] ' + $h.X + ',' + $h.Y + ' ' + $h.W + 'x' + $h.H) }
$btn = $null
foreach ($h in $hits) { if ($h.Name -match '(?i)^(übernimm|uebernimm)' -and $h.W -gt 0) { $btn = $h; break } }
if (-not $btn) {
  Beat '  no element starts with Übernimm, so the panel is scrolled and searched again - the control may be below the fold'
  for ($k = 1; $k -le 6; $k++) {
    try { [W32]::SetCursorPos(600, 500); [W32]::mouse_event(0x0800, 0, 0, -360, [IntPtr]::Zero) } catch { }
    Start-Sleep -Seconds 2
  }
  $els = @(Get-Els)
  $hits = @($els | Where-Object { $_.Name -and $_.Name -match '(?i)bernimm|bernehmen|farben' })
  Beat ('  after scrolling, elements whose name mentions take, apply or colours: ' + $hits.Count)
  foreach ($h in $hits) { Beat ('    candidate ' + ($h.Type -replace 'ControlType\.', '') + ' [' + $h.Name.Trim() + '] ' + $h.X + ',' + $h.Y + ' ' + $h.W + 'x' + $h.H) }
  foreach ($h in $hits) { if ($h.Name -match '(?i)^(übernimm|uebernimm)' -and $h.W -gt 0) { $btn = $h; break } }
}
if (-not $btn) {
  Beat '  the take control was not found on the page even after scrolling, so nothing is clicked and the candidate list above is the finding'
  Beat 'DONE'
  return
}
Beat ('  the control: ' + ($btn.Type -replace 'ControlType\.', '') + ' [' + $btn.Name + '] at ' + $btn.X + ',' + $btn.Y + ' ' + $btn.W + 'x' + $btn.H)
Click-El $btn
Start-Sleep -Seconds 6

Beat 'S7: the same line after the click'
$els = @(Get-Els)
$after = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Type -match 'Text' })
foreach ($t in $after) { if ($t.Name -match '(?i)teil|übernommen|uebernommen|keine') { Beat ('    line after: [' + $t.Name.Trim() + ']') } }
$b = @($before | ForEach-Object { $_.Name.Trim() }) -join ' | '
$a = @($after | ForEach-Object { $_.Name.Trim() }) -join ' | '
Beat ('  the line changed: ' + ($a -ne $b))
if ($a -eq $b) {
  Beat '  the line did not change, so the whole panel is dumped - a part that landed somewhere unexpected is still a part that landed:'
  foreach ($t in @($after | Where-Object { $_.W -gt 100 -and $_.H -gt 0 } | Select-Object -First 60)) { Beat ('    panel [' + $t.Name.Trim() + '] ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H) }
}

Beat 'S8: the settings file and the app log after the click'
Settings-Language | Out-Null
$log = Join-Path $script:appData ('logs\ryxo.log')
if (Test-Path $log) { foreach ($l in @(Get-Content $log -ErrorAction SilentlyContinue | Select-Object -Last 25)) { Beat ('    log: ' + $l) } }
Dump-Els 'S8 final'
Beat 'DONE'
