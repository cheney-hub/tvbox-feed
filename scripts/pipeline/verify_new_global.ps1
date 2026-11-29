param(
  [int]$MaxNew = 1000,
  [string]$CheckTsv = 'sources\global_stream_check_new.tsv',
  [string]$ProbeDir = 'sources\global_probe_new',
  [switch]$RecheckPending
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pipeline = "$root\scripts\pipeline"

$newPath = "$root\sources\global_new_final.json"
$parsed = Get-Content $newPath -Raw -Encoding UTF8 | ConvertFrom-Json
$items = @($parsed.lives)
$inputRel = 'sources\global_new_final.json'
$probeCount = $items.Count
if ($MaxNew -gt 0 -and $items.Count -gt $MaxNew) {
  $limited = [ordered]@{ name = 'global candidates (limited)'; lives = @($items | Select-Object -First $MaxNew) }
  [System.IO.File]::WriteAllText("$root\sources\global_new_limited.json", ($limited | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
  $inputRel = 'sources\global_new_limited.json'
  $probeCount = $MaxNew
}
"new global candidates: $($items.Count) (probing: $probeCount)"

function Add-Url([string]$Name, [string]$Url) {
  if ($seen.ContainsKey($Url)) { return $false }
  $seen[$Url] = $true
  [void]$merged.Add([pscustomobject]@{ name = $Name; type = 0; url = $Url })
  return $true
}
function Merge-Verified([string]$Path) {
  if (-not (Test-Path $Path)) { return 0 }
  $fresh = Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json
  $added = 0
  foreach ($l in @($fresh.lives)) {
    if (Add-Url ([string]$l.name) ([string]$l.url)) { $added++ }
  }
  return $added
}
function Merge-RecoveredTsv([string]$Path) {
  if (-not (Test-Path $Path)) { return 0 }
  $added = 0
  foreach ($line in (Get-Content $Path -Encoding UTF8)) {
    $p = $line -split "`t", 3
    if ($p.Count -lt 3) { continue }
    if (Add-Url $p[1] $p[2]) { $added++ }
  }
  return $added
}

if ($items.Count -gt 0) {
  & powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\check_live_streams.ps1" `
    -InputJson $inputRel `
    -VerifiedJson 'sources\global_verified_new.json' `
    -CheckTsv $CheckTsv `
    -ReportFile 'reports\verify_global_new_result.txt' `
    -ProbeDir $ProbeDir
  if ($LASTEXITCODE -ne 0) { throw "check_live_streams failed: $LASTEXITCODE" }

  $old = Get-Content "$root\sources\global_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
  $seen = @{}
  $merged = New-Object System.Collections.ArrayList
  foreach ($l in @($old.lives)) {
    $u = [string]$l.url
    if ($seen.ContainsKey($u)) { continue }
    $seen[$u] = $true
    [void]$merged.Add([pscustomobject]@{ name = [string]$l.name; type = 0; url = $u })
  }
  $added = Merge-Verified "$root\sources\global_verified_new.json"
  "newly verified and merged: $added"
} else {
  $old = Get-Content "$root\sources\global_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
  $seen = @{}
  $merged = New-Object System.Collections.ArrayList
  foreach ($l in @($old.lives)) {
    $u = [string]$l.url
    if ($seen.ContainsKey($u)) { continue }
    $seen[$u] = $true
    [void]$merged.Add([pscustomobject]@{ name = [string]$l.name; type = 0; url = $u })
  }
  "no new global candidates"
}

if ($RecheckPending) {
  & powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\recheck_global_pending.ps1"
  if ($LASTEXITCODE -ne 0) { throw "recheck_global_pending failed: $LASTEXITCODE" }
  $addedPending = Merge-RecoveredTsv "$root\sources\global_pending_recovered.tsv"
  "recovered and merged: $addedPending"
}

$out = [ordered]@{ name = 'verified global live streams'; lives = $merged.ToArray(); sites = @() }
[System.IO.File]::WriteAllText("$root\sources\global_verified.json", ($out | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))

Remove-Item "$root\sources\global_probe_new" -Recurse -Force -ErrorAction SilentlyContinue
