$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources\global_sources"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Get-ChildItem $dir -File | Remove-Item -Force -ErrorAction SilentlyContinue

$researchDir = "$root\sources\github_research"
New-Item -ItemType Directory -Force -Path $researchDir | Out-Null
$manifestPath = "$researchDir\iptvorg_streams.json"
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& curl.exe -sSL --max-time 60 -H 'Accept: application/vnd.github+json' -A 'tvbox-research' 'https://api.github.com/repos/iptv-org/iptv/contents/streams?ref=master' -o $manifestPath
$ErrorActionPreference = $oldEap
$manifest = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
function To-CurlPath([string]$p) { return ($p -replace '\\', '/') }

$entries = @()
foreach ($m in $manifest) {
  if ($m.name -notlike '*.m3u') { continue }
  $entries += @(
    "url = `"$($m.download_url)`""
    "output = `"$(To-CurlPath $dir)/$($m.name)`""
    'max-time = 60'
  )
}
$cfg = "$dir\fetch.cfg"
$lines = @()
for ($i = 0; $i -lt $entries.Count; $i++) {
  $lines += $entries[$i]
  if (($i + 1) % 3 -eq 0 -and $i -lt $entries.Count - 1) { $lines += 'next' }
}
[System.IO.File]::WriteAllText($cfg, ($lines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& curl.exe -sS --parallel --parallel-max 20 -K $cfg 2> "$dir\fetch.log"
$ErrorActionPreference = $oldEap

function Get-Attr([string]$line, [string]$key) {
  $m = [regex]::Match($line, "(?i)$key=`"([^`"]*)`"")
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}

$channels = New-Object System.Collections.ArrayList
$seen = @{}
foreach ($f in (Get-ChildItem $dir -File -Filter '*.m3u')) {
  $country = $f.BaseName
  $pendingName = ''; $pendingId = ''; $pendingGroup = ''; $pendingLogo = ''
  foreach ($line in ([System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::UTF8))) {
    $s = $line.Trim()
    if ($s.StartsWith('#EXTINF:')) {
      $comma = $s.IndexOf(',')
      $pendingName = if ($comma -ge 0) { $s.Substring($comma + 1).Trim() } else { '' }
      $pendingId = Get-Attr $s 'tvg-id'
      $pendingGroup = Get-Attr $s 'group-title'
      $pendingLogo = Get-Attr $s 'tvg-logo'
      continue
    }
    if (-not $s -or $s.StartsWith('#')) { continue }
    if ($s -notmatch '^(https?|rtmps?)://') { continue }
    $u = $s.Trim()
    if ($seen.ContainsKey($u)) { $pendingName=''; $pendingId=''; $pendingGroup=''; $pendingLogo=''; continue }
    $seen[$u] = $true
    [void]$channels.Add([pscustomobject][ordered]@{
      country = $country
      name = $pendingName
      tvgId = $pendingId
      group = $pendingGroup
      logo = $pendingLogo
      url = $u
      source = $f.Name
    })
    $pendingName=''; $pendingId=''; $pendingGroup=''; $pendingLogo=''
  }
}

[System.IO.File]::WriteAllText("$root\sources\global_channels.json", ($channels | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))

$m3u = New-Object System.Text.StringBuilder
[void]$m3u.AppendLine('#EXTM3U')
foreach ($c in $channels) {
  $attrs = '-1'
  if ($c.tvgId) { $attrs += " tvg-id=`"$($c.tvgId)`"" }
  if ($c.group) { $attrs += " group-title=`"$($c.group)`"" } else { $attrs += " group-title=`"$($c.country)`"" }
  if ($c.logo) { $attrs += " tvg-logo=`"$($c.logo)`"" }
  [void]$m3u.AppendLine("#EXTINF:$attrs,$($c.name)")
  [void]$m3u.AppendLine($c.url)
}
[System.IO.File]::WriteAllText("$root\output\global_tv.m3u", $m3u.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$txt = New-Object System.Text.StringBuilder
foreach ($c in $channels) { [void]$txt.AppendLine("$($c.name),$($c.url)") }
[System.IO.File]::WriteAllText("$root\output\global_tv.txt", $txt.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$v = Get-Content "$root\sources\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$vurls = @{}
foreach ($l in $v.lives) { $vurls[[string]$l.url] = $true }
foreach ($r in (Get-Content "$root\sources\recheck_recovered.tsv" -Encoding UTF8)) {
  $p = $r -split "`t", 3
  if ($p.Count -ge 3) { $vurls[$p[2]] = $true }
}
$new = @($channels | Where-Object { -not $vurls.ContainsKey($_.url) })
$sb2 = New-Object System.Text.StringBuilder
foreach ($c in $new) { [void]$sb2.AppendLine("$($c.name),$($c.url)") }
[System.IO.File]::WriteAllText("$root\output\global_tv_new.txt", $sb2.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$rep = @(
  "manifest files: $(@($manifest | Where-Object {$_.name -like '*.m3u'}).Count)",
  "downloaded files: $(@(Get-ChildItem $dir -File -Filter '*.m3u').Count)",
  "unique stream urls: $($channels.Count)",
  "with tvg-id: $(@($channels | Where-Object {$_.tvgId}).Count)",
  "countries: $(@($channels | ForEach-Object {$_.country} | Sort-Object -Unique).Count)",
  "already verified: $($channels.Count - $new.Count)",
  "new candidates: $($new.Count)"
)
$rep += '--- top countries ---'
foreach ($g in ($channels | Group-Object country | Sort-Object Count -Descending | Select-Object -First 12)) { $rep += "  $($g.Name) = $($g.Count)" }
[System.IO.File]::WriteAllLines("$root\reports\collect_global_result.txt", $rep, (New-Object System.Text.UTF8Encoding($false)))
$rep
