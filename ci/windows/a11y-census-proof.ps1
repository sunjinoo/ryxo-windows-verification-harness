<#
Is nineteen interactive controls with no accessible name a Theme Studio quirk or the house style?

The studio panel gave: Button 48/0 unnamed, ComboBox 7/7, Edit 3/3, CheckBox 16/0, Slider 9/9, MenuItem 1/0. This runs
the same census on the Dashboard, the Theme Engine, the Desktop page and the Settings page, printing the same table
by kind for each, so the answer is a shape rather than a single panel.

Nothing here asserts a pass. Each page is opened by its rail button, the tree is read, and the counts are printed. The
rail labels are matched in the language the app came up in, and the label actually used is printed, so a page that
failed to open is visible as a page with the same counts as the one before it.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [switch]$NavProbe,
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-a11y-' + $Edition + '.txt')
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
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(120); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); }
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
  # THE APP, NOT THE DOCK. "RYXO Desktop Dock" is a different window with its own widgets - DATE, CPU, NETWORK and a
  # few glyphs - and it is up before the app is. Accepting it made the census measure a dock and report zero pages on
  # every Windows run. Only a window titled like the app counts here; the dock is a fallback the caller asks for by name.
  $strict = @($cands | Where-Object { $_.Score -ge 2 })
  if ($strict.Count -eq 0) { Beat ('  no window titled like the app yet (' + $cands.Count + ' ryxo window(s) seen, none an edition)'); return $null }
  $best = @($strict | Sort-Object Area -Descending)[0]
  Beat ('  window chosen: [' + $best.Title + '] area ' + $best.Area + ' score ' + $best.Score)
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
function Lang-Now {
  # every read that depends on the interface language says which language it was taken in, at that moment
  $sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
  $l = ''
  if (Test-Path $sf) { try { $l = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { } }
  Beat ('  at this moment the settings file says ui.language = [' + $l + ']')
  return $l
}
function Get-Rail {
  # The rail is read fresh every time it is needed: a snapshot taken before a navigation goes stale, and a stale
  # position clicks whatever now sits there. The version chip at the foot of the rail is not an item.
  $col = @(Get-Els | Where-Object {
    $_.X -lt 260 -and $_.Y -gt 60 -and $_.W -gt 20 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and
    $_.Name -and $_.Name.Trim() -ne '' -and $_.Name.Trim() -notmatch '^v\d' -and $_.Name.Trim() -notmatch '(?i)^main$|^(?i)system$|^(?i)info$'
  } | Sort-Object Y)
  $seen = @{}; $uniq = @()
  foreach ($e in $col) { $k = $e.Name.Trim() + '|' + $e.Y; if (-not $seen.ContainsKey($k)) { $seen[$k] = 1; $uniq += $e } }
  return @($uniq)
}
function Click-Rail-By-Name([string]$label) {
  $rail = @(Get-Rail)
  $hit = @($rail | Where-Object { $_.Name.Trim() -eq $label })
  if ($hit.Count -eq 0) { return '' }
  $e = $hit[0]
  try { [W32]::Click((SafeInt ($e.X + $e.W / 2)), (SafeInt ($e.Y + $e.H / 2))) } catch { }
  Start-Sleep -Seconds 6
  return $e.Name.Trim()
}function Read-Heading {
  # THE PAGE'S OWN HEADING, printed before its counts. Two pages measuring identically is then a visible fact - either
  # the heading says the same thing twice or the same page was measured twice - rather than two identical pairs of
  # numbers a reader has to interpret.
  # THE PAGE'S HEADING IS THE BIGGEST TEXT IN THE CONTENT AREA, not the first text on screen: the title bar carries an
  # OS chip ("Windows Server 2025 24H2 build ...") that sits above everything and is not a heading. Content starts to
  # the right of the rail, below the title bar, and a page heading is drawn larger than body text.
  $els = @(Get-Els)
  $cands = @($els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.X -gt 240 -and $_.Y -gt 80 -and $_.Y -lt 260 -and $_.H -ge 18 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0'
  })
  if ($cands.Count -eq 0) { return '(no heading found)' }
  $big = @($cands | Sort-Object H -Descending)
  return $big[0].Name.Trim()
}
function Census([string]$page) {
  Lang-Now | Out-Null
  Beat ('  HEADING of the page being counted: [' + (Read-Heading) + ']')
  $els = @(Get-Els)
  $kinds = @('Button', 'ComboBox', 'Edit', 'CheckBox', 'RadioButton', 'Slider', 'TabItem', 'ListItem', 'MenuItem', 'Hyperlink', 'Table', 'TreeItem')
  Beat ('  ' + $page + ': interactive controls by kind, total and how many have no accessible name:')
  $tot = 0; $unn = 0
  foreach ($k in $kinds) {
    $all = @($els | Where-Object { $_.Type -match $k })
    if ($all.Count -eq 0) { continue }
    $empty = @($all | Where-Object { -not $_.Name -or $_.Name.Trim() -eq '' })
    $tot += $all.Count; $unn += $empty.Count
    Beat ('    ' + $k + ': ' + $all.Count + ' total, ' + $empty.Count + ' with no name')
    if ($empty.Count -gt 0) {
      # ONE REAL CONTROL, NAMED, so the fix author has something to chase rather than a percentage: its type, its
      # automation id, where it sits, and the nearest text label to its left or above it on the same row.
      $c = $empty[0]
      $label = @($els | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and [math]::Abs($_.Y - $c.Y) -le 14 -and $_.X -lt $c.X } | Sort-Object X -Descending)
      $lab = '(no label found on its row)'
      if ($label.Count -gt 0) { $lab = $label[0].Name.Trim() }
      Beat ('      first unnamed ' + $k + ': automation id [' + $c.AutoId + '] at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H + '; nearest label to its left on that row: [' + $lab + ']')
    }
  }
  Beat ('  ' + $page + ': ' + $tot + ' interactive control(s) in total, ' + $unn + ' of them with no name')
}
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('a11y-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
function Open-Page([string[]]$labels) {
  $els = @(Get-Els)
  foreach ($e in $els) {
    if (-not $e.Name) { continue }
    foreach ($l in $labels) {
      if ($e.Name.Trim() -eq $l -and $e.W -gt 20) {
        Beat ('  opening [' + $l + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H)
        try { [W32]::Click((SafeInt ($e.X + $e.W / 2)), (SafeInt ($e.Y + $e.H / 2))) } catch { }
        Start-Sleep -Seconds 7
        return $l
      }
    }
  }
  Beat ('  none of these rail labels was found: ' + ($labels -join ', '))
  return ''
}

function Open-Page-By-Position([int]$index, [string]$name) {
  # A page is found by WHERE IT SITS, not by what it is called: the rail is a column on the left and its items are in a
  # fixed order, while a label moves with the language. The name actually clicked is printed, so the report still says
  # which item was used - it is reported, not searched for.
  $els = @(Get-Els)
  # THE RAIL IS A COLUMN OF BUTTON-SIZED ITEMS on the left, below the title bar. Without the Y and height limits the
  # filter also catches the window title ("Ryxo - Infinity Edition 2.0.0" at 8,8 1008x23) and the whole tree, which is
  # how a walk clicked a title bar and a menu bar and called them pages.
  # The column also holds the window title and the CURRENT PAGE'S HEADING at the top (both at y=107-108), and a section
  # header (MAIN/SYSTEM) before each group. Counting those as items put every index five too high - which is why a walk
  # labelled Dashboard's counts as "skins". So: nothing above the first section header, and no section header itself.
  $col = @($els | Where-Object {
    $_.X -lt 260 -and $_.Y -gt 60 -and $_.W -gt 20 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and
    $_.Name -and $_.Name.Trim() -ne ''
  } | Sort-Object Y)
  $firstHeader = -1
  for ($i = 0; $i -lt $col.Count; $i++) {
    if ($col[$i].Name.Trim() -match '^(?i)main$|^(?i)system$') { $firstHeader = $col[$i].Y; break }
  }
  if ($firstHeader -lt 0 -and $col.Count -gt 0) { $firstHeader = $col[0].Y }
  $rail = @($col | Where-Object { $_.Y -ge $firstHeader -and $_.Name.Trim() -notmatch '^(?i)main$|^(?i)system$' })
  $seen = @{}
  $uniq = @()
  foreach ($e in $rail) { $k = $e.Name.Trim() + '|' + $e.Y; if (-not $seen.ContainsKey($k)) { $seen[$k] = 1; $uniq += $e } }
  $rail = @($uniq)
  Beat ('  the left rail exposes ' + $rail.Count + ' named item(s)')
  if ($rail.Count -le $index) { Beat ('  position ' + $index + ' does not exist on this rail'); return '' }
  $e = $rail[$index]
  Beat ('  position ' + $index + ' on the rail is [' + $e.Name.Trim() + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + '; clicking it for ' + $name)
  try { [W32]::Click((SafeInt ($e.X + $e.W / 2)), (SafeInt ($e.Y + $e.H / 2))) } catch { }
  Start-Sleep -Seconds 7
  return $e.Name.Trim()
}
function List-Page-Ids {
  # THE BUILD'S OWN LIST, IN NO LANGUAGE AT ALL. It is asked for through the launcher a person runs - Ryxo.cmd
  # --list-pages - because the launcher knows its own classpath and a hand-built java command does not: the jlink
  # runtime carries no JavaFX module, so -cp lib\ryxo.jar cannot initialise the shell. If the launcher path answers
  # nothing, the java command is tried once with lib\* and whatever it says is printed, including the stderr line.
  $ids = @()
  $out = Join-Path $OutDir 'a11y-page-ids.txt'
  $err = Join-Path $OutDir 'a11y-page-ids-err.txt'
  $cmd = Join-Path $script:appDir 'Ryxo.cmd'
  if (Test-Path $cmd) {
    try {
      $p = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c ""' + $cmd + '" --list-pages"') -WorkingDirectory $script:appDir -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -WindowStyle Hidden -Wait
      $ids = @(Get-Content $out -ErrorAction SilentlyContinue | Where-Object { $_ -match '^page\s' } | ForEach-Object { ($_ -replace '^page\s+', '').Trim() } | Where-Object { $_ -ne '' })
      Beat ('  Ryxo.cmd --list-pages exited ' + $p.ExitCode + ' and answered ' + $ids.Count + ' page id(s): ' + ($ids -join ', '))
    } catch { Beat ('  Ryxo.cmd --list-pages threw: ' + $_.Exception.Message) }
  } else { Beat ('  the installed app carries no Ryxo.cmd at ' + $script:appDir) }
  if ($ids.Count -eq 0) {
    $java = Join-Path $script:appDir 'runtime\bin\java.exe'
    $libs = Join-Path $script:appDir 'lib'
    if (Test-Path $java) {
      $out2 = Join-Path $OutDir 'a11y-page-ids-java.txt'
      $err2 = Join-Path $OutDir 'a11y-page-ids-java-err.txt'
      try {
        $q = Start-Process -FilePath $java -ArgumentList ('-cp "' + $libs + '\*" com.dsx.ui.Main --list-pages') -RedirectStandardOutput $out2 -RedirectStandardError $err2 -PassThru -WindowStyle Hidden -Wait
        $ids = @(Get-Content $out2 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^page\s' } | ForEach-Object { ($_ -replace '^page\s+', '').Trim() } | Where-Object { $_ -ne '' })
        Beat ('  java -cp lib\* com.dsx.ui.Main --list-pages exited ' + $q.ExitCode + ' and answered ' + $ids.Count + ' page id(s)')
      } catch { Beat ('  the java fallback threw: ' + $_.Exception.Message) }
      foreach ($l in @(Get-Content $err2 -ErrorAction SilentlyContinue | Select-Object -First 3)) { Beat ('  java fallback err: ' + $l) }
    }
  }
  foreach ($l in @(Get-Content $err -ErrorAction SilentlyContinue | Select-Object -First 3)) { Beat ('  page-list err: ' + $l) }
  return $ids
}
if ($NavProbe) {
  # THE NAVIGATION STOP: does the app stop changing pages once the Automation page is open? Two screenshots, the rail
  # with its enabled state, the top-level windows, and a control on a different page.
  Beat 'NAV: opening Automation by name'
  $c1 = Click-Rail-By-Name 'Automation'
  Beat ('NAV: clicked [' + $c1 + ']; heading now [' + (Read-Heading) + ']')
  Shot 'nav-automation-1'
  $rail = @(Get-Rail)
  Beat ('NAV: the rail exposes ' + $rail.Count + ' item(s) with this page open')
  $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
  $tops = @($rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition))
  Beat ('NAV: top-level windows visible to UIA: ' + $tops.Count)
  foreach ($w in $tops) { $n = ''; try { $n = $w.Current.Name } catch { }; if ($n) { Beat ('  NAV top: [' + $n + ']') } }
  # enabled state straight from UIA, because a rail item that is present but disabled is the interesting case
  $btns = @()
  try { $btns = @($script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)))) } catch { }
  $shown = 0
  foreach ($b in $btns) {
    $n = ''; try { $n = $b.Current.Name } catch { }
    if (-not $n) { continue }
    $en = $true; try { $en = $b.Current.IsEnabled } catch { }
    $r = $null; try { $r = $b.Current.BoundingRectangle } catch { }
    if ($r -and $r.Width -lt 400 -and $r.X -lt 260) { Beat ('  NAV rail button: [' + $n + '] enabled=' + $en + ' at ' + (SafeInt $r.X) + ',' + (SafeInt $r.Y)); $shown++ }
    if ($shown -ge 30) { break }
  }
  $c2 = Click-Rail-By-Name 'Dashboard'
  Beat ('NAV: clicked [' + $c2 + '] from the Automation page; heading now [' + (Read-Heading) + ']')
  Shot 'nav-automation-2'
  Beat 'NAV: control - open Files by name, then Dashboard by name'
  $c3 = Click-Rail-By-Name 'Files'
  Beat ('NAV: clicked [' + $c3 + ']; heading now [' + (Read-Heading) + ']')
  $c4 = Click-Rail-By-Name 'Dashboard'
  Beat ('NAV: from Files, clicked [' + $c4 + ']; heading now [' + (Read-Heading) + ']')
  Shot 'nav-control'
  Beat 'NAV DONE'
  return
}
Beat ('A0: installing ' + $Edition)
$setup = Join-Path $Root 'Setup.cmd'
if (-not (Test-Path $setup)) { Beat '  no Setup.cmd at the package root'; Beat 'DONE'; return }
$io = Join-Path $OutDir 'a11y-install-out.txt'; $ie = Join-Path $OutDir 'a11y-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)

