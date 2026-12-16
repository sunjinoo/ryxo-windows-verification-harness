# What a PERSON sees at the mode menu, read off the console rather than off the tool's output.
# The packaging side can read InstallModesTool's stdout all day; that proves the tool, not the screen. This starts the
# installer in its own console, types 1 at the main menu, and photographs the desktop before and after, so the sizes in
# the brackets, the [default] mark and whether the Custom range wraps are decided by pixels.
param(
  [string]$Root = (Join-Path $env:RUNNER_TEMP 'pkg'),
  [string]$OutDir = ''
)
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if (-not $OutDir) { $OutDir = Join-Path $env:RUNNER_TEMP 'shots' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$rec = Join-Path $OutDir 'menu-console-record.txt'
function Say([string]$m) {
  $l = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content $rec $l
  Write-Host $l
}
function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir ($name + '.png')
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Say ('screenshot: ' + (Split-Path $p -Leaf) + ' (' + (Get-Item $p).Length + ' bytes)')
}
$setup = Get-ChildItem -Path $Root -Recurse -Filter 'Setup.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $setup) { Say 'HARNESS FAULT: no Setup.cmd under the package root'; exit 1 }
Say ('the installer under test: ' + $setup.FullName)
$ver = @(Get-Content $setup.FullName | Select-String -Pattern 'Ryxo .* - install' | Select-Object -First 1)
Say ('its own title line: ' + $ver)
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c "' + $setup.FullName + '"') -WorkingDirectory $setup.DirectoryName -PassThru -WindowStyle Normal
Start-Sleep -Seconds 6
Shot 'menu-console-main'
Say 'the main menu should be on screen; typing 1 for Install'
try { [System.Windows.Forms.SendKeys]::SendWait('1{ENTER}') } catch { Say ('the 1 could not be sent: ' + $_.Exception.Message) }
Start-Sleep -Seconds 5
Shot 'menu-console-modes-1'
Say 'second picture of the same menu, eight seconds later, so a wrap or a redraw is visible'
Start-Sleep -Seconds 8
Shot 'menu-console-modes-2'
Say ('the installer is still running: ' + (-not $p.HasExited))
$java = Join-Path $setup.DirectoryName 'runtime\bin\java.exe'
$jar = Join-Path $setup.DirectoryName 'lib\ryxo.jar'
if ((Test-Path $java) -and (Test-Path $jar)) {
  $mo = Join-Path $OutDir 'menu-console-tool.txt'
  $me = Join-Path $OutDir 'menu-console-tool-err.txt'
  $mt = Start-Process -FilePath $java -ArgumentList ('-cp "' + $jar + '" com.dsx.pkg.InstallModesTool "' + $setup.DirectoryName + '"') -RedirectStandardOutput $mo -RedirectStandardError $me -PassThru -WindowStyle Hidden -Wait
  Say ('the size tool exited ' + $mt.ExitCode + '; its lines follow, for comparison with the picture')
  foreach ($l in @(Get-Content $mo -ErrorAction SilentlyContinue)) { Say ('  tool: ' + $l) }
  foreach ($l in @(Get-Content $me -ErrorAction SilentlyContinue)) { Say ('  tool err: ' + $l) }
}
try { $p.Kill() } catch { }

# OPTION 3: "Check what this folder carries and what is installed". It very likely reads the sizes the way the menu
# does, so its output splits the fault in two: sizes here mean the read works and only the menu's echo is wrong; no
# sizes here mean the read itself is broken. Piped so everything it prints is kept, and driven 1 (Install) -> 0 (Back)
# -> 3 (Check) to reach it from the main menu.
$chkOut = Join-Path $OutDir 'menu-option3-out.txt'
$chkErr = Join-Path $OutDir 'menu-option3-err.txt'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $env:ComSpec
$psi.Arguments = '/c ""' + $setup.FullName + '" > "' + $chkOut + '" 2> "' + $chkErr + '""'
$psi.WorkingDirectory = $setup.DirectoryName
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.CreateNoWindow = $true
$q = New-Object System.Diagnostics.Process
$q.StartInfo = $psi
[void]$q.Start()
Say 'option 3: started the installer piped; typing 1 at the main menu, 0 to go back, then 3 for Check'
Start-Sleep -Seconds 6
try { $q.StandardInput.Write("1`r`n"); $q.StandardInput.Flush() } catch { Say ('  the 1 could not be written: ' + $_.Exception.Message) }
Start-Sleep -Seconds 3
try { $q.StandardInput.Write("0`r`n"); $q.StandardInput.Flush() } catch { }
Start-Sleep -Seconds 3
try { $q.StandardInput.Write("3`r`n"); $q.StandardInput.Flush() } catch { }
$chkDone = $q.WaitForExit(90000)
Say ('option 3: finished: ' + $chkDone + '; exit code ' + $(if ($chkDone) { $q.ExitCode } else { 'none' }))
$chkLines = @(Get-Content $chkOut -ErrorAction SilentlyContinue)
Say ('option 3: everything it printed, ' + $chkLines.Count + ' line(s):')
foreach ($l in $chkLines) { Say ('  option3: ' + $l) }
foreach ($l in @(Get-Content $chkErr -ErrorAction SilentlyContinue | Select-Object -First 5)) { Say ('  option3 err: ' + $l) }
if (-not $chkDone) { try { $q.Kill() } catch { } }
# THE INSTALLER'S OWN LOG. Its diagnostics - the tool's exit code, the byte size of the file the menu reads, the
# findstr match counts - are written there and nowhere else the harness can see. Copied out, or said to be absent.
$setupLog = Join-Path $env:TEMP 'ryxo-setup.log'
if (Test-Path $setupLog) {
  $dest = Join-Path $OutDir 'menu-console-setup-log.txt'
  Copy-Item $setupLog $dest -Force
  Say ('the installer''s own log, copied out (' + (Get-Item $dest).Length + ' bytes), last 60 lines:')
  foreach ($l in @(Get-Content $dest -ErrorAction SilentlyContinue | Select-Object -Last 60)) { Say ('  setup-log: ' + $l) }
} else {
  Say ('no installer log was written to ' + $setupLog + ' - that absence is itself an answer')
}
Say 'done'
