$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$liveJson = "$root\output\legacy\tvbox_live.json"
$groupMapPath = "$root\sources\live_group_map.json"
$outFile = "$root\output\legacy\live_all.txt"

$cfg = Get-Content $liveJson -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = @($cfg.lives)
$gm = Get-Content $groupMapPath -Raw -Encoding UTF8 | ConvertFrom-Json

$groups = [ordered]@{}
$seen = @{}
$noGroup = 0

foreach ($l in $lives) {
  if ($null -eq $l -or $l -isnot [pscustomobject]) { continue }
  $u = [string]$l.url
  if ([string]::IsNullOrWhiteSpace($u)) { continue }
  $k = $u.ToLowerInvariant()
  if ($seen.ContainsKey($k)) { continue }
  $seen[$k] = $true

  $g = ''
  $prop = $gm.PSObject.Properties[$k]
  if ($null -ne $prop) { $g = [string]$prop.Value }
  if (-not $g) {
    $g = if ($u -match '\.(php|asp|aspx)([?/]|$)' -or [string]$l.playerType -eq '2') { '直播聚合' } else { '其它' }
    $noGroup++
  }

  $name = [string]$l.name
  if ([string]::IsNullOrWhiteSpace($name)) { $name = '未命名' }
  $name = ($name -replace '[,
]', ' ').Trim()

  if (-not $groups.Contains($g)) { $groups[$g] = New-Object System.Collections.ArrayList }
  [void]$groups[$g].Add("$name,$u")
}

$sb = New-Object System.Text.StringBuilder
foreach ($g in $groups.Keys) {
  [void]$sb.AppendLine("$g,#genre#")
  foreach ($line in $groups[$g]) { [void]$sb.AppendLine($line) }
  [void]$sb.AppendLine()
}
[System.IO.File]::WriteAllText($outFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "source config: $liveJson",
  "lives in config: $($lives.Count)",
  "channels written: $($seen.Count)",
  "without source group (fallback): $noGroup",
  "groups: $($groups.Count)",
  "output: $outFile",
  "bytes: $((Get-Item $outFile).Length)"
)
[System.IO.File]::WriteAllLines("$root\reports\export_live_txt_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
