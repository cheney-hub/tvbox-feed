$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$probeDir = "$dir\global_pending_probe"
New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
Get-ChildItem $probeDir -File | Remove-Item -Force -ErrorAction SilentlyContinue

$rows = @(Get-Content "$dir\global_stream_check.tsv" -Encoding UTF8 | Where-Object { ($_ -split "`t", 6)[1] -eq 'pending' })
$targets = New-Object System.Collections.ArrayList
foreach ($row in $rows) {
  $p = $row -split "`t", 6
  if ($p.Count -ge 6) { [void]$targets.Add([pscustomobject]@{ idx = $p[0]; name = $p[4]; url = $p[5] }) }
}
function Convert-PathCurl([string]$p) { return ($p -replace '\\', '/') }
function Get-HttpCode([string]$f) {
  if (-not (Test-Path $f)) { return 0 }
  $c = @(Get-Content $f -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^HTTP/\S+\s+(\d{3})' } | ForEach-Object { [int]$matches[1] })
  if ($c.Count) { return $c[$c.Count - 1] }
  return 0
}
function Test-Magic([byte[]]$b) {
  if ($b.Length -lt 4) { return $false }
  if ($b[0] -eq 0x47 -and ($b.Length -lt 188 -or $b[188] -eq 0x47)) { return $true }
  if ($b[0] -eq 0x46 -and $b[1] -eq 0x4C -and $b[2] -eq 0x56) { return $true }
  if ($b.Length -ge 12 -and $b[4] -eq 0x66 -and $b[5] -eq 0x74 -and $b[6] -eq 0x79 -and $b[7] -eq 0x70) { return $true }
  return $false
}
function Resolve-Url([string]$u, [string]$base) {
  if ($u -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $u.Trim() }
  if ($u.StartsWith('//')) { return 'https:' + $u.Trim() }
  try {
    $b = [uri]$base
    if ($u.StartsWith('/')) { return $b.Scheme + '://' + $b.Authority + $u.Trim() }
    $slash = $b.AbsoluteUri.LastIndexOf('/')
    if ($slash -ge 0) { return $b.AbsoluteUri.Substring(0, $slash + 1) + $u.Trim() }
  } catch {}
  return ''
}
function Get-FirstUrl([string]$file, [string]$base) {
  if (-not (Test-Path $file)) { return '' }
  $br = [System.IO.File]::ReadAllBytes($file)
  if ($br.Length -eq 0) { return '' }
  $txt = [System.Text.Encoding]::GetEncoding(65001).GetString($br[0..([Math]::Min(16383, $br.Length - 1))])
  foreach ($line in ($txt -split "`r?`n")) {
    $s = $line.Trim()
    if (-not $s -or $s.StartsWith('#')) { continue }
    $r = Resolve-Url $s $base
    if ($r) { return $r }
  }
  return ''
}
function Write-CurlCfg([string]$path, [System.Collections.IEnumerable]$jobs, [string]$prefix) {
  $sb = New-Object System.Text.StringBuilder
  $n = 0
  foreach ($j in $jobs) {
    if ($n -gt 0) { [void]$sb.AppendLine('next') }
    $n++
    [void]$sb.AppendLine("url = `"$($j.url)`"")
    [void]$sb.AppendLine("output = `"$(Convert-PathCurl $probeDir)/$prefix$($j.tag).bin`"")
    [void]$sb.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/$prefix$($j.tag).hdr`"")
    [void]$sb.AppendLine('range = 0-32767')
    [void]$sb.AppendLine('max-time = 18')
    [void]$sb.AppendLine('connect-timeout = 10')
    [void]$sb.AppendLine('location')
    [void]$sb.AppendLine('insecure')
    [void]$sb.AppendLine('user-agent = "okhttp/3.12.1"')
  }
  [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
}
function Probe([string]$cfg, [string]$log) {
  & curl.exe -sS -g --parallel --parallel-max 25 -K $cfg 2> $log
}

$recovered = New-Object System.Collections.ArrayList
$stage1 = New-Object System.Collections.ArrayList
foreach ($t in $targets) { [void]$stage1.Add([pscustomobject]@{ tag = $t.idx; idx = $t.idx; name = $t.name; url = $t.url }) }
Write-CurlCfg "$probeDir\s1.cfg" $stage1 'a'
Probe "$probeDir\s1.cfg" "$probeDir\s1.log"

$stage2 = New-Object System.Collections.ArrayList
foreach ($t in $stage1) {
  $f = "$probeDir\a$($t.tag).bin"
  if ((Get-HttpCode "$probeDir\a$($t.tag).hdr") -notin 200, 206) { continue }
  $raw = @()
  if (Test-Path $f) { $raw = [System.IO.File]::ReadAllBytes($f) }
  if (Test-Magic $raw) { [void]$recovered.Add($t); continue }
  $target = Get-FirstUrl $f $t.url
  if ($target) { [void]$stage2.Add([pscustomobject]@{ tag = $t.tag; idx = $t.idx; name = $t.name; url = $target; orig = $t.url }) }
}
Write-CurlCfg "$probeDir\s2.cfg" $stage2 'b'
Probe "$probeDir\s2.cfg" "$probeDir\s2.log"

$stage3 = New-Object System.Collections.ArrayList
foreach ($t in $stage2) {
  $f = "$probeDir\b$($t.tag).bin"
  if ((Get-HttpCode "$probeDir\b$($t.tag).hdr") -notin 200, 206) { continue }
  $raw = @()
  if (Test-Path $f) { $raw = [System.IO.File]::ReadAllBytes($f) }
  if (Test-Magic $raw) { [void]$recovered.Add([pscustomobject]@{ tag = $t.tag; idx = $t.idx; name = $t.name; url = $t.orig }); continue }
  $target = Get-FirstUrl $f $t.url
  if ($target) { [void]$stage3.Add([pscustomobject]@{ tag = $t.tag; idx = $t.idx; name = $t.name; url = $target; orig = $t.orig }) }
}
Write-CurlCfg "$probeDir\s3.cfg" $stage3 'c'
Probe "$probeDir\s3.cfg" "$probeDir\s3.log"

foreach ($t in $stage3) {
  $f = "$probeDir\c$($t.tag).bin"
  if ((Get-HttpCode "$probeDir\c$($t.tag).hdr") -notin 200, 206) { continue }
  $raw = @()
  if (Test-Path $f) { $raw = [System.IO.File]::ReadAllBytes($f) }
  if (Test-Magic $raw) { [void]$recovered.Add([pscustomobject]@{ tag = $t.tag; idx = $t.idx; name = $t.name; url = $t.orig }) }
}

$sb = New-Object System.Text.StringBuilder
$seen = @{}
foreach ($r in $recovered) {
  if ($seen.ContainsKey($r.url)) { continue }
  $seen[$r.url] = $true
  [void]$sb.AppendLine("$($r.idx)`t$($r.name)`t$($r.url)")
}
[System.IO.File]::WriteAllText("$dir\global_pending_recovered.tsv", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
$report = @(
  "pending targets: $($targets.Count)",
  "stage2 urls: $($stage2.Count)",
  "stage3 urls: $($stage3.Count)",
  "recovered streams: $(@($seen.Keys).Count)"
)
[System.IO.File]::WriteAllLines("$root\reports\recheck_global_pending_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
