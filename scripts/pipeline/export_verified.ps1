$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out = "$root\output"
$dir = "$root\sources"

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
$base = Get-Content "$out\tvbox_config_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json

$full = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $full[$p.Name] = $lives } else { $full[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_config_verified.json", ($full | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))

$liveOnly = [ordered]@{}
foreach ($p in $base.PSObject.Properties) {
  if ($p.Name -eq 'lives') { $liveOnly[$p.Name] = $lives }
  elseif ($p.Name -eq 'sites') { $liveOnly[$p.Name] = @() }
  else { $liveOnly[$p.Name] = $p.Value }
}
[System.IO.File]::WriteAllText("$out\tvbox_live_verified.json", ($liveOnly | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))

$sb = New-Object System.Text.StringBuilder
foreach ($l in $lives) {
  [void]$sb.AppendLine("$($l.name),$($l.url)")
}
[System.IO.File]::WriteAllText("$out\live_verified.txt", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$byname = @{}
$order = New-Object System.Collections.ArrayList
foreach ($l in $lives) {
  $nm = [string]$l.name
  if (-not $byname.ContainsKey($nm)) { $byname[$nm] = New-Object System.Collections.ArrayList; [void]$order.Add($nm) }
  [void]$byname[$nm].Add([string]$l.url)
}
$sb2 = New-Object System.Text.StringBuilder
foreach ($nm in $order) {
  [void]$sb2.AppendLine("$nm," + (($byname[$nm]) -join '#'))
}
[System.IO.File]::WriteAllText("$out\live_verified_byname.txt", $sb2.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "verified lives: $($lives.Count)",
  "verified channels (byname): $($order.Count)",
  "tvbox_config_verified.json bytes=$((Get-Item "$out\tvbox_config_verified.json").Length)",
  "tvbox_live_verified.json bytes=$((Get-Item "$out\tvbox_live_verified.json").Length)",
  "live_verified.txt bytes=$((Get-Item "$out\live_verified.txt").Length)",
  "live_verified_byname.txt bytes=$((Get-Item "$out\live_verified_byname.txt").Length)"
)
[System.IO.File]::WriteAllLines("$root\reports\export_verified_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
