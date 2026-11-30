param(
  [string]$TypeJson = 'sources\live_type.json',
  [string]$InputJson = '',
  [int]$WaitSeconds = 12,
  [int]$Parallel = 48,
  [int]$MaxTime = 5,
  [int]$ConnectTimeout = 3,
  [int]$ChunkSize = 600
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$probeDir = "$dir\type_probe"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$ua = 'okhttp/3.12.1'

New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
Get-ChildItem $probeDir -File | Remove-Item -Force -ErrorAction SilentlyContinue

function Convert-PathCurl([string]$p) { return ($p -replace '\\', '/') }
function Get-HttpCode([string]$f) {
  if (-not (Test-Path $f)) { return 0 }
  $codes = @(Get-Content $f -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^HTTP/\S+\s+(\d{3})' } | ForEach-Object { [int]$matches[1] })
  if ($codes.Count) { return $codes[$codes.Count - 1] }
  return 0
}
function Get-HeaderValue([string]$f, [string]$name) {
  if (-not (Test-Path $f)) { return '' }
  foreach ($line in (Get-Content $f -Encoding UTF8 -ErrorAction SilentlyContinue)) {
    if ($line -match "^$name`:\s*(.+)$") { return $matches[1].Trim() }
  }
  return ''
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
function Get-ManifestInfo([string]$body) {
  $seq = ''
  $end = ''
  $ptype = ''
  $isVariant = ($body -match '(?i)#EXT-X-STREAM-INF')
  if ($body -match '(?i)#EXT-X-MEDIA-SEQUENCE:(\d+)') { $seq = $matches[1] }
  if ($body -match '(?i)#EXT-X-PLAYLIST-TYPE:(\w+)') { $ptype = $matches[1].ToUpperInvariant() }
  if ($body -match '(?i)#EXT-X-ENDLIST') { $end = 'yes' }
  $urls = @()
  foreach ($line in ($body -split "`r?`n")) {
    $s = $line.Trim()
    if ($s -and -not $s.StartsWith('#')) { $urls += $s }
  }
  return [pscustomobject]@{ seq = $seq; end = $end; ptype = $ptype; isVariant = $isVariant; urls = $urls }
}
function Clear-ProbePayloads {
  Get-ChildItem $probeDir -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^f\d{5}\.(bin|hdr)$' } |
    Remove-Item -Force -ErrorAction SilentlyContinue
}
function Get-Snapshot([string]$body, [string]$baseUrl) {
  $info = Get-ManifestInfo $body
  $abs = @()
  foreach ($u in $info.urls) { $abs += (Resolve-Url $u $baseUrl) }
  $sig = ($abs -join "`n")
  return [pscustomobject]@{ seq = $info.seq; end = $info.end; ptype = $info.ptype; count = $abs.Count; first = if ($abs.Count) { $abs[0] } else { '' }; sig = $sig; hash = $sig.GetHashCode() }
}
function Invoke-FetchBatch([System.Collections.IEnumerable]$batch) {
  $sb = New-Object System.Text.StringBuilder
  $map = New-Object System.Text.StringBuilder
  $k = 0
  foreach ($b in $batch) {
    $k++
    if ($k -gt 1) { [void]$sb.AppendLine('next') }
    $tag = '{0:d5}' -f $k
    [void]$sb.AppendLine("url = `"$($b.url)`"")
    [void]$sb.AppendLine("output = `"$(Convert-PathCurl $probeDir)/f$tag.bin`"")
    [void]$sb.AppendLine("dump-header = `"$(Convert-PathCurl $probeDir)/f$tag.hdr`"")
    [void]$sb.AppendLine('max-filesize = 262144')
    [void]$sb.AppendLine("max-time = $MaxTime")
    [void]$sb.AppendLine("connect-timeout = $ConnectTimeout")
    [void]$sb.AppendLine('location')
    [void]$sb.AppendLine('insecure')
    [void]$sb.AppendLine("user-agent = `"$ua`"")
    [void]$map.AppendLine("$tag`t$($b.key)`t$($b.url)")
  }
  if ($k -eq 0) { return @() }
  $cfg = "$probeDir\fetch.cfg"
  [System.IO.File]::WriteAllText($cfg, $sb.ToString(), $utf8)
  [System.IO.File]::WriteAllText("$probeDir\fetch_map.tsv", $map.ToString(), $utf8)
  & curl.exe -sS -g --parallel --parallel-max $Parallel -K $cfg 2> "$probeDir\fetch.log"
  return @(Get-Content "$probeDir\fetch_map.tsv" -Encoding UTF8)
}

# ---------- inputs ----------
$inputFile = if ($InputJson) {
  if ([System.IO.Path]::IsPathRooted($InputJson)) { $InputJson } else { Join-Path $root $InputJson }
} else {
  "$dir\global_all_verified.json"
}
if (Test-Path $inputFile) {
  $parsed = Get-Content $inputFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $all = @($parsed.lives)
} else {
  $all = @()
  foreach ($f in @('live_verified.json', 'global_verified.json')) {
    if (-not (Test-Path "$dir\$f")) { continue }
    $v = Get-Content "$dir\$f" -Raw -Encoding UTF8 | ConvertFrom-Json
    $all += @($v.lives)
  }
}
$seenUrl = @{}
$items = @()
foreach ($l in $all) {
  $u = [string]$l.url
  if (-not $u -or $seenUrl.ContainsKey($u)) { continue }
  $seenUrl[$u] = $true
  $items += [pscustomobject]@{ key = $u; url = $u; name = [string]$l.name }
}
"unique lives to classify: $($items.Count)"

# ---------- round 1: fetch all (chunked to bound disk usage) ----------
$state = @{}
$firstBatch = @()
$drillQueue = @()
for ($i = 0; $i -lt $items.Count; $i += $ChunkSize) {
  "round1 $($i + 1)-$([Math]::Min($i + $ChunkSize, $items.Count)) / $($items.Count)"
  $rows1 = Invoke-FetchBatch @($items | Select-Object -Skip $i -First $ChunkSize)
  foreach ($row in $rows1) {
  $p = $row -split "`t", 3
  if ($p.Count -lt 3) { continue }
  $tag = $p[0]; $key = $p[1]; $url = $p[2]
  $bodyFile = "$probeDir\f$tag.bin"
  $hdrFile = "$probeDir\f$tag.hdr"
  $code = Get-HttpCode $hdrFile
  $body = ''
  if (Test-Path $bodyFile) {
    $bytes = [System.IO.File]::ReadAllBytes($bodyFile)
    if ($bytes.Count) { $body = [System.Text.Encoding]::GetEncoding(65001).GetString($bytes[0..([Math]::Min(4095, $bytes.Count - 1))]) }
  }
  $rec = [pscustomobject]@{ key = $key; url = $url; code = $code; body = $body; hdr = $hdrFile; finalUrl = $url; type = ''; evidence = ''; snap = $null }
  if ($code -in 200, 206 -and $body -match '(?i)#EXTM3U') {
    $info = Get-ManifestInfo $body
    if ($info.isVariant -and $info.urls.Count) {
      $target = Resolve-Url $info.urls[0] $url
      $rec.evidence = 'variant'
      $rec.finalUrl = $target
      $drillQueue += [pscustomobject]@{ key = $key; url = $target; level = 1 }
    } else {
      $snap = Get-Snapshot $body $url
      $rec.finalUrl = $url
      $rec.snap = $snap
      if ($snap.end -eq 'yes' -or $snap.ptype -eq 'VOD') {
        $rec.type = 'file'; $rec.evidence = 'endlist-or-vod'
      } elseif ($snap.count -and ($snap.first -match '(?i)[?&](range|start)=')) {
        $rec.type = 'file'; $rec.evidence = 'range-segment'
      } else {
        $rec.evidence = 'need-second'
        $firstBatch += [pscustomobject]@{ key = $key; snap = $snap }
      }
    }
  } elseif ($code -in 200, 206) {
    $ar = Get-HeaderValue $hdrFile 'Accept-Ranges'
    $cl = Get-HeaderValue $hdrFile 'Content-Length'
    if ($ar -match '(?i)bytes' -and $cl) { $rec.type = 'file'; $rec.evidence = 'http-range-file' }
    else { $rec.type = 'stream'; $rec.evidence = 'continuous-bytes' }
  } else {
    $rec.type = 'unknown'; $rec.evidence = "http$code"
  }
    $state[$key] = $rec
  }
  Clear-ProbePayloads
}

# ---------- variant drill-down (max 2 levels) ----------
for ($level = 1; $level -le 2 -and $drillQueue.Count -gt 0; $level++) {
  $batch = @($drillQueue | Where-Object { $_.level -eq $level -and $_.url })
  "drill level $level : $($batch.Count) urls"
  $nextQueue = @()
  for ($j = 0; $j -lt $batch.Count; $j += $ChunkSize) {
    $rowsD = Invoke-FetchBatch @($batch | Select-Object -Skip $j -First $ChunkSize)
    foreach ($row in $rowsD) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3) { continue }
    $tag = $p[0]; $key = $p[1]; $url = $p[2]
    $bodyFile = "$probeDir\f$tag.bin"; $hdrFile = "$probeDir\f$tag.hdr"
    $code = Get-HttpCode $hdrFile
    $body = ''
    if (Test-Path $bodyFile) {
      $bytes = [System.IO.File]::ReadAllBytes($bodyFile)
      if ($bytes.Count) { $body = [System.Text.Encoding]::GetEncoding(65001).GetString($bytes[0..([Math]::Min(4095, $bytes.Count - 1))]) }
    }
    $rec = $state[$key]
    if (-not $rec) { continue }
    if ($code -in 200, 206 -and $body -match '(?i)#EXTM3U') {
      $info = Get-ManifestInfo $body
      if ($info.isVariant -and $info.urls.Count -and $level -lt 2) {
        $target = Resolve-Url $info.urls[0] $url
        $rec.finalUrl = $target
        $nextQueue += [pscustomobject]@{ key = $key; url = $target; level = ($level + 1) }
      } else {
        $snap = Get-Snapshot $body $url
        $rec.finalUrl = $url
        $rec.snap = $snap
        if ($snap.end -eq 'yes' -or $snap.ptype -eq 'VOD') {
          $rec.type = 'file'; $rec.evidence = 'endlist-or-vod'
        } elseif ($snap.count -and ($snap.first -match '(?i)[?&](range|start)=')) {
          $rec.type = 'file'; $rec.evidence = 'range-segment'
        } else {
          $rec.evidence = 'need-second'
          $firstBatch += [pscustomobject]@{ key = $key; snap = $snap }
        }
      }
    } elseif ($code -in 200, 206) {
      $ar = Get-HeaderValue $hdrFile 'Accept-Ranges'
      $cl = Get-HeaderValue $hdrFile 'Content-Length'
      if ($ar -match '(?i)bytes' -and $cl) { $rec.type = 'file'; $rec.evidence = 'http-range-file' }
      else { $rec.type = 'stream'; $rec.evidence = 'continuous-bytes' }
    } else {
      $rec.type = 'unknown'; $rec.evidence = "http$code"
    }
    }
    Clear-ProbePayloads
  }
  $drillQueue = $nextQueue
}

# ---------- round 2: re-fetch media playlists that need confirmation ----------
if ($firstBatch.Count -gt 0) {
  Start-Sleep -Seconds $WaitSeconds
  $recheck = @()
  foreach ($b in $firstBatch) { $recheck += [pscustomobject]@{ key = $b.key; url = $state[$b.key].finalUrl } }
  "round2 recheck $($recheck.Count) urls"
  for ($j = 0; $j -lt $recheck.Count; $j += $ChunkSize) {
    $rows2 = Invoke-FetchBatch @($recheck | Select-Object -Skip $j -First $ChunkSize)
    foreach ($row in $rows2) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3) { continue }
    $tag = $p[0]; $key = $p[1]; $url = $p[2]
    $bodyFile = "$probeDir\f$tag.bin"
    $body = ''
    if (Test-Path $bodyFile) {
      $bytes = [System.IO.File]::ReadAllBytes($bodyFile)
      if ($bytes.Count) { $body = [System.Text.Encoding]::GetEncoding(65001).GetString($bytes[0..([Math]::Min(4095, $bytes.Count - 1))]) }
    }
    $rec = $state[$key]
    if (-not $rec -or -not $rec.snap) { continue }
    $snap2 = Get-Snapshot $body $url
    $s1 = $rec.snap
    $changed = ($s1.hash -ne $snap2.hash) -or ($s1.seq -and $snap2.seq -and [int]$snap2.seq -gt [int]$s1.seq)
    if ($changed) { $rec.type = 'stream'; $rec.evidence = 'playlist-slides' }
    elseif ($snap2.end -eq 'yes' -or $snap2.ptype -eq 'VOD') { $rec.type = 'file'; $rec.evidence = 'endlist-or-vod' }
    else { $rec.type = 'unknown'; $rec.evidence = 'playlist-static-no-endlist' }
    }
    Clear-ProbePayloads
  }
}

# ---------- output ----------
$outItems = @()
foreach ($l in $items) {
  $rec = $state[$l.key]
  $t = if ($rec) { [string]$rec.type } else { 'unknown' }
  $ev = if ($rec) { [string]$rec.evidence } else { 'no-response' }
  if (-not $t) { $t = 'unknown' }
  $outItems += [pscustomobject]@{ name = $l.name; url = $l.url; type = $t; evidence = $ev }
}
$out = [ordered]@{ generated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); total = $outItems.Count; items = $outItems }
[System.IO.File]::WriteAllText((Join-Path $root $TypeJson), ($out | ConvertTo-Json -Depth 8), $utf8)
$groups = @($outItems | Group-Object type | Sort-Object Count -Descending)
"classified: $(($groups | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' ')"
"outputs: $TypeJson"
Remove-Item $probeDir -Recurse -Force -ErrorAction SilentlyContinue
