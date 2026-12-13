<#
Does RYXO Desktop write its shared-folder link entry at startup, or only when the
Integration Manager page is built? One clean machine, one install, one launch:
  W0 install Desktop Infinity (bridge-test cut), then delete
     C:\Users\<name>\.local\share\ryxo-ecosystem entirely
  W1 launch and touch nothing: poll that folder from the moment of launch, and record
     the time the window appeared and the time any .link file first appeared
  W2 only then open the Integration Manager, and look again: did the entry exist
     before the page, or did opening the page create it
No AI app is installed or started. Every reading is a file listing with names, sizes and
timestamps, the window time, or an inspected screenshot.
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


function Get-PkgToken([string]$url, [string]$sha, [string]$dest) {
  $tok = [string]$env:PKG_TOKEN
  if (-not $tok) { $tok = [string]$env:RYXO_READ_TOKEN }
  if (-not $tok) { Beat 'HARNESS FAULT: no token in the environment for a draft package'; exit 1 }
  $probe = @('-s', '-o', 'NUL', '-w', '%{http_code} %{redirect_url}', '-H', ('Authorization: Bearer ' + $tok), '-H', 'Accept: application/octet-stream', $url)
  $line = (& curl.exe @probe) -join ''
  $code = ($line -split ' ')[0]
  $loc = ''
  if ($line -match '^\d+\s+(\S+)$') { $loc = $Matches[1] }
  Beat ('  github answered ' + $code + ' for the draft package')
  if ($loc) { Beat ('  the download location: ' + ($loc -replace '\?.*$', '') + ' (query stripped)'); & curl.exe -s -L -o $dest $loc }
  else { Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 1800 -Headers @{ 'Authorization' = ('token ' + $tok); 'Accept' = 'application/octet-stream' } }
  if (-not (Test-Path $dest)) { Beat 'HARNESS FAULT: the draft package produced no file'; exit 1 }
  $len = (Get-Item $dest).Length
  $h = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
  Beat ('  fetched ' + $len + ' bytes, sha256 ' + $h + ', expected ' + $sha + ', matches: ' + ($h -eq ([string]$sha).Trim().ToLower()))
  if ($h -ne ([string]$sha).Trim().ToLower()) { Beat 'HARNESS FAULT: the package does not match the sha256 I was given'; exit 1 }
}
function EcoFiles([string]$dir) {
  if (-not (Test-Path $dir)) { return @() }
  return @(Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Sort-Object Name)
}
function EcoLine([string]$dir) {
  $fs = EcoFiles $dir
  if ($fs.Count -eq 0) { return 'nothing' }
  return (($fs | ForEach-Object { $_.Name + ' ' + $_.Length + ' bytes, written ' + $_.LastWriteTime.ToString('HH:mm:ss.fff') }) -join '; ')
}

Beat ('W0: does Desktop write its ecosystem entry before any page opens, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$dz = Join-Path $env:RUNNER_TEMP 'desk-bridge.zip'
Get-PkgToken $DeskUrl $DeskSha $dz
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Expand-Archive -Path $dz -DestinationPath $droot -Force
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $droot 'Setup.cmd') + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'l-install.txt')
Verdict 'Desktop installed' ($p.ExitCode -eq 0) ('Setup.cmd /install infinity /quiet exit code ' + $p.ExitCode)

$ecoRoot = Join-Path $env:USERPROFILE '.local\share\ryxo-ecosystem'
$ecoLink = Join-Path $ecoRoot 'link'
if (Test-Path $ecoRoot) { Beat ('  the folder was there after the install: [' + (EcoLine $ecoLink) + ']'); Remove-Item $ecoRoot -Recurse -Force; Beat ('  removed ' + $ecoRoot) }
else { Beat ('  ' + $ecoRoot + ' did not exist after the install') }
Start-Sleep -Seconds 2
Beat ('  before the launch, [' + $ecoLink + '] holds: ' + (EcoLine $ecoLink))
Verdict 'the shared ecosystem folder is gone before the launch' (-not (Test-Path $ecoRoot)) ('exists: ' + (Test-Path $ecoRoot))

