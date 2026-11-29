$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$probeDir = "$dir\recheck_probe"
New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
Get-ChildItem $probeDir -File | Remove-Item -Force -ErrorAction SilentlyContinue

$rows = @(Get-Content "$dir\stream_check.tsv" -Encoding UTF8 | Where-Object { $_ -match "`ttimeout`t" })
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
  try {
    $b = [uri]$base
    if ($u.StartsWith('/')) { return $b.Scheme + '://' + $b.Authority + $u.Trim() }
    $slash = $b.AbsoluteUri.LastIndexOf('/')
    if ($slash -ge 0) { return $b.AbsoluteUri.Substring(0, $slash + 1) + $u.Trim() }
  } catch {}
  return ''
}

$sb = New-Object System.Text.StringBuilder
foreach ($t in $targets) {
  [void]$sb.AppendLine("url = `"$($t.url)`"")
  [void]$sb.AppendLine("output = `"$(Convert-PathCurl $probeDir)/r$($t.idx).bin`"")
  [void]$sb.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/r$($t.idx).hdr`"")
  [void]$sb.AppendLine('range = 0-16383')
  [void]$sb.AppendLine('max-time = 18')
  [void]$sb.AppendLine('connect-timeout = 10')
  [void]$sb.AppendLine('location')
  [void]$sb.AppendLine('insecure')
  [void]$sb.AppendLine('user-agent = "okhttp/3.12.1"')
  [void]$sb.AppendLine('next')
}
$cfg = "$dir\recheck.cfg"
[System.IO.File]::WriteAllText($cfg, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
& curl.exe -sS --parallel --parallel-max 25 -K $cfg 2> "$dir\recheck.log"

$hls = New-Object System.Collections.ArrayList
$recovered = New-Object System.Collections.ArrayList
foreach ($t in $targets) {
  $body = "$probeDir\r$($t.idx).bin"
  $raw = @()
  if (Test-Path $body) { $raw = [System.IO.File]::ReadAllBytes($body) }
  $len = $raw.Count
  $code = Get-HttpCode "$probeDir\r$($t.idx).hdr"
  $head = if ($len -gt 0) { [System.Text.Encoding]::GetEncoding(65001).GetString($raw[0..([Math]::Min(511,$len-1))]) } else { '' }
  if ($code -in 200,206 -and $len -gt 0) {
    if ($head -match '(?i)#EXTM3U') { [void]$hls.Add($t) }
    elseif (Test-Magic $raw) { [void]$recovered.Add($t) }
    elseif ($head -notmatch '(?i)<(html|!doctype)' -and $len -ge 2048) { [void]$recovered.Add($t) }
  }
}

if ($hls.Count -gt 0) {
  $sb2 = New-Object System.Text.StringBuilder
  foreach ($h in $hls) {
    $body = "$probeDir\r$($h.idx).bin"
    $br = [System.IO.File]::ReadAllBytes($body)
    $txt = [System.Text.Encoding]::GetEncoding(65001).GetString($br[0..([Math]::Min(8191,$br.Length-1))])
    $target = ''
    foreach ($line in ($txt -split "`r?`n")) {
      $s = $line.Trim()
      if (-not $s -or $s.StartsWith('#')) { continue }
      $target = Resolve-Url $s $h.url
      break
    }
    if (-not $target) { continue }
    [void]$sb2.AppendLine("url = `"$target`"")
    [void]$sb2.AppendLine("output = `"$(Convert-PathCurl $probeDir)/s$($h.idx).bin`"")
    [void]$sb2.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/s$($h.idx).hdr`"")
    [void]$sb2.AppendLine('range = 0-32767')
    [void]$sb2.AppendLine('max-time = 18')
    [void]$sb2.AppendLine('connect-timeout = 10')
    [void]$sb2.AppendLine('location')
    [void]$sb2.AppendLine('insecure')
    [void]$sb2.AppendLine('user-agent = "okhttp/3.12.1"')
    [void]$sb2.AppendLine('next')
  }
  $cfg2 = "$dir\recheck_hls.cfg"
  [System.IO.File]::WriteAllText($cfg2, $sb2.ToString(), (New-Object System.Text.UTF8Encoding($false)))
  & curl.exe -sS --parallel --parallel-max 25 -K $cfg2 2> "$dir\recheck_hls.log"
  foreach ($h in $hls) {
    $f = "$probeDir\s$($h.idx).bin"
    if (-not (Test-Path $f)) { continue }
    $raw = [System.IO.File]::ReadAllBytes($f)
    if ((Get-HttpCode "$probeDir\s$($h.idx).hdr") -in 200,206 -and (Test-Magic $raw)) { [void]$recovered.Add($h) }
  }
}

$sb3 = New-Object System.Text.StringBuilder
foreach ($r in $recovered) { [void]$sb3.AppendLine("$($r.idx)`t$($r.name)`t$($r.url)") }
[System.IO.File]::WriteAllText("$dir\recheck_recovered.tsv", $sb3.ToString(), (New-Object System.Text.UTF8Encoding($false)))
$report = @(
  "timeout targets rechecked: $($targets.Count)",
  "recovered streams: $($recovered.Count)",
  "still dead: $($targets.Count - $recovered.Count)"
)
[System.IO.File]::WriteAllLines("$root\reports\recheck_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
