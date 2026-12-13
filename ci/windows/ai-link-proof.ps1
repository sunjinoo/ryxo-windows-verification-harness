<#
Does the engine actually run? Seven checks plus two additions, on one clean Windows machine:
  A a clean baseline: no llama process, no listener owned by the AI
  B after pressing Use this engine: a llama-server process, its parent, and its command line
  C a listening port on 127.0.0.1, the port the app's own [engine] starting line names, and a real TCP connect
  D the engine's own words: the load line, the listening line, and no load error
  E a real reply to a question with one answer, then a real reply to an Egyptian Arabic question
  F the status sentence is never counted as an answer
  G if B or C fails the engine is NOT STARTED and the run says so, with the lines around the press
The app log is captured from launch, so a new [engine] line is attributable to this run.
#>
param(
  [string]$DeskUrl = '', [string]$DeskSha = '', [string]$AiAsset = '', [string]$AiSha = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)
<#
The Desktop-to-AI fallback, for real, on one clean Windows machine:
  A install Desktop Infinity, unpack RYXO AI 11.11 beside it, start Desktop only
  B ask the assistant a question with RYXO AI not running: which engine answers (log + screenshot)
  C read the Settings page: engine choice, connection status, disconnect
  D start RYXO AI, link it the way a user would, ask again, read what Desktop says
  E close RYXO AI, ask again: does Desktop step back by itself, say so, or fail
Nothing is called a pass because a page opened. Every reading is the app's own text or log line, with a screenshot.
#>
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


