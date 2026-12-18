<#
The AI Assistant page in Arabic, painted at almost no contrast: measured, not judged.

The page's content is there - the tree holds 97 text nodes on it, 35 carrying Arabic - and the picture shows the cards,
the radio rows, the input and the Send button all drawn barely darker than the background. This run answers four things:

  1. does it settle? captures at 5, 15 and 30 seconds, each with the luminance of the content region;
  2. for every text node on the page: its rectangle, the brightest pixel inside that rectangle, the median of the
     background around it, and the contrast between the two - so "wrong colour" and "wrong opacity" are told apart by
     numbers rather than by opinion;
  3. whether any node is at zero size or outside the window - a layout fault - as against a node in the right place
     painted wrong;
  4. the same readings on one other Arabic page and on the same page in English, so the numbers have controls.

Nothing here asserts a pass, and nothing is fixed. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Page = '',
  [string]$PageOther = ''
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-arcontrast-' + $Edition + '.txt')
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
$extra = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class RX {
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  public static bool Size(IntPtr h, int x, int y, int cx, int cy) { return SetWindowPos(h, IntPtr.Zero, x, y, cx, cy, 0x0004 | 0x0010); }
  public static string WinTitle(IntPtr h) { StringBuilder sb = new StringBuilder(1024); GetWindowTextW(h, sb, 1024); return sb.ToString(); }
}
'@
try { Add-Type -TypeDefinition $extra -ErrorAction Stop } catch { }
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
    $f = Join-Path $OutDir ('contrast-' + ($tag -replace '[^A-Za-z0-9_-]', '_') + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  screen captured: ' + $f)
  } catch { Beat ('  the screen could not be captured: ' + $_.Exception.Message) }
}
function Region([int]$x, [int]$y, [int]$w, [int]$h, [string]$tag) {
  # mean, brightest, darkest, spread and distinct colours of a rectangle of the screen
  try {
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $sum = 0.0; $mx = 0; $mn = 255; $n = 0; $cols = @{}
    $step = 2
    for ($yy = 0; $yy -lt $h; $yy += $step) {
      for ($xx = 0; $xx -lt $w; $xx += $step) {
        $p = $bmp.GetPixel($xx, $yy)
        $l = 0.2126 * $p.R + 0.7152 * $p.G + 0.0722 * $p.B
        $sum += $l; $n++
        if ($l -gt $mx) { $mx = $l }
        if ($l -lt $mn) { $mn = $l }
        $k = '' + $p.R + ',' + $p.G + ',' + $p.B
        if (-not $cols.ContainsKey($k)) { $cols[$k] = 1 }
      }
    }
    $g.Dispose(); $bmp.Dispose()
    if ($n -eq 0) { return }
    $mean = [math]::Round($sum / $n, 1)
    Beat ('  REGION [' + $tag + '] x=' + $x + ' y=' + $y + ' ' + $w + 'x' + $h + ': mean luminance ' + $mean + ', brightest ' + [math]::Round($mx, 1) + ', darkest ' + [math]::Round($mn, 1) + ', distinct colours ' + $cols.Count)
  } catch { Beat ('  the region could not be read: ' + $_.Exception.Message) }
}
function Pixel-Stats([int]$x, [int]$y, [int]$w, [int]$h) {
  # brightest pixel inside a rectangle, and the median luminance of a one-pixel ring around it
  $out = [pscustomobject]@{ Max = -1; RingMedian = -1; N = 0 }
  try {
    if ($w -lt 2 -or $h -lt 2) { return $out }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $mx = 0.0; $n = 0
    for ($yy = 0; $yy -lt $h; $yy++) {
      for ($xx = 0; $xx -lt $w; $xx++) {
        $p = $bmp.GetPixel($xx, $yy)
        $l = 0.2126 * $p.R + 0.7152 * $p.G + 0.0722 * $p.B
        if ($l -gt $mx) { $mx = $l }
        $n++
      }
    }
    $g.Dispose(); $bmp.Dispose()
    $out.Max = [math]::Round($mx, 1); $out.N = $n
    $bx = [math]::Max(0, $x - 6); $by = [math]::Max(0, $y - 6)
    $bw = $w + 12; $bh = $h + 12
    $bm = New-Object System.Drawing.Bitmap($bw, $bh)
    $g2 = [System.Drawing.Graphics]::FromImage($bm)
    $g2.CopyFromScreen($bx, $by, 0, 0, (New-Object System.Drawing.Size($bw, $bh)))
    $vals = New-Object System.Collections.ArrayList
    for ($yy = 0; $yy -lt $bh; $yy += 2) {
      for ($xx = 0; $xx -lt $bw; $xx += 2) {
        if ($xx -ge 6 -and $xx -lt ($bw - 6) -and $yy -ge 6 -and $yy -lt ($bh - 6)) { continue }
        $p = $bm.GetPixel($xx, $yy)
        $null = $vals.Add((0.2126 * $p.R + 0.7152 * $p.G + 0.0722 * $p.B))
      }
    }
    $g2.Dispose(); $bm.Dispose()
    if ($vals.Count -gt 0) {
      $sorted = @($vals | Sort-Object)
      $out.RingMedian = [math]::Round($sorted[[int]($sorted.Count / 2)], 1)
    }
  } catch { }
  return $out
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
    $items = @(Rail-Items)
    $hit = @($items | Where-Object { $_.Name.Trim() -eq $label })
    if ($hit.Count -eq 0) { Beat ('  REVEAL [' + $label + ']: not in the rail (' + $items.Count + ' read)'); return $null }
    $e = $hit[0]
    $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
    if (In-View $cx $cy) { return $e }
    $dir = -1; if ($cy -lt ($wr.T + 60)) { $dir = 1 }
    [W32]::Wheel($cxRail, (SafeInt (($wr.T + $wr.B) / 2)), $dir)
    Start-Sleep -Seconds 2
  }
  Beat ('  REVEAL [' + $label + ']: could not be brought into view')
  return $null
}
function Open-By-Name([string]$label, [string]$tag) {
  # OPENING BY NAME, NOT BY POSITION: a rail index moved between runs and a focused run then measured Mod Forge while
  # calling it the AI Assistant page. The label is the app's own, in whatever language the interface is in.
  $e = Rail-Reveal $label
  if (-not $e) { Beat ('  OPEN ' + $tag + ': [' + $label + '] is not in the rail'); return '' }
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  if (-not (In-View $cx $cy)) { Beat ('  OPEN ' + $tag + ': the point is outside the rail viewport; not clicked'); return '' }
  [W32]::Click($cx, $cy)
  Beat ('  OPEN ' + $tag + ': clicked [' + $label + '] at ' + $cx + ',' + $cy)
  Start-Sleep -Seconds 7
  $h = Read-Heading
  Beat ('  OPEN ' + $tag + ': the heading after the click is [' + $h + ']')
  return $label
}
function Open-By-Index([int]$idx, [string]$tag) {
  $items = @(Rail-Items)
  if ($items.Count -le $idx) { Beat ('  OPEN ' + $tag + ': the rail has only ' + $items.Count + ' item(s)'); return '' }
  $label = $items[$idx].Name.Trim()
  $e = Rail-Reveal $label
  if (-not $e) { return '' }
  $cx = SafeInt ($e.X + $e.W / 2); $cy = SafeInt ($e.Y + $e.H / 2)
  if (-not (In-View $cx $cy)) { Beat ('  OPEN ' + $tag + ': the point is outside the rail viewport; not clicked'); return '' }
  [W32]::Click($cx, $cy)
  Beat ('  OPEN ' + $tag + ': clicked rail item ' + $idx + ' [' + $label + '] at ' + $cx + ',' + $cy)
  Start-Sleep -Seconds 7
  return $label
}
function Read-Heading {
  $els = @(Get-Els)
  $wr = WinRect
  $cands = @($els | Where-Object {
    $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' -and
    $_.Y -gt 80 -and $_.Y -lt 260 -and $_.H -ge 18 -and $_.W -gt 40 -and
    $_.Name -notmatch '(?i)windows server|build 2610|edition 2\.0'
  })
  if ($cands.Count -eq 0) { return '(no heading found)' }
  $big = @($cands | Sort-Object H -Descending)
  return $big[0].Name.Trim()
}
function Settings-Line([string]$why) {
  $sf = Join-Path $script:appData ('settings-' + $Edition + '.json')
  if (-not (Test-Path $sf)) { Beat ('  ' + $why + ': no settings file'); return '' }
  $raw = ''
  try { $raw = [string]((Get-Content $sf -Raw | ConvertFrom-Json).ui.language) } catch { }
  Beat ('  ' + $why + ': the settings file says ui.language = [' + $raw + ']')
  return $raw
}
function Switch-Language([string]$want) {
  $e = Rail-Reveal 'Settings'
  if (-not $e) { Beat '  LANGUAGE: Settings not reachable by name'; return $false }
  [W32]::Click((SafeInt ($e.X + $e.W / 2)), (SafeInt ($e.Y + $e.H / 2)))
  Start-Sleep -Seconds 7
  $box = @(Get-Els | Where-Object { $_.Type -match '(?i)combobox' -and $_.Name -and $_.Name.Trim() -ne '' } | Sort-Object Y)
  if ($box.Count -eq 0) { Beat '  LANGUAGE: no named dropdown on Settings'; return $false }
  $b = $box[0]
  Beat ('  LANGUAGE: the dropdown shows [' + $b.Name + '] at ' + $b.X + ',' + $b.Y)
  $before = @(Get-Els | ForEach-Object { $_.Name })
  [W32]::Click((SafeInt ($b.X + $b.W / 2)), (SafeInt ($b.Y + $b.H / 2)))
  Start-Sleep -Seconds 2
  $new = @(Get-Els | Where-Object { $_.Name -and $_.Name.Trim() -ne '' -and ($before -notcontains $_.Name) } | Sort-Object Y)
  $hit = @($new | Where-Object { $_.Name.Trim() -eq $want })
  if ($hit.Count -eq 0) { $hit = @($new | Where-Object { (Arabic-Chars $_.Name) -gt 0 -and $_.W -gt 100 } | Sort-Object Y) }
  if ($hit.Count -gt 0) {
    Beat ('  LANGUAGE: clicking the entry [' + $hit[0].Name + ']')
    [W32]::Click((SafeInt ($hit[0].X + $hit[0].W / 2)), (SafeInt ($hit[0].Y + $hit[0].H / 2)))
    Start-Sleep -Seconds 4
  } else { Beat '  LANGUAGE: no matching entry in the open dropdown'; return $false }
  $v = Settings-Line 'after the pick'
  $ar = @(Get-Els | Where-Object { $_.Name -and (Arabic-Chars $_.Name) -gt 0 }).Count
  Beat ('  LANGUAGE: elements whose name carries Arabic letters: ' + $ar)
  return ($ar -gt 0)
}
function Page-Reading([string]$tag) {
  # the content region, three times, and every text node with its brightest pixel against the background around it
  $wr = WinRect
  $x0 = 200; $x1 = 800
  if ($script:railSide -eq 'right') { $x0 = 0; $x1 = ($wr.R - 300) }
  $y0 = 100; $y1 = 660
  Beat ('  READING [' + $tag + ']: content region x ' + $x0 + '..' + $x1 + ', y ' + $y0 + '..' + $y1)
  Shot ($tag + '-t0')
  Region $x0 $y0 ($x1 - $x0) ($y1 - $y0) ($tag + ' now')
  Start-Sleep -Seconds 10
  Shot ($tag + '-t10')
  Region $x0 $y0 ($x1 - $x0) ($y1 - $y0) ($tag + ' at 10 s')
  Start-Sleep -Seconds 15
  Shot ($tag + '-t25')
  Region $x0 $y0 ($x1 - $x0) ($y1 - $y0) ($tag + ' at 25 s')
  $els = @(Get-Els)
  $texts = @($els | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' })
  $zero = @($texts | Where-Object { $_.W -le 1 -or $_.H -le 1 })
  $outside = @($texts | Where-Object { $_.X + $_.W -le 0 -or $_.Y + $_.H -le 0 -or $_.X -ge ($wr.R) -or $_.Y -ge ($wr.B) })
  $onscreen = @($texts | Where-Object { $_.X -ge 0 -and $_.Y -ge 0 -and ($_.X + $_.W) -le $wr.R -and ($_.Y + $_.H) -le $wr.B -and $_.W -gt 1 -and $_.H -gt 1 })
  Beat ('  NODES [' + $tag + ']: ' + $texts.Count + ' text node(s); ' + $zero.Count + ' at zero size; ' + $outside.Count + ' entirely outside the window; ' + $onscreen.Count + ' on screen')
  foreach ($z in @($zero | Select-Object -First 6)) { Beat ('    zero size: [' + $z.Name + '] at ' + $z.X + ',' + $z.Y + ' ' + $z.W + 'x' + $z.H) }
  foreach ($o in @($outside | Select-Object -First 30)) { Beat ('    outside: [' + $o.Name + '] at ' + $o.X + ',' + $o.Y + ' ' + $o.W + 'x' + $o.H) }
  # THE CONTENT REGION'S OWN NODES FIRST. The first version printed the first 24 nodes by Y, which on a right-to-left
  # page are the rail and the header strip, so the page's own content was never in the sample. These are the nodes whose
  # rectangles lie inside the content region, and they are the ones the question is about.
  $content = @($onscreen | Where-Object { $_.X -ge $x0 -and ($_.X + $_.W) -le $x1 -and $_.Y -ge $y0 -and ($_.Y + $_.H) -le $y1 } | Sort-Object Y)
  Beat ('  CONTENT NODES [' + $tag + ']: ' + $content.Count + ' text node(s) lie entirely inside the content region')
  $darkC = 0; $shownC = 0
  foreach ($t in $content) {
    $st2 = Pixel-Stats $t.X $t.Y $t.W $t.H
    if ($st2.Max -lt 0) { continue }
    $v2 = 'painted'
    if ($st2.Max -le ($st2.RingMedian + 6)) { $v2 = 'NOT VISIBLY PAINTED'; $darkC++ }
    if ($shownC -lt 30) {
      Beat ('    content node [' + $t.Name + '] at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H + ': brightest ' + $st2.Max + ', background ' + $st2.RingMedian + ' - ' + $v2)
      $shownC++
    }
  }
  Beat ('  PAINT CONTENT [' + $tag + ']: of ' + $content.Count + ' content node(s), ' + $darkC + ' have a brightest pixel within 6 of their background')
  $dark = 0; $shown = 0
  foreach ($t in @($onscreen | Sort-Object Y)) {
    $st = Pixel-Stats $t.X $t.Y $t.W $t.H
    if ($st.Max -lt 0) { continue }
    $contrast = [math]::Round(($st.Max - $st.RingMedian) / [math]::Max(1, (255 - $st.RingMedian)) * 100, 1)
    $verdict = 'painted'
    if ($st.Max -le ($st.RingMedian + 6)) { $verdict = 'NOT VISIBLY PAINTED (brightest pixel within 6 of the background)'; $dark++ }
    if ($shown -lt 24) {
      Beat ('    node [' + $t.Name + '] at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H + ': brightest pixel ' + $st.Max + ', background ' + $st.RingMedian + ', contrast ' + $contrast + '% - ' + $verdict)
      $shown++
    }
  }
  Beat ('  PAINT [' + $tag + ']: of the ' + $onscreen.Count + ' on-screen text node(s), ' + $dark + ' have a brightest pixel within 6 of their background')
  return $dark
}
Beat ('C0: this machine, edition ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
$sb = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Beat ('  screen: ' + $sb.Width + 'x' + $sb.Height)
Beat 'C1: install the edition from the package, with stdout and stderr kept'
$io = Join-Path $OutDir 'contrast-install-out.txt'; $ie = Join-Path $OutDir 'contrast-install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited with code ' + $p.ExitCode)
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $script:appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))
$sfNow = Join-Path $script:appData ('settings-' + $Edition + '.json')
Beat 'C2: start the app and wait for the app itself to say its window is shown'
Start-Process -FilePath (Join-Path $script:appDir 'Ryxo.cmd') -WorkingDirectory $script:appDir | Out-Null
$t = 0
while ($t -lt 120 -and -not $script:win) { Start-Sleep -Seconds 4; $t += 4; $script:win = App-Window }
if (-not $script:win) { Beat '  no Ryxo window appeared in 120 s'; Beat 'done'; return }
$tw = 0
while ($tw -lt 120) {
  Start-Sleep -Seconds 2; $tw += 2
  if (Test-Path $script:appLog) {
    $hits = @(Select-String -Path $script:appLog -Pattern 'window shown|RAILGEOM settled' -ErrorAction SilentlyContinue)
    if ($hits.Count -ge 2) { break }
  }
}
Start-Sleep -Seconds 6
$script:win = App-Window
if (Test-Path $sfNow) { Copy-Item $sfNow (Join-Path $OutDir 'settings-before.json') -Force; Beat '  the settings file before any change is saved as settings-before.json' }
Settings-Line 'at the start' | Out-Null
Beat 'C3: the same page in English first, as the control'
$enLabel = ''
if ($Page -ne '') { $enLabel = Open-By-Name $Page 'the page in English' } else { $enLabel = Open-By-Index 20 'AI Assistant in English' }
Beat ('  the rail item at index 20 in English is [' + $enLabel + ']; heading [' + (Read-Heading) + ']')
Page-Reading 'english-ai-assistant' | Out-Null
Beat 'C4: switch the interface to Arabic'
$okAr = Switch-Language 'Arabic'
Beat ('  the switch reported: ' + $okAr)
$wrS = WinRect
$elsS = @(Get-Els)
$leftN = @($elsS | Where-Object { $_.X -lt 250 -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count
$rightN = 0
if ($wrS) { $rightN = @($elsS | Where-Object { $_.X -gt ($wrS.R - 300) -and $_.W -ge 90 -and $_.W -lt 400 -and $_.H -ge 18 -and $_.H -le 60 -and $_.Name -and $_.Name.Trim() -ne '' }).Count }
Beat ('  RAIL SIDE: ' + $leftN + ' item-sized named elements on the left, ' + $rightN + ' on the right')
if ($rightN -gt $leftN) { $script:railSide = 'right' }
Beat ('  RAIL SIDE: the rail is read on the ' + $script:railSide)
Settings-Line 'with Arabic on' | Out-Null
Beat 'C5: the AI Assistant page in Arabic - three captures, the content region, and every text node'
$arLabel = ''
if ($Page -ne '') { $arLabel = Open-By-Name $Page 'the page in Arabic' } else { $arLabel = Open-By-Index 20 'AI Assistant in Arabic' }
Beat ('  C5 identity check before the resize: the heading is [' + (Read-Heading) + ']')
Beat ('  the rail item at index 20 in Arabic is [' + $arLabel + ']; heading [' + (Read-Heading) + ']')
Page-Reading 'arabic-ai-assistant' | Out-Null
Beat 'C5b: the window title, as a string and as its exact bytes'
$titleUia = ''
try { $titleUia = [string]$script:win.Current.Name } catch { }
$hw = [IntPtr][long]0
try { $hw = [IntPtr][long]$script:win.Current.NativeWindowHandle } catch { }
$titleWin = ''
if ($hw -ne [IntPtr]::Zero) { try { $titleWin = [RX]::WinTitle($hw) } catch { } }
Beat ('  UIA title, as a string: [' + $titleUia + '] length ' + $titleUia.Length)
$hex = ''
foreach ($ch in $titleUia.ToCharArray()) { $hex += ('{0:X4} ' -f [int]$ch) }
Beat ('  UIA title, UTF-16 code units: ' + $hex.Trim())
Beat ('  Win32 GetWindowTextW: [' + $titleWin + '] length ' + $titleWin.Length)
$hex2 = ''
foreach ($ch in $titleWin.ToCharArray()) { $hex2 += ('{0:X4} ' -f [int]$ch) }
Beat ('  Win32 title, UTF-16 code units: ' + $hex2.Trim())
Beat ('  the two titles are identical: ' + ($titleUia -eq $titleWin))
Beat 'C5c: the width experiment - the window widened by 100 px on the Arabic AI Assistant page'
$rw = WinRect
$wide = ($rw.R - $rw.L) + 100
Beat ('  the window is ' + ($rw.R - $rw.L) + 'x' + ($rw.B - $rw.T) + ' at ' + $rw.L + ',' + $rw.T + '; setting it to ' + $wide + ' wide')
$okw = $false
if ($hw -ne [IntPtr]::Zero) { $okw = [RX]::Size($hw, $rw.L, $rw.T, $wide, ($rw.B - $rw.T)) }
Beat ('  SetWindowPos returned ' + $okw)
Start-Sleep -Seconds 6
$rw2 = WinRect
Beat ('  the window now: ' + $rw2.L + ',' + $rw2.T + ' ' + ($rw2.R - $rw2.L) + 'x' + ($rw2.B - $rw2.T))
Shot 'arabic-ai-assistant-widened'
$x0w = 0; $x1w = ($rw2.R - 300)
Region $x0w 100 ($x1w - $x0w) 560 'arabic-ai-assistant widened by 100 px'
Start-Sleep -Seconds 8
Shot 'arabic-ai-assistant-widened-late'
Region $x0w 100 ($x1w - $x0w) 560 'arabic-ai-assistant widened, 8 s later'
$elsW = @(Get-Els)
$tw2 = @($elsW | Where-Object { $_.Type -match '(?i)text' -and $_.Name -and $_.Name.Trim() -ne '' })
$inW = @($tw2 | Where-Object { $_.X -ge $x0w -and ($_.X + $_.W) -le $x1w -and $_.Y -ge 100 -and ($_.Y + $_.H) -le 660 })
$outW = @($tw2 | Where-Object { $_.X + $_.W -le 0 -or $_.Y + $_.H -le 0 -or $_.X -ge $rw2.R -or $_.Y -ge $rw2.B })
Beat ('  after widening: ' + $tw2.Count + ' text node(s); ' + $inW.Count + ' inside the content region; ' + $outW.Count + ' entirely outside the window')
foreach ($q in @($inW | Sort-Object Y | Select-Object -First 12)) { Beat ('    inside now: [' + $q.Name + '] at ' + $q.X + ',' + $q.Y + ' ' + $q.W + 'x' + $q.H) }
Beat ('  the page heading after widening: [' + (Read-Heading) + ']')
Beat 'C5d: the window is put back to the size it opened at'
if ($hw -ne [IntPtr]::Zero) {
  $okb = [RX]::Size($hw, $rw.L, $rw.T, ($rw.R - $rw.L), ($rw.B - $rw.T))
  Beat ('  SetWindowPos back returned ' + $okb)
  Start-Sleep -Seconds 4
  $rw3 = WinRect
  Beat ('  the window now: ' + $rw3.L + ',' + $rw3.T + ' ' + ($rw3.R - $rw3.L) + 'x' + ($rw3.B - $rw3.T))
}
Beat 'C5e: the title bar cropped and enlarged four times, to see what that glyph is'
try {
  $bmpT = New-Object System.Drawing.Bitmap(420, 34)
  $gT = [System.Drawing.Graphics]::FromImage($bmpT)
  $gT.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size(420, 34)))
  $big = New-Object System.Drawing.Bitmap(1680, 136)
  $gB = [System.Drawing.Graphics]::FromImage($big)
  $gB.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $gB.DrawImage($bmpT, (New-Object System.Drawing.Rectangle(0, 0, 1680, 136)), (New-Object System.Drawing.Rectangle(0, 0, 420, 34)), [System.Drawing.GraphicsUnit]::Pixel)
  $fT = Join-Path $OutDir 'titlebar-4x.png'
  $big.Save($fT, [System.Drawing.Imaging.ImageFormat]::Png)
  $gT.Dispose(); $gB.Dispose(); $bmpT.Dispose(); $big.Dispose()
  Beat ('  the title bar saved at 4x: ' + $fT)
} catch { Beat ('  the title bar could not be cropped: ' + $_.Exception.Message) }
Beat 'C6: one other Arabic page, as the second control'
$otherLabel = ''
if ($PageOther -ne '') { $otherLabel = Open-By-Name $PageOther 'the other page in Arabic' } else { $otherLabel = Open-By-Index 22 'Settings in Arabic' }
Beat ('  the rail item at index 22 in Arabic is [' + $otherLabel + ']; heading [' + (Read-Heading) + ']')
Page-Reading 'arabic-settings' | Out-Null
Beat 'C7: the settings file is put back as it was'
$sfBack = Join-Path $OutDir 'settings-before.json'
if (Test-Path $sfBack) {
  Copy-Item $sfBack $sfNow -Force
  Beat '  the settings file was restored from settings-before.json'
  Settings-Line 'after the restore' | Out-Null
} else { Beat '  there was no saved settings file, so nothing was put back' }
Beat 'C8: done; nothing fixed, nothing changed in the package'
Beat 'done'
