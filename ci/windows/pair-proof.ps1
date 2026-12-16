<#
The four states of the Desktop and RYXO AI link, on one Windows machine, with both apps installed and running.

  1. The Desktop asks the AI to pair and the AI accepts: the Desktop's own line and the AI's log line.
  2. The Desktop asks a question and the AI answers from its own engine: the answer bubble is the AI's, and the AI's
     log line "ask <id> answered by <model>" proves the AI answered rather than the Desktop.
  3. The AI is closed, the Desktop asks, and the Desktop steps down to its own engine with no error box to dismiss.
  4. The AI is reopened and the Desktop asks again WITHOUT a second press of Connect, and the AI answers.

Every wait here is bounded and every failure prints the evidence it failed on: the AI's own log, the processes, the
element names on the page, a screenshot. Nothing in this file asserts a pass without the line that shows it.

The AI package is portable: this script starts runtime\bin\javaw.exe from it, so no installer runs and nothing is left
behind outside the runner's temp folder. The AI log lives under %APPDATA% and is copied into OutDir at every state, so a
failed run still carries the AI's own words.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$AiRoot,
  [string]$Edition = 'infinity',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [int]$AiStartSeconds = 240,
  [int]$AnswerSeconds = 180,
  [switch]$SkipModel
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-pair.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class DS {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
  public static string Screen() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static void WheelOne(int x, int y, int dir) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(150);
    mouse_event(0x0800, 0, 0, (dir < 0 ? -120 : 120), IntPtr.Zero);
    System.Threading.Thread.Sleep(150);
  }
  public static bool Focus(long h) { return SetForegroundWindow(new IntPtr(h)); }
  private static List<string> allw;
  private static bool AllCb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) { return true; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    long style = GetWindowLongPtr(h, -16).ToInt64();
    long ex = GetWindowLongPtr(h, -20).ToInt64();
    allw.Add(h.ToInt64() + "|" + pid + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + style.ToString("X8") + "|" + ex.ToString("X8"));
    return true;
  }
  public static string[] Windows() {
    allw = new List<string>();
    EnumWindows(new EnumProc(AllCb), IntPtr.Zero);
    return allw.ToArray();
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue
try { $null = [DS]::Screen(); Beat ('the win32 helper compiled; the screen reads ' + [DS]::Screen()) }
catch { throw ('the win32 helper did not compile, so nothing here can click or read a window: ' + $_.Exception.Message) }

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p + ' (' + $b.Width + 'x' + $b.Height + ')')
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$cfg = Join-Path $env:APPDATA 'Ryxo'
$appLog = Join-Path $cfg 'logs\ryxo.log'
$linkPort = 47211
$AiRoot = (Resolve-Path $AiRoot).Path

function App-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -notmatch 'TaskbarWatchdog') -and ($_.CommandLine -notmatch 'com\.ryxo\.ai\.ui\.Launcher') } |
    ForEach-Object { [int]$_.ProcessId })
}

function Ai-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -match 'com\.ryxo\.ai\.ui\.Launcher') } |
    ForEach-Object { [int]$_.ProcessId })
}

function Get-MainWindowHwnd {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match '^Ryxo - ') { return [int64]$q[0] }
  }
  return 0
}

function Get-MainElements {
  $out = @()
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $out }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $en = $true; try { $en = $el.Current.IsEnabled } catch { }
      $r = $el.Current.BoundingRectangle
      if ((-not $nm) -and ($ct -notmatch 'Image')) { continue }
      $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; Enabled = [bool]$en; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
    }
  } catch { }
  return $out
}

function Dump-Names([string]$label) {
  $els = @(Get-MainElements)
  Beat ('  ' + $label + ': ' + $els.Count + ' named elements on the page, in reading order')
  foreach ($e in ($els | Sort-Object Y, X)) {
    $t = $e.Type -replace 'ControlType\.', ''
    $n = $e.Name -replace "`r", ' ' -replace "`n", ' / '
    if ($n.Length -gt 120) { $n = $n.Substring(0, 120) + '...' }
    if ($t -ne 'Image') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $t + ' enabled=' + $e.Enabled + ' [' + $n + ']') }
  }
  return $els
}

function Find-Button([string]$name) {
  foreach ($e in (@(Get-MainElements) | Sort-Object Y, X)) {
    if ($e.Type -match 'Button' -and $e.Name -and ($e.Name.Trim() -eq $name)) { return $e }
  }
  return $null
}

# A page taller than the runner's 1024x768 screen keeps its lower controls out of the tree, so a button that is there
# but below the fold reads as absent. This scrolls the page looking for it, and puts the page back where it started.
function Find-Button-Scrolling([string]$name) {
  $b = Find-Button $name
  if ($b) { return $b }
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $null }
  [DS]::Focus($h) | Out-Null
  $scrolled = 0
  for ($i = 0; $i -lt 10; $i++) {
    [DS]::WheelOne(512, 500, -1)
    $scrolled++
    Start-Sleep -Milliseconds 600
    $b = Find-Button $name
    if ($b) { Beat ('  [' + $name + '] found after ' + $scrolled + ' wheel notches down'); return $b }
  }
  for ($i = 0; $i -lt $scrolled; $i++) { [DS]::WheelOne(512, 500, 1); Start-Sleep -Milliseconds 200 }
  return $null
}

function Select-Link-Mode {
  $e = Find-Named-Scrolling '(?i)^RYXO AI \(when linked\)$'
  if (-not $e) { return $false }
  Beat ('  selecting the engine radio [' + $e.Name.Trim() + '] at ' + ($e.X + [int]($e.W / 2)) + ',' + ($e.Y + [int]($e.H / 2)))
  [DS]::Click($e.X + [int]($e.W / 2), $e.Y + [int]($e.H / 2))
  Start-Sleep -Seconds 3
  return $true
}

function Find-Named-Scrolling([string]$regex) {
  for ($i = 0; $i -lt 10; $i++) {
    foreach ($e in (@(Get-MainElements) | Sort-Object Y, X)) {
      if ($e.Name -and ($e.Name.Trim() -match $regex)) { return $e }
    }
    [DS]::WheelOne(512, 500, -1)
    Start-Sleep -Milliseconds 600
  }
  return $null
}

function Press-Button([string]$name) {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $false }
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      if (-not $nm -or $nm.Trim() -ne $name) { continue }
      try {
        $p = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        if ($p) { $p.Invoke(); return $true }
      } catch { }
      $b = $el.Current.BoundingRectangle
      if ($b.Width -gt 0) { [DS]::Click([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); return $true }
    }
  } catch { }
  return $false
}

