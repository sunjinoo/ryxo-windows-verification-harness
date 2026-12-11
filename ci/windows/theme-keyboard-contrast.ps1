<#
The skin library page: what each card actually says, and whether the capture renders.

Install the edition from the package, start it, open the Application Skin Library page by clicking its rail item, then read
every named element the page exposes with its position, so each card's own lines sit in the log in reading order. Screenshot
the page, scroll it and read and screenshot again, until the card list stops changing.

This copy adds the two measurements the frozen run needs: the keyboard path on its own, and contrast measured from the
rendered pixels. It keeps three states apart for every card - the keyboard applied it, the keyboard was attempted and
did not apply, or the keyboard was not attempted - and prints the click state beside it the same way. Count what the installed jar carries
as well, so "the resources are in the package" and "the page reads them" stay separate readings.

Nothing here asserts a pass. Every line is a reading.
#>
param(
  [string]$Root = '',
  [string]$Edition = 'lite',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [string]$Screen = '1920x1080',
  [string]$ApplyCards = ''   # comma list of card numbers to apply, e.g. 07,08,11,12,16
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir ('heartbeat-skins-' + $Edition + '.txt')
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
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
try { $null = [DS]::Screen(); Beat ('  the win32 helper compiled: the screen reads ' + [DS]::Screen()) } catch { Beat ('  the win32 helper did NOT compile: ' + $_.Exception.Message) }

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
$script:offscreen = 0
$script:rawDone = $false

function App-Pids {
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { ($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and ($_.CommandLine -notmatch 'TaskbarWatchdog') } | ForEach-Object { [int]$_.ProcessId })
}
function App-Window {
  $ap = App-Pids
  foreach ($f in [DS]::Windows()) {
    $q = $f.Split('|')
    if (($ap -contains [int]$q[1]) -and $q[3] -match 'Ryxo') { return $f }
  }
  return ''
}

function Get-Elements {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''
          try { $nm = $el.Current.Name } catch { }
          $ct = ''
          try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $ai = ''
          try { $ai = $el.Current.AutomationId } catch { }
          $r = $el.Current.BoundingRectangle
          $isImg = ($ct -match 'Image')
          if ((-not $nm) -and (-not $isImg)) { continue }
          # an element scrolled out of view can report an infinite rectangle; converting that to Int32 throws and used
          # to abort the whole dump, which silently lost every element after it
          if ([double]::IsInfinity($r.X) -or [double]::IsInfinity($r.Y) -or [double]::IsInfinity($r.Width) -or [double]::IsInfinity($r.Height)) { $script:offscreen++; continue }
          $off = $false; try { $off = [bool]$el.Current.IsOffscreen } catch { }
          if ($off) { $script:offscreen++; continue }
          $out = $out + [pscustomobject]@{ Name = [string]$nm; Type = [string]$ct; AutoId = [string]$ai; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read: ' + $_.Exception.Message) }
  if ($script:offscreen -gt 0) {
    Beat ('  ' + $script:offscreen + ' elements were skipped for an infinite rectangle or for reporting themselves off screen, and were not counted')
    # write the unfiltered tree at the same moment, so the skipped elements can be named instead of guessed at
    $script:rawDone = $true
    Dump-RawTree ('skipped-' + $script:offscreen + '-at-' + (Get-Date -Format 'HHmmss'))
    $script:offscreen = 0
  }
  return $out
}

function Clean-Name([string]$s) {
  $t = $s -replace "`r", ' ' -replace "`n", ' / '
  if ($t.Length -gt 140) { $t = $t.Substring(0, 140) + '...' }
  return $t
}

function Dump-Page([string]$label, [string]$tag) {
  Beat ('  ' + $label + ': every named element the app exposes, in reading order (top to bottom, left to right)')
  $els = @(Get-Elements)
  Beat ('    elements: ' + $els.Count)
  foreach ($e in ($els | Sort-Object Y, X)) {
    $t = $e.Type -replace 'ControlType\.', ''
    if ($t -eq 'Image') { Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' IMAGE'); continue }
    $id = ''
    if ($e.AutoId) { $id = ' #' + $e.AutoId }
    Beat ('    y=' + $e.Y + ' x=' + $e.X + ' ' + $e.W + 'x' + $e.H + ' ' + $t + $id + ' [' + (Clean-Name $e.Name) + ']')
  }
  $ver = @($els | Where-Object { $_.Name -match 'Visually verified' })
  $none = @($els | Where-Object { $_.Name -match 'No capture from the running application yet' })
  $sevens = @($ver | Where-Object { $_.Name -match 'Visually verified\s+7\s*/\s*7' })
  Beat ('    ' + $tag + ' summary: lines saying "Visually verified": ' + $ver.Count + ', of those reading 7/7: ' + $sevens.Count + ', lines saying "No capture from the running application yet": ' + $none.Count)
  $vals = @($ver | ForEach-Object { ($_.Name -replace '.*Visually verified\s*', '').Trim() } | Sort-Object -Unique)
  if ($vals.Count -gt 0) { Beat ('    ' + $tag + ' distinct counts: ' + ($vals -join ' | ')) }
  return $els
}


function Machine-Inventory {
  # the machine itself, measured, because the final report has to name the hardware it ran on
  try {
    $cs = Get-CimInstance Win32_ComputerSystem
    Beat ('  machine: manufacturer [' + $cs.Manufacturer + '], model [' + $cs.Model + '], physical memory ' + [math]::Round($cs.TotalPhysicalMemory / 1GB, 2) + ' GB, hypervisor present: ' + $cs.HypervisorPresent)
  } catch { Beat ('  machine: computer system could not be read: ' + $_.Exception.Message) }
  try {
    foreach ($c in (Get-CimInstance Win32_Processor)) { Beat ('  cpu: [' + $c.Name + '], cores ' + $c.NumberOfCores + ', logical processors ' + $c.NumberOfLogicalProcessors) }
  } catch { Beat ('  cpu: could not be read: ' + $_.Exception.Message) }
  try {
    foreach ($g in (Get-CimInstance Win32_VideoController)) { Beat ('  gpu: [' + $g.Name + '], driver ' + $g.DriverVersion + ', adapter memory ' + $g.AdapterRAM + ' bytes') }
  } catch { Beat ('  gpu: could not be read: ' + $_.Exception.Message) }
  try {
    foreach ($d in (Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3")) { Beat ('  disk ' + $d.DeviceID + ': ' + [math]::Round($d.Size / 1GB, 1) + ' GB, free ' + [math]::Round($d.FreeSpace / 1GB, 1) + ' GB') }
  } catch { Beat ('  disk: could not be read: ' + $_.Exception.Message) }
  try { $b = Get-CimInstance Win32_BIOS; Beat ('  bios: [' + $b.Manufacturer + '] ' + $b.SMBIOSBIOSVersion + ' ' + $b.ReleaseDate) } catch { }
  try { $os = Get-CimInstance Win32_OperatingSystem; Beat ('  os: [' + $os.Caption + '] version ' + $os.Version + ' build ' + $os.BuildNumber + ', installed ' + $os.InstallDate) } catch { }
  try { $t = Get-CimInstance Win32_ComputerSystem; Beat ('  virtualisation: hypervisor present ' + $t.HypervisorPresent + '; this is a virtual machine unless a physical chassis says otherwise') } catch { }
}

Beat ('K0: this machine and the package, edition asked for: ' + $Edition)
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Beat ('  registry ProductName: ' + $k.ProductName + ', DisplayVersion ' + $k.DisplayVersion + ', CurrentBuild ' + $k.CurrentBuild + ', UBR ' + $k.UBR)
Beat ('  session: ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive + ', explorer.exe ' + @(Get-Process explorer -ErrorAction SilentlyContinue).Count)
Beat ('  ' + [DS]::SetMode([int]($Screen -split 'x')[0], [int]($Screen -split 'x')[1]))
Start-Sleep -Seconds 3
Beat ('  screen now: ' + [DS]::Screen() + '; package root: ' + $Root + '; Setup.cmd present: ' + (Test-Path (Join-Path $Root 'Setup.cmd')))
Machine-Inventory

Beat 'K1: install the edition from the package, as it ships'
$io = Join-Path $OutDir 'install-out.txt'; $ie = Join-Path $OutDir 'install-err.txt'
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install ' + $Edition + ' /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -Wait
Beat ('  the install exited: ' + $p.HasExited + ', exit code ' + $p.ExitCode)
$script:installFailed = ($p.ExitCode -ne 0 -or -not (Test-Path (Join-Path $appDir 'lib\ryxo.jar')))
if ($script:installFailed) {
  $jarThere = 'is not there'
  if (Test-Path (Join-Path $appDir 'lib\ryxo.jar')) { $jarThere = 'is there' }
  Beat ('  INSTALL FAILED: exit code ' + $p.ExitCode + ', and the installed jar ' + $jarThere + '. Nothing after this point in this job is a pass; the job ends as a failure.')
}
foreach ($l in @(Get-Content $io -ErrorAction SilentlyContinue | Select-Object -Last 4)) { Beat ('    out: ' + $l) }
Beat ('  installed edition file says: ' + (@(Get-Content (Join-Path $appDir 'installed-edition.txt') -ErrorAction SilentlyContinue) -join ' '))

Beat 'K2: what the installed jar carries, so the package side and the page side stay separate readings'
$jar = Join-Path $appDir 'lib\ryxo.jar'
if (Test-Path $jar) {
  Beat ('  the installed jar: ' + $jar + ', ' + (Get-Item $jar).Length + ' bytes')
  try {
    $z = [System.IO.Compression.ZipFile]::OpenRead($jar)
    $all = @($z.Entries)
    Beat ('  entries in the jar: ' + $all.Count)
    foreach ($pat in @('capture', 'skin', 'preview', 'manifest')) {
      $hits = @($all | Where-Object { $_.FullName -match ('(?i)' + $pat) })
      Beat ('  entries whose path mentions ' + $pat + ': ' + $hits.Count)
      foreach ($h in ($hits | Sort-Object FullName | Select-Object -First 4)) { Beat ('    ' + $h.FullName + '  ' + $h.Length + ' bytes') }
    }
    # what the package is said to carry, checked inside the jar rather than taken on trust
    foreach ($cls in @('GfxApi.class', 'WindowsProcessModules.class', 'PresentMonCsv.class', 'SkinLibraryView.class')) {
      $hit = @($all | Where-Object { $_.FullName -like ('*' + $cls) })
      $where = ''
      if ($hit.Count -gt 0) { $where = ' (' + (($hit | Select-Object -First 2 | ForEach-Object { $_.FullName }) -join ', ') + ')' }
      Beat ('  ' + $cls + ' in the jar: ' + $hit.Count + $where)
    }
    $slv = @($all | Where-Object { $_.FullName -like '*SkinLibraryView.class' }) | Select-Object -First 1
    if ($slv) {
      try {
        $ms = New-Object System.IO.MemoryStream
        $st = $slv.Open(); $st.CopyTo($ms); $st.Close()
        $ascii = [System.Text.Encoding]::ASCII.GetString($ms.ToArray())
        Beat ('  SkinLibraryView.class carries "skin-card-number-": ' + $ascii.Contains('skin-card-number-'))
      } catch { Beat ('  SkinLibraryView.class could not be read: ' + $_.Exception.Message) }
    }
    $groups = @($all | Group-Object { ($_.FullName -split '/')[0] } | Sort-Object Count -Descending)
    foreach ($grp in ($groups | Select-Object -First 12)) { Beat ('  jar top-level folder [' + $grp.Name + ']: ' + $grp.Count + ' entries') }
    $man = @($all | Where-Object { $_.FullName -match '(?i)manifest\.txt' } | Select-Object -First 1)
    if ($man.Count -gt 0) {
      $tmp = Join-Path $env:TEMP ('manifest-' + $Edition + '.txt')
      [System.IO.Compression.ZipFileExtensions]::ExtractToFile($man[0], $tmp, $true)
      $ml = @(Get-Content $tmp -ErrorAction SilentlyContinue)
      Beat ('  the manifest ' + $man[0].FullName + ' has ' + $ml.Count + ' lines; the first 40:')
      foreach ($l in ($ml | Select-Object -First 40)) { Beat ('    manifest: ' + $l) }
    } else { Beat '  no manifest.txt in the jar' }
    $z.Dispose()
  } catch { Beat ('  the jar could not be read: ' + $_.Exception.Message) }
} else { Beat ('  there is no jar at ' + $jar) }

Beat 'K3: start the app the way a buyer does'
if (Test-Path $appLog) { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$t0 = Get-Date
$sp = Start-Process -FilePath $lnk -PassThru
$aw = ''; $t = 0
while ($t -lt 90) { Start-Sleep -Seconds 1; $t = $t + 1; $aw = App-Window; if ($aw -ne '') { break } }
if ($aw -eq '') { Beat '  no app window appeared within 90 s'; if ($script:installFailed) {
  Beat 'FAILED: the package did not install, so nothing in this job was tested'
  exit 1
}
Beat 'done'; return }
Beat ('  the window handle exists after ' + $t + ' s')
$tw = 0; $shown = $false
while ($tw -lt 120) {
  Start-Sleep -Seconds 1; $tw = $tw + 1
  if (Test-Path $appLog) {
    $hits = @(Select-String -Path $appLog -Pattern 'window shown|RAILGEOM settled|RAILGEOM startup' -ErrorAction SilentlyContinue)
    if ($hits.Count -ge 2) { $shown = $true; break }
  }
}
Beat ('  the app said its window was shown after ' + $tw + ' s more: ' + $shown + '; ' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + ' s from the start menu click')
$q = $aw.Split('|'); $r = $q[4].Split(',')
$left = [int]$r[0]; $top = [int]$r[1]; $right = [int]$r[2]; $bottom = [int]$r[3]
Beat ('  the app window: hwnd ' + $q[0] + ', pid ' + $q[1] + ', rect ' + $q[4])
Start-Sleep -Seconds 4
[DS]::Focus([long]$q[0]) | Out-Null
Start-Sleep -Milliseconds 500
Beat ('  foreground: ' + [DS]::Foreground())
Shot ('skin-' + $Edition + '-0-dashboard.png')
$prev = 0
if (Test-Path $appLog) { $prev = (Get-Item $appLog).Length }

Beat 'K4: the rail, as it is listed'
$els = @(Get-Elements)
foreach ($e in ($els | Where-Object { $_.Type -match 'ToggleButton|Button' } | Sort-Object Y, X)) {
  Beat ('  nav candidate: ' + $e.W + 'x' + $e.H + ' at ' + $e.X + ',' + $e.Y + ' #' + $e.AutoId + ' [' + (Clean-Name $e.Name) + ']')
}
# the rail's own labels, so its position can be measured before and after a skin change without relying on ids
$script:navNames = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.Name.Trim() -ne '' -and $_.Name -notmatch '(?i)^\s*(apply|preview|keep this skin|revert|تطبيق|معاينة)\s*$' } | ForEach-Object { $_.Name.Trim() } | Select-Object -Unique)
Beat ('  the labels taken for the rail measurement: ' + $script:navNames.Count + ' (' + (($script:navNames | Select-Object -First 8) -join ', ') + ' ...)')

Beat 'K5: open the Application Skin Library page'
$nav = @($els | Where-Object { $_.AutoId -eq 'nav-skins' }) | Select-Object -First 1
if (-not $nav) { $nav = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.Name -match '(?i)^\s*skins\s*$' }) | Select-Object -First 1 }
if ($nav) {
  $cx = $nav.X + [int]($nav.W / 2); $cy = $nav.Y + [int]($nav.H / 2)
  Beat ('  clicking the rail item [' + (Clean-Name $nav.Name) + '] #' + $nav.AutoId + ' at ' + $cx + ',' + $cy)
  [DS]::Click($cx, $cy)
  Start-Sleep -Seconds 2
} else { Beat '  no rail item named Skins and none with automation id nav-skins was found' }
if (Test-Path $appLog) {
  $now = (Get-Item $appLog).Length
  Beat ('  after the click the log is ' + $now + ' bytes, ' + ($now - $prev) + ' added')
  if ($now -gt $prev) {
    $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev
    $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('    added: ' + $l) } }
    $prev = $now
  }
}
Start-Sleep -Seconds 2
Shot ('skin-' + $Edition + '-1-page.png')
$els = Dump-Page 'K6: the page as it stands after the click' 'page 1'
$seen = @{}
foreach ($e in $els) { if ($e.Name) { $seen[$e.Name] = 1 } }