$inst = Join-Path $env:LOCALAPPDATA 'Ryxo'
$bat = @(Get-ChildItem $inst -Recurse -File -Include 'ryxo.bat' -ErrorAction SilentlyContinue | Sort-Object FullName)
if ($bat.Count -eq 0) { Beat 'HARNESS FAULT: no ryxo.bat after the install'; exit 1 }
$launchAt = Get-Date
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat[0].FullName + '"')) -WorkingDirectory $bat[0].DirectoryName | Out-Null
Beat ('W1: launched at ' + $launchAt.ToString('HH:mm:ss.fff') + ', and from here nothing touches the window')

$w = $null; $winAt = $null; $firstFileAt = $null; $firstFileWhat = ''
$t = 0
while ($t -lt 180) {
  Start-Sleep -Seconds 1; $t += 1
  $now = EcoFiles $ecoLink
  if ($now.Count -gt 0 -and -not $firstFileAt) {
    $firstFileAt = Get-Date
    $firstFileWhat = EcoLine $ecoLink
    Beat ('  a link entry appeared at ' + $firstFileAt.ToString('HH:mm:ss.fff') + ', ' + [int](($firstFileAt - $launchAt).TotalSeconds) + ' s after the launch and ' + $(if ($winAt) { [int](($firstFileAt - $winAt).TotalSeconds).ToString() + ' s after the window' } else { 'before any window was seen' }) + ': ' + $firstFileWhat)
    Rec ('first link entry: ' + $firstFileWhat + ' at ' + $firstFileAt.ToString('HH:mm:ss.fff'))
  }
  if (-not $w) {
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
      $x = App-Win $pp.Id '(?i)^ryxo\s*-\s'
      if ($x) { $w = $x; $winAt = Get-Date; Beat ('  the window appeared at ' + $winAt.ToString('HH:mm:ss.fff') + ', ' + [int](($winAt - $launchAt).TotalSeconds) + ' s after the launch, [' + $x.Current.Name + '], pid ' + $pp.Id); break }
    }
  }
  if ($w -and $winAt -and ((Get-Date) - $winAt).TotalSeconds -ge 20) { break }
}
if (-not $w) { Beat 'HARNESS FAULT: no desktop window'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 2
Capture 'write-1-window-untouched' | Out-Null
Beat ('  twenty seconds after the window, with the page never opened, [' + $ecoLink + '] holds: ' + (EcoLine $ecoLink))
Verdict 'a link entry exists before the Integration Manager was ever opened' ($firstFileAt -ne $null) $(if ($firstFileAt) { 'it appeared at ' + $firstFileAt.ToString('HH:mm:ss.fff') + ', ' + $(if ($winAt) { [int](($firstFileAt - $winAt).TotalSeconds).ToString() + ' s after the window appeared' } else { 'before the window appeared' }) + ': ' + $firstFileWhat } else { 'nothing in ' + $ecoLink + ' for the whole 20 s after the window, with the page never opened' })
$before = EcoLine $ecoLink

Beat 'W2: now open the Integration Manager and look again'
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager' | Out-Null
Start-Sleep -Seconds 6
Capture 'write-2-after-page' | Out-Null
$after = EcoLine $ecoLink
Beat ('  after the page was opened, [' + $ecoLink + '] holds: ' + $after)
Rec ('after page: ' + $after)
Verdict 'opening the Integration Manager changed the folder' ($after -ne $before) $(if ($after -ne $before) { 'before: ' + $before + ' | after: ' + $after } else { 'unchanged: ' + $after })
foreach ($x in (@(Page-Text $w) | Where-Object { $_ -match '(?i)linked|LINK FILE|outbox|inbox|not connected|connected' } | Select-Object -Unique)) { Beat ('    ' + $x) }

Beat 'W3: the app log lines this run added that mention the link'
$deskLog = ''
foreach ($base in @((Join-Path $env:APPDATA 'Ryxo'), (Join-Path $env:LOCALAPPDATA 'Ryxo'))) { if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Filter 'ryxo.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0 -and -not $deskLog) { $deskLog = $c[0].FullName } } }
Beat ('  the desktop log: ' + $(if ($deskLog) { $deskLog } else { 'not found' }))
if ($deskLog) { foreach ($l in (LogFrom $deskLog 0 | Where-Object { $_ -match '(?i)link|ecosystem' })) { Beat ('    log: ' + $l); Rec ('log: ' + $l) } }
Rec ('verdicts: ' + ($Verdicts -join '; '))
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' })) { try { $pp.Kill() } catch { } }
Beat 'done'
