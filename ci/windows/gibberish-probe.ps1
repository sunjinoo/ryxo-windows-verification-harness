<#
Three Infinity jars from the same build, one variable: the persona sentence. Same machine, same package,
same data folder, same single prompt.
  P0 download the Infinity package (the one already proved, 875619668) and the three probe jars
  P1 start it once and run its setup, so the model is on disk once for all three variants
  P2 for each jar: stop the app, swap ryxo-ai.jar inside the package for that jar, check its sha256,
     start it again, wait for the engine, then ask "Write a short paragraph about Cairo." three times,
     each in a fresh conversation, and record every answer whole, with its script
  P3 the nine answers side by side, plus a reading of which ones came back as Arabizi rather than English
The question and the model are the same for all nine. Only the jar differs, and each jar's sha256 is
checked in place before anything is asked.
#>
param(
  [string]$AiAsset = '', [string]$AiSha = '',
  [string]$JarAUrl = '', [string]$JarASha = '',
  [string]$JarBUrl = '', [string]$JarBSha = '',
  [string]$JarCUrl = '', [string]$JarCSha = '',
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



# the Arabic question, built from its code points: "إيه عاصمة مصر؟". Run 49108256687 asked an
# empty string because this definition was missing from this script, so h1 was never tested there.
$ArCapital = -join (@(0x0625,0x064A,0x0647,0x20,0x0639,0x0627,0x0635,0x0645,0x0629,0x20,0x0645,0x0635,0x0631,0x061F) | ForEach-Object { [char]$_ })
$asks = @(
  [pscustomobject]@{ Tag = 'c1'; Text = 'Write a short paragraph about Cairo.'; Want = @(); Wrong = @() },
  [pscustomobject]@{ Tag = 'c2'; Text = 'Write a short paragraph about Cairo.'; Want = @(); Wrong = @() },
  [pscustomobject]@{ Tag = 'c3'; Text = 'Write a short paragraph about Cairo.'; Want = @(); Wrong = @() }
)
$labelWords = @('You','Copy','Lisa','Speak','Ready','Attach','Send','Stop reading','Speak replies','New conversation','Chat','Settings','Infinity edition','Lisa is thinking')
$wordFor = @{ '42' = 'forty-two'; '51' = 'fifty-one'; '63' = 'sixty-three'; '71' = 'seventy-one'; '72' = 'seventy-two'; '73' = 'seventy-three' }
function Win-Shot($win, [string]$tag) {
  try {
    $r = $win.Current.BoundingRectangle
    $x = [int]$r.Left; $y = [int]$r.Top; $w = [int]$r.Width; $h = [int]$r.Height
    if ($w -lt 200 -or $h -lt 200) { return (Capture $tag) }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
    $f = Join-Path $OutDir ('chat-' + $tag + '.png')
    $bmp.Save($f, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Beat ('  window capture ' + $tag + ': ' + $f)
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
function Kill-Ai() {
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|llama)' })) { try { $pp.Kill(); Beat ('  closed ' + $pp.ProcessName + ' pid ' + $pp.Id) } catch { } }
  Start-Sleep -Seconds 5
}
function Start-Ai([string]$bat, [string]$batDir) {
  Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $bat + '"')) -WorkingDirectory $batDir | Out-Null
  $win = $null; $t = 0
  while ($t -lt 240 -and -not $win) {
    Start-Sleep -Seconds 5; $t += 5
    foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
      $x = App-Win $pp.Id '(?i)ryxo ai'
      if ($x) { $win = $x; Beat ('  AI window after ' + $t + ' s: [' + $x.Current.Name + '], pid ' + $pp.Id); break }
    }
  }
  return $win
}
function Run-Asks($win, [string]$variant) {
  $res = @()
  foreach ($a in $asks) {
    $tag = $variant + '-' + $a.Tag
    Beat ('P2 ' + $tag + ': asking [' + $a.Text + ']')
    Rec ('ASK ' + $tag + ': ' + $a.Text)
    [DS]::ShowWindow($win.Current.NativeWindowHandle, 3) | Out-Null
    Start-Sleep -Milliseconds 500
    [DS]::Focus($win.Current.NativeWindowHandle) | Out-Null
    Start-Sleep -Seconds 1
    $chatBtn = Find-Like $win '(?i)^chat$' 'Button'
    if ($chatBtn) { Press1 $win $chatBtn 'Chat' | Out-Null; Start-Sleep -Seconds 3 }
    $nc = Find-Like $win '(?i)^\+ new conversation$' 'Button'
    $fresh = $false
    if ($nc) { Press1 $win $nc 'New conversation' | Out-Null; Start-Sleep -Seconds 4; $fresh = $true }
    Rec ('FRESH ' + $tag + ': ' + $fresh)
    $comp = Composer $win
    if (-not $comp) { Beat ('  HARNESS FAULT: no composer for ' + $tag); Rec ('HARNESS FAULT: no composer at ' + $tag); break }
    $before = @(Page-Text $win)
    $skip = 0; if ($script:logPath) { $skip = @(Get-Content $script:logPath -ErrorAction SilentlyContinue).Count }
    Win-Shot $win ($tag + '-before') | Out-Null
    Ask2 $win $comp $a.Text ('ask ' + $tag) | Out-Null
    $echo = Echoed $win $a.Text 20
    if (-not $echo) {
      $sb = Find-Like $win '(?i)^send$' 'Button'
      if ($sb) { Press1 $win $sb 'Send' | Out-Null; $echo = Echoed $win $a.Text 15 }
    }
    Rec ('echo ' + $tag + ': ' + $echo)
    $t = 0; $stable = 0; $prev = ($before -join '|'); $saw = @()
    while ($t -lt 300) {
      Start-Sleep -Seconds 3; $t += 3
      $now = @(Page-Text $win)
      $new = @($now | Where-Object { $before -notcontains $_ -and $_.Trim().Length -ge 1 -and $_ -ne $a.Text -and $labelWords -notcontains $_.Trim() } | Select-Object -Unique)
      if ($new.Count -gt 0) { $saw = $new }
      $key = ($now -join '|')
      if ($key -eq $prev) { $stable++ } else { $stable = 0; $prev = $key }
      Beat ('  at ' + $t + ' s, ' + $new.Count + ' new element(s), stable ' + $stable + ': ' + $(if ($new.Count) { (($new -join ' || ') -replace "`r?`n", ' / ') } else { 'nothing new' }))
      if ($new.Count -gt 0 -and $stable -ge 2 -and $t -ge 9) { break }
    }
    Win-Shot $win ($tag + '-after') | Out-Null
    $page = @(Page-Text $win | Select-Object -Unique)
    $dump = Join-Path $OutDir ('chat-' + $tag + '.txt')
    Set-Content -Path $dump -Value $page -Encoding utf8
    Rec ('PAGE ' + $tag + ': ' + (($page -join ' || ') -replace "`r?`n", ' / '))
    $answer = ($saw -join ' || ')
    $attrib = ''
    foreach ($pat in @('This was from the conversation[^\r\n|]*', '\(I used information from the conversation[^\r\n|]*')) {
      $am = [regex]::Match($answer, $pat)
      if ($am.Success) { $attrib = $am.Value.Trim(); break }
    }
    $answerOnly = $answer
    if ($attrib) { $answerOnly = ($answer -replace [regex]::Escape($attrib), '').Trim() }
    $flat = ($answer -replace "`r?`n", ' / ')
    $flatOnly = ($answerOnly -replace "`r?`n", ' / ')
    $form = $(if ($answerOnly -match '^[0-9]{1,6}$') { 'bare number' } else { 'sentence or other' })
    $nums = Numbers $answerOnly
    $lang = Lang $answerOnly
    $roles = @(RoleTokens $answer)
    Rec ('ANSWER ' + $tag + ': ' + $flat)
    Rec ('ANSWER ONLY ' + $tag + ': [' + $flatOnly + '] form: ' + $form)
    Rec ('LANG ' + $tag + ': ' + $lang)
    Rec ('ROLETOKEN ' + $tag + ': ' + $(if ($roles.Count) { ($roles -join ', ') } else { 'none' }))
    Rec ('ATTRIBUTION ' + $tag + ': [' + $attrib + ']')
    if ($saw.Count -eq 0) {
      # the page tree reports each text element twice, so the question as asked is two entries and a
      # second bubble holding the same text makes four: an echo is an answer, not a missing one
      $rawPage = @(Page-Text $win)
      $qCopies = @($rawPage | Where-Object { $_.Trim() -eq $a.Text }).Count
      Rec ('NO ANSWER ' + $tag + ': no new text after ' + $t + ' seconds; question copies on the page: ' + $qCopies)
      if ($qCopies -ge 4) {
        $saw = @($a.Text)
        Rec ('ECHO ' + $tag + ': the bubble holds the question text itself, ' + $a.Text.Length + ' characters, so the model echoed the question')
      }
    }
    Verdict ($tag + ' an answer appeared') ($saw.Count -gt 0) $(if ($saw.Count) { $flat } else { 'no answer after ' + $t + ' seconds' })
    Verdict ($tag + ' no chat-template role token in the bubble') ($roles.Count -eq 0) $(if ($roles.Count) { 'found: ' + ($roles -join ', ') } else { 'none' })
    if ($a.Want.Count -gt 0) {
      $missing = @($a.Want | Where-Object { ($nums -notcontains $_) -and -not ($wordFor.ContainsKey($_) -and ($answerOnly.ToLower() -match [regex]::Escape($wordFor[$_]))) })
      Verdict ($tag + ' the right number is in the bubble (' + ($a.Want -join ' and ') + ')') ($missing.Count -eq 0) ('numbers: ' + ($nums -join ', ') + '; missing: ' + $(if ($missing.Count) { $missing -join ', ' } else { 'none' }))
    }
    $inj = @()
    if ($script:logPath) { $inj = @(LogFrom $script:logPath $skip | Where-Object { $_ -match '(?i)inject' }) }
    if ($inj.Count -eq 0) { Rec ('INJECTED ' + $tag + ': no line mentioning inject') } else { foreach ($l in $inj) { Rec ('INJECTED ' + $tag + ': ' + $l) } }
    $res += [pscustomobject]@{ Variant = $variant; Tag = $a.Tag; Ask = $a.Text; Answer = $answer; AnswerOnly = $answerOnly; Form = $form; Lang = $lang; Roles = ($roles -join ','); Attrib = $attrib; Numbers = ($nums -join ',') }
    Start-Sleep -Seconds 2
  }
  return $res
}

