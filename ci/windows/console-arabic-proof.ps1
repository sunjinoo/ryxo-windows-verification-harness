<#
Does this Windows console show Arabic, and does the bytes-versus-pixels question have one answer or two?

The installer's interactive path is a console menu, so the language of what a person reads there matters. A console
that receives correct UTF-8 bytes and draws boxes or question marks is the case that makes translating it worse than
leaving it in English, and that cannot be decided by reading the code: it has to be measured.

Two measurements, because they answer different questions:
  1. the bytes. cmd with the code page set to 65001 is given the sentence and its output is read back byte by byte and
     as code points. If the code points come back as the sentence, the bytes are right.
  2. the pixels. A console window is opened with the same sentence, brought to the front and captured. Bytes can be
     right while the screen is wrong, and it is the screen a person reads.

The sentence is the installer's own refusal, carried as UTF-8 base64 so this file stays ASCII and nothing in it can be
mangled by an editor or a code page on the way in.
#>
param(
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots')
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$hb = Join-Path $OutDir 'heartbeat-consolearabic.txt'
function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $hb -Value $line
  Write-Host $line
}

$b64 = '2KrYudiw2LEg2KrYrdiv2YrYqyDYsdmK2YPYs9mIOiDYp9mE2YXYrNmE2K8g2YLZitivINin2YTYp9iz2KrYrtiv2KfZhSDZhdmGINio2LHZhtin2YXYrCDZiti52YXZhCDZhdmG2YcuCtin2YTZhdis2YTYrzogQzpcVXNlcnNcbmFtZVxBcHBEYXRhXExvY2FsXFJ5eG8K2KPYutmE2YIg2LHZitmD2LPZiCDZiNmD2YQg2YXYpyDYtNi62YTZh9iMINir2YUg2LTYutmEINmH2LDYpyDYp9mE2YXYq9io2Kog2YXYsdipINij2K7YsdmJLiDZhNmFINmK2KrZhSDYqtir2KjZitiqINij2Yog2LTZitihLiAo2LHZhdiyINin2YTYrtix2YjYrCAxMCk='
$text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
Beat ('the sentence, as code points: ' + ((\(($text -split "`n")[0]).ToCharArray() | ForEach-Object { 'U+' + ([int]$_).ToString('X4') }) -join ' '))

# 1. the bytes, through cmd with the code page set
$tmp = Join-Path $env:RUNNER_TEMP 'arabic-console.txt'
$line = ($text -split "`n")[0]
$full = 'chcp 65001 >nul & echo ' + $line
& cmd.exe /c $full > $tmp 2>&1
$bytes = [IO.File]::ReadAllBytes($tmp)
Beat ('bytes back: ' + $bytes.Length)
$back = [Text.Encoding]::UTF8.GetString($bytes).Trim()
Beat ('read back as UTF-8: ' + $back)
Beat ('the bytes round-trip: ' + ($back -eq $line.Trim()))
$cps = ($back.ToCharArray() | ForEach-Object { 'U+' + ([int]$_).ToString('X4') }) -join ' '
Beat ('code points back: ' + $cps)

# 2. the pixels: a console window with the whole sentence, captured
$script = Join-Path $env:RUNNER_TEMP 'show-arabic.cmd'
$lines = @('@echo off', 'chcp 65001 >nul')
foreach ($l in ($text -split "`n")) { $lines += ('echo ' + $l) }
$lines += 'echo.'
$lines += 'echo chcp is 65001; the font is the console default.'
$lines += 'timeout /t 25 >nul'
Set-Content -Path $script -Value $lines -Encoding utf8
$p = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', $script) -PassThru
Start-Sleep -Seconds 6
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
$shot = Join-Path $OutDir 'console-arabic.png'
$bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
Beat ('captured ' + $shot + ' (' + (Get-Item $shot).Length + ' bytes); the console window is in it')
if (-not $p.HasExited) { & taskkill /f /pid $p.Id 2>&1 | Out-Null }
Beat 'CONSOLE ARABIC: the bytes and the capture are in the artifact; read the code points first, then look at the picture'