function Click-Rail([string]$regex) {
  foreach ($e in (@(Get-MainElements) | Sort-Object Y, X)) {
    if ($e.Type -match 'ToggleButton|Button' -and $e.Name -and ($e.Name.Trim() -match $regex)) {
      Beat ('  clicking the rail item [' + $e.Name.Trim() + '] at ' + ($e.X + [int]($e.W / 2)) + ',' + ($e.Y + [int]($e.H / 2)))
      [DS]::Click($e.X + [int]($e.W / 2), $e.Y + [int]($e.H / 2))
      Start-Sleep -Seconds 4
      return $true
    }
  }
  return $false
}

function Set-Question([string]$text) {
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $false }
  # The field by what it is, before anything by what it says.
  $el = Field-Element
  if ($null -ne $el) {
    try {
      $v = $el.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
      if ($v) { $v.SetValue($text); return $true }
    } catch { }
    try {
      $b = $el.Current.BoundingRectangle
      if ($b.Width -gt 0) {
        [DS]::Click([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2))
        Start-Sleep -Milliseconds 400
        [System.Windows.Forms.SendKeys]::SendWait($text)
        return $true
      }
    } catch { }
  }
  for ($pass = 0; $pass -lt 10; $pass++) {
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $hit = ($nm -match '(?i)type a question') -or ($ct -match 'Edit|Document' -and $nm -match '(?i)question|ask')
      if (-not $hit) { continue }
      try {
        $v = $el.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        if ($v) { $v.SetValue($text); return $true }
      } catch { }
      $b = $el.Current.BoundingRectangle
      if ($b.Width -gt 0) {
        [DS]::Click([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2))
        Start-Sleep -Milliseconds 400
        [System.Windows.Forms.SendKeys]::SendWait($text)
        return $true
      }
    }
  } catch { }
    [DS]::WheelOne(512, 500, -1)
    Start-Sleep -Milliseconds 600
  }
  return $false
}

function Focus-App {
  # The AI is a second window on the same desktop. When it starts, it comes up on top and the app loses focus, and a
  # click into a background window only activates it: Windows does not pass that first click through. Every press in
  # this harness is a click at coordinates, so the window has to be in front and the field focused before anything is
  # typed or pressed, or the harness measures its own missed clicks instead of the app.
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { Beat '  no main window to bring to the front'; return $false }
  $ok = [DS]::SetForegroundWindow([IntPtr]$h)
  Start-Sleep -Milliseconds 400
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    $w.SetFocus()
  } catch { }
  Start-Sleep -Milliseconds 250
  Beat ('  brought the app to the front: SetForegroundWindow=' + $ok)
  return $true
}

function Text-Count([string]$text) {
  # How many elements on the page carry this exact text. The question text is the same in every state, so the count is
  # the only way to tell a question that went in from one that did not: the field holds it before the press and the
  # transcript holds it after.
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return 0 }
  $n = 0
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''
      try { $nm = $el.Current.Name } catch { }
      if ($nm -eq $text) { $n++ }
    }
  } catch { }
  return $n
}

function Field-Element {
  # The question field, found by where it sits rather than by what it says. Its name is its text when it has text and
  # its prompt when it is empty, and this app exposes it as a Text element rather than an Edit, so both name matching
  # and control type fail at exactly the moment it matters. What does not move is the row: the field is the wide
  # element to the left of the Send button, on the same line as it.
  $h = Get-MainWindowHwnd
  if ($h -eq 0) { return $null }
  $send = $null
  $cands = @()
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; $ct = ''
      try { $nm = $el.Current.Name } catch { }
      try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $b = $null
      try { $b = $el.Current.BoundingRectangle } catch { }
      if (-not $b -or $b.Width -le 0) { continue }
      if ($ct -match 'Button' -and $nm -eq 'Send' -and $null -eq $send) { $send = $b }
      if ($ct -match 'Edit' -or $ct -match 'Text') { $cands += ,@($el, $b, $nm, $ct) }
    }
  } catch { }
  if ($send) {
    $midY = $send.Y + ($send.Height / 2)
    $best = $null
    $bestGap = 999
    foreach ($c in $cands) {
      $b = $c[1]
      $mid = $b.Y + ($b.Height / 2)
      # Same line as Send, and its right edge stops at the Send button: the answer text above it runs to the card's own
      # right edge, which is past the button, so the gap between its right edge and the button's left is what tells the
      # field from the answer. The first version matched on width alone and picked the answer.
      if ([math]::Abs($mid - $midY) -gt 12) { continue }
      $gap = [math]::Abs(($b.X + $b.Width) - $send.X)
      if ($gap -gt 24) { continue }
      if ($b.Width -lt 150) { continue }
      if ($gap -lt $bestGap) { $bestGap = $gap; $best = $c[0] }
    }
    if ($null -ne $best) { return $best }
  }
  # Nothing beside a Send button: the lowest Edit control is the next best answer.
  $bestEl = $null
  $bestY = -1
  foreach ($c in $cands) {
    if ($c[3] -notmatch 'Edit') { continue }
    $y = [int]$c[1].Y
    if ($y -gt $bestY) { $bestY = $y; $bestEl = $c[0] }
  }
  return $bestEl
}

function Field-Text {
  # What the question field holds right now: its value when the field exposes one, its name otherwise.
  $el = Field-Element
  if ($null -eq $el) { return '' }
  try {
    $v = $el.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    if ($v) { return [string]$v.Current.Value }
  } catch { }
  try { return [string]$el.Current.Name } catch { }
  return ''
}

function Clear-Question {
  # Leave the field empty, so a state that failed to type does not poison every state after it.
  $el = Field-Element
  if ($null -eq $el) { return }
  try {
    $v = $el.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    if ($v) { $v.SetValue('') }
  } catch { }
}

