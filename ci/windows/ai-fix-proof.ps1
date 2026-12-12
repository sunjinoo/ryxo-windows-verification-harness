<#
The fix-test package, four readings on one clean machine:
  1 the optional image block left exactly as the app now sets it: state from the tree, Install once,
    then the components cache and the Images page on disk
  2 Start chatting and stay with it: does the status line leave "is starting", does a question get
    an answer, does the log name the model, and are the two shards named ...-0000N-of-0000M.gguf
  3 the link file's edition field
  4 Desktop 105 Infinity on the same machine: Connect to RYXO AI, the status line verbatim, and the
    two asks if it connects
This package is a draft asset from a test build, not a release. Its sha256 is checked before anything runs.
#>
param(
  [string]$DeskUrl = '', [string]$DeskSha = '', [string]$AiAsset = '', [string]$AiSha = '',
  [string]$Question = 'What is two plus two?',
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
  try {
    Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 1800 -Headers @{ 'Authorization' = ('token ' + $tok); 'Accept' = 'application/octet-stream' }
  } catch { Beat ('HARNESS FAULT: the asset download threw: ' + $_.Exception.Message); exit 1 }
  $len = (Get-Item $dest).Length
  $h = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
  Beat ('  asset: ' + $len + ' bytes, sha256 ' + $h + ', expected ' + $sha + ', matches: ' + ($h -eq ([string]$sha).Trim().ToLower()))
  if ($h -ne ([string]$sha).Trim().ToLower()) { Beat 'HARNESS FAULT: the asset does not match the sha256 I was given, so nothing is installed'; exit 1 }
  return $true
}
function JarInfo([string]$jar, [string]$tag) {
  if (-not (Test-Path $jar)) { Beat ('  ' + $tag + ': no jar at ' + $jar); return }
  $h = (Get-FileHash $jar -Algorithm SHA256).Hash.ToLower()
  $n = 0
  try { $z = [System.IO.Compression.ZipFile]::OpenRead($jar); $n = $z.Entries.Count; $z.Dispose() } catch { Beat ('  ' + $tag + ': could not list the jar: ' + $_.Exception.Message) }
  Beat ('  ' + $tag + ' jar ' + $jar + ': sha256 ' + $h + ', ' + $n + ' entries')
  Rec ($tag + ' jar sha256 ' + $h + ' entries ' + $n)
}
function CacheList([string]$tag) {
  $st = Join-Path $env:APPDATA 'RYXO AI\models\.state.json'
  if (Test-Path $st) { Beat ('  ' + $tag + ' models\.state.json: ' + ((Get-Content $st -Raw -ErrorAction SilentlyContinue) -replace "`r?`n", ' ')) } else { Beat ('  ' + $tag + ' no models\.state.json') }
  $base = Join-Path $env:APPDATA 'RYXO AI\cache\components'
  Beat ('  ' + $tag + ' the components cache, ' + $base + ':')
  if (-not (Test-Path $base)) { Beat '    no such directory'; Rec ($tag + ' no cache dir'); return }
  foreach ($d in @(Get-ChildItem $base -Directory -ErrorAction SilentlyContinue)) { Beat ('    dir ' + $d.Name) }
  foreach ($f in @(Get-ChildItem $base -Recurse -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending)) { Beat ('    ' + [math]::Round($f.Length / 1MB, 1) + ' MB  ' + $f.FullName.Substring($base.Length + 1)) }
  $bin = @(Get-ChildItem $base -Recurse -File -Filter '*.bin' -ErrorAction SilentlyContinue)
  $gguf = @(Get-ChildItem $base -Recurse -File -Filter '*.gguf' -ErrorAction SilentlyContinue)
  $img = @(Get-ChildItem $base -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)sd15|sd-|image' })
  Beat ('    .bin files: ' + $bin.Count + '; .gguf files: ' + $gguf.Count + '; image-named files: ' + $img.Count)
  foreach ($f in $gguf) { Beat ('    gguf: ' + $f.FullName.Substring($base.Length + 1)) }
  foreach ($f in $img) { Beat ('    image: ' + $f.FullName.Substring($base.Length + 1)) }
  Rec ($tag + ' cache: bin ' + $bin.Count + ', gguf ' + $gguf.Count + ', image ' + $img.Count + ' | ' + (($gguf | ForEach-Object { $_.Name }) -join ', '))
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
function UseEngine($win, [string]$modelPattern) {
  $row = $null
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and $n.Trim() -match $modelPattern) { $row = $r; break }
    }
  } catch { }
  if (-not $row) { Beat ('  no row on the Models page matching ' + $modelPattern); return $false }
  Beat ('  the ' + $modelPattern + ' row is at ' + [int]$row.Left + ',' + [int]$row.Top)
  $best = $null; $bestDy = 100000
  try {
    foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
      $n=''; $ty=''; $r=$null
      try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }; try { $r = $e.Current.BoundingRectangle } catch { }
      if ($n -and ($ty -replace 'ControlType\.','') -eq 'Button' -and $n.Trim() -match '(?i)^use this engine') {
        $dy = [double]$r.Top - [double]$row.Top
        Beat ('    candidate [Use this engine] at ' + [int]$r.Left + ',' + [int]$r.Top + ', ' + [int]$dy + ' px below the row')
        if ($dy -ge 0 -and $dy -lt $bestDy) { $bestDy = $dy; $best = $e }
      }
    }
  } catch { }
  if (-not $best) { Beat '  no Use this engine button found'; return $false }
  Beat ('  pressing the [Use this engine] that is ' + [int]$bestDy + ' px below the row')
  return (Press1 $win $best 'Use this engine')
}
function AiText($win) { return (@(Page-Text $win) -join ' || ') }
function LinkDump([string]$tag) {
  $p = Join-Path $env:APPDATA 'RYXO AI\ryxo-link.json'
  if (Test-Path $p) {
    Beat ('  ' + $tag + ' ' + $p + ':')
    $raw = ''; try { $raw = (Get-Content $p -Raw -ErrorAction SilentlyContinue) } catch { }
    foreach ($line in ($raw -split "`n")) { Beat ('    | ' + $line.TrimEnd()) }
    Rec ($tag + ' link: ' + ($raw -replace "`r?`n", ' '))
  } else { Beat ('  ' + $tag + ' no link file at ' + $p) }
}
function AiComposer($win) {
  $c = @(Edits $win | Where-Object { $_.W -gt 100 -and $_.H -gt 10 } | Sort-Object @{ Expression = { $_.W * $_.H }; Descending = $true })
  foreach ($x in $c) { if (($x.Name + ' ' + $x.Help) -match '(?i)write to|ask|message|type|question') { return $x } }
  if ($c.Count -gt 0) { return $c[0] } else { return $null }
}
function AskAi($win, [string]$q) {
  $c = AiComposer $win
  if (-not $c) { Beat '  no composer in the AI window'; return $false }
  Beat ('  AI composer [' + $c.Name + '] help [' + $c.Help + '] at ' + [int]$c.X + ',' + [int]$c.Y + ' ' + [int]$c.W + 'x' + [int]$c.H)
  try { $c.El.SetFocus() } catch { }
  Start-Sleep -Milliseconds 400
  $set = $false
  try { $c.El.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($q); $set = $true } catch { }
  if (-not $set) { [System.Windows.Forms.SendKeys]::SendWait($q) }
  Start-Sleep -Milliseconds 600
  $send = Find-Like $win '(?i)^send$' 'Button'
  if ($send) { try { $send.SetFocus() } catch { }; Start-Sleep -Milliseconds 300; [KB6]::Space(); Start-Sleep -Seconds 2; Beat '  pressed the AI''s Send once'; return $true }
  [KB6]::Enter(); Beat '  no Send button, pressed Enter'; return $true
}

