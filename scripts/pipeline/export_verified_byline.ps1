param(
  [string]$Url = 'https://YOUR_HOST/live_verified_byline.txt'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out = "$root\output"
$dir = "$root\sources"
. "$PSScriptRoot\live_groups.ps1"

$mediaTypeMap = @{}
$mediaTypeFile = "$dir\media_type.json"
if (Test-Path $mediaTypeFile) {
  $mt = Get-Content $mediaTypeFile -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($t in @($mt.items)) { $mediaTypeMap[[string]$t.url] = [string]$t.type }
}

if ($Url -notmatch '^(https?|rtmps?)://') { throw "URL must be http(s) or rtmp(s): $Url" }

$verified = Get-Content "$dir\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = @($verified.lives)
$seenUrl = @{}
foreach ($l in $lives) { $seenUrl[[string]$l.url] = $true }
$recoverFile = "$dir\recheck_recovered.tsv"
if (Test-Path $recoverFile) {
  foreach ($row in (Get-Content $recoverFile -Encoding UTF8)) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3 -or $seenUrl.ContainsKey($p[2])) { continue }
    $seenUrl[$p[2]] = $true
    $lives += [pscustomobject]@{ name = $p[1]; type = 0; url = $p[2] }
  }
}

# 换行版：同一频道名写多行，FongMi/TV 的 Group.find() 会把同名行合并为一条频道的多条线路
$groupCount = Write-GroupedLiveTxt "$out\live_verified_byline.txt" $lives 'byline' $null $mediaTypeMap

$pointer = @([pscustomobject][ordered]@{
  name       = '实测可用直播(txt换行版)'
  type       = 0
  url        = $Url
  playerType = 1
})
$base = Get-Content "$out\tvbox_config_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$full = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $full[$p.Name] = $pointer } else { $full[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_verified_byline.json", ($full | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))
$liveOnly = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $liveOnly[$p.Name] = $pointer }
  elseif ($p.Name -eq 'sites') { $liveOnly[$p.Name] = @() }
  else { $liveOnly[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_live_verified_byline.json", ($liveOnly | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))

$names = @($lives | ForEach-Object { [string]$_.name } | Sort-Object -Unique)
$report = @(
  "pointer url: $Url",
  "live lines: $($lives.Count)",
  "genre groups: $groupCount",
  "unique channel names: $($names.Count)",
  "multi-source channels: $(@($lives | Group-Object { [string]$_.name } | Where-Object { $_.Count -gt 1 }).Count)",
  "live_verified_byline.txt bytes=$((Get-Item "$out\live_verified_byline.txt").Length)",
  "tvbox_config_verified_byline.json bytes=$((Get-Item "$out\tvbox_config_verified_byline.json").Length)",
  "tvbox_live_verified_byline.json bytes=$((Get-Item "$out\tvbox_live_verified_byline.json").Length)",
  "replace url: powershell -File export_verified_byline.ps1 -Url <real-url>"
)
[System.IO.File]::WriteAllLines("$root\reports\export_verified_byline_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