function Ask-Once([string]$question, [string]$tag, [switch]$DumpDuring) {
  $before = @(Get-MainElements)
  $aiBefore = @($before | Where-Object { $_.Name -and ($_.Name.Trim() -eq 'RYXO AI') }).Count
  $ownBefore = @($before | Where-Object { $_.Name -and ($_.Name.Trim() -match '^Built-in') }).Count
  $script:lastAskAi = 0
  $script:lastAskBuiltin = 0
  Beat ('  typing the question: ' + $question)
  $fe = Field-Element
  $frect = 'none'
  if ($null -ne $fe) { try { $fb = $fe.Current.BoundingRectangle; $frect = [string]([int]$fb.X) + ',' + [string]([int]$fb.Y) + ' ' + [string]([int]$fb.Width) + 'x' + [string]([int]$fb.Height) } catch { } }
  Beat ('  the question field before typing holds [' + (Field-Text) + '] at ' + $frect)
  $null = Focus-App
  $carried = @(Text-Count $question)
  Beat ('  send timing: before Set-Question at ' + (Get-Date -Format 'HH:mm:ss.fff') + ', elements carrying the question ' + $carried)
  if (-not (Set-Question $question)) { Beat '  NO QUESTION FIELD: no element on this page takes a question'; Dump-Tree ($tag + '-nofield') 0; return $false }
  Beat ('  send timing: after Set-Question at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  Start-Sleep -Milliseconds 500
  $typed = @(Text-Count $question)
  $inField = Field-Text
  if ($inField -ne $question) {
    Beat ('  THE TYPING DID NOT LAND: the field holds [' + $inField + '], not the question; elements carrying it ' + $carried + ' -> ' + $typed)
    Dump-Tree ($tag + '-notyped') 0
    Clear-Question
    return $false
  }
  Beat ('  the question is in the field: elements carrying it ' + $carried + ' -> ' + $typed)
  Beat ('  send timing: before the Send press at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  $pressed = Press-Button 'Send'
  Beat ('  send timing: after the Send press at ' + (Get-Date -Format 'HH:mm:ss.fff') + ', pressed=' + $pressed)
  if (-not $pressed) {
    $s = Find-Button-Scrolling 'Send'
    if (-not $s) { Beat '  NO SEND BUTTON: nothing on this page is named Send'; Dump-Tree ($tag + '-nosendbutton') 0; return $false }
    [DS]::Click($s.X + [int]($s.W / 2), $s.Y + [int]($s.H / 2))
  }
  # The press has to show up in the transcript, or this state fails here rather than three minutes later with a verdict
  # that reads like the app did nothing. Ten seconds is generous for a local press.
  # The app clears the field at the top of its own send handler, so a field that still holds the question after the
  # press is a press that never reached the app - which is exactly what happened for three runs while the verdict
  # blamed the app for saying nothing.
  $landed = $false
  for ($i = 0; $i -lt 20; $i++) {
    Start-Sleep -Milliseconds 500
    if ((Field-Text) -ne $question) { $landed = $true; break }
  }
  if (-not $landed) {
    Beat ('  THE PRESS DID NOTHING: the field still holds the question after 10 s; elements carrying it are still ' + @(Text-Count $question))
    Dump-Tree ($tag + '-nopress') 0
    return $false
  }
  Beat ('  the app took the question: the field now holds [' + (Field-Text) + '], elements carrying it ' + @(Text-Count $question))
  # Two thread dumps of both apps during the wait, 60 s apart: one shows where a thread sits, two tell a parked thread
  # from a spinning one. The Desktop's ask thread is the one that matters, so its frame chain is taken whole (-l prints
  # the locks and what owns them), and the AI's accept loop is taken at the same moment to say whether it is sitting in
  # accept() while the Desktop sits in read().
  if ($DumpDuring) {
    # Three seconds after the send: the ask thread has not had time to disappear yet, so a dump here catches it in
    # flight. If it is already gone at three seconds, it ends fast and the exception is the answer.
    Start-Sleep -Seconds 3
    Dump-Tree $tag 1
    Dump-Threads $tag 1
    Start-Sleep -Seconds 60
    Dump-Tree $tag 2
    Dump-Threads $tag 2
  }
  $waited = 0
  while ($waited -lt $AnswerSeconds) {
    Start-Sleep -Seconds 5
    $waited = $waited + 5
    $els = @(Get-MainElements)
    $ai = @($els | Where-Object { $_.Name -and ($_.Name.Trim() -eq 'RYXO AI') })
    $builtin = @($els | Where-Object { $_.Name -and ($_.Name.Trim() -match '^Built-in') })
    if ($ai.Count -gt $aiBefore -or $builtin.Count -gt $ownBefore) { break }
  }
  $els = @(Get-MainElements)
  $who = @($els | Where-Object { $_.Name -and ($_.Name.Trim() -eq 'RYXO AI') }).Count
  $own = @($els | Where-Object { $_.Name -and ($_.Name.Trim() -match '^Built-in') }).Count
  $script:lastAskAi = $who - $aiBefore
  $script:lastAskBuiltin = $own - $ownBefore
  Beat ('  ' + $tag + ': new bubbles naming RYXO AI ' + $script:lastAskAi + ', new bubbles naming a built-in engine ' + $script:lastAskBuiltin + ', after ' + $waited + ' s (was ' + $aiBefore + '/' + $ownBefore + ', now ' + $who + '/' + $own + ')')
  foreach ($e in @($els | Where-Object { $_.Name -and ($_.Name.Trim() -match '^(RYXO AI|Built-in)') } | Sort-Object Y, X)) {
    Beat ('    engine label [' + $e.Name.Trim() + '] at y=' + $e.Y)
  }
  $texts = @($els | Where-Object { $_.Name -and ($_.Name.Trim().Length -gt 12) -and ($_.Name -notmatch '^(RYXO AI|Built-in)') } | Sort-Object Y, X)
  $shown = 0
  foreach ($t in $texts) {
    if ($shown -ge 8) { break }
    Beat ('    page text: [' + ($t.Name.Trim() -replace "`n", ' / ') + ']')
    $shown++
  }
  Dump-Tree $tag 0
  Shot ('pair-' + $tag + '.png')
  return $true
}

function Ai-Log-File {
  $f = @(Get-ChildItem -Path $env:APPDATA -Recurse -Filter 'ryxo-ai.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  if ($f.Count -gt 0) { return $f[0].FullName }
  return ''
}

function Save-Ai-Log([string]$tag) {
  $f = Ai-Log-File
  if (-not $f) { Beat ('  no ryxo-ai.log under ' + $env:APPDATA + ' yet'); return '' }
  $copy = Join-Path $OutDir ('ryxo-ai-' + $tag + '.log')
  Copy-Item $f $copy -Force
  Beat ('  the AI log (' + $f + ') copied to ' + $copy + ', ' + (Get-Item $copy).Length + ' bytes')
  return $f
}

function Show-Ai-Log([string]$tag, [int]$tail) {
  $f = Save-Ai-Log $tag
  if (-not $f) { return }
  $clean = ([string](Get-Content $f -Raw)) -replace "$([char]27)\[[0-9;]*[A-Za-z]", ''
  $lines = @($clean -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
  $start = $lines.Count - $tail
  if ($start -lt 0) { $start = 0 }
  Beat ('  the AI log, last ' + ($lines.Count - $start) + ' of ' + $lines.Count + ' lines:')
  for ($i = $start; $i -lt $lines.Count; $i++) { Beat ('    ' + $lines[$i]) }
}

function Ai-Link-Lines([string]$pattern) {
  $f = Ai-Log-File
  if (-not $f) { return @() }
  return @(Get-Content $f -ErrorAction SilentlyContinue | Where-Object { $_ -match $pattern })
}

function Ai-Frames {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $out = @()
  foreach ($proc in (Ai-Pids)) {
    $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $proc)
    $out += @($root.FindAll([System.Windows.Automation.TreeScope]::Children, $c))
  }
  return $out
}

function Ai-Window {
  $best = $null; $bestArea = 0
  foreach ($w in (Ai-Frames)) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match '(?i)RYXO AI') { $best = $w; $bestArea = $area }
  }
  return $best
}

function Ai-Find([string]$pattern) {
  $w = Ai-Window
  if (-not $w) { return $null }
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; $t = ''
    try { $n = $e.Current.Name } catch { }
    try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and ($n -match $pattern) -and (($t -replace 'ControlType\.', '') -match 'Button')) { return $e }
  }
  return $null
}

