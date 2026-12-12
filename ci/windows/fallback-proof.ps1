<#
The Desktop-to-AI fallback, for real, on one clean Windows machine:
  A install Desktop Infinity, unpack RYXO AI 11.11 beside it, start Desktop only
  B ask the assistant a question with RYXO AI not running: which engine answers (log + screenshot)
  C read the Settings page: engine choice, connection status, disconnect
  D start RYXO AI, link it the way a user would, ask again, read what Desktop says
  E close RYXO AI, ask again: does Desktop step back by itself, say so, or fail
Nothing is called a pass because a page opened. Every reading is the app's own text or log line, with a screenshot.
#>
param(
  [string]$DeskUrl = '', [string]$DeskSha = '', [string]$AiUrl = '', [string]$AiSha = '',
  [string]$Question = 'What is two plus two?',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-fallback.txt'
$Rec = Join-Path $OutDir 'fallback-record.txt'
function Beat([string]$m) { $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m; Add-Content $Hb $line; Write-Host $line }
function Rec([string]$m) { Add-Content $Rec $m }
trap {
  $e = $_.Exception
  Beat ('HARNESS FAULT: ' + $e.GetType().FullName + ': ' + $e.Message)
  Beat ('  at: ' + $_.InvocationInfo.PositionMessage)
  Beat ('  stack: ' + ($_.ScriptStackTrace -replace "`r?`n", ' | '))
  exit 1
}
function Get-Pkg([string]$urls, [string]$sha, [string]$dest) {
  $reasons = @()
  foreach ($u in ($urls -split ';')) {
    $u = $u.Trim(); if (-not $u) { continue }
    foreach ($hdr in @(@{}, @{ 'Accept' = 'application/octet-stream' })) {
      try {
        if ($hdr.Count) { Invoke-WebRequest -Uri $u -OutFile $dest -UseBasicParsing -TimeoutSec 1800 -Headers $hdr }
        else { Invoke-WebRequest -Uri $u -OutFile $dest -UseBasicParsing -TimeoutSec 1800 }
      } catch { $reasons += ($u + ' [' + ($hdr['Accept']) + '] threw: ' + $_.Exception.Message); continue }
      $len = (Get-Item $dest).Length
      $h = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
      if ($h -eq ([string]$sha).Trim().ToLower()) { Beat ('  fetched ' + $len + ' bytes from ' + $u + ', sha256 matches'); return $true }
      $reasons += ($u + ' [' + ($hdr['Accept']) + '] gave ' + $len + ' bytes, sha256 ' + $h)
      if ($len -lt 1048576) { $head = ''; try { $head = (Get-Content $dest -TotalCount 1 -ErrorAction SilentlyContinue) } catch { }; if ($head) { $reasons += ('  first line of that body: ' + $head.Substring(0, [Math]::Min(200, $head.Length))) } }
    }
  }
  foreach ($r in $reasons) { Beat ('  AI download attempt: ' + $r) }
  Beat 'HARNESS FAULT: no candidate URL gave the expected AI zip'
  exit 1
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem


$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class DS {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
    public int dmFields;
    public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
    public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
    public int dmDisplayFlags; public int dmDisplayFrequency;
    public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
    public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplaySettingsW(string dev, int mode, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int ChangeDisplaySettingsW(ref DEVMODE dm, int flags);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, IntPtr e);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);

  public static string Mode(int i) {
    DEVMODE d = new DEVMODE();
    d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettingsW(null, i, ref d)) { return null; }
    return d.dmPelsWidth + "x" + d.dmPelsHeight;
  }
  public static string SetMode(int w, int h) {
    DEVMODE t = new DEVMODE();
    t.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    int i = 0; bool found = false;
    while (true) {
      DEVMODE q = new DEVMODE();
      q.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
      if (!EnumDisplaySettingsW(null, i, ref q)) { break; }
      if (q.dmPelsWidth == w && q.dmPelsHeight == h) { t = q; found = true; break; }
      i = i + 1;
    }
    if (!found) { return "the driver does not report " + w + "x" + h; }
    t.dmFields = 0x80000 | 0x100000;
    int rc = ChangeDisplaySettingsW(ref t, 0);
    return "ChangeDisplaySettings to " + w + "x" + h + " returned " + rc + " (0 means the change was applied), screen now " + GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
  }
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
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0800, 0, 0, (dir < 0 ? -120 : 120), IntPtr.Zero);
    System.Threading.Thread.Sleep(200);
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
  public static string Foreground() {
    IntPtr h = GetForegroundWindow();
    if (h == IntPtr.Zero) { return "no window holds the foreground"; }
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    StringBuilder t = new StringBuilder(256); GetWindowTextW(h, t, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    return "hwnd " + h.ToInt64() + ", pid " + pid + ", class [" + c.ToString() + "], title [" + t.ToString() + "], rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class KB6 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, IntPtr dwExtraInfo);
  public static void Tap(byte vk) { keybd_event(vk, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk, 0, 2, IntPtr.Zero); System.Threading.Thread.Sleep(90); }
  public static void Space() { Tap(0x20); }
  public static void Enter() { Tap(0x0D); }
}
"@
function Frames([int]$procId) {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
  return $root.FindAll([System.Windows.Automation.TreeScope]::Children, $c)
}
function App-Win([int]$procId, [string]$titlePattern) {
  $best = $null; $bestArea = 0
  foreach ($w in (Frames $procId)) {
    try { $n = $w.Current.Name; $r = $w.Current.BoundingRectangle } catch { continue }
    $area = [double]$r.Width * [double]$r.Height
    if ($area -gt $bestArea -and $n -match $titlePattern) { $best = $w; $bestArea = $area }
  }
  return $best
}
function Find-El($win, [string]$name, [string]$types) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n.Trim() -eq $name -and ($t -replace 'ControlType\.', '') -match $types) { return $e }
  }
  return $null
}
function Find-Like($win, [string]$pattern, [string]$types) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and $n -match $pattern -and ($t -replace 'ControlType\.', '') -match $types) { return $e }
  }
  return $null
}
function Header($win) {
  $best = $null; $bestH = 0
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $t=''; $r=$null
    try { $n = $e.Current.Name } catch { }; try { $t = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
    if ($n -and ($t -replace 'ControlType\.', '') -eq 'Text' -and [double]$r.Top -lt 160 -and [double]$r.Left -gt 240 -and [double]$r.Height -gt $bestH) { $best = $n; $bestH = [double]$r.Height }
  }
  if ($best) { return $best } else { return '(none)' }
}
function Capture([string]$tag) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('fb-' + $tag + '.png'); $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  capture ' + $tag + ': ' + $f); Rec ('capture ' + $tag)
    return $f
  } catch { Beat ('  capture ' + $tag + ' FAILED: ' + $_.Exception.Message); return $null }
}
function Press($win, $el, [string]$label) {
  if (-not $el) { Beat ('  ' + $label + ': not found'); return $false }
  try { $el.SetFocus() } catch { Beat ('  could not focus ' + $label); return $false }
  Start-Sleep -Milliseconds 300
  [KB6]::Space(); Start-Sleep -Milliseconds 400; [KB6]::Enter()
  Start-Sleep -Seconds 2
  Beat ('  pressed ' + $label)
  return $true
}
function Type-Into($win, $field, [string]$text) {
  if (-not $field) { Beat '  no field to type into'; return $false }
  try { $field.SetFocus() } catch { }
  Start-Sleep -Milliseconds 300
  $vp = $null
  try { $vp = $field.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern) } catch { }
  if ($vp) { $vp.SetValue($text); Beat ('  set the field to [' + $text + '] via ValuePattern'); return $true }
  [System.Windows.Forms.SendKeys]::SendWait($text)
  Beat ('  typed [' + $text + '] with SendKeys')
  return $true
}
function AppLog([string]$pattern, [int]$last) {
  $p = $null
  foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p = $c[0].FullName; break } } }
  if (-not $p) { return @() }
  $out = @()
  foreach ($l in @(Get-Content $p -ErrorAction SilentlyContinue | Select-Object -Last $last)) { if ($l -match $pattern) { $out += $l } }
  return $out
}
function Page-Text($win) {
  $t = @()
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
      if ($n -and ($ty -replace 'ControlType\.', '') -match 'Text|Edit|Document') { $t += $n.Trim() }
    }
  } catch { Beat ('  the window stopped answering the automation tree: ' + $_.Exception.Message) }
  return $t
}

