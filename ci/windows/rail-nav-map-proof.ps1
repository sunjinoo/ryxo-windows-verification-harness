<#
The rail map, with every item actually reached.

Earlier walks clicked a rail item at its centre and, from the thirteenth item on, nothing happened. The rail scrolls: an
item scrolled out of the rail's viewport still reads perfectly by name while its centre sits over the page content or
outside the window, so the click lands on nothing. So no click here goes down unproven:

  * the item is brought into the rail's viewport with the app's own wheel, with the cursor inside the rail;
  * after every notch the app's RAILGEOM/SCROLL/RAILWHEEL lines are read back out of its log, verbatim, so a rail that
    did not move is visible as a rail that did not move;
  * the item's centre is then checked against the window rectangle, and against the rail column, before the mouse goes
    down;
  * an item that cannot be brought into view is named and NOT clicked.

Per item: the label used, its rectangle at the moment of the click, the heading after the click, the interactive controls
and how many have no accessible name, and a screenshot. Then the coverage line: how many pages the build says it has
against how many were reached. With the Automation page open, the rail's items and their enabled state and every
top-level window are printed, and Dashboard is then clicked from that page, photographed before and after.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [int]$MaxNotches = 14,
  [string]$Lang = '',
  [string]$OnlyPage = '',
  # A COMMA LIST OF PAGES: one run can read a handful of named pages instead of a whole census, which is what a targeted
  # pass on a build that changed one layout needs.
  [string]$Pages = '',
  # HOW MANY LATIN-ONLY STRINGS ARE PRINTED PER PAGE. Four strings on a page with 704 Latin nodes says nothing about the
  # other 700, so a targeted pass raises this and reads a sample wide enough to judge.
  [int]$LatinSample = 8,
  # HOW MANY MIXED ARABIC/LATIN STRINGS ARE PRINTED PER PAGE. Ten hides the sentence a targeted pass is looking for on a
  # page that carries more than ten, so a targeted pass raises this.
  [int]$MixedSample = 10,
  # A PATTERN TO SEARCH THE WHOLE INTERFACE FOR, and to click when exactly one match is on screen. For a page that has an
  # id but no rail item: is it reachable from the interface at all.
  [string]$FindAndOpen = '',
  # EVERY CLICKABLE CONTROL ON THE PAGE, BY NAME. For a page that has an id and no rail item, the question is what
  # navigation the pages in front of it actually offer, so the names are listed rather than guessed at with a pattern.
  [switch]$DumpControls,
  # A TEXT PATTERN TO PRINT, WHATEVER SCRIPT IT IS IN. The latin-only and mixed dumps cannot show a date written in
  # Arabic letters and Arabic-Indic digits, because that string is Arabic-only and never printed - so a date is read by
  # asking for it by pattern instead of hoping it lands in a sample.
  [string]$FindText = '',
  # EVERY NODE IN THE TOP BAR, WITH ITS CLASS, ROLE, NAME, HELP TEXT AND ITS PARENT. A rectangle and a string are not
  # enough to say whether a control speaks English over an Arabic label: the node has to be named, and its parent too,
  # because a container can speak for its child.
  [switch]$DumpTopBar,
  # EVERY NAMED TEXT NODE ON THE PAGE, AS x,y|name, SORTED. Two editions walked with this and diffed give the strings
  # that differ between editions at the same place on the same page in the same language - which no per-edition census
  # can see, because each edition is internally consistent.
  [switch]$DumpText,
  # THE WINDOW SIZE FOR THIS READ: 'WxH' or 'max'. A card that cannot be scrolled to at 1024x720 may be plainly visible at
  # the size the app opens at, and that difference decides whether a finding is a layout limitation or unreachable content.
  [string]$WindowSize = '',
  # ONE INPUT FOR THE READ MODE, because the workflow allows 25 inputs in total and they are all spent: 'text',
  # 'topbar', 'controls', or 'text@1420x900' to also resize the window before reading.
  [string]$Mode = ''
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-railnavmap-' + $Edition + '.txt')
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
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(150); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); }
  public static void MoveTo(int x, int y) { SetCursorPos(x, y); }
  public static void LeftDown(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(150); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(90); }
  public static void LeftUp(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(150); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); }
  public static void Wheel(int x, int y, int notches) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(120);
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
# WHICH SIDE THE RAIL IS ON. In Arabic the interface is right to left and the rail mirrors to the right edge, so a
# reader that only looks left of x=250 finds nothing and reports a walk of zero pages in a language it never read.
$script:railSide = 'left'
function Shot([string]$tag) {
  try {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('navmap-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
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
  # THE APP, NOT THE DOCK: "RYXO Desktop Dock" is a different window with its own widgets and it is up before the app is.
  $strict = @($cands | Where-Object { $_.Score -ge 2 })
  if ($strict.Count -eq 0) { Beat ('  no window titled like the app yet (' + $cands.Count + ' ryxo window(s) seen, none an edition)'); return $null }
  $best = @($strict | Sort-Object Area -Descending)[0]
  Beat ('  window chosen: [' + $best.Title + '] area ' + $best.Area + ' score ' + $best.Score)
  return $best.Win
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
    $nm = ''; $ct = ''; $ai = ''; $off = $false
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    try { $ai = [string]$e.Current.AutomationId } catch { }
    try { $off = [bool]$e.Current.IsOffscreen } catch { }
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    $x = 0; $y = 0; $w = 0; $h = 0
    if ($r) { $x = SafeInt $r.X; $y = SafeInt $r.Y; $w = SafeInt $r.Width; $h = SafeInt $r.Height }
    $out = $out + [pscustomobject]@{ Name = $nm; Type = $ct; AutoId = $ai; X = $x; Y = $y; W = $w; H = $h; Off = $off }
  }
  return $out
}
function Lang-Now {
  $sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
  $l = ''
  if (Test-Path $sf) { try { $l = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { } }
  Beat ('  at this moment the settings file says ui.language = [' + $l + ']')
  return $l
}
function Heading-Candidates {
  # WHAT THE HEADING RULE SAW: the five biggest text nodes in its box, with their heights and rectangles. A page whose
  # title is not the biggest text then reads as exactly that instead of as an unexplained English line.
  $cands = @(Get-Els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.Y -gt 80 -and $_.Y -lt 260 -and $_.H -ge 18 -and $_.W -gt 40 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0'
  } | Sort-Object H -Descending)
  Beat ('  HEADING CANDIDATES: ' + $cands.Count + ' in the box; the five biggest:')
  foreach ($c in @($cands | Select-Object -First 5)) { Beat ('    candidate [' + $c.Name + '] h=' + $c.H + ' at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H) }
}
function Read-Heading {
  # THE PAGE'S TITLE IS ITS OWN NAME. Two bands and a brand filter were tried and both kept grabbing a chip from the top
  # bar ([Ryxo], then [Stealth Black]), because the top bar holds the theme chip, the motion pill and the OS build in the
  # same rows as the title. So the title is looked up by the label that was clicked: a text node whose name is that label,
  # topmost first. When there is none, the older readings are printed as fallbacks and named as fallbacks.
  if ($script:headingLabel -ne '') {
    $lbl = $script:headingLabel.Trim()
    $els0 = @(Get-Els)
    $wrL = WinRect
    # THE RAIL ITEM CARRIES THE SAME LABEL AS THE PAGE: without this the lookup found the clicked rail button at
    # 893,1024 and reported it as the page title. The page title is never inside the rail column.
    $hit = @($els0 | Where-Object {
      $_.Name -and $_.Name.Trim() -eq $lbl -and $_.Type -match '(?i)text' -and
      (-not $wrL -or $_.X -lt ($wrL.R - 300))
    } | Sort-Object Y)
    if ($hit.Count -gt 0) {
      $t = $hit[0]
      Beat ('  HEADING BY LABEL [' + $lbl + ']: a text node named exactly the clicked label at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H + ' - that is the page title')
      return $t.Name.Trim()
    }
    Beat ('  HEADING BY LABEL [' + $lbl + ']: no text node carries the clicked label; falling back, and the fallback is NOT the page title')
  }
  # THE PAGE TITLE, NOT THE BIGGEST STRING IN THE BOX. On 126 the Dashboard's biggest text in the heading box was the
  # health card's value [تحت ضغط] and the reader printed it as the page heading; the page's own title sits in the header
  # band above the cards (y 80..165, seen at 656,108 41 px tall) with the breadcrumb under it. Both readings are printed
  # and the header-band one is the heading, so a page with an empty header shows up as exactly that instead of as a card
  # value being reported as a title.
  $els = @(Get-Els)
  # THE BAND IS 40..175, NOT 80..165: on استوديو الثيمات the page title sits at y=60 in the top bar row, and a band
  # that started at 80 read the brand text [Ryxo] at 965,107 instead and called three pages English. The brand, the
  # edition chip, the copyright and the version chip are excluded by name, because they sit in the same rows.
  $band = @($els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.X -gt 240 -and $_.Y -ge 40 -and $_.Y -le 175 -and $_.H -ge 18 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0' -and
    $_.Name.Trim() -notmatch '^(?i)Ryxo$|EDITION|^©|^v\d'
  } | Sort-Object H -Descending)
  $any = @($els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.X -gt 240 -and $_.Y -gt 80 -and $_.Y -lt 260 -and $_.H -ge 18 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0'
  } | Sort-Object H -Descending)
  if ($band.Count -eq 0) {
    if ($any.Count -eq 0) { return '(no heading found)' }
    Beat ('  HEADING TWO READINGS: the header band holds no text; the biggest in the box is [' + $any[0].Name.Trim() + '] at ' + $any[0].X + ',' + $any[0].Y + ' and is NOT a page title')
    return $any[0].Name.Trim()
  }
  $hdr = $band[0].Name.Trim()
  if ($any.Count -gt 0 -and $any[0].Name.Trim() -ne $hdr) {
    Beat ('  HEADING TWO READINGS: header band [' + $hdr + '] at ' + $band[0].X + ',' + $band[0].Y + '; biggest in the box [' + $any[0].Name.Trim() + '] at ' + $any[0].X + ',' + $any[0].Y + ' - the header band is the page title')
  }
  return $hdr
}
function Probe-Outside-Page([string]$page) {
  # WHAT SITS LEFT OF THE PAGE. On 126 Arabic the Dashboard's health card showed a line clipped at the card's left
  # border and the dump placed that string at x=-350, outside the window. "0 nodes out of a card" was true and the page
  # was still wrong, so this asks the narrower question directly: which text nodes start outside the window, what do
  # they say, what is their parent and is that parent a card.
  $wr = WinRect
  if (-not $wr) { Beat '  OUTSIDE: no window rectangle to compare against'; return }
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { Beat '  OUTSIDE: the element tree could not be read'; return }
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $left = @(); $right = @()
  foreach ($e in $all) {
    $nm = ''; $r = $null
    try { $nm = [string]$e.Current.Name } catch { }
    if (-not $nm -or $nm.Trim() -eq '') { continue }
    try { $r = $e.Current.BoundingRectangle } catch { }
    if (-not $r) { continue }
    $x = SafeInt $r.X; $w = SafeInt $r.Width
    if ($w -le 0) { continue }
    $ct = ''; $ai = ''
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    try { $ai = [string]$e.Current.AutomationId } catch { }
    $row = [pscustomobject]@{ E = $e; Name = $nm; Type = $ct; AutoId = $ai; X = $x; Y = (SafeInt $r.Y); W = $w; H = (SafeInt $r.Height) }
    if ($x -lt ($wr.L - 2)) { $left += $row } elseif (($x + $w) -gt ($wr.R + 2)) { $right += $row }
  }
  Beat ('  OUTSIDE [' + $page + ']: ' + $left.Count + ' named node(s) start left of the window and ' + $right.Count + ' run past its right edge; window ' + $wr.L + ',' + $wr.T + ' ' + ($wr.R - $wr.L) + 'x' + ($wr.B - $wr.T))
  foreach ($n in @($left | Select-Object -First 12)) {
    $pdesc = 'no parent read'
    try {
      $p = $walker.GetParent($n.E)
      if ($p) {
        $pn = ''; $pt = ''; $pr = $null
        try { $pn = [string]$p.Current.Name } catch { }
        try { $pt = [string]$p.Current.ControlType.ProgrammaticName } catch { }
        try { $pr = $p.Current.BoundingRectangle } catch { }
        $px = 0; $py = 0; $pw = 0; $ph = 0
        if ($pr) { $px = SafeInt $pr.X; $py = SafeInt $pr.Y; $pw = SafeInt $pr.Width; $ph = SafeInt $pr.Height }
        $pdesc = $pt + ' [' + $pn + '] at ' + $px + ',' + $py + ' ' + $pw + 'x' + $ph
      }
    } catch { }
    Beat ('    left-of-window: [' + $n.Name + '] ' + $n.Type + ' autoid [' + $n.AutoId + '] at ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H + '; parent: ' + $pdesc)
  }
  foreach ($n in @($right | Select-Object -First 6)) { Beat ('    past-right-edge: [' + $n.Name + '] at ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H) }
}
function Rail-Items {
  # The rail is a column on the left, below the title bar. Section headers (MAIN/SYSTEM/INFO) and the version chip are
  # not items. Read fresh every time: a snapshot taken before a navigation or a notch goes stale.
  $els = @(Get-Els)
  # The rail column, and ONLY the rail column: the app's own logo sits at x=28 with a width of 31 and the current
  # page's heading sits at x=257 - both read as rail items with the earlier filter, and the heading burned fourteen
  # notches trying to scroll itself into view. An item is at least 90 px wide and starts left of x=250.
  # Nothing is bounded above: after the rail scrolls, an item above the viewport must still be found by name so it can
  # be scrolled back into view. The scroll arrows at the foot of the rail are controls, not pages.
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
  # A point is clickable only if it is inside the window rectangle and over the rail column, not over the page content.
  $wr = WinRect
  if (-not $wr) { return $false }
  if ($script:railSide -eq 'right') {
    if ($cx -lt ($wr.R - 300) -or $cx -gt ($wr.R - 5)) { return $false }
  } else {
    if ($cx -lt ($wr.L + 5) -or $cx -gt ($wr.L + 255)) { return $false }
  }
  if ($cy -lt ($wr.T + 60) -or $cy -gt ($wr.B - 15)) { return $false }
  return $true
}
function Log-Delta([int]$prev, [string]$tag) {
  # The bytes the app appended since the last read, verbatim, so a rail that did not move is visible as exactly that.
  if (-not (Test-Path $script:appLog)) { Beat ('  ' + $tag + ': the app log is not there'); return 0 }
  $len = (Get-Item $script:appLog).Length
  if ($len -le $prev) { Beat ('  ' + $tag + ': the app appended nothing (' + $len + ' bytes, unchanged)'); return $len }
  $fs = [System.IO.File]::Open($script:appLog, 'Open', 'Read', 'ReadWrite')
  try {
    $null = $fs.Seek($prev, 'Begin')
    $buf = New-Object byte[] ($len - $prev)
    $null = $fs.Read($buf, 0, $buf.Length)
    $txt = [System.Text.Encoding]::UTF8.GetString($buf)
  } finally { $fs.Dispose() }
  $lines = @($txt -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
  Beat ('  ' + $tag + ': the app appended ' + $lines.Count + ' line(s):')
  foreach ($l in $lines) { Beat ('    app: ' + $l.Trim()) }
  return $len
}
function Find-Text([string]$page, [string]$pattern) {
  $els = @(Get-Els)
  $hits = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Name -match $pattern })
  Beat ('  FIND-TEXT [' + $pattern + '] on [' + $page + ']: ' + $hits.Count + ' text node(s) match')
  foreach ($h in @($hits | Select-Object -First 20)) {
    Beat ('    found: [' + $h.Name + '] ' + $h.Type + ' at ' + $h.X + ',' + $h.Y + ' ' + $h.W + 'x' + $h.H)
  }
  # A STRING BELOW THE WINDOW IS NOT VISIBLE UNTIL SOMETHING SCROLLS IT THERE. The page is wheeled with the app's own
  # scroll until the first match sits inside the window, then the capture is taken, so visible-versus-offscreen is
  # decided by a picture of the string and not by its coordinate.
  $wr = WinRect
  if ($hits.Count -gt 0 -and $wr) {
    $h = $hits[0]
    if ($h.Y -gt ($wr.B - 20) -or $h.Y -lt ($wr.T + 40)) {
      $cx = SafeInt (($wr.L + $wr.R) / 2); $cy = SafeInt (($wr.T + $wr.B) / 2)
      $notch = 0
      for ($i = 1; $i -le 14; $i++) {
        $dir = -1
        if ($h.Y -lt ($wr.T + 40)) { $dir = 1 }
        [W32]::Wheel($cx, $cy, $dir)
        Start-Sleep -Milliseconds 700
        $notch = $i
        $again = @(Get-Els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Name -match $pattern })
        if ($again.Count -gt 0) { $h = $again[0] }
        if ($h.Y -ge ($wr.T + 40) -and $h.Y -le ($wr.B - 20)) { break }
      }
      Beat ('    SCROLLED [' + $h.Name + ']: now at ' + $h.X + ',' + $h.Y + ' after ' + $notch + ' notch(es) at the window centre; window bottom ' + $wr.B)
      # IF THE CENTRE WHEEL DOES NOT MOVE IT, DO IT THE WAY A PERSON WOULD: wheel over the card itself, then drag the
      # page's own scrollbar to the bottom. A card nobody can bring into view is a finding; a card the harness aimed
      # away from is not.
      if ($h.Y -gt ($wr.B - 20)) {
        $cxCard = SafeInt ([Math]::Max($wr.L + 40, [Math]::Min($h.X + 40, $wr.R - 320)))
        for ($i = 1; $i -le 10; $i++) {
          [W32]::Wheel($cxCard, ($wr.B - 80), -1)
          Start-Sleep -Milliseconds 600
          $again = @(Get-Els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Name -match $pattern })
          if ($again.Count -gt 0) { $h = $again[0] }
          if ($h.Y -ge ($wr.T + 40) -and $h.Y -le ($wr.B - 20)) { break }
        }
        Beat ('    WHEEL OVER THE CARD: [' + $h.Name + '] now at ' + $h.X + ',' + $h.Y)
      }
      if ($h.Y -gt ($wr.B - 20)) {
        # THE SCROLLBAR ITSELF, THROUGH ITS OWN RANGE VALUE: a mouse drag grabbed something that was not the scrollbar
        # and moved nothing. The page's ScrollBar elements are asked for their maximum and set to it.
        try {
          $sbCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ScrollBar)
          $bars = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $sbCond)
          Beat ('    SCROLLBARS: ' + @($bars).Count + ' found')
          foreach ($b in $bars) {
            $pat = $null
            if ($b.TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern, [ref]$pat)) {
              $rv = [System.Windows.Automation.RangeValuePattern]$pat
              Beat ('    SCROLLBAR: value ' + $rv.Current.Value + ' of max ' + $rv.Current.Maximum + ', setting it to the maximum')
              $rv.SetValue($rv.Current.Maximum)
            } else { Beat '    SCROLLBAR: no range value pattern on this one' }
          }
        } catch { Beat ('    SCROLLBAR: could not read the scrollbars: ' + $_.Exception.Message) }
        Start-Sleep -Milliseconds 800
        $again = @(Get-Els | Where-Object { $_.Name -and $_.Name -match $pattern })
        if ($again.Count -gt 0) { $h = $again[0] }
        Beat ('  SCROLL-TO: after setting the scrollbar to its maximum it sits at ' + $h.X + ',' + $h.Y)
      }
      if ($h.Y -gt ($wr.B - 20)) {
        $sx = $wr.R - 10
        [W32]::MoveTo($sx, ($wr.T + 120))
        [W32]::LeftDown($sx, ($wr.T + 120))
        Start-Sleep -Milliseconds 200
        [W32]::MoveTo($sx, ($wr.B - 40))
        [W32]::LeftUp($sx, ($wr.B - 40))
        Start-Sleep -Milliseconds 800
        $again = @(Get-Els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Name -match $pattern })
        if ($again.Count -gt 0) { $h = $again[0] }
        Beat ('    SCROLLBAR DRAGGED TO THE BOTTOM: [' + $h.Name + '] now at ' + $h.X + ',' + $h.Y)
      }
      if ($h.Y -ge ($wr.T + 40) -and $h.Y -le ($wr.B - 20)) { Beat ('    REACHED: the string can be brought on screen') } else { Beat ('    STILL OFFSCREEN AFTER CARD WHEEL AND SCROLLBAR DRAG: not reachable by either route from here') }
      Shot ('find-' + $page)
    } else {
      Beat ('    IN THE WINDOW AT CAPTURE: [' + $h.Name + '] at ' + $h.X + ',' + $h.Y + ' is inside the window already')
    }
  }
}
function Set-WindowSize([string]$spec) {
  if ($spec -eq '' -or -not $script:win) { return }
  $h = [IntPtr]$script:win.Current.NativeWindowHandle
  if ($spec -eq 'max') {
    [W32]::ShowWindow($h, 3) | Out-Null
    Start-Sleep -Seconds 2
    $r = WinRect
    Beat ('  WINDOW: maximized to ' + ($r.R - $r.L) + 'x' + ($r.B - $r.T) + ' at ' + $r.L + ',' + $r.T)
    return
  }
  $parts = $spec -split 'x'
  if ($parts.Count -ne 2) { Beat ('  WINDOW: could not read a size from [' + $spec + ']'); return }
  $w = [int]$parts[0]; $hh = [int]$parts[1]
  # SWP_NOMOVE is not used: the window is put at 0,0 so its rectangle and the screen coordinates agree.
  [W32]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, $w, $hh, 0x0040) | Out-Null
  Start-Sleep -Seconds 2
  $r = WinRect
  Beat ('  WINDOW: asked for ' + $w + 'x' + $hh + ', the window rectangle now reads ' + ($r.R - $r.L) + 'x' + ($r.B - $r.T) + ' at ' + $r.L + ',' + $r.T)
}
function Early-Read([string]$page, [string]$pattern) {
  # FIRST PAINT: what the page holds the moment it opens, then again ten seconds later. A card that is unreachable before
  # the content arrives and reachable after is a first-paint fault; a card that is unreachable both times is not.
  foreach ($when in @('immediately after opening', 'ten seconds later')) {
    $els = @(Get-Els)
    $txt = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.W -gt 0 -and $_.H -gt 0 })
    $bottom = 0
    foreach ($t in $txt) { $b = $t.Y + $t.H; if ($b -gt $bottom) { $bottom = $b } }
    $wr = WinRect
    Beat ('  EARLY [' + $page + '] ' + $when + ': ' + $els.Count + ' element(s), ' + $txt.Count + ' named text node(s), the lowest content edge is y=' + $bottom + ', window bottom ' + $wr.B)
    if ($pattern -ne '') {
      $hits = @($txt | Where-Object { $_.Name -match $pattern })
      foreach ($h in @($hits | Select-Object -First 4)) { Beat ('    early hit: [' + $h.Name + '] at ' + $h.X + ',' + $h.Y) }
      if ($hits.Count -eq 0) { Beat ('    early hit: nothing matching [' + $pattern + '] yet') }
    }
    if ($when -eq 'immediately after opening') { Start-Sleep -Seconds 10 }
  }
  # REACHABLE AT THE END OF THE SCROLL: after the page has filled, try to bring the target on screen the way a person
  # would and say where it ends up. This is the read that failed on 130 and that the fix has to make pass.
  if ($pattern -ne '') {
    $wr = WinRect
    $hits = @(Get-Els | Where-Object { $_.Name -and $_.Name -match $pattern })
    if ($hits.Count -gt 0) {
      $h = $hits[0]
      Beat ('  SCROLL-TO [' + $h.Name + ']: starts at ' + $h.X + ',' + $h.Y + ', window bottom ' + $wr.B)
      # STOP WHEN IT STOPS MOVING: each notch costs a tree read, and a page that has reached its end will not move
      # again. Three notches with no movement ends the loop, so the read does not spend the job's whole timeout.
      $stall = 0; $lastY = -99999
      for ($i = 1; $i -le 40; $i++) {
        [W32]::Wheel((SafeInt (($wr.L + $wr.R) / 2)), ($wr.B - 80), -3)
        Start-Sleep -Milliseconds 400
        $again = @(Get-Els | Where-Object { $_.Name -and $_.Name -match $pattern })
        if ($again.Count -gt 0) { $h = $again[0] }
        if ($h.Y -le ($wr.B - 20)) { break }
        if ($h.Y -eq $lastY) { $stall++ } else { $stall = 0 }
        $lastY = $h.Y
        if ($stall -ge 3) { Beat ('    the page stopped moving at y=' + $h.Y + ' after ' + $i + ' notch(es)'); break }
      }
      Beat ('  SCROLL-TO: after ' + $i + ' notch(es) at the content centre it sits at ' + $h.X + ',' + $h.Y)
      if ($h.Y -gt ($wr.B - 20)) {
        $sx = $wr.R - 10
        [W32]::MoveTo($sx, ($wr.T + 120)); [W32]::LeftDown($sx, ($wr.T + 120))
        Start-Sleep -Milliseconds 200
        [W32]::MoveTo($sx, ($wr.B - 40)); [W32]::LeftUp($sx, ($wr.B - 40))
        Start-Sleep -Milliseconds 800
        $again = @(Get-Els | Where-Object { $_.Name -and $_.Name -match $pattern })
        if ($again.Count -gt 0) { $h = $again[0] }
        Beat ('  SCROLL-TO: after dragging the scrollbar to the end it sits at ' + $h.X + ',' + $h.Y)
      }
      if ($h.Y -le ($wr.B - 20)) { Beat '  SCROLL-TO: REACHED - the string comes on screen' } else { Beat '  SCROLL-TO: NOT REACHED - the string stays below the window' }
      Shot ('early-' + $page)
    }
  }
}
function Dump-Text([string]$page) {
  $els = @(Get-Els)
  $txt = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.W -gt 0 -and $_.H -gt 0 } | Sort-Object Y, X)
  Beat ('  TEXTSET [' + $page + ']: ' + $txt.Count + ' named node(s), as x,y|name')
  foreach ($t in $txt) {
    $nm = $t.Name.Trim() -replace "[`r`n]+", ' '
    Beat ('    tx: ' + $t.X + ',' + $t.Y + '|' + $nm)
  }
}
function Dump-TopBar([string]$page) {
  # THE TOP BAR IS POPULATED A MOMENT AFTER THE PAGE OPENS: a dump taken immediately found the title bar and nothing
  # else. Three seconds, then the tree again, and the count of everything read is printed so an empty bar is visible.
  Start-Sleep -Seconds 3
  try { $all = $script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) } catch { Beat '  TOPBAR: the tree could not be read'; return }
  Beat ('  TOPBAR [' + $page + ']: the tree holds ' + @($all).Count + ' element(s) in total')
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  Beat ('  TOPBAR [' + $page + ']: every element whose top is above y=90, with class, role, name, help text and parent')
  foreach ($e in $all) {
    $r = $null; try { $r = $e.Current.BoundingRectangle } catch { }
    if (-not $r) { continue }
    $y = SafeInt $r.Y
    if ($y -lt 0 -or $y -gt 90) { continue }
    $nm=''; $ct=''; $cl=''; $ai=''; $hp=''; $off=$false
    try { $nm = [string]$e.Current.Name } catch { }
    try { $ct = [string]$e.Current.ControlType.ProgrammaticName } catch { }
    try { $cl = [string]$e.Current.ClassName } catch { }
    try { $ai = [string]$e.Current.AutomationId } catch { }
    try { $hp = [string]$e.Current.HelpText } catch { }
    try { $off = [bool]$e.Current.IsOffscreen } catch { }
    $pd = 'no parent'
    try {
      $p = $walker.GetParent($e)
      if ($p) {
        $pn=''; $pt=''; $pc=''
        try { $pn = [string]$p.Current.Name } catch { }
        try { $pt = [string]$p.Current.ControlType.ProgrammaticName } catch { }
        try { $pc = [string]$p.Current.ClassName } catch { }
        $pd = $pt + ' class [' + $pc + '] name [' + $pn + ']'
      }
    } catch { }
    Beat ('    top: name [' + $nm + '] role ' + $ct + ' class [' + $cl + '] autoid [' + $ai + '] help [' + $hp + '] at ' + (SafeInt $r.X) + ',' + $y + ' ' + (SafeInt $r.Width) + 'x' + (SafeInt $r.Height) + ' offscreen ' + $off)
    Beat ('         parent: ' + $pd)
  }
}
function Dump-Controls([string]$page) {
  $els = @(Get-Els)
  $ctl = @($els | Where-Object { $_.Type -match '(?i)^ControlType\.(Button|Hyperlink|MenuItem|ListItem|TabItem|RadioButton|CheckBox)$' -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
  Beat ('  CONTROLS [' + $page + ']: ' + $ctl.Count + ' named clickable control(s), in screen order:')
  foreach ($c in $ctl) { Beat ('    control: [' + $c.Name + '] ' + $c.Type + ' at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H) }
}
function Find-Open([string]$where, [string]$pattern, [bool]$mayClick) {
  # IS THERE A WAY IN? A page can carry an id in --list-pages and no rail item at all. That is either a page reached from
  # somewhere else on purpose, or a page nobody can open. This prints every named element that matches the pattern on the
  # page in front of it, and clicks the first one that is clickable and fully inside the window, then reads the heading it
  # landed on. It never clicks a match that is offscreen or half outside the window.
  Lang-Now | Out-Null
  $els = @(Get-Els)
  $hits = @($els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and $_.Name -match $pattern })
  Beat ('  SEARCH [' + $pattern + '] on [' + $where + ']: ' + $hits.Count + ' named element(s) match')
  foreach ($h in @($hits | Select-Object -First 15)) {
    Beat ('    match: [' + $h.Name + '] ' + $h.Type + ' at ' + $h.X + ',' + $h.Y + ' ' + $h.W + 'x' + $h.H + ' offscreen flag ' + $h.Off)
  }
  $wr = WinRect
  $ok = @($hits | Where-Object {
    $_.Type -match '(?i)^ControlType\.(Button|Hyperlink|MenuItem|ListItem|TabItem)$' -and $wr -and -not $_.Off -and
    $_.X -ge $wr.L -and ($_.X + $_.W) -le $wr.R -and $_.Y -ge $wr.T -and ($_.Y + $_.H) -le $wr.B
  })
  Beat ('  SEARCH [' + $pattern + '] on [' + $where + ']: ' + $ok.Count + ' of them are clickable and fully inside the window')
  if (-not $mayClick -or $ok.Count -eq 0) { return $false }
  $c = $ok[0]
  $cx = SafeInt ($c.X + $c.W / 2); $cy = SafeInt ($c.Y + $c.H / 2)
  Beat ('  SEARCH: clicking [' + $c.Name + '] at ' + $cx + ',' + $cy + ' from [' + $where + ']')
  [W32]::Click($cx, $cy)
  Start-Sleep -Seconds 7
  Lang-Now | Out-Null
  $h2 = Read-Heading
  Beat ('  SEARCH: after that click the heading reads [' + $h2 + ']')
  Shot 'findandopen'
  return $true
}
function Rail-Reveal([string]$label) {
  # Bring the item into the rail's viewport with the app's own wheel, proving each notch with the log, and return the
  # element read fresh at the moment it is clickable - or $null, with the reason printed, if it never becomes so.
  $wr = WinRect
  if (-not $wr) { Beat ('  REVEAL [' + $label + ']: there is no window rectangle to check a point against'); return $null }
  $cxRail = $wr.L + 120
  if ($script:railSide -eq 'right') { $cxRail = $wr.R - 120 }
  $prev = 0
  if (Test-Path $script:appLog) { $prev = (Get-Item $script:appLog).Length }
  for ($i = 0; $i -le $MaxNotches; $i++) {
    $items = @(Rail-Items)
    $hit = @($items | Where-Object { $_.Name.Trim() -eq $label })
    if ($hit.Count -eq 0) { Beat ('  REVEAL [' + $label + ']: not in the rail at all (' + $items.Count + ' item(s) read)'); return $null }
    $e = $hit[0]
    $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
    if (In-View $cx $cy) {
      Beat ('  REVEAL [' + $label + ']: in view after ' + $i + ' notch(es); rect ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + ', click point ' + $cx + ',' + $cy + ', window ' + $wr.L + ',' + $wr.T + ' ' + ($wr.R - $wr.L) + 'x' + ($wr.B - $wr.T) + ', offscreen flag ' + $e.Off)
      return $e
    }
    $dir = -1
    if ($cy -lt ($wr.T + 60)) { $dir = 1 }
    $cyRail = SafeInt (($wr.T + $wr.B) / 2)
    Beat ('  REVEAL [' + $label + ']: centre ' + $cx + ',' + $cy + ' is outside the rail viewport; notch ' + ($i + 1) + ' of at most ' + $MaxNotches + ' at ' + $cxRail + ',' + $cyRail + ' (delta ' + ($dir * 120) + ')')
    [W32]::Wheel($cxRail, $cyRail, $dir)
    Start-Sleep -Seconds 2
    $prev = Log-Delta $prev ('after notch ' + ($i + 1) + ' for [' + $label + ']')
    Start-Sleep -Seconds 1
  }
  Beat ('  REVEAL [' + $label + ']: COULD NOT BE BROUGHT INTO VIEW in ' + $MaxNotches + ' notches; not clicked')
  return $null
}
function Census-Page([string]$page) {
  Lang-Now | Out-Null
  $h = Read-Heading
  Beat ('  HEADING after opening [' + $page + ']: [' + $h + ']')
  $els = @(Get-Els)
  $kinds = @('Button', 'ComboBox', 'Edit', 'CheckBox', 'RadioButton', 'Slider', 'TabItem', 'ListItem', 'MenuItem', 'Hyperlink', 'Table', 'TreeItem')
  $tot = 0; $unn = 0
  foreach ($k in $kinds) {
    $all = @($els | Where-Object { $_.Type -match $k })
    if ($all.Count -eq 0) { continue }
    $empty = @($all | Where-Object { -not $_.Name -or $_.Name.Trim() -eq '' })
    $tot += $all.Count; $unn += $empty.Count
    Beat ('    ' + $k + ': ' + $all.Count + ' total, ' + $empty.Count + ' with no name')
    if ($empty.Count -gt 0) {
      # ONE REAL CONTROL, NAMED, so a fix author has something to chase rather than a percentage: its type, its
      # automation id, where it sits, and the nearest text label to its left on the same row.
      $c = $empty[0]
      $label = @($els | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and [math]::Abs($_.Y - $c.Y) -le 14 -and $_.X -lt $c.X } | Sort-Object X -Descending)
      $lab = '(no label found on its row)'
      if ($label.Count -gt 0) { $lab = $label[0].Name.Trim() }
      Beat ('      first unnamed ' + $k + ': automation id [' + $c.AutoId + '] at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H + '; nearest label to its left on that row: [' + $lab + ']')
    }
  }
  Beat ('  ' + $page + ': ' + $tot + ' interactive control(s) in total, ' + $unn + ' of them with no name')
  if ($unn -gt 0) {
    $allEmpty = @($els | Where-Object { $_.Type -match '(?i)button|combobox|edit|checkbox|radiobutton|slider|tabitem|listitem|menuitem|hyperlink|table|treeitem' -and (-not $_.Name -or $_.Name.Trim() -eq '') })
    Beat ('  ' + $page + ': all ' + $allEmpty.Count + ' unnamed control(s), one per line')
    foreach ($c in $allEmpty) { Beat ('    unnamed: ' + $c.Type + ' automation id [' + $c.AutoId + '] at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H + ' offscreen ' + $c.Off) }
  }
  return $h
}

function Arabic-Chars([string]$t) {
  if (-not $t) { return 0 }
  $m = [regex]::Matches($t, '[\u0600-\u06FF]')
  return $m.Count
}
function Latin-Chars([string]$t) {
  if (-not $t) { return 0 }
  $m = [regex]::Matches($t, '[A-Za-z]')
  return $m.Count
}
function Settings-Line([string]$why) {
  $sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $sf)) { Beat ('  ' + $why + ': no settings file at ' + $sf); return '' }
  $raw = ''
  try { $raw = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { }
  Beat ('  ' + $why + ': the settings file says ui.language = [' + $raw + ']')
  return $raw
}
function Switch-Language([string]$want) {
  # The language is changed the way a person changes it: Settings by name, then the language dropdown. The Settings page
  # is opened by its English label before the switch, so the walk afterwards is the only thing in Arabic.
  Beat ('  LANGUAGE: opening Settings by name, then picking [' + $want + '] from the dropdown')
  # THE RAIL MAY NOT BE POPULATED YET when the switch runs a few seconds after the window appears: on 126 the first
  # attempt read an empty rail and reported "Settings could not be brought into view", which then walked every page in
  # English while the job was asked for Arabic. Three tries, three seconds apart, and the count is printed each time.
  $e = $null
  for ($try = 1; $try -le 3; $try++) {
    $e = Rail-Reveal 'Settings'
    if ($e) { break }
    Beat ('  LANGUAGE: attempt ' + $try + ' did not reach Settings; the rail reads ' + (@(Rail-Items).Count) + ' item(s); waiting 3 s')
    Start-Sleep -Seconds 3
  }
  if (-not $e) { Beat '  LANGUAGE: Settings could not be brought into view in three attempts; the language was not changed'; return $false }
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  if (-not (In-View $cx $cy)) { Beat '  LANGUAGE: the Settings point is not in the rail viewport; nothing clicked'; return $false }
  [W32]::Click($cx, $cy)
  Start-Sleep -Seconds 7
  Beat ('  LANGUAGE: Settings heading now [' + (Read-Heading) + ']')
  $els = @(Get-Els)
  $box = @($els | Where-Object { $_.Type -match '(?i)combobox' -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
  if ($box.Count -eq 0) { Beat '  LANGUAGE: no dropdown with a name is on the Settings page; the language was not changed'; return $false }
  $b = $box[0]
  Beat ('  LANGUAGE: the dropdown shows [' + $b.Name + '] at ' + $b.X + ',' + $b.Y + ' ' + $b.W + 'x' + $b.H)
  $before = @(Get-Els | ForEach-Object { $_.Name })
  [W32]::Click((SafeInt ($b.X + $b.W / 2)), (SafeInt ($b.Y + $b.H / 2)))
  Start-Sleep -Seconds 2
  $after = @(Get-Els)
  $new = @($after | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and ($before -notcontains $_.Name) } | Sort-Object Y)
  Beat ('  LANGUAGE: entries the open dropdown exposes: ' + $new.Count)
  foreach ($n in $new) { Beat ('    entry [' + $n.Name + '] at ' + $n.X + ',' + $n.Y + ' ' + $n.W + 'x' + $n.H) }
  # THE ENTRIES ARE NAMED IN THEIR OWN LANGUAGE: العربية, Español, Français, Deutsch, Português (Brasil), 简体中文.
  # Matching the English word "Arabic" found nothing on 122 and the keyboard fallback then picked Spanish, so a run that
  # was meant to measure Arabic measured Spanish and said so only in its settings line. The Arabic entry is found by its
  # own script now, and the wide row is clicked rather than the label inside it.
  $hit = @($new | Where-Object { $_.Name.Trim() -eq $want })
  if ($hit.Count -eq 0) { $hit = @($new | Where-Object { (Arabic-Chars $_.Name) -gt 0 -and $_.W -gt 100 } | Sort-Object Y) }
  if ($hit.Count -eq 0) { $hit = @($new | Where-Object { (Arabic-Chars $_.Name) -gt 0 } | Sort-Object W -Descending) }
  if ($hit.Count -gt 0) {
    $h = $hit[0]
    Beat ('  LANGUAGE: clicking the entry [' + $h.Name + ']')
    [W32]::Click((SafeInt ($h.X + $h.W / 2)), (SafeInt ($h.Y + $h.H / 2)))
    Start-Sleep -Seconds 4
  } else {
    Beat '  LANGUAGE: no entry carries that word; the keyboard is used - one DOWN from English and Enter'
    [System.Windows.Forms.SendKeys]::SendWait('{DOWN}')
    Start-Sleep -Milliseconds 400
    [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    Start-Sleep -Seconds 4
  }
  $v = Settings-Line 'after the pick'
  $ar = @(Get-Els | Where-Object { $_.Name -and (Arabic-Chars $_.Name) -gt 0 })
  if ($ar.Count -eq 0) {
    # ONE MORE TRY, BY THE SAME ROUTE: the first pick may have landed on the wrong row. Reopen the dropdown, find the row
    # that is written in Arabic, and click it; if the interface is still not Arabic, the walk stops here rather than
    # measuring a language nobody asked for.
    Beat '  LANGUAGE: the interface did not turn Arabic on that pick; opening the dropdown again and clicking the row written in Arabic'
    $box2 = @(Get-Els | Where-Object { $_.Type -match '(?i)combobox' -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
    if ($box2.Count -gt 0) {
      $b2 = $box2[0]
      $b4 = @(Get-Els | ForEach-Object { $_.Name })
      [W32]::Click((SafeInt ($b2.X + $b2.W / 2)), (SafeInt ($b2.Y + $b2.H / 2)))
      Start-Sleep -Seconds 2
      $af2 = @(Get-Els)
      $rows = @($af2 | Where-Object { $_.Name -and ($b4 -notcontains $_.Name) -and (Arabic-Chars $_.Name) -gt 0 -and $_.W -gt 100 } | Sort-Object Y)
      Beat ('  LANGUAGE: rows written in Arabic in the open dropdown: ' + $rows.Count)
      foreach ($r in $rows) { Beat ('    arabic row: [' + $r.Name + '] at ' + $r.X + ',' + $r.Y + ' ' + $r.W + 'x' + $r.H) }
      if ($rows.Count -gt 0) {
        [W32]::Click((SafeInt ($rows[0].X + $rows[0].W / 2)), (SafeInt ($rows[0].Y + $rows[0].H / 2)))
        Start-Sleep -Seconds 4
        $v = Settings-Line 'after the second pick'
        $ar = @(Get-Els | Where-Object { $_.Name -and (Arabic-Chars $_.Name) -gt 0 })
      }
    }
  }
  Beat ('  LANGUAGE: elements whose name now carries Arabic letters: ' + $ar.Count)
  foreach ($a in @($ar | Select-Object -First 12)) { Beat ('    arabic name: [' + $a.Name + '] ' + $a.Type + ' at ' + $a.X + ',' + $a.Y) }
  return ($ar.Count -gt 0)
}
function Geometry-Check([string]$page) {
  # IS EVERY TEXT NODE INSIDE THE BOX IT BELONGS TO? The walk goes parent by parent through the raw tree, compares each
  # named child's rectangle with its parent's, and reports the ones that stick out. A small parent is a card and a child
  # that sticks out of a card is the skins and gaming fault; a large parent is a page or a scrolled pane, where a child
  # outside the rectangle is the ordinary off-viewport case and is reported separately, not as a fault.
  $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
  $stack = New-Object System.Collections.Stack
  $stack.Push($script:win)
  $card = @(); $pageBig = @(); $seen = 0
  while ($stack.Count -gt 0 -and $seen -lt 6000) {
    $par = $stack.Pop()
    $pr = $null; try { $pr = $par.Current.BoundingRectangle } catch { }
    $pt = ''; try { $pt = [string]$par.Current.ControlType.ProgrammaticName } catch { }
    $pn = ''; try { $pn = [string]$par.Current.Name } catch { }
    $ch = $null
    try { $ch = $walker.GetFirstChild($par) } catch { $ch = $null }
    while ($ch -ne $null) {
      $seen++
      $stack.Push($ch)
      $cr = $null; try { $cr = $ch.Current.BoundingRectangle } catch { }
      $cn = ''; try { $cn = [string]$ch.Current.Name } catch { }
      $ct = ''; try { $ct = [string]$ch.Current.ControlType.ProgrammaticName } catch { }
      if ($cr -and $pr -and $cn -and $cn.Trim() -ne '' -and $cr.Width -gt 0 -and $cr.Height -gt 0 -and $pr.Width -gt 0 -and $pr.Height -gt 0) {
        $over = [math]::Max([math]::Max(($pr.X - $cr.X), ($pr.Y - $cr.Y)), [math]::Max((($cr.X + $cr.Width) - ($pr.X + $pr.Width)), (($cr.Y + $cr.Height) - ($pr.Y + $pr.Height))))
        if ($over -gt 2) {
          $row = 'page [' + $page + '] [' + $cn + '] ' + ($ct -replace 'ControlType\.', '') + ' rect ' + (SafeInt $cr.X) + ',' + (SafeInt $cr.Y) + ' ' + (SafeInt $cr.Width) + 'x' + (SafeInt $cr.Height) + ' exceeds its parent [' + $pn + '] ' + ($pt -replace 'ControlType\.', '') + ' rect ' + (SafeInt $pr.X) + ',' + (SafeInt $pr.Y) + ' ' + (SafeInt $pr.Width) + 'x' + (SafeInt $pr.Height) + ' by ' + [math]::Round($over, 1) + ' px'
          if ($pr.Height -lt 220 -and $pr.Width -lt 900) { $card += $row } else { $pageBig += $row }
        }
      }
      try { $ch = $walker.GetNextSibling($ch) } catch { $ch = $null }
    }
  }
  Beat ('  GEOMETRY [' + $page + ']: ' + $seen + ' node(s) walked; ' + $card.Count + ' stick out of a card-sized parent; ' + $pageBig.Count + ' stick out of a page-sized parent (the ordinary off-viewport case)')
  Probe-Outside-Page $page
  foreach ($r in @($card | Select-Object -First 10)) { Beat ('    OUT OF ITS CARD: ' + $r) }
  return $card.Count
}
function Script-Check([string]$page) {
  # LATIN WHERE THE NEIGHBOURS ARE ARABIC: a string with two or more Latin letters and no Arabic letters, on a page whose
  # interface is Arabic. Brand names and version numbers live there legitimately, so the count is reported and the samples
  # printed, never judged.
  $els = @(Get-Els)
  $texts = @($els | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' })
  $latin = @($texts | Where-Object { (Latin-Chars $_.Name) -ge 2 -and (Arabic-Chars $_.Name) -eq 0 })
  $mixed = @($texts | Where-Object { (Latin-Chars $_.Name) -ge 1 -and (Arabic-Chars $_.Name) -ge 1 })
  $arabic = @($texts | Where-Object { (Arabic-Chars $_.Name) -ge 1 })
  Beat ('  SCRIPT [' + $page + ']: ' + $texts.Count + ' text node(s); ' + $arabic.Count + ' carry Arabic; ' + $latin.Count + ' are Latin-only with two or more letters; ' + $mixed.Count + ' mix the two')
  $seenL = @{}
  $uniqL = @()
  foreach ($t in $latin) { $k = $t.Name.Trim(); if (-not $seenL.ContainsKey($k)) { $seenL[$k] = 1; $uniqL += $t } }
  Beat ('    latin-only strings, ' + $uniqL.Count + ' distinct, printing ' + [Math]::Min($uniqL.Count, $script:latinSample) + ':')
  foreach ($t in @($uniqL | Select-Object -First $script:latinSample)) { Beat ('    latin-only: [' + $t.Name + '] at ' + $t.X + ',' + $t.Y) }
  # MIXED STRINGS ARE WHERE AN ENGLISH FRAGMENT HIDES INSIDE AN ARABIC SENTENCE - the shape of a cause that says
  # "Only Windows reports this" in English in the middle of an Arabic line. They are printed, not judged.
  # VISIBLE TEXT OR ACCESSIBLE NAME? A Latin string with an Arabic string at the same rectangle is a name over an
  # Arabic label; a Latin string with nothing Arabic at its rectangle is what a person sees. Both are printed as pairs,
  # deduplicated, because twenty rows of one table are one finding and not twenty.
  $pairs = [ordered]@{}
  foreach ($t in $latin) {
    $near = @($texts | Where-Object { $_.Name.Trim() -ne $t.Name.Trim() -and (Arabic-Chars $_.Name) -ge 1 -and [Math]::Abs($_.X - $t.X) -le 8 -and [Math]::Abs($_.Y - $t.Y) -le 8 })
    $k = $t.Name.Trim() + '  <<>>  ' + $(if ($near.Count -gt 0) { $near[0].Name.Trim() } else { '(no Arabic at this rectangle)' })
    if (-not $pairs.Contains($k)) { $pairs[$k] = 1 }
  }
  Beat ('    CO-LOCATED [' + $page + ']: ' + $pairs.Count + ' distinct latin/arabic pair(s); a pair with an Arabic string means the Latin is a name, a pair with none means it is visible text')
  $pi = 0
  foreach ($k in $pairs.Keys) { $pi++; if ($pi -gt 200) { Beat ('    ... ' + ($pairs.Count - 200) + ' more pair(s) not printed'); break }; Beat ('    pair: ' + $k) }
  $seenM = @{}; $uniqM = @()
  foreach ($t in $mixed) { $k = $t.Name.Trim(); if (-not $seenM.ContainsKey($k)) { $seenM[$k] = 1; $uniqM += $t } }
  Beat ('    mixed strings, ' + $uniqM.Count + ' distinct, printing ' + [Math]::Min($uniqM.Count, $script:mixedSample) + ':')
  foreach ($t in @($uniqM | Select-Object -First $script:mixedSample)) { Beat ('    mixed: [' + $t.Name + '] at ' + $t.X + ',' + $t.Y) }
  return $latin.Count
}

Beat ('N0: this machine, the package, the edition asked for: ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
$sb = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Beat ('  screen: ' + $sb.Width + 'x' + $sb.Height)
Beat ('  package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))

Beat 'N1: install the edition from the package, as it ships, with stdout and stderr kept'
$io = Join-Path $OutDir 'navmap-install-out.txt'; $ie = Join-Path $OutDir 'navmap-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    out: ' + $l) }
foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Select-Object -Last 6)) { Beat ('    err: ' + $l) }
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))

Beat 'N2: start the app and wait for the app itself to say its window is shown'
if (Test-Path $script:appLog) { Remove-Item $script:appLog -Force -ErrorAction SilentlyContinue }
Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
$t = 0
while ($t -lt 120 -and -not $script:win) { Start-Sleep -Seconds 4; $t += 4; $script:win = App-Window }
if (-not $script:win) { Beat '  no Ryxo window appeared in 120 s'; Beat 'DONE'; return }
$tw = 0; $shown = $false
while ($tw -lt 120) {
  Start-Sleep -Seconds 2; $tw += 2
  if (Test-Path $script:appLog) {
    $hits = @(Select-String -Path $script:appLog -Pattern 'window shown|RAILGEOM settled|RAILGEOM startup' -ErrorAction SilentlyContinue)
    if ($hits.Count -ge 2) { $shown = $true; break }
  }
}
Beat ('  the app said its window was shown after ' + $tw + ' s more: ' + $shown)
Start-Sleep -Seconds 6
$script:win = App-Window
$wr = WinRect
Beat ('  the app window: ' + $wr.L + ',' + $wr.T + ' ' + ($wr.R - $wr.L) + 'x' + ($wr.B - $wr.T))
Lang-Now | Out-Null
Shot 'start'

Beat 'N3: the app log lines that describe the rail, verbatim'
if (Test-Path $script:appLog) {
  $rg = @(Select-String -Path $script:appLog -Pattern 'RAILGEOM|RAILWHEEL|SCROLL|SURFACES')
  Beat ('  ' + $rg.Count + ' line(s) in the log match RAILGEOM, RAILWHEEL, SCROLL or SURFACES (log ' + (Get-Item $script:appLog).Length + ' bytes)')
  foreach ($l in $rg) { Beat ('    app: ' + $l.Line.Trim()) }
} else { Beat '  the app log is not there, so nothing about the rail can be read from it' }

if ($Lang -ne '') {
  Beat ('N3b: the interface language is being switched to [' + $Lang + '], the way a person does it')
  $sfNow = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (Test-Path $sfNow) { Copy-Item $sfNow (Join-Path $OutDir 'settings-before.json') -Force; Beat '  the settings file before the switch is saved as settings-before.json' }
  $okLang = Switch-Language $Lang
  Beat ('  the switch reported: ' + $okLang)
  # WHICH SIDE IS THE RAIL ON NOW: counted on both sides, and the side with more items wins and is printed.
  $wrS = WinRect
  $elsS = @(Get-Els)
  $leftN = @($elsS | Where-Object { $_.X -lt 250 -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count
  $rightN = 0
  if ($wrS) { $rightN = @($elsS | Where-Object { $_.X -gt ($wrS.R - 300) -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count }
  Beat ('  RAIL SIDE: ' + $leftN + ' item-sized named elements on the left, ' + $rightN + ' on the right')
  if ($rightN -gt $leftN) { $script:railSide = 'right' }
  Beat ('  RAIL SIDE: the rail is read on the ' + $script:railSide + ' of the window from here on')
  Lang-Now | Out-Null
  Start-Sleep -Seconds 4
  Shot 'after-language-switch'
}

Beat 'N4: the rail as it stands, before any click'
$items = @(Rail-Items)
Beat ('  the rail exposes ' + $items.Count + ' item(s)')
foreach ($e in $items) {
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  $v = 'in view'
  if (-not (In-View $cx $cy)) { $v = 'OUTSIDE the rail viewport (click point ' + $cx + ',' + $cy + ')' }
  Beat ('    rail item [' + $e.Name.Trim() + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + ', offscreen flag ' + $e.Off + ', ' + $v)
}
$rootEl = [System.Windows.Automation.AutomationElement]::RootElement
$tops = @($rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition))
Beat ('  top-level windows visible to UIA: ' + $tops.Count)
foreach ($w in $tops) {
  $n = ''; try { $n = $w.Current.Name } catch { }
  $cl = ''; try { $cl = $w.Current.ClassName } catch { }
  $r = $null; try { $r = $w.Current.BoundingRectangle } catch { }
  $rr = 'no rect'
  if ($r) { $rr = (SafeInt $r.X).ToString() + ',' + (SafeInt $r.Y).ToString() + ' ' + (SafeInt $r.Width).ToString() + 'x' + (SafeInt $r.Height).ToString() }
  Beat ('    top: [' + $n + '] class [' + $cl + '] ' + $rr)
}
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -ne '' })) {
  Beat ('    process window: [' + $pp.MainWindowTitle + '] ' + $pp.ProcessName + ' pid ' + $pp.Id)
}
$script:earlyRead = $false
if ($Mode -ne '') {
  if ($Mode -match '^text') { $DumpText = $true }
  if ($Mode -match '^topbar') { $DumpTopBar = $true }
  if ($Mode -match '^controls') { $DumpControls = $true }
  if ($Mode -match '^early') { $script:earlyRead = $true }
  if ($Mode -match '@([0-9]+x[0-9]+|max)') { $WindowSize = $matches[1] }
  Beat ('  MODE: [' + $Mode + '] -> texts ' + $DumpText + ', topbar ' + $DumpTopBar + ', controls ' + $DumpControls + ', window size [' + $WindowSize + ']')
}
if ($WindowSize -ne '') { Set-WindowSize $WindowSize }
$script:latinSample = $LatinSample
$script:foundOpen = $false
$script:mixedSample = $MixedSample
if ($FindAndOpen -ne '') {
  Beat ('N4b: can [' + $FindAndOpen + '] be reached from the interface at all? Searched on each page this run opens, never on whatever page the language switch left behind.')
}
Beat 'N5: the walk - every rail item, each click preceded by proof that the point is in the rail viewport'
$names = @($items | ForEach-Object { $_.Name.Trim() })
if ($Pages -ne '') {
  $want = @($Pages -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
  Beat ('  A NAMED SET OF PAGES IS WALKED: ' + $want.Count + ' page(s) [' + ($want -join ' | ') + '], out of the ' + $names.Count + ' item(s) the rail exposes')
  foreach ($w in $want) { if (-not ($names -contains $w)) { Beat ('  NOT IN THIS RAIL: [' + $w + '] - the rail does not expose it on this edition, so it will not be walked') } }
  $names = @($want | Where-Object { $names -contains $_ })
}
if ($OnlyPage -ne '') {
  # ONE PAGE ONLY: the rest of the map is not walked, and the rail list is still printed so the single page can be seen
  # against the rail it was chosen from.
  Beat ('  ONLY ONE PAGE IS WALKED: [' + $OnlyPage + '], out of the ' + $names.Count + ' item(s) the rail exposes')
  $names = @($OnlyPage)
}
$rows = @()
$idx = 0
foreach ($nm in $names) {
  $idx++
  Beat ('  --- item ' + $idx + ' of ' + $names.Count + ': [' + $nm + ']')
  $script:headingLabel = $nm
  $e = Rail-Reveal $nm
  if (-not $e) { $rows += [pscustomobject]@{ Label = $nm; Heading = '(NOT CLICKED: could not be brought into view)'; Tot = 0; Unn = 0 }; continue }
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  if (-not (In-View $cx $cy)) {
    Beat ('  NOT CLICKED: [' + $nm + '] centre ' + $cx + ',' + $cy + ' is not in the rail viewport')
    $rows += [pscustomobject]@{ Label = $nm; Heading = '(NOT CLICKED: point outside the rail viewport)'; Tot = 0; Unn = 0 }
    continue
  }
  [W32]::Click($cx, $cy)
  Beat ('  clicked [' + $nm + '] at ' + $cx + ',' + $cy + ' at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  Start-Sleep -Seconds 7
  if ($script:earlyRead) { Early-Read $nm $FindText }
  $h = Census-Page $nm
  Shot ('page-' + $idx + '-' + $nm)
  if ($DumpControls) { Dump-Controls $nm }
  if ($DumpTopBar) { Dump-TopBar $nm }
  if ($DumpText) { Dump-Text $nm }
  if ($FindText -ne '') { Find-Text $nm $FindText }
  if ($FindAndOpen -ne '' -and -not $script:foundOpen) {
    if (Find-Open $nm $FindAndOpen $true) { $script:foundOpen = $true }
  }
  if ($Lang -ne '') {
    $arH = Arabic-Chars $h
    Beat ('  HEADING SCRIPT [' + $nm + ']: the heading carries ' + $arH + ' Arabic letter(s) and ' + (Latin-Chars $h) + ' Latin letter(s), so it is ' + $(if ($arH -gt 0) { 'ARABIC' } else { 'NOT ARABIC' }) + ' - the string itself: [' + $h + ']')
    Heading-Candidates
    $cardBad = Geometry-Check $nm
    $latinBad = Script-Check $nm
  }
  # EVERY DROPDOWN'S NAME, ON EVERY PAGE: a picker whose name was a sentence has been given a decided name in all seven
  # languages, and the only way to know what it announces is to print what the tree says.
  $combos = @(Get-Els | Where-Object { $_.Type -match '(?i)combobox' })
  if ($combos.Count -gt 0) {
    Beat ('  DROPDOWNS [' + $nm + ']: ' + $combos.Count)
    foreach ($c in @($combos | Sort-Object Y, X)) { Beat ('    dropdown [' + $c.Name + '] at ' + $c.X + ',' + $c.Y + ' ' + $c.W + 'x' + $c.H) }
  }
  if ($nm -match '(?i)mod forge') {
    # THE FORM ITSELF, field by field: a zero unnamed count is not the same as the right words. Each edit control is
    # printed with the name it announces and with the caption that actually sits above it and to its left, so a field
    # that announces the neighbouring field's caption is visible as a mismatch between the two.
    $fel = @(Get-Els)
    $edits = @($fel | Where-Object { $_.Type -match '(?i)edit' } | Sort-Object Y, X)
    Beat ('  MOD FORGE FORM: ' + $edits.Count + ' edit control(s) in the tree')
    foreach ($e in $edits) {
      $above = @($fel | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and $_.X -le ($e.X + 60) -and $_.X -ge ($e.X - 80) -and $_.Y -lt $e.Y -and ($e.Y - $_.Y) -le 45 } | Sort-Object Y -Descending)
      $cap = '(no caption found above it)'
      if ($above.Count -gt 0) { $cap = $above[0].Name.Trim() }
      $left = @($fel | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and [math]::Abs($_.Y - $e.Y) -le 14 -and $_.X -lt $e.X } | Sort-Object X -Descending)
      $lc = '(no text to its left on its row)'
      if ($left.Count -gt 0) { $lc = $left[0].Name.Trim() }
      Beat ('    edit announces [' + $e.Name + '] id [' + $e.AutoId + '] at ' + $e.X + ',' + $e.Y + ' ' + $e.W + 'x' + $e.H + '; caption above it: [' + $cap + ']; text to its left on its row: [' + $lc + ']')
    }
  }
  $rows += [pscustomobject]@{ Label = $nm; Heading = $h; Tot = 0; Unn = 0 }
  if ($nm -match '(?i)automation') {
    Beat '  AUTOMATION IS OPEN: what is on screen, from UIA'
    $ai = @(Rail-Items)
    Beat ('    the rail exposes ' + $ai.Count + ' item(s) with this page open')
    foreach ($q in $ai) { Beat ('      rail item with Automation open: [' + $q.Name.Trim() + '] at ' + $q.X + ',' + $q.Y + ' ' + $q.W + 'x' + $q.H + ', offscreen flag ' + $q.Off) }
    $btns = @()
    try { $btns = @($script:win.FindAll([System.Windows.Automation.TreeScope]::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)))) } catch { }
    $shown = 0
    foreach ($b in $btns) {
      $bn = ''; try { $bn = $b.Current.Name } catch { }
      if (-not $bn) { continue }
      $en = $true; try { $en = $b.Current.IsEnabled } catch { }
      $br = $null; try { $br = $b.Current.BoundingRectangle } catch { }
      if ($br -and $br.X -lt 260 -and $br.Width -lt 400) { Beat ('      rail button: [' + $bn + '] enabled=' + $en); $shown++ }
      if ($shown -ge 30) { break }
    }
    $t2 = @($rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition))
    Beat ('    top-level windows visible to UIA with Automation open: ' + $t2.Count)
    foreach ($w in $t2) { $n = ''; try { $n = $w.Current.Name } catch { }; Beat ('      top: [' + $n + ']') }
    # any dialog-shaped element inside the app: a window or pane that is not the page itself
    $panes = @(Get-Els | Where-Object { $_.Type -match '(?i)window|pane' -and $_.Name -and $_.Name.Trim() -ne '' })
    Beat ('    window and pane elements inside the app with Automation open: ' + $panes.Count)
    foreach ($q in $panes) { Beat ('      pane: [' + $q.Name + '] ' + $q.Type + ' at ' + $q.X + ',' + $q.Y + ' ' + $q.W + 'x' + $q.H) }
    Beat '    AUTOMATION: now Dashboard by name from this page, photographed before and after'
    $ed = Rail-Reveal 'Dashboard'
    if ($ed) {
      $dcx = SafeInt ($ed.X + $ed.W / 2); $dcy = SafeInt ($ed.Y + $ed.H / 2)
      Beat ('    Dashboard at ' + $ed.X + ',' + $ed.Y + ' ' + $ed.W + 'x' + $ed.H + '; point ' + $dcx + ',' + $dcy + ' in view: ' + (In-View $dcx $dcy))
      Shot 'automation-before-dashboard'
      [W32]::Click($dcx, $dcy)
      Beat ('    clicked Dashboard from the Automation page at ' + (Get-Date -Format 'HH:mm:ss.fff'))
      Start-Sleep -Seconds 7
      Beat ('    heading after Dashboard from the Automation page: [' + (Read-Heading) + ']')
      Shot 'automation-after-dashboard'
    } else { Beat '    Dashboard could not be brought into view from the Automation page; nothing clicked' }
  }
}
Beat 'N6: the map, one line per rail item, with the heading it produced'
foreach ($r in $rows) { Beat ('  MAP [' + $r.Label + '] -> [' + $r.Heading + ']') }
$reached = @($rows | Where-Object { $_.Heading -notmatch '^\(NOT CLICKED' })
$heads = @($reached | ForEach-Object { $_.Heading } | Sort-Object -Unique)
Beat ('  reached ' + $reached.Count + ' of ' + $rows.Count + ' rail item(s); distinct headings seen: ' + $heads.Count)
Beat 'N7: the coverage line - how many pages the build says it has, against how many were reached'
$ids = @()
$out = Join-Path $OutDir 'navmap-page-ids.txt'; $err = Join-Path $OutDir 'navmap-page-ids-err.txt'
$cmd = Join-Path $script:appDir 'Ryxo.cmd'
if (Test-Path $cmd) {
  try {
    $q = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c ""' + $cmd + '" --list-pages"') -WorkingDirectory $script:appDir -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -WindowStyle Hidden -Wait
    $ids = @(Get-Content $out -ErrorAction SilentlyContinue | Where-Object { $_ -match '^page\s' } | ForEach-Object { ($_ -replace '^page\s+', '').Trim() } | Where-Object { $_ -ne '' })
    Beat ('  Ryxo.cmd --list-pages exited ' + $q.ExitCode + ' and answered ' + $ids.Count + ' page id(s): ' + ($ids -join ', '))
  } catch { Beat ('  Ryxo.cmd --list-pages threw: ' + $_.Exception.Message) }
}
if ($ids.Count -eq 0) {
  $java = Join-Path $script:appDir 'runtime\bin\java.exe'; $libs = Join-Path $script:appDir 'lib'
  if (Test-Path $java) {
    $o2 = Join-Path $OutDir 'navmap-page-ids-java.txt'; $e2 = Join-Path $OutDir 'navmap-page-ids-java-err.txt'
    try {
      $q2 = Start-Process -FilePath $java -ArgumentList ('-cp "' + $libs + '\*" com.dsx.ui.Main --list-pages') -RedirectStandardOutput $o2 -RedirectStandardError $e2 -PassThru -WindowStyle Hidden -Wait
      $ids = @(Get-Content $o2 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^page\s' } | ForEach-Object { ($_ -replace '^page\s+', '').Trim() } | Where-Object { $_ -ne '' })
      Beat ('  java -cp lib\* com.dsx.ui.Main --list-pages exited ' + $q2.ExitCode + ' and answered ' + $ids.Count + ' page id(s)')
    } catch { Beat ('  the java fallback threw: ' + $_.Exception.Message) }
    foreach ($l in @(Get-Content $e2 -ErrorAction SilentlyContinue | Select-Object -First 3)) { Beat ('  java fallback err: ' + $l) }
  }
}
foreach ($l in @(Get-Content $err -ErrorAction SilentlyContinue | Select-Object -First 3)) { Beat ('  page-list err: ' + $l) }
Beat ('  COVERAGE: the build answers ' + $ids.Count + ' page(s); this walk clicked ' + $reached.Count + ' rail item(s) and read ' + $heads.Count + ' distinct heading(s)')
if (Test-Path $script:appLog) {
  $dst = Join-Path $OutDir 'navmap-app-log.txt'
  Copy-Item $script:appLog $dst -Force
  Beat ('  the whole app log copied to ' + $dst + ' (' + (Get-Item $dst).Length + ' bytes)')
}
if ($Lang -ne '') {
  Beat 'N7b: the settings file is put back as it was, so the app is not left changed'
  $sfBack = Join-Path $OutDir 'settings-before.json'
  $sfNow = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (Test-Path $sfBack) {
    Copy-Item $sfBack $sfNow -Force
    Beat '  the settings file was restored from settings-before.json'
    Settings-Line 'after the restore' | Out-Null
  } else { Beat '  there was no saved settings file, so nothing was put back' }
}
Beat 'N8: done; the app left running for the screenshots already taken'
Beat 'done'