Beat ('P0: the persona A/B, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$az = Join-Path $env:RUNNER_TEMP 'ai-infinity.zip'
Get-Asset $AiAsset $AiSha $az | Out-Null
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
$aiJar = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.jar' -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($aiJar.Count -eq 0) { Beat 'HARNESS FAULT: no ryxo-ai.jar in the package'; exit 1 }
$aiDir = $aiJar[0].DirectoryName
$jarPath = $aiJar[0].FullName
Rec ('EDITION: ' + (Split-Path $aiDir -Leaf))
Rec ('PACKAGE: ' + $AiAsset + ' sha256 ' + $AiSha)
Rec ('PACKAGE JAR SHA256: ' + (Get-FileHash $jarPath -Algorithm SHA256).Hash.ToLower())
$jarA = Join-Path $OutDir 'probe-p1.jar'
$jarB = Join-Path $OutDir 'probe-p2.jar'
$jarC = Join-Path $OutDir 'probe-p3.jar'
Get-Asset $JarAUrl $JarASha $jarA | Out-Null
Get-Asset $JarBUrl $JarBSha $jarB | Out-Null
Get-Asset $JarCUrl $JarCSha $jarC | Out-Null
Rec ('JAR p1: ' + $JarAUrl + ' sha256 ' + (Get-FileHash $jarA -Algorithm SHA256).Hash.ToLower() + ' ' + (Get-Item $jarA).Length + ' bytes')
Rec ('JAR p2: ' + $JarBUrl + ' sha256 ' + (Get-FileHash $jarB -Algorithm SHA256).Hash.ToLower() + ' ' + (Get-Item $jarB).Length + ' bytes')
Rec ('JAR p3: ' + $JarCUrl + ' sha256 ' + (Get-FileHash $jarC -Algorithm SHA256).Hash.ToLower() + ' ' + (Get-Item $jarC).Length + ' bytes')

Beat 'P1: first start and the setup, so the model is on disk once for both variants'
$aiWin = Start-Ai $aiBat[0].FullName $aiBat[0].DirectoryName
if (-not $aiWin) { Beat 'HARNESS FAULT: no AI window'; exit 1 }
$script:logPath = AiLogPath
$script:logSkip = 0
if ($script:logPath) { $script:logSkip = @(Get-Content $script:logPath -ErrorAction SilentlyContinue).Count }
Beat ('  the AI log: ' + $script:logPath)
Start-Sleep -Seconds 3
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1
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

$all = @()
$variants = @(
  [pscustomobject]@{ Name = 'p1-shipped'; Path = $jarA; Sha = $JarASha },
  [pscustomobject]@{ Name = 'p2-no-egyptian'; Path = $jarB; Sha = $JarBSha },
  [pscustomobject]@{ Name = 'p3-bare'; Path = $jarC; Sha = $JarCSha }
)
foreach ($v in $variants) {
  Beat ('P1 ' + $v.Name + ': stopping the app and swapping the jar')
  Kill-Ai
  Copy-Item -Path $v.Path -Destination $jarPath -Force
  $now = (Get-FileHash $jarPath -Algorithm SHA256).Hash.ToLower()
  Beat ('  the jar in the package is now sha256 ' + $now + ', expected ' + $v.Sha + ', matches: ' + ($now -eq ([string]$v.Sha).Trim().ToLower()))
  Rec ('VARIANT ' + $v.Name + ': jar in the package sha256 ' + $now + ', expected ' + $v.Sha + ', matches: ' + ($now -eq ([string]$v.Sha).Trim().ToLower()))
  if ($now -ne ([string]$v.Sha).Trim().ToLower()) { Beat 'HARNESS FAULT: the swapped jar does not match the sha256 I was given, so this variant proves nothing'; Rec ('HARNESS FAULT: ' + $v.Name + ' jar sha mismatch'); continue }
  $script:logSkip = 0
  if ($script:logPath) { $script:logSkip = @(Get-Content $script:logPath -ErrorAction SilentlyContinue).Count }
  $win = Start-Ai $aiBat[0].FullName $aiBat[0].DirectoryName
  if (-not $win) { Beat ('HARNESS FAULT: no AI window for ' + $v.Name); Rec ('HARNESS FAULT: no window for ' + $v.Name); continue }
  Start-Sleep -Seconds 3
  [DS]::ShowWindow($win.Current.NativeWindowHandle, 3) | Out-Null
  [DS]::Focus($win.Current.NativeWindowHandle) | Out-Null
  Start-Sleep -Seconds 1
  $loaded = ''
  $t = 0
  while ($t -lt 300 -and -not $loaded) {
    Start-Sleep -Seconds 5; $t += 5
    foreach ($l in (LogFrom $script:logPath $script:logSkip)) { if ($l -match '(?i)is loaded and answering') { $loaded = $l } }
  }
  Beat ('  the engine for ' + $v.Name + ': ' + $loaded)
  Rec ('LOAD ' + $v.Name + ': ' + $loaded)
  $all += @(Run-Asks $win $v.Name)
  Win-Shot $win ($v.Name + '-final') | Out-Null
}

Beat 'P3: the nine answers side by side'
# a reading aid, not the finding: Arabizi writes Arabic in Latin letters with digits inside the words
# (3 for ayn, 7 for ha, 9 for qaf), so it shows up as digit-bearing words and almost no English ones
$englishWords = @('the','and','is','of','a','in','to','it','was','has','with','for','city','cairo','egypt','on','as','that','from','are','by','its','an','at','which','this')
function Read-Answer([string]$t) {
  $words = @([regex]::Matches($t, '[A-Za-z0-9\u0600-\u06FF\u0400-\u04FF]+') | ForEach-Object { $_.Value })
  $digitWords = @($words | Where-Object { $_ -match '[A-Za-z]' -and $_ -match '[0-9]' })
  $eng = @($words | Where-Object { $englishWords -contains $_.ToLower() })
  $ratio = 0.0
  if ($words.Count -gt 0) { $ratio = [math]::Round(($digitWords.Count / $words.Count), 3) }
  $verdict = 'English-looking'
  if ($digitWords.Count -ge 3 -and $eng.Count -lt 3) { $verdict = 'Arabizi' }
  elseif ($eng.Count -lt 3) { $verdict = 'not English' }
  return [pscustomobject]@{ Words = $words.Count; DigitWords = $digitWords.Count; Ratio = $ratio; English = $eng.Count; Read = $verdict }
}
$byVariant = @{}
foreach ($vn in @('p1-shipped','p2-no-egyptian','p3-bare')) {
  $rows = @($all | Where-Object { $_.Variant -eq $vn })
  if ($rows.Count -eq 0) { Beat ('    ' + $vn + ': no rows'); Rec ('SUMMARY ' + $vn + ': no rows'); continue }
  $reads = @()
  foreach ($r in $rows) {
    $rd = Read-Answer $r.AnswerOnly
    $reads += $rd
    Beat ('      ' + $r.Tag + ' [' + $rd.Read + '] words ' + $rd.Words + ', digit words ' + $rd.DigitWords + ', English words ' + $rd.English + ': ' + ($r.AnswerOnly -replace "`r?`n", ' / '))
    Rec ('ROW ' + $vn + ' | ' + $r.Tag + ' | asked: ' + $r.Ask + ' | answer: ' + ($r.AnswerOnly -replace "`r?`n", ' / ') + ' | script: ' + $r.Lang + ' | words: ' + $rd.Words + ' | digit words: ' + $rd.DigitWords + ' | English words: ' + $rd.English + ' | reads as: ' + $rd.Read + ' | role tokens: ' + $(if ($r.Roles) { $r.Roles } else { 'none' }))
  }
  $gib = @($reads | Where-Object { $_.Read -eq 'Arabizi' })
  $byVariant[$vn] = $gib.Count
  Beat ('    ' + $vn + ': ' + $gib.Count + ' of ' + $rows.Count + ' answers read as Arabizi')
  Rec ('SUMMARY ' + $vn + ': ' + $gib.Count + ' of ' + $rows.Count + ' answers read as Arabizi')
}
$clean = @($byVariant.Keys | Where-Object { $byVariant[$_] -eq 0 })
Rec ('variants with no Arabizi answer: ' + $(if ($clean.Count) { ($clean -join ', ') } else { 'none of the three' }))
Beat ('  variants with no Arabizi answer: ' + $(if ($clean.Count) { ($clean -join ', ') } else { 'none of the three' }))
Rec ('verdicts: ' + ($Verdicts -join '; '))
Kill-Ai
Beat 'done'