function Page-Scroll {
  $found = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $sp = $null
          if ($el.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern, [ref]$sp)) {
            if ($sp -and $sp.Current.VerticallyScrollable) {
              $r = $el.Current.BoundingRectangle
              $found = $found + [pscustomobject]@{ El = $el; Pat = $sp; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
            }
          }
        }
      }
    }
  } catch { }
  return (@($found | Sort-Object W -Descending) | Select-Object -First 1)
}

$pg = Page-Scroll
$cxp = $left + [int](($right - $left) * 0.6); $cyp = [int](($top + $bottom) / 2)
if ($pg) {
  Beat ('  the page scroll element: ' + $pg.W + 'x' + $pg.H + ' at ' + $pg.X + ',' + $pg.Y + ', vertical percent now ' + $pg.Pat.Current.VerticalScrollPercent)
} else { Beat '  no vertically scrollable element was found on the page; the wheel will be used instead' }
for ($pct = 0; $pct -le 100; $pct = $pct + 20) {
  $moved = 'no scroll element'
  if ($pg) {
    try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct); $moved = 'SetScrollPercent asked for ' + $pct + ', the element now reads ' + $pg.Pat.Current.VerticalScrollPercent } catch { $moved = 'SetScrollPercent ' + $pct + ' failed: ' + $_.Exception.Message }
    Start-Sleep -Seconds 2
    if ($pg.Pat.Current.VerticalScrollPercent -lt ($pct - 1)) {
      for ($n = 1; $n -le 12; $n++) { [DS]::WheelOne($cxp, $cyp, -1) }
      Start-Sleep -Seconds 2
      $moved = $moved + '; then twelve wheel notches, the element now reads ' + $pg.Pat.Current.VerticalScrollPercent
    }
  } else {
    for ($n = 1; $n -le 12; $n++) { [DS]::WheelOne($cxp, $cyp, -1) }
    Start-Sleep -Seconds 2
    $moved = 'twelve wheel notches at ' + $cxp + ',' + $cyp
  }
  Beat ('K6.' + $pct + ': ' + $moved)
  Shot ('skin-' + $Edition + '-page-' + $pct + '.png')
  $els = @(Get-Elements)
  $on = @($els | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 40) } | Sort-Object Y, X)
  foreach ($e in $on) { Beat ('    card ' + $e.Name + ' is on screen at y=' + $e.Y) }
  if ($on.Count -eq 0) { Beat '    no card number is on screen at this scroll position' }
}