function Edits($win) {
  $out = @()
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $ty=''; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
    if (($ty -replace 'ControlType\.','') -match 'Edit|Document') {
      $n=''; $h=''; $aid=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $h = $e.Current.HelpText } catch { }; try { $aid = $e.Current.AutomationId } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      $out += [pscustomobject]@{ El=$e; Name=$n; Help=$h; Aid=$aid; W=[double]$r.Width; H=[double]$r.Height; X=[double]$r.Left; Y=[double]$r.Top }
    }
  }
  return $out
}
function Composer($win) {
  $c = @(Edits $win | Where-Object { $_.W -gt 60 -and $_.H -gt 8 } | Sort-Object @{ Expression = { $_.W * $_.H }; Descending = $true })
  if ($c.Count -gt 0) { return $c[0] } else { return $null }
}
function Ask($win, [string]$q, [string]$tag) {
  $c = Composer $win
  if (-not $c) { Beat ('  ' + $tag + ': no composer field anywhere on the page'); return $false }
  Beat ('  ' + $tag + ': composer name [' + $c.Name + '] help [' + $c.Help + '] id [' + $c.Aid + '] at ' + [int]$c.X + ',' + [int]$c.Y + ' ' + [int]$c.W + 'x' + [int]$c.H)
  try { $c.El.SetFocus() } catch { }
  Start-Sleep -Milliseconds 500
  $set = $false
  try { $vp = $c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern); $vp.SetValue($q); $set = $true } catch { }
  if (-not $set) { try { [System.Windows.Forms.SendKeys]::SendWait($q) } catch { } }
  Start-Sleep -Milliseconds 600
  $v = ''
  try { $v = $c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch { }
  if ($v -ne $q) {
    Beat ('  ' + $tag + ': the field read [' + $v + '], so click it and type with the keyboard')
    [DS]::Click([int]($c.X + ($c.W / 2)), [int]($c.Y + ($c.H / 2)))
    Start-Sleep -Milliseconds 500
    try { [System.Windows.Forms.SendKeys]::SendWait($q) } catch { }
    Start-Sleep -Milliseconds 600
    try { $v = $c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch { }
  }
  Beat ('  ' + $tag + ': the field holds [' + $v + ']')
  $send = Find-Like $win '(?i)^send$' 'Button'
  if (-not $send) { $send = Find-Like $win '(?i)^(ask|send message|ask the assistant)$' 'Button' }
  if ($send) {
    try { $send.SetFocus() } catch { }
    Start-Sleep -Milliseconds 300
    [KB6]::Space(); Start-Sleep -Seconds 2
    Beat ('  ' + $tag + ': pressed Send once')
  } else { Beat ('  ' + $tag + ': there is no Send button on the page'); return $false }
  return $true
}
function NewText($win, [string[]]$before) {
  $now = @(Page-Text $win)
  return @($now | Where-Object { $before -notcontains $_ -and $_.Trim().Length -gt 1 })
}

Beat ('F0: the Desktop-to-AI fallback, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$dz = Join-Path $env:RUNNER_TEMP 'desk.zip'; $az = Join-Path $env:RUNNER_TEMP 'ai.zip'
Get-Pkg $DeskUrl $DeskSha $dz | Out-Null
Get-Pkg $AiUrl $AiSha $az | Out-Null
Beat ('  desktop zip: ' + (Get-Item $dz).Length + ' bytes, sha256 ' + (Get-FileHash $dz -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $dz -Algorithm SHA256).Hash.ToLower() -eq ([string]$DeskSha).Trim().ToLower()))
Beat ('  ai zip: ' + (Get-Item $az).Length + ' bytes, sha256 ' + (Get-FileHash $az -Algorithm SHA256).Hash.ToLower() + ', matches: ' + ((Get-FileHash $az -Algorithm SHA256).Hash.ToLower() -eq ([string]$AiSha).Trim().ToLower()))
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Expand-Archive -Path $dz -DestinationPath $droot -Force
$setup = Join-Path $droot 'Setup.cmd'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $setup + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'fb-install.txt')
Beat ('  desktop install exit code: ' + $p.ExitCode)
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
Beat ('  RYXO AI unpacked: ' + $aiRoot + ', launcher: ' + $(if ($aiBat.Count) { $aiBat[0].FullName } else { 'NOT FOUND' }))
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Beat ('  desktop launcher: ' + $bat[0].FullName)