# The wizard's buttons answer to the keyboard, which is how the runs that installed this model before pressed them.
function Ai-Press([string]$pattern, [string]$label) {
  $e = Ai-Find $pattern
  if (-not $e) { Beat ('  the AI page has no button matching [' + $pattern + ']'); return $false }
  try { $e.SetFocus() } catch { }
  Start-Sleep -Milliseconds 400
  [System.Windows.Forms.SendKeys]::SendWait(' ')
  Start-Sleep -Milliseconds 400
  [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
  Start-Sleep -Seconds 2
  Beat ('  pressed [' + $label + '] on the AI')
  return $true
}

function Ai-Page-Text {
  $w = Ai-Window
  if (-not $w) { return '' }
  $parts = @()
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    try { if ($e.Current.Name) { $parts += $e.Current.Name } } catch { }
  }
  return ($parts -join ' || ')
}

# The model is not in the AI package: the AI's own setup downloads it. The Infinity core is 6.86 GB, of which 6.25 GB is
# two shards of Qwen2.5-7B-Instruct, and this is the sequence the 13 December runs used, unchanged in order: Get started,
# Next, Install, wait for the tally, Start chatting, then wait for the engine's own "is loaded and answering" line.
function Install-Ai-Model {
  Beat 'MODEL: the AI setup, Install once, so a model is on disk (the Infinity core is 6.86 GB)'
  if (-not (Ai-Window)) { Beat '  HARNESS FAULT: no AI window, so the setup cannot be driven'; return $false }
  $null = Ai-Press '(?i)^get started$' 'Get started'
  Start-Sleep -Seconds 10
  $null = Ai-Press '(?i)^next$' 'Next'
  Start-Sleep -Seconds 10
  if (-not (Ai-Find '(?i)^install$')) {
    Beat '  there is no Install button on the setup page; the page says: ' + (Ai-Page-Text)
    return $false
  }
  $null = Ai-Press '(?i)^install$' 'Install'
  $prev = ''; $t = 0; $quiet = 0; $done = $false
  while ($t -lt 1800) {
    Start-Sleep -Seconds 30; $t = $t + 30
    $now = Ai-Page-Text
    if ($now -ne $prev) { Beat ('  at ' + $t + ' s: ' + $now); $prev = $now; $quiet = 0 } else { $quiet++ }
    $tally = ($now -match '(?i)[0-9]+ installed, [0-9]+ already there')
    $noInstall = -not [bool](Ai-Find '(?i)^install$')
    if ($tally -and ($now -notmatch '(?i)gb of') -and ($quiet -ge 2)) { Beat '  the setup reports a tally, so the install is done'; $done = $true; break }
    if ($noInstall -and ($now -notmatch '(?i)gb of') -and ($quiet -ge 2)) { Beat '  the Install button is gone and the page has settled, so the install is done'; $done = $true; break }
  }
  $m = [regex]::Match((Ai-Page-Text), '[0-9]+ installed, [0-9]+ already there, [0-9]+ declined, [0-9]+ failed')
  Beat ('  install tally: ' + $(if ($m.Success) { $m.Value } else { '(none read)' }))
  $null = Ai-Press '(?i)^start chatting$' 'Start chatting'
  $loaded = ''
  $t = 0
  while ($t -lt 300 -and -not $loaded) {
    Start-Sleep -Seconds 5; $t = $t + 5
    foreach ($l in @(Ai-Link-Lines '(?i)is loaded and answering')) { $loaded = $l }
  }
  if ($loaded) { Beat ('  the AI engine came up: ' + $loaded) }
  else {
    Beat '  NO "is loaded and answering" LINE: the model did not come up in 300 s'
    Show-Ai-Log 'model-failed' 40
    Shot 'ai-model-not-loaded.png'
  }
  $state = Join-Path $env:APPDATA 'RYXO AI\models\.state.json'
  if (Test-Path $state) { Beat ('  the active model file: ' + ((Get-Content $state -Raw) -replace '\s+', ' ')) }
  return ($done -and [bool]$loaded)
}

function Port-Open([int]$port) {
  $c = New-Object System.Net.Sockets.TcpClient
  try {
    $t = $c.BeginConnect('127.0.0.1', $port, $null, $null)
    if (-not $t.AsyncWaitHandle.WaitOne(1500)) { return $false }
    $c.EndConnect($t)
    return $true
  } catch { return $false } finally { $c.Close() }
}

function Start-App {
  # The launcher starts javaw.exe, which has no console, so an uncaught Throwable inside a JavaFX callback is printed by
  # the thread's default handler to a stderr that goes nowhere. Two things here keep it:
  #   - the runtime is started with its two streams redirected to files, without a window style, so the app still opens
  #     its own window (a hidden start is what once made the app open no window at all),
  #   - and JAVA_TOOL_OPTIONS carries the JVM's own unified log for exceptions into a file with a millisecond timestamp
  #     on every line, which is where a thrown exception is written before any handler sees it.
  $javaw = Join-Path $appDir 'runtime\bin\javaw.exe'
  if (-not (Test-Path $javaw)) { throw ('the install produced no runtime at ' + $javaw + ', so the app cannot be started') }
  $out = Join-Path $OutDir 'app-stdout.txt'
  $err = Join-Path $OutDir 'app-stderr.txt'
  $before = $env:JAVA_TOOL_OPTIONS
  $env:JAVA_TOOL_OPTIONS = '-Xlog:exceptions=info:file=ryxo-jvm.log:time,uptime,level,tags'
  Beat ('  starting the app: ' + $javaw + ' -cp lib\* com.dsx.ui.Main --nav=assistant; stdout and stderr to evidence, JVM exceptions to ryxo-jvm.log')
  Start-Process -FilePath $javaw -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', (Join-Path $appDir 'lib\*'), 'com.dsx.ui.Main', '--nav=assistant') -WorkingDirectory $appDir -RedirectStandardOutput $out -RedirectStandardError $err | Out-Null
  $env:JAVA_TOOL_OPTIONS = $before
}

