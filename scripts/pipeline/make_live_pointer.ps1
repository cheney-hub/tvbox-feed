param(
  [string]$Url = 'https://YOUR_HOST/live_all.txt'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$outDir = "$root\output"

$cfgPath = "$outDir\tvbox_config_verified.json"
$livePath = "$outDir\tvbox_live_verified.json"
$legacyDir = "$outDir\legacy"
New-Item -ItemType Directory -Force -Path $legacyDir | Out-Null

if ($Url -notmatch '^(https?|rtmps?)://') { throw "URL must be http(s) or rtmp(s): $Url" }

function New-LivePointer($url) {
  return [pscustomobject][ordered]@{
    name       = '全量直播列表(txt)'
    type       = 0
    url        = $url
    playerType = 1
  }
}

$pointer = @(New-LivePointer $Url)

$full = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$live = Get-Content $livePath -Raw -Encoding UTF8 | ConvertFrom-Json

$fullOut = [ordered]@{}
foreach ($p in $full.PSObject.Properties) { $fullOut[$p.Name] = $p.Value }
$fullOut['lives'] = $pointer
[System.IO.File]::WriteAllText("$legacyDir\tvbox_config_txt.json", ($fullOut | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))

$liveOut = [ordered]@{}
foreach ($p in $live.PSObject.Properties) { $liveOut[$p.Name] = $p.Value }
$liveOut['sites'] = @()
$liveOut['lives'] = $pointer
[System.IO.File]::WriteAllText("$legacyDir\tvbox_live_txt.json", ($liveOut | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "txt url: $Url",
  "full -> legacy/tvbox_config_txt.json (sites=$((Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json).sites.Count), lives=1 pointer)",
  "live -> tvbox_live_txt.json (sites=0, lives=1 pointer)",
  "txt file: $outDir\$(($Url -split '/')[-1])",
  "replace url: powershell -File make_live_pointer.ps1 -Url <your-url>"
)
[System.IO.File]::WriteAllLines("$root\reports\make_live_pointer_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