Beat 'F1: Desktop only, RYXO AI not started'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $deskPid = 0; $t = 0
while ($t -lt 180 -and -not $w) { Start-Sleep -Seconds 3; $t += 3; foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { $x = App-Win $pp.Id '(?i)^ryxo\s*-\s'; if ($x) { $w = $x; $deskPid = $pp.Id; Beat ('  desktop frame after ' + $t + ' s, [' + $x.Current.Name + '], pid ' + $pp.Id); break } } }
if (-not $w) { Beat '  no desktop window'; Rec 'no desktop window'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4
Beat ('  AI processes running before we start it: ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' }).Count + ' java process(es), desktop pid ' + $deskPid)
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
Beat ('  page header: [' + (Header $w) + ']')
Capture 'assistant-fresh'
$els = Page-Text $w
Beat ('  page text and fields (' + $els.Count + '):')
foreach ($x in ($els | Select-Object -First 40)) { Beat ('    ' + $x) }
$before = @(Page-Text $w)
Rec ('F1 page text: ' + ($before -join ' || '))
Beat ('  the page before asking (' + $before.Count + ' text elements), first 40:')
foreach ($x in ($before | Select-Object -First 40)) { Beat ('    ' + $x) }
$asked1 = Ask $w $Question 'fresh'
Beat ('  asking [' + $Question + '] with RYXO AI never started: ' + $asked1)
$answer = $null; $t = 0; $hit = 0
while ($t -lt 180 -and -not $hit) {
  Start-Sleep -Seconds 10; $t += 10
  $new = @(NewText $w $before)
  if ($new.Count -gt 0 -and -not ($new.Count -eq 1 -and $new[0] -eq $Question)) { $hit = $t }
  Beat ('  at ' + $t + ' s: ' + $(if ($new.Count) { 'new text: ' + ($new -join ' || ') } else { 'no new text on the page' }))
}
if ($hit) {
  $prev = ''
  for ($k = 0; $k -lt 12; $k++) {
    Start-Sleep -Seconds 10
    $cur = (@(NewText $w $before) -join ' || ')
    if ($cur -eq $prev -and $k -gt 2) { break }
    $prev = $cur
    Beat ('  settling at +' + ($k * 10) + ' s: [' + $cur + ']')
  }
}
$answer = (@(NewText $w $before) -join ' || ')
Beat ('  after ' + $hit + ' s, all new text on the page: [' + $answer + ']')
Capture 'answer-fresh'
Beat '  the log lines about the assistant and the engine (last 200 lines):'
foreach ($l in (AppLog '(?i)assistant|engine|fallback|built-in|built in|ryxo ai|link|answer' 200)) { Beat ('    ' + $l) }
Rec ('fresh: ' + $answer)

