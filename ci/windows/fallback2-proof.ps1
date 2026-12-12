<#
The whole Desktop-to-AI path in one job, on a clean Windows machine:
  A install Desktop Infinity 105, unpack RYXO AI 11.11
  B finish RYXO AI's own first-run setup, screen by screen, and record what each screen says
  C read the link file both apps carry, verbatim, before and after
  D start Desktop, press Connect to RYXO AI, and record the status line word for word
  E if it connected: ask, kill the AI, ask again, then press disconnect
Every reading is the app's own text or its own log line. A window opening is not a result.
#>
param(
  [string]$DeskUrl = '', [string]$DeskSha = '', [string]$AiUrl = '', [string]$AiSha = '',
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
function Controls($win) {
  $out = @()
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $n=''; $ty=''; try { $n = $e.Current.Name } catch { }; try { $ty = $e.Current.ControlType.ProgrammaticName } catch { }
    if ($n -and ($ty -replace 'ControlType\.','') -match 'Button|RadioButton|CheckBox|ComboBox|ListItem|Hyperlink') { $out += (($ty -replace 'ControlType\.','') + ' [' + $n.Trim() + ']') }
  }
  return $out
}
function LinkFile([string]$tag) {
  foreach ($p in @((Join-Path $env:APPDATA 'Ryxo\ryxo-link.json'), (Join-Path $env:APPDATA 'RYXO AI\ryxo-link.json'), (Join-Path $env:LOCALAPPDATA 'Ryxo\ryxo-link.json'))) {
    if (Test-Path $p) {
      Beat ('  ' + $tag + ' link file ' + $p + ':')
      $raw = ''
      try { $raw = (Get-Content $p -Raw -ErrorAction SilentlyContinue) } catch { }
      foreach ($line in ($raw -split "`n")) { Beat ('    | ' + $line.TrimEnd()) }
      Rec ($tag + ' link file ' + $p + ': ' + ($raw -replace "`r?`n", ' '))
    } else { Beat ('  ' + $tag + ' no link file at ' + $p) }
  }
  $found = @(Get-ChildItem (Join-Path $env:APPDATA 'RYXO AI') -Recurse -File -Filter '*link*' -ErrorAction SilentlyContinue)
  foreach ($f in $found) { Beat ('  ' + $tag + ' AI-side file: ' + $f.FullName + ' (' + $f.Length + ' bytes)') }
}
function AiLogLines([string]$pattern, [int]$last) {
  $p = $null
  foreach ($base in @((Join-Path $env:APPDATA 'RYXO AI'), (Join-Path $env:LOCALAPPDATA 'RYXO AI'))) {
    if (Test-Path $base) { $c = @(Get-ChildItem $base -Recurse -File -Include '*.log','*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); if ($c.Count -gt 0) { $p = $c[0].FullName; break } }
  }
  if (-not $p) { Beat '  no AI log found'; return }
  Beat ('  AI log: ' + $p)
  foreach ($l in @(Get-Content $p -ErrorAction SilentlyContinue | Select-Object -Last $last)) { if ($l -match $pattern) { Beat ('    ai: ' + $l) } }
}

Beat ('G0: the whole Desktop-to-AI path, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$dz = Join-Path $env:RUNNER_TEMP 'desk.zip'; $az = Join-Path $env:RUNNER_TEMP 'ai.zip'
Get-Pkg $DeskUrl $DeskSha $dz | Out-Null
Get-Pkg $AiUrl $AiSha $az | Out-Null
$droot = Join-Path $env:RUNNER_TEMP 'desk'; if (Test-Path $droot) { Remove-Item $droot -Recurse -Force }
Expand-Archive -Path $dz -DestinationPath $droot -Force
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $droot 'Setup.cmd') + '" /install infinity /quiet')) -WorkingDirectory $droot -Wait -PassThru -RedirectStandardOutput (Join-Path $OutDir 'g-install.txt')
Beat ('  desktop install exit code: ' + $p.ExitCode)
$aiRoot = 'C:\ryxo-ai'
if (Test-Path $aiRoot) { Remove-Item $aiRoot -Recurse -Force }
Expand-Archive -Path $az -DestinationPath $aiRoot -Force
$aiBat = @(Get-ChildItem $aiRoot -Recurse -File -Filter 'ryxo-ai.bat' -ErrorAction SilentlyContinue | Select-Object -First 1)
Beat ('  AI launcher: ' + $aiBat[0].FullName)
LinkFile 'before'

