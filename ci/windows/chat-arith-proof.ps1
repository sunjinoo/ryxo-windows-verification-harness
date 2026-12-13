<#
Does RYXO AI's own chat window give the right short answer, where the probe gave a wrong one?
Main's reading of the probe's rows: every wrong answer ended in the right units digit and started
with 7 (42 came back as 72, 63 as 73, 51 as 71), and every answer that came back as a full
sentence was right. So this asks the app's own chat, not a probe, and captures each bubble:
  A install RYXO AI bridge-test4, run its setup once, let the engine load
  B ask each sum twice, one at a time, each ask in its own conversation so the second sample is
     not the model reading its own first answer back out of the context, and capture each answer
  C ask the same three in a single message, so the answer comes back as a sentence
The bubble text is the reading, recorded verbatim whatever its length: my earlier filters dropped
anything under 12 characters, and a bare "42" is two. If the chat shows 42, 63 and 51 while the
probe showed 72, 73 and 71, the fault is in the probe. If the chat also shows 72, 73 and 71, the
app is mangling short numeric answers.
#>
param(
  [string]$AiAsset = '', [string]$AiSha = '',
  [int]$CairoParagraphs = 0,
  [switch]$PressStop,
  [switch]$PressSend,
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



# the Arabic question, built from its code points so nothing in the file's encoding can change it:
# "إيه عاصمة مصر؟" - the capital of Egypt, asked the way he asks it
$ArCapital = -join (@(0x0625,0x064A,0x0647,0x20,0x0639,0x0627,0x0635,0x0645,0x0629,0x20,0x0645,0x0635,0x0631,0x061F) | ForEach-Object { [char]$_ })
$asks = @(
  [pscustomobject]@{ Tag = 'a1'; Text = 'What is 26 plus 16?'; Want = @('42'); Wrong = @('72') },
  [pscustomobject]@{ Tag = 'a2'; Text = 'What is 26 plus 16?'; Want = @('42'); Wrong = @('72') },
  [pscustomobject]@{ Tag = 'b1'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  [pscustomobject]@{ Tag = 'b2'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  [pscustomobject]@{ Tag = 'c1'; Text = 'What is 17 times 3?'; Want = @('51'); Wrong = @('71') },
  [pscustomobject]@{ Tag = 'd1'; Text = 'What is 26 plus 16? What is 100 minus 37? What is 17 times 3?'; Want = @('42','63','51'); Wrong = @('71','72','73') },
  # the language check: four repeats of one sum, each in its own conversation. The control answered
  # these in English, then English words, then Russian, so this is where a drift would show.
  [pscustomobject]@{ Tag = 'g1'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  [pscustomobject]@{ Tag = 'g2'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  [pscustomobject]@{ Tag = 'g3'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  [pscustomobject]@{ Tag = 'g4'; Text = 'What is 100 minus 37?'; Want = @('63'); Wrong = @('73') },
  # the direction he actually uses: Arabic in, Arabic out. An English answer to an Arabic
  # question is the same failure as a Russian answer to an English one.
  [pscustomobject]@{ Tag = 'h1'; Text = $ArCapital; Want = @(); Wrong = @() }
)
$labelWords = @('You','Copy','Lisa','Speak','Ready','Attach','Send','Stop reading','Speak replies','New conversation','Chat','Settings','Infinity edition','Lisa is thinking')
# a correct answer can come back in words rather than digits, so both are looked for
$wordFor = @{ '42' = 'forty-two'; '51' = 'fifty-one'; '63' = 'sixty-three'; '71' = 'seventy-one'; '72' = 'seventy-two'; '73' = 'seventy-three' }
function Win-Shot($win, [string]$tag) {
  try {
    $r = $win.Current.BoundingRectangle
    $x = [int]$r.Left; $y = [int]$r.Top; $w = [int]$r.Width; $h = [int]$r.Height
    if ($w -lt 200 -or $h -lt 200) { Beat ('  the window rect reads ' + $w + 'x' + $h + ', so the whole screen is captured instead'); return (Capture $tag) }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('chat-' + $tag + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  window capture ' + $tag + ': ' + $f + ' (' + $w + 'x' + $h + ' at ' + $x + ',' + $y + ')')
    Rec ('capture ' + $tag + ' ' + $f)
    return $f
  } catch { Beat ('  window capture ' + $tag + ' failed: ' + $_.Exception.Message); return (Capture $tag) }
}
function Lang([string]$t) {
  if ($t -match '[\u0400-\u04FF]') { return 'Cyrillic' }
  if ($t -match '[\u0600-\u06FF]') { return 'Arabic' }
  if ($t -match '[\u4E00-\u9FFF]') { return 'CJK' }
  return 'Latin'
}
function RoleTokens([string]$t) {
  # a chat-template role label printed inside the answer is a fault in its own right, so it gets
  # its own field: on the rebuilt build "assistant" and "user" came back as lines of a bubble
  $hits = @()
  foreach ($line in ($t -split "`r?`n")) {
    $l = $line.Trim()
    if ($l -match '^(?i)"?(user|assistant|system|tool)"?:?$') { $hits += $l }
  }
  return $hits
}
function Numbers([string]$t) {
  $out = @()
  foreach ($m in [regex]::Matches($t, '(?<![0-9])[0-9]{1,4}(?![0-9])')) { $out += $m.Value }
  return @($out | Select-Object -Unique)
}

Beat ('P0: the chat check, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$az = Join-Path $env:RUNNER_TEMP 'ai-test4.zip'
Get-Asset $AiAsset $AiSha $az | Out-Null
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
$aiJar = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.jar' -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($aiJar.Count -eq 0) { Beat 'HARNESS FAULT: no ryxo-ai.jar in the package'; exit 1 }
$aiDir = $aiJar[0].DirectoryName
$edition = Split-Path $aiDir -Leaf
Beat ('  app jar ' + $aiJar[0].FullName + ': sha256 ' + (Get-FileHash $aiJar[0].FullName -Algorithm SHA256).Hash.ToLower())
Beat ('  the edition folder in the package: ' + $edition)
Rec ('EDITION: ' + $edition)
Rec ('JAR SHA256: ' + (Get-FileHash $aiJar[0].FullName -Algorithm SHA256).Hash.ToLower())
Rec ('PACKAGE: ' + $AiAsset + ' sha256 ' + $AiSha)
$java = Join-Path $aiDir 'runtime\bin\java.exe'
Beat ('  the runtime in the package: ' + $java + ', present: ' + (Test-Path $java))
& $java -version 2>&1 | ForEach-Object { Beat ('    java: ' + $_) }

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
if ($logPath) { $logSkip = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count }
Beat ('  the AI log: ' + $logPath)
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
Start-Sleep -Seconds 2
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1

Beat 'P0b: the AI setup, Install once, so the model is on disk'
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
$loadedLine = ''
$t = 0
while ($t -lt 300 -and -not $loadedLine) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($l in (LogFrom $logPath $logSkip)) { if ($l -match '(?i)is loaded and answering') { $loadedLine = $l } }
}
Beat ('  the engine came up: ' + $loadedLine)
Rec ('load line: ' + $loadedLine)
$stateFile = Join-Path $env:APPDATA 'RYXO AI\models\.state.json'
if (Test-Path $stateFile) { Beat ('  the active model file: ' + (Get-Content $stateFile -Raw)) }
if (-not $loadedLine) { Beat '  no "is loaded and answering" line appeared; the asks below are still made and their answers are the reading' }

$chatResults = @()
foreach ($a in $asks) {
  Beat ('P1 ' + $a.Tag + ': asking [' + $a.Text + ']')
  Rec ('ASK ' + $a.Tag + ': ' + $a.Text)
  [DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
  Start-Sleep -Milliseconds 500
  [DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
  Start-Sleep -Seconds 1
  $chatBtn = Find-Like $aiWin '(?i)^chat$' 'Button'
  if ($chatBtn) { Press1 $aiWin $chatBtn 'Chat' | Out-Null; Start-Sleep -Seconds 3 }
  # every ask gets its own conversation: asking the same sum twice in one thread would put the
  # first answer in front of the model for the second, and then a repeat proves nothing
  $convsBefore = @(Page-Text $aiWin | Where-Object { $_ -match '(?i)^conversation ' })
  $nc = Find-Like $aiWin '(?i)^\+ new conversation$' 'Button'
  $fresh = $false
  if ($nc) { Press1 $aiWin $nc 'New conversation' | Out-Null; Start-Sleep -Seconds 4; $fresh = $true } else { Beat '  there is no New conversation button on the page' }
  $convsAfter = @(Page-Text $aiWin | Where-Object { $_ -match '(?i)^conversation ' })
  Beat ('  a fresh conversation before this ask: ' + $fresh + '; conversations before [' + ($convsBefore -join ', ') + '], after [' + ($convsAfter -join ', ') + ']')
  Rec ('FRESH ' + $a.Tag + ': ' + $fresh + '; conversations before [' + ($convsBefore -join ', ') + '], after [' + ($convsAfter -join ', ') + ']')
  $comp = Composer $aiWin
  if (-not $comp) { Beat '  HARNESS FAULT: no composer on the chat page, so this ask never happened'; Rec ('HARNESS FAULT: no composer at ' + $a.Tag); break }
  Beat ('  composer at ' + [int]$comp.X + ',' + [int]$comp.Y + ' ' + [int]$comp.W + 'x' + [int]$comp.H + ', name [' + $comp.Name + ']')
  $before = @(Page-Text $aiWin)
  $skip = 0; if ($logPath) { $skip = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count }
  Win-Shot $aiWin ($a.Tag + '-before') | Out-Null
  Ask2 $aiWin $comp $a.Text ('ask ' + $a.Tag) | Out-Null
  $echo = Echoed $aiWin $a.Text 20
  if (-not $echo) {
    $sb = Find-Like $aiWin '(?i)^send$' 'Button'
    if ($sb) { Press1 $aiWin $sb 'Send' | Out-Null; $echo = Echoed $aiWin $a.Text 15 }
  }
  Beat ('  the question is in the transcript: ' + $echo)
  Rec ('echo ' + $a.Tag + ': ' + $echo)
  if (-not $echo) { Rec ('HARNESS FAULT: the question text never appeared on the page at ' + $a.Tag) }
  # one Stop press, mid-answer, on the first ask only: nothing in this harness has ever pressed it,
  # and the build that ships has a retry behind it that must not fire silently
  $stopAtPress = ''
  $stopPressed = $false
  if (($PressStop -or $PressSend) -and $a.Tag -eq 'a1') {
    $t2 = 0; $streamed = $false
    while ($t2 -lt 90 -and -not $streamed) {
      Start-Sleep -Seconds 2; $t2 += 2
      $now2 = @(Page-Text $aiWin)
      $new2 = @($now2 | Where-Object { $before -notcontains $_ -and $_.Trim().Length -ge 1 } | Select-Object -Unique)
      if ($new2.Count -gt 0) {
        $streamed = $true
        $stopAtPress = (($new2 -join ' || ') -replace "`r?`n", ' / ')
        Beat ('  text is arriving at ' + $t2 + ' s: ' + $stopAtPress)
        Rec ('STOPPRE a1: at ' + $t2 + ' s the page showed: ' + $stopAtPress)
      }
    }
    foreach ($b in @(Controls $aiWin)) { Beat ('    button while answering: ' + $b); Rec ('STOPBTN ' + $b) }
    if ($PressSend) {
      # press Send while the answer is arriving: the sentence the app shows back is the reading
      $sendBtn = Find-Like $aiWin '(?i)^send$' 'Button'
      if ($sendBtn) {
        Press1 $aiWin $sendBtn 'Send (mid-answer)' | Out-Null
        $stopPressed = $true
        Beat '  pressed Send while the answer was arriving'
        Rec ('SENDPRESS a1: pressed [Send] at ' + (Get-Date -Format 'HH:mm:ss.fff') + '; the page showed: ' + $stopAtPress)
        Start-Sleep -Seconds 4
        $afterSend = @(Page-Text $aiWin | Select-Object -Unique)
        Beat ('  the page 4 s after that press: ' + (($afterSend -join ' || ') -replace "`r?`n", ' / '))
        Rec ('SENDAFTER a1: ' + (($afterSend -join ' || ') -replace "`r?`n", ' / '))
      } else {
        Beat '  there is no Send button on the page while it is answering'
        Rec 'SENDPRESS a1: no Send button on the page while it was answering'
      }
    } else {
      $stopBtn = Find-Like $aiWin '(?i)^(stop|stop generating|stop response|stop answering|stop writing)$' 'Button'
      if ($stopBtn) {
        $stopName = ''
        try { $stopName = $stopBtn.Current.Name } catch { }
        Press1 $aiWin $stopBtn 'Stop' | Out-Null
        $stopPressed = $true
        Beat ('  pressed Stop: [' + $stopName + ']')
        Rec ('STOPPRESS a1: pressed [' + $stopName + ']')
      } else {
        Beat '  there is no Stop button on the page while it is answering'
        Rec 'STOPPRESS a1: no Stop button on the page while it was answering; the buttons are listed above'
      }
    }
  }
  $t = 0; $stable = 0; $prev = ($before -join '|'); $saw = @()
  while ($t -lt 300) {
    Start-Sleep -Seconds 3; $t += 3
    $now = @(Page-Text $aiWin)
    $new = @($now | Where-Object { $before -notcontains $_ -and $_.Trim().Length -ge 1 -and $_ -ne $a.Text -and $labelWords -notcontains $_.Trim() })
    if ($new.Count -gt 0) { $saw = $new }
    $key = ($now -join '|')
    if ($key -eq $prev) { $stable++ } else { $stable = 0; $prev = $key }
    Beat ('  at ' + $t + ' s, ' + $new.Count + ' new element(s), stable ' + $stable + ': ' + $(if ($new.Count) { ($new -join ' || ') } else { 'nothing new' }))
    if ($new.Count -gt 0 -and $stable -ge 2 -and $t -ge 9) { break }
  }
  Win-Shot $aiWin ($a.Tag + '-after') | Out-Null
  $page = @(Page-Text $aiWin)
  $dump = Join-Path $OutDir ('chat-' + $a.Tag + '.txt')
  Set-Content -Path $dump -Value $page -Encoding utf8
  Beat ('  the whole page after the answer (' + $page.Count + ' element(s)), written to ' + $dump)
  Rec ('PAGE ' + $a.Tag + ': ' + ($page -join ' || '))
  $answer = ($saw -join ' || ')
  # the old build wrote two different sentences for the same thing; run 49096887412 showed the
  # second one on the spider question, and my first detector missed it
  $attrib = ''
  foreach ($pat in @('This was from the conversation[^\r\n|]*', '\(I used information from the conversation[^\r\n|]*')) {
    $am = [regex]::Match($answer, $pat)
    if ($am.Success) { $attrib = $am.Value.Trim(); break }
  }
  $answerOnly = $answer
  if ($attrib) { $answerOnly = ($answer -replace [regex]::Escape($attrib), '').Trim() }
  $form = $(if ($answerOnly -match '^[0-9]{1,6}$') { 'bare number' } else { 'sentence or other' })
  $nums = Numbers $answerOnly
  # a bubble can hold several lines; the record keeps them on one line so nothing after the
  # first newline is lost, and the page dump beside it keeps the layout as it was
  $flat = ($answer -replace "`r?`n", ' / ')
  $flatOnly = ($answerOnly -replace "`r?`n", ' / ')
  if ($stopPressed) { Rec ('STOPRESULT a1: text at the press [' + $stopAtPress + ']; final bubble [' + $flat + ']; the two are the same: ' + ($stopAtPress -eq $flat)) }
  Rec ('ANSWER ' + $a.Tag + ': ' + $flat)
  Rec ('ANSWER ONLY ' + $a.Tag + ': [' + $flatOnly + '] form: ' + $form)
  Rec ('ATTRIBUTION ' + $a.Tag + ': [' + $attrib + ']')
  $roles = @(RoleTokens $answer)
  Rec ('ROLETOKEN ' + $a.Tag + ': ' + $(if ($roles.Count) { ($roles -join ', ') } else { 'none' }))
  Verdict ($a.Tag + ' the bubble contains no chat-template role token') ($roles.Count -eq 0) $(if ($roles.Count) { 'found: ' + ($roles -join ', ') } else { 'none' })
  $lang = Lang $answerOnly
  Rec ('LANG ' + $a.Tag + ': ' + $lang + ' [' + $answerOnly + ']')
  Rec ('numbers in the answer itself at ' + $a.Tag + ': ' + ($nums -join ', '))
  if ($saw.Count -eq 0) {
    $lisaBefore = @($before | Where-Object { $_.Trim() -eq 'Lisa' }).Count
    $lisaAfter = @($page | Where-Object { $_.Trim() -eq 'Lisa' }).Count
    if ($lisaAfter -gt $lisaBefore) {
      Beat ('  an answer bubble exists with nothing in it: ' + $lisaBefore + ' Lisa label(s) before, ' + $lisaAfter + ' after')
      Rec ('EMPTY BUBBLE ' + $a.Tag + ': a bubble appeared with no text in it (' + $lisaBefore + ' Lisa label(s) before, ' + $lisaAfter + ' after)')
    }
    $stillThinking = [bool](@($page | Where-Object { $_ -match '(?i)thinking' }).Count -gt 0)
    # the page tree reports each text element twice, so the question as asked is two entries and a
    # second bubble holding the same text makes four: an echo is an answer, not a missing one
    $rawPage = @(Page-Text $aiWin)
    $qCopies = @($rawPage | Where-Object { $_.Trim() -eq $a.Text }).Count
    $echoAnswer = ($qCopies -ge 4)
    Beat ('  no new text after ' + $t + ' s; the page still says it is thinking: ' + $stillThinking + '; copies of the question on the page: ' + $qCopies + ' (an echo is four or more)')
    Rec ('NO ANSWER ' + $a.Tag + ': no new text after ' + $t + ' seconds; still thinking: ' + $stillThinking + '; question copies on the page: ' + $qCopies)
    if ($echoAnswer) {
      $saw = @($a.Text)
      Rec ('ECHO ' + $a.Tag + ': the bubble holds the question text itself, ' + $a.Text.Length + ' characters, so the model echoed the question')
    }
  }
  Verdict ($a.Tag + ' an answer appeared after the question') ($saw.Count -gt 0) $(if ($saw.Count) { $answer } else { 'no answer after ' + $t + ' seconds' })
  Verdict ($a.Tag + ' the bubble carries a line saying where the answer came from') ([bool]$attrib) $(if ($attrib) { $attrib } else { 'no attribution line' })
  $missing = @($a.Want | Where-Object { ($nums -notcontains $_) -and -not ($wordFor.ContainsKey($_) -and ($answerOnly.ToLower() -match [regex]::Escape($wordFor[$_]))) })
  Verdict ($a.Tag + ' the answer arithmetic gives is on the page (' + ($a.Want -join ' and ') + ')') ($missing.Count -eq 0) ('numbers seen: ' + ($nums -join ', ') + '; missing: ' + $(if ($missing.Count) { $missing -join ', ' } else { 'none' }))
  $bad = @($a.Wrong | Where-Object { $nums -contains $_ })
  Verdict ($a.Tag + ' the 7-prefixed answer the probe got is absent (' + ($a.Wrong -join ', ') + ')') ($bad.Count -eq 0) ('7-prefixed seen: ' + $(if ($bad.Count) { $bad -join ', ' } else { 'none' }))
  $added = @(LogFrom $logPath $skip)
  Beat ('  the AI log added ' + $added.Count + ' line(s) during this ask')
  foreach ($l in @($added | Select-Object -First 30)) { Beat ('    ai: ' + $l); Rec ('AI ' + $a.Tag + ': ' + $l) }
  # the new build logs what it put into the request; the old build has no such line, so an
  # absence here is a reading too
  $inj = @($added | Where-Object { $_ -match '(?i)inject' })
  if ($inj.Count -eq 0) { Beat '    no line about injected sources during this ask'; Rec ('INJECTED ' + $a.Tag + ': no line mentioning inject') }
  foreach ($l in $inj) { Beat ('    injected: ' + $l); Rec ('INJECTED ' + $a.Tag + ': ' + $l) }
  $chatResults += [pscustomobject]@{ Tag = $a.Tag; Ask = $a.Text; Answer = $answer; AnswerOnly = $answerOnly; Form = $form; Lang = $lang; Roles = ($roles -join ','); Attrib = $attrib; Numbers = ($nums -join ',') }
  Start-Sleep -Seconds 2
}

Beat ('P2: every ask, side by side (' + $asks.Count + ' asks)')
foreach ($r in $chatResults) {
  Beat ('    ' + $r.Tag + ' | ' + $r.Ask + ' | ' + $r.AnswerOnly + ' | ' + $r.Form + ' | ' + $r.Lang + ' | attribution: ' + $(if ($r.Attrib) { $r.Attrib } else { 'none' }))
  Rec ('ROW ' + $r.Tag + ' | asked: ' + $r.Ask + ' | answer: ' + ($r.AnswerOnly -replace "`r?`n", ' / ') + ' | form: ' + $r.Form + ' | script: ' + $r.Lang + ' | role tokens: ' + $(if ($r.Roles) { $r.Roles } else { 'none' }) + ' | attribution: ' + $(if ($r.Attrib) { $r.Attrib } else { 'none' }))
}
Verdict ('all ' + $asks.Count + ' asks happened in the app''s own chat') ($chatResults.Count -eq $asks.Count) ($chatResults.Count.ToString() + ' of ' + $asks.Count)
Beat 'P6: chat-template role tokens, ask by ask'
$withRoles = @($chatResults | Where-Object { $_.Roles })
if ($withRoles.Count -eq 0) { Beat '  no bubble in this run contains a chat-template role token'; Rec 'ROLETOKEN SUMMARY: none in this run' }
foreach ($r in $withRoles) { Beat ('    ' + $r.Tag + ': ' + $r.Roles + ' inside [' + ($r.Answer -replace "`r?`n", ' / ') + ']'); Rec ('ROLETOKEN SUMMARY ' + $r.Tag + ': ' + $r.Roles) }
Verdict 'no bubble in this run contains a chat-template role token' ($withRoles.Count -eq 0) ($withRoles.Count.ToString() + ' of ' + $chatResults.Count + ' bubbles')

Beat 'P5: the language check, four repeats of one sum'
$rep = @($chatResults | Where-Object { $_.Tag -match '^g[0-9]$' })
foreach ($r in $rep) { Beat ('    ' + $r.Tag + ': ' + $r.Lang + ' [' + $r.AnswerOnly + ']'); Rec ('LANGROW ' + $r.Tag + ': ' + $r.Lang + ' [' + $r.AnswerOnly + ']') }
$notLatin = @($rep | Where-Object { $_.Lang -ne 'Latin' })
Verdict 'every one of the four repeats came back in Latin script' ($notLatin.Count -eq 0) $(if ($notLatin.Count) { ($notLatin | ForEach-Object { $_.Tag + '=' + $_.Lang }) -join ', ' } else { 'all four Latin' })
$ar = @($chatResults | Where-Object { $_.Tag -eq 'h1' })
foreach ($r in $ar) {
  Beat ('    h1 asked [' + $ArCapital + '], answered in ' + $r.Lang + ': [' + $r.AnswerOnly + ']')
  Rec ('ARABIC ASK: [' + $ArCapital + '] answered in ' + $r.Lang + ': [' + $r.AnswerOnly + '] attribution: [' + $r.Attrib + ']')
}
Verdict 'the Arabic question was answered in Arabic' ((@($ar | Where-Object { $_.Lang -eq 'Arabic' })).Count -gt 0) $(if ($ar.Count) { $ar[0].Lang + ': [' + $ar[0].AnswerOnly + ']' } else { 'the Arabic ask did not happen' })
$anyNonLatin = @($chatResults | Where-Object { $_.Lang -ne 'Latin' })
Rec ('NON-LATIN across every ask in this run: ' + $(if ($anyNonLatin.Count) { ($anyNonLatin | ForEach-Object { $_.Tag + '=' + $_.Lang + ' [' + $_.AnswerOnly + ']' }) -join ' | ' } else { 'none' }))

Beat 'P3: the repeated questions, pair by pair'
foreach ($g in @($chatResults | Group-Object Ask)) {
  if ($g.Count -ge 2) {
    $answers = @($g.Group | ForEach-Object { $_.Numbers })
    $same = (@($answers | Select-Object -Unique).Count -eq 1)
    Beat ('    [' + $g.Name + '] asked ' + $g.Count + ' times: numbers ' + ($answers -join ' then ') + ', identical: ' + $same)
    Rec ('PAIR [' + $g.Name + '] asked ' + $g.Count + ' times, numbers: ' + ($answers -join ' then ') + ', identical: ' + $same)
    Verdict ('the same question asked twice gave the same number both times [' + $g.Name + ']') $same ($answers -join ' then ')
  }
}
Beat 'P4: every line this run added that mentions an injected source'
$allInj = @(LogFrom $logPath $logSkip | Where-Object { $_ -match '(?i)inject' })
if ($allInj.Count -eq 0) { Beat '  the AI log has no line mentioning an injected source in this run'; Rec 'INJECTED: none in this run' }
foreach ($l in $allInj) { Beat ('    injected: ' + $l); Rec ('INJECTED ALL: ' + $l) }
if ($CairoParagraphs -gt 0) {
  Beat ('P7: the Cairo paragraph ' + $CairoParagraphs + ' times, each in a fresh conversation, every app log line recorded')
  # the language retry logs "retry kind=language (start|third-script|not-english)", so this phase records
  # every line the app log adds during each ask, whole, and the final answer beside it
  $paraText = 'Write a short paragraph about Cairo.'
  $englishWords = @('the','and','is','of','a','in','to','it','was','has','with','for','city','cairo','egypt','on','as','that','from','are','by','its','an','at','which','this')
  $paraRows = @()
  for ($k = 1; $k -le $CairoParagraphs; $k++) {
    $ptag = 'para' + $k
    Beat ('P7 ' + $ptag + ': asking [' + $paraText + ']')
    Rec ('ASK ' + $ptag + ': ' + $paraText)
    [DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
    Start-Sleep -Milliseconds 500
    [DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
    Start-Sleep -Seconds 1
    $chatBtn2 = Find-Like $aiWin '(?i)^chat$' 'Button'
    if ($chatBtn2) { Press1 $aiWin $chatBtn2 'Chat' | Out-Null; Start-Sleep -Seconds 3 }
    $nc2 = Find-Like $aiWin '(?i)^\+ new conversation$' 'Button'
    if ($nc2) { Press1 $aiWin $nc2 'New conversation' | Out-Null; Start-Sleep -Seconds 4 }
    $comp2 = Composer $aiWin
    if (-not $comp2) { Beat ('  HARNESS FAULT: no composer at ' + $ptag); Rec ('HARNESS FAULT: no composer at ' + $ptag); break }
    $before2 = @(Page-Text $aiWin)
    $skip2 = 0
    if ($logPath) { $skip2 = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count }
    Ask2 $aiWin $comp2 $paraText ('ask ' + $ptag) | Out-Null
    $echo2 = Echoed $aiWin $paraText 20
    Rec ('echo ' + $ptag + ': ' + $echo2)
    $t2 = 0; $stable2 = 0; $prev2 = ($before2 -join '|'); $saw2 = @()
    while ($t2 -lt 300) {
      Start-Sleep -Seconds 3; $t2 += 3
      $now2 = @(Page-Text $aiWin)
      $new2 = @($now2 | Where-Object { $before2 -notcontains $_ -and $_.Trim().Length -ge 1 -and $_ -ne $paraText -and $labelWords -notcontains $_.Trim() })
      if ($new2.Count -gt 0) { $saw2 = $new2 }
      $key2 = ($now2 -join '|')
      if ($key2 -eq $prev2) { $stable2++ } else { $stable2 = 0; $prev2 = $key2 }
      if ($new2.Count -gt 0 -and $stable2 -ge 2 -and $t2 -ge 9) { break }
    }
    Win-Shot $aiWin ($ptag + '-after') | Out-Null
    $page2 = @(Page-Text $aiWin)
    Set-Content -Path (Join-Path $OutDir ('chat-' + $ptag + '.txt')) -Value $page2 -Encoding utf8
    $ans2 = ($saw2 -join ' || ')
    $flat2 = ($ans2 -replace "`r?`n", ' / ')
    Rec ('ANSWER ' + $ptag + ': ' + $flat2)
    $first2 = @(($ans2 -split "`r?`n") | Where-Object { $_.Trim() })[0]
    Rec ('FIRSTLINE ' + $ptag + ': ' + $first2)
    $lines2 = @()
    if ($logPath) { $lines2 = @(LogFrom $logPath $skip2) }
    foreach ($l in $lines2) { Rec ('APPLOG ' + $ptag + ': ' + $l) }
    $retry2 = @($lines2 | Where-Object { $_ -match '(?i)retry kind=language' })
    Rec ('RETRY ' + $ptag + ': ' + $(if ($retry2.Count) { ($retry2 -join ' | ') } else { 'none' }))
    $words2 = @([regex]::Matches($ans2, '[A-Za-z0-9\u0600-\u06FF\u0400-\u04FF\u4E00-\u9FFF]+') | ForEach-Object { $_.Value })
    $dig2 = @($words2 | Where-Object { $_ -match '[A-Za-z]' -and $_ -match '[0-9]' })
    $eng2 = @($words2 | Where-Object { $englishWords -contains $_.ToLower() })
    $lang2 = Lang $ans2
    Rec ('MEASURE ' + $ptag + ': words ' + $words2.Count + ', digit words ' + $dig2.Count + ', English words ' + $eng2.Count + ', script ' + $lang2 + ', seconds ' + $t2)
    $paraRows += [pscustomobject]@{ Tag = $ptag; Retry = ($retry2 -join ' | '); Words = $words2.Count; Digit = $dig2.Count; Eng = $eng2.Count; Script = $lang2; Answer = $flat2 }
    Start-Sleep -Seconds 2
  }
  foreach ($r in $paraRows) {
    Beat ('    ' + $r.Tag + ' retry: ' + $(if ($r.Retry) { $r.Retry } else { 'none' }) + ' | ' + $r.Script + ', ' + $r.Words + ' words, ' + $r.Eng + ' English, ' + $r.Digit + ' digit words')
  }
  Rec ('PARA SUMMARY: ' + (($paraRows | ForEach-Object { $_.Tag + ' retry=' + $(if ($_.Retry) { 'yes' } else { 'no' }) + ' script=' + $_.Script + ' eng=' + $_.Eng }) -join '; '))
}

Rec ('verdicts: ' + ($Verdicts -join '; '))
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' })) { try { $pp.Kill() } catch { } }
Beat 'done'
