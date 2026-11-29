param(
  [string]$InputJson = 'sources\live_final.json',
  [string]$VerifiedJson = 'sources\live_verified.json',
  [string]$CheckTsv = 'sources\stream_check.tsv',
  [string]$ReportFile = 'reports\verify_result.txt',
  [string]$ProbeDir = 'sources\stream_probe'
)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
foreach ($name in @('InputJson', 'VerifiedJson', 'CheckTsv', 'ReportFile', 'ProbeDir')) {
  $v = Get-Variable $name -ValueOnly
  if (-not [System.IO.Path]::IsPathRooted($v)) { Set-Variable $name -Value (Join-Path $root $v) }
}
$probeDir = $ProbeDir
New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
Get-ChildItem $probeDir -File | Remove-Item -Force -ErrorAction SilentlyContinue

$final = Get-Content $InputJson -Raw -Encoding UTF8 | ConvertFrom-Json
$items = @($final.lives)
$uaDefault = 'okhttp/3.12.1'

function Convert-PathCurl([string]$p) { return ($p -replace '\\', '/') }
function Get-HttpCode([string]$hdrFile) {
  if (-not (Test-Path $hdrFile)) { return 0 }
  $codes = @(Get-Content $hdrFile -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^HTTP/\S+\s+(\d{3})' } | ForEach-Object { [int]$matches[1] })
  if ($codes.Count) { return $codes[$codes.Count - 1] }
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

# ---------- stage 1: probe every final URL ----------
$sb = New-Object System.Text.StringBuilder
$map = New-Object System.Text.StringBuilder
$i = 0
foreach ($l in $items) {
  $i++
  $idx = '{0:d5}' -f $i
  $ua = if ($l.ua) { [string]$l.ua } else { $uaDefault }
  [void]$sb.AppendLine("url = `"$($l.url)`"")
  [void]$sb.AppendLine("output = `"$(Convert-PathCurl $probeDir)/p$idx.bin`"")
  [void]$sb.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/p$idx.hdr`"")
  [void]$sb.AppendLine('range = 0-16383')
  [void]$sb.AppendLine('max-time = 12')
  [void]$sb.AppendLine('connect-timeout = 6')
  [void]$sb.AppendLine('location')
  [void]$sb.AppendLine('insecure')
  [void]$sb.AppendLine("user-agent = `"$ua`"")
  [void]$sb.AppendLine('next')
  [void]$map.AppendLine("$idx`t$($l.name)`t$($l.url)`t$ua")
}
$cfg1 = "$probeDir\stage1.cfg"
[System.IO.File]::WriteAllText($cfg1, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText("$probeDir\map.tsv", $map.ToString(), (New-Object System.Text.UTF8Encoding($false)))
& curl.exe -sS -g --parallel --parallel-max 80 -K $cfg1 2> "$probeDir\stage1.log"

$rows = @(Get-Content "$probeDir\map.tsv" -Encoding UTF8)
$results = New-Object System.Collections.ArrayList
$hls = New-Object System.Collections.ArrayList
foreach ($row in $rows) {
  $p = $row -split "`t", 4
  if ($p.Count -lt 3) { continue }
  $idx = $p[0]; $nm = $p[1]; $url = $p[2]; $ua = if ($p.Count -gt 3) { $p[3] } else { $uaDefault }
  $bodyFile = "$probeDir\p$idx.bin"
  $hdrFile = "$probeDir\p$idx.hdr"
  $code = Get-HttpCode $hdrFile
  $raw = @()
  if (Test-Path $bodyFile) { $raw = [System.IO.File]::ReadAllBytes($bodyFile) }
  $len = $raw.Count
  $head = if ($len -gt 0) { [System.Text.Encoding]::GetEncoding(65001).GetString($raw[0..([Math]::Min(511, $len - 1))]) } else { '' }
  $status = 'fail'; $kind = ''
  if ($code -in 200, 206 -and $len -gt 0) {
    if ($head -match '(?i)#EXTM3U') {
      $status = 'pending'; $kind = 'hls'
      [void]$hls.Add([pscustomobject]@{ idx = $idx; name = $nm; url = $url; ua = $ua; body = $head })
    } elseif (Test-Magic $raw) {
      $status = 'ok'; $kind = 'binary'
    } elseif ($head -match '(?i)^\s*<(html|!doctype|script)' -or $head -match '(?i)<title') {
      $status = 'fail'; $kind = 'html'
    } elseif ($head -match '(?i)^\s*[\[{]') {
      $status = 'fail'; $kind = 'json'
    } elseif ($len -ge 2048) {
      $status = 'ok'; $kind = 'data'
    } else {
      $status = 'fail'; $kind = 'short'
    }
  } elseif ($code -eq 0) { $status = 'fail'; $kind = 'timeout' }
  else { $status = 'fail'; $kind = "http$code" }
  [void]$results.Add([pscustomobject]@{ idx = $idx; name = $nm; url = $url; ua = $ua; status = $status; kind = $kind; bytes = $len })
}

# ---------- stage 2: HLS manifest -> first media segment ----------
$sb2 = New-Object System.Text.StringBuilder
$map2 = New-Object System.Text.StringBuilder
$k = 0
foreach ($h in $hls) {
  $k++
  $tag = '{0:d5}' -f $k
  $target = ''
  $isVariant = $false
  foreach ($line in ($h.body -split "`r?`n")) {
    $s = $line.Trim()
    if (-not $s -or $s.StartsWith('#')) { continue }
    $target = Resolve-Url $s $h.url
    break
  }
  if ($h.body -match '#EXT-X-STREAM-INF') { $isVariant = $true }
  if (-not $target) { continue }
  [void]$sb2.AppendLine("url = `"$target`"")
  [void]$sb2.AppendLine("output = `"$(Convert-PathCurl $probeDir)/s$tag.bin`"")
  [void]$sb2.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/s$tag.hdr`"")
  [void]$sb2.AppendLine('range = 0-32767')
  [void]$sb2.AppendLine('max-time = 12')
  [void]$sb2.AppendLine('connect-timeout = 6')
  [void]$sb2.AppendLine('location')
  [void]$sb2.AppendLine('insecure')
  [void]$sb2.AppendLine("user-agent = `"$($h.ua)`"")
  [void]$sb2.AppendLine('next')
  [void]$map2.AppendLine("$tag`t$($h.idx)`t$($h.name)`t$($h.url)`t$target`t$isVariant")
}
if ($k -gt 0) {
  $cfg2 = "$probeDir\stage2.cfg"
  [System.IO.File]::WriteAllText($cfg2, $sb2.ToString(), (New-Object System.Text.UTF8Encoding($false)))
  [System.IO.File]::WriteAllText("$probeDir\map2.tsv", $map2.ToString(), (New-Object System.Text.UTF8Encoding($false)))
  & curl.exe -sS -g --parallel --parallel-max 80 -K $cfg2 2> "$probeDir\stage2.log"

  $lookup = @{}
  foreach ($r in $results) { $lookup[$r.idx] = $r }
  foreach ($row in (Get-Content "$probeDir\map2.tsv" -Encoding UTF8)) {
    $p = $row -split "`t", 6
    if ($p.Count -lt 5) { continue }
    $tag = $p[0]; $orig = $p[1]; $variant = ($p[5] -eq 'True')
    $bodyFile = "$probeDir\s$tag.bin"
    $code = Get-HttpCode "$probeDir\s$tag.hdr"
    $raw = @()
    if (Test-Path $bodyFile) { $raw = [System.IO.File]::ReadAllBytes($bodyFile) }
    $len = $raw.Count
    $head = if ($len -gt 0) { [System.Text.Encoding]::GetEncoding(65001).GetString($raw[0..([Math]::Min(255, $len - 1))]) } else { '' }
    if ($code -in 200, 206 -and $len -gt 0) {
      if (Test-Magic $raw) { $lookup[$orig].status = 'ok'; $lookup[$orig].kind = 'hls+segment' }
      elseif ($head -match '(?i)#EXTM3U') {
        $lookup[$orig].status = 'pending'; $lookup[$orig].kind = 'hls+variant'
      } elseif ($len -ge 1024 -and $head -notmatch '(?i)<(html|!doctype)') {
        $lookup[$orig].status = 'ok'; $lookup[$orig].kind = 'hls+data'
      } else { $lookup[$orig].status = 'fail'; $lookup[$orig].kind = 'hls+empty' }
    } else { $lookup[$orig].status = 'fail'; $lookup[$orig].kind = "hls+$code" }
  }
}

# ---------- stage 3: resolve variant playlists (one more segment probe) ----------
$variants = @($results | Where-Object { $_.status -eq 'pending' -and $_.kind -eq 'hls+variant' })
if ($variants.Count -gt 0) {
  $sb3 = New-Object System.Text.StringBuilder
  $map3 = New-Object System.Text.StringBuilder
  $k = 0
  foreach ($v in $variants) {
    $k++
    $tag = '{0:d5}' -f $k
    $body = ''
    $hidx = $v.idx
    $hm = @(Get-Content "$probeDir\map2.tsv" -Encoding UTF8 | Where-Object { ($_ -split "`t",6)[1] -eq $hidx })
    if ($hm.Count -eq 0) { continue }
    $segUrl = ($hm[0] -split "`t",6)[4]
    $segFile = "$probeDir\s$(($hm[0] -split "`t",6)[0]).bin"
    if (Test-Path $segFile) {
      $br = [System.IO.File]::ReadAllBytes($segFile)
      if ($br.Length -gt 0) { $body = [System.Text.Encoding]::GetEncoding(65001).GetString($br[0..([Math]::Min(4095,$br.Length-1))]) }
    }
    $target = ''
    foreach ($line in ($body -split "`r?`n")) {
      $s = $line.Trim()
      if (-not $s -or $s.StartsWith('#')) { continue }
      $target = Resolve-Url $s $segUrl
      break
    }
    if (-not $target) { continue }
    [void]$sb3.AppendLine("url = `"$target`"")
    [void]$sb3.AppendLine("output = `"$(Convert-PathCurl $probeDir)/v$tag.bin`"")
    [void]$sb3.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/v$tag.hdr`"")
    [void]$sb3.AppendLine('range = 0-32767')
    [void]$sb3.AppendLine('max-time = 12')
    [void]$sb3.AppendLine('connect-timeout = 6')
    [void]$sb3.AppendLine('location')
    [void]$sb3.AppendLine('insecure')
    [void]$sb3.AppendLine("user-agent = `"$($v.ua)`"")
    [void]$sb3.AppendLine('next')
    [void]$map3.AppendLine("$tag`t$hidx")
  }
  if ($k -gt 0) {
    [System.IO.File]::WriteAllText("$probeDir\stage3.cfg", $sb3.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText("$probeDir\map3.tsv", $map3.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    & curl.exe -sS -g --parallel --parallel-max 80 -K "$probeDir\stage3.cfg" 2> "$probeDir\stage3.log"
    $lookup = @{}
    foreach ($r in $results) { $lookup[$r.idx] = $r }
    foreach ($row in (Get-Content "$probeDir\map3.tsv" -Encoding UTF8)) {
      $p = $row -split "`t",2
      $f = "$probeDir\v$($p[0]).bin"
      $raw = @()
      if (Test-Path $f) { $raw = [System.IO.File]::ReadAllBytes($f) }
      if ((Get-HttpCode "$probeDir\v$($p[0]).hdr") -in 200,206 -and (Test-Magic $raw)) {
        $lookup[$p[1]].status = 'ok'; $lookup[$p[1]].kind = 'hls+variant+segment'
      } else {
        $lookup[$p[1]].status = 'fail'; $lookup[$p[1]].kind = 'hls+variant+fail'
      }
    }
  }
}

# ---------- outputs ----------
$good = @($results | Where-Object { $_.status -eq 'ok' })
$bad = @($results | Where-Object { $_.status -eq 'fail' })
$pending = @($results | Where-Object { $_.status -eq 'pending' })
$lines = New-Object System.Text.StringBuilder
foreach ($r in $results) { [void]$lines.AppendLine("$($r.idx)`t$($r.status)`t$($r.kind)`t$($r.bytes)`t$($r.name)`t$($r.url)") }
[System.IO.File]::WriteAllText($CheckTsv, $lines.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$goodLives = New-Object System.Collections.ArrayList
$seen = @{}
foreach ($r in $good) {
  $k = $r.url.ToLowerInvariant()
  if ($seen.ContainsKey($k)) { continue }
  $seen[$k] = $true
  $o = [ordered]@{ name = $r.name; type = 0; url = $r.url }
  if ($r.ua -and $r.ua -ne $uaDefault) { $o.ua = $r.ua }
  [void]$goodLives.Add([pscustomobject]$o)
}
$out = [ordered]@{ name = 'verified live streams'; lives = $goodLives.ToArray(); sites = @() }
[System.IO.File]::WriteAllText($VerifiedJson, ($out | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "final urls probed: $($results.Count)",
  "ok (stream bytes confirmed): $($good.Count)",
  "failed: $($bad.Count)",
  "unresolved HLS variants: $($pending.Count)",
  "--- failure breakdown ---",
  @($bad | Group-Object kind | Sort-Object Count -Descending | ForEach-Object { "  $($_.Name)=$($_.Count)" }),
  "--- ok breakdown ---",
  @($good | Group-Object kind | Sort-Object Count -Descending | ForEach-Object { "  $($_.Name)=$($_.Count)" }),
  "outputs: live_verified.json / stream_check.tsv"
)
[System.IO.File]::WriteAllLines($ReportFile, $report, (New-Object System.Text.UTF8Encoding($false)))
$report