Beat ('X0: the fix-test package, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$dz = Join-Path $env:RUNNER_TEMP 'desk.zip'; $az = Join-Path $env:RUNNER_TEMP 'aifix.zip'
Get-Pkg $DeskUrl $DeskSha $dz | Out-Null
Get-Asset $AiAsset $AiSha $az | Out-Null
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Expand-Archive -Path $dz -DestinationPath $droot -Force
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $droot 'Setup.cmd') + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'x-install.txt')
Beat ('  desktop install exit code: ' + $p.ExitCode)
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
Beat ('  AI launcher: ' + $aiBat[0].FullName)
foreach ($j in @(Get-ChildItem $aiRoot -Recurse -File -Filter '*.jar' -ErrorAction SilentlyContinue)) { JarInfo $j.FullName 'fix-test' }
foreach ($j in @(Get-ChildItem (Join-Path $droot 'lib') -File -Filter '*.jar' -ErrorAction SilentlyContinue)) { JarInfo $j.FullName 'desktop' }

Beat 'X1: the setup, with the optional block left exactly as the app sets it'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
$aiWin = $null; $aiPid = 0; $t = 0
while ($t -lt 240 -and -not $aiWin) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $x = App-Win $pp.Id '(?i)ryxo ai'
    if ($x) { $aiWin = $x; $aiPid = $pp.Id; Beat ('  AI window after ' + $t + ' s: [' + $x.Current.Name + '], pid ' + $pp.Id); break }
  }
}
if (-not $aiWin) { Beat '  no AI window'; Rec 'no ai window'; exit 1 }
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
Start-Sleep -Seconds 2
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1
Capture 'fix-1-welcome'
Press1 $aiWin (Find-Like $aiWin '(?i)^get started$' 'Button') 'Get started' | Out-Null
Start-Sleep -Seconds 10
Press1 $aiWin (Find-Like $aiWin '(?i)^next$' 'Button') 'Next' | Out-Null
Start-Sleep -Seconds 10
Capture 'fix-2-components-before'
Beat ('  screen 3 before touching anything: ' + (AiText $aiWin))
Beat '  the checkboxes on screen 3, from the automation tree:'
Checks $aiWin
LinkDump 'before install'
$ib = Find-Like $aiWin '(?i)^install$' 'Button'
if (-not $ib) { Beat '  no Install button'; Rec 'no install button'; exit 1 }
if (-not (Press1 $aiWin $ib 'Install')) { Beat '  the Install press did not take'; Rec 'install press failed'; exit 1 }
$prevT = ''; $t = 0; $quiet = 0; $done = $false
while ($t -lt 2400 -and -not $done) {
  Start-Sleep -Seconds 30; $t += 30
  $now = AiText $aiWin
  if ($now -ne $prevT) { Beat ('  at ' + $t + ' s: ' + $now); Rec ('at ' + $t + ' s: ' + $now); $prevT = $now; $quiet = 0 } else { $quiet++ }
  if ($now -match '(?i)is ready|start chatting' -and $now -notmatch '(?i)gb of' -and $quiet -ge 2) { $done = $true }
}
Capture 'fix-3-installed'
Beat ('  after the install: ' + (AiText $aiWin))
Rec ('after install: ' + (AiText $aiWin))
CacheList 'after install'
$imgBtn = Find-Like $aiWin '(?i)^images$' 'Button'
if ($imgBtn) { Press1 $aiWin $imgBtn 'Images' | Out-Null; Start-Sleep -Seconds 5; Capture 'fix-4-images-page'; Beat ('  the Images page: ' + (AiText $aiWin)); Rec ('images page: ' + (AiText $aiWin)) } else { Beat '  no Images button' }

