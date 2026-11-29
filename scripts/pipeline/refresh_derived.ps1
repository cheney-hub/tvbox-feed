param(
  [string]$CleanUrl = 'https://YOUR_HOST/live_clean_byline.txt',
  [string]$GlobalUrl = 'https://YOUR_HOST/live_all_verified_global_byline.txt'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pipeline = "$root\scripts\pipeline"

$steps = @(
  'filter_non_tv.ps1',
  'export_clean.ps1',
  'export_global.ps1',
  'validate_global.ps1'
)
foreach ($s in $steps) {
  "==> $s"
  if ($s -eq 'export_clean.ps1') {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\$s" -Url $CleanUrl
  } elseif ($s -eq 'export_global.ps1') {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\$s" -Url $GlobalUrl
  } else {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\$s"
  }
  if ($LASTEXITCODE -ne 0) { throw "step failed: $s (exit $LASTEXITCODE)" }
}
"derived outputs refreshed"