Beat 'K7: every card, paired by position, with the lines that belong to it'
if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0) } catch { }; Start-Sleep -Seconds 2 }
$final = @(Get-Elements)
$nums = @($final | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 } | Sort-Object Y, X)
$byNum = @{}
foreach ($nEl in $nums) { if (-not $byNum.ContainsKey($nEl.Name)) { $byNum[$nEl.Name] = $nEl } }
Beat ('  card numbers the page exposes: ' + $byNum.Count + ' (' + (($byNum.Keys | Sort-Object) -join ', ') + ')')
foreach ($num in ($byNum.Keys | Sort-Object)) {
  $c = $byNum[$num]
  $own = @($final | Where-Object { $_.X -ge ($c.X - 30) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) -and $_.Name })
  $nm = @($own | Where-Object { $_.Y -le ($c.Y + 40) -and $_.Type -match 'Text' } | Sort-Object Y, X | ForEach-Object { $_.Name } | Select-Object -Unique)
  $count = @($own | Where-Object { $_.Name -match 'Visually verified' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  $nocap = @($own | Where-Object { $_.Name -match 'No capture' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  $views = @($own | Where-Object { $_.Name -match 'Captured views' } | ForEach-Object { $_.Name } | Select-Object -Unique)
  Beat ('  card ' + $num + ': names [' + (($nm | Select-Object -First 3) -join ' / ') + ']')
  Beat ('    count lines: [' + ($count -join ' | ') + ']; no-capture lines: [' + ($nocap -join ' | ') + ']')
  if ($views.Count -gt 0) { Beat ('    ' + $views[0]) }
}
$verAll = @($final | Where-Object { $_.Name -match 'Visually verified' })
Beat ('  at the end: lines saying "Visually verified": ' + $verAll.Count + ', of those 7/7: ' + @($verAll | Where-Object { $_.Name -match 'Visually verified\s+7\s*/\s*7' }).Count)

Beat 'K7b: the Preview button on every card, one card at a time, with a screenshot of what it opens'
$done = @{}
for ($pct = 0; $pct -le 100; $pct = $pct + 20) {
  if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { }; Start-Sleep -Seconds 2 }
  $els = @(Get-Elements)
  $vis = @($els | Where-Object { $_.Name -match '^(0[1-9]|1[0-9]|20)$' -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 60) } | Sort-Object Y, X)
  foreach ($c in $vis) {
    if ($done.ContainsKey($c.Name)) { continue }
    $pb = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*preview\s*$' -and $_.X -ge ($c.X - 40) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) }) | Select-Object -First 1
    if (-not $pb) {
      $near = @($els | Where-Object { $_.Type -match 'Button' -and $_.X -ge ($c.X - 40) -and $_.X -le ($c.X + 420) -and $_.Y -ge ($c.Y - 12) -and $_.Y -le ($c.Y + 430) } | ForEach-Object { $_.Name })
      Beat ('  card ' + $c.Name + ': no Preview button inside the card; the buttons there are [' + (($near | Select-Object -Unique) -join ', ') + ']')
      $done[$c.Name] = 1
      continue
    }
    $px = $pb.X + [int]($pb.W / 2); $py = $pb.Y + [int]($pb.H / 2)
    Beat ('  card ' + $c.Name + ': clicking Preview at ' + $px + ',' + $py + ' (button ' + $pb.W + 'x' + $pb.H + ' at ' + $pb.X + ',' + $pb.Y + ')')
    [DS]::Click($px, $py)
    Start-Sleep -Seconds 3
    Shot ('skin-' + $Edition + '-preview-' + $c.Name + '.png')
    foreach ($wd in [DS]::Windows()) {
      $f = $wd.Split('|')
      if ($f[1] -eq $q[1]) { Beat ('    app window now: class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4]) }
    }
    $e2 = @(Get-Elements)
    $imgs = @($e2 | Where-Object { $_.Type -match 'Image' })
    Beat ('    image nodes now: ' + $imgs.Count)
    foreach ($im in ($imgs | Select-Object -First 10)) { Beat ('      IMAGE ' + $im.W + 'x' + $im.H + ' at ' + $im.X + ',' + $im.Y) }
    foreach ($t in @($e2 | Where-Object { $_.Name -match '(?i)preview|capture|\.png|close|of 7|view ' } | Select-Object -First 25)) { Beat ('      now: ' + $t.W + 'x' + $t.H + ' at ' + $t.X + ',' + $t.Y + ' [' + (Clean-Name $t.Name) + ']') }
    if (Test-Path $appLog) {
      $now2 = (Get-Item $appLog).Length
      if ($now2 -gt $prev) {
        $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs.Position = $prev
        $sr = New-Object System.IO.StreamReader($fs); $added = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
        foreach ($l in ($added -split "`r?`n")) { if ($l.Trim() -ne '') { Beat ('      added: ' + $l) } }
        $prev = $now2
      } else { Beat '      the app log did not change' }
    }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Start-Sleep -Seconds 1
    $after = @([DS]::Windows() | Where-Object { $_.Split('|')[1] -eq $q[1] -and $_.Split('|')[3] -match 'Ryxo' })
    Beat ('    app windows after Escape: ' + $after.Count)
    $done[$c.Name] = 1
  }
}
Beat ('  cards whose Preview was exercised: ' + $done.Count + ' (' + (($done.Keys | Sort-Object) -join ', ') + ')')

# ---- helpers for the behaviour record
function Nav-Box([object[]]$els) {
  # The rail is a column of same-width items at one x, stacked down the window. The earlier version took every
  # button label in the window and measured their bounding box, which included the minimise, maximise and close
  # buttons at the top and a button that was not even on screen, so the box covered the whole window and the
  # classification was an artefact of that box. Only a stack of at least six items at one x is a rail now.
  $cand = @($els | Where-Object { $_.Type -match 'ToggleButton|Button' -and $_.W -gt 0 -and $_.H -gt 0 -and $_.Name.Trim() -ne '' -and $_.Name -notmatch '(?i)^\s*(apply|preview|keep this skin|revert|تطبيق|معاينة)\s*$' })
  if ($cand.Count -eq 0) { return [ordered]@{ count = 0; box = 'no button-like items in the dump'; width = 0; height = 0; layout = 'nothing measured'; labels = '' } }
  $best = @()
  foreach ($g in @($cand | Group-Object { [int]$_.X })) {
    $items = @($g.Group | Sort-Object Y)
    if ($items.Count -lt 6) { continue }
    $xs = @($items | ForEach-Object { $_.X + [int]($_.W / 2) })
    $ws = @($items | ForEach-Object { $_.W })
    $ys = @($items | ForEach-Object { $_.Y })
    if ((($xs | Measure-Object -Maximum).Maximum - ($xs | Measure-Object -Minimum).Minimum) -gt 12) { continue }
    if ((($ws | Measure-Object -Maximum).Maximum - ($ws | Measure-Object -Minimum).Minimum) -gt 40) { continue }
    if ((@($ys | Select-Object -Unique)).Count -lt $items.Count) { continue }
    if ($items.Count -gt $best.Count) { $best = $items }
  }
  # the same search across rows: a skin that draws the navigation as a bar puts the items in a row at one y,
  # and a measurement that only knows columns reports "none exposed" for a layout that is right there on screen
  $bestRow = @()
  foreach ($g in @($cand | Group-Object { [int]$_.Y })) {
    $items = @($g.Group | Sort-Object X)
    if ($items.Count -lt 6) { continue }
    $ys = @($items | ForEach-Object { $_.Y + [int]($_.H / 2) })
    $hs = @($items | ForEach-Object { $_.H })
    $xs = @($items | ForEach-Object { $_.X })
    if ((($ys | Measure-Object -Maximum).Maximum - ($ys | Measure-Object -Minimum).Minimum) -gt 12) { continue }
    if ((($hs | Measure-Object -Maximum).Maximum - ($hs | Measure-Object -Minimum).Minimum) -gt 40) { continue }
    if ((@($xs | Select-Object -Unique)).Count -lt $items.Count) { continue }
    if ($items.Count -gt $bestRow.Count) { $bestRow = $items }
  }
  $isRow = $false
  if ($bestRow.Count -gt $best.Count) { $best = $bestRow; $isRow = $true }
  if ($best.Count -eq 0) { return $null }
  $x1 = ($best | Measure-Object X -Minimum).Minimum
  $y1 = ($best | Measure-Object Y -Minimum).Minimum
  $x2 = ($best | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum
  $y2 = ($best | ForEach-Object { $_.Y + $_.H } | Measure-Object -Maximum).Maximum
  $lay = $(if ($isRow) { 'a row of ' + $best.Count + ' items at one y' } else { 'a column of ' + $best.Count + ' items at one x' })
  return [ordered]@{ count = $best.Count; box = ("" + $x1 + "," + $y1 + " to " + $x2 + "," + $y2); width = ($x2 - $x1); height = ($y2 - $y1); layout = $lay; labels = (($best | Select-Object -First 6 | ForEach-Object { $_.Name.Trim() }) -join ', ') }
}

function Nav-Side($box, [int]$l, [int]$t, [int]$r, [int]$b) {
  # where the navigation sits, from the box the navigation's own labels occupy in the UI tree,
  # measured against the window rectangle: a column is a side rail, a row is a bar at an edge
  if (-not $box -or $box.width -le 0 -or $box.height -le 0) { return 'no navigation exposed' }
  $parts = @($box.box -split ' to ')
  if ($parts.Count -ne 2) { return 'unknown' }
  $a = @($parts[0] -split ','); $c = @($parts[1] -split ',')
  if ($a.Count -ne 2 -or $c.Count -ne 2) { return 'unknown' }
  $x1 = [int]$a[0]; $y1 = [int]$a[1]; $x2 = [int]$c[0]; $y2 = [int]$c[1]
  $w = $x2 - $x1; $h = $y2 - $y1
  if ($h -gt $w) { if ((($x1 + $x2) / 2) -gt (($l + $r) / 2)) { return 'side rail on the right' } else { return 'side rail on the left' } }
  if ((($y1 + $y2) / 2) -lt (($t + $b) / 2)) { return 'bar along the top' } else { return 'bar along the bottom' }
}

function Colours([string]$png, [int]$x, [int]$y, [int]$w, [int]$h) {
  $out = @()
  try {
    $bmp = [System.Drawing.Bitmap]::FromFile($png)
    $counts = @{}
    for ($px = $x; $px -lt ($x + $w) -and $px -lt $bmp.Width; $px = $px + 6) {
      for ($py = $y; $py -lt ($y + $h) -and $py -lt $bmp.Height; $py = $py + 6) {
        $c = $bmp.GetPixel($px, $py)
        $k = '' + $c.R + ',' + $c.G + ',' + $c.B
        if ($counts.ContainsKey($k)) { $counts[$k] = $counts[$k] + 1 } else { $counts[$k] = 1 }
      }
    }
    $bmp.Dispose()
    $out = @($counts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 6 | ForEach-Object { $_.Key + ' (' + $_.Value + ' samples)' })
  } catch { $out = @('the screenshot could not be read: ' + $_.Exception.Message) }
  return $out
}

function Digits([object[]]$els) {
  $t = @($els | Where-Object { $_.Type -match 'Text|Label' -and $_.Name -match '^[0-9][0-9.,: /%GBMB]*$' -and $_.Name.Trim().Length -ge 4 -and $_.W -gt 0 })
  if ($t.Count -eq 0) { return $null }
  $adv = @($t | ForEach-Object { [math]::Round($_.W / $_.Name.Trim().Length, 2) })
  $mean = ($adv | Measure-Object -Average).Average
  $var = 0; foreach ($a in $adv) { $var = $var + [math]::Pow(($a - $mean), 2) }
  $sd = [math]::Sqrt($var / $adv.Count)
  return [ordered]@{ samples = $t.Count; mean_advance = [math]::Round($mean, 2); sd = [math]::Round($sd, 2); examples = @($t | Select-Object -First 4 | ForEach-Object { '[' + $_.Name + '] ' + $_.W + ' px' }) }
}

function Skin-Css([string]$jarPath, [string]$skinId, [string]$outDir) {
  $res = @()
  try {
    $z = [System.IO.Compression.ZipFile]::OpenRead($jarPath)
    $hits = @($z.Entries | Where-Object { $_.FullName -match ('(?i)(' + [regex]::Escape($skinId) + ')\.(css|properties|json|txt)$') })
    if ($hits.Count -eq 0) { $hits = @($z.Entries | Where-Object { $_.FullName -match ('(?i)' + [regex]::Escape($skinId)) }) }
    $res += ('  stylesheet entries in the jar for [' + $skinId + ']: ' + $hits.Count)
    foreach ($h in ($hits | Select-Object -First 3)) {
      $res += ('    ' + $h.FullName + '  ' + $h.Length + ' bytes')
      if ($h.Length -lt 400000) {
        $sr = New-Object System.IO.StreamReader($h.Open())
        $txt = $sr.ReadToEnd(); $sr.Close()
        $dest = Join-Path $outDir ('skin-' + $skinId + '-' + (Split-Path $h.FullName -Leaf))
        Set-Content -Path $dest -Value $txt -Encoding utf8
        $res += ('    saved to ' + $dest)
        foreach ($l in ($txt -split "`r?`n" | Where-Object { $_ -match '(?i)font-family|background-color|-fx-base|-fx-text|border-radius|background-radius|border-width|-fx-border-color' } | Select-Object -First 25)) {
          $res += ('    css: ' + $l.Trim())
        }
      }
    }
    $z.Dispose()
  } catch { $res += ('  the jar could not be read for [' + $skinId + ']: ' + $_.Exception.Message) }
  return $res
}



function Dump-RawTree([string]$tag) {
  # the element list exactly as the accessibility tree offers it, unfiltered: nothing dropped for having no name,
  # nothing dropped for being off screen, nothing dropped for an infinite rectangle, which is printed as it comes.
  $lines = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''; try { $nm = [string]$el.Current.Name } catch { }
          $ct = ''; try { $ct = [string]$el.Current.ControlType.ProgrammaticName } catch { }
          $ai = ''; try { $ai = [string]$el.Current.AutomationId } catch { }
          $off = 'unreadable'; try { $off = [string]$el.Current.IsOffscreen } catch { }
          $rect = 'unreadable'
          try { $r = $el.Current.BoundingRectangle; $rect = ('' + $r.X + ',' + $r.Y + ' ' + $r.Width + 'x' + $r.Height) } catch { }
          $lines = $lines + ('[' + $ct + '] name=[' + $nm + '] id=[' + $ai + '] offscreen=' + $off + ' rect=' + $rect)
        }
      }
    }
  } catch { $lines = $lines + ('the raw dump stopped: ' + $_.Exception.Message) }
  $lines | Set-Content -Path (Join-Path $OutDir ('raw-tree-' + $tag + '.txt')) -Encoding utf8
  Beat ('  RAW TREE [' + $tag + ']: ' + $lines.Count + ' elements written to raw-tree-' + $tag + '.txt, unfiltered - every element the tree offered, including offscreen ones and ones with an infinite rectangle')
  foreach ($l in ($lines | Select-Object -First 80)) { Beat ('    ' + $l) }
}

