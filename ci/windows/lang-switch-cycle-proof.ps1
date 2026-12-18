<#
The live switch, both ways, twice: does a page survive being rebuilt more than once?

AssistantView.onLanguage clears the page and calls build(), and build() threw "Children: duplicate children added" part way
through, so the page was built and never added and the window kept showing a stale paint. Gaming lost its five inputs the
same way. A page that rebuilds correctly once may still throw on the second attempt, so this run switches the interface
language four times - Arabic, English, Arabic, English - and after every switch reads:

  * the AI Assistant page: how many text nodes lie inside its content region, and the luminance of that region;
  * the Gaming Center page: how many interactive controls it holds and the names of its inputs;
  * the heading each page reports, and the language the settings file says at that instant.

Pages are opened by their own names in whichever language is current, never by rail index.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-langcycle-' + $Edition + '.txt')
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
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(150); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); }
  public static void Wheel(int x, int y, int notches) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(120);
    int n = Math.Abs(notches);
    for (int i = 0; i < n; i++) { mouse_event(0x0800, 0, 0, (notches < 0 ? -120 : 120), IntPtr.Zero); System.Threading.Thread.Sleep(120); }
  }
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
$script:appLog = Join-Path $script:appData 'logs\ryxo.log'
$script:win = $null
$script:railSide = 'left'
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('cycle-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
function Region([int]$x, [int]$y, [int]$w, [int]$h, [string]$tag) {
  try {
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $sum = 0.0; $mx = 0; $n = 0; $cols = @{}
    for ($yy = 0; $yy -lt $h; $yy += 2) {
      for ($xx = 0; $xx -lt $w; $xx += 2) {
        $p = $bmp.GetPixel($xx, $yy)
        $l = 0.2126 * $p.R + 0.7152 * $p.G + 0.0722 * $p.B
        $sum += $l; $n++
        if ($l -gt $mx) { $mx = $l }
        $k = '' + $p.R + ',' + $p.G + ',' + $p.B
        if (-not $cols.ContainsKey($k)) { $cols[$k] = 1 }
      }
    }
    $g.Dispose(); $bmp.Dispose()
    if ($n -gt 0) { Beat ('  REGION [' + $tag + ']: mean ' + [math]::Round($sum / $n, 1) + ', brightest ' + [math]::Round($mx, 1) + ', distinct colours ' + $cols.Count) }
  } catch { Beat ('  the region could not be read: ' + $_.Exception.Message) }
}
function App-Window {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cands = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    if ($n -notmatch '(?i)ryxo') { continue }
    $r = $null; try { $r = $w.Current.BoundingRectangle } catch { }
    $area = 0
    if ($r) { $area = (SafeInt $r.Width) * (SafeInt $r.Height) }
    $score = 0
    if ($n -match '(?i)^ryxo\s*-\s*.+edition') { $score = 2 } elseif ($n -notmatch '(?i)^ryxo\s+desktop') { $score = 1 }
    $cands += [pscustomobject]@{ Win = $w; Title = $n; Area = $area; Score = $score }
  }
  $strict = @($cands | Where-Object { $_.Score -ge 2 })
  if ($strict.Count -eq 0) { return $null }
  return @($strict | Sort-Object Area -Descending)[0].Win
}
function WinRect {
  if (-not $script:win) { return $null }
  $r = $null; try { $r = $script:win.Current.BoundingRectangle } catch { }
  if (-not $r) { return $null }
  return [pscustomobject]@{ L = (SafeInt $r.X); T = (SafeInt $r.Y); R = (SafeInt ($r.X + $r.Width)); B = (SafeInt ($r.Y + $r.Height)) }
}
function Get-Els {
  if (-not $script:win) { return @() }
  $out = @()
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { return @() }
  foreach ($e in $all) {
    $nm = ''; $ct = ''
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $w = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $w = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; X = $x; Y = $y; W = $w; H = $h }
  }
  return $out
}
function Arabic-Chars([string]$t) { if (-not $t) { return 0 }; return ([regex]::Matches($t, '[\u0600-\u06FF]')).Count }
function Rail-Items {
  $els = @(Get-Els)
  $wr0 = WinRect
  $col = @($els | Where-Object {
    $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and
    $_.Name -and $_.Name.Trim() -ne '' -and $_.Name.Trim() -notmatch '^v\d' -and
    $_.Name.Trim() -notmatch '(?i)^main$|^(?i)system$|^(?i)^info$' -and $_.Name.Trim() -notmatch '(?i)^scroll (up|down)$' -and
    $(if ($script:railSide -eq 'right') { $wr0 -and $_.X -gt ($wr0.R - 300) } else { $_.X -lt 250 })
  } | Sort-Object Y)
  $seen = @{}; $uniq = @()
  foreach ($e in $col) { $k = $e.Name.Trim() + '|' + $e.Y; if (-not $seen.ContainsKey($k)) { $seen[$k] = 1; $uniq += $e } }
  return @($uniq)
}
function In-View([int]$cx, [int]$cy) {
  $wr = WinRect
  if (-not $wr) { return $false }
  if ($script:railSide -eq 'right') { if ($cx -lt ($wr.R - 300) -or $cx -gt ($wr.R - 5)) { return $false } }
  else { if ($cx -lt ($wr.L + 5) -or $cx -gt ($wr.L + 255)) { return $false } }
  if ($cy -lt ($wr.T + 60) -or $cy -gt ($wr.B - 15)) { return $false }
  return $true
}
function Rail-Reveal([string]$label) {
  $wr = WinRect
  if (-not $wr) { return $null }
  $cxRail = $wr.L + 120; if ($script:railSide -eq 'right') { $cxRail = $wr.R - 120 }
  for ($i = 0; $i -le 14; $i++) {
    $hit = @(Rail-Items | Where-Object { $_.Name.Trim() -eq $label })
    if ($hit.Count -eq 0) { return $null }
    $e = $hit[0]
    $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
    if (In-View $cx $cy) { return $e }
    $dir = -1; if ($cy -lt ($wr.T + 60)) { $dir = 1 }
    [W32]::Wheel($cxRail, (SafeInt (($wr.T + $wr.B) / 2)), $dir)
    Start-Sleep -Seconds 2
  }
  return $null
}
function Open-Page([string]$label) {
  $e = Rail-Reveal $label
  if (-not $e) { Beat ('  OPEN: [' + $label + '] is not in the rail'); return $false }
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  if (-not (In-View $cx $cy)) { Beat ('  OPEN: the point for [' + $label + '] is outside the rail viewport'); return $false }
  [W32]::Click($cx, $cy)
  Start-Sleep -Seconds 7
  Beat ('  OPEN: clicked [' + $label + ']; the heading now reads [' + (Read-Heading) + ']')
  return $true
}
function Read-Heading {
  $cands = @(Get-Els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.Y -gt 80 -and $_.Y -lt 260 -and $_.H -ge 18 -and $_.W -gt 40 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0'
  })
  if ($cands.Count -eq 0) { return '(no heading found)' }
  return @($cands | Sort-Object H -Descending)[0].Name.Trim()
}
function Settings-Line([string]$why) {
  $sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $sf)) { Beat ('  ' + $why + ': no settings file'); return '' }
  $raw = ''
  try { $raw = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { }
  Beat ('  ' + $why + ': ui.language = [' + $raw + ']')
  return $raw
}
function Switch-To([string]$want) {
  # Settings by its current label, then the language dropdown, then the row for the wanted language: Arabic is found by
  # its own script, English by the word English. The dropdown names every entry in its own language.
  $sf = Join-Path $script:appDir 'Ryxo.cmd'
  $settingsLabel = 'Settings'; if ($want -eq 'English') { $settingsLabel = 'الإعدادات' }
  if (-not (Open-Page $settingsLabel)) { Beat ('  SWITCH to ' + $want + ': Settings could not be opened'); return $false }
  $box = @(Get-Els | Where-Object { $_.Type -match '(?i)combobox' -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
  if ($box.Count -eq 0) { Beat ('  SWITCH to ' + $want + ': no named dropdown on Settings'); return $false }
  $b = $box[0]
  $before = @(Get-Els | ForEach-Object { $_.Name })
  Beat ('  SWITCH to ' + $want + ': the dropdown shows [' + $b.Name + '] at ' + $b.X + ',' + $b.Y)
  [W32]::Click((SafeInt ($b.X + $b.W / 2)), (SafeInt ($b.Y + $b.H / 2)))
  Start-Sleep -Seconds 2
  $new = @(Get-Els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and ($before -notcontains $_.Name) } | Sort-Object Y)
  Beat ('  SWITCH to ' + $want + ': entries the open dropdown exposes: ' + $new.Count)
  $hit = @()
  if ($want -eq 'Arabic') { $hit = @($new | Where-Object { (Arabic-Chars $_.Name) -gt 0 -and $_.W -gt 100 } | Sort-Object Y) }
  else { $hit = @($new | Where-Object { $_.Name.Trim() -eq $want -and $_.W -gt 100 } | Sort-Object Y) }
  if ($hit.Count -eq 0) { $hit = @($new | Where-Object { $_.Name.Trim() -eq $want } | Sort-Object Y) }
  if ($hit.Count -eq 0) { Beat ('  SWITCH to ' + $want + ': no row for it in the open dropdown'); return $false }
  Beat ('  SWITCH to ' + $want + ': clicking the row [' + $hit[0].Name + ']')
  [W32]::Click((SafeInt ($hit[0].X + $hit[0].W / 2)), (SafeInt ($hit[0].Y + $hit[0].H / 2)))
  Start-Sleep -Seconds 5
  Settings-Line ('after switching to ' + $want) | Out-Null
  # the rail mirrors, so the side is re-counted after every switch
  $wrS = WinRect
  $elsS = @(Get-Els)
  $leftN = @($elsS | Where-Object { $_.X -lt 250 -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count
  $rightN = 0
  if ($wrS) { $rightN = @($elsS | Where-Object { $_.X -gt ($wrS.R - 300) -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count }
  Beat ('  RAIL SIDE: ' + $leftN + ' on the left, ' + $rightN + ' on the right')
  if ($rightN -gt $leftN) { $script:railSide = 'right' } else { $script:railSide = 'left' }
  Beat ('  RAIL SIDE: the rail is read on the ' + $script:railSide)
  return $true
}
function Read-Page([string]$tag) {
  # the content region of whatever page is open, and how many text nodes lie inside it
  $wr = WinRect
  $x0 = 200; $x1 = 800
  if ($script:railSide -eq 'right') { $x0 = 0; $x1 = ($wr.R - 300) }
  $els = @(Get-Els)
  $texts = @($els | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' })
  $inside = @($texts | Where-Object { $_.X -ge $x0 -and ($_.X + $_.W) -le $x1 -and $_.Y -ge 100 -and ($_.Y + $_.H) -le 660 })
  Beat ('  PAGE [' + $tag + ']: ' + $texts.Count + ' text node(s) in the window; ' + $inside.Count + ' lie entirely inside the content region x ' + $x0 + '..' + $x1)
  foreach ($q in @($inside | Sort-Object Y | Select-Object -First 8)) { Beat ('    inside: [' + $q.Name + '] at ' + $q.X + ',' + $q.Y + ' ' + $q.W + 'x' + $q.H) }
  Region $x0 100 ($x1 - $x0) 560 $tag
  return $inside.Count
}
function Gaming-Inputs([string]$tag) {
  $els = @(Get-Els)
  $inputs = @($els | Where-Object { $_.Type -match '(?i)edit|spinner|combobox' -and $_.W -gt 20 })
  Beat ('  GAMING [' + $tag + ']: ' + $inputs.Count + ' input control(s) (Edit, Spinner, ComboBox) on the page')
  foreach ($i in @($inputs | Sort-Object Y, X | Select-Object -First 12)) { Beat ('    input: ' + ($i.Type -replace 'ControlType\.', '') + ' [' + $i.Name + '] at ' + $i.X + ',' + $i.Y + ' ' + $i.W + 'x' + $i.H) }
  return $inputs.Count
}
Beat ('L0: this machine, edition ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', CurrentBuild ' + $k.CurrentBuild)
$sb = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Beat ('  screen: ' + $sb.Width + 'x' + $sb.Height)
Beat 'L1: install the edition from the package, with stdout and stderr kept'
$io = Join-Path $OutDir 'cycle-install-out.txt'; $ie = Join-Path $OutDir 'cycle-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))
$sfNow = Join-Path $script:appData ('settings-' + $Edition + '.json')
Beat 'L2: start the app and wait for the app itself to say its window is shown'
Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
$t = 0
while ($t -lt 120 -and -not $script:win) { Start-Sleep -Seconds 4; $t += 4; $script:win = App-Window }
if (-not $script:win) { Beat '  no Ryxo window appeared in 120 s'; Beat 'done'; return }
$tw = 0
while ($tw -lt 120) {
  Start-Sleep -Seconds 2; $tw += 2
  if (Test-Path $script:appLog) {
    if (@(Select-String -Path $script:appLog -Pattern 'window shown|RAILGEOM settled' -ErrorAction SilentlyContinue).Count -ge 2) { break }
  }
}
Start-Sleep -Seconds 6
$script:win = App-Window
if (Test-Path $sfNow) { Copy-Item $sfNow (Join-Path $OutDir 'settings-before.json') -Force; Beat '  the settings file before any change is saved as settings-before.json' }
Settings-Line 'at the start' | Out-Null
Beat 'L3: baseline in English - Assistant and Gaming before any switch'
Open-Page 'AI Assistant' | Out-Null
Read-Page 'assistant-english-baseline' | Out-Null
Shot 'assistant-english-baseline'
Open-Page 'Gaming Center' | Out-Null
Gaming-Inputs 'english-baseline' | Out-Null
$round = 0
foreach ($target in @('Arabic', 'English', 'Arabic', 'English')) {
  $round++
  Beat ('L4.' + $round + ': switch ' + $round + ' of 4 - to ' + $target)
  $ok = Switch-To $target
  Beat ('  the switch reported: ' + $ok)
  $al = 'AI Assistant'; $gl = 'Gaming Center'
  if ($target -eq 'Arabic') { $al = 'المساعد الذكي'; $gl = 'مركز الألعاب' }
  Open-Page $al | Out-Null
  Read-Page ('assistant-' + $target + '-after-switch-' + $round) | Out-Null
  Shot ('assistant-' + $target + '-after-switch-' + $round)
  Open-Page $gl | Out-Null
  Gaming-Inputs ($target + ' after switch ' + $round) | Out-Null
  Shot ('gaming-' + $target + '-after-switch-' + $round)
}
Beat 'L5: the settings file is put back as it was'
$sfBack = Join-Path $OutDir 'settings-before.json'
if (Test-Path $sfBack) {
  Copy-Item $sfBack $sfNow -Force
  Beat '  the settings file was restored from settings-before.json'
  Settings-Line 'after the restore' | Out-Null
} else { Beat '  there was no saved settings file, so nothing was put back' }
Beat 'L6: done; nothing fixed, nothing changed in the package'
Beat 'done'
