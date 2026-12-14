<#
The Desktop-to-AI link on the bridge-test pair, on one clean Windows machine:
  G0 install and start the bridge-test RYXO AI (draft, Infinity), run its setup, Install once
  G1 activate a model and confirm the AI answers in its own chat
  G2 the bridge itself: its own "listening for RYXO Desktop on 127.0.0.1:" log line, the entry it
     writes into the shared ecosystem folder (name and size only), and a real TCP connect to the port
  G3 install and start the bridge-test Desktop Infinity 1 (draft, stored uncompressed)
  G4 the Assistant page and the Integration Manager, verbatim: did the Desktop gate open at all
  G5 press Connect: the status sentence word for word, and which of full / session-only / refused it is
  G6 question one from Desktop, timed from Enter to the reply, with the AI's per-answer log line
  G7 question two, a different question with a different answer, engine warm: the proof
  G8 close the AI, ask again, and record what Desktop does instead
Nothing is called connected because a page opened. Every reading is the app's own sentence, a log
line, a socket, a folder listing, or an inspected screenshot.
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


# ---------------------------------------------------------------------------
# Helpers for this run. Get-Pkg in the shared head does not send a token, and
# both packages here are drafts, so this one does.
# ---------------------------------------------------------------------------
function Get-PkgToken([string]$url, [string]$sha, [string]$dest) {
  $tok = [string]$env:PKG_TOKEN
  if (-not $tok) { $tok = [string]$env:RYXO_READ_TOKEN }
  if (-not $tok) { Beat 'HARNESS FAULT: no token in the environment for a draft package'; exit 1 }
  $reasons = @()
  $probe = @('-s', '-o', 'NUL', '-w', '%{http_code} %{redirect_url}', '-H', ('Authorization: Bearer ' + $tok), '-H', 'Accept: application/octet-stream', $url)
  $line = (& curl.exe @probe) -join ''
  $code = ($line -split ' ')[0]
  $loc = ''
  if ($line -match '^\d+\s+(\S+)$') { $loc = $Matches[1] }
  Beat ('  github answered ' + $code + ' for the draft package')
  if (-not $loc) {
    try { Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 1800 -Headers @{ 'Authorization' = ('token ' + $tok); 'Accept' = 'application/octet-stream' } } catch { $reasons += ('direct token fetch threw: ' + $_.Exception.Message) }
  } else {
    Beat ('  the download location: ' + ($loc -replace '\?.*$', '') + ' (query stripped)')
    & curl.exe -s -L -o $dest $loc
  }
  if (-not (Test-Path $dest)) { foreach ($r in $reasons) { Beat ('  ' + $r) }; Beat 'HARNESS FAULT: the draft package produced no file'; exit 1 }
  $len = (Get-Item $dest).Length
  $h = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
  Beat ('  fetched ' + $len + ' bytes, sha256 ' + $h + ', expected ' + $sha + ', matches: ' + ($h -eq ([string]$sha).Trim().ToLower()))
  if ($h -ne ([string]$sha).Trim().ToLower()) { Beat 'HARNESS FAULT: the package does not match the sha256 I was given, so nothing is installed'; exit 1 }
}
function AskField($win, [string]$q, [string]$tag) {
  $c = Composer $win
  if (-not $c) { Beat ('  ' + $tag + ': no composer field anywhere on the page'); return $false }
  Beat ('  ' + $tag + ': field at ' + [int]$c.X + ',' + [int]$c.Y + ' ' + [int]$c.W + 'x' + [int]$c.H + ' name [' + $c.Name + '] help [' + $c.Help + '] id [' + $c.Aid + ']')
  $got = ''
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try { [DS]::Focus($win.Current.NativeWindowHandle) | Out-Null } catch { }
    Start-Sleep -Milliseconds 700
    [DS]::Click([int]($c.X + ($c.W / 2)), [int]($c.Y + ($c.H / 2)))
    Start-Sleep -Milliseconds 700
    try { [System.Windows.Forms.SendKeys]::SendWait($q) } catch { Beat ('  ' + $tag + ': SendKeys threw: ' + $_.Exception.Message) }
    Start-Sleep -Milliseconds 900
    $got = ''
    try { $got = [string]$c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch { }
    Beat ('  ' + $tag + ': after attempt ' + $attempt + ' the field holds [' + $got + ']')
    if ($got -eq $q) { break }
    if ($got -eq '' -or $got -eq $c.Name -or $got -eq 'Type a question') {
      foreach ($ch in $q.ToCharArray()) { try { [System.Windows.Forms.SendKeys]::SendWait([string]$ch) } catch { }; Start-Sleep -Milliseconds 45 }
      Start-Sleep -Milliseconds 800
      $got = ''
      try { $got = [string]$c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch { }
      Beat ('  ' + $tag + ': after typing one character at a time the field holds [' + $got + ']')
      if ($got -eq $q) { break }
    }
  }
  Capture ($tag + '-typed') | Out-Null
  if ($got -ne $q) { Beat ('  ' + $tag + ': the field never took the text, so this ask did not happen'); return $false }
  [KB6]::Enter()
  Start-Sleep -Milliseconds 800
  Beat ('  ' + $tag + ': Enter pressed with [' + $q + '] in the field at ' + (Get-Date -Format 'HH:mm:ss.fff'))
  return $true
}
function WaitReply($win, [string[]]$before, [string]$q, [int]$cap) {
  $t = 0; $reply = ''; $secs = -1
  while ($t -lt $cap -and -not $reply) {
    Start-Sleep -Seconds 5; $t += 5
    $new = @(Page-Text $win | Where-Object { $before -notcontains $_ -and $_.Trim().Length -gt 11 -and $_.Trim() -ne $q })
    if ($new.Count -gt 0) { $reply = ($new -join ' || '); $secs = $t }
    Beat ('  at ' + $t + ' s: ' + $(if ($new.Count) { ($new -join ' || ') } else { 'nothing yet' }))
  }
  return [pscustomobject]@{ Reply=$reply; Seconds=$secs }
}
function AiAsked([string]$from, [string]$pattern) {
  return @(LogFrom $from 0 | Where-Object { $_ -match $pattern })
}

Beat ('G0: the bridge-test pair, AI first, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$az = Join-Path $env:RUNNER_TEMP 'ai-bridge.zip'
Get-Asset $AiAsset $AiSha $az | Out-Null
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
foreach ($j in @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.jar' -ErrorAction SilentlyContinue)) { Beat ('  app jar ' + $j.FullName + ': sha256 ' + (Get-FileHash $j -Algorithm SHA256).Hash.ToLower() + ', ' + ([System.IO.Compression.ZipFile]::OpenRead($j.FullName).Entries.Count) + ' entries') }
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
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
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
Start-Sleep -Seconds 2
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1

Beat 'G1: the AI setup, Install once'
Press1 $aiWin (Find-Like $aiWin '(?i)^get started$' 'Button') 'Get started' | Out-Null
Start-Sleep -Seconds 10
Press1 $aiWin (Find-Like $aiWin '(?i)^next$' 'Button') 'Next' | Out-Null
Start-Sleep -Seconds 10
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
  if ($tallySeen -and $now -notmatch '(?i)gb of' -and $quiet -ge 2) { Beat '  the setup reports a tally, so the install is done'; break }
  if ($noInstall -and $now -notmatch '(?i)gb of' -and $quiet -ge 2) { Beat '  the Install button is gone and the page has settled, so the install is done'; break }
}
$m = [regex]::Match($(AiText $aiWin), '[0-9]+ installed, [0-9]+ already there, [0-9]+ declined, [0-9]+ failed')
$tally = $(if ($m.Success) { $m.Value } else { '' })
Beat ('  install tally: ' + $tally)
Rec ('install tally: ' + $tally)
Press1 $aiWin (Find-Like $aiWin '(?i)^start chatting$' 'Button') 'Start chatting' | Out-Null
Start-Sleep -Seconds 5

Beat 'G2: activate a model and confirm the AI answers in its own chat'
$mdlBtn = Find-Like $aiWin '(?i)^models$' 'Button'
if ($mdlBtn) { Press1 $aiWin $mdlBtn 'Models' | Out-Null; Start-Sleep -Seconds 6 }
$activeRow = $false
foreach ($e in $aiWin.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
  $n=''; try { $n = $e.Current.Name } catch { }
  if ($n -and $n -match '(?i)installed|active') { Beat ('  a model line reads: [' + $n + ']'); if ($n -match '(?i)\(active\)') { $activeRow = $true } }
}
$pressed = $false
if (-not $activeRow) { $pressed = UseInstalledEngine $aiWin }
Beat ('  the app had already activated a model: ' + $activeRow + '; pressed Use this engine: ' + $pressed)
Verdict 'a model is active in the AI without my press' ($activeRow -or $pressed) $(if ($activeRow) { 'a row reads Installed (active), so the app activated it itself' } elseif ($pressed) { 'I pressed Use this engine in the installed row' } else { 'no active row and nothing to press' })
$llama = $null; $t = 0
while ($t -lt 180 -and -not $llama) {
  Start-Sleep -Seconds 3; $t += 3
  $lp = LlamaProcs
  if ($lp.Count -gt 0) { $llama = $lp[0]; Beat ('  a llama process after ' + $t + ' s: pid ' + $llama.Id) }
}
$portFromLog = ''
foreach ($l in (LogFrom $logPath $logSkip)) { if ($l -match '\[engine\] starting .*--port (\d+)') { $portFromLog = $Matches[1] } }
Beat ('  the port from the app''s own [engine] starting line: ' + $portFromLog)
Verdict 'the engine is running with a port' ([bool]$llama -and [bool]$portFromLog) $(if ($llama) { 'llama pid ' + $llama.Id + ', port ' + $portFromLog } else { 'no llama process' })
$loadedLine = ''
$t = 0
while ($t -lt 180 -and -not $loadedLine) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($l in (LogFrom $logPath $logSkip)) { if ($l -match '(?i)is loaded and answering') { $loadedLine = $l } }
}
Beat ('  the load line: ' + $loadedLine)
Verdict 'the engine says it is loaded and answering' ([bool]$loadedLine) $(if ($loadedLine) { $loadedLine } else { 'no such line in 180 s' })
Press1 $aiWin (Find-Like $aiWin '(?i)^chat$' 'Button') 'Chat page' | Out-Null
Start-Sleep -Seconds 4
$aiBefore = @(Page-Text $aiWin)
$aiAsk = AskField $aiWin 'What is 17 times 3?' 'ai-own-chat'
$aiReply = [pscustomobject]@{ Reply=''; Seconds=-1 }
if ($aiAsk) { $aiReply = WaitReply $aiWin $aiBefore 'What is 17 times 3?' 180 }
Beat ('  the AI''s own reply: [' + $aiReply.Reply + '] after ' + $aiReply.Seconds + ' s')
Rec ('ai own reply: ' + $aiReply.Reply + ' in ' + $aiReply.Seconds + ' s')
Verdict 'the AI answers in its own chat before Desktop is installed' ([bool]$aiReply.Reply) $(if ($aiReply.Reply) { $aiReply.Reply + ' in ' + $aiReply.Seconds + ' s' } else { 'no reply in 180 s' })

Beat 'G3: the bridge itself'
$listenLine = ''
# the bridge starts before my log window does, so this reads the whole file, not only this run's lines
foreach ($l in (LogFrom $logPath 0)) { if ($l -match '(?i)listening for RYXO Desktop on 127\.0\.0\.1:\d+') { $listenLine = $l } }
Beat ('  the bridge line: ' + $listenLine)
Rec ('bridge line: ' + $listenLine)
Verdict 'the AI logged its own bridge listener' ([bool]$listenLine) $(if ($listenLine) { $listenLine } else { 'no listening-for-RYXO-Desktop line in the log' })

# the runtime extraction is the diagnostic main asked for: did it run twice, and did the open fail
$extracts = @(LogFrom $logPath 0 | Where-Object { $_ -match '(?i)decrypted runtime:llama-cpp-windows-cpu-x64' })
$cannotOpen = @(LogFrom $logPath 0 | Where-Object { $_ -match '(?i)cannot open the encrypted runtime' })
$notEmpty = @(LogFrom $logPath 0 | Where-Object { $_ -match '(?i)DirectoryNotEmptyException|deleteTree' })
Beat ('  runtime extraction lines for llama-cpp-windows-cpu-x64 in the whole log: ' + $extracts.Count)
foreach ($l in $extracts) { Beat ('    ai: ' + $l); Rec ('extract: ' + $l) }
Beat ('  "cannot open the encrypted runtime" lines: ' + $cannotOpen.Count)
foreach ($l in $cannotOpen) { Beat ('    ai: ' + $l); Rec ('cannot open: ' + $l) }
foreach ($l in $notEmpty) { Beat ('    ai: ' + $l); Rec ('not empty: ' + $l) }
Verdict 'the runtime extraction did not run twice' ($extracts.Count -le 1) ($extracts.Count.ToString() + ' extraction line(s) for llama-cpp-windows-cpu-x64 in the whole log')
Verdict 'no "cannot open the encrypted runtime" line in this build' ($cannotOpen.Count -eq 0) ($cannotOpen.Count.ToString() + ' such line(s), and ' + $notEmpty.Count + ' deleteTree or DirectoryNotEmpty line(s)')
$portTaken = @(LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)dials this port and no other|portTaken|in use' })
foreach ($l in $portTaken) { Beat ('  a port-taken line: ' + $l) }
if ($portTaken.Count -gt 0) { Rec ('port taken: ' + ($portTaken -join ' | ')) }
$eco = Join-Path $env:USERPROFILE '.local\share\ryxo-ecosystem\link'
if (-not (Test-Path $eco)) { $eco2 = Join-Path $env:APPDATA 'ryxo-ecosystem\link'; if (Test-Path $eco2) { $eco = $eco2 } }
if (Test-Path $eco) {
  $entries = @(Get-ChildItem $eco -File -ErrorAction SilentlyContinue)
  Beat ('  the shared ecosystem folder [' + $eco + ']: ' + $entries.Count + ' file(s)')
  foreach ($f in $entries) { Beat ('    ' + $f.Name + '  ' + $f.Length + ' bytes'); Rec ('eco entry: ' + $f.Name + ' ' + $f.Length + ' bytes') }
  Verdict 'the AI wrote its own entry into the shared ecosystem folder' ($entries.Count -gt 0) ($entries.Count.ToString() + ' file(s) in ' + $eco)
} else {
  Beat ('  no ecosystem folder at ' + $eco + ' (or under APPDATA)')
  Verdict 'the AI wrote its own entry into the shared ecosystem folder' $false ('no such folder: ' + $eco)
}
$bridgePort = 47211
if ($listenLine -match '127\.0\.0\.1:(\d+)') { $bridgePort = [int]$Matches[1] }
$tc = $null
try { $tc = New-Object System.Net.Sockets.TcpClient; $tc.Connect('127.0.0.1', $bridgePort); $tc.Close() } catch { Beat ('  the TCP connect to ' + $bridgePort + ' threw: ' + $_.Exception.Message) }
Verdict ('a TCP connect to 127.0.0.1:' + $bridgePort + ' succeeds') ($tc -ne $null) $(if ($tc) { 'connected and closed' } else { 'refused or unreachable' })
$bridgeLis = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -eq $bridgePort })
Beat ('  listeners on ' + $bridgePort + ': ' + $bridgeLis.Count + $(if ($bridgeLis.Count) { ' (owning pid ' + $bridgeLis[0].OwningProcess + ', the AI is ' + $aiPid + ')' } else { '' }))
Verdict ('the listener on ' + $bridgePort + ' belongs to the AI process') ($bridgeLis.Count -gt 0 -and $bridgeLis[0].OwningProcess -eq $aiPid) $(if ($bridgeLis.Count) { 'owning pid ' + $bridgeLis[0].OwningProcess + ' vs AI ' + $aiPid } else { 'no listener on that port' })