# ---- contrast, measured from the rendered pixels and nothing else
function Box-Rect($box) {
  if (-not $box -or $box.width -le 0 -or $box.height -le 0) { return $null }
  $parts = @($box.box -split ' to ')
  if ($parts.Count -ne 2) { return $null }
  $a = @($parts[0] -split ','); $c = @($parts[1] -split ',')
  return @([int]$a[0], [int]$a[1], ([int]$c[0] - [int]$a[0]), ([int]$c[1] - [int]$a[1]))
}
function Button-Rect($btn) { return @($btn.X, $btn.Y, $btn.W, $btn.H) }
function Body-Rect($n, $btn) { return @(($btn.X - 40), ($btn.Y - 300), 360, 160) }
function Button-Label-Rect($btn) {
  # the label sits centred in the button; the button's frame, border and shadow sit at its edges and are not text,
  # so the label reading is taken from the middle 60% x 40% and the whole-button reading is printed beside it
  return @(($btn.X + [int]($btn.W * 0.2)), ($btn.Y + [int]($btn.H * 0.3)), [math]::Max(12, [int]($btn.W * 0.6)), [math]::Max(10, [int]($btn.H * 0.4)))
}

function Lum([int]$r, [int]$g, [int]$b) {
  $f = { param($v) $x = $v / 255.0; if ($x -le 0.03928) { return $x / 12.92 } else { return [math]::Pow((($x + 0.055) / 1.055), 2.4) } }
  return 0.2126 * (& $f $r) + 0.7152 * (& $f $g) + 0.0722 * (& $f $b)
}

