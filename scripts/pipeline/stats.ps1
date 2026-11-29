$ErrorActionPreference='Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$p="$root\output\tvbox_config_verified.json"
$j=[System.IO.File]::ReadAllText($p,[System.Text.Encoding]::GetEncoding(65001)) | ConvertFrom-Json
$res=@()
$siteTypes=@($j.sites | Group-Object { [string]$_.type } | ForEach-Object { "type=$($_.Name):$($_.Count)" })
$liveTypes=@($j.lives | Group-Object { [string]$_.type } | ForEach-Object { "type=$($_.Name):$($_.Count)" })
$res+='SITE TYPES: '+($siteTypes -join ', ')
$res+='LIVE TYPES: '+($liveTypes -join ', ')
$res+='LIVE NAMES (first 30): '+((@($j.lives | Select-Object -First 30 | ForEach-Object { $_.name })) -join ' | ')
$res+='LIVE URLS (first 10):'
$res+=@($j.lives | Select-Object -First 10 | ForEach-Object { "  $($_.name) => $($_.url)" })
$res+='SITE API SAMPLES (first 10):'
$res+=@($j.sites | Select-Object -First 10 | ForEach-Object { "  $($_.key) => $($_.api)" })
$res | Out-File "$root\stats_result.txt" -Encoding UTF8
$res
