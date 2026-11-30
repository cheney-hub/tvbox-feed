param(
  [string]$Url = 'https://YOUR_HOST/live_all_verified_global_byline.txt'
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

$base = Get-Content "$out\tvbox_config_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$old = Get-Content "$dir\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = New-Object System.Collections.ArrayList
$seen = @{}
foreach ($l in @($old.lives)) {
  $u = [string]$l.url
  if ($seen.ContainsKey($u)) { continue }
  $seen[$u] = $true
  [void]$lives.Add([pscustomobject][ordered]@{ name = [string]$l.name; type = 0; url = $u })
}
$rec = "$dir\recheck_recovered.tsv"
if (Test-Path $rec) {
  foreach ($row in (Get-Content $rec -Encoding UTF8)) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3 -or $seen.ContainsKey($p[2])) { continue }
    $seen[$p[2]] = $true
    [void]$lives.Add([pscustomobject][ordered]@{ name = $p[1]; type = 0; url = $p[2] })
  }
}
$oldCount = $lives.Count

$globalRaw = Get-Content "$dir\global_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$parsed = Get-Content "$dir\global_channels.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$channels = @($parsed)
$meta = @{}
foreach ($c in $channels) { $meta[[string]$c.url] = $c }

$globalVerifiedUrls = @{}
$globalLives = New-Object System.Collections.ArrayList
$m3u = New-Object System.Text.StringBuilder
[void]$m3u.AppendLine('#EXTM3U')
foreach ($l in @($globalRaw.lives)) {
  $u = [string]$l.url
  if ($seen.ContainsKey($u) -or $globalVerifiedUrls.ContainsKey($u)) { continue }
  $seen[$u] = $true
  $globalVerifiedUrls[$u] = $true
  $nm = [string]$l.name
  [void]$globalLives.Add([pscustomobject][ordered]@{ name = $nm; type = 0; url = $u })
  [void]$lives.Add([pscustomobject][ordered]@{ name = $nm; type = 0; url = $u })

  $m = $meta[$u]
  $attrs = '-1'
  if ($m -and $m.tvgId) { $attrs += " tvg-id=`"$($m.tvgId)`"" }
  $g = if ($m -and $m.group) { [string]$m.group } elseif ($m) { [string]$m.country } else { 'global' }
  $attrs += " group-title=`"$g`""
  if ($m -and $m.logo) { $attrs += " tvg-logo=`"$($m.logo)`"" }
  [void]$m3u.AppendLine("#EXTINF:$attrs,$nm")
  [void]$m3u.AppendLine($u)
}
$pendCount = 0
$pendFile = "$dir\global_pending_recovered.tsv"
if (Test-Path $pendFile) {
  foreach ($row in (Get-Content $pendFile -Encoding UTF8)) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3) { continue }
    $u = [string]$p[2]
    if ($seen.ContainsKey($u) -or $globalVerifiedUrls.ContainsKey($u)) { continue }
    $seen[$u] = $true
    $globalVerifiedUrls[$u] = $true
    $pendCount++
    $nm = [string]$p[1]
    [void]$globalLives.Add([pscustomobject][ordered]@{ name = $nm; type = 0; url = $u })
    [void]$lives.Add([pscustomobject][ordered]@{ name = $nm; type = 0; url = $u })
    $m = $meta[$u]
    $attrs = '-1'
    if ($m -and $m.tvgId) { $attrs += " tvg-id=`"$($m.tvgId)`"" }
    $g = if ($m -and $m.group) { [string]$m.group } elseif ($m) { [string]$m.country } else { 'global' }
    $attrs += " group-title=`"$g`""
    if ($m -and $m.logo) { $attrs += " tvg-logo=`"$($m.logo)`"" }
    [void]$m3u.AppendLine("#EXTINF:$attrs,$nm")
    [void]$m3u.AppendLine($u)
  }
}
[System.IO.File]::WriteAllText("$out\global_tv_verified.m3u", $m3u.ToString(), $utf8)

function Write-LiveTxt([string]$path, [System.Collections.IEnumerable]$items, [bool]$merge) {
  $sb = New-Object System.Text.StringBuilder
  if ($merge) {
    $map = @{}
    $order = New-Object System.Collections.ArrayList
    foreach ($l in $items) {
      $nm = [string]$l.name
      if (-not $map.ContainsKey($nm)) { $map[$nm] = New-Object System.Collections.ArrayList; [void]$order.Add($nm) }
      [void]$map[$nm].Add([string]$l.url)
    }
    foreach ($nm in $order) { [void]$sb.AppendLine("$nm," + (($map[$nm]) -join '#')) }
  } else {
    foreach ($l in $items) { [void]$sb.AppendLine("$($l.name),$($l.url)") }
  }
  [System.IO.File]::WriteAllText($path, $sb.ToString(), $utf8)
}

$groupCount = Write-GroupedLiveTxt "$out\global_tv_verified.txt" $globalLives 'plain' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\global_tv_verified_byname.txt" $globalLives 'byname' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\live_all_verified_global.txt" $lives 'plain' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\live_all_verified_global_byname.txt" $lives 'byname' $meta $mediaTypeMap
$null = Write-GroupedLiveTxt "$out\live_all_verified_global_byline.txt" $lives 'byline' $meta $mediaTypeMap

$liveObj = [ordered]@{ name = 'verified global lives'; lives = $lives.ToArray(); sites = @() }
[System.IO.File]::WriteAllText("$dir\global_all_verified.json", ($liveObj | ConvertTo-Json -Depth 12), $utf8)

$full = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $full[$p.Name] = $lives.ToArray() } else { $full[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_global.json", ($full | ConvertTo-Json -Depth 20), $utf8)

$liveOnly = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $liveOnly[$p.Name] = $lives.ToArray() }
  elseif ($p.Name -eq 'sites') { $liveOnly[$p.Name] = @() }
  else { $liveOnly[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_live_global.json", ($liveOnly | ConvertTo-Json -Depth 20), $utf8)

$pointerUrl = $Url
$pointer = @([pscustomobject][ordered]@{ name = 'verified global live (txt byline)'; type = 0; url = $pointerUrl; playerType = 1 })
$pfull = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $pfull[$p.Name] = $pointer } else { $pfull[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_global_byline.json", ($pfull | ConvertTo-Json -Depth 20), $utf8)

$report = @(
  "original verified lives: $oldCount",
  "global verified lives: $($globalLives.Count)",
  "recovered from unresolved variants: $pendCount",
  "combined verified lives: $($lives.Count)",
  "combined channels (byname): $(@($lives | ForEach-Object { [string]$_.name } | Sort-Object -Unique).Count)",
  "genre groups: $groupCount",
  "global m3u with tvg-id: $(@($globalLives | Where-Object { $meta[[string]$_.url] -and $meta[[string]$_.url].tvgId }).Count)",
  "countries with verified global streams: $(@($globalLives | ForEach-Object { $m = $meta[[string]$_.url]; if ($m) { [string]$m.country } } | Sort-Object -Unique).Count)",
  "pointer url (replace before use): $pointerUrl"
)
[System.IO.File]::WriteAllLines("$root\reports\export_global_result.txt", $report, $utf8)
$report