function Contrast-Report([string]$png, $rect, [string]$what) {
  if (-not $rect) { Beat ('  contrast [' + $what + ']: no rectangle to sample'); return $null }
  $x = [math]::Max(0, $rect[0]); $y = [math]::Max(0, $rect[1])
  $w = [math]::Max(1, $rect[2]); $h = [math]::Max(1, $rect[3])
  $bmp = $null
  try {
    $bmp = [System.Drawing.Bitmap]::FromFile($png)
    if (($x + $w) -gt $bmp.Width) { $w = $bmp.Width - $x }
    if (($y + $h) -gt $bmp.Height) { $h = $bmp.Height - $y }
    $counts = @{}
    $total = 0
    for ($i = $x; $i -lt ($x + $w); $i += 1) {
      for ($j = $y; $j -lt ($y + $h); $j += 1) {
        $c = $bmp.GetPixel($i, $j)
        $k = '' + $c.R + ',' + $c.G + ',' + $c.B
        if ($counts.ContainsKey($k)) { $counts[$k] = $counts[$k] + 1 } else { $counts[$k] = 1 }
        $total = $total + 1
      }
    }
  } catch {
    Beat ('  contrast [' + $what + ']: the image could not be sampled: ' + $_.Exception.Message)
    return $null
  } finally {
    if ($bmp) { $bmp.Dispose() }
  }
  if ($total -eq 0) { Beat ('  contrast [' + $what + ']: nothing to sample'); return $null }
  $bgKey = ($counts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1).Key
  $bgL = 0
  $bp = $bgKey -split ','
  $bgL = Lum ([int]$bp[0]) ([int]$bp[1]) ([int]$bp[2])
  # the text colour: among colours covering at least 30 pixels (0.05% of a large region), the one furthest in luminance
  # from the background. A one-pixel antialias edge must not decide the number, and a glyph core is never 1% of a region.
  $bestKey = ''; $bestDelta = -1; $bestCount = 0
  foreach ($e in $counts.GetEnumerator()) {
    if ($e.Key -eq $bgKey) { continue }
    if ($e.Value -lt [math]::Max(30, [int]($total * 0.0005))) { continue }
    $p = $e.Key -split ','
    $l = Lum ([int]$p[0]) ([int]$p[1]) ([int]$p[2])
    $d = [math]::Abs($l - $bgL)
    if ($d -gt $bestDelta) { $bestDelta = $d; $bestKey = $e.Key; $bestCount = $e.Value }
  }
  if ($bestKey -eq '') { Beat ('  contrast [' + $what + ']: only one colour in the region, so no text was sampled'); return $null }
  if ($bestDelta -lt 0.05) {
    # a difference this small is noise between two shades of the same surface, not a glyph on a background
    Beat ('  contrast [' + $what + ']: no text colour in this region - the closest colour to rgb(' + $bgKey + ') is rgb(' + $bestKey + ') at a luminance difference of ' + [math]::Round($bestDelta, 3) + ', which is one surface, not text; no ratio is given')
    return $null
  }
  $fgL = Lum ([int](($bestKey -split ',')[0])) ([int](($bestKey -split ',')[1])) ([int](($bestKey -split ',')[2]))
  $hi = [math]::Max($fgL, $bgL); $lo = [math]::Min($fgL, $bgL)
  $ratio = [math]::Round((($hi + 0.05) / ($lo + 0.05)), 2)
  Beat ('  contrast [' + $what + ']: region ' + $x + ',' + $y + ' ' + $w + 'x' + $h + ', background rgb(' + $bgKey + ') at ' + [math]::Round(($counts[$bgKey] * 100.0 / $total), 1) + '%, text rgb(' + $bestKey + ') at ' + [math]::Round(($bestCount * 100.0 / $total), 2) + '%, ratio ' + $ratio + ':1 (WCAG, from the rendered pixels)')
  return [ordered]@{ background = $bgKey; text = $bestKey; ratio = $ratio }
}

function Get-ElsWithElement {
  $out = @()
  try {
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    foreach ($pid2 in (App-Pids)) {
      $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $pid2)
      foreach ($w in $rootEl.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        foreach ($el in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
          $nm = ''; try { $nm = $el.Current.Name } catch { }
          $ct = ''; try { $ct = $el.Current.ControlType.ProgrammaticName } catch { }
          $r = $el.Current.BoundingRectangle
          if ([double]::IsInfinity($r.X) -or [double]::IsInfinity($r.Y) -or [double]::IsInfinity($r.Width) -or [double]::IsInfinity($r.Height)) { $script:offscreen++; continue }
          $off = $false; try { $off = [bool]$el.Current.IsOffscreen } catch { }
          if ($off) { $script:offscreen++; continue }
          $out = $out + [pscustomobject]@{ El = $el; Name = [string]$nm; Type = [string]$ct; X = [int]$r.X; Y = [int]$r.Y; W = [int]$r.Width; H = [int]$r.Height }
        }
      }
    }
  } catch { Beat ('  the accessibility tree could not be read for the keyboard pass: ' + $_.Exception.Message) }
  return $out
}

function Log-Applied-Since([int]$from) {
  if (-not (Test-Path $appLog)) { return '' }
  try {
    $fs = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite')
    $fs.Position = $from
    $sr = New-Object System.IO.StreamReader($fs)
    $text = $sr.ReadToEnd()
    $sr.Close(); $fs.Close()
    $m = [regex]::Match($text, '(?i)application skin applied:\s*(\S+)')
    if ($m.Success) { return $m.Groups[1].Value }
  } catch { }
  return ''
}

