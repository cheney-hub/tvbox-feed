$ErrorActionPreference = 'Stop'
$src = 'C:\NAS\SynologyDrive\Demo\TV\sources\ghproxy_live_raw.txt'
$outDir = 'C:\NAS\SynologyDrive\Demo\TV\output\parsed_live'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$lines = @([System.IO.File]::ReadAllLines($src, [System.Text.Encoding]::GetEncoding(65001)))
$channels = New-Object System.Collections.ArrayList
$groups = New-Object System.Collections.ArrayList
$seenUrl = @{}
$nRaw = 0; $nGenre = 0; $nBad = 0; $nDup = 0; $nNoComma = 0
$curGroup = '未分类'

foreach ($line in $lines) {
  $nRaw++
  $s = $line.Trim()
  if ([string]::IsNullOrWhiteSpace($s)) { continue }
  if ($s.StartsWith('#') -and $s -notmatch ',#genre#') { continue }

  if ($s -match ',#genre#\s*$') {
    $g = $s.Substring(0, $s.IndexOf(',')).Trim()
    if ([string]::IsNullOrWhiteSpace($g)) { $g = '未分类' }
    $curGroup = $g
    [void]$groups.Add($g)
    $nGenre++
    continue
  }

  $idx = $s.IndexOf(',')
  if ($idx -lt 1) { $nNoComma++; continue }
  $name = $s.Substring(0, $idx).Trim()
  $url = $s.Substring($idx + 1).Trim()
  if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($url)) { $nBad++; continue }
  if ($url -notmatch '^(https?|rtmps?)://') { $nBad++; continue }
  $u = $url.ToLowerInvariant()
  if ($u -match '^(https?://)?(127\.|localhost|0\.0\.0\.0|192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)' -or $u -match '^\./|^/') { $nBad++; continue }
  if ($seenUrl.ContainsKey($u)) { $nDup++; continue }
  $seenUrl[$u] = $true
  [void]$channels.Add([pscustomobject]@{ name = $name; url = $url; group = $curGroup })
}

# 1) Clean TVBox txt format
$sb = New-Object System.Text.StringBuilder
$lastGroup = ''
foreach ($c in $channels) {
  if ($c.group -ne $lastGroup) { [void]$sb.AppendLine("$($c.group),#genre#"); $lastGroup = $c.group }
  [void]$sb.AppendLine("$($c.name),$($c.url)")
}
[System.IO.File]::WriteAllText("$outDir\live_clean.txt", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

# 2) M3U format
$sb2 = New-Object System.Text.StringBuilder
[void]$sb2.AppendLine('#EXTM3U')
foreach ($c in $channels) {
  [void]$sb2.AppendLine("#EXTINF:-1 tvg-name=""$($c.name)"" group-title=""$($c.group)"",$($c.name)")
  [void]$sb2.AppendLine($c.url)
}
[System.IO.File]::WriteAllText("$outDir\live.m3u", $sb2.ToString(), (New-Object System.Text.UTF8Encoding($false)))

# 3) TVBox lives JSON (single file usable as live subscription)
$lives = @($channels | ForEach-Object {
  [pscustomobject]@{ name = $_.name; type = 0; url = $_.url; playerType = 1 }
})
$cfg = [ordered]@{
  name = 'parsed yoursmile66 live'
  lives = $lives
  sites = @()
}
[System.IO.File]::WriteAllText("$outDir\tvbox_live_parsed.json", ($cfg | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))

# Stats
$nameCounts = @($channels | Group-Object name | Sort-Object Count -Descending | Select-Object -First 15 | ForEach-Object { "$($_.Name)=$($_.Count)" })
$groupCounts = @($channels | Group-Object group | Sort-Object Count -Descending | ForEach-Object { "$($_.Name)=$($_.Count)" })
$report = @(
  "source: https://gh-proxy.com/https://raw.githubusercontent.com/yoursmile66/TVBox/main/live.txt",
  "raw lines: $nRaw",
  "genre headers: $nGenre",
  "no comma lines: $nNoComma",
  "invalid/private URLs: $nBad",
  "duplicate URLs removed: $nDup",
  "channels kept: $($channels.Count)",
  "unique channel names: $(@($channels | Group-Object name).Count)",
  "groups: $(@($groups).Count)",
  "top groups: $($groupCounts -join ', ')",
  "top names: $($nameCounts -join ', ')",
  "outputs: live_clean.txt / live.m3u / tvbox_live_parsed.json"
)
[System.IO.File]::WriteAllLines("$outDir\parse_report.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
