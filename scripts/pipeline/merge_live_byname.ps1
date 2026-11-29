$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$src = "$root\output\legacy\live_all.txt"
$outFile = "$root\output\legacy\live_all_byname.txt"

$lines = @([System.IO.File]::ReadAllLines($src, [System.Text.Encoding]::GetEncoding(65001)))
$groups = [ordered]@{}
$byName = @{}
$nameOrder = New-Object System.Collections.ArrayList
$curGroup = '未分类'
$nLines = 0
$nMerged = 0

foreach ($line in $lines) {
  $s = $line.Trim()
  if ([string]::IsNullOrWhiteSpace($s)) { continue }
  if ($s -match ',#genre#\s*$') {
    $g = $s.Substring(0, $s.IndexOf(',')).Trim()
    if ($g) { $curGroup = $g }
    continue
  }
  $idx = $s.IndexOf(',')
  if ($idx -lt 1) { continue }
  $name = $s.Substring(0, $idx).Trim()
  $url = $s.Substring($idx + 1).Trim()
  if (-not $name -or -not $url) { continue }
  $nLines++

  if (-not $groups.Contains($curGroup)) { $groups[$curGroup] = New-Object System.Collections.ArrayList }
  if (-not $byName.ContainsKey($name)) {
    $byName[$name] = [pscustomobject]@{
      group = $curGroup
      urls  = New-Object System.Collections.ArrayList
    }
    [void]$nameOrder.Add($name)
  } else {
    $nMerged++
  }
  [void]$byName[$name].urls.Add($url)
}

$sb = New-Object System.Text.StringBuilder
foreach ($g in $groups.Keys) {
  [void]$sb.AppendLine("$g,#genre#")
  foreach ($name in $nameOrder) {
    $e = $byName[$name]
    if ($e.group -ne $g) { continue }
    $joined = ($e.urls -join '#')
    [void]$sb.AppendLine("$name,$joined")
  }
  [void]$sb.AppendLine()
}
[System.IO.File]::WriteAllText($outFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "source: $src",
  "channel lines in: $nLines",
  "duplicate-name lines merged: $nMerged",
  "unique channel names: $($byName.Count)",
  "groups: $($groups.Count)",
  "max urls for one name: $(($byName.Values | ForEach-Object { $_.urls.Count } | Measure-Object -Maximum).Maximum)",
  "format: name,url1#url2#url3",
  "output: $outFile",
  "bytes: $((Get-Item $outFile).Length)"
)
[System.IO.File]::WriteAllLines("$root\reports\merge_live_byname_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