Beat 'A1: start the app'
Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
$t = 0
while ($t -lt 90 -and -not $script:win) {
  Start-Sleep -Seconds 4; $t += 4
  $script:win = App-Window
}
if (-not $script:win) { Beat '  no Ryxo window appeared'; Beat 'DONE'; return }
Start-Sleep -Seconds 10
$lang = ''
$sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
if (Test-Path $sf) { try { $lang = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { } }
Beat ('  the settings file says ui.language = [' + $lang + '], so the rail labels are read in that language')

Census 'the page the app opened on'
Shot 'start'

$pages = @(
  @{ Name = 'Dashboard';    Id = 'dashboard';    Labels = @('Dashboard', 'Übersicht', 'لوحة النظام', 'Panel', 'Tableau de bord', 'Painel', '仪表板'); Position = 0 },
  @{ Name = 'Theme Engine'; Id = 'themes';       Labels = @('Theme Engine', 'Design-Engine', 'محرك الثيمات', 'Motor de temas', 'Moteur de thème', '主题引擎'); Position = 1 },
  @{ Name = 'Desktop';      Id = 'desktop';      Labels = @('Desktop', 'Schreibtisch', 'سطح المكتب', 'Escritorio', 'Bureau', '桌面'); Position = 6 },
  @{ Name = 'Settings';     Id = 'settings';     Labels = @('Settings', 'Einstellungen', 'الإعدادات', 'Configuración', 'Paramètres', '设置'); Position = -1 }
)
$script:pageTotals = @{}
$pageIds = @(List-Page-Ids)
# THE RAIL ITSELF, BEFORE ANY CLICK. If a page cannot be opened, the question is what the left side of the window
# actually exposed - its names, bounds and types - and printing it here answers that in the same run instead of costing
# another one. Every control on the left third of the window, in vertical order.
try {
  $els = @(Get-Els)
  $railish = @($els | Where-Object { $_.X -lt 420 } | Sort-Object Y)
  Beat ('  the left side of the window, before any click: ' + $railish.Count + ' control(s)')
  $n = 0
  foreach ($e in $railish) {
    if ($n -ge 40) { break }
    $n++
    Beat ('    left[' + $n + ']: type ' + $e.Type + ' name [' + $e.Name + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H)
  }
} catch { Beat ('  the left side of the window could not be read: ' + $_.Exception.Message) }
$measured = @()
foreach ($pg in $pages) {
  Beat ('A2: ' + $pg.Name)
  $used = Open-Page $pg.Labels
  $pos = -1
  if ($pageIds.Count -gt 0 -and $pg.Id) { $pos = [array]::IndexOf($pageIds, $pg.Id) }
  if (-not $used -and $pos -ge 0) {
    # the id is the first locator: the build answers its own page ids, in registration order, in no language
    Beat ('  no label matched; [' + $pg.Id + '] is page ' + $pos + ' of ' + $pageIds.Count + ' in the build''s own list')
    $used = Open-Page-By-Position $pos $pg.Name
  }
  if (-not $used -and $pg.Position -ge 0) {
    Beat ('  the id did not reach a rail item either; falling back to position ' + $pg.Position)
    $used = Open-Page-By-Position $pg.Position $pg.Name
  }
  if (-not $used) { Beat ('  ' + $pg.Name + ' was not opened, so it is not measured'); continue }
  $measured += $pg.Id
  $script:pageTotals[$pg.Id] = @(Get-Els | Where-Object { $_.Type -match '(?i)button|combobox|edit|checkbox|slider|menuitem' }).Count
  Census ($pg.Name + ' (opened by [' + $used + '])')
  Shot $pg.Name
}
# SETTINGS BY TWO ROUTES. Clicking the item labelled Settings landed on "Desktop customisation" and the question has
# been open all day: does that rail item really open Desktop's page, or did the label click land somewhere else? Both
# routes are taken and both headings printed, so the answer is a page title rather than an inference from two counts.
Beat 'A2b: Settings by its label, then by its rail position'
$hLabel = ''
$uLabel = Open-Page @('Settings', 'Einstellungen', 'الإعدادات', 'Configuración', 'Paramètres', '设置')
if ($uLabel) { Start-Sleep -Seconds 3; $hLabel = Read-Heading }
$setIdx = -1
if ($pageIds.Count -gt 0) { $setIdx = [array]::IndexOf($pageIds, 'settings') }
$hPos = ''
if ($setIdx -ge 0) {
  $uPos = Open-Page-By-Position $setIdx 'settings'
  if ($uPos) { Start-Sleep -Seconds 3; $hPos = Read-Heading }
}
Beat ('  Settings by its label [' + $uLabel + ']: heading [' + $hLabel + ']')
Beat ('  Settings by rail position ' + $setIdx + ' [' + $uPos + ']: heading [' + $hPos + ']')
if ($hLabel -and $hPos -and $hLabel -eq $hPos) { Beat '  both routes land on the same page, so the duplicate is in the rail rather than in the reader' }
else { Beat '  the two routes land on different pages, so the label click and the position click are not the same item' }

if ($pageIds.Count -gt 0) {
  # WIDEN THE COVERAGE. The four pages above are the ones with translated labels; the rest are reached by their
  # position on the rail, which is the build's own registration order. Each attempt prints the heading it landed on, so
  # a page that did not open says so and a page that opened onto the wrong tree is visible rather than absorbed.
  # THE RAIL'S OWN ORDER, PRINTED WITH INDICES, before any walk. The rail's vertical order is not the registration
  # order the page-list flag returns - section headers and pinned items shift it - so a walk that labels a measurement
  # with the id at the same index labels it wrongly. Printing the rail makes the offset visible, and each walked page
  # is then named by the HEADING it landed on, with the id as a guess beside it.
  $railEls = @(Get-Els | Where-Object { $_.X -lt 260 -and $_.Y -gt 60 -and $_.W -gt 20 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
  Beat ('  the rail in its own order, ' + $railEls.Count + ' item(s):')
  $ri = 0
  foreach ($e in $railEls) { Beat ('    rail[' + $ri + ']: [' + $e.Name.Trim() + '] at y=' + $e.Y); $ri++ }
  # THE RAIL MAP: FOR EVERY ITEM, THE LABEL IT CARRIES AND THE HEADING IT OPENS. One line each, in the rail's own
  # order, and a count of the lines where the two do not correspond. A label that opens a page with a different name is
  # a finding about the app - the Settings item opens a page headed "Desktop customisation" - and this turns one
  # discovery into a property of the whole rail. Items whose label reads like an action are not clicked.
  Beat ('A2c: the rail map - label carried, heading opened, one line per item')
  $mapMismatch = 0
  $mapSkipped = 0
  $mi = 0
  foreach ($e in $railEls) {
    $lab = $e.Name.Trim()
    if ($lab -match '^(?i)main$|^(?i)system$') { continue }
    if ($lab -match '(?i)^ryxo|desktop customisation$') { continue }
    if ($lab -match '(?i)start|launch|apply|install|uninstall|quit|exit|reset|restore|clean|backup|kill|stop') {
      Beat ('  rail[' + $mi + '] label [' + $lab + '] was NOT CLICKED: it reads like an action rather than a page')
      $mapSkipped++
      $mi++
      continue
    }
    $before = Read-Heading
    $clicked = Click-Rail-By-Name $lab
    $after = Read-Heading
    if (-not $clicked) { Beat ('  rail[' + $mi + '] label [' + $lab + ']: no item with that name on the rail'); $mi++; continue }
    if ($after -eq $before) {
      # A CLICK THAT CHANGED NOTHING IS NOT A MISMATCH. It is a click that did not land, and recording it as a finding
      # is how a stale position manufactured sixteen of them. One retry, then it is reported as not measured.
      Beat ('  rail[' + $mi + '] label [' + $lab + ']: the heading did not change after the click [' + $before + ']; retrying once')
      $clicked = Click-Rail-By-Name $lab
      $after = Read-Heading
      if ($after -eq $before) {
        Beat ('  rail[' + $mi + '] label [' + $lab + ']: still [' + $after + '] - NOT MEASURED, the click did not change the page')
        $mi++
        continue
      }
    }
    $match = ($after -eq $lab) -or ($after -match [regex]::Escape($lab)) -or ($lab -match [regex]::Escape($after))
    if (-not $match) { $mapMismatch++ }
    Beat ('  rail[' + $mi + '] label [' + $lab + '] opens heading [' + $after + '] - ' + $(if ($match) { 'corresponds' } else { 'MISMATCH' }))
    $mi++
  }
  Beat ('  the rail map: ' + $mapMismatch + ' line(s) where the label and the heading do not correspond; ' + $mapSkipped + ' item(s) not clicked because they read like actions')

  $prevHeading = ''
  foreach ($id in $rest) {
    $pos = [array]::IndexOf($pageIds, $id)
    Beat ('A3: ' + $id + ' at rail position ' + $pos)
    $before = Read-Heading
    # AN ITEM THAT ACTS RATHER THAN OPENS IS SKIPPED, AND SAID TO BE SKIPPED. A rail entry that starts a scan, applies a
    # setting or writes to disk would make every later count a measurement of a changed app rather than of the page.
    $looksLikeAction = ($id -match '(?i)start|launch|apply|install|uninstall|run|quit|exit|reset|restore|clean|backup|kill|stop')
    if ($looksLikeAction) {
      Beat ('  ' + $id + ' was NOT CLICKED: its id reads like an action rather than a page, and a click that changes state would make every later count unreliable')
      continue
    }
    $clicked = Open-Page-By-Position $pos $id
    $after = Read-Heading
    if (-not $clicked) { Beat ('  ' + $id + ' was not reached: no rail item at position ' + $pos + ' (the rail exposed fewer items than the build registers)'); continue }
    if ($after -eq $before -and $before -ne '(no heading found)') { Beat ('  ' + $id + ' was not reached: clicking [' + $clicked + '] left the heading at [' + $after + '], so this position does not open a page of its own'); continue }
    # named by the heading it landed on, with the id as the guess beside it - a count belongs to the page that was on
    # screen, not to the id whose index happened to match
    $measured += $id
    $script:pageTotals[$id] = @(Get-Els | Where-Object { $_.Type -match '(?i)button|combobox|edit|checkbox|slider|menuitem' }).Count
    Census ('[' + $after + '] (rail position ' + $pos + ', item [' + $clicked + '], id guessed ' + $id + ')')
    Shot $id
    $prevHeading = $after
  }
}
if ($measured.Count -gt 0 -and $pageIds.Count -gt 0) {
  # THE WALK CHECKED ITSELF. The first page is measured again at the end: if its count moved, an earlier click changed
  # the app's state and the whole walk is unreliable rather than coverage.
  $firstId = $measured[0]
  $firstPos = [array]::IndexOf($pageIds, $firstId)
  Beat ('A4: re-measuring ' + $firstId + ' at rail position ' + $firstPos + ' to see whether the walk changed the app')
  $again = Open-Page-By-Position $firstPos $firstId
  if ($again) {
    $els2 = @(Get-Els)
    $tot2 = @($els2 | Where-Object { $_.Type -match '(?i)button|combobox|edit|checkbox|slider|menuitem' }).Count
    $firstTotal = $script:pageTotals[$firstId]
    try {
      Verdict ('the walk did not change the app: ' + $firstId + ' counts the same before and after') ($null -ne $firstTotal -and $tot2 -eq $firstTotal) ('before [' + $firstTotal + '], after [' + $tot2 + '] interactive control(s)')
    } catch { Beat ('  the walk check could not be printed: ' + $_.Exception.Message) }
  } else {
    Unmeasured ('the walk did not change the app: ' + $firstId + ' could not be re-opened') 'the first page could not be opened a second time, so the walk cannot be checked'
  }
}
if ($pageIds.Count -gt 0) {
  $unreached = @($pageIds | Where-Object { $measured -notcontains $_ })
  Beat ('  the build answers ' + $pageIds.Count + ' page(s); this census measured ' + $measured.Count + ' of them: ' + ($measured -join ', '))
  Beat ('  not reached, and therefore NOT MEASURED: ' + $(if ($unreached.Count -gt 0) { $unreached -join ', ' } else { 'none - every page the build answers was measured' }))
} else {
  Beat '  the build did not answer its page list, so what this census measured cannot be compared against it'
}

foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { try { $pp.Kill() } catch { } }
Beat 'DONE'