Beat 'G1: RYXO AI first-run setup'
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $aiBat[0].FullName + '"')) -WorkingDirectory $aiBat[0].DirectoryName | Out-Null
$aiWin = $null; $aiPid = 0; $t = 0
while ($t -lt 240 -and -not $aiWin) {
  Start-Sleep -Seconds 5; $t += 5
  foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) {
    $x = App-Win $pp.Id '(?i)ryxo ai'
    if ($x) { $aiWin = $x; $aiPid = $pp.Id; Beat ('  AI window after ' + $t + ' s: [' + $x.Current.Name + '], pid ' + $pp.Id); break }
  }
}
if (-not $aiWin) { Beat '  no AI window within 240 s'; Rec 'no ai window'; exit 1 }
[DS]::ShowWindow($aiWin.Current.NativeWindowHandle, 3) | Out-Null
Start-Sleep -Seconds 2
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 1
$prev = ''; $step = 0; $stuck = ''; $installPressed = $false
while ($step -lt 30) {
  $step++
  $now = (@(Page-Text $aiWin) -join ' || ')
  if ($now -ne $prev) { Beat ('S' + $step + ' page: ' + $now); Rec ('S' + $step + ' page: ' + $now) }
  $prev = $now
  Capture ('setup-' + $step)
  $ctl = @(Controls $aiWin)
  Beat ('  controls (' + $ctl.Count + '): ' + ($ctl -join ' | '))
  $target = $null; $want = ''
  foreach ($w in @('Get started','Continue','Next','I agree','Agree','Accept','Install','Download','Start chatting','Choose','Select','Finish','Done','Begin','Allow','Save and continue')) {
    $cand = Find-Like $aiWin ('(?i)^' + [regex]::Escape($w) + '$') 'Button'
    if ($cand) { $target = $cand; $want = $w; break }
  }
  if (-not $target) { $stuck = 'no forward button on screen ' + $step; Beat ('  ' + $stuck + ', stopping the setup here'); break }
  if ($want -eq 'Install' -and $installPressed) { Beat '  Install was already pressed once; waiting instead of pressing it again'; Start-Sleep -Seconds 60; continue }
  if ($want -eq 'Install') { $installPressed = $true }
  Press1 $aiWin $target $want | Out-Null
  Start-Sleep -Seconds 8
  $after = (@(Page-Text $aiWin) -join ' || ')
  if ($after -match '(?i)download|installing|preparing|%|mb of|verifying') { Beat ('  work in progress: ' + $after); Start-Sleep -Seconds 90 }
}
Beat ('  setup ended on screen ' + $step + ': ' + ((Page-Text $aiWin) -join ' || '))
Rec ('setup ended: ' + $stuck + ' | ' + ((Page-Text $aiWin) -join ' || '))
Capture 'setup-final'
Beat '  pressing Start chatting, if it is still there'
$sc = Find-Like $aiWin '(?i)^start chatting$' 'Button'
if ($sc) { Press1 $aiWin $sc 'Start chatting' | Out-Null; Start-Sleep -Seconds 25 } else { Beat '  no Start chatting button' }
[DS]::Focus($aiWin.Current.NativeWindowHandle) | Out-Null
Start-Sleep -Seconds 2
Capture 'ai-after-start-chatting'
Beat ('  the AI page now: ' + ((Page-Text $aiWin) -join ' || '))
Rec ('ai page after start chatting: ' + ((Page-Text $aiWin) -join ' || '))
Beat ('  AI process: pid ' + $aiPid + ', alive: ' + [bool](Get-Process -Id $aiPid -ErrorAction SilentlyContinue))
$lis = @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.OwningProcess -eq $aiPid })
Beat ('  listening sockets owned by the AI pid (' + $lis.Count + '): ' + (($lis | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
Rec ('ai listeners: ' + (($lis | ForEach-Object { $_.LocalAddress + ':' + $_.LocalPort }) -join ', '))
Beat '  all listening loopback ports on this machine:'
foreach ($c in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalAddress -match '127.0.0.1|0.0.0.0|::' })) { $pn = ''; try { $pn = (Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue).ProcessName } catch { }; Beat ('    ' + $c.LocalAddress + ':' + $c.LocalPort + ' pid ' + $c.OwningProcess + ' ' + $pn) }
AiLogLines '(?i)model|link|desktop|listen|port|server|ready|protocol|socket|http|active' 250
LinkFile 'after setup'

Beat 'G2: Desktop, and Connect to RYXO AI'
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
$before = @(Page-Text $w)
Rec ('assistant page: ' + ($before -join ' || '))
Beat ('  assistant page engine line: ' + ((@($before) | Where-Object { $_ -match '(?i)not linked|linked|answering now|built-in model' } | Select-Object -Unique) -join ' || '))
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager' | Out-Null
Start-Sleep -Seconds 3
Capture 'integration-before-connect'
Beat ('  page header: [' + (Header $w) + ']')
$conn = Find-Like $w '(?i)^connect to ryxo ai$' 'Button'
if ($conn) {
  Press1 $w $conn 'Connect to RYXO AI' | Out-Null
  Start-Sleep -Seconds 25
  Capture 'integration-after-connect'
  Beat '  the page after Connect, verbatim:'
  foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
  Rec ('after connect: ' + ((@(Page-Text $w) | Select-Object -Unique) -join ' || '))
  foreach ($l in (AppLog '(?i)link|connect|pair|ai|identity|refus|error|exception' 60)) { Beat ('    log: ' + $l) }
  AiLogLines '(?i)link|desktop|pair|connect|refus|error|exception|protocol|version' 120
} else { Beat '  no Connect to RYXO AI button on this page'; Rec 'no connect button' }
LinkFile 'after connect'
$page = (@(Page-Text $w) | Select-Object -Unique) -join ' || '
$linked = ($page -match '(?i)connected' -and $page -notmatch '(?i)not connected' -and $page -notmatch '(?i)did not answer')
Rec ('linked: ' + $linked)
Beat ('  linked by the page: ' + $linked)

Beat 'G3: the two asks'
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant' | Out-Null
Start-Sleep -Seconds 3
$b1 = @(Page-Text $w)
$asked1 = Ask $w $Question 'ai up'
Beat ('  asked with the AI up and ' + $(if ($linked) { 'linked' } else { 'not linked' }) + ': ' + $asked1)
$t = 0; $hit = 0
while ($t -lt 180 -and -not $hit) { Start-Sleep -Seconds 15; $t += 15; $n = @(NewText $w $b1); if ($n.Count -gt 0 -and -not ($n.Count -eq 1 -and $n[0] -eq $Question)) { $hit = $t }; Beat ('  at ' + $t + ' s: ' + $(if ($n.Count) { ($n -join ' || ') } else { 'nothing new' })) }
Start-Sleep -Seconds 10
Capture 'ask-ai-up'
$new1 = (@(NewText $w $b1) -join ' || ')
Beat ('  with the AI up, new page text: [' + $new1 + ']')
foreach ($l in (AppLog '(?i)assistant|engine|answered|built-in|ryxo ai|link|answer|refus' 60)) { Beat ('    log: ' + $l) }
AiLogLines '(?i)answer|ask|request|desktop|link|model|refus|error' 60
Rec ('ask ai up: ' + $new1)

foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid })) { try { $pp.Kill(); Beat ('  killed java pid ' + $pp.Id) } catch { } }
Start-Sleep -Seconds 5
Beat ('  java processes left besides the desktop: ' + @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' -and $_.Id -ne $deskPid }).Count)
[DS]::Focus($w.Current.NativeWindowHandle) | Out-Null
Press $w (Find-Like $w '(?i)ai assistant|assistant' 'Button|MenuButton|ToggleButton') 'rail AI Assistant after the kill' | Out-Null
Start-Sleep -Seconds 3
$b2 = @(Page-Text $w)
$asked2 = Ask $w $Question 'ai killed'
Beat ('  asked after the AI was killed: ' + $asked2)
$t = 0; $hit2 = 0
while ($t -lt 180 -and -not $hit2) { Start-Sleep -Seconds 15; $t += 15; $n = @(NewText $w $b2); if ($n.Count -gt 0 -and -not ($n.Count -eq 1 -and $n[0] -eq $Question)) { $hit2 = $t }; Beat ('  at ' + $t + ' s: ' + $(if ($n.Count) { ($n -join ' || ') } else { 'nothing new' })) }
Start-Sleep -Seconds 10
Capture 'ask-ai-killed'
$new2 = (@(NewText $w $b2) -join ' || ')
Beat ('  after the AI was killed, new page text: [' + $new2 + ']')
foreach ($l in (AppLog '(?i)assistant|engine|answered|built-in|ryxo ai|link|answer|fallback|unavailable' 60)) { Beat ('    log: ' + $l) }
Rec ('ask ai killed: ' + $new2)

Beat 'G4: disconnect, if there is anything to disconnect'
Press $w (Find-Like $w '(?i)^integration manager$' 'Button|MenuButton|ToggleButton') 'Integration Manager again' | Out-Null
Start-Sleep -Seconds 3
Capture 'integration-at-end'
$disc = Find-Like $w '(?i)^disconnect$' 'Button'
if (-not $disc) { $disc = Find-Like $w '(?i)disconnect' 'Button' }
if ($disc) {
  Press1 $w $disc 'Disconnect' | Out-Null
  Start-Sleep -Seconds 15
  Capture 'after-disconnect'
  Beat '  after pressing Disconnect, the page says:'
  foreach ($x in (@(Page-Text $w) | Select-Object -Unique)) { Beat ('    ' + $x) }
  Rec ('after disconnect: ' + ((@(Page-Text $w) | Select-Object -Unique) -join ' || '))
} else { Beat '  no Disconnect button on this page'; Rec 'no disconnect button' }
Beat ('  settings at the end:')
Press $w (Find-Like $w '(?i)^settings$' 'Button|MenuButton|ToggleButton') 'rail Settings' | Out-Null
Start-Sleep -Seconds 3
Capture 'settings-at-end'
foreach ($x in (@(Page-Text $w) | Where-Object { $_ -match '(?i)engine|answering|linked|connect' } | Select-Object -Unique)) { Beat ('    ' + $x) }
LinkFile 'at end'
Rec ('asked: ai up ' + $asked1 + ', ai killed ' + $asked2 + ', linked ' + $linked)
Beat ('  asked: ai up ' + $asked1 + ', ai killed ' + $asked2 + ', linked ' + $linked)
foreach ($pp in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^java' })) { try { $pp.Kill() } catch { } }
if (-not ($asked1 -and $asked2)) { Beat 'HARNESS FAULT: a question was never put to the assistant'; exit 1 }
Beat 'done'
