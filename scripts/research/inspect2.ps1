$ErrorActionPreference = 'Continue'
$p = 'C:\NAS\SynologyDrive\Demo\TV\sources'
$out = @()

function Try-Config($path) {
    $txt = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::GetEncoding(65001))
    $clean = [regex]::Replace($txt, '(?m)^\s*//.*$', '')
    try { return ($clean | ConvertFrom-Json) } catch { return $null }
}

$files = @(
  "$p\config_jiangsu_fujian.json",
  "$p\repo_28_*.json",
  "$p\repo_64_*.json",
  "$p\repo_32_config.json",
  "$p\repo_78_merged.json",
  "$p\repo_66_config.json",
  "$p\repo_03_health.json",
  "$p\repo_76_tvbox.json"
)
foreach ($pattern in $files) {
  foreach ($f in (Get-ChildItem $pattern -ErrorAction SilentlyContinue)) {
    $j = Try-Config $f.FullName
    if ($null -eq $j) { $out += "FILE $($f.Name) : INVALID JSON"; continue }
    $keys = @($j.PSObject.Properties.Name) -join ','
    $sites = @($j.sites).Count; $urls = @($j.urls).Count; $lives = @($j.lives).Count
    $out += "FILE $($f.Name) size=$($f.Length) keys=[$keys] sites=$sites urls=$urls lives=$lives"
    if ($sites -gt 0) { $out += "  site0: $(@($j.sites)[0] | ConvertTo-Json -Compress -Depth 5)" }
    if ($lives -gt 0) { $out += "  live0: $(@($j.lives)[0] | ConvertTo-Json -Compress -Depth 5)" }
  }
}

foreach ($pattern in @("$p\gh_live.txt", "$p\repo_33_live.m3u", "$p\repo_34_live.txt", "$p\repo_54_live.m3u", "$p\repo_55_live.txt", "$p\repo_82_live.txt")) {
  foreach ($f in (Get-ChildItem $pattern -ErrorAction SilentlyContinue)) {
    $lines = @([System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::GetEncoding(65001)))
    $out += "LIVEFILE $($f.Name) lines=$($lines.Count)"
    $out += ($lines | Select-Object -First 8 | ForEach-Object { "  $_" })
  }
}

$out | Out-File 'C:\NAS\SynologyDrive\Demo\TV\inspect2_result.txt' -Encoding UTF8
"lines=$($out.Count)"
