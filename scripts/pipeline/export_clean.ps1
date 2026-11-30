param(
  [string]$Url = 'https://YOUR_HOST/live_clean_byline.txt'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out = "$root\output"
$dir = "$root\sources"
$utf8 = New-Object System.Text.UTF8Encoding($false)
. "$PSScriptRoot\live_groups.ps1"

$mediaTypeMap = @{}
$mediaTypeFile = "$dir\media_type.json"
if (Test-Path $mediaTypeFile) {
  $mt = Get-Content $mediaTypeFile -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($t in @($mt.items)) { $mediaTypeMap[[string]$t.url] = [string]$t.type }
}

$patterns = @()
foreach ($line in (Get-Content "$root\config\non_tv_patterns.tsv" -Encoding UTF8)) {
  $s = $line.Trim()
  if (-not $s -or $s.StartsWith('#')) { continue }
  $p = $s -split "`t", 2
  if ($p.Count -eq 2) { $patterns += $p[1].Trim() }
}
function Test-NonTv([string]$u) { foreach ($p in $patterns) { if ($u -match $p) { return $true } }; return $false }

$base = Get-Content "$out\tvbox_config_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$verified = Get-Content "$dir\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = New-Object System.Collections.ArrayList
$seen = @{}
foreach ($l in @($verified.lives)) {
  $u = [string]$l.url
  if ($seen.ContainsKey($u) -or (Test-NonTv $u)) { continue }
  $seen[$u] = $true
  [void]$lives.Add([pscustomobject][ordered]@{ name = [string]$l.name; type = 0; url = $u })
}
$rec = "$dir\recheck_recovered.tsv"
if (Test-Path $rec) {
  foreach ($line in (Get-Content $rec -Encoding UTF8)) {
    $p = $line -split "`t", 3
    if ($p.Count -lt 3 -or $seen.ContainsKey($p[2]) -or (Test-NonTv $p[2])) { continue }
    $seen[$p[2]] = $true
    [void]$lives.Add([pscustomobject][ordered]@{ name = $p[1]; type = 0; url = $p[2] })
  }
}
$keptOld = $lives.Count

$graw = Get-Content "$dir\global_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$parsedMeta = @(Get-Content "$dir\global_channels.json" -Raw -Encoding UTF8 | ConvertFrom-Json)
$meta = @{}
foreach ($c in $parsedMeta) { $meta[[string]$c.url] = $c }
foreach ($l in @($graw.lives)) {
  $u = [string]$l.url
  if ($seen.ContainsKey($u)) { continue }
  $seen[$u] = $true
  [void]$lives.Add([pscustomobject][ordered]@{ name = [string]$l.name; type = 0; url = $u })
}
$pend = "$dir\global_pending_recovered.tsv"
if (Test-Path $pend) {
  foreach ($line in (Get-Content $pend -Encoding UTF8)) {
    $p = $line -split "`t", 3
    if ($p.Count -lt 3 -or $seen.ContainsKey($p[2])) { continue }
    $seen[$p[2]] = $true
    [void]$lives.Add([pscustomobject][ordered]@{ name = $p[1]; type = 0; url = $p[2] })
  }
}
$arr = $lives.ToArray()

$full = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $full[$p.Name] = $arr } else { $full[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_clean.json", ($full | ConvertTo-Json -Depth 20), $utf8)
$liveOnly = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $liveOnly[$p.Name] = $arr }
  elseif ($p.Name -eq 'sites') { $liveOnly[$p.Name] = @() }
  else { $liveOnly[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_live_clean.json", ($liveOnly | ConvertTo-Json -Depth 20), $utf8)

$groupCount = Write-GroupedLiveTxt "$out\live_clean.txt" $lives 'plain' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\live_clean_byname.txt" $lives 'byname' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\live_clean_byline.txt" $lives 'byline' $meta $mediaTypeMap

$map = @{}
$order = New-Object System.Collections.ArrayList
foreach ($l in $lives) {
  $nm = [string]$l.name
  if (-not $map.ContainsKey($nm)) { $map[$nm] = New-Object System.Collections.ArrayList; [void]$order.Add($nm) }
  [void]$map[$nm].Add([string]$l.url)
}

$pointer = @([pscustomobject][ordered]@{ name = 'clean live streams (txt byline)'; type = 0; url = $Url; playerType = 1 })
$pfull = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $pfull[$p.Name] = $pointer } else { $pfull[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_clean_byline.json", ($pfull | ConvertTo-Json -Depth 20), $utf8)

$report = @(
  "pointer url (replace before use): $Url",
  "kept original live streams: $keptOld",
  "global live streams added: $($lives.Count - $keptOld)",
  "clean config lives: $($lives.Count)",
  "clean channels (byname): $($order.Count)",
  "genre groups: $groupCount"
)
[System.IO.File]::WriteAllLines("$root\reports\export_clean_result.txt", $report, $utf8)
$report
