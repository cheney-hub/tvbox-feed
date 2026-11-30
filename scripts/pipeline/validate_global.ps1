$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'output'
$res = @()
foreach ($name in @('tvbox_config_global.json', 'tvbox_live_global.json', 'tvbox_config_global_byline.json', 'tvbox_config_clean.json', 'tvbox_live_clean.json', 'tvbox_config_clean_byline.json')) {
  $path = "$out\$name"
  $j = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
  $sites = @($j.sites).Count
  $lives = @($j.lives).Count
  $keys = @($j.sites | ForEach-Object { [string]$_.key })
  $dup = @($keys | Group-Object | Where-Object { $_.Count -gt 1 })
  $bad = @($j.lives | Where-Object { [string]$_.url -notmatch '^(https?|rtmps?)://' })
  $res += "$name sites=$sites lives=$lives duplicate_site_keys=$($dup.Count) illegal_live_urls=$($bad.Count)"
}
foreach ($name in @('global_tv_verified.m3u', 'global_tv_verified.txt', 'global_tv_verified_byname.txt', 'live_all_verified_global.txt', 'live_all_verified_global_byname.txt', 'live_all_verified_global_byline.txt', 'live_clean.txt', 'live_clean_byname.txt', 'live_clean_byline.txt')) {
  $path = "$out\$name"
  $res += "$name lines=$((Get-Content $path -Encoding UTF8).Count) bytes=$((Get-Item $path).Length)"
}
foreach ($name in @('live_verified_byline.txt', 'live_clean_byline.txt', 'live_all_verified_global_byline.txt')) {
  $path = "$out\$name"
  if (Test-Path $path) {
    $groups = @(Get-Content $path -Encoding UTF8 | Where-Object { $_ -match ',#genre#$' })
    $typed = @($groups | Where-Object { $_ -match '^\[[^\]]+\]' })
    $res += "$name genre_groups=$($groups.Count) media_typed_groups=$($typed.Count)"
  }
}
$res