Beat 'X2a: activate the model on the Models page'
$mdlBtn = Find-Like $aiWin '(?i)^models$' 'Button'
if ($mdlBtn) {
  Press1 $aiWin $mdlBtn 'Models' | Out-Null
  Start-Sleep -Seconds 6
  Capture 'fix-5a-models-page'
  Beat ('  the Models page: ' + (AiText $aiWin))
  Rec ('models page: ' + (AiText $aiWin))
  $used = UseEngine $aiWin '(?i)^Qwen2\.5-7B-Instruct\s+Q6_K$'
  Beat ('  use this engine for Qwen2.5-7B-Instruct Q6_K: ' + $used)
  Start-Sleep -Seconds 20
  Beat ('  after the activation press: ' + (AiText $aiWin))
  Rec ('after activation: ' + (AiText $aiWin))
  $st = Join-Path $env:APPDATA 'RYXO AI\models\.state.json'
  if (Test-Path $st) { Beat ('  models\.state.json: ' + ((Get-Content $st -Raw -ErrorAction SilentlyContinue) -replace "`r?`n", ' ')) } else { Beat '  still no models\.state.json' }
  Start-Sleep -Seconds 10
  Beat '  the engine process and the AI''s sockets right after activation:'
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)llama' })) {
    $cl = ''
    try { $cl = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $pp.Id) -ErrorAction SilentlyContinue).CommandLine } catch { }
    Beat ('    process ' + $pp.ProcessName + ' pid ' + $pp.Id + ' cmd: ' + $cl)
  }
  $l0 = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -eq $aiPid })
  Beat ('    AI pid ' + $aiPid + ' listening on: ' + (($l0 | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
  foreach ($f in @(Get-ChildItem (Join-Path $env:APPDATA 'RYXO AI\logs') -File -ErrorAction SilentlyContinue)) { Beat ('    log file ' + $f.Name + ' ' + $f.Length + ' bytes, last written ' + $f.LastWriteTime) }
  foreach ($b in @(Controls $aiWin)) { Beat ('    control: ' + $b) }
  Capture 'fix-5b-models-after'
  Rec ('models after: ' + (AiText $aiWin))
} else { Beat '  no Models button' }

Beat 'X2: Start chatting, and stay with it'
$sc = Find-Like $aiWin '(?i)^start chatting$' 'Button'
if (-not $sc) { $sc = Find-Like $aiWin '(?i)^chat$' 'Button' }
if ($sc) { Press1 $aiWin $sc 'Start chatting' | Out-Null } else { Beat '  no Start chatting button' }
Start-Sleep -Seconds 20
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 2
Capture 'fix-5-chatting'
$started = $false; $t = 0; $prevS = ''
while ($t -lt 300 -and -not $started) {
  Start-Sleep -Seconds 30; $t += 30
  $s = AiText $aiWin
  $line = (@($s -split ' \|\| ' | Where-Object { $_ -match '(?i)starting|is here|ready|loaded|error|failed|exited' } | Select-Object -Unique) -join ' / ')
  if ($line -ne $prevS) { Beat ('  at ' + $t + ' s the AI says: ' + $line); Rec ('at ' + $t + ' s: ' + $line); $prevS = $line }
  if ($s -notmatch '(?i)is starting' -and $s -match '(?i)is here|ready|loaded') { $started = $true }
}
Capture 'fix-6-started'
Beat ('  the AI window after waiting: ' + (AiText $aiWin))
CacheList 'after the engine tried to start'
$asked = AskAi $aiWin $Question
Beat ('  asked the AI [' + $Question + ']: ' + $asked)
$b = @(Page-Text $aiWin)
$t = 0; $hit = 0
while ($t -lt 300 -and -not $hit) {
  Start-Sleep -Seconds 15; $t += 15
  $n = @(Page-Text $aiWin) | Where-Object { $b -notcontains $_ }
  if (@($n).Count -gt 0 -and -not (@($n).Count -eq 1 -and @($n)[0] -eq $Question)) { $hit = $t }
  Beat ('  at ' + $t + ' s: ' + $(if (@($n).Count) { (@($n) -join ' || ') } else { 'nothing new' }))
}
Start-Sleep -Seconds 15
Capture 'fix-7-answer'
$newA = (@(@(Page-Text $aiWin) | Where-Object { $b -notcontains $_ }) -join ' || ')
Beat ('  the AI answer, as new text on its page: [' + $newA + ']')
Beat '  the engine process and the AI''s sockets after asking:'
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '(?i)llama' })) {
  $cl = ''
  try { $cl = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $pp.Id) -ErrorAction SilentlyContinue).CommandLine } catch { }
  Beat ('    process ' + $pp.ProcessName + ' pid ' + $pp.Id + ' cmd: ' + $cl)
}
$l1 = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -eq $aiPid })
Beat ('    AI pid ' + $aiPid + ' listening on: ' + (($l1 | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
$l2 = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -ge 50000 -and $_.LocalPort -le 60000 })
Beat ('    any listener between 50000 and 60000: ' + (($l2 | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort + ' pid ' + $_.OwningProcess }) -join ', '))
Rec ('ai answer: ' + $newA)
Beat '  the AI log lines that name a model or an engine:'
$ailog = @(Get-ChildItem (Join-Path $env:APPDATA 'RYXO AI') -Recurse -File -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
if ($ailog.Count -gt 0) {
  Beat ('  AI log: ' + $ailog[0].FullName)
  foreach ($l in @(Get-Content $ailog[0].FullName -ErrorAction SilentlyContinue | Select-Object -Last 600)) { Beat ('    ai: ' + $l) }
}
LinkDump 'after chatting'

Beat 'X4: Desktop 105 Infinity on the same machine'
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
if (-not $w) { Beat '  no desktop window'; Rec 'no desktop window'; exit 1 }
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null; Start-Sleep -Seconds 4
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager' | Out-Null
Start-Sleep -Seconds 3
Capture 'fix-8-integration'
$conn = Find-Like $w '(?i)^connect to ryxo ai$' 'Button'
if ($conn) {
  Press1 $w $conn 'Connect to RYXO AI' | Out-Null
  Start-Sleep -Seconds 25
  Capture 'fix-9-after-connect'
  Beat '  the page after Connect, verbatim:'
  foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
  Rec ('after connect: ' + ((@(Page-Text $w) | Select-Object -Unique) -join ' || '))
  foreach ($l in (AppLog '(?i)link|connect|pair|ai|identity|refus|error' 60)) { Beat ('    log: ' + $l) }
} else { Beat '  no Connect to RYXO AI button'; Rec 'no connect button' }
LinkDump 'after connect'
$page = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
$linked = ($page -match '(?i)connected' -and $page -notmatch '(?i)not connected' -and $page -notmatch '(?i)did not answer')
Beat ('  linked by the page: ' + $linked)
Rec ('linked: ' + $linked)
if ($linked) {
  [DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
  Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
  Start-Sleep -Seconds 3
  $b1 = @(Page-Text $w)
  $a1 = Ask $w $Question 'linked'
  Beat ('  asked with the AI linked: ' + $a1)
  $t = 0; $h1 = 0
  while ($t -lt 240 -and -not $h1) { Start-Sleep -Seconds 15; $t += 15; $n = @(NewText $w $b1); if ($n.Count -gt 0 -and -not ($n.Count -eq 1 -and $n[0] -eq $Question)) { $h1 = $t }; Beat ('  at ' + $t + ' s: ' + $(if ($n.Count) { ($n -join ' || ') } else { 'nothing new' })) }
  Start-Sleep -Seconds 10
  Capture 'fix-10-ask-linked'
  Beat ('  linked answer, new page text: [' + ((@(NewText $w $b1)) -join ' || ') + ']')
  Rec ('linked answer: ' + ((@(NewText $w $b1)) -join ' || '))
  foreach ($l in (AppLog '(?i)assistant|engine|answered|built-in|ryxo ai|link' 40)) { Beat ('    log: ' + $l) }
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid })) { try { $pp.Kill(); Beat ('  killed java pid ' + $pp.Id) } catch { } }
  Start-Sleep -Seconds 5
  [DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
  Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after the kill' | Out-Null
  Start-Sleep -Seconds 3
  $b2 = @(Page-Text $w)
  $a2 = Ask $w $Question 'after kill'
  Beat ('  asked after killing the AI: ' + $a2)
  $t = 0; $h2 = 0
  while ($t -lt 240 -and -not $h2) { Start-Sleep -Seconds 15; $t += 15; $n = @(NewText $w $b2); if ($n.Count -gt 0 -and -not ($n.Count -eq 1 -and $n[0] -eq $Question)) { $h2 = $t }; Beat ('  at ' + $t + ' s: ' + $(if ($n.Count) { ($n -join ' || ') } else { 'nothing new' })) }
  Start-Sleep -Seconds 10
  Capture 'fix-11-ask-after-kill'
  Beat ('  after-kill answer, new page text: [' + ((@(NewText $w $b2)) -join ' || ') + ']')
  Rec ('after kill answer: ' + ((@(NewText $w $b2)) -join ' || '))
} else { Beat '  not connected, so the two asks are not run'; Rec 'not connected' }
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
Beat 'done'