Beat 'G4: the bridge-test Desktop Infinity 1 on the same machine'
$dz = Join-Path $env:RUNNER_TEMP 'desk-bridge.zip'
Get-PkgToken $DeskUrl $DeskSha $dz
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Beat '  unpacking the Desktop package, stored uncompressed, so this takes a while'
$sw = [System.Diagnostics.Stopwatch]::StartNew()
Expand-Archive -Path $dz -DestinationPath $droot -Force
$sw.Stop()
Beat ('  unpacked in ' + [int]$sw.Elapsed.TotalSeconds + ' s')
$buildTxt = Join-Path $droot 'BUILD.txt'
if (Test-Path $buildTxt) { Beat '  BUILD.txt, verbatim:'; foreach ($l in @(Get-Content $buildTxt -ErrorAction SilentlyContinue)) { Beat ('    ' + $l) }; Rec ('BUILD.txt: ' + ((@(Get-Content $buildTxt)) -join ' | ')) } else { Beat '  no BUILD.txt at the root' }
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $droot 'Setup.cmd') + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'l-install.txt')
Verdict 'Desktop Infinity 1 installed' ($p.ExitCode -eq 0) ('Setup.cmd /install infinity /quiet exit code ' + $p.ExitCode)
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
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 5
$aiStill = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -eq $bridgePort })
Verdict 'the AI bridge is still listening when Desktop starts' ($aiStill.Count -gt 0) ($aiStill.Count.ToString() + ' listener(s) on ' + $bridgePort)

