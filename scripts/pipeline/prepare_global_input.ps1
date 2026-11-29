$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$parsed = Get-Content "$root\sources\global_channels.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$channels = @($parsed)

$v = Get-Content "$root\sources\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$vurls = @{}
foreach ($l in $v.lives) { $vurls[[string]$l.url] = $true }
$rec = "$root\sources\recheck_recovered.tsv"
if (Test-Path $rec) {
  foreach ($r in (Get-Content $rec -Encoding UTF8)) {
    $p = $r -split "`t", 3
    if ($p.Count -ge 3) { $vurls[$p[2]] = $true }
  }
}

$new = @($channels | Where-Object {
  $u = [string]$_.url
  $u -notmatch '[\[\]]' -and -not $vurls.ContainsKey($u)
})
$lives = @($new | ForEach-Object { [ordered]@{ name = [string]$_.name; url = [string]$_.url } })
$out = [ordered]@{ name = 'global candidates'; lives = $lives }
[System.IO.File]::WriteAllText("$root\sources\global_new_final.json", ($out | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
"prepared candidates: $($lives.Count)"