function Collect-App-Output {
  # Everything the app wrote outside its own log: the two redirected streams, and the JVM's exception log from the
  # app's folder. Each is copied into the evidence with its size, so a run that failed still carries the lines.
  foreach ($pair in @(@('app-stdout.txt', (Join-Path $OutDir 'app-stdout.txt')), @('app-stderr.txt', (Join-Path $OutDir 'app-stderr.txt')), @('ryxo-jvm.log', (Join-Path $appDir 'ryxo-jvm.log')))) {
    $name = $pair[0]
    $path = $pair[1]
    if (Test-Path $path) {
      $size = (Get-Item $path).Length
      Beat ('  the app output ' + $name + ': ' + $size + ' bytes')
      if ($name -eq 'ryxo-jvm.log') { Copy-Item $path (Join-Path $OutDir 'app-jvm-exceptions.log') -Force }
      foreach ($l in @(Get-Content $path -ErrorAction SilentlyContinue | Select-Object -Last 25)) { Beat ('    [' + $name + '] ' + $l) }
    } else {
      Beat ('  the app output ' + $name + ' was never written')
    }
  }
}

function Find-Dump-Tool {
  # The packages carry jlink-trimmed runtimes with no jcmd and no jstack: checked, neither exists in the zip. So the
  # dump comes from the runner's own JDK.
  #
  # The answer is cached in the script scope and looked up once, early, before any state runs: the first version of
  # this scanned C:\Program Files recursively inside the dump call, which put the "3 second" dump four and a half
  # minutes late and made a late dump look like evidence. A diagnostic step that arrives late is worse than none.
  if ($null -ne $script:dumpTool) { return $script:dumpTool }
  $cands = @()
  foreach ($v in @('JAVA_HOME_17_X64', 'JAVA_HOME_21_X64', 'JAVA_HOME_11_X64', 'JAVA_HOME')) {
    $h = [Environment]::GetEnvironmentVariable($v)
    if ($h) { $cands += (Join-Path $h 'bin\jcmd.exe') }
  }
  $cands += @(Get-ChildItem -Path 'C:\hostedtoolcache\windows\Java' -Recurse -Filter 'jcmd.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName })
  $script:dumpTool = ''
  foreach ($c in $cands) { if ($c -and (Test-Path $c)) { $script:dumpTool = $c; break } }
  return $script:dumpTool
}

function Dump-Tree([string]$tag, [int]$round) {
  # The page as it stands at this instant, written whole: every element's control type, name (empty names included),
  # enabled state, position, and for a radio button whether it is the selected one. Two questions ride on this.
  # Which engine is selected when the question goes in: if a restart re-renders the page and the radio falls back to
  # built-in, the ask is going nowhere for a reason nobody has looked at yet. And whether an answer bubble exists with
  # no text in it, which the named-bubble count cannot see: a bubble added and never filled is a different defect from
  # an ask that never came back.
  $h = Get-MainWindowHwnd
  $path = Join-Path $OutDir ('tree-' + $tag + '-' + $round + '.txt')
  if ($h -eq 0) { Beat ('  tree ' + $tag + ' ' + $round + ': no main window to read'); return }
  $lines = New-Object System.Collections.Generic.List[string]
  $selected = ''
  $emptyBubbles = 0
  $fieldState = ''
  $sendState = ''
  try {
    $w = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$h)
    foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $nm = ''; try { $nm = $el.Current.Name } catch { }
      $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
      $en = ''; try { $en = $el.Current.IsEnabled } catch { }
      $off = ''; try { $off = $el.Current.IsOffscreen } catch { }
      $b = $null; try { $b = $el.Current.BoundingRectangle } catch { }
      $rect = ''
      if ($b) { $rect = [string]([int]$b.X) + ',' + [string]([int]$b.Y) + ',' + [string]([int]$b.Width) + ',' + [string]([int]$b.Height) }
      $sel = ''
      try {
        $sp = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
        if ($sp) { $sel = [string]$sp.Current.IsSelected }
      } catch { }
      $lines.Add(($ct + ' | name=' + $nm + ' | enabled=' + $en + ' | offscreen=' + $off + ' | rect=' + $rect + ' | selected=' + $sel))
      if ($ct -match 'RadioButton' -and $sel -eq 'True') { $selected = $nm }
      if ($ct -match 'Text' -and $nm -eq '' -and $off -ne 'True') { $emptyBubbles++ }
      if ($nm -match '(?i)^type a question') { $fieldState = [string]$en }
      if ($ct -match 'Button' -and $nm -eq 'Send') { $sendState = [string]$en }
    }
  } catch { }
  $lines | Out-File -FilePath $path -Encoding utf8
  Beat ('  tree ' + $tag + ' ' + $round + ': ' + $lines.Count + ' elements, engine radio selected [' + $selected + '], question field enabled=' + $fieldState + ', Send enabled=' + $sendState + ', empty text elements ' + $emptyBubbles + ' in ' + (Split-Path $path -Leaf))
}

function Dump-Threads([string]$tag, [int]$round) {
  $tool = Find-Dump-Tool
  if (-not $tool) {
    Beat ('  thread dump ' + $tag + ' ' + $round + ': no jcmd.exe on this runner, so no dump was taken')
    return
  }
  $desk = App-Pids
  $ai = Ai-Pids
  Beat ('  thread dump ' + $tag + ' ' + $round + ': ' + $tool + '; Desktop pids [' + ($desk -join ',') + '], AI pids [' + ($ai -join ',') + ']')
  Dump-Pids $tag $round 'desktop' $desk
  Dump-Pids $tag $round 'ai' $ai
}