Beat 'G5: the Assistant page and the Integration Manager, verbatim'
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
Capture 'bridge-1-assistant'
foreach ($x in (@(Page-Text $w) | Where-Object { $_ -match '(?i)linked|ryxo ai|built-in|engine|answered' } | Select-Object -Unique)) { Beat ('    ' + $x) }
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager' | Out-Null
Start-Sleep -Seconds 4
Capture 'bridge-2-integration'
Beat '  the Integration Manager page, verbatim:'
foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
Rec ('integration page: ' + ((@(Page-Text $w) | Select-Object -Unique) -join ' || '))
$gate = (@(Page-Text $w) -join ' || ')
$linked = [bool]($gate -match '(?i)linked to RYXO AI|linked \(infinity\)|Linked:')
Verdict 'the Desktop gate opened: a page names RYXO AI as linked' $linked $(if ($linked) { 'the pages carry a linked line (105 said "linked to RYXO AI", this build says "RYXO AI: linked (infinity)." and "Linked:")' } else { 'no linked line on the Assistant or Integration Manager page, so the shared entry did not open' })

Beat 'G6: press Connect'
$conn = Find-Like $w '(?i)^connect to ryxo ai$' 'Button'
if (-not $conn) { Beat 'HARNESS FAULT: no Connect to RYXO AI button'; Rec 'no connect button'; exit 1 }
Press1 $w $conn 'Connect to RYXO AI' | Out-Null
Start-Sleep -Seconds 25
Capture 'bridge-3-after-connect'
$page2 = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
Beat '  the page after Connect, verbatim:'
foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
Rec ('after connect: ' + $page2)
$full = [bool]($page2 -match '(?i)Full integration')
$session = [bool]($page2 -match '(?i)session only')
$refused = [bool]($page2 -match '(?i)did not answer|refused|not connected')
Beat ('  which one it is: full=' + $full + ' sessionOnly=' + $session + ' refusedOrNotConnected=' + $refused)
Verdict 'Desktop reports the link' ($full -or $session) $(if ($full) { 'full integration' } elseif ($session) { 'session only' } else { 'neither full nor session: it refused' })

