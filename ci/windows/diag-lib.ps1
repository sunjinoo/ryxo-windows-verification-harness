# Shared helpers for the two diagnostics: window enumeration with titles, dialog text, screenshots, heartbeats.
# Nothing here touches the app's files; it only observes.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class DW {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc p, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out uint p);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  static string Line(IntPtr h) {
    var t = new StringBuilder(512); GetWindowText(h, t, 512);
    var c = new StringBuilder(256); GetClassName(h, c, 256);
    RECT r; GetWindowRect(h, out r);
    uint pid; GetWindowThreadProcessId(h, out pid);
    return string.Format("{0:x}|{1}|{2}|vis={3}|min={4}|rect={5},{6},{7},{8}|pid={9}",
      h.ToInt64(), t.ToString(), c.ToString(), IsWindowVisible(h), IsIconic(h), r.L, r.T, r.R, r.B, pid);
  }
  // Every top-level window that has a title or is visible: a security prompt shows up here by title and class.
  public static string[] Top() {
    var res = new List<string>();
    EnumWindows((h, l) => {
      var t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.Length > 0 || IsWindowVisible(h)) res.Add(Line(h));
      return true; }, IntPtr.Zero);
    return res.ToArray();
  }
  // Only the windows that are visible, with a title: what a person would see on the desktop.
  public static string[] VisibleTitled() {
    var res = new List<string>();
    EnumWindows((h, l) => {
      var t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.Length > 0 && IsWindowVisible(h)) res.Add(Line(h));
      return true; }, IntPtr.Zero);
    return res.ToArray();
  }
  // The text inside a dialog: static labels and button captions, which is where a prompt says what it wants.
  public static string[] Children(IntPtr parent) {
    var res = new List<string>();
    EnumChildWindows(parent, (h, l) => {
      var c = new StringBuilder(256); GetClassName(h, c, 256);
      var t = new StringBuilder(2048); GetWindowText(h, t, 2048);
      res.Add(c.ToString() + " :: " + t.ToString());
      return true; }, parent);
    return res.ToArray();
  }
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static void Close(IntPtr h) { PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
  public static IntPtr[] DialogHandles() {
    var res = new List<IntPtr>();
    EnumWindows((h, l) => {
      var c = new StringBuilder(256); GetClassName(h, c, 256);
      if (c.ToString() == "#32770") res.Add(h);
      return true; }, IntPtr.Zero);
    return res.ToArray();
  }
}
"@

function Now { (Get-Date).ToString('HH:mm:ss.fff') }
function Say([string]$m) { Write-Host ("[{0}] {1}" -f (Now), $m) }

function Save-Screen([string]$OutDir, [string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try { $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size) } catch { Say "capture failed: $_" }
  $path = Join-Path $OutDir $name
  try { $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); Say "captured $path" } catch { Say "save failed: $_" }
  $g.Dispose(); $bmp.Dispose()
  return $path
}

# The visible windows, one per line, plus the text of any dialog that is up.
function Get-WindowReport {
  $out = New-Object System.Collections.Generic.List[string]
  $out.Add('visible top-level windows with a title:')
  foreach ($w in [DW]::VisibleTitled()) { $out.Add('  ' + $w) }
  $dlg = [DW]::DialogHandles()
  $out.Add("dialogs on screen (#32770): $($dlg.Count)")
  foreach ($h in $dlg) {
    $out.Add('  dialog handle ' + $h.ToString('x'))
    foreach ($c in [DW]::Children($h)) { $out.Add('    ' + $c) }
  }
  $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(java|javaw|wscript|cscript|cmd|powershell|pwsh|Ryxo)$' } | ForEach-Object { "$($_.ProcessName)#$($_.Id)" })
  $out.Add('processes of interest: ' + ($procs -join ', '))
  return $out.ToArray()
}

# Dismisses any dialog that is still up (the same as pressing its close box: it declines, it never approves), so the
# next stage is not taken on a desktop with a modal prompt sitting in front of it.
function Close-Dialogs([string]$why) {
  $closed = 0
  foreach ($h in [DW]::DialogHandles()) {
    $text = ([DW]::Children($h) | Where-Object { $_ -match 'Static :: ' }) -join ' | '
    Say "dismissing a dialog before $why [$text]"
    [DW]::Close($h)
    $closed++
  }
  Start-Sleep -Seconds 2
  return $closed
}

# The app's window, whatever its state. A #32770 box is never the app window.
function Get-RyxoWindow {
  $rows = @([DW]::Top() | Where-Object { $_ -cmatch '\|Ryxo ' -and $_ -notmatch '\|#32770\|' })
  if ($rows.Count -eq 0) { return $null }
  return $rows[0]
}

function Get-RyxoLogLines {
  $dirs = @((Join-Path $env:APPDATA 'Ryxo\logs'))
  $lines = @()
  foreach ($d in $dirs) {
    $f = Join-Path $d 'ryxo.log'
    if (Test-Path $f) { $lines += @(Get-Content $f) }
  }
  return $lines
}

function Get-LauncherLog([string]$Root) {
  $cands = @(
    (Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'),
    (Join-Path $Root 'data\logs\launcher.log'),
    (Join-Path $Root 'launcher.log')
  )
  $found = @()
  foreach ($c in $cands) { if (Test-Path $c) { $found += $c } }
  return $found
}
