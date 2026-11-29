$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out = "$root\output"
$dir = "$root\sources"
$utf8 = New-Object System.Text.UTF8Encoding($false)

$patterns = [ordered]@{}
foreach ($line in (Get-Content "$root\config\non_tv_patterns.tsv" -Encoding UTF8)) {
  $s = $line.Trim()
  if (-not $s -or $s.StartsWith('#')) { continue }
  $p = $s -split "`t", 2
  if ($p.Count -eq 2) { $patterns[$p[0].Trim()] = $p[1].Trim() }
}
function Get-Reason([string]$u) {
  foreach ($k in $patterns.Keys) { if ($u -match $patterns[$k]) { return $k } }
  return ''
}

# 1) Clean TV-station candidates.
$parsed = Get-Content "$out\tv_station_candidates.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$all = @($parsed)
$keep = @($all | Where-Object { -not (Get-Reason ([string]$_.url)) })
[System.IO.File]::WriteAllText("$out\tv_station_candidates.json", ($keep | ConvertTo-Json -Depth 12), $utf8)
$sb = New-Object System.Text.StringBuilder
foreach ($k in ($keep | Where-Object { [int]$_.score -ge 6 })) { [void]$sb.AppendLine("$($k.name),$($k.url)") }
[System.IO.File]::WriteAllText("$out\tv_station_candidates.txt", $sb.ToString(), $utf8)

# 2) Rebuild non-TV list from the verified live set (configs are intentionally unchanged).
$verified = Get-Content "$dir\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$rows = New-Object System.Collections.ArrayList
foreach ($l in @($verified.lives)) { [void]$rows.Add([pscustomobject]@{ name = [string]$l.name; url = [string]$l.url }) }
$rec = "$dir\recheck_recovered.tsv"
if (Test-Path $rec) {
  foreach ($line in (Get-Content $rec -Encoding UTF8)) {
    $p = $line -split "`t", 3
    if ($p.Count -ge 3) { [void]$rows.Add([pscustomobject]@{ name = $p[1]; url = $p[2] }) }
  }
}
$seen = @{}
$nonTv = New-Object System.Collections.ArrayList
$byReason = @{}
foreach ($r in $rows) {
  $u = [string]$r.url
  $reason = Get-Reason $u
  if (-not $reason -or $seen.ContainsKey($u)) { continue }
  $seen[$u] = $true
  [void]$nonTv.Add([pscustomobject][ordered]@{ name = [string]$r.name; url = $u; reason = $reason })
  if (-not $byReason.ContainsKey($reason)) { $byReason[$reason] = 0 }
  $byReason[$reason]++
}
[System.IO.File]::WriteAllText("$out\non_tv_live_streams.json", ($nonTv.ToArray() | ConvertTo-Json -Depth 8), $utf8)
$sb2 = New-Object System.Text.StringBuilder
foreach ($r in $nonTv) { [void]$sb2.AppendLine("$($r.name),$($r.url)") }
[System.IO.File]::WriteAllText("$out\non_tv_live_streams.txt", $sb2.ToString(), $utf8)

$rep = New-Object System.Text.StringBuilder
[void]$rep.AppendLine("candidate entries after filter: $($keep.Count)")
[void]$rep.AppendLine("candidate txt lines (score >= 6): $(@($keep | Where-Object { [int]$_.score -ge 6 }).Count)")
[void]$rep.AppendLine("non-TV streams archived: $($nonTv.Count)")
foreach ($k in ($byReason.Keys | Sort-Object)) { [void]$rep.AppendLine("  $k = $($byReason[$k])") }
[System.IO.File]::WriteAllLines("$root\reports\filter_non_tv_result.txt", $rep.ToString(), $utf8)
$rep.ToString()