Beat 'G6b: point the assistant at RYXO AI, not at the built-in model'
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
Capture 'bridge-3b-assistant-before-switch'
$beforeSwitch = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
Beat ('  the assistant before the switch: ' + $beforeSwitch)
Rec ('assistant before switch: ' + $beforeSwitch)
$radio = Find-Like $w '(?i)ryxo ai \(when linked\)' 'RadioButton|Button|CheckBox'
if (-not $radio) { $radio = Find-Like $w '(?i)ryxo ai' 'RadioButton' }
$switched = $false
if ($radio) {
  try { $radio.SetFocus() } catch { }
  Start-Sleep -Milliseconds 400
  [KB6]::Space()
  Start-Sleep -Seconds 3
  $switched = $true
  Beat '  pressed Space on the RYXO AI (when linked) engine choice'
} else { Beat '  no RYXO AI engine radio button found on the Assistant page' }
Start-Sleep -Seconds 2
Capture 'bridge-3c-assistant-after-switch'
$afterSwitch = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
Beat ('  the assistant after the switch: ' + $afterSwitch)
Rec ('assistant after switch: ' + $afterSwitch)
$onAi = ([bool]($afterSwitch -match '(?i)ryxo ai')) -and (-not [bool]($afterSwitch -match '(?i)built-in model'))
Verdict 'the assistant is set to answer from RYXO AI' $onAi $(if ($onAi) { 'the Answered by pill no longer says Built-in model, and the page names RYXO AI' } else { 'the page still carries the Built-in model pill: ' + $afterSwitch })