function Keyboard-Apply([string]$n, $btn, [int]$colx) {
  # the keyboard path on its own: focus the card's own Apply button through the accessibility tree, then Enter.
  # No mouse is used for this, and a button that will not take focus is NOT ATTEMPTED, never failed.
  $from = 0
  if (Test-Path $appLog) { $from = (Get-Item $appLog).Length }
  $els = @(Get-ElsWithElement)
  $cand = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and $_.Y -gt 0 -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 })
  if ($cand.Count -eq 0) { return 'NOT ATTEMPTED (no Apply button in this card''s column in the accessibility tree)' }
  $target = $cand | Sort-Object { [math]::Abs($_.Y - $btn.Y) } | Select-Object -First 1
  try { $target.El.SetFocus() } catch { return ('NOT ATTEMPTED (the Apply button refused keyboard focus: ' + $_.Exception.Message + ')') }
  Start-Sleep -Milliseconds 700
  $has = $false
  try { $has = [bool]$target.El.Current.HasKeyboardFocus } catch { }
  Beat ('  card ' + $n + ': the keyboard focus is on the Apply button: ' + $has + ' (' + $target.X + ',' + $target.Y + ' ' + $target.W + 'x' + $target.H + ')')
  if (-not $has) { return 'NOT ATTEMPTED (the Apply button would not take keyboard focus)' }
  [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
  Start-Sleep -Seconds 4
  $id = Log-Applied-Since $from
  if ($id -ne '') { return ('APPLIED (the app wrote: application skin applied: ' + $id + ')') }
  return 'ATTEMPTED NOT APPLIED (Enter was pressed on the focused Apply button and the app wrote no applied line)'
}

