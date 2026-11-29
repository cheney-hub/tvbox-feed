$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$p = "$root\sources"
$out = @()
$channels = New-Object System.Collections.ArrayList
$seen = @{}
$stats = New-Object System.Collections.ArrayList

function Test-GoodUrl([string]$u) {
  if ($u -notmatch '^(https?|rtmps?)://') { return $false }
  $v = $u.ToLowerInvariant()
  if ($v -match '^(https?://)?(127\.|localhost|0\.0\.0\.0|192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)') { return $false }
  if ($v -match '\.(example|invalid|local)(/|$)') { return $false }
  # known ad / parked domains: they return redirect HTML instead of streams
  if ($v -match 'iill\.top|nn666\.shop|parklogic\.com|halonice\.com') { return $false }
  return $true
}

$files = @(Get-ChildItem $p -File | Where-Object {
  $_.Extension -in @('.txt', '.m3u') -and
  $_.Name -notmatch '(?i)result|report|whitelist|blacklist|log|jiangsu|18|adult|r18' -and
  $_.Length -ge 100 -and $_.Length -le 2000000
} | Sort-Object Name)

foreach ($f in $files) {
  $lines = @([System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::GetEncoding(65001)))
  $n = 0
  $group = '未分类'
  $pendingName = ''
  $pendingGroup = ''
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $s = $lines[$i].Trim()
    if ([string]::IsNullOrWhiteSpace($s)) { continue }

    if ($s -match ',#genre#\s*$') {
      $g = $s.Substring(0, $s.IndexOf(',')).Trim()
      if ($g) { $group = $g }
      continue
    }

    if ($s.StartsWith('#EXTINF')) {
      $nm = [regex]::Match($s, 'tvg-name\s*=\s*"([^"]*)"')
      if ($nm.Success -and $nm.Groups[1].Value) { $pendingName = $nm.Groups[1].Value.Trim() }
      else {
        $cm = [regex]::Match($s, ',\s*([^,]*)$')
        if ($cm.Success) { $pendingName = $cm.Groups[1].Value.Trim() }
      }
      $gm = [regex]::Match($s, 'group-title\s*=\s*"([^"]*)"')
      if ($gm.Success -and $gm.Groups[1].Value) { $pendingGroup = $gm.Groups[1].Value.Trim() } else { $pendingGroup = $group }
      continue
    }

    $name = ''; $url = ''
    if ($s -notmatch '^#') {
      $idx = $s.IndexOf(',')
      if ($idx -ge 1) {
        $name = $s.Substring(0, $idx).Trim()
        $url = $s.Substring($idx + 1).Trim()
      } elseif ($pendingName) {
        $name = $pendingName
        $url = $s
      }
    }
    $pendingName = ''
    if (-not $name -or -not $url) { continue }
    if (-not (Test-GoodUrl $url)) { continue }
    $key = $url.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    $chGroup = $group
    if ($pendingGroup) { $chGroup = $pendingGroup }
    [void]$channels.Add([pscustomobject]@{
      name  = $name
      type  = 0
      url   = $url
      playerType = 1
      group = $chGroup
    })
    $n++
    $pendingGroup = ''
  }
  if ($n -gt 0) { [void]$stats.Add("$($f.Name) : +$n channels") }
  $out += "FILE $($f.Name) lines=$($lines.Count) kept=$n"
}

$lives = @($channels | ForEach-Object {
  [pscustomobject]@{
    name = $_.name
    type = $_.type
    url = $_.url
    playerType = $_.playerType
  }
})
$cfg = [ordered]@{
  name = 'parsed all live txt/m3u'
  lives = $lives
  sites = @()
}
[System.IO.File]::WriteAllText("$p\live_all_parsed.json", ($cfg | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))

# URL -> group map, used by the txt exporter
$groupMap = @{}
foreach ($c in $channels) { $groupMap[$c.url.ToLowerInvariant()] = $c.group }
[System.IO.File]::WriteAllText("$p\live_group_map.json", ($groupMap | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))

$report = @()
$report += "files scanned: $($files.Count)"
$report += "channels kept (global URL dedupe): $($channels.Count)"
$report += '--- per file ---'
$report += $stats.ToArray()
$report += '--- log ---'
$report += $out
[System.IO.File]::WriteAllLines("$root\reports\parse_all_live_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
"files=$($files.Count) channels=$($channels.Count) with-groups=$(@($channels | Where-Object { $_.group -ne '未分类' }).Count)"