Beat 'F2: the Settings page, engine and connection'
Press $w (Find-Like $w '(?i)^settings$' 'Button|MenuButton|ToggleButton') 'rail Settings' | Out-Null
Start-Sleep -Seconds 3
Beat ('  page header: [' + (Header $w) + ']')
Capture 'settings-no-ai'
foreach ($x in (Page-Text $w | Where-Object { $_ -match '(?i)engine|ai|connect|link|disconnect|built' } | Select-Object -First 30)) { Beat ('    ' + $x) }
foreach ($e in ($w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))) {
  $n=''; $ty=''; try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
  if ($n -and ($ty -replace 'ControlType\.', '') -match 'Button|ComboBox|RadioButton|CheckBox' -and $n -match '(?i)engine|ai|connect|link|disconnect') { Beat ('    control: ' + ($ty -replace 'ControlType\.', '') + ' [' + $n.Trim() + ']') }
}

Beat 'F3: start RYXO AI and wait for it'
if ($aiBat.Count -gt 0) {
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
  $aiWin = $null; $t = 0
  while ($t -lt 420 -and -not $aiWin) {
    Start-Sleep -Seconds 15; $t += 15
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid })) {
      $x = App-Win $pp.Id '(?i)ryxo'
      if ($x -and $x.Current.Name -notmatch '(?i)^ryxo\s*-\s') { $aiWin = $x; Beat ('  an AI window after ' + $t + ' s: [' + $x.Current.Name + '], pid ' + $pp.Id); break }
    }
    if (-not $aiWin -and $t % 60 -eq 0) { Beat ('  at ' + $t + ' s still no AI window; java processes: ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' }).Count) }
  }
  Capture 'ai-started'
  Beat ('  AI window: ' + $(if ($aiWin) { '[' + $aiWin.Current.Name + ']' } else { 'none within 420 s' }))
  Rec ('ai window ' + [bool]$aiWin)
  Beat '  the AI log:'
  $ailog = @(Get-ChildItem (Join-Path $env:APPDATA 'RYXO AI') -Recurse -File -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  if ($ailog.Count -gt 0) { foreach ($l in @(Get-Content $ailog[0].FullName -ErrorAction SilentlyContinue | Select-Object -Last 25)) { Beat ('    ai: ' + $l) } } else { Beat '    no AI log yet' }
} else { Beat '  no AI launcher, so the link step cannot happen'; Rec 'no ai launcher' }

