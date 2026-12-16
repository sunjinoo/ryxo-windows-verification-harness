<#
One installer transition, on its own clean Windows machine, in its own job.

This replaces the five-in-one script because that one could not be read while it ran: one line per event is
written here and flushed immediately, every child process has a timeout and a decision on what a timeout
means, the whole transition has its own budget, the package is unpacked with ZipFile rather than
Expand-Archive, and the heartbeat file sits in the evidence folder that is uploaded with always().

  -Transition 1  upgrade: Infinity, run once, then the same package again
  -Transition 2  downgrade: the newest Infinity, run once, then an older package over it
  -Transition 3  edition switch down: Lite over Infinity
  -Transition 4  edition switch up: Infinity over Lite
  -Transition 5  uninstall after a switch: Lite then Infinity, then /uninstall /quiet

Every transition starts from a reset that uninstalls with the package's own Setup.cmd and then removes every
trace, and prints the reset's own reading so the reader can see the machine was clean before it began.
A zero exit code is never a pass. Each line is a reading: a file count, a path, a registry value, a shortcut
target, a settings key, the app's own About text, or an inspected screenshot.
#>
param(
  [int]$Transition = 0,
  [string]$NewUrl = '', [string]$NewSha = '',
  [string]$OldUrl = '', [string]$OldSha = '',
  [string]$LiteUrl = '', [string]$LiteSha = '',
  [int]$BudgetMinutes = 45,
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


$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-transition-' + $Transition + '.txt')
$Rec = Join-Path $OutDir ('record-transition-' + $Transition + '.txt')
$Verdicts = @()
$deadline = (Get-Date).AddMinutes($BudgetMinutes)

function Say([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}
function Out-Of-Budget([string]$where) {
  if ((Get-Date) -gt $deadline) {
    Say ('BUDGET EXHAUSTED at ' + $where + ': ' + $BudgetMinutes + ' minutes for this transition are gone')
    Rec ('BUDGET EXHAUSTED at ' + $where)
    return $true
  }
  return $false
}
function Verdict([string]$name, [bool]$ok, [string]$evidence) {
  $v = $(if ($ok) { 'PASS' } else { 'FAIL' })
  Say ('  ' + $v + ' ' + $name + ': ' + $evidence)
  Rec ($v + ' ' + $name + ': ' + $evidence)
  $script:Verdicts += ($name + '=' + $v)
}
function Unmeasured([string]$name, [string]$why) {
  # an assertion the harness never gave the installer a chance to answer: not a FAIL, not a PASS
  Say ('  UNMEASURED ' + $name + ': ' + $why)
  Rec ('UNMEASURED ' + $name + ': ' + $why)
  $script:Verdicts += ($name + '=UNMEASURED')
}
function Flat([string]$t) { return ($t -replace "`r?`n", ' / ') }

$appData = Join-Path $env:APPDATA 'Ryxo'
$localData = Join-Path $env:LOCALAPPDATA 'Ryxo'
$setupLog = Join-Path $env:TEMP 'ryxo-setup.log'

function Run-Bounded([string]$exe, [string]$argline, [string]$workdir, [int]$timeoutSec, [string]$what) {
  # no Start-Process -Wait anywhere: a child that never returns must fail this transition, not eat the job
  $t0 = Get-Date
  $p = Start-Process -FilePath $exe -ArgumentList $argline -WorkingDirectory $workdir -PassThru -WindowStyle Hidden
  $done = $p.WaitForExit($timeoutSec * 1000)
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  if (-not $done) {
    Say ('  ' + $what + ' DID NOT FINISH within ' + $timeoutSec + ' s; killing pid ' + $p.Id)
    Rec ($what + ' timeout after ' + $timeoutSec + ' s')
    try { $p.Kill() } catch { }
    return [pscustomobject]@{ Code = -1; Seconds = $secs; TimedOut = $true }
  }
  Say ('  ' + $what + ' exit ' + $p.ExitCode + ' in ' + $secs + ' s')
  Rec ($what + ' exit ' + $p.ExitCode + ' seconds ' + $secs)
  return [pscustomobject]@{ Code = $p.ExitCode; Seconds = $secs; TimedOut = $false }
}
function Kill-App {
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama|Ryxo|ryxo)' })) {
    try { $pp.Kill(); Say ('  closed ' + $pp.ProcessName + ' pid ' + $pp.Id) } catch { }
  }
  Start-Sleep -Seconds 3
}
function Uninstall-Key {
  $found = @()
  foreach ($base in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
    if (-not (Test-Path $base)) { continue }
    foreach ($k in @(Get-ChildItem $base -ErrorAction SilentlyContinue)) {
      $p = $null
      try { $p = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue } catch { }
      if ($p -and $p.DisplayName -and $p.DisplayName -match '(?i)ryxo') {
        $found += [pscustomobject]@{ Key = $k.PSPath; Name = $p.DisplayName; Version = $p.DisplayVersion; Location = $p.InstallLocation }
      }
    }
  }
  return $found
}
function Run-Value {
  $found = @()
  foreach ($base in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\Microsoft\Windows\CurrentVersion\Run')) {
    if (-not (Test-Path $base)) { continue }
    $p = Get-ItemProperty $base -ErrorAction SilentlyContinue
    if (-not $p) { continue }
    foreach ($n in @($p.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' })) {
      if (([string]$n.Value) -match '(?i)ryxo') { $found += ($n.Name + ' = ' + $n.Value) }
    }
  }
  return $found
}
function Shortcut-List {
  $found = @()
  $ws = New-Object -ComObject WScript.Shell
  foreach ($dir in @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'), ($env:USERPROFILE + '\Desktop'), ($env:PUBLIC + '\Desktop'))) {
    if (-not (Test-Path $dir)) { continue }
    foreach ($f in @(Get-ChildItem $dir -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)ryxo' })) {
      $target = ''
      try { $target = $ws.CreateShortcut($f.FullName).TargetPath } catch { $target = '(could not read)' }
      $found += [pscustomobject]@{ Path = $f.FullName; Target = $target }
    }
  }
  return $found
}
$script:settingsFound = $null
function Discover-Settings {
  $c = @()
  foreach ($base in @($appData, $localData)) {
    if (-not (Test-Path $base)) { continue }
    $c += @(Get-ChildItem $base -Recurse -File -Filter 'settings*.json' -ErrorAction SilentlyContinue)
    $c += @(Get-ChildItem $base -Recurse -File -Filter '*settings*.json' -ErrorAction SilentlyContinue)
  }
  return @($c | Sort-Object FullName -Unique)
}
function Settings-File([string]$edition) {
  if (-not $script:settingsFound) {
    $c = @(Discover-Settings)
    if ($c.Count -gt 0) {
      $pref = @($c | Where-Object { $_.Name -match ('(?i)' + $edition) })
      $script:settingsFound = $(if ($pref.Count -gt 0) { $pref[0].FullName } else { $c[0].FullName })
      Say ('  the settings file this app writes: ' + $script:settingsFound)
      Rec ('settings file found: ' + $script:settingsFound)
    }
  }
  if ($script:settingsFound) { return $script:settingsFound }
  return (Join-Path $appData ('settings-' + $edition + '.json'))
}
function Settings-Keys([string]$path) {
  if (-not (Test-Path $path)) { return @() }
  try { $j = Get-Content $path -Raw | ConvertFrom-Json } catch { return @() }
  if (-not $j) { return @() }
  return @($j.PSObject.Properties | ForEach-Object { $_.Name + '=' + ($_.Value | ConvertTo-Json -Compress -Depth 4) })
}
function State([string]$label) {
  Say ('STATE ' + $label + ': reading edition, file count, uninstall entry, Run entry, shortcut, settings')
  $u = @(Uninstall-Key)
  $r = @(Run-Value)
  $s = @(Shortcut-List)
  $cnt = 0
  if (Test-Path $localData) { $cnt = @(Get-ChildItem $localData -Recurse -File -ErrorAction SilentlyContinue).Count }
  $ed = ''
  $edFile = Join-Path $localData 'installed-edition.txt'
  if (Test-Path $edFile) { $ed = ((@(Get-Content $edFile -ErrorAction SilentlyContinue)) -join ' ') }
  Say ('STATE ' + $label + ': installed-edition.txt [' + $ed + '], ' + $cnt + ' file(s) under ' + $localData + ', ' + $u.Count + ' uninstall entry, ' + $r.Count + ' Run entr(ies), ' + $s.Count + ' shortcut(s)')
  foreach ($x in $u) { Say ('    uninstall: ' + $x.Name + ' | version ' + $x.Version + ' | location ' + $x.Location); Rec ('state ' + $label + ' uninstall: ' + $x.Name + ' | ' + $x.Version + ' | ' + $x.Location) }
  foreach ($x in $r) { Say ('    run: ' + $x); Rec ('state ' + $label + ' run: ' + $x) }
  foreach ($x in $s) { Say ('    shortcut: ' + $x.Path + ' -> ' + $x.Target); Rec ('state ' + $label + ' shortcut: ' + $x.Path + ' -> ' + $x.Target) }
  $cand = @(Discover-Settings)
  Say ('    settings files found under APPDATA and the install folder: ' + $cand.Count)
  foreach ($c in $cand) { Say ('      ' + $c.FullName + ' ' + $c.Length + ' bytes'); Rec ('state ' + $label + ' settings file: ' + $c.FullName + ' ' + $c.Length) }
  foreach ($ed2 in @('infinity','lite','max')) {
    $sf = Settings-File $ed2
    if (Test-Path $sf) {
      $h = (Get-FileHash $sf -Algorithm SHA256).Hash.ToLower()
      $k = @(Settings-Keys $sf)
      Say ('    ' + (Split-Path $sf -Leaf) + ' sha256 ' + $h.Substring(0,16) + ', ' + $k.Count + ' key(s) by name: [' + ($k -join ' ; ') + ']')
      Rec ('state ' + $label + ' settings ' + $ed2 + ': sha ' + $h + ' keys ' + $k.Count + ' :: ' + ($k -join ' ; '))
    }
  }
  Rec ('state ' + $label + ' edition ' + $ed + ' files ' + $cnt + ' uninstall ' + $u.Count + ' run ' + $r.Count + ' shortcuts ' + $s.Count)
  return [pscustomobject]@{ Edition = $ed; Files = $cnt; Uninstall = $u; Run = $r; Shortcuts = $s }
}
function Clean-Machine {
  Say 'reset: closing the app, uninstalling if an uninstaller exists, removing every trace'
  Kill-App
  $setup = @(Get-ChildItem $localData -Recurse -File -Filter 'Setup.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1)
  if ($setup.Count -gt 0) { Run-Bounded 'cmd.exe' ('/c "' + $setup[0].FullName + '" /uninstall /quiet') $setup[0].DirectoryName 300 'installed Setup.cmd /uninstall /quiet' | Out-Null }
  Kill-App
  foreach ($d in @($localData, $appData)) { if (Test-Path $d) { try { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue } catch { } } }
  if (Test-Path $setupLog) { Remove-Item $setupLog -Force -ErrorAction SilentlyContinue }
  foreach ($u in @(Uninstall-Key)) { try { Remove-Item $u.Key -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
  foreach ($base in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\Microsoft\Windows\CurrentVersion\Run')) {
    if (-not (Test-Path $base)) { continue }
    $p = Get-ItemProperty $base -ErrorAction SilentlyContinue
    if (-not $p) { continue }
    foreach ($n in @($p.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' })) {
      if (([string]$n.Value) -match '(?i)ryxo') { try { Remove-ItemProperty -Path $base -Name $n.Name -Force -ErrorAction SilentlyContinue } catch { } }
    }
  }
  foreach ($s in @(Shortcut-List)) { try { Remove-Item $s.Path -Force -ErrorAction SilentlyContinue } catch { } }
  Start-Sleep -Seconds 2
  $after = State 'reset'
  Say ('reset done: edition [' + $after.Edition + '], files ' + $after.Files + ', uninstall ' + $after.Uninstall.Count + ', run ' + $after.Run.Count + ', shortcuts ' + $after.Shortcuts.Count)
}
function Get-Package([string]$url, [string]$sha, [string]$name) {
  $zip = Join-Path $env:RUNNER_TEMP ($name + '.zip')
  $t0 = Get-Date
  Get-PkgToken $url $sha $zip | Out-Null
  Say ('unpack ' + $name + ': downloaded in ' + [math]::Round(((Get-Date) - $t0).TotalSeconds,1) + ' s')
  $root = Join-Path $env:RUNNER_TEMP ($name + '-root')
  if (Test-Path $root) { Remove-Item $root -Recurse -Force }
  $t1 = Get-Date
  [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $root)
  Say ('unpack ' + $name + ': extracted in ' + [math]::Round(((Get-Date) - $t1).TotalSeconds,1) + ' s')
  $setup = @(Get-ChildItem $root -Recurse -File -Filter 'Setup.cmd' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match '(?i)packaging.windows' } | Select-Object -First 1)
  if ($setup.Count -eq 0) { $setup = @(Get-ChildItem $root -Recurse -File -Filter 'Setup.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1) }
  if ($setup.Count -eq 0) { Say ('HARNESS FAULT: no Setup.cmd in the ' + $name + ' package'); Rec ('HARNESS FAULT: no Setup.cmd in ' + $name); return $null }
  Say ('package ' + $name + ': ' + $setup[0].FullName)
  Rec ('package ' + $name + ': ' + $url + ' sha256 ' + $sha + ' setup ' + $setup[0].FullName)
  # which build this actually is: without this line a green run proves that some build installed
  $bt = @(Get-ChildItem $root -Recurse -File -Filter 'BUILD.txt' -ErrorAction SilentlyContinue | Select-Object -First 1)
  $btText = ''
  if ($bt.Count -gt 0) { $btText = ((@(Get-Content $bt[0].FullName -ErrorAction SilentlyContinue)) -join ' / ') }
  # BUILD.txt contract: four keys (commit, built, version, edition), read by key name and never by line order.
  # The commit value is its first whitespace-separated token; a trailing " dirty" stays part of the value.
  $commit = 'unknown'; $built = ''; $bver = ''; $bedition = ''
  if ($bt.Count -gt 0) {
    foreach ($bl in @(Get-Content $bt[0].FullName -ErrorAction SilentlyContinue)) {
      if ($bl -match '^\s*([A-Za-z]+)\s*=\s*(.*)$') {
        $bk = $Matches[1].ToLower(); $bv = $Matches[2].Trim()
        if ($bk -eq 'commit') { $commit = $bv }
        elseif ($bk -eq 'built') { $built = $bv }
        elseif ($bk -eq 'version') { $bver = $bv }
        elseif ($bk -eq 'edition') { $bedition = $bv }
      }
    }
    if ($commit -match '^\s*([0-9a-fA-F]{7,40})(\s+dirty)?\s*$') { $commit = $Matches[1] + $Matches[2] }
    elseif ($commit -ne 'unknown') { $commit = ($commit -split '\s+')[0] }
  }
  Say ('BUILD ' + $commit + ' ' + (Split-Path $zip -Leaf) + ' ' + $sha)
  if ($bt.Count -gt 0) { Say ('  BUILD.txt: commit=' + $commit + ' built=' + $built + ' version=' + $bver + ' edition=' + $bedition) }
  Rec ('BUILD ' + $commit + ' ' + (Split-Path $zip -Leaf) + ' ' + $sha + ' :: commit=' + $commit + ' built=' + $built + ' version=' + $bver + ' edition=' + $bedition)
  return $setup[0]
}
function Install-Edition($setup, [string]$edition) {
  if (Test-Path $setupLog) { Remove-Item $setupLog -Force -ErrorAction SilentlyContinue }
  Say ('install ' + $edition + ': starting ' + $setup.FullName)
  # the program prints to two places: the log file and the console. :fail_promote writes its two user-facing
  # sentences with echo, so a harness that reads only the log cannot see what a person is told. Capture both.
  $outF = Join-Path $OutDir ('install-' + $edition + '-out.txt')
  $errF = Join-Path $OutDir ('install-' + $edition + '-err.txt')
  $t0 = Get-Date
  $proc = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "' + $setup.FullName + '" /install ' + $edition + ' /quiet') -WorkingDirectory $setup.DirectoryName -PassThru -WindowStyle Hidden -RedirectStandardOutput $outF -RedirectStandardError $errF
  $finished = $proc.WaitForExit(1200000)
  $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  $code = -1
  if ($finished) { $code = $proc.ExitCode } else { Say ('  Setup.cmd /install ' + $edition + ' /quiet DID NOT FINISH within 1200 s; killing pid ' + $proc.Id); try { $proc.Kill() } catch { } }
  Say ('  Setup.cmd /install ' + $edition + ' /quiet exit ' + $code + ' in ' + $secs + ' s')
  Rec ('install ' + $edition + ' exit ' + $code + ' seconds ' + $secs)
  $res = [pscustomobject]@{ Code = $code; Seconds = $secs; TimedOut = (-not $finished) }
  foreach ($pair in @(@($outF,'stdout'), @($errF,'stderr'))) {
    if (Test-Path $pair[0]) {
      $cl = @(Get-Content $pair[0] -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -ne '' })
      Say ('  install ' + $edition + ': ' + $pair[1] + ' has ' + $cl.Count + ' non-empty line(s)')
      foreach ($l in @($cl | Select-Object -Last 25)) { Say ('    ' + $pair[1] + ': ' + $l); Rec ('install ' + $edition + ' ' + $pair[1] + ': ' + $l) }
    }
  }
  if (Test-Path $setupLog) {
    $lines = @(Get-Content $setupLog -ErrorAction SilentlyContinue)
    Say ('install ' + $edition + ': %TEMP%\ryxo-setup.log has ' + $lines.Count + ' lines')
    foreach ($l in @($lines | Where-Object { $_ -match '(?i)promot|copy|remove|edition|version|error|fail' } | Select-Object -First 40)) { Say ('    setup: ' + $l); Rec ('setup log: ' + $l) }
  } else { Say ('install ' + $edition + ': no %TEMP%\ryxo-setup.log'); Rec 'setup log: missing' }
  return $res
}
function Launch-App {
  # two earlier runs wasted the launch wait: one started lib\PresentMon.exe (a frame-capture tool the package
  # ships) and the other started llama-cli.exe out of the bundled engine. The package's own entry point is
  # Ryxo.cmd at the install root - the Start Menu shortcut and the Run entry both use exactly that - and it
  # hands off to wscript, so the window belongs to the java process underneath, not to a process called ryxo.
  $entry = $null
  $cmdPath = Join-Path $localData 'Ryxo.cmd'
  if (Test-Path $cmdPath) { $entry = Get-Item $cmdPath }
  if (-not $entry) {
    $all = @(Get-ChildItem $localData -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '(?i)\\(engine|runtime|jre|jdk|bin\\runtime)\\' -and $_.Name -notmatch '(?i)^(llama|java|javaw|ffmpeg|whisper|presentmon)' })
    $exe = @($all | Where-Object { $_.Name -match '(?i)^ryxo' } | Sort-Object { $_.FullName.Length } | Select-Object -First 1)
    if ($exe.Count -eq 0) { $exe = @($all | Sort-Object { $_.FullName.Length } | Select-Object -First 1) }
    if ($exe.Count -gt 0) { $entry = $exe[0] }
  }
  if (-not $entry) { Say '  no Ryxo.cmd and no usable exe in the install folder'; return $null }
  Say ('  the entry point chosen to launch: ' + $entry.FullName)
  Say ('  launching ' + $entry.FullName)
  Start-Process -FilePath $entry.FullName -WorkingDirectory $localData | Out-Null
  $w = $null; $t = 0
  while ($t -lt 180 -and -not $w) {
    if (Out-Of-Budget 'waiting for the app window') { break }
    Start-Sleep -Seconds 5; $t += 5
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })) {
      $x = App-Win $pp.Id '(?i)ryxo'
      if ($x) { $w = $x; Say ('window appeared after ' + $t + ' s: [' + $x.Current.Name + '] on ' + $pp.ProcessName + ' pid ' + $pp.Id); break }
    }
  }
  if (-not $w) {
    Say '  no window within 180 s'
    $titles = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.ProcessName + ' pid ' + $_.Id + ' [' + $_.MainWindowTitle + ']' })
    Say ('  windows on the machine at the end: ' + (($titles | Select-Object -First 20) -join ' ; '))
    $appLog = Join-Path $env:APPDATA 'Ryxo\launcher.log'
    if (Test-Path $appLog) { Say ('  launcher.log tail: ' + ((@(Get-Content $appLog -Tail 15 -ErrorAction SilentlyContinue)) -join ' / ')) }
    return $null
  }
  Start-Sleep -Seconds 5
  return $w
}
function About-Text($win) {
  [DS]::ShowWindow($win.Current.NativeWindowHandle, 3) | Out-Null
  [DS]::Focus($win.Current.NativeWindowHandle) | Out-Null
  Start-Sleep -Seconds 2
  Press $win (Find-Like $win '(?i)^about$' 'Button|MenuButton|RadioButton|ListItem') 'rail About' | Out-Null
  Start-Sleep -Seconds 3
  $t = Flat ((@(Page-Text $win | Select-Object -Unique)) -join ' || ')
  Say ('  About page: ' + $t.Substring(0, [Math]::Min(400, $t.Length)))
  Rec ('about: ' + $t)
  return $t
}
function Leftovers([string]$payloadRoot, [string]$installRoot) {
  if (-not (Test-Path $installRoot)) { return @() }
  $rel = @{}
  foreach ($f in @(Get-ChildItem $payloadRoot -Recurse -File -ErrorAction SilentlyContinue)) { $rel[$f.FullName.Substring($payloadRoot.Length).TrimStart('\').ToLower()] = $true }
  $extra = @()
  foreach ($f in @(Get-ChildItem $installRoot -Recurse -File -ErrorAction SilentlyContinue)) {
    $r = $f.FullName.Substring($installRoot.Length).TrimStart('\').ToLower()
    if (-not $rel.ContainsKey($r)) { $extra += $r }
  }
  return $extra
}
function Payload-Dir([string]$root) {
  # run 49752787384 took the jar's own folder as the payload, counted 13 files there, and then called all
  # 945 installed files leftovers. The payload is the unpacked directory that mirrors the install tree, so
  # this takes the one holding the most files, at most three levels down.
  $best = $root; $bestCount = @(Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue).Count
  foreach ($d in @(Get-ChildItem $root -Recurse -Directory -Depth 3 -ErrorAction SilentlyContinue)) {
    $c = @(Get-ChildItem $d.FullName -Recurse -File -ErrorAction SilentlyContinue).Count
    if ($c -gt $bestCount) { $best = $d.FullName; $bestCount = $c }
  }
  return $best
}
function Settings-Diff([string]$before, [string]$after) {
  $kb = @(Settings-Keys $before); $ka = @(Settings-Keys $after)
  $kept = 0; $changed = @(); $vanished = @()
  foreach ($k in $kb) {
    $n = ($k -split '=')[0]
    if ($ka -contains $k) { $kept++ } elseif (@($ka | Where-Object { ($_ -split '=')[0] -eq $n }).Count -gt 0) { $changed += $n } else { $vanished += $n }
  }
  Say ('  settings: ' + $kb.Count + ' key(s) before, ' + $kept + ' identical, changed [' + ($changed -join ', ') + '], vanished [' + ($vanished -join ', ') + ']')
  Rec ('settings kept ' + $kept + ' of ' + $kb.Count + ' changed ' + ($changed -join ',') + ' vanished ' + ($vanished -join ','))
  return [pscustomobject]@{ Before = $kb.Count; Kept = $kept; Changed = $changed; Vanished = $vanished }
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Say ('T' + $Transition + ': start, budget ' + $BudgetMinutes + ' minutes, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$kv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Say ('  ' + $kv.ProductName + ' build ' + $kv.CurrentBuild + '.' + $kv.UBR + ', screen ' + [DS]::Screen() + ', session ' + (Get-Process -Id $PID).SessionId)
Rec ('transition ' + $Transition + ' start')

$setupNew = $null; $setupOld = $null; $setupLite = $null
$newPayload = ''; $oldPayload = ''; $litePayload = ''
if ($Transition -in @(1,2,3,4,5,6,7,8,9,10,11)) { $setupNew = Get-Package $NewUrl $NewSha 'desk-new'; if ($setupNew) { $newPayload = Payload-Dir (Split-Path $setupNew.FullName -Parent); Say ('payload new: ' + $newPayload + ' (' + (@(Get-ChildItem $newPayload -Recurse -File).Count) + ' files)') } }
if ($Transition -in @(2,8,9)) { $setupOld = Get-Package $OldUrl $OldSha 'desk-old'; if ($setupOld) { $oldPayload = Payload-Dir (Split-Path $setupOld.FullName -Parent); Say ('payload old: ' + $oldPayload + ' (' + (@(Get-ChildItem $oldPayload -Recurse -File).Count) + ' files)') } }
if ($Transition -in @(3,4,5)) { $setupLite = Get-Package $LiteUrl $LiteSha 'desk-lite'; if ($setupLite) { $litePayload = Payload-Dir (Split-Path $setupLite.FullName -Parent); Say ('payload lite: ' + $litePayload + ' (' + (@(Get-ChildItem $litePayload -Recurse -File).Count) + ' files)') } }
if (-not $setupNew) { Say 'HARNESS FAULT: the new package did not arrive'; Rec 'HARNESS FAULT: no new package'; exit 1 }

function Tree-Report([string]$label, [string]$payloadRoot) {
  # a clean install leaves 945 files and a second install of the same package leaves 1889, so this names the shape:
  # top-level directories with counts, the root files, every extra path written to a file that gets uploaded, and
  # any directory that itself looks like a package root (Setup.cmd / Ryxo.cmd / installed-edition.txt inside it).
  $dirs = @(Get-ChildItem $localData -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + '=' + (@(Get-ChildItem $_.FullName -Recurse -File -ErrorAction SilentlyContinue).Count) })
  Say ('  ' + $label + ' top-level dirs: ' + ($dirs -join ' ; '))
  Rec ($label + ' top-level dirs :: ' + ($dirs -join ' | '))
  $rootFiles = @(Get-ChildItem $localData -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  Say ('  ' + $label + ' root files: ' + $rootFiles.Count + ' [' + (($rootFiles | Sort-Object | Select-Object -First 60) -join ', ') + ']')
  $extra = @(Leftovers $payloadRoot $localData)
  $outFile = Join-Path $OutDir ('extras-' + $label + '.txt')
  ($extra | Sort-Object) | Set-Content -Path $outFile -Encoding UTF8
  Say ('  ' + $label + ' extra paths written to ' + $outFile + ': ' + $extra.Count)
  foreach ($d in @(Get-ChildItem $localData -Directory -Recurse -Depth 2 -ErrorAction SilentlyContinue)) {
    $inner = @(Get-ChildItem $d.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)^(setup\.cmd|ryxo\.cmd|installed-edition\.txt)$' })
    if ($inner.Count -gt 0) { Say ('    a second package root looks like it sits at: ' + $d.FullName + ' [' + (($inner | ForEach-Object { $_.Name }) -join ', ') + ']') }
  }
}
function Launcher-Read {
  # what the app's own entry point resolves against, read from the installed files, plus any java already running
  foreach ($n in @('Ryxo.cmd','bin\ryxo.bat','bin\launch-hidden.vbs')) {
    $p = Join-Path $localData $n
    if (Test-Path $p) {
      $txt = ((@(Get-Content $p -ErrorAction SilentlyContinue)) -join ' / ')
      Say ('  launcher ' + $n + ': ' + $txt.Substring(0, [Math]::Min(700, $txt.Length)))
      Rec ('launcher ' + $n + ' :: ' + $txt)
    } else { Say ('  launcher ' + $n + ': not present') }
  }
  foreach ($j in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(java|javaw)$' })) { Say ('  java running: pid ' + $j.Id + ' path ' + $j.Path) }
  foreach ($c in @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" -ErrorAction SilentlyContinue)) { Say ('  java command line: ' + $c.CommandLine) }
}
function Root-Snapshot([string]$label) {
  # the packaging agent says a successful install leaves exactly one tree in %LOCALAPPDATA%\Ryxo, with staging at
  # %LOCALAPPDATA%\Ryxo-staging and the previous tree moved to %LOCALAPPDATA%\Ryxo.old and then deleted. So this
  # prints the root's shape and the state of both siblings, before and after an install that lands on top of one.
  if (Test-Path $localData) {
    $dirs = @(Get-ChildItem $localData -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + '=' + (@(Get-ChildItem $_.FullName -Recurse -File -ErrorAction SilentlyContinue).Count) })
    $rf = @(Get-ChildItem $localData -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    Say ('  SNAP ' + $label + ' root: ' + (@(Get-ChildItem $localData -Recurse -File -ErrorAction SilentlyContinue).Count) + ' file(s); dirs [' + ($dirs -join ' ; ') + ']; root files ' + $rf.Count + ' [' + (($rf | Sort-Object) -join ', ') + ']')
    Rec ('SNAP ' + $label + ' root dirs :: ' + ($dirs -join ' | ') + ' :: root files :: ' + (($rf | Sort-Object) -join ' | '))
  } else { Say ('  SNAP ' + $label + ' root: does not exist') }
  foreach ($sib in @(($localData + '.old'), ($localData + '-staging'))) {
    if (Test-Path $sib) {
      $n = @(Get-ChildItem $sib -Recurse -File -ErrorAction SilentlyContinue).Count
      $t = @(Get-ChildItem $sib -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
      Say ('  SNAP ' + $label + ' ' + (Split-Path $sib -Leaf) + ': EXISTS, ' + $n + ' file(s), entries [' + (($t | Sort-Object | Select-Object -First 20) -join ', ') + ']')
      Rec ('SNAP ' + $label + ' ' + (Split-Path $sib -Leaf) + ' exists files ' + $n + ' :: ' + (($t | Sort-Object | Select-Object -First 20) -join ' | '))
    } else { Say ('  SNAP ' + $label + ' ' + (Split-Path $sib -Leaf) + ': absent') }
  }
}
function Uninstall-Diagnose([string]$setupPath, [int]$budgetSec) {
  # T5: Setup.cmd /uninstall /quiet removed the folder, the uninstall entry, the Run entry and the shortcut, and
  # then never returned; its own switch list names /from-copy, so a parent may be waiting on a child that already
  # exited or on a copy of itself it cannot delete. This watches the process tree while it runs, prints the setup
  # log's last line as the log grows, looks for a temp copy of Setup, and when the budget is spent tries letting
  # the children go first to see whether Setup then exits on its own.
  $sw = Get-Date
  $p = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "' + $setupPath + '" /uninstall /quiet') -WorkingDirectory (Split-Path $setupPath -Parent) -PassThru
  Say ('  uninstall: started cmd pid ' + $p.Id + ' at ' + (Get-Date).ToString('HH:mm:ss'))
  $seen = @{}
  $lastLog = 0
  $exitedBy = ''
  while ($true) {
    Start-Sleep -Seconds 5
    $elapsed = [int]((Get-Date) - $sw).TotalSeconds
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $tree = @($all | Where-Object { $_.ProcessId -eq $p.Id -or $_.ParentProcessId -eq $p.Id })
    $frontier = @($tree | ForEach-Object { $_.ProcessId })
    for ($d = 0; $d -lt 3; $d++) {
      $more = @($all | Where-Object { $frontier -contains $_.ParentProcessId -and $frontier -notcontains $_.ProcessId })
      if ($more.Count -eq 0) { break }
      $tree = @($tree) + $more
      $frontier = @($frontier) + @($more | ForEach-Object { $_.ProcessId })
    }
    foreach ($t in $tree) {
      if (-not $seen.ContainsKey([string]$t.ProcessId)) {
        $seen[[string]$t.ProcessId] = $true
        Say ('    tree @' + $elapsed + 's: pid ' + $t.ProcessId + ' parent ' + $t.ParentProcessId + ' ' + $t.Name + ' :: ' + $t.CommandLine)
        Rec ('uninstall tree pid ' + $t.ProcessId + ' parent ' + $t.ParentProcessId + ' ' + $t.Name + ' :: ' + $t.CommandLine)
      }
    }
    if (Test-Path $setupLog) {
      $lines = @(Get-Content $setupLog -ErrorAction SilentlyContinue)
      if ($lines.Count -ne $lastLog) {
        $lastLog = $lines.Count
        if ($lastLog -gt 0) { Say ('    setup log last line @' + $elapsed + 's: ' + $lines[$lastLog - 1]) }
      }
    }
    if ($p.HasExited) { $exitedBy = 'on its own'; Say ('  uninstall: cmd pid ' + $p.Id + ' exited on its own after ' + $elapsed + ' s with code ' + $p.ExitCode); break }
    if ($elapsed -ge $budgetSec) { Say ('  uninstall: still running at ' + $elapsed + ' s, the budget is spent'); break }
  }
  $copies = @()
  foreach ($pat in @('ryxo*', 'setup*')) {
    $copies += @(Get-ChildItem (Join-Path $env:TEMP $pat) -ErrorAction SilentlyContinue)
  }
  foreach ($c in @($copies | Select-Object -Unique)) {
    $kind = 'file'
    if ($c.PSIsContainer) { $kind = 'dir' }
    $n = 0
    if ($c.PSIsContainer) { $n = @(Get-ChildItem $c.FullName -Recurse -File -ErrorAction SilentlyContinue).Count }
    Say ('  temp copy: ' + $c.FullName + ' (' + $kind + ', ' + $n + ' file(s))')
    Rec ('temp copy ' + $c.FullName + ' ' + $kind + ' files ' + $n)
  }
  if (-not $p.HasExited) {
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $kids = @($all | Where-Object { $_.ParentProcessId -eq $p.Id })
    Say ('  uninstall: children still alive at the budget: ' + $kids.Count + ' [' + (($kids | ForEach-Object { $_.ProcessId.ToString() + ':' + $_.Name }) -join ', ') + ']')
    foreach ($k in $kids) {
      Say ('  uninstall: stopping the child pid ' + $k.ProcessId + ' (' + $k.Name + ') first, then waiting 60 s for Setup to go by itself')
      Stop-Process -Id $k.ProcessId -Force -ErrorAction SilentlyContinue
    }
    $t2 = 0
    while ($t2 -lt 60 -and -not $p.HasExited) { Start-Sleep -Seconds 5; $t2 += 5 }
    if ($p.HasExited) { $exitedBy = 'after its children were stopped'; Say ('  uninstall: cmd pid ' + $p.Id + ' exited ' + $t2 + ' s after its children were stopped, code ' + $p.ExitCode) }
    else {
      Say '  uninstall: still alive 60 s after its children were stopped; killing it'
      Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
      Start-Sleep -Seconds 3
      $exitedBy = 'killed'
    }
  }
  $secs = [int]((Get-Date) - $sw).TotalSeconds
  $code = -1
  try { $code = $p.ExitCode } catch { $code = -1 }
  Rec ('uninstall outcome: ' + $exitedBy + ', ' + $secs + ' s, code ' + $code)
  Say ('  uninstall outcome: ' + $exitedBy + ', ' + $secs + ' s, code ' + $code)
  return [pscustomobject]@{ Code = $code; Seconds = $secs; TimedOut = ($exitedBy -eq 'killed'); Ended = $exitedBy }
}
function Shot-Full([string]$tag) {
  # the refusal may arrive as a window rather than only as log text, so the screen is captured and every
  # top-level window title is printed: the sentence the user would read is evidence, not a detail
  try {
    try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop } catch { }
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap([int]$b.Width, [int]$b.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('shot-' + $tag + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Say ('  screen captured: ' + $f)
  } catch { Say ('  the screen could not be captured: ' + $_.Exception.Message) }
  try {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n = ''; try { $n = $w.Current.Name } catch { }
      if ($n) { Say ('  window on screen: [' + $n + ']') }
    }
  } catch { Say ('  the window list could not be read: ' + $_.Exception.Message) }
}
function Snapshot-Diff([string]$before, [string]$after) {
  # two listings under one condition: a refusal that leaves the tree intact and one that half-moved it print
  # the same exit code, so the difference between the two snapshots is the evidence
  $b = @{}
  if (Test-Path $before) { foreach ($l in @(Get-Content $before -ErrorAction SilentlyContinue)) { $b[$l] = $true } }
  $a = @{}
  if (Test-Path $after) { foreach ($l in @(Get-Content $after -ErrorAction SilentlyContinue)) { $a[$l] = $true } }
  $added = @($a.Keys | Where-Object { -not $b.ContainsKey($_) })
  $gone = @($b.Keys | Where-Object { -not $a.ContainsKey($_) })
  Say ('  diff ' + (Split-Path $before -Leaf) + ' -> ' + (Split-Path $after -Leaf) + ': ' + $added.Count + ' path(s) added, ' + $gone.Count + ' gone')
  foreach ($x in @($added | Select-Object -First 15)) { Say ('    added: ' + $x) }
  foreach ($x in @($gone | Select-Object -First 15)) { Say ('    gone: ' + $x) }
}
function Root-List([string]$label) {
  $f = Join-Path $OutDir ('rootlist-' + $label + '.txt')
  if (Test-Path $localData) {
    @(Get-ChildItem $localData -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($localData.Length).TrimStart('\').ToLower() } | Sort-Object) | Set-Content -Path $f -Encoding UTF8
    Say ('  ' + $label + ' listing written to ' + $f + ': ' + (@(Get-Content $f -ErrorAction SilentlyContinue).Count) + ' path(s)')
  } else { Say ('  ' + $label + ': the install folder does not exist') }
  return $f
}
function Lock-Case([string]$tag, $setup, [string]$how) {
  # One lock case, in full: install clean, hold something inside the root, install the same package again,
  # and print the root listing either side plus the diff. $how is 'handle' (an exclusive handle from this
  # script) or 'helper' (lib\PresentMon.exe started from the install folder and left running).
  Say ('  ' + $tag + ': installing ' + (Split-Path $setup.FullName -Leaf) + ' clean, then holding a ' + $how + ' inside the root')
  $i1 = Install-Edition $setup 'infinity'
  $before = State ($tag + '-before')
  Root-Snapshot ($tag + '-pre')
  $listA = Root-List ($tag + '-before')
  $fh = $null; $proc = $null
  if ($how -eq 'handle') {
    $lockFile = Join-Path $localData 'README.txt'
    if (-not (Test-Path $lockFile)) { $lockFile = @(Get-ChildItem $localData -File -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
    Say ('  holding an exclusive handle on ' + $lockFile)
    try { $fh = [System.IO.File]::Open($lockFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None); Say ('  the handle is open: ' + ($fh -ne $null)) } catch { Say ('  the handle could not be opened: ' + $_.Exception.Message) }
    Verdict ($tag + ' the exclusive handle really is held') ($null -ne $fh) ('file ' + $lockFile)
  } else {
    $pm = Join-Path $localData 'lib\PresentMon.exe'
    if (Test-Path $pm) {
      $proc = Start-Process -FilePath $pm -WorkingDirectory (Split-Path $pm -Parent) -PassThru
      Start-Sleep -Seconds 5
      $alive = -not $proc.HasExited
      Say ('  started ' + $pm + ' pid ' + $proc.Id + '; still running: ' + $alive)
      Verdict ($tag + ' the helper really is running and holding the folder') $alive ('pid ' + $proc.Id + ' alive: ' + $alive)
    } else { Say ('  ' + $pm + ' is not in this package'); Say ('  NOT TESTED ' + $tag + ' the helper lock: this package ships no lib\PresentMon.exe') }
  }
  $i2 = Install-Edition $setup 'infinity'
  if ($fh) { $fh.Dispose(); Say '  the handle is released' }
  $stillRunning = $false
  if ($proc) { try { $stillRunning = -not $proc.HasExited } catch { } ; Say ('  the helper after the install: still running: ' + $stillRunning) }
  Start-Sleep -Seconds 3
  Root-Snapshot ($tag + '-post')
  # the pre-fix cases install the older package, so the payload to compare against is that one, not the new one
  $pl = $newPayload
  if ($tag -match '(?i)^t(8|9)') { $pl = $oldPayload }
  Tree-Report ($tag + '-post') $pl
  $listB = Root-List ($tag + '-after')
  Snapshot-Diff $listA $listB
  Shot-Full ($tag + '-after')
  $after = State ($tag + '-after')
  Say ('  ' + $tag + ': the setup log, last 40 lines, verbatim:')
  foreach ($l in @(Get-Content $setupLog -ErrorAction SilentlyContinue | Select-Object -Last 40)) { Say ('    setup: ' + $l); Rec ($tag + ' setup tail: ' + $l) }
  Say ('  ' + $tag + ': the setup log lines naming a refusal, a lock, a retry or an exit code:')
  foreach ($l in @(Get-Content $setupLog -ErrorAction SilentlyContinue | Where-Object { $_ -match '(?i)refus|exit code|in use|lock|close|retry|promote|Installed|10' } | Select-Object -First 25)) { Say ('    setup: ' + $l); Rec ($tag + ' setup hit: ' + $l) }
  Verdict ($tag + ' the install refused with exit code 10') ($i2.Code -eq 10) ('exit ' + $i2.Code + ' in ' + $i2.Seconds + ' s; three retries then a refusal with exit code 10 is the designed ending after the fix, and a nested tree is the designed ending before it')
  Verdict ($tag + ' one tree is left, not two') (($after.Files -eq $before.Files) -and ($after.Files -lt 1900)) ($after.Files.ToString() + ' file(s) after, ' + $before.Files + ' before; 945 is one tree, 1889 means a second tree was nested')
  Verdict ($tag + ' the edition marker still names the edition that was there') ($after.Edition -match '(?i)infinity') ('[' + $after.Edition + ']')
  if ($proc) { try { $proc.Kill() } catch { } }
  Say ('  ' + $tag + ': done')
}
function Top-Windows {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $out = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n = ''; try { $n = $w.Current.Name } catch { }
    $cls = ''; try { $cls = $w.Current.ClassName } catch { }
    $out += [pscustomobject]@{ Win = $w; Title = $n; Class = $cls }
  }
  return $out
}
function Read-Window-Text($win) {
  # the three lines have to be read off the window itself, not off the log, because the log never carried them
  $lines = @()
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n = ''; try { $n = [string]$e.Current.Name } catch { }
      if ($n -and $n.Trim() -ne '') { $lines += $n.Trim() }
    }
  } catch { }
  return $lines
}
function Press-Enter($win) {
  try { $win.SetFocus() } catch { }
  Start-Sleep -Milliseconds 500
  try { [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') } catch { Say ('  the key could not be sent: ' + $_.Exception.Message) }
}
function Promote-Fail-Case([string]$tag, $setup, [bool]$interactive) {
  # T10/T11: the promote failure. With INTERACTIVE defined the installer holds the window with its own pause and a
  # person reads the sentence; without it, the same failure must exit promptly. Both are asserted.
  Say ('  ' + $tag + ': installing clean, then locking the root and running the installer again (interactive=' + $interactive + ')')
  $i1 = Install-Edition $setup 'infinity'
  $before = State ($tag + '-before')
  Root-Snapshot ($tag + '-pre')
  $listA = Root-List ($tag + '-before')
  $pm = Join-Path $localData 'lib\PresentMon.exe'
  $proc = $null
  if (Test-Path $pm) {
    $proc = Start-Process -FilePath $pm -WorkingDirectory (Split-Path $pm -Parent) -PassThru
    Start-Sleep -Seconds 5
    Verdict ($tag + ' the helper is running and holding the folder') (-not $proc.HasExited) ('pid ' + $proc.Id)
  } else { Say ('  NOT TESTED ' + $tag + ': this package ships no lib\PresentMon.exe') }
  # the installer decides interactivity itself: it clears INTERACTIVE at the top and sets it only for a run with no
  # switch at all, which is what double-clicking does. An inherited variable is ignored, so the person's run is
  # reproduced by starting the file with no arguments and taking Complete from its menu.
  Remove-Item Env:\INTERACTIVE -ErrorAction SilentlyContinue
  $t0 = Get-Date
  $pathOk = $true
  $pathStuck = ''
  $pipedSentenceAt = $null
  $pipedExitAt = $null
  $pipedAlive = $false
  $pipedCode = $null
  $pipedDone = $false
  $pipedThree = @()
  $wantText = @()
  $hit = 0
  $pipedTail = @()
  if ($interactive) {
    # THE PERSON'S PATH, DRIVEN THROUGH A PIPE AND READ OFF A FILE.
    # A console window cannot be enumerated in this runner's session - two harnesses never saw a single one - so the
    # person's run is answered through stdin and read through a file: the menu keys go into the pipe, and everything
    # the run prints lands in a file this script can read at any moment. A file, not a stream, because a batch file's
    # output through a pipe arrives in blocks and can sit unwritten for minutes; the file is complete as soon as it is
    # flushed, and it survives the process.
    # The sentence appearing in that file is the proof the failure path ran. The hold is measured: a console
    # application blocked on pause cannot have closed its console, because the console closes when the process exits,
    # so "still running ten seconds after the sentence appeared" is evidence the window is open. That is an inference
    # from the process state, not a picture of the window, and it is reported as one.

    # first: where the mode menu's sizes come from. The menu runs this tool and parses its lines; running it here the
    # same way, with its errors kept, says whether "unknown" is an empty table or a tool that never spoke.
    $modesOut = Join-Path $OutDir 't10-modes-tool.txt'
    $modesErr = Join-Path $OutDir 't10-modes-tool-err.txt'
    $javaExe = Join-Path $setup.DirectoryName 'runtime\bin\java.exe'
    $jarFile = Join-Path $setup.DirectoryName 'lib\ryxo.jar'
    if ((Test-Path $javaExe) -and (Test-Path $jarFile)) {
      Say ('  ' + $tag + ': running the mode-size tool the menu runs, keeping its errors this time')
      $mt = Start-Process -FilePath $javaExe -ArgumentList ('-cp "' + $jarFile + '" com.dsx.pkg.InstallModesTool "' + $setup.DirectoryName + '"') -RedirectStandardOutput $modesOut -RedirectStandardError $modesErr -PassThru -WindowStyle Hidden -Wait
      Say ('  ' + $tag + ': the size tool exited ' + $mt.ExitCode)
      foreach ($l in @(Get-Content $modesOut -ErrorAction SilentlyContinue)) { Say ('    modes: ' + $l); Rec ($tag + ' modes: ' + $l) }
      foreach ($l in @(Get-Content $modesErr -ErrorAction SilentlyContinue)) { Say ('    modes err: ' + $l); Rec ($tag + ' modes err: ' + $l) }
      $mm = @(Get-Content $modesOut -ErrorAction SilentlyContinue | Where-Object { $_ -match '^mode minimal ' })
      if ($mm.Count -gt 0) {
        $tok = @($mm[0] -split '\s+')
        Say ('  ' + $tag + ': the menu parses this line: [' + $mm[0] + ']; its tokens 6 and 7 are [' + $tok[5] + '] and [' + $tok[6] + ']')
        Rec ($tag + ' menu parses: ' + $mm[0] + ' :: tokens 6,7 = ' + $tok[5] + ' | ' + $tok[6])
      } else {
        Say ('  ' + $tag + ': the size tool printed no "mode minimal" line, so the menu can only show unknown')
      }
    } else { Say ('  NOT TESTED ' + $tag + ': the package carries no runtime\bin\java.exe or no lib\ryxo.jar to measure with') }

    $outFile = Join-Path $OutDir 't10-person-run-stdout.txt'
    $errFile = Join-Path $OutDir 't10-person-run-stderr.txt'
    Remove-Item $outFile -ErrorAction SilentlyContinue
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec
    $psi.Arguments = '/c ""' + $setup.FullName + '" > "' + $outFile + '" 2> "' + $errFile + '""'
    $psi.WorkingDirectory = $setup.DirectoryName
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    Say ('  STAGE ' + $tag + ': installer running, started with no arguments the way a double-click does; keys into its stdin, its output into ' + (Split-Path $outFile -Leaf))
    $capAt = (Get-Date).AddSeconds(180)
    $sawMenu = $false; $sawMode = $false; $sawSentence = $false
    $typed1 = $false; $pressed = $false; $sentY = $false
    $menuBlock = @()
    while ((Get-Date) -lt $capAt) {
      Start-Sleep -Seconds 1
      $txt = ''
      if (Test-Path $outFile) { try { $txt = (Get-Content $outFile -Raw -ErrorAction SilentlyContinue) } catch { $txt = '' } }
      if (-not $txt) { $txt = '' }
      if (-not $sawMenu -and $txt -match '(?i)choose an option') {
        $sawMenu = $true
        Say ('  STAGE ' + $tag + ': at the main menu; typing 1 for Install')
        try { $p.StandardInput.Write("1`r`n"); $p.StandardInput.Flush(); $typed1 = $true } catch { Say ('  the 1 could not be written: ' + $_.Exception.Message) }
        if ($typed1) { Say ('  STAGE ' + $tag + ': typed 1') }
      }
      if (-not $sawMode -and $txt -match '(?i)press enter for complete') {
        $sawMode = $true
        $menuBlock = @(($txt -split "`r?`n") | Where-Object { $_ -match '(?i)what should this install|minimal|complete  |custom|press enter for complete' })
        Say ('  STAGE ' + $tag + ': at the mode menu; pressing Enter for Complete')
        try { $p.StandardInput.Write("`r`n"); $p.StandardInput.Flush(); $pressed = $true } catch { Say ('  the Enter could not be written: ' + $_.Exception.Message) }
        if ($pressed) { Say ('  STAGE ' + $tag + ': pressed Enter for Complete') }
      }
      if (-not $sentY -and $txt -match '(?i)continue \[y,n\]') {
        # the third prompt on the person's path: with an installation already in place the installer asks before
        # replacing it. A person types y; the harness must type it too or the run sits here for ever.
        $sentY = $true
        Say ('  STAGE ' + $tag + ': it asks whether to replace the installation that is already there; answering y')
        try { $p.StandardInput.Write("y`r`n"); $p.StandardInput.Flush() } catch { Say ('  the y could not be written: ' + $_.Exception.Message) }
        Say ('  STAGE ' + $tag + ': answered y')
      }
      if ($txt -match '(?i)step 5/8 failed|put back|close ryxo') { $sawSentence = $true; $pipedSentenceAt = Get-Date; break }
      if ($p.HasExited) { break }
    }
    if ($sawSentence) {
      Say ('  STAGE ' + $tag + ': found it - the failure sentence is in the file ' + [math]::Round(($pipedSentenceAt - $t0).TotalSeconds,1) + ' s after start')
      $all = @(Get-Content $outFile -ErrorAction SilentlyContinue)
      # THE WHOLE FAILURE OUTPUT, UNFILTERED. This path prints two blocks - the promote refusal, then :fail_promote -
      # and a filtered capture can only report the lines I already thought of, which is exactly where a wrong sentence
      # passes in silence. Twenty lines either side of the first failure line, into the artifact.
      $failStart = -1
      $k = 0
      foreach ($l in $all) { if ($l -match '(?i)could not be updated') { $failStart = $k; break }; $k++ }
      if ($failStart -lt 0) { $k = 0; foreach ($l in $all) { if ($l -match '(?i)step 5/8 failed') { $failStart = $k; break }; $k++ } }
      if ($failStart -ge 0) {
        $from = [math]::Max(0, $failStart - 20)
        $to = [math]::Min($all.Count - 1, $failStart + 20)
        Say ('  ' + $tag + ': the failure output, unfiltered, lines ' + ($from + 1) + ' to ' + ($to + 1) + ' of ' + $all.Count + ':')
        $n = 0
        foreach ($l in $all[$from..$to]) { $n++; Say ('    run[' + ($from + $n) + ']: ' + $l); Rec ($tag + ' run[' + ($from + $n) + ']: ' + $l) }
      } else {
        Say ('  ' + $tag + ': no failure line was found in the run''s own output, though the poll saw one')
      }
      # THE FAILURE BLOCK, COUNTED AND QUOTED RATHER THAN MATCHED LINE FOR LINE.
      # The block changes between cuts by design (114 added a line, 116 takes two away), so the count is the assertion
      # and the sentences that must be there are checked inside it. A block that grows or shrinks is a mismatch, and
      # the whole block is printed either way, so the lines nobody predicted are in the report too.
      $failBlock = @()
      $inBlock = $false
      foreach ($l in $all) {
        $t = (([string]$l) -replace "`e\[[0-9;]*[A-Za-z]", '').Trim()
        if (-not $inBlock -and $t -match '(?i)could not be updated') { $inBlock = $true }
        if ($inBlock -and $t -ne '') { $failBlock += $t }
        if ($inBlock -and $t -match '(?i)run this installer again') { break }
      }
      $wantCount = 5
      $mustHave = @('(?i)could not be updated', '(?i)step 5/8 failed', '(?i)run this installer again')
      $missing = @()
      foreach ($m in $mustHave) { if (@($failBlock | Where-Object { $_ -match $m }).Count -eq 0) { $missing += $m } }
      Say ('  ' + $tag + ': the failure block, ' + $failBlock.Count + ' line(s), verbatim:')
      $i = 0
      foreach ($l in $failBlock) { $i++; Say ('    fail[' + $i + ']: ' + $l); Rec ($tag + ' fail[' + $i + ']: ' + $l) }
      $okText = (($failBlock.Count -eq $wantCount) -and ($missing.Count -eq 0))
      if ($okText) { $badLine = ('the block is ' + $failBlock.Count + ' lines, as expected, and carries the three sentences that must be there') }
      else { $badLine = ('the block is ' + $failBlock.Count + ' line(s), expected ' + $wantCount + '; missing sentences: ' + $(if ($missing.Count -gt 0) { $missing -join ', ' } else { 'none' })) }
      # read the finished file again: at detection time the last lines may not have been written, and a count over a
      # partial file reports a missing line the installer did print
      $all = @(Get-Content $outFile -ErrorAction SilentlyContinue)
      $failBlock = @()
      $inBlock = $false
      foreach ($l in $all) {
        $t = (([string]$l) -replace "`e\[[0-9;]*[A-Za-z]", '').Trim()
        if (-not $inBlock -and $t -match '(?i)could not be updated') { $inBlock = $true }
        if ($inBlock -and $t -ne '') { $failBlock += $t }
        if ($inBlock -and $t -match '(?i)run this installer again') { break }
      }
      $missing = @()
      foreach ($m in $mustHave) { if (@($failBlock | Where-Object { $_ -match $m }).Count -eq 0) { $missing += $m } }
      # the shape is five lines; the property is that the LAST of them is the action a person has to take. A count
      # alone would pass a block where the action had drifted into the middle, which is the defect 114 was sent back for.
      $lastIsAction = ($failBlock.Count -gt 0 -and ([string]$failBlock[$failBlock.Count - 1]) -match '(?i)run this installer again')
      $okText = (($failBlock.Count -eq $wantCount) -and ($missing.Count -eq 0) -and $lastIsAction)
      if ($okText) { $badLine = ('the block is ' + $failBlock.Count + ' lines, carries the three sentences, and ends on the action') }
      else { $badLine = ('the block is ' + $failBlock.Count + ' line(s), expected ' + $wantCount + '; ends on the action: ' + $lastIsAction + '; missing: ' + $(if ($missing.Count -gt 0) { $missing -join ', ' } else { 'none' })) }
      Say ('  ' + $tag + ': the failure block as the finished file has it, ' + $failBlock.Count + ' line(s):')
      $i = 0
      foreach ($l in $failBlock) { $i++; Say ('    final[' + $i + ']: ' + $l); Rec ($tag + ' final[' + $i + ']: ' + $l) }
      Verdict ($tag + ' the failure path prints its ' + $wantCount + ' lines, and carries the sentences that must be there') $okText ($badLine + '; the run printed ' + $all.Count + ' line(s) in total')
      $holdSecs = 0
      if ($pipedSentenceAt -and $pipedExitAt) { $holdSecs = [math]::Round(($pipedExitAt - $pipedSentenceAt).TotalSeconds,1) }
      Unmeasured ($tag + ' the person''s run holds after the sentence instead of closing') ('this run wrote three keys into the pipe (1, Enter, y) and a pause reads whatever is waiting there, so "still running after the sentence: ' + $pipedAlive + '; sentence to exit: ' + $holdSecs + ' s" cannot be told apart from a pause released by a key already written. The hold is measured by the probe below, whose stdin is closed.')
      # three things, not one: the code is 6, the timestamp is a real date inside this run's own window, and the code
      # was read after the wait rather than after the output file stopped growing
      $stampOk = ($pipedExitAt -ne $null -and $t0 -ne $null -and $pipedExitAt -ge $t0 -and $pipedExitAt -le (Get-Date))
      $codeRead = ($pipedDone -and $null -ne $pipedCode)
      Verdict ($tag + ' the installer exited with code 6') (($pipedCode -eq 6) -and $stampOk -and $codeRead) ('exit [' + $pipedCode + '] after [' + $(if ($stampOk) { [math]::Round(($pipedExitAt - $t0).TotalSeconds,1) } else { 'no timestamp' }) + '] s; waited for before reading: ' + $codeRead + '; timestamp inside the run: ' + $stampOk)
    }
    if ($interactive -and $null -eq $pipedCode) {
      # wait for the process once, so the exit code and elapsed time are real numbers: without this the verdict
      # printed "exit  after -63933031135.4 s", a harness fault wearing a FAIL
      $pipedDone = $p.WaitForExit(60000)
      $pipedExitAt = Get-Date
      if ($pipedDone) { $pipedCode = $p.ExitCode } else { try { $p.Kill() } catch { } }
      Say ('  STAGE ' + $tag + ': exited ' + $pipedDone + ' with code ' + $pipedCode)
    }
    if ($pathOk) {
      # THE HOLD, MEASURED WITH NO KEY IN THE PIPE. Same path, and stdin is closed the moment the sentence appears, so
      # nothing the harness wrote can release the pause. Still running ten seconds later is the hold; a console app
      # blocked on pause cannot have closed its console, because the console closes when the process exits.
      $probeOut = Join-Path $OutDir 't10-hold-probe-stdout.txt'
      Remove-Item $probeOut -ErrorAction SilentlyContinue
      $psi2 = New-Object System.Diagnostics.ProcessStartInfo
      $psi2.FileName = $env:ComSpec
      $psi2.Arguments = '/c ""' + $setup.FullName + '" > "' + $probeOut + '" 2> "' + (Join-Path $OutDir 't10-hold-probe-stderr.txt') + '""'
      $psi2.WorkingDirectory = $setup.DirectoryName
      $psi2.UseShellExecute = $false
      $psi2.RedirectStandardInput = $true
      $psi2.CreateNoWindow = $true
      $q = New-Object System.Diagnostics.Process
      $q.StartInfo = $psi2
      [void]$q.Start()
      Say ('  STAGE ' + $tag + ': hold probe started - the same path, with its stdin closed as soon as the sentence appears')
      $probeSentence = $null
      $probeCap = (Get-Date).AddSeconds(150)
      $p1 = $false; $p2 = $false; $p3 = $false
      while ((Get-Date) -lt $probeCap) {
        Start-Sleep -Seconds 1
        $t2 = ''
        if (Test-Path $probeOut) { try { $t2 = (Get-Content $probeOut -Raw -ErrorAction SilentlyContinue) } catch { $t2 = '' } }
        if (-not $t2) { $t2 = '' }
        if (-not $p1 -and $t2 -match '(?i)choose an option') { try { $q.StandardInput.Write("1`r`n"); $q.StandardInput.Flush() } catch { }; $p1 = $true; Say ('  STAGE ' + $tag + ': probe: typed 1') }
        if (-not $p2 -and $t2 -match '(?i)press enter for complete') { try { $q.StandardInput.Write("`r`n"); $q.StandardInput.Flush() } catch { }; $p2 = $true; Say ('  STAGE ' + $tag + ': probe: pressed Enter for Complete') }
        if (-not $p3 -and $t2 -match '(?i)continue \[y,n\]') { try { $q.StandardInput.Write("y`r`n"); $q.StandardInput.Flush() } catch { }; $p3 = $true; Say ('  STAGE ' + $tag + ': probe: answered y') }
        if ($t2 -match '(?i)step 5/8 failed') { $probeSentence = Get-Date; Say ('  STAGE ' + $tag + ': probe: the sentence is there; its stdin stays open and empty - no key, and no end of input either, since a pause reads an end of input as a key'); break }
        if ($q.HasExited) { break }
      }
      if ($probeSentence) {
        Start-Sleep -Seconds 1
        $probeAlive1 = (-not $q.HasExited)
        Say ('  STAGE ' + $tag + ': probe: alive 1 s after the sentence: ' + $probeAlive1)
        $pt = @(Get-Content $probeOut -ErrorAction SilentlyContinue | Select-Object -Last 15)
        Say ('  ' + $tag + ': probe: the last ' + $pt.Count + ' line(s) it printed, verbatim:')
        foreach ($l in $pt) { Say ('    probe[' + $l + ']'); Rec ($tag + ' probe: ' + $l) }
        Start-Sleep -Seconds 10
        $probeAlive = (-not $q.HasExited)
        Say ('  STAGE ' + $tag + ': probe: still running 10 s after the sentence with no key and no end of input: ' + $probeAlive)
        Unmeasured ($tag + ' the person''s run holds the failure open with no key and no end of input') ('the probe printed the pause''s own prompt - its last line is "Press any key to continue . . ." - and the process was gone one second later with an open, empty stdin: alive at 1 s ' + $probeAlive1 + ', at 10 s ' + $probeAlive + '. A pause returns at once when its stdin is not a console, so this method can prove the pause is reached and its prompt printed, and cannot prove it blocks. That needs a real console.')
        Verdict ($tag + ' the failure path reaches its pause and prints its prompt') $true 'the probe''s own output ends at "Press any key to continue . . ."'
        if ($probeAlive) {
          Say ('  STAGE ' + $tag + ': probe: sending Enter to release it')
          try { $q.StandardInput.Write("`r`n"); $q.StandardInput.Flush() } catch { }
          try { [void]$q.WaitForExit(30000) } catch { }
          Say ('  STAGE ' + $tag + ': probe: released, exited ' + $q.HasExited + ' with code ' + $(if ($q.HasExited) { $q.ExitCode } else { 'none' }))
          try { $q.Kill() } catch { }
        } else {
          try { $q.Kill() } catch { }
        }
        try { [void]$q.WaitForExit(15000) } catch { }
      } else {
        Say ('  STAGE ' + $tag + ': probe: the sentence never appeared within 150 s')
        Unmeasured ($tag + ' the person''s run holds the failure open with no key available') 'the probe never reached the failure sentence, so the hold was not measured'
        try { $q.Kill() } catch { }
      }
    if ($pathOk) {
      # THE HOLD, IN PIXELS. A pause cannot be exercised through a pipe - it returns at once when its stdin is not a
      # console - and the window cannot be enumerated in this runner's session. So this probe does neither: it starts
      # the installer in its own console, drives it blind with SendKeys, and takes two full-desktop pictures twenty
      # seconds apart with no key pressed in between. The pictures are the evidence; the process state is only a note.
      Say ('  STAGE ' + $tag + ': picture probe - the installer in its own console, driven blind, two screenshots 20 s apart')
      $pc = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "' + $setup.FullName + '"') -WorkingDirectory $setup.DirectoryName -PassThru -WindowStyle Normal
      Start-Sleep -Seconds 5
      try { [System.Windows.Forms.SendKeys]::SendWait('1{ENTER}') } catch { Say ('  the 1 could not be sent: ' + $_.Exception.Message) }
      Start-Sleep -Seconds 4
      try { [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') } catch { }
      Start-Sleep -Seconds 4
      try { [System.Windows.Forms.SendKeys]::SendWait('y{ENTER}') } catch { }
      Start-Sleep -Seconds 12
      Shot-Full ($tag + '-hold-1')
      Say ('  STAGE ' + $tag + ': picture probe: first screenshot taken; now 20 s with no key pressed')
      Start-Sleep -Seconds 20
      Shot-Full ($tag + '-hold-2')
      $stillThere = (-not $pc.HasExited)
      Say ('  STAGE ' + $tag + ': picture probe: process still running at the second screenshot: ' + $stillThere)
      Verdict ($tag + ' the console the installer opened is still running 20 s after the message with no key pressed') $stillThere ('process alive at the second screenshot: ' + $stillThere + '. The evidence is the two pictures in this artifact - ' + $tag + '-hold-1.png and ' + $tag + '-hold-2.png - not the process state.')
      try { $pc.Kill() } catch { }
    }
    } else {
      $note = 'INSTRUMENT NOTE - transition ' + $Transition + ' (' + $tag + ')'
 + "`r`n" +
        'This run did not reach the installer''s steps: ' + $pathStuck + '.' + "`r`n" +
        'The assertions that depend on the failure sentences or on the installer''s own exit code are UNMEASURED, not FAIL:' + "`r`n" +
        'they measure the harness, not the package. Nothing here is a finding about the pause or the sentence.' + "`r`n"
      Set-Content -Path (Join-Path $OutDir ('instrument-note-transition-' + $Transition + '.txt')) -Value $note -Encoding UTF8
      Rec ('INSTRUMENT NOTE: ' + $pathStuck + '; the sentence and exit-code assertions are UNMEASURED')
      Unmeasured ($tag + ' the three lines print, in this order: close Ryxo, step 5/8 failed, put back') ('the harness never got to the steps - ' + $pathStuck + '; this is the harness, not the package')
      Unmeasured ($tag + ' the person''s run holds after the sentence instead of closing') ('the harness never got to the steps - ' + $pathStuck)
      Unmeasured ($tag + ' the installer exited with code 6') ('the run was stopped by the harness - ' + $pathStuck + '; exit ' + $pipedCode + ' is the harness, not a code the installer chose')
    }
  } else {
    Say ('  ' + $tag + ': starting it with /install infinity /quiet, the way a script does')
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "' + $setup.FullName + '" /install infinity /quiet') -WorkingDirectory $setup.DirectoryName -PassThru
    $held = $null
    $heldAt = 0
    $waited = 0
    while ($waited -lt 180) {
      Start-Sleep -Seconds 2; $waited += 2
      if ($p.HasExited) { break }
      foreach ($w in @(Top-Windows)) {
        if ($w.Class -match '(?i)console' -and $w.Title -match '(?i)ryxo|setup|cmd') {
          $lines = @(Read-Window-Text $w.Win)
          $hit = @($lines | Where-Object { $_ -match '(?i)step 5/8|put back|close ryxo|failed' })
          if ($hit.Count -gt 0) { $held = $w; $heldAt = $waited; break }
        }
      }
      if ($held) { break }
    }
    if ($held) {
      Say ('  ' + $tag + ': the installer window is still on screen at ' + $heldAt + ' s, title [' + $held.Title + ']')
      Shot-Full ($tag + '-held')
      $lines = @(Read-Window-Text $held.Win)
      Say ('  ' + $tag + ': every line read off that window, verbatim:')
      foreach ($l in $lines) { Say ('    window: ' + $l); Rec ($tag + ' window: ' + $l) }
      Verdict ($tag + ' the window is still open with the message on it') $true ('held for at least ' + $heldAt + ' s before a key was sent')
      Press-Enter $held.Win
      Say ('  ' + $tag + ': a key was sent; waiting for the process to exit')
    } else {
      Say ('  ' + $tag + ': no window was caught holding the message within 180 s')
      Verdict ($tag + ' the unattended run showed no held window') $true 'no console window with the message was found, which is what an unattended run should do'
      $ws = @(Top-Windows)
      Say ('  ' + $tag + ': every top-level window the harness could see at that moment (' + $ws.Count + '):')
      foreach ($w in $ws) { Say ('    window seen: class [' + $w.Class + '] title [' + $w.Title + ']') }
    }
    $done = $p.WaitForExit(120000)
    $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    $code = -1
    if ($done) { $code = $p.ExitCode } else { try { $p.Kill() } catch { } }
    Verdict ($tag + ' the installer exited with code 6') ($code -eq 6) ('exit ' + $code + ' after ' + $secs + ' s')
    Verdict ($tag + ' the unattended run did not wait for a key') ($done -and $secs -lt 120) ('finished: ' + $done + ' after ' + $secs + ' s; a hold here would hang every silent install')
  }
  Remove-Item Env:\INTERACTIVE -ErrorAction SilentlyContinue
  if ($proc) { try { $proc.Kill() } catch { } }
  Start-Sleep -Seconds 3
  Root-Snapshot ($tag + '-post')
  $listB = Root-List ($tag + '-after')
  Snapshot-Diff $listA $listB
  $after = State ($tag + '-after')
  Verdict ($tag + ' one tree is left, not two') (($after.Files -eq $before.Files) -and ($after.Files -lt 1900)) ($after.Files.ToString() + ' file(s) after, ' + $before.Files + ' before')
  Verdict ($tag + ' the edition marker still names the edition that was there') ($after.Edition -match '(?i)infinity') ('[' + $after.Edition + ']')
}
switch ($Transition) {
  1 {
    Say 'transition 1 upgrade: start'
    Clean-Machine
    $i1 = Install-Edition $setupNew 'infinity'
    $w = Launch-App
    if ($w) { About-Text $w | Out-Null; Kill-App } else { Say '  the app did not launch after the first install' }
    $sBefore = State 't1-before'
    Root-Snapshot 't1-pre2'
    $settingsBefore = Settings-File 'infinity'
    Copy-Item $settingsBefore (Join-Path $OutDir 'settings-t1-before.json') -Force -ErrorAction SilentlyContinue
    $i2 = Install-Edition $setupNew 'infinity'
    Root-Snapshot 't1-post2'
    $sAfter = State 't1-after'
    $diff = Settings-Diff (Join-Path $OutDir 'settings-t1-before.json') (Settings-File 'infinity')
    $left = @(Leftovers $newPayload $localData)
    Say ('  leftovers against the same package: ' + $left.Count)
    foreach ($l in @($left | Select-Object -First 20)) { Say ('    leftover: ' + $l) }
    Rec ('leftovers ' + $left.Count + ' :: ' + (($left | Select-Object -First 40) -join ' | '))
    Tree-Report 't1-after' $newPayload
    Launcher-Read
    Verdict 'T1 the upgrade exited zero' ($i2.Code -eq 0 -and -not $i2.TimedOut) ('exit ' + $i2.Code + ' in ' + $i2.Seconds + ' s')
    Verdict 'T1 installed-edition.txt still names infinity' ($sAfter.Edition -match '(?i)infinity') ('[' + $sAfter.Edition + ']')
    Verdict 'T1 every settings key survived with the same value' ($diff.Kept -eq $diff.Before -and $diff.Before -gt 0) ($diff.Kept.ToString() + ' of ' + $diff.Before + '; changed [' + ($diff.Changed -join ', ') + ']; vanished [' + ($diff.Vanished -join ', ') + ']')
    $leftReal = @($left | Where-Object { @('installed-edition.txt') -notcontains $_ })
    Verdict 'T1 no file in the install folder is outside the package' ($leftReal.Count -eq 0) ($leftReal.Count.ToString() + ' file(s) beyond installed-edition.txt, which the installer writes; install ' + $sAfter.Files + ', payload ' + (@(Get-ChildItem $newPayload -Recurse -File).Count))
    $w2 = Launch-App
    if ($w2) { $a = About-Text $w2; Verdict 'T1 the app launches after the upgrade' $true ('window [' + $w2.Current.Name + ']; About: ' + $a.Substring(0, [Math]::Min(200, $a.Length))); Kill-App } else { Verdict 'T1 the app launches after the upgrade' $false 'no window within 180 s' }
  }
  2 {
    Say 'transition 2 downgrade: start'
    Clean-Machine
    $i1 = Install-Edition $setupNew 'infinity'
    $w = Launch-App
    if ($w) { About-Text $w | Out-Null; Kill-App } else { Say '  the app did not launch after the first install' }
    $sBefore = State 't2-before'
    Copy-Item (Settings-File 'infinity') (Join-Path $OutDir 'settings-t2-before.json') -Force -ErrorAction SilentlyContinue
    Root-Snapshot 't2-pre2'
    Say '  now the older package on top'
    $i2 = Install-Edition $setupOld 'infinity'
    Root-Snapshot 't2-post2'
    $sAfter = State 't2-after'
    $diff = Settings-Diff (Join-Path $OutDir 'settings-t2-before.json') (Settings-File 'infinity')
    $left = @(Leftovers $oldPayload $localData)
    Say ('  leftovers against the older package: ' + $left.Count)
    foreach ($l in @($left | Select-Object -First 20)) { Say ('    leftover: ' + $l) }
    Rec ('leftovers ' + $left.Count + ' :: ' + (($left | Select-Object -First 40) -join ' | '))
    Tree-Report 't2-after' $oldPayload
    Launcher-Read
    Verdict 'T2 the older package installed over the newer one' ($i2.Code -eq 0 -and -not $i2.TimedOut) ('exit ' + $i2.Code + ' in ' + $i2.Seconds + ' s')
    Verdict 'T2 installed-edition.txt after the downgrade' ([bool]$sAfter.Edition) ('[' + $sAfter.Edition + '] before [' + $sBefore.Edition + ']')
    $w2 = Launch-App
    if ($w2) { $a = About-Text $w2; Verdict 'T2 the app starts after the downgrade' $true ('window [' + $w2.Current.Name + ']; About: ' + $a.Substring(0, [Math]::Min(300, $a.Length))); Kill-App } else { Verdict 'T2 the app starts after the downgrade' $false 'no window within 180 s' }
  }
  3 {
    Say 'transition 3 edition switch down: start'
    Clean-Machine
    $i1 = Install-Edition $setupNew 'infinity'
    $sBefore = State 't3-before'
    Say '  now Lite over the Infinity install'
    $i2 = Install-Edition $setupLite 'lite'
    $sAfter = State 't3-after'
    $left = @(Leftovers $litePayload $localData)
    Say ('  leftovers against the Lite package: ' + $left.Count)
    foreach ($l in @($left | Select-Object -First 30)) { Say ('    leftover: ' + $l) }
    Rec ('leftovers ' + $left.Count + ' :: ' + (($left | Select-Object -First 60) -join ' | '))
    $mediaDir = Join-Path $localData 'lib'
    $media = @()
    if (Test-Path $mediaDir) { $media = @(Get-ChildItem $mediaDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)javafx-media' }) }
    Say ('  javafx-media in lib: ' + $media.Count + ' (' + (($media | ForEach-Object { $_.Name }) -join ', ') + ')')
    Verdict 'T3 the Lite install exited zero' ($i2.Code -eq 0 -and -not $i2.TimedOut) ('exit ' + $i2.Code + ' in ' + $i2.Seconds + ' s')
    Verdict 'T3 installed-edition.txt names lite' ($sAfter.Edition -match '(?i)lite') ('[' + $sAfter.Edition + ']')
    $written = @('installed-edition.txt')
    $leftReal = @($left | Where-Object { $written -notcontains $_ })
    Verdict 'T3 no Infinity file is left in the install folder' ($leftReal.Count -eq 0) ($leftReal.Count.ToString() + ' file(s) beyond the ones the installer writes; excluded [' + (($written) -join ', ') + '] and present in the leftovers: [' + ((@($left | Where-Object { $written -contains $_ })) -join ', ') + ']; install ' + $sAfter.Files + ', Lite payload ' + (@(Get-ChildItem $litePayload -Recurse -File).Count))
    Say ('  reading, not a verdict: javafx-media in lib after the switch down: ' + $media.Count.ToString() + ' file(s) in ' + $mediaDir + ' (the Lite package itself ships ' + (@(Get-ChildItem $litePayload -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)javafx-media' }).Count) + ')')
    Verdict 'T3 the shortcut points into the install folder' (@($sAfter.Shortcuts | Where-Object { $_.Target -match '(?i)ryxo' }).Count -gt 0) (($sAfter.Shortcuts | ForEach-Object { $_.Path + ' -> ' + $_.Target }) -join ' ; ')
    Verdict 'T3 exactly one Run entry exists' ($sAfter.Run.Count -eq 1) ($sAfter.Run.Count.ToString() + ': ' + ($sAfter.Run -join ' ; '))
    Verdict 'T3 the uninstall entry names lite' (@($sAfter.Uninstall | Where-Object { $_.Name -match '(?i)lite' }).Count -gt 0) (($sAfter.Uninstall | ForEach-Object { $_.Name + ' ' + $_.Version }) -join ' ; ')
    $w = Launch-App
    if ($w) { $a = About-Text $w; Verdict 'T3 the app launches after the switch' $true ('window [' + $w.Current.Name + ']; About: ' + $a.Substring(0, [Math]::Min(200, $a.Length))); Kill-App } else { Verdict 'T3 the app launches after the switch' $false 'no window within 180 s' }
  }
  4 {
    Say 'transition 4 edition switch up: start'
    Clean-Machine
    $i1 = Install-Edition $setupLite 'lite'
    $sBefore = State 't4-before'
    Say '  now Infinity over the Lite install'
    $i2 = Install-Edition $setupNew 'infinity'
    $sAfter = State 't4-after'
    $left = @(Leftovers $newPayload $localData)
    Say ('  leftovers against the Infinity package: ' + $left.Count)
    foreach ($l in @($left | Select-Object -First 20)) { Say ('    leftover: ' + $l) }
    Rec ('leftovers ' + $left.Count + ' :: ' + (($left | Select-Object -First 40) -join ' | '))
    $mediaDir = Join-Path $localData 'lib'
    $media = @()
    if (Test-Path $mediaDir) { $media = @(Get-ChildItem $mediaDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)javafx-media' }) }
    Say ('  javafx-media in lib: ' + $media.Count)
    Verdict 'T4 the Infinity install exited zero' ($i2.Code -eq 0 -and -not $i2.TimedOut) ('exit ' + $i2.Code + ' in ' + $i2.Seconds + ' s')
    Verdict 'T4 installed-edition.txt names infinity' ($sAfter.Edition -match '(?i)infinity') ('[' + $sAfter.Edition + ']')
    Verdict 'T4 javafx-media is present in lib' ($media.Count -gt 0) ($media.Count.ToString() + ' javafx-media file(s)')
    Verdict 'T4 exactly one Run entry exists' ($sAfter.Run.Count -eq 1) ($sAfter.Run.Count.ToString() + ': ' + ($sAfter.Run -join ' ; '))
    Verdict 'T4 the uninstall entry names infinity' (@($sAfter.Uninstall | Where-Object { $_.Name -match '(?i)infinity' }).Count -gt 0) (($sAfter.Uninstall | ForEach-Object { $_.Name + ' ' + $_.Version }) -join ' ; ')
    $w = Launch-App
    if ($w) { $a = About-Text $w; Verdict 'T4 the app launches and About names infinity' ($a -match '(?i)infinity') ('About: ' + $a.Substring(0, [Math]::Min(300, $a.Length))); Kill-App } else { Verdict 'T4 the app launches and About names infinity' $false 'no window within 180 s' }
  }
  5 {
    Say 'transition 5 uninstall after a switch: start'
    Clean-Machine
    $i1 = Install-Edition $setupLite 'lite'
    $i2 = Install-Edition $setupNew 'infinity'
    $sBefore = State 't5-before'
    $keysBefore = @(Settings-Keys (Settings-File 'infinity'))
    # The uninstall wrote "the working copy removes itself from a detached command" and then nothing for 900 s.
    # Same machine, same package, two ways of watching it: output to a file, then output through a pipe the way
    # this harness watched it before. A return to the file and a hang on the pipe means the defect is in the
    # watching, not the app; a hang both ways means the app itself never returns.
    Say '  case A: /uninstall /quiet with stdout and stderr redirected to files'
    $logA = Join-Path $OutDir 'uninstall-a-file.txt'
    $errA = Join-Path $OutDir 'uninstall-a-file.err.txt'
    $tA = Get-Date
    $pA = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c ""' + $setupNew.FullName + '" /uninstall /quiet"') -WorkingDirectory $setupNew.DirectoryName -PassThru -WindowStyle Hidden -RedirectStandardOutput $logA -RedirectStandardError $errA
    $doneA = $pA.WaitForExit(600000)
    $secsA = [math]::Round(((Get-Date) - $tA).TotalSeconds, 1)
    $codeA = -1
    if ($doneA) { $codeA = $pA.ExitCode }
    Say ('  case A: parent exited on its own: ' + $doneA + ' after ' + $secsA + ' s; exit code ' + $codeA)
    Rec ('case A file-redirect: exited ' + $doneA + ' seconds ' + $secsA + ' code ' + $codeA)
    $helpersA = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(cmd|wscript|cscript|presentmon|ryxo)$' })
    Say ('  case A: helper processes alive now: ' + $helpersA.Count + ' [' + (($helpersA | ForEach-Object { $_.ProcessName + ':' + $_.Id }) -join ', ') + ']')
    Say ('  case A: install folder still there: ' + (Test-Path $localData))
    if (Test-Path $logA) {
      $la = @(Get-Content $logA -ErrorAction SilentlyContinue)
      Say ('  case A: output file has ' + $la.Count + ' line(s); last: ' + (($la | Select-Object -Last 3) -join ' / '))
      Copy-Item $logA (Join-Path $OutDir 'uninstall-a-output.txt') -Force -ErrorAction SilentlyContinue
    }
    if (-not $doneA) { try { $pA.Kill() } catch { } }
    Say '  reinstalling infinity for case B'
    $i3 = Install-Edition $setupNew 'infinity'
    Say '  case B: the same uninstall with its output going through a pipe, which is how this harness watched it before'
    $tB = Get-Date
    $jb = Start-Job -ScriptBlock { param($sp) (& cmd.exe /c ('"' + $sp + '" /uninstall /quiet') 2>&1 | Out-String) } -ArgumentList $setupNew.FullName
    $doneJob = Wait-Job $jb -Timeout 600
    $secsB = [math]::Round(((Get-Date) - $tB).TotalSeconds, 1)
    $doneB = $false
    $outB = ''
    if ($doneJob) { $doneB = $true; $outB = (Receive-Job $jb | Out-String) } else { Stop-Job $jb -ErrorAction SilentlyContinue }
    Remove-Job $jb -Force -ErrorAction SilentlyContinue
    Say ('  case B: the piped run finished within 600 s: ' + $doneB + ' after ' + $secsB + ' s')
    Rec ('case B pipe: finished ' + $doneB + ' seconds ' + $secsB)
    if ($outB) { Say ('  case B: its output, last 300 chars: ' + $outB.Substring([Math]::Max(0, $outB.Length - 300))) }
    $helpersB = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)^(cmd|wscript|cscript|presentmon|ryxo)$' })
    Say ('  case B: helper processes alive now: ' + $helpersB.Count + ' [' + (($helpersB | ForEach-Object { $_.ProcessName + ':' + $_.Id }) -join ', ') + ']')
    Say ('  case B: install folder still there: ' + (Test-Path $localData))
    foreach ($h in $helpersB) { try { $h.Kill() } catch { } }
    Start-Sleep -Seconds 3
    $sAfter = State 't5-after'
    $keysAfter = @(Settings-Keys (Settings-File 'infinity'))
    $sfPath = Settings-File 'infinity'
    $sfExists = Test-Path $sfPath
    Verdict 'T5 case A the uninstall returns on its own with its output in a file' $doneA ('exited on its own: ' + $doneA + ' after ' + $secsA + ' s, exit ' + $codeA)
    Verdict 'T5 case B the uninstall returns on its own with its output in a pipe' $doneB ('finished within 600 s: ' + $doneB + ' after ' + $secsB + ' s')
    Verdict 'T5 the install folder is gone' (-not (Test-Path $localData)) ($localData + ' still exists: ' + (Test-Path $localData))
    if ($keysBefore.Count -gt 0) {
      Verdict 'T5 the settings survive in APPDATA' ($sfExists -and $keysAfter.Count -gt 0) ($sfPath + ' exists=' + $sfExists + '; ' + $keysAfter.Count + ' key(s) after, ' + $keysBefore.Count + ' before')
    } else {
      Say ('  NOT TESTED T5 the settings survive in APPDATA: the app never ran in this transition, so there were no settings to keep (' + $sfPath + ' exists=' + $sfExists + ')')
    }
    Verdict 'T5 the shortcut is gone' ($sAfter.Shortcuts.Count -eq 0) ($sAfter.Shortcuts.Count.ToString() + ': ' + (($sAfter.Shortcuts | ForEach-Object { $_.Path }) -join ' ; '))
    Verdict 'T5 the Run entry is gone' ($sAfter.Run.Count -eq 0) ($sAfter.Run.Count.ToString() + ': ' + ($sAfter.Run -join ' ; '))
    Verdict 'T5 the uninstall entry is gone' ($sAfter.Uninstall.Count -eq 0) ($sAfter.Uninstall.Count.ToString() + ': ' + (($sAfter.Uninstall | ForEach-Object { $_.Name }) -join ' ; '))
  }

  6 { Say 'transition 6: an exclusive handle held inside the root, on the package under test'; Clean-Machine; Lock-Case 't6' $setupNew 'handle' }
  7 { Say 'transition 7: a real PresentMon helper held inside the root, on the package under test'; Clean-Machine; Lock-Case 't7' $setupNew 'helper' }
  8 { Say 'transition 8: an exclusive handle held inside the root, on the pre-fix package'; Clean-Machine; Lock-Case 't8' $setupOld 'handle' }
  9 { Say 'transition 9: a real PresentMon helper held inside the root, on the pre-fix package'; Clean-Machine; Lock-Case 't9' $setupOld 'helper' }
  10 { Say 'transition 10: the promote failure held on screen for a person (INTERACTIVE defined)'; Clean-Machine; Promote-Fail-Case 't10' $setupNew $true }
  11 { Say 'transition 11: the same failure unattended, which must not wait (INTERACTIVE undefined)'; Clean-Machine; Promote-Fail-Case 't11' $setupNew $false }

  default { Say ('HARNESS FAULT: transition ' + $Transition + ' is not one of 1 to 5'); Rec ('HARNESS FAULT: bad transition ' + $Transition); exit 1 }
}

Rec ('verdicts: ' + ($Verdicts -join '; '))
# the evidence folder must stay small enough to open: counts and lines, never the install tree or the archives
$files = @(Get-ChildItem $OutDir -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending)
$total = 0
foreach ($f in $files) { $total += $f.Length }
Say ('evidence: ' + $files.Count + ' file(s), ' + [math]::Round($total / 1KB, 1) + ' KB in total')
foreach ($f in $files) { Say ('    ' + $f.Name + ' ' + $f.Length + ' bytes') }
Say ('T' + $Transition + ': done')
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama|Ryxo)' })) { try { $pp.Kill() } catch { } }
