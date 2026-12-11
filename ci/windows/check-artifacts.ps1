<#
What this job was supposed to produce, against what it actually produced.

A job that passes and writes nothing is a green tick over nothing, so this runs even when an earlier step failed and
turns the run red when a declared piece of evidence is missing. For a job with no declaration here it prints every file
in the evidence folder with its size and warns instead of failing, so adding a job never silently gains a gate it cannot
meet and never silently escapes one.
#>
param(
  [string]$Job = '',
  [string]$Edition = 'lite',
  [string]$Dir = ''
)
$ErrorActionPreference = 'Continue'
$expected = @{
  'replace'    = @('replace-record-*.txt', 'replace-manifest-old.txt', 'replace-manifest-new.txt', 'replace-userdata-before.txt', 'replace-userdata-after.txt', 'replace-old-running.png', 'replace-new-running.png', 'ryxo-replace-*.log', 'heartbeat-replace-*.txt')
  'signintray' = @('signintray-record-*.txt', 'st-settings-page.png', 'st-after-click-1.png', 'st-after-click-2.png', 'st-after-click-3.png', 'st-before-close.png', 'st-after-close.png', 'st-tray-after-close.png', 'heartbeat-signintray-*.txt')
  'themekeys'  = @('theme-*-after.png', 'heartbeat-*.txt')
  'publishedreplace' = @('published-replace-*.txt', 'replace-pub-*.png', 'replace-pub-*.log', 'replace-*-install-*-out.txt', 'heartbeat-published-replace-*.txt')
  'published'  = @('published-record-*.txt', 'published-*-running.png', 'published-*.log', 'published-install-*-out.txt', 'published-uninstall-*-out.txt', 'published-motw-install-*-out.txt', 'heartbeat-published-*.txt')
}
'job: ' + $Job + ', edition: ' + $Edition + ', evidence folder: ' + $Dir
if (-not $Dir -or -not (Test-Path $Dir)) {
  if ($expected.ContainsKey($Job)) { throw ('the evidence folder ' + $Dir + ' does not exist, so the ' + $Job + ' job produced nothing') }
  'this job declares no evidence of its own and there is no evidence folder; nothing to check'
  exit 0
}
$files = @(Get-ChildItem $Dir -Recurse -File | Sort-Object FullName)
'files in the evidence folder: ' + $files.Count
foreach ($f in $files) { '  ' + $f.Name + ' ' + $f.Length + ' bytes' }
if (-not $expected.ContainsKey($Job)) {
  'this job declares no expected evidence here, so the list above is a reading and not a check'
  exit 0
}
$missing = @()
'what the ' + $Job + ' job was expected to produce:'
foreach ($p in $expected[$Job]) {
  $n = @($files | Where-Object { $_.Name -like $p }).Count
  '  ' + $p + ': ' + $n + ' file(s)'
  if ($n -eq 0) { $missing = $missing + $p }
}
if ($missing.Count -gt 0) {
  throw ('the ' + $Job + ' job is missing ' + $missing.Count + ' piece(s) of its own evidence (' + ($missing -join ', ') + '), so this run does not count as a run whatever the steps exited with')
}
'the ' + $Job + ' job produced every piece of evidence it declares'