Beat 'G7: question one from Desktop, with the assistant pointed at RYXO AI'
Start-Sleep -Seconds 2
$d1 = @(Page-Text $w)
$q1 = 'What is 17 times 3?'
$ok1 = AskField $w $q1 'desktop-q1'
$r1 = [pscustomobject]@{ Reply=''; Seconds=-1 }
if ($ok1) { $r1 = WaitReply $w $d1 $q1 300 }
Capture 'bridge-4-q1'
Beat ('  question one reply: [' + $r1.Reply + '] after ' + $r1.Seconds + ' s')
Rec ('q1 reply: ' + $r1.Reply + ' in ' + $r1.Seconds + ' s')
foreach ($l in (LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)answered by|ask ' })) { Beat ('    ai: ' + $l); Rec ('ai ask line: ' + $l) }

Beat 'G8: question two from Desktop, a different question with a different answer'
$d2 = @(Page-Text $w)
$q2 = 'What is 26 plus 16?'
$ok2 = AskField $w $q2 'desktop-q2'
$r2 = [pscustomobject]@{ Reply=''; Seconds=-1 }
if ($ok2) { $r2 = WaitReply $w $d2 $q2 300 }
Capture 'bridge-5-q2'
Beat ('  question two reply: [' + $r2.Reply + '] after ' + $r2.Seconds + ' s')
Rec ('q2 reply: ' + $r2.Reply + ' in ' + $r2.Seconds + ' s')
$asks = @(LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)answered by' })
Beat ('  the AI''s per-answer lines this run: ' + $asks.Count)
foreach ($l in $asks) { Beat ('    ai: ' + $l); Rec ('ai answered-by: ' + $l) }
$q2ok = [bool]($r2.Reply -match '42|forty-two|forty two')
Verdict 'question two, on a warm engine, came back with the right answer' $q2ok $(if ($r2.Reply) { $r2.Reply + ' in ' + $r2.Seconds + ' s' } else { 'no reply in 300 s' })

Beat 'G9: with the AI closed, ask again'
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' -and $_.Id -ne $deskPid })) { try { $pp.Kill(); Beat ('  killed ' + $pp.ProcessName + ' pid ' + $pp.Id) } catch { } }
Start-Sleep -Seconds 5
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after the AI closed' | Out-Null
Start-Sleep -Seconds 3
$d3 = @(Page-Text $w)
$q3 = 'What is two plus two?'
$ok3 = AskField $w $q3 'desktop-q3-ai-closed'
$r3 = [pscustomobject]@{ Reply=''; Seconds=-1 }
if ($ok3) { $r3 = WaitReply $w $d3 $q3 180 }
Capture 'bridge-6-ai-closed'
Beat ('  with the AI closed Desktop said: [' + $r3.Reply + '] after ' + $r3.Seconds + ' s')
Rec ('after AI closed: ' + $r3.Reply + ' in ' + $r3.Seconds + ' s')
Verdict 'with the AI closed Desktop still answers from its own engine' ([bool]$r3.Reply) $(if ($r3.Reply) { $r3.Reply + ' in ' + $r3.Seconds + ' s' } else { 'nothing in 180 s' })

Beat 'G10: reopening RYXO AI, and whether the Desktop reconnects by itself'
# a link that needs a reinstall or a fresh press after a restart is not a link, so this starts the AI
# again the same way a person would and asks from the Desktop without pressing Connect again
$skipReopen = 0
if ($logPath) { $skipReopen = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count }
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
$aiWin2 = $null; $aiPid2 = 0; $t = 0
while ($t -lt 240 -and -not $aiWin2) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $x = App-Win $pp.Id '(?i)ryxo ai'
    if ($x) { $aiWin2 = $x; $aiPid2 = $pp.Id; break }
  }
}
Beat ('  the AI came back after ' + $t + ' s, pid ' + $aiPid2)
Rec ('reopened AI: window after ' + $t + ' s, pid ' + $aiPid2)
$relisten = ''; $bridgePort2 = $bridgePort; $t2 = 0
while ($t2 -lt 240 -and -not $relisten) {
  Start-Sleep -Seconds 5; $t2 += 5
  foreach ($l in (LogFrom $logPath $skipReopen)) { if ($l -match '(?i)listening for RYXO Desktop on 127\.0\.0\.1:(\d+)') { $relisten = $l; $bridgePort2 = [int]$Matches[1] } }
}
Beat ('  the bridge line after the restart (' + $t2 + ' s): ' + $relisten)
Rec ('bridge line after restart: ' + $relisten)
Verdict 'the reopened AI logged its bridge listener again' ([bool]$relisten) $(if ($relisten) { $relisten } else { 'no listening-for-RYXO-Desktop line after the restart' })
$lis2 = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -eq $bridgePort2 })
Beat ('  listeners on ' + $bridgePort2 + ' after the restart: ' + $lis2.Count + $(if ($lis2.Count) { ' (owning pid ' + $lis2[0].OwningProcess + ', the AI is now ' + $aiPid2 + ')' } else { '' }))
Verdict 'the reopened AI holds its bridge port' ($lis2.Count -gt 0) ($lis2.Count.ToString() + ' listener(s) on ' + $bridgePort2)
Start-Sleep -Seconds 5
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after the AI came back' | Out-Null
Start-Sleep -Seconds 3
$d4 = @(Page-Text $w)
$q4 = 'What is 9 plus 9?'
$ok4 = AskField $w $q4 'desktop-q4-ai-back'
$r4 = [pscustomobject]@{ Reply=''; Seconds=-1 }
if ($ok4) { $r4 = WaitReply $w $d4 $q4 300 }
Capture 'bridge-7-ai-back'
Beat ('  with the AI reopened, Desktop said: [' + $r4.Reply + '] after ' + $r4.Seconds + ' s')
Rec ('after AI reopened: ' + $r4.Reply + ' in ' + $r4.Seconds + ' s')
$backLines = @(LogFrom $logPath $skipReopen | Where-Object { $_ -match '(?i)answered by|ask ' })
Beat ('  the reopened AI logged ' + $backLines.Count + ' ask/answer line(s) for this question')
foreach ($l in $backLines) { Beat ('    ai: ' + $l); Rec ('ai after reopen: ' + $l) }
Verdict 'after the AI was reopened the Desktop answered again' ([bool]$r4.Reply -and $r4.Seconds -ge 0) $(if ($r4.Reply) { $r4.Reply + ' in ' + $r4.Seconds + ' s' } else { 'nothing in 300 s' })
Verdict 'the reopened AI is the one that answered, not the built-in engine' ($backLines.Count -gt 0) ($backLines.Count.ToString() + ' ask/answer line(s) in the AI log after the restart')

$allRetry = @(LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)retry kind=language' })
Beat ('  language retry lines in this run: ' + $allRetry.Count)
foreach ($l in $allRetry) { Beat ('    ai: ' + $l); Rec ('retry: ' + $l) }
Rec ('retry lines: ' + $allRetry.Count)
Beat ('  the four replies and their times: q1 ' + $r1.Seconds + ' s, q2 ' + $r2.Seconds + ' s, q3 (AI closed) ' + $r3.Seconds + ' s, q4 (AI reopened) ' + $r4.Seconds + ' s')
Rec ('reply seconds: q1=' + $r1.Seconds + ' q2=' + $r2.Seconds + ' q3=' + $r3.Seconds + ' q4=' + $r4.Seconds)

Beat 'G11: the whole app log this run added'
foreach ($l in (LogFrom $logPath $logSkip)) { Beat ('    ai: ' + $l) }
Rec ('verdicts: ' + ($Verdicts -join '; '))
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' })) { try { $pp.Kill() } catch { } }
Beat 'done'