Beat 'F4: link it and ask again'
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
foreach ($b in @('Connect', 'Link', 'Connect RYXO AI', 'Use RYXO AI', 'Link RYXO AI', 'Integration Manager', 'Integrations')) {
  $e2 = Find-Like $w ('(?i)^' + $b + '$') 'Button|MenuButton|ToggleButton'
  if ($e2) { Press $w $e2 $b | Out-Null; Start-Sleep -Seconds 3; Capture ('after-' + ($b -replace ' ', '-')); Beat ('  pressed [' + $b + '], page header now: [' + (Header $w) + ']'); break }
}
$linkPage = @(Page-Text $w)
Rec ('F4 link page: ' + ($linkPage -join ' || '))
foreach ($x in $linkPage) { Beat ('    ' + $x) }
$conn = Find-Like $w '(?i)^connect to ryxo ai$' 'Button'
if ($conn) {
  Press $w $conn 'Connect to RYXO AI' | Out-Null
  Start-Sleep -Seconds 20
  Capture 'after-connect-press'
  Beat ('  after pressing Connect to RYXO AI, the page says:')
  foreach ($x in (Page-Text $w)) { Beat ('    ' + $x) }
  Rec ('F4 after connect: ' + ((Page-Text $w) -join ' || '))
  foreach ($l in (AppLog '(?i)link|connect|pair|ai|assistant|engine' 120)) { Beat ('    log: ' + $l) }
} else { Beat '  there is no Connect to RYXO AI button on this page'; Rec 'F4 no connect button' }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 2
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant again' | Out-Null
Start-Sleep -Seconds 3
Beat ('  back on the assistant page, header: [' + (Header $w) + ']')
$before2 = @(Page-Text $w)
Rec ('F4 assistant page text: ' + ($before2 -join ' || '))
$asked2 = Ask $w $Question 'linked'
Beat ('  asking [' + $Question + '] with RYXO AI running: ' + $asked2)
$answer2 = $null; $t = 0; $hit2 = 0
while ($t -lt 300 -and -not $hit2) {
  Start-Sleep -Seconds 15; $t += 15
  $new2 = @(NewText $w $before2)
  if ($new2.Count -gt 0 -and -not ($new2.Count -eq 1 -and $new2[0] -eq $Question)) { $hit2 = $t }
  Beat ('  at ' + $t + ' s: ' + $(if ($new2.Count) { 'new text: ' + ($new2 -join ' || ') } else { 'no new text on the page' }))
}
if ($hit2) {
  $prev = ''
  for ($k = 0; $k -lt 12; $k++) {
    Start-Sleep -Seconds 10
    $cur = (@(NewText $w $before2) -join ' || ')
    if ($cur -eq $prev -and $k -gt 2) { break }
    $prev = $cur
    Beat ('  settling at +' + ($k * 10) + ' s: [' + $cur + ']')
  }
}
$answer2 = (@(NewText $w $before2) -join ' || ')
Beat ('  after ' + $hit2 + ' s with AI running, all new text: [' + $answer2 + ']')
Capture 'answer-linked'
foreach ($l in (AppLog '(?i)assistant|engine|fallback|built-in|ryxo ai|link|answer|qwen' 250)) { Beat ('    ' + $l) }
Rec ('linked: ' + $answer2)