Beat 'K7c: applying a named set of cards, one at a time, with the behaviour before and after each apply'
if ($ApplyCards -and $ApplyCards.Trim() -ne '') {
  $want = @($ApplyCards -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
  Beat ('  the cards asked for: ' + ($want -join ', '))
  $applied = @{}
  $script:notTested = @()
  $script:keyStates = @{}
  $script:clickStates = @{}
  foreach ($n in $want) {
    $colx = $null; $btn = $null; $pct0 = $null; $cardLines = @(); $numNode = $null
    for ($pct = 0; $pct -le 100 -and -not $colx; $pct = $pct + 10) {
      if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { }; Start-Sleep -Seconds 2 }
      $els = @(Get-Elements)
      $c = @($els | Where-Object { $_.Name -eq $n -and $_.W -le 24 -and $_.Y -ge ($top + 60) -and $_.Y -le ($bottom - 60) }) | Select-Object -First 1
      if (-not $c) { continue }
      $ccx = $c.X + [int]($c.W / 2)
      $cardLines = @($els | Where-Object { $_.Type -match 'Text|Label' -and $_.Name.Trim() -ne '' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) -le 190 -and $_.Y -ge ($c.Y - 30) -and $_.Y -le ($c.Y + 520) } | Select-Object -First 14)
      Beat ('  card ' + $n + ' at scroll ' + $pct + '%: the number node ' + $c.W + 'x' + $c.H + ' at ' + $c.X + ',' + $c.Y + ', and the lines in its column:')
      foreach ($t in $cardLines) { Beat ('    [' + $t.Name + '] at ' + $t.X + ',' + $t.Y + ' ' + $t.W + 'x' + $t.H) }
      $b1 = @($els | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) -le 200 }) | Sort-Object { [math]::Abs(($_.X + [int]($_.W / 2)) - $ccx) } | Select-Object -First 1
      if (-not $b1) { Beat ('    no Apply button in this card''s column at scroll ' + $pct + '%'); continue }
      $colx = $ccx; $btn = $b1; $pct0 = $pct
    }
    if (-not $btn) { Beat ('  card ' + $n + ': never came on screen with an Apply button in its own column, so nothing was clicked for it'); continue }
    $pct = $pct0; $guard = 0; $btn = $null; $elsB = $null
    while ($guard -lt 40) {
      $guard++
      $elsB = @(Get-Elements)
      # the card's own number is in the same column; its Apply button is the nearest one below it, not the first
      # button in the column, because every card in that column shares the same x
      $cB = @($elsB | Where-Object { $_.Name -eq $n -and $_.W -le 24 -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 40 }) | Select-Object -First 1
      if (-not $cB) { Beat ('  card ' + $n + ': the card number is not in this dump at scroll ' + $pct + '%'); break }
      $numNode = $cB
      $bB = @($elsB | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and $_.Y -gt $cB.Y -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 }) | Sort-Object Y | Select-Object -First 1
      if (-not $bB) { Beat ('  card ' + $n + ': no Apply button below its number at scroll ' + $pct + '%'); break }
      $btn = $bB
      if ($btn.Y -ge $top -and ($btn.Y + $btn.H) -le $bottom) { break }
      if ($pct -ge 100) { break }
      # the button is not wholly inside the window at this scroll. Move the page and take another dump: a position
      # read before a scroll is not the position at the scroll that gets clicked, and this is the pair of readings
      # that used to disagree (546 inside, 1112 outside) with the click going to the outside one.
      $pct = [math]::Min(100, $pct + 4)
      if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $pct) } catch { } }
      Start-Sleep -Seconds 1
    }
    if (-not $btn -or $btn.Y -lt $top -or ($btn.Y + $btn.H) -gt $bottom) {
      Beat ('  card ' + $n + ': its Apply button is at ' + $(if ($btn) { $btn.X.ToString() + ',' + $btn.Y.ToString() + ' ' + $btn.W.ToString() + 'x' + $btn.H.ToString() } else { 'no position' }) + ' at scroll ' + $pct + '%, which is not wholly inside the window (' + $left + ',' + $top + ' to ' + $right + ',' + $bottom + '); nothing was clicked and this card is NOT TESTED')
      $script:notTested += @($n)
      continue
    }
    # this dump was taken at the scroll the click will happen at, so the button it names is the one clicked
    $navB = Nav-Box $elsB
    if (-not $navB) { $navB = [ordered]@{ count = 0; box = 'none exposed'; width = 0; height = 0; layout = 'unknown' } }
    $digB = Digits $elsB
    Shot ('theme-' + $n + '-before.png')
    $colB = Colours (Join-Path $OutDir ('theme-' + $n + '-before.png')) $left $top ($right - $left) ($bottom - $top)
    Beat ('  before [' + $n + ']: rail/nav box ' + $navB.box + ' (' + $navB.count + ' items, ' + $navB.layout + ') first labels: ' + $navB.labels)
    Beat ('  before [' + $n + ']: the most common colours on screen: ' + ($colB -join '; '))
    Beat ('  before [' + $n + ']: navigation on screen: ' + (Nav-Side $navB $left $top $right $bottom))
    if ($digB) { Beat ('  before [' + $n + ']: digit advance mean ' + $digB.mean_advance + ' px, sd ' + $digB.sd + ' over ' + $digB.samples + ' strings') }
    $pngB = Join-Path $OutDir ('theme-' + $n + '-before.png')
    $null = Contrast-Report $pngB (Box-Rect $navB) ('nav labels, before, ' + $n)
    $null = Contrast-Report $pngB (Body-Rect $n $btn) ('body text, before, ' + $n)
    $null = Contrast-Report $pngB (Button-Rect $btn) ('the Apply button frame, before, ' + $n)
    $null = Contrast-Report $pngB (Button-Label-Rect $btn) ('the Apply button label, before, ' + $n)
    # ---- the keyboard, on its own, before any mouse is used on this card
    $keyState = Keyboard-Apply $n $btn $colx
    Beat ('  card ' + $n + ': KEYBOARD: ' + $keyState)
    $script:keyStates[$n] = $keyState
    # ---- the click, and where it is
    # what the page says above this button, so the click can be attributed from evidence and not from the loop index
    $above = @($elsB | Where-Object { $_.Type -match 'Text|Label' -and $_.Name.Trim() -ne '' -and [math]::Abs(($_.X + [int]($_.W / 2)) - ($btn.X + [int]($btn.W / 2))) -le 200 -and $_.Y -lt $btn.Y -and $_.Y -ge ($btn.Y - 620) } | Sort-Object Y -Descending | Select-Object -First 6)
    Beat ('  card ' + $n + ': the lines above the button being clicked: ' + (($above | ForEach-Object { '[' + $_.Name + ']' }) -join ' '))
    $ax = $btn.X + [int]($btn.W / 2); $ay = $btn.Y + [int]($btn.H / 2)
    $inside = ($ax -ge $left -and $ax -le $right -and $ay -ge $top -and $ay -le $bottom)
    Beat ('  card ' + $n + ': clicking Apply at ' + $ax + ',' + $ay + ' (button ' + $btn.W + 'x' + $btn.H + ' at ' + $btn.X + ',' + $btn.Y + ', column ' + $colx + ', scroll ' + $pct + '%)')
    Beat ('  card ' + $n + ': the click point is inside the app window (' + $left + ',' + $top + ' to ' + $right + ',' + $bottom + '): ' + $inside + '; inside the button rectangle: ' + ($ax -ge $btn.X -and $ax -le ($btn.X + $btn.W) -and $ay -ge $btn.Y -and $ay -le ($btn.Y + $btn.H)))
    if (-not $inside) {
      Beat ('  card ' + $n + ': the click point is outside the app window, so nothing was clicked for it; this card is NOT TESTED')
      $script:notTested += @($n)
      continue
    }
    if ($keyState -like 'APPLIED*') {
      Beat ('  card ' + $n + ': CLICK: NOT ATTEMPTED (the keyboard applied this card first, so no click was made)')
      $script:clickStates[$n] = 'NOT ATTEMPTED (keyboard applied it first)'
    } else {
      [DS]::Click($ax, $ay)
      $script:clickStates[$n] = 'ATTEMPTED'
      Start-Sleep -Seconds 4
    }
    Shot ('theme-' + $n + '-after.png')
    $elsA = @(Get-Elements)
    $navA = Nav-Box $elsA
    if (-not $navA) { $navA = [ordered]@{ count = 0; box = 'none exposed'; width = 0; height = 0; layout = 'unknown' } }
    $digA = Digits $elsA
    $colA = Colours (Join-Path $OutDir ('theme-' + $n + '-after.png')) $left $top ($right - $left) ($bottom - $top)
    Beat ('  after [' + $n + ']: rail/nav box ' + $navA.box + ' (' + $navA.count + ' items, ' + $navA.layout + ') first labels: ' + $navA.labels)
    Beat ('  after [' + $n + ']: the most common colours on screen: ' + ($colA -join '; '))
    Beat ('  after [' + $n + ']: navigation on screen: ' + (Nav-Side $navA $left $top $right $bottom))
    $pngA = Join-Path $OutDir ('theme-' + $n + '-after.png')
    # the button is located again in the after dump: applying a skin can move it, and a rectangle taken before the
    # apply can end up over something else entirely, which is how the Midnight Terminal reading landed on its nav bar
    $btnA = $null
    $cA = @($elsA | Where-Object { $_.Name -eq $n -and $_.W -le 24 -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 40 }) | Select-Object -First 1
    if ($cA) {
      $candA = @($elsA | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and $_.Y -gt $cA.Y -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 }) | Sort-Object Y | Select-Object -First 1
      # a button clipped by the window edge is not read: half a button is not the button
      if ($candA -and $candA.Y -ge $top -and ($candA.Y + $candA.H) -le $bottom -and $candA.X -ge $left -and ($candA.X + $candA.W) -le $right) { $btnA = $candA }
      elseif ($candA) { Beat ('  the Apply button for card ' + $n + ' in the after dump is at ' + $candA.X + ',' + $candA.Y + ' ' + $candA.W + 'x' + $candA.H + ', which is not wholly inside the window (' + $left + ',' + $top + ' to ' + $right + ',' + $bottom + '), so it is not read there') }
    }
    $null = Contrast-Report $pngA (Box-Rect $navA) ('nav labels, after, ' + $n)
    $null = Contrast-Report $pngA (Body-Rect $n $btn) ('body text, after, ' + $n)
    if ($btnA) {
      Beat ('  the Apply button in the after dump is at ' + $btnA.X + ',' + $btnA.Y + ' ' + $btnA.W + 'x' + $btnA.H + ' (it was at ' + $btn.X + ',' + $btn.Y + ' ' + $btn.W + 'x' + $btn.H + ' before the apply)')
      # a button has a label. If the label area holds no text colour at all, the rectangle is not a button and no
      # ratio is quoted from it - that is how a white card surface once produced a 1.05:1 "button" reading.
      $lab = Contrast-Report $pngA (Button-Label-Rect $btnA) ('the Apply button label, after, ' + $n)
      if ($lab) {
        $null = Contrast-Report $pngA (Button-Rect $btnA) ('the Apply button frame, after, ' + $n)
      } else {
        Beat ('  the rectangle at ' + $btnA.X + ',' + $btnA.Y + ' ' + $btnA.W + 'x' + $btnA.H + ' holds no text, so it is not the Apply button; no reading is given from it (NOT TESTED for that reading)')
      }
    } else {
      # applying a skin can move the page. Scroll the card back on screen and read its button in the skin that was
      # just applied, rather than reading a rectangle that now sits over something else or giving no number at all.
      $q = 0
      while ($q -le 100 -and -not $btnA) {
        if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, $q) } catch { } }
        Start-Sleep -Seconds 2
        $elsC = @(Get-Elements)
        $cC = @($elsC | Where-Object { $_.Name -eq $n -and $_.W -le 24 -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 40 }) | Select-Object -First 1
        $bs = @($elsC | Where-Object { $_.Type -match 'Button' -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 })
        Beat ('    scroll-back at ' + $q + '%: the card number is ' + $(if ($cC) { 'at ' + $cC.X + ',' + $cC.Y } else { 'not in the dump' }) + '; buttons in its column: ' + $(if ($bs.Count -gt 0) { (($bs | Select-Object -First 5 | ForEach-Object { '[' + $_.Name + '] ' + $_.X + ',' + $_.Y + ' ' + $_.W + 'x' + $_.H }) -join ' ') } else { 'none' }))
        if ($cC) {
          $bC = @($elsC | Where-Object { $_.Type -match 'Button' -and $_.Name -match '(?i)^\s*(apply|تطبيق)\s*$' -and $_.Y -gt $cC.Y -and [math]::Abs(($_.X + [int]($_.W / 2)) - $colx) -le 60 }) | Sort-Object Y | Select-Object -First 1
          if ($bC -and $bC.Y -ge $top -and ($bC.Y + $bC.H) -le $bottom) {
            $btnA = $bC
            Beat ('  card ' + $n + ' was scrolled back to ' + $q + '% after the apply; its Apply button is at ' + $bC.X + ',' + $bC.Y + ' ' + $bC.W + 'x' + $bC.H)
          }
        }
        $q = $q + 10
      }
      if ($btnA) {
        Shot ('theme-' + $n + '-button.png')
        $pngC = Join-Path $OutDir ('theme-' + $n + '-button.png')
        # the same label guard as the after-dump path: a rectangle with no text in its label area is not a button
        $labC = Contrast-Report $pngC (Button-Label-Rect $btnA) ('the Apply button label, in the applied skin, ' + $n)
        if ($labC) {
          $null = Contrast-Report $pngC (Button-Rect $btnA) ('the Apply button frame, in the applied skin, ' + $n)
        } else {
          Beat ('  the rectangle at ' + $btnA.X + ',' + $btnA.Y + ' ' + $btnA.W + 'x' + $btnA.H + ' in the applied skin holds no text, so it is not the Apply button; no reading is given from it (NOT TESTED for that reading)')
        }
      } else {
        # after a skin is applied the Skin Library re-renders and the card number nodes stop being exposed, so the
        # card cannot be found again. This is reported as what the page does: no other button is substituted for this
        # card's own, because a reading of a button I cannot tie to the card would be a guess dressed as a measurement.
        Beat ('  NOT TESTED: the card could not be found again after the apply - its number node is not exposed in any dump from 0% to 100% - so its Apply button is not read in the applied skin, and no other button is substituted for it')
      }
    }
    if ($digA) { Beat ('  after [' + $n + ']: digit advance mean ' + $digA.mean_advance + ' px, sd ' + $digA.sd + ' over ' + $digA.samples + ' strings') }
    # ---- the app's own line, and the skin's own stylesheet
    $idLine = ''; $lines = @()
    if (Test-Path $appLog) {
      $now3 = (Get-Item $appLog).Length
      if ($now3 -gt $prev) {
        $fs2 = [System.IO.File]::Open($appLog, 'Open', 'Read', 'ReadWrite'); $fs2.Position = $prev
        $sr2 = New-Object System.IO.StreamReader($fs2); $add2 = $sr2.ReadToEnd(); $sr2.Close(); $fs2.Close()
        $lines = @($add2 -split "`r?`n" | Where-Object { $_.Trim() -ne '' -and $_ -match '(?i)skin|notification' })
        if ($lines.Count -eq 0) { Beat '    the app log did not mention a skin after this click' }
        foreach ($l in $lines) { Beat ('    added: ' + $l) }
        $prev = $now3
      } else { Beat '    the app log did not change after this click' }
    }
    $idLine = @($lines | Where-Object { $_ -match '(?i)application skin applied:\s*(\S+)' }) | Select-Object -First 1
    $skinId = ''
    if ($idLine -and $idLine -match '(?i)application skin applied:\s*(\S+)') { $skinId = $Matches[1] }
    Beat ('  the skin id the app named: [' + $skinId + ']')
    # attribution from evidence: the card's own title, against the skin the app says it applied
    # the card's own title sits on the same row as its own number node, so the candidates are taken from that row only.
    # anything else in the column belongs to a neighbouring card, which is what made card 12 read "Keep this ...".
    $row = @()
    if ($numNode) {
      $row = @($elsB | Where-Object { $_.Type -match 'Text|Label' -and $_.Name.Trim() -ne '' -and [math]::Abs($_.Y - $numNode.Y) -le 10 -and [math]::Abs($_.X - $numNode.X) -le 120 })
    }
    if ($row.Count -gt 0) { $cardLines = $row }
    $cands = @()
    foreach ($t in $cardLines) {
      $nm = $t.Name.Trim()
      if ($nm -eq '') { continue }
      if ($nm -match '(\.\.\.|\u2026)') { continue }
      if ($nm -notmatch '[A-Za-z]') { continue }
      if ($nm -match '^(?i)(apply|preview|keep this skin|revert|tested here|tested on windows|implemented|built verified|visually verified.*|captured views.*|none .*|ryxo .*|settings|dashboard|desktop|files|screens|themes|skins|studio|system info|about|launcher|profiles|components|automation|mod forge|gaming center|clipboard center|widget studio|window chrome|icon studio|theme engine|theme studio|visual studio|ai assistant|integration manager|recovery & backup|start x)$') { continue }
      if ($nm -match '^[0-9]+$') { continue }
      if ($nm -match '^[A-Za-z][A-Za-z0-9 &.\-]{2,40}$') { $cands += $nm }
      if ($cands.Count -ge 4) { break }
    }
    $title = ''
    if ($cands.Count -gt 0) { $title = $cands[0] }
    $slugs = @($cands | ForEach-Object { ($_.ToLower() -replace '[^a-z0-9]+', '-').Trim('-') } | Where-Object { $_ -ne '' })
    $expect = ''
    if ($slugs.Count -gt 0) { $expect = $slugs[0] }
    $hit = @($slugs | Where-Object { $_ -eq $skinId })
    # say which path applied it: a click and a keypress are different tests and the line must not claim a click that never happened
    $by = 'the keyboard'
    if ($keyState -notlike 'APPLIED*') { $by = 'the click' }
    if ($skinId -ne '' -and $slugs.Count -gt 0) {
      $verdict = 'MISMATCH - ' + $by + ' applied a skin that is not one of the names on this card''s title row'
      if ($hit.Count -gt 0) { $verdict = 'MATCH' }
      Beat ('  ATTRIBUTION: card ' + $n + ' titles read from its title row [' + ($cands -join ' | ') + '], the app applied ' + $skinId + ': ' + $verdict)
    if (-not $script:rawDone) { $script:rawDone = $true; Dump-RawTree ('after-apply-' + $n) }
    } elseif ($skinId -eq '') {
      Beat ('  ATTRIBUTION: card ' + $n + ' [' + $title + '] no applied line after the keyboard and no applied line after any click, so nothing was applied')
    } else {
      # an English title was not on screen for this card, so the id cannot be matched by name. This is a harness limit
      # and it is reported as one: it is never turned into a mismatch against the product.
      $saw = ''
      if ($cardLines.Count -gt 0) { $saw = (($cardLines | ForEach-Object { $_.Name.Trim() } | Select-Object -First 4) -join ' | ') }
      Beat ('  ATTRIBUTION: card ' + $n + ' NOT READ - no English title was on screen for this card at this scroll, so the applied id [' + $skinId + '] cannot be matched to it by name; the text on its title row was [' + $saw + ']')
    }
    if ($skinId) { foreach ($l in (Skin-Css $jar $skinId $OutDir)) { Beat $l } }
    if ($skinId -ne '') { $applied[$n] = 1 } else { $script:notTested += @($n) }
    $rec = [ordered]@{
      card = $n; skin_id = $skinId; card_title = $title; card_titles_read = $cands; attribution = $(if ($skinId -eq '') { 'nothing applied' } elseif ($hit.Count -gt 0) { 'match' } elseif ($slugs.Count -gt 0) { 'mismatch' } else { 'title not read' }); applied_line = $idLine
      click = [ordered]@{ x = $ax; y = $ay; inside_window = $inside; button = ("" + $btn.X + "," + $btn.Y + " " + $btn.W + "x" + $btn.H); scroll_percent = $pct }
      before = [ordered]@{ nav = $navB; nav_side = (Nav-Side $navB $left $top $right $bottom); colours = $colB; digits = $digB; screenshot = ('theme-' + $n + '-before.png') }
      after = [ordered]@{ nav = $navA; nav_side = (Nav-Side $navA $left $top $right $bottom); colours = $colA; digits = $digA; screenshot = ('theme-' + $n + '-after.png') }
      card_lines = @($cardLines | ForEach-Object { $_.Name })
      log_lines = $lines
    }
    $rec | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir ('theme-behaviour-' + $n + '.json')) -Encoding utf8
  }
  Beat ('  cards applied: ' + $applied.Count + ' of ' + $want.Count + ' (' + (($applied.Keys | Sort-Object) -join ', ') + '); this counts the applied lines the app wrote, not the clicks')
  if ($script:notTested.Count -gt 0) { Beat ('  cards NOT TESTED, nothing was applied for them: ' + ((@($script:notTested | Select-Object -Unique) | Sort-Object) -join ', ')) }
  Beat '  the three states, per card, kept apart:'
  foreach ($k in ($want | Sort-Object)) {
    $ks = $(if ($script:keyStates.ContainsKey($k)) { $script:keyStates[$k] } else { 'NOT ATTEMPTED (the card never came up with an Apply button in the window)' })
    $cs = $(if ($script:clickStates.ContainsKey($k)) { $script:clickStates[$k] } else { 'NOT ATTEMPTED' })
    Beat ('    card ' + $k + ': keyboard ' + $ks + ' | click ' + $cs)
  }
  if ($pg) { try { $pg.Pat.SetScrollPercent([System.Windows.Automation.ScrollPattern]::NoScroll, 0) } catch { }; Start-Sleep -Seconds 1 }
} else { Beat '  no cards were named, so nothing was applied in this run' }

Beat 'K8: what the app itself logged about skins and captures'
if (Test-Path $appLog) {
  $hits = @(Select-String -Path $appLog -Pattern '(?i)skin|capture|preview|manifest' -ErrorAction SilentlyContinue)
  Beat ('  app log lines matching skin, capture, preview or manifest: ' + $hits.Count)
  foreach ($l in ($hits | Select-Object -Last 60)) { Beat ('    ' + $l.Line) }
  $dst = Join-Path $OutDir ('ryxo-app-log-' + $Edition + '.txt')
  Copy-Item $appLog $dst -Force
  Beat ('  the whole app log, ' + @(Get-Content $appLog).Count + ' lines, copied to ' + $dst)
} else { Beat '  there is no app log' }

Beat 'K9: done; the app left running for the screenshot, the machine put back'
foreach ($pp in (App-Pids)) { & taskkill /f /pid $pp 2>&1 | ForEach-Object { Beat ('  taskkill the app: ' + [string]$_) } }
Beat ('  app processes left: ' + (App-Pids).Count)
Beat 'done'
