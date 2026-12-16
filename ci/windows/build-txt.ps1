# The BUILD.txt contract, settled with the packager on 16 December.
#
# Every package carries a BUILD.txt in its root, four lines:
#   commit=<40-character sha>[ dirty]
#   built=<UTC ISO-8601, seconds>
#   version=<the package version, e.g. 2.0.0-infinity.112>
#   edition=<lite|max|infinity>
#
# Read by key, never by line order. The commit line's first whitespace-separated token is the sha; a trailing "dirty"
# means the tree was not clean when the package was built, which is a different claim from a clean sha and must never
# be flattened into one. A package cut before the file existed has no BUILD.txt at all: that is "unknown", not a pass.
function Read-BuildTxt([string]$Path) {
  $out = [ordered]@{ present = $false; commit = ''; dirty = $false; built = ''; version = ''; edition = '' }
  if (-not $Path -or -not (Test-Path $Path)) { return $out }
  foreach ($line in @(Get-Content $Path)) {
    if ($line -match '^([A-Za-z][A-Za-z0-9_]*)=(.*)$') {
      $k = $Matches[1].ToLower()
      $v = $Matches[2].Trim()
      if ($k -eq 'commit') {
        $parts = @($v -split '\s+' | Where-Object { $_ -ne '' })
        if ($parts.Count -gt 0) { $out.commit = $parts[0] }
        if ($parts.Count -gt 1 -and ($parts[1..($parts.Count - 1)] -contains 'dirty')) { $out.dirty = $true }
      } elseif ($out.Contains($k)) {
        $out[$k] = $v
      }
    }
  }
  $out.present = (($out.commit -ne '') -and ($out.version -ne ''))
  return $out
}

function Format-BuildTxt($b) {
  if (-not $b.present) { return 'BUILD unknown: this package carries no BUILD.txt' }
  return ('BUILD commit=' + $b.commit + ' dirty=' + ([string]$b.dirty).ToLower() + ' built=' + $b.built + ' version=' + $b.version + ' edition=' + $b.edition)
}