function Dump-Pids([string]$tag, [int]$round, [string]$label, $pids) {
  $tool = Find-Dump-Tool
  if (-not $pids -or $pids.Count -eq 0) { Beat ('    no ' + $label + ' process to dump'); return }
  foreach ($p in $pids) {
    $out = Join-Path $OutDir ('thread-' + $label + '-' + $round + '-' + $p + '.txt')
    $err = Join-Path $OutDir ('thread-' + $label + '-' + $round + '-' + $p + '-err.txt')
    $proc = Start-Process -FilePath $tool -ArgumentList @([string]$p, 'Thread.print', '-l') -NoNewWindow -Wait -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $size = 0
    if (Test-Path $out) { $size = (Get-Item $out).Length }
    Beat ('    ' + $label + ' pid ' + $p + ': jcmd exited ' + $proc.ExitCode + ', ' + $size + ' bytes in ' + (Split-Path $out -Leaf))
    if (Test-Path $err) { foreach ($l in @(Get-Content $err | Select-Object -First 3)) { Beat ('      stderr: ' + $l) } }
  }
}

function Start-Ai([string]$tag) {
  $exe = Join-Path $AiRoot 'runtime\bin\javaw.exe'
  if (-not (Test-Path $exe)) { throw ('the AI package has no runtime at ' + $exe + ', so it cannot be started') }
  $jar = Join-Path $AiRoot 'ryxo-ai.jar'
  if (-not (Test-Path $jar)) { throw ('the AI package has no rxo-ai.jar at ' + $jar) }
  Beat ('  starting the AI: ' + $exe + ' -cp rxo-ai.jar;lib/* com.ryxo.ai.ui.Launcher in ' + $AiRoot)
  # A socket that accepts a connection is not an AI that is ready: a killed process's listening socket can still accept
  # for a moment, and a fresh one has not bound yet. The AI writes its own "listening for RYXO Desktop" line when it is
  # up, so this waits for a NEW line of its own and the port, never the port alone.
  $listensBefore = @(Ai-Link-Lines '(?i)listening for RYXO Desktop').Count
  Start-Process -FilePath $exe -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', 'ryxo-ai.jar;lib/*', 'com.ryxo.ai.ui.Launcher') -WorkingDirectory $AiRoot | Out-Null
  $waited = 0
  while ($waited -lt $AiStartSeconds) {
    Start-Sleep -Seconds 3
    $waited = $waited + 3
    $listens = @(Ai-Link-Lines '(?i)listening for RYXO Desktop').Count
    if ((Port-Open $linkPort) -and ($listens -gt $listensBefore)) {
      Beat ('  the AI is listening on 127.0.0.1:' + $linkPort + ' after ' + $waited + ' s (' + $tag + ')')
      Start-Sleep -Seconds 3
      Show-Ai-Log $tag 12
      return $true
    }
  }
  Beat ('  THE AI DID NOT COME UP in ' + $AiStartSeconds + ' s: 127.0.0.1:' + $linkPort + ' never accepted a connection')
  Beat ('  AI processes: [' + ((Ai-Pids) -join ',') + ']')
  Show-Ai-Log ($tag + '-failed') 60
  Shot ('ai-did-not-start-' + $tag + '.png')
  throw ('RYXO AI did not listen on 127.0.0.1:' + $linkPort + ' within ' + $AiStartSeconds + ' s. Its own log is above and is saved in ' + $OutDir)
}

function Stop-Ai([string]$tag) {
  $pids = Ai-Pids
  Beat ('  stopping the AI: processes [' + ($pids -join ',') + ']')
  foreach ($p in $pids) { & taskkill /f /pid $p 2>&1 | Out-Null }
  $waited = 0
  while ($waited -lt 60) {
    Start-Sleep -Seconds 2
    $waited = $waited + 2
    if (-not (Port-Open $linkPort)) { Beat ('  the AI is gone: 127.0.0.1:' + $linkPort + ' refuses after ' + $waited + ' s'); return $true }
  }
  Beat ('  THE AI IS STILL LISTENING on 127.0.0.1:' + $linkPort + ' after 60 s, so state 3 cannot be measured')
  return $false
}

function App-Errors {
  return @(Get-MainElements | Where-Object { $_.Type -match 'Window' -and $_.Name -and ($_.Name -match '(?i)error|failed|problem|cannot|could not') })
}

# ---------------------------------------------------------------- the run

Beat ('the Desktop package: ' + $Root)
Beat ('the AI package:      ' + $AiRoot)
Beat ('edition: ' + $Edition + '; screen ' + [DS]::Screen())

$setup = Join-Path $Root 'Setup.cmd'
if (-not (Test-Path $setup)) { throw ('no Setup.cmd in the Desktop package at ' + $setup) }
$io = Join-Path $env:RUNNER_TEMP 'pair-setup-out.txt'
$ie = Join-Path $env:RUNNER_TEMP 'pair-setup-err.txt'
Beat ('installing the Desktop: Setup.cmd /install ' + $Edition + ' /quiet')
$sp = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install ' + $Edition + ' /quiet')) -WorkingDirectory $Root -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
$waited = 0
while ((-not $sp.HasExited) -and ($waited -lt 300)) { Start-Sleep -Seconds 5; $waited = $waited + 5 }
Beat ('  Setup.cmd exited ' + $sp.ExitCode + ' after ' + $waited + ' s')
if (Test-Path $io) { foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 40)) { Beat ('    [setup] ' + $l) } }
if (Test-Path $ie) { foreach ($l in @(Get-Content $ie -ErrorAction SilentlyContinue | Select-Object -Last 20)) { Beat ('    [setup err] ' + $l) } }
$cmd = Join-Path $appDir 'Ryxo.cmd'
if (-not (Test-Path $cmd)) { throw ('the install produced no launcher at ' + $cmd + ', so the four states cannot be measured') }
$edf = Join-Path $appDir 'installed-edition.txt'
if (Test-Path $edf) { Beat ('  installed-edition.txt says [' + ((@(Get-Content $edf)) -join ' ') + ']') }

# State 1: both apps up, the Desktop pairs.
$script:dumpTool = $null
Beat ('the dump tool, looked up once before any state runs: [' + (Find-Dump-Tool) + ']')

Beat 'STATE 1: start the AI, start the Desktop, press Connect, and read what each side says'
$null = Start-Ai 'state1'
$modelUp = $false
if ($SkipModel) { Beat 'MODEL: skipped on request, so the AI will answer with its own "No model is active" line and the transport is what this run proves' }
else { $modelUp = Install-Ai-Model }
Beat ('MODEL: a model is active in the AI: ' + $modelUp + ' (a false here means state 2 can only fail, and its line will say why)')
$null = Start-App
$aw = 0; $t = 0
while ($t -lt 90 -and $aw -eq 0) { Start-Sleep -Seconds 2; $t = $t + 2; $aw = Get-MainWindowHwnd }
if ($aw -eq 0) { Shot 'desktop-never-opened.png'; throw 'the Desktop window never appeared, so nothing about the link can be measured' }
Beat ('  the Desktop window is up after ' + $t + ' s; pid(s) [' + ((App-Pids) -join ',') + ']')
Start-Sleep -Seconds 10
$connect = Find-Button-Scrolling 'Connect'
if ($connect) {
  Beat ('  pressing Connect at ' + ($connect.X + [int]($connect.W / 2)) + ',' + ($connect.Y + [int]($connect.H / 2)))
  if (-not (Press-Button 'Connect')) { throw 'the Connect button was found and could not be pressed' }
  Start-Sleep -Seconds 8
  $null = Dump-Names 'the assistant page after Connect'
  Shot 'state1-after-connect.png'
} else {
  # AssistantView shows Connect only when the remembered link state is exactly "disconnected": disconnect is visible
  # when the link is empty (linked), and connect only after the person pressed Disconnect. So on a machine where both
  # apps are installed with the same code the desktop comes up already linked, and the pair happens on the first
  # question rather than on a press. That is a reading, not a failure, and it is recorded as one.
  $names = @(Get-MainElements | Where-Object { $_.Type -match 'Button|ToggleButton' } | ForEach-Object { $_.Name.Trim() } | Where-Object { $_ } | Sort-Object -Unique)
  Beat ('  the rail and page buttons: [' + ($names -join '] [') + ']')
  $disc = Find-Button-Scrolling 'Disconnect'
  if (-not $disc) { $null = Dump-Names 'the page it is on'; Shot 'no-connect-button.png'; throw 'the assistant page has neither Connect nor Disconnect, so the link state cannot be read' }
  Beat '  the page shows Disconnect and not Connect, so this desktop is already linked: AssistantView shows Connect only after a manual Disconnect. Nothing is pressed here; the pair is expected on the first question.'
  $null = Dump-Names 'the assistant page, already linked'
  Shot 'state1-already-linked.png'
}
$paired = @(Ai-Link-Lines '(?i)paired with RYXO Desktop')
$refused = @(Ai-Link-Lines '(?i)pair refused')
Beat ('  the AI log: pair accepted lines ' + $paired.Count + ', pair refused lines ' + $refused.Count)
foreach ($l in ($paired | Select-Object -Last 3)) { Beat ('    AI: ' + $l) }
foreach ($l in ($refused | Select-Object -Last 3)) { Beat ('    AI: ' + $l) }
Show-Ai-Log 'state1' 20

# State 2: ask, and the AI answers from its own engine.
Beat 'STATE 2: ask a question and read who answered'
if (-not (Select-Link-Mode)) { Beat '  the Engine radio named RYXO AI (when linked) was not found, so every answer will come from the built-in engine and the AI will never be dialled' }
$null = Dump-Names 'the assistant page after choosing the engine'
$null = Ask-Once 'What is this desktop for?' 'state2'
$s2Ai = $script:lastAskAi
$s2Builtin = $script:lastAskBuiltin
Show-Ai-Log 'state2' 25
$answered = @(Ai-Link-Lines '(?i)ask .* answered by ')
$askedLines = @(Ai-Link-Lines '(?i)ask .* from RYXO Desktop')
$paired = @(Ai-Link-Lines '(?i)paired with RYXO Desktop')
$refused = @(Ai-Link-Lines '(?i)pair refused')
Beat ('  the AI log: ask lines ' + $askedLines.Count + ', answered lines ' + $answered.Count + ', pair accepted lines ' + $paired.Count + ', pair refused lines ' + $refused.Count)
foreach ($l in ($answered | Select-Object -Last 3)) { Beat ('    AI: ' + $l) }
foreach ($l in ($paired | Select-Object -Last 3)) { Beat ('    AI: ' + $l) }

# State 3: the AI is closed, the Desktop asks, and it steps down.
Beat 'STATE 3: close the AI, ask again, and read the step-down'
$boxes = @()
$stepDown = $false
if (-not (Stop-Ai 'state3')) { Beat '  state 3 cannot be measured: the AI would not stop' }
else {
  $null = Ask-Once 'What is this desktop for?' 'state3'
  $stepDown = ($script:lastAskBuiltin -ge 1)
  $s3Builtin = $script:lastAskBuiltin
  $boxes = @(App-Errors)
  Beat ('  error boxes on the page after the step-down: ' + $boxes.Count)
  foreach ($b in $boxes) { Beat ('    BOX [' + $b.Name + ']') }
  Show-Ai-Log 'state3' 6
}

# State 4: the AI comes back and the Desktop reconnects without a second Connect press.
Beat 'STATE 4: start the AI again and ask once more, pressing nothing'
$null = Start-Ai 'state4'
$before = @(Ai-Link-Lines '(?i)paired with RYXO Desktop').Count
$answeredBefore = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
$null = Ask-Once 'What is this desktop for?' 'state4' -DumpDuring
$s4Ai = $script:lastAskAi
Show-Ai-Log 'state4' 25
$after = @(Ai-Link-Lines '(?i)paired with RYXO Desktop').Count
$answeredAfter = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
Beat ('  the AI log: pair accepted lines before state 4 ' + $before + ', after ' + $after + '; answered lines ' + $answeredBefore + ' -> ' + $answeredAfter)
Beat ('  a pair line appearing here is the Desktop asking again on its own, because nothing pressed Connect a second time')

# State 5: the pressed path. Disconnect makes Connect appear, and Connect re-enables this desktop's use of the
# link: the next ask is answered by RYXO AI. Connect never pairs with the AI app, so no pair line is expected here.
Beat 'STATE 5: press Disconnect, then Connect, and read the next ask answered by RYXO AI'
$pairsBefore5 = @(Ai-Link-Lines '(?i)paired with RYXO Desktop').Count
$pairsAfter5 = $pairsBefore5
$answeredBefore5 = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
$answeredAfter5 = $answeredBefore5
$s5Ai = 0
$refusedBefore5 = @(Ai-Link-Lines '(?i)pair refused').Count
$refusedAfter5 = $refusedBefore5
$disc = Find-Button-Scrolling 'Disconnect'
if (-not $disc) { Beat '  no Disconnect button, so the pressed path cannot be measured on this build'; $s5 = $false }
else {
  Beat ('  pressing Disconnect at ' + ($disc.X + [int]($disc.W / 2)) + ',' + ($disc.Y + [int]($disc.H / 2)))
  $null = Press-Button 'Disconnect'
  Start-Sleep -Seconds 5
  Dump-Tree 'state5-after-disconnect' 0
  $names = @(Get-MainElements | Where-Object { $_.Type -match 'Button|ToggleButton' } | ForEach-Object { $_.Name.Trim() } | Where-Object { $_ } | Sort-Object -Unique)
  Beat ('  the buttons after Disconnect: [' + ($names -join '] [') + ']')
  $con = Find-Button-Scrolling 'Connect'
  if (-not $con) { Beat '  Connect did not appear after Disconnect, which is the recovery path itself failing'; $s5 = $false }
  else {
    Beat ('  pressing Connect at ' + ($con.X + [int]($con.W / 2)) + ',' + ($con.Y + [int]($con.H / 2)))
    $null = Press-Button 'Connect'
    Dump-Tree 'state5-after-connect' 0
    $null = Dump-Names 'the assistant page after the pressed Connect'
    Shot 'state5-after-connect-pressed.png'
    # Connect flips this desktop's own link setting and touches nothing in the AI app, so the pressed path is
    # measured the way the linked path is: by the ask the desktop is allowed to make again.
    $null = Ask-Once 'What is this desktop for?' 'state5'
    $s5Ai = $script:lastAskAi
    $answeredAfter5 = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
    $pairsAfter5 = @(Ai-Link-Lines '(?i)paired with RYXO Desktop').Count
    $refusedAfter5 = @(Ai-Link-Lines '(?i)pair refused').Count
    Beat ('  the AI log: answered lines ' + $answeredBefore5 + ' -> ' + $answeredAfter5 + ', pair lines ' + $pairsBefore5 + ' -> ' + $pairsAfter5 + ', refused lines ' + $refusedBefore5 + ' -> ' + $refusedAfter5)
    foreach ($l in (@(Ai-Link-Lines '(?i)paired with RYXO Desktop') | Select-Object -Last 2)) { Beat ('    AI: ' + $l) }
    foreach ($l in (@(Ai-Link-Lines '(?i)pair refused') | Select-Object -Last 2)) { Beat ('    AI: ' + $l) }
    Show-Ai-Log 'state5' 20
    $s5 = ($answeredAfter5 -gt $answeredBefore5) -and ($s5Ai -ge 1) -and ($refusedAfter5 -eq $refusedBefore5)
  }
}

# State 6: after the pressed pair, the step-down and the return with nothing pressed.
Beat 'STATE 6: close the AI and ask, then reopen it and ask, pressing nothing'
$s6 = $false
if (-not (Stop-Ai 'state6')) { Beat '  state 6 cannot be measured: the AI would not stop' }
else {
  $null = Ask-Once 'What is this desktop for?' 'state6-down'
  $downOk = ($script:lastAskBuiltin -ge 1)
  $boxes6 = @(App-Errors)
  Beat ('  step-down: new built-in bubbles ' + $script:lastAskBuiltin + ', error boxes ' + $boxes6.Count)
  foreach ($b in $boxes6) { Beat ('    BOX [' + $b.Name + ']') }
  $null = Start-Ai 'state6'
  $answeredBefore6 = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
$answeredAfter6 = $answeredBefore6
  $null = Ask-Once 'What is this desktop for?' 'state6-back'
  Show-Ai-Log 'state6' 20
  $answeredAfter6 = @(Ai-Link-Lines '(?i)ask .* answered by ').Count
  $s6Ai = $script:lastAskAi
  Beat ('  the AI log: answered lines ' + $answeredBefore6 + ' -> ' + $answeredAfter6 + '; nothing was pressed between them')
  $s6 = $downOk -and ($boxes6.Count -eq 0) -and ($answeredAfter6 -gt $answeredBefore6) -and ($script:lastAskAi -ge 1)
}

# ---------------------------------------------------------------- the verdict

$s1 = ($paired.Count -ge 1) -and ($refused.Count -eq 0)
$s2 = ($answered.Count -ge 1) -and ($s2Ai -ge 1)
$s3 = $stepDown -and ($boxes.Count -eq 0)
if (-not $s3Builtin) { $s3Builtin = 0 }
$s4 = ($answeredAfter -gt $answeredBefore) -and ($s4Ai -ge 1)

Collect-App-Output

Beat 'VERDICT'
Beat ('  state 1 pair accepted by the AI:            ' + $s1 + ' (pair lines ' + $paired.Count + ', refusals ' + $refused.Count + ')')
Beat ('  state 2 the AI answered from its engine:    ' + $s2 + ' (answered lines ' + $answered.Count + ', new RYXO AI bubbles on that ask ' + $s2Ai + ')')
Beat ('  state 3 step-down with no error box:        ' + $s3 + ' (new built-in bubbles on that ask ' + $s3Builtin + ', error boxes ' + $boxes.Count + ')')
Beat ('  state 4 reconnected with no second Connect: ' + $s4 + ' (answered lines ' + $answeredBefore + ' -> ' + $answeredAfter + ', new RYXO AI bubbles on that ask ' + $s4Ai + ')')
Beat ('  state 5 pressed Disconnect then Connect:     ' + $s5 + ' (answered lines ' + $answeredBefore5 + ' -> ' + $answeredAfter5 + ', new RYXO AI bubbles on that ask ' + $s5Ai + ', refusals ' + $refusedBefore5 + ' -> ' + $refusedAfter5 + ')')
Beat ('  state 6 step-down then return, nothing pressed: ' + $s6 + ' (built-in bubbles on that ask ' + $s3Builtin + ', answered lines ' + $answeredBefore6 + ' -> ' + $answeredAfter6 + ')')
Beat '  the linked path is states 1-4; the pressed path is states 5-6'
Shot 'pair-final.png'
$aiLogFinal = Save-Ai-Log 'final'
$appLogCopy = ''
if (Test-Path $appLog) {
  $appLogCopy = Join-Path $OutDir 'ryxo-desktop.log'
  Copy-Item $appLog $appLogCopy -Force
  Beat ('  the Desktop log copied to ' + $appLogCopy)
  Beat '  the Desktop log, the lines about the link and the engines:'
  foreach ($pat in @('linked', 'RYXO AI', 'fallback', 'engine', 'link')) {
    foreach ($l in @(Get-Content $appLog -ErrorAction SilentlyContinue | Where-Object { $_ -like ('*' + $pat + '*') } | Select-Object -Last 6)) { Beat ('    [' + $pat + '] ' + $l) }
  }
}

foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }
foreach ($pp in (Ai-Pids)) { & taskkill /f /pid $pp 2>&1 | Out-Null }

if ($s1 -and $s2 -and $s3 -and $s4 -and $s5 -and $s6) { Beat 'PAIR PROOF: all six states held'; exit 0 }
Beat 'PAIR PROOF: at least one state failed, and the lines above are why'
exit 1