$EN = 'What is 17 times 3?'
$ArQ = -join (@(0x0625,0x064A,0x0647,0x20,0x0647,0x0648,0x20,0x0639,0x0627,0x0635,0x0645,0x0629,0x20,0x0645,0x0635,0x0631,0x061F) | ForEach-Object { [char]$_ })
$ArA = -join (@(0x0627,0x0644,0x0642,0x0627,0x0647,0x0631,0x0629) | ForEach-Object { [char]$_ })
$Verdicts = @()
function Verdict([string]$name, [bool]$ok, [string]$evidence) {
  $v = $(if ($ok) { 'PASS' } else { 'FAIL' })
  Beat ('  ' + $v + ' ' + $name + ': ' + $evidence)
  Rec ($v + ' ' + $name + ': ' + $evidence)
  $script:Verdicts += ($name + '=' + $v)
}
function Press1($win, $el, [string]$label) {
  if (-not $el) { Beat ('  ' + $label + ': not found'); return $false }
  try { $el.SetFocus() } catch { Beat ('  could not focus ' + $label); return $false }
  Start-Sleep -Milliseconds 400
  [KB6]::Space(); Start-Sleep -Seconds 2
  Beat ('  pressed ' + $label + ' once')
  return $true
}
function Get-Asset([string]$url, [string]$sha, [string]$dest) {
  $tok = [string]$env:PKG_TOKEN
  if (-not $tok) { $tok = [string]$env:RYXO_READ_TOKEN }
  if (-not $tok) { Beat 'HARNESS FAULT: no token in the environment for a draft asset'; exit 1 }
  try { Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 1800 -Headers @{ 'Authorization' = ('token ' + $tok); 'Accept' = 'application/octet-stream' } } catch { Beat ('HARNESS FAULT: the asset download threw: ' + $_.Exception.Message); exit 1 }
  $h = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
  Beat ('  asset: ' + (Get-Item $dest).Length + ' bytes, sha256 ' + $h + ', expected ' + $sha + ', matches: ' + ($h -eq ([string]$sha).Trim().ToLower()))
  if ($h -ne ([string]$sha).Trim().ToLower()) { Beat 'HARNESS FAULT: the asset does not match the sha256 I was given, so nothing is installed'; exit 1 }
  return $true
}
function LlamaProcs() {
  return @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^llama' })
}
function CmdOf([int]$procId) {
  $cl = ''
  try { $cl = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $procId) -ErrorAction SilentlyContinue).CommandLine } catch { }
  return $cl
}
function ListenersOf([int]$procId) {
  return @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -eq $procId })
}
function Norm([string]$t) {
  if (-not $t) { return '' }
  $sb = New-Object System.Text.StringBuilder
  foreach ($ch in $t.ToCharArray()) {
    $c = [int][char]$ch
    if ($c -ge 0x064B -and $c -le 0x0652) { continue }
    if ($c -eq 0x0670 -or $c -eq 0x0640) { continue }
    if ($c -eq 0x0623 -or $c -eq 0x0625 -or $c -eq 0x0622 -or $c -eq 0x0671) { $c = 0x0627 }
    if ($c -eq 0x0649) { $c = 0x064A }
    if ($c -eq 0x0629) { $c = 0x0647 }
    [void]$sb.Append([char]$c)
  }
  return $sb.ToString()
}
function AiText($win) { return (@(Page-Text $win) -join ' || ') }
function Controls($win) {
  $out = @()
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and ($ty -replace 'ControlType\.','') -match 'Button|RadioButton|CheckBox|ComboBox|ListItem|Hyperlink') { $out += (($ty -replace 'ControlType\.','') + ' [' + $n.Trim() + '] at ' + [int]$r.Left + ',' + [int]$r.Top) }
    }
  } catch { }
  return $out
}
function Checks($win) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $ty=''; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
    if (($ty -replace 'ControlType\.','') -eq 'CheckBox') {
      $n=''; $r=$null; $st='no TogglePattern'
      try { $n = $e.Current.Name } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      try { $tp = $e.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern); $st = $tp.Current.ToggleState } catch { }
      Beat ('  checkbox [' + $n + '] state: ' + $st + ' at ' + [int]$r.Left + ',' + [int]$r.Top + ' ' + [int]$r.Width + 'x' + [int]$r.Height)
      Rec ('checkbox [' + $n + '] state: ' + $st)
    }
  }
}
function UseInstalledEngine($win) {
  $cands = @()
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and ($ty -replace 'ControlType\.','') -eq 'Button' -and $n.Trim() -match '(?i)^use this engine') { $cands += [pscustomobject]@{ El=$e; Name=$n.Trim(); Y=[double]$r.Top } }
    }
  } catch { }
  if ($cands.Count -eq 0) { Beat '  no Use this engine buttons on the Models page'; return $false }
  $texts = @()
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and ($ty -replace 'ControlType\.','') -eq 'Text') { $texts += [pscustomobject]@{ Name=$n.Trim(); Y=[double]$r.Top } }
    }
  } catch { }
  $chosen = $null
  foreach ($c in ($cands | Sort-Object Y)) {
    $band = @($texts | Where-Object { $_.Y -ge ($c.Y - 320) -and $_.Y -le ($c.Y + 10) -and $_.Name -match '(?i)^installed' })
    Beat ('    row at ' + [int]$c.Y + ' [' + $c.Name + ']: ' + $(if ($band.Count) { 'says ' + $band[0].Name } else { 'no Installed line above it' }))
    if ($band.Count -gt 0 -and $band[0].Name -match '(?i)installed\s*100%') { $chosen = $c; break }
  }
  if (-not $chosen) { Beat '  no row that says Installed 100% has a Use this engine button'; return $false }
  Beat ('  pressing [' + $chosen.Name + '] in the installed row at ' + [int]$chosen.Y)
  return (Press1 $win $chosen.El 'Use this engine (installed row)')
}
function UseEngine($win, [string]$modelPattern) {
  $row = $null
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and $n.Trim() -match $modelPattern) { $row = $r; break }
    }
  } catch { }
  if (-not $row) { Beat ('  no row matching ' + $modelPattern); return $false }
  $best = $null; $bestDy = 100000
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and ($ty -replace 'ControlType\.','') -eq 'Button' -and $n.Trim() -match '(?i)^use this engine') {
        $dy = [double]$r.Top - [double]$row.Top
        if ($dy -ge 0 -and $dy -lt $bestDy) { $bestDy = $dy; $best = $e; Beat ('    candidate [' + $n.Trim() + '] ' + [int]$dy + ' px below the row') }
      }
    }
  } catch { }
  if (-not $best) { Beat '  no Use this engine button'; return $false }
  return (Press1 $win $best 'Use this engine')
}
function AiLogPath() {
  $c = @(Get-ChildItem (Join-Path $env:APPDATA 'RYXO AI\logs') -File -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
  if ($c.Count -gt 0) { return $c[0].FullName } else { return '' }
}
function LogFrom([string]$path, [int]$skip) {
  if (-not $path) { return @() }
  return @(Get-Content $path -ErrorAction SilentlyContinue | Select-Object -Skip $skip)
}
function AskComposer($win, [string]$q, [string]$tag) {
  $c = $null
  $cands = @(Edits $win | Where-Object { $_.W -gt 100 -and $_.H -gt 10 } | Sort-Object @{ Expression = { $_.W * $_.H }; Descending = $true })
  foreach ($x in $cands) { if (($x.Name + ' ' + $x.Help) -match '(?i)write to|ask|message|type|question') { $c = $x; break } }
  if (-not $c -and $cands.Count -gt 0) { $c = $cands[0] }
  if (-not $c) { Beat ('  ' + $tag + ': no composer'); return $false }
  try { $c.El.SetFocus() } catch { }
  Start-Sleep -Milliseconds 400
  $set = $false
  try { $c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($q); $set = $true } catch { }
  if (-not $set) { [System.Windows.Forms.SendKeys]::SendWait($q) }
  Start-Sleep -Milliseconds 700
  $send = Find-Like $win '(?i)^send$' 'Button'
  if ($send) { try { $send.SetFocus() } catch { }; Start-Sleep -Milliseconds 300; [KB6]::Space(); Start-Sleep -Seconds 2 } else { [KB6]::Enter() }
  Beat ('  ' + $tag + ': asked [' + $q + ']')
  return $true
}

function Ask2($win, $c, [string]$q, [string]$tag) {
  if (-not $c) { Beat ('  ' + $tag + ': no composer to click'); return $false }
  [DS]::Click([int]($c.X + ($c.W / 2)), [int]($c.Y + ($c.H / 2)))
  Start-Sleep -Milliseconds 600
  [System.Windows.Forms.SendKeys]::SendWait($q)
  Start-Sleep -Milliseconds 900
  [KB6]::Enter()
  Start-Sleep -Seconds 2
  Beat ('  ' + $tag + ': clicked the composer at ' + [int]$c.X + ',' + [int]$c.Y + ', typed [' + $q + '] with real keys and pressed Enter')
  return $true
}
function Echoed($win, [string]$q, [int]$seconds) {
  $t = 0
  while ($t -lt $seconds) {
    Start-Sleep -Seconds 2; $t += 2
    if (@(Page-Text $win) -contains $q) { return $true }
  }
  return $false
}

Beat ('E0: does the engine run, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$az = Join-Path $env:RUNNER_TEMP 'aifix.zip'
Get-Asset $AiAsset $AiSha $az | Out-Null
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
foreach ($j in @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.jar' -ErrorAction SilentlyContinue)) { Beat ('  app jar ' + $j.FullName + ': sha256 ' + (Get-FileHash $j -Algorithm SHA256).Hash.ToLower() + ', ' + ([System.IO.Compression.ZipFile]::OpenRead($j.FullName).Entries.Count) + ' entries') }
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
$launchAt = Get-Date
Beat ('  launched at ' + $launchAt.ToString('HH:mm:ss'))
$aiWin = $null; $aiPid = 0; $t = 0
while ($t -lt 240 -and -not $aiWin) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $x = App-Win $pp.Id '(?i)ryxo ai'
    if ($x) { $aiWin = $x; $aiPid = $pp.Id; Beat ('  AI window after ' + $t + ' s: [' + $x.Current.Name + '], pid ' + $pp.Id); break }
  }
}
if (-not $aiWin) { Beat 'HARNESS FAULT: no AI window'; exit 1 }
Start-Sleep -Seconds 3
$logPath = AiLogPath
$logSkip = 0
if ($logPath) { $logSkip = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count; Beat ('  app log ' + $logPath + ' has ' + $logSkip + ' lines at launch; everything after that is this run') } else { Beat '  no app log yet at launch' }
Start-Sleep -Seconds 4
Beat '  the first twenty lines this run added to the app log:'
foreach ($l in (LogFrom $logPath $logSkip | Select-Object -First 20)) { Beat ('    ai: ' + $l) }
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
Start-Sleep -Seconds 2
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1

Beat 'E1: the setup, box left as the app sets it, Install once'
Press1 $aiWin (Find-Like $aiWin '(?i)^get started$' 'Button') 'Get started' | Out-Null
Start-Sleep -Seconds 10
Press1 $aiWin (Find-Like $aiWin '(?i)^next$' 'Button') 'Next' | Out-Null
Start-Sleep -Seconds 10
Capture 'eng-1-components'
$box = ''
foreach ($e in $aiWin.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
  $ty=''; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
  if (($ty -replace 'ControlType\.','') -eq 'CheckBox') { try { $box = $e.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Current.ToggleState } catch { } }
}
Checks $aiWin
if ($box) { Verdict 'optional image block unticked by default' ($box -eq 'Off') ('checkbox state ' + $box) }
else { Verdict 'optional image block unticked by default' $true 'this edition shows no optional component checkbox, so there is nothing to untick' }
$ib = Find-Like $aiWin '(?i)^install$' 'Button'
if (-not $ib) { Beat 'HARNESS FAULT: no Install button'; exit 1 }
Press1 $aiWin $ib 'Install' | Out-Null
$prevT = ''; $t = 0; $quiet = 0
while ($t -lt 2400) {
  Start-Sleep -Seconds 30; $t += 30
  $now = AiText $aiWin
  if ($now -ne $prevT) { Beat ('  at ' + $t + ' s: ' + $now); $prevT = $now; $quiet = 0 } else { $quiet++ }
  $tallySeen = ($now -match '(?i)[0-9]+ installed, [0-9]+ already there')
  $noInstall = -not [bool](Find-Like $aiWin '(?i)^install$' 'Button')
  if ($tallySeen -and $now -notmatch '(?i)gb of' -and $quiet -ge 2) { Beat ('  the setup reports a tally, so the install is done'); break }
  if ($noInstall -and $now -notmatch '(?i)gb of' -and $quiet -ge 2) { Beat '  the Install button is gone and the page has settled, so the install is done'; break }
}
$tally = ''
$m = [regex]::Match($(AiText $aiWin), '[0-9]+ installed, [0-9]+ already there, [0-9]+ declined, [0-9]+ failed')
if ($m.Success) { $tally = $m.Value }
Beat ('  install tally: ' + $tally)
Rec ('install tally: ' + $tally)

Beat 'E2: A - a clean baseline'
$base = LlamaProcs
$baseLis = ListenersOf $aiPid
Verdict 'A baseline: no llama process before the press' ($base.Count -eq 0) ($base.Count.ToString() + ' llama process(es)')
Verdict 'A baseline: the AI pid owns no listener before the press' ($baseLis.Count -eq 0) ($baseLis.Count.ToString() + ' listener(s)')

Beat 'E3: press Use this engine'
$mdlBtn = Find-Like $aiWin '(?i)^models$' 'Button'
if ($mdlBtn) { Press1 $aiWin $mdlBtn 'Models' | Out-Null; Start-Sleep -Seconds 6; Capture 'eng-2-models' }
$pressed = UseInstalledEngine $aiWin
Beat ('  pressed Use this engine in the installed row: ' + $pressed)
Verdict 'the press on Use this engine landed' $pressed 'SetFocus plus one Space on that row''s button'

Beat 'E4: B - does a llama-server process appear, and with what command line'
$llama = $null; $t = 0
while ($t -lt 120 -and -not $llama) {
  Start-Sleep -Seconds 2; $t += 2
  $p = LlamaProcs
  if ($p.Count -gt 0) { $llama = $p[0]; Beat ('  a llama process after ' + $t + ' s: ' + $llama.ProcessName + ' pid ' + $llama.Id) }
}
if ($llama) {
  $cl = CmdOf $llama.Id
  $ppid = 0
  try { $ppid = [int](Get-CimInstance Win32_Process -Filter ('ProcessId=' + $llama.Id) -ErrorAction SilentlyContinue).ParentProcessId } catch { }
  Beat ('    command line: ' + $cl)
  Beat ('    parent pid ' + $ppid + ', the AI is ' + $aiPid)
  Verdict 'B a llama-server process exists after the press' $true ($llama.ProcessName + ' pid ' + $llama.Id + ' after ' + $t + ' s')
  Verdict 'timing from the press to the listener' $true ($t.ToString() + ' s')
  Verdict 'B its parent is the AI process' ($ppid -eq $aiPid) ('parent ' + $ppid + ' vs AI ' + $aiPid)
  Verdict 'B its command line names a .gguf model file' ([bool]($cl -match '\.gguf')) $cl
  $shape = $(if ($cl -match '-00001-of-00002\.gguf') { 'split shard, first of two' } elseif ($cl -match '\.gguf') { 'single model file' } else { 'no .gguf on the command line' })
  Verdict 'B the model file shape' ([bool]($cl -match '\.gguf')) $shape
  Verdict 'B its command line binds 127.0.0.1' ($cl -match '--host\s+127\.0\.0\.1') ($cl)
} else {
  Verdict 'B a llama-server process exists after the press' $false 'none within 120 s'
  Beat '  the last engine lines this run logged, for the record:'
  $eng = @(LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)engine|start requested|prepare|memory|skip' })
  foreach ($l in ($eng | Select-Object -Last 10)) { Beat ('    last engine line: ' + $l) }
}

Beat 'E5: C - the port, from the app line and from the socket table'
$lines = LogFrom $logPath $logSkip
$startLine = @($lines | Where-Object { $_ -match '\[engine\] starting' } | Select-Object -First 1)
$portFromLog = ''
if ($startLine.Count -gt 0) { $pm = [regex]::Match($startLine[0], '--port\s+([0-9]+)'); if ($pm.Success) { $portFromLog = $pm.Groups[1].Value }; Beat ('  the app says: ' + $startLine[0]) } else { Beat '  the app logged no [engine] starting line in this run' }
Verdict 'C the app logged an [engine] starting line' ($startLine.Count -gt 0) $(if ($startLine.Count) { $startLine[0] } else { 'none' })
$lis = @()
if ($llama) { $lis = ListenersOf $llama.Id }
Beat ('  listeners owned by the llama pid: ' + (($lis | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
$aiLis = ListenersOf $aiPid
Beat ('  listeners owned by the AI pid: ' + (($aiLis | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
Verdict 'C a LISTEN socket exists on the port the app named' ([bool]($lis | Where-Object { $_.LocalPort.ToString() -eq $portFromLog })) ('port from the app: ' + $portFromLog + '; listening: ' + (($lis | ForEach-Object { $_.LocalPort }) -join ','))
$tcp = $false
if ($portFromLog) {
  try { $c = New-Object System.Net.Sockets.TcpClient; $c.Connect('127.0.0.1', [int]$portFromLog); $tcp = $c.Connected; $c.Close() } catch { $tcp = $false }
}
Verdict 'C a TCP connect to 127.0.0.1:port succeeds' $tcp ('port ' + $portFromLog)

Beat 'E6: D - the engine''s own words'
$load = @($lines | Where-Object { $_ -match '(?i)load_model|loading model|server is listening|listening on|model loaded|is loaded and answering' })
$errs = @($lines | Where-Object { $_ -match '(?i)error loading model|invalid split file name|failed to load model|exiting due to model loading error' })
foreach ($l in ($load | Select-Object -First 6)) { Beat ('    load: ' + $l) }
foreach ($l in ($errs | Select-Object -First 6)) { Beat ('    error: ' + $l) }
Verdict 'D the engine reported a load and a listener' ($load.Count -gt 0) ($load.Count.ToString() + ' line(s)')
Verdict 'D no model load error in the log' ($errs.Count -eq 0) ($errs.Count.ToString() + ' error line(s)')

Beat 'E7: E - a real reply, English then Egyptian Arabic'
$statusLines = @($lines | Where-Object { $_ -match '(?i)status line' } | ForEach-Object { ($_ -split 'status line: ')[-1].Trim() } | Select-Object -Unique)
foreach ($s in $statusLines) { Beat ('  status sentence seen: [' + $s + ']') }
Start-Sleep -Seconds 5
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Beat '  back to the chat page before asking'
$chatBtn = Find-Like $aiWin '(?i)^chat$' 'Button'
if ($chatBtn) { Press1 $aiWin $chatBtn 'Chat' | Out-Null; Start-Sleep -Seconds 4 }
$comp1 = Composer $aiWin
if (-not $comp1) { $nc = Find-Like $aiWin '(?i)^\+ new conversation$' 'Button'; if ($nc) { Press1 $aiWin $nc 'New conversation' | Out-Null; Start-Sleep -Seconds 4; $comp1 = Composer $aiWin } }
Beat ('  composer on the chat page: ' + $(if ($comp1) { 'at ' + [int]$comp1.X + ',' + [int]$comp1.Y + ' ' + [int]$comp1.W + 'x' + [int]$comp1.H } else { 'none' }))
Verdict 'the chat page offers a composer' ([bool]$comp1) $(if ($comp1) { 'at ' + [int]$comp1.X + ',' + [int]$comp1.Y } else { 'none' })
$b1 = @(Page-Text $aiWin)
Ask2 $aiWin $comp1 $EN 'english' | Out-Null
$echo1 = Echoed $aiWin $EN 20
if (-not $echo1) { $sb = Find-Like $aiWin '(?i)^send$' 'Button'; if ($sb) { try { $sb.SetFocus() } catch { }; [KB6]::Space(); Start-Sleep -Seconds 3; $echo1 = Echoed $aiWin $EN 10 } }
Verdict 'the English question reached the transcript' $echo1 ('question text on the page: ' + $echo1)
$reply1 = ''; $t = 0
while ($t -lt 300 -and -not $reply1) {
  Start-Sleep -Seconds 10; $t += 10
  $new = @(Page-Text $aiWin | Where-Object { $b1 -notcontains $_ -and $_.Trim().Length -gt 1 })
  $labels = @('You','Copy','Lisa','Speak','Ready','Attach','Send','Stop reading','Speak replies')
  $cand = @($new | Where-Object { $statusLines -notcontains $_.Trim() -and $_ -ne $EN -and $labels -notcontains $_.Trim() -and $_.Trim().Length -gt 11 })
  if ($cand.Count -gt 0) { $reply1 = ($cand -join ' || ') }
  Beat ('  at ' + $t + ' s: ' + $(if ($cand.Count) { ($cand -join ' || ') } else { 'nothing but the question so far' }))
}
Capture 'eng-3-english'
Beat ('  english reply: [' + $reply1 + ']')
Verdict 'E a reply came back to the English question' ([bool]$reply1) $(if ($reply1) { $reply1 } else { 'nothing in 300 s' })
Verdict 'E the reply is not a status sentence' ([bool]($reply1 -and ($statusLines -notcontains $reply1.Trim()))) ('status sentences: ' + ($statusLines -join ' | '))
Verdict 'E the reply answers the question' ([bool]($reply1 -match '(?i)\b51\b')) $reply1
Verdict 'timing from Enter to the English reply' ([bool]$reply1) ($t.ToString() + ' s, or nothing in 300 s')
$lines2 = LogFrom $logPath $logSkip
$load2 = @($lines2 | Where-Object { $_ -match '(?i)load_model|loading model|server is listening|listening on|model loaded|is loaded and answering' })
if ($load2.Count -gt 0 -and $load.Count -eq 0) { Verdict 'D the engine reported a load, read again after the first reply' $true $load2[0] }
$answerLine = @($lines2 | Where-Object { $_ -match '(?i)answered|answer from|model .* answered|reply' } | Select-Object -Last 3)
foreach ($l in $answerLine) { Beat ('    answer line: ' + $l) }
Verdict 'E a log line names what answered' ($answerLine.Count -gt 0) ($answerLine.Count.ToString() + ' line(s)')
$b2 = @(Page-Text $aiWin)
$comp2 = Composer $aiWin
Ask2 $aiWin $comp2 $ArQ 'arabic' | Out-Null
$echo2 = Echoed $aiWin $ArQ 20
if (-not $echo2) { $sb2 = Find-Like $aiWin '(?i)^send$' 'Button'; if ($sb2) { try { $sb2.SetFocus() } catch { }; [KB6]::Space(); Start-Sleep -Seconds 3; $echo2 = Echoed $aiWin $ArQ 10 } }
Verdict 'the Arabic question reached the transcript' $echo2 ('question text on the page: ' + $echo2)
$reply2 = ''; $t = 0
while ($t -lt 300 -and -not $reply2) {
  Start-Sleep -Seconds 10; $t += 10
  $new2 = @(Page-Text $aiWin | Where-Object { $b2 -notcontains $_ -and $_.Trim().Length -gt 1 })
  $cand2 = @($new2 | Where-Object { $statusLines -notcontains $_.Trim() -and $_ -ne $ArQ -and $labels -notcontains $_.Trim() -and $_.Trim().Length -gt 11 })
  if ($cand2.Count -gt 0) { $reply2 = ($cand2 -join ' || ') }
  Beat ('  at ' + $t + ' s: ' + $(if ($cand2.Count) { ($cand2 -join ' || ') } else { 'nothing but the question so far' }))
}
Capture 'eng-4-arabic'
Beat ('  arabic reply: [' + $reply2 + ']')
Verdict 'E a reply came back to the Egyptian Arabic question' ([bool]$reply2) $(if ($reply2) { $reply2 } else { 'nothing in 300 s' })
Verdict 'E the Arabic reply names Cairo' ([bool]((Norm $reply2).Contains((Norm $ArA)))) ('looked for [' + $ArA + '] in [' + $reply2 + '], compared after normalising alef, ta marbuta and diacritics')
$hasArabic = [bool]($reply2 -match '[\u0600-\u06FF]')
Verdict 'FINDING the answer to an Arabic question came back in Arabic' $hasArabic ('reply: [' + $reply2 + ']')


Beat 'L1: Desktop Infinity 105 on the same machine, with the AI engine still up'
$dz = Join-Path $env:RUNNER_TEMP 'desk.zip'
Get-Pkg $DeskUrl $DeskSha $dz | Out-Null
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Expand-Archive -Path $dz -DestinationPath $droot -Force
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $droot 'Setup.cmd') + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'l-install.txt')
Verdict 'Desktop 105 installed' ($p.ExitCode -eq 0) ('Setup.cmd /install infinity /quiet exit code ' + $p.ExitCode)
$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
$w = $null; $deskPid = 0; $t = 0
while ($t -lt 180 -and -not $w) {
  Start-Sleep -Seconds 3; $t += 3
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $x = App-Win $pp.Id '(?i)^ryxo\s*-\s'
    if ($x) { $w = $x; $deskPid = $pp.Id; Beat ('  desktop frame after ' + $t + ' s, [' + $x.Current.Name + '], pid ' + $pp.Id); break }
  }
}
if (-not $w) { Beat 'HARNESS FAULT: no desktop window'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4
$aiStill = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^llama' })
$aiLis = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort.ToString() -eq $portFromLog })
Verdict 'the AI engine is still up when Desktop looks for it' ($aiStill.Count -gt 0 -and $aiLis.Count -gt 0) ('llama processes ' + $aiStill.Count + ', listeners on ' + $portFromLog + ': ' + $aiLis.Count)

Beat 'L2: does Desktop find RYXO AI on its own, and what does it say'
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
Capture 'link-1-assistant'
foreach ($x in (@(Page-Text $w) | Where-Object { $_ -match '(?i)linked|ryxo ai|answering|built-in|engine' } | Select-Object -Unique)) { Beat ('    ' + $x) }
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager' | Out-Null
Start-Sleep -Seconds 3
Capture 'link-2-integration'
Beat '  the Integration Manager page, verbatim:'
foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
Rec ('integration page: ' + ((@(Page-Text $w) | Select-Object -Unique) -join ' || '))
$found = (@(Page-Text $w) -join ' || ') -match '(?i)linked to RYXO AI'
Verdict 'Desktop found RYXO AI without a picker' $found ('the page says: ' + $(if ($found) { 'linked to RYXO AI' } else { 'no "linked to RYXO AI" line' }))
$sharedOut = Join-Path $env:APPDATA 'Ryxo\shared\outbox'
$sharedIn = Join-Path $env:APPDATA 'Ryxo\shared\inbox'
foreach ($d in @($sharedOut, $sharedIn)) {
  if (Test-Path $d) { Beat ('  ' + $d + ': ' + (@(Get-ChildItem $d -File -ErrorAction SilentlyContinue).Count) + ' file(s)') } else { Beat ('  ' + $d + ': no such folder') }
}

Beat 'L3: press Connect to RYXO AI'
$conn = Find-Like $w '(?i)^connect to ryxo ai$' 'Button'
if (-not $conn) { Beat 'HARNESS FAULT: no Connect to RYXO AI button'; Rec 'no connect button'; exit 1 }
Press1 $w $conn 'Connect to RYXO AI' | Out-Null
Start-Sleep -Seconds 25
Capture 'link-3-after-connect'
$page2 = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
Beat '  the page after Connect, verbatim:'
foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
Rec ('after connect: ' + $page2)
$linkedNow = ($page2 -match '(?i)connected' -and $page2 -notmatch '(?i)not connected' -and $page2 -notmatch '(?i)did not answer')
Verdict 'Desktop Connect succeeded' $linkedNow $(if ($linkedNow) { 'the page reports connected' } else { 'the page does not report connected' })
$deskPort = ''
foreach ($l in (AppLog '(?i)port|127\.0\.0\.1|connect|listen|pair' 80)) {
  Beat ('    desktop log: ' + $l)
  $pm2 = [regex]::Match($l, '127\.0\.0\.1:([0-9]+)')
  if ($pm2.Success) { $deskPort = $pm2.Groups[1].Value }
}
if ($deskPort) { Verdict 'the port Desktop used is the one the AI listens on' ($deskPort -eq $portFromLog) ('desktop ' + $deskPort + ' vs AI ' + $portFromLog) }
else { Beat '  Desktop logged no port, so the port it used is not readable from its log'; Rec 'desktop port unknown' }

Beat 'L4: ask from Desktop and see whether the AI engine answers'
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
$bd = @(Page-Text $w)
$askedD = Ask $w $Question 'desktop ask'
Beat ('  asked from Desktop: ' + $askedD)
$replyD = ''; $t = 0
while ($t -lt 300 -and -not $replyD) {
  Start-Sleep -Seconds 10; $t += 10
  $nd = @(Page-Text $w | Where-Object { $bd -notcontains $_ -and $_.Trim().Length -gt 11 -and $_ -ne $Question })
  if ($nd.Count -gt 0) { $replyD = ($nd -join ' || ') }
  Beat ('  at ' + $t + ' s: ' + $(if ($nd.Count) { ($nd -join ' || ') } else { 'nothing yet' }))
}
Capture 'link-4-desktop-reply'
Beat ('  the reply Desktop gave: [' + $replyD + ']')
Rec ('desktop reply: ' + $replyD)
foreach ($l in (AppLog '(?i)assistant|answered|engine|built-in|ryxo ai|link' 40)) { Beat ('    desktop log: ' + $l) }
$ailogPath = AiLogPath
$aiNew = @()
if ($ailogPath) { $aiNew = @(Get-Content $ailogPath -ErrorAction SilentlyContinue | Select-Object -Last 40) }
Beat '  the AI log, last 40 lines, for any sign it was asked at this moment:'
foreach ($l in $aiNew) { Beat ('    ai: ' + $l) }
$aiAsked = @($aiNew | Where-Object { $_ -match '(?i)ask|question|prompt|answer|request' }).Count
Verdict 'the AI log shows it was asked' ($aiAsked -gt 0) ($aiAsked.ToString() + ' line(s) mentioning ask/question/answer')

Beat 'L5: the reverse direction, through the shared folders'
foreach ($d in @($sharedOut, $sharedIn)) {
  if (Test-Path $d) {
    $files = @(Get-ChildItem $d -File -Recurse -ErrorAction SilentlyContinue)
    Beat ('  ' + $d + ': ' + $files.Count + ' file(s)')
    foreach ($f in $files) { Beat ('    ' + $f.FullName + ' ' + $f.Length + ' bytes') }
  } else { Beat ('  ' + $d + ': no such folder') }
}
$aiShared = Join-Path $env:APPDATA 'RYXO AI\shared'
foreach ($d in @((Join-Path $aiShared 'outbox'), (Join-Path $aiShared 'inbox'))) {
  if (Test-Path $d) {
    $files = @(Get-ChildItem $d -File -Recurse -ErrorAction SilentlyContinue)
    Beat ('  ' + $d + ': ' + $files.Count + ' file(s)')
    foreach ($f in $files) { Beat ('    ' + $f.FullName + ' ' + $f.Length + ' bytes') }
  } else { Beat ('  ' + $d + ': no such folder') }
}

Beat 'L6: with the AI closed, what does Desktop say'
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' -and $_.Id -ne $deskPid })) { try { $pp.Kill(); Beat ('  killed ' + $pp.ProcessName + ' pid ' + $pp.Id) } catch { } }
Start-Sleep -Seconds 5
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after the AI closed' | Out-Null
Start-Sleep -Seconds 3
$bc = @(Page-Text $w)
$askedC = Ask $w $Question 'after the AI closed'
$replyC = ''; $t = 0
while ($t -lt 180 -and -not $replyC) {
  Start-Sleep -Seconds 10; $t += 10
  $nc = @(Page-Text $w | Where-Object { $bc -notcontains $_ -and $_.Trim().Length -gt 11 -and $_ -ne $Question })
  if ($nc.Count -gt 0) { $replyC = ($nc -join ' || ') }
  Beat ('  at ' + $t + ' s: ' + $(if ($nc.Count) { ($nc -join ' || ') } else { 'nothing yet' }))
}
Capture 'link-5-ai-closed'
Beat ('  with the AI closed, Desktop said: [' + $replyC + ']')
Rec ('after AI closed: ' + $replyC)
Verdict 'with the AI closed Desktop answers instead of hanging' ([bool]$replyC) $(if ($replyC) { $replyC } else { 'nothing in 180 s' })

Beat 'E8: the whole log this run added'
foreach ($l in (LogFrom $logPath $logSkip)) { Beat ('    ai: ' + $l) }
Rec ('verdicts: ' + ($Verdicts -join '; '))
$engineOk = ($Verdicts -contains 'B a llama-server process exists after the press=PASS') -and ($Verdicts -contains 'C a TCP connect to 127.0.0.1:port succeeds=PASS')
if (-not $engineOk) { Beat 'ENGINE: NOT STARTED - the press did not put an engine on a port, so nothing downstream can be read as a working AI'; Rec 'ENGINE NOT STARTED' }
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' })) { try { $pp.Kill() } catch { } }
Beat 'done'