Beat 'F5: close RYXO AI and ask again'
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid })) { try { $pp.Kill(); Beat ('  killed java pid ' + $pp.Id) } catch { } }
Start-Sleep -Seconds 5
Beat ('  java processes left besides the desktop: ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid }).Count)
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after close' | Out-Null
Start-Sleep -Seconds 3
Beat ('  page header: [' + (Header $w) + ']')
$before3 = @(Page-Text $w)
Rec ('F5 assistant page text: ' + ($before3 -join ' || '))
$asked3 = Ask $w $Question 'after close'
Beat ('  asking [' + $Question + '] after RYXO AI was killed: ' + $asked3)
$answer3 = $null; $t = 0; $hit3 = 0
while ($t -lt 240 -and -not $hit3) {
  Start-Sleep -Seconds 15; $t += 15
  $new3 = @(NewText $w $before3)
  if ($new3.Count -gt 0 -and -not ($new3.Count -eq 1 -and $new3[0] -eq $Question)) { $hit3 = $t }
  Beat ('  at ' + $t + ' s: ' + $(if ($new3.Count) { 'new text: ' + ($new3 -join ' || ') } else { 'no new text on the page' }))
}
if ($hit3) {
  $prev = ''
  for ($k = 0; $k -lt 12; $k++) {
    Start-Sleep -Seconds 10
    $cur = (@(NewText $w $before3) -join ' || ')
    if ($cur -eq $prev -and $k -gt 2) { break }
    $prev = $cur
    Beat ('  settling at +' + ($k * 10) + ' s: [' + $cur + ']')
  }
}
$answer3 = (@(NewText $w $before3) -join ' || ')
Beat ('  after ' + $hit3 + ' s, all new text: [' + $answer3 + ']')
Capture 'answer-after-close'
foreach ($l in (AppLog '(?i)assistant|engine|fallback|built-in|ryxo ai|link|answer|disconnect' 250)) { Beat ('    ' + $l) }
Rec ('after close: ' + $answer3)
Beat 'F6: the Settings page in this state'
Press $w (Find-Like $w '(?i)^settings$' 'Button|MenuButton|ToggleButton') 'rail Settings' | Out-Null
Start-Sleep -Seconds 3
Capture 'settings-after-close'
foreach ($x in (Page-Text $w | Where-Object { $_ -match '(?i)engine|ai|connect|link|disconnect|built' } | Select-Object -First 30)) { Beat ('    ' + $x) }
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Rec ('asked: fresh ' + $asked1 + ', linked ' + $asked2 + ', after close ' + $asked3)
Beat ('  asked: fresh ' + $asked1 + ', linked ' + $asked2 + ', after close ' + $asked3)
if (-not ($asked1 -and $asked2 -and $asked3)) { Beat 'HARNESS FAULT: at least one of the three questions was never put to the assistant, so this run says nothing about the fallback'; exit 1 }
Beat 'done'
