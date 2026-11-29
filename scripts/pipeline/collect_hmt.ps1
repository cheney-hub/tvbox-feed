$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources\hmt_sources"
$out = "$root\output"

$files = @(
  @{ f = 'iptvorg_hk.m3u'; region = '香港' },
  @{ f = 'iptvorg_mo.m3u'; region = '澳门' },
  @{ f = 'iptvorg_tw.m3u'; region = '台湾' },
  @{ f = 'hk_selected.m3u'; region = '香港' },
  @{ f = 'overseas.m3u'; region = '海外/港澳台' },
  @{ f = 'cn_hk_tw.m3u'; region = '大陆/港澳台' },
  @{ f = 'playlist_static.m3u'; region = '台湾' },
  @{ f = 'cn_hk_tw.txt'; region = '大陆/港澳台' }
)

function Get-Attr([string]$line, [string]$key) {
  $m = [regex]::Match($line, "(?i)$key=`"([^`"]*)`"")
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}
function Clean-Name([string]$s) {
  $s = $s -replace '\s*\(\s*(?:1080p|720p|576i|4K|HD|SD)\s*\)\s*', ' '
  $s = $s -replace '\s*\[[^\]]*\]\s*', ' '
  $s = $s -replace '^\s+|\s+$', ''
  return $s
}
function Test-Url([string]$u) { return $u -match '^(https?|rtmps?)://' }

$channels = New-Object System.Collections.ArrayList
$seen = @{}

foreach ($item in $files) {
  $path = "$dir\$($item.f)"
  if (-not (Test-Path $path)) { continue }
  $lines = @(Get-Content $path -Encoding UTF8)
  $pendingName = ''
  $pendingId = ''
  $pendingGroup = ''
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i].Trim()
    if ($line.StartsWith('#EXTINF:')) {
      $comma = $line.IndexOf(',')
      $pendingName = if ($comma -ge 0) { Clean-Name $line.Substring($comma + 1) } else { '' }
      $pendingId = Get-Attr $line 'tvg-id'
      $pendingGroup = Get-Attr $line 'group-title'
      continue
    }
    if ($line.StartsWith('#') -or $line -eq '') { continue }
    if (Test-Url $line) {
      $u = $line.Trim()
      if (-not $seen.ContainsKey($u)) {
        $seen[$u] = $true
        [void]$channels.Add([pscustomobject][ordered]@{
          name   = $pendingName
          tvgId  = $pendingId
          group  = $pendingGroup
          region = $item.region
          source = $item.f
          url    = $u
        })
      }
      $pendingName = ''; $pendingId = ''; $pendingGroup = ''
      continue
    }
    if ($line -match '^([^,]+),(.+)$') {
      $nm = Clean-Name $matches[1]
      foreach ($u in ($matches[2] -split '#')) {
        $u = $u.Trim()
        if (-not (Test-Url $u) -or $seen.ContainsKey($u)) { continue }
        $seen[$u] = $true
        [void]$channels.Add([pscustomobject][ordered]@{
          name   = $nm
          tvgId  = ''
          group  = ''
          region = $item.region
          source = $item.f
          url    = $u
        })
      }
    }
  }
}

[System.IO.File]::WriteAllText("$root\sources\hmt_channels.json", ($channels | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))

$sb = New-Object System.Text.StringBuilder
foreach ($c in $channels) { [void]$sb.AppendLine("$($c.name),$($c.url)") }
[System.IO.File]::WriteAllText("$out\live_hmt.txt", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$verified = Get-Content "$root\sources\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$vurls = @{}
foreach ($v in $verified.lives) { $vurls[[string]$v.url] = $true }
foreach ($row in (Get-Content "$root\sources\recheck_recovered.tsv" -Encoding UTF8)) {
  $p = $row -split "`t", 3
  if ($p.Count -ge 3) { $vurls[$p[2]] = $true }
}
$overlap = @($channels | Where-Object { $vurls.ContainsKey($_.url) })

$rep = @(
  "hmt source files: $($files.Count)",
  "unique hmt channels: $($channels.Count)",
  "with tvg-id: $(@($channels | Where-Object { $_.tvgId -ne '' }).Count)",
  "already in verified set: $($overlap.Count)",
  "new candidate urls: $($channels.Count - $overlap.Count)",
  "--- by source ---"
)
foreach ($g in ($channels | Group-Object source | Sort-Object Count -Descending)) { $rep += "  $($g.Name) = $($g.Count)" }
[System.IO.File]::WriteAllLines("$root\reports\collect_hmt_result.txt", $rep, (New-Object System.Text.UTF8Encoding($false)))
$rep
