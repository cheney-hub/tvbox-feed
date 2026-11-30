param(
  [string]$InputJson = 'sources\global_all_verified.json',
  [string]$OutputJson = 'sources\media_type.json',
  [string]$ReportFile = 'reports\media_type_stats.txt',
  [int]$SampleSize = 0,
  [int]$Parallel = 48,
  [int]$MaxTime = 5,
  [int]$ConnectTimeout = 3,
  [int]$ChunkSize = 600
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$probeDir = "$dir\media_probe"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$ua = 'okhttp/3.12.1'

New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
Get-ChildItem $probeDir -File | Remove-Item -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path (Split-Path -Parent (Join-Path $root $ReportFile)) | Out-Null

function Convert-PathCurl([string]$p) { return ($p -replace '\\', '/') }
function Get-HttpCode([string]$f) {
  if (-not (Test-Path $f)) { return 0 }
  $codes = @(Get-Content $f -Encoding UTF8 -ErrorAction SilentlyContinue |
    Where-Object { $_ -match '^HTTP/\S+\s+(\d{3})' } | ForEach-Object { [int]$matches[1] })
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
function Clear-ProbePayloads {
  Get-ChildItem $probeDir -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^f\d{5}\.(bin|hdr)$' } |
    Remove-Item -Force -ErrorAction SilentlyContinue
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
    [void]$sb.AppendLine('max-filesize = 65536')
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
function Get-UrlExtension([string]$u) {
  try {
    $p = ([uri]$u).AbsolutePath
  } catch { $p = $u }
  if ($p -match '(?i)\.([a-z0-9]+)$') { return $matches[1].ToLowerInvariant() }
  return '(none)'
}
function Detect-MediaType([string]$scheme, [string]$text, [byte[]]$bytes, [string]$contentType) {
  if ($scheme -in @('rtmp', 'rtmps')) { return 'rtmp' }
  if ($text -match '(?i)#EXTM3U') {
    if ($text -match '(?i)#EXT-X-STREAM-INF') { return 'hls-master' }
    return 'hls-media'
  }
  if ($text -match '(?i)<MPD[\s>]') { return 'dash' }
  if ($bytes.Count -ge 8 -and $bytes[4] -eq 0x66 -and $bytes[5] -eq 0x74 -and $bytes[6] -eq 0x79 -and $bytes[7] -eq 0x70) { return 'mp4' }
  if ($text -match '(?i)styp|moof') { return 'fmp4' }
  if ($bytes.Count -gt 188 -and $bytes[0] -eq 0x47 -and $bytes[188] -eq 0x47) { return 'mpeg-ts' }
  if ($bytes.Count -ge 3 -and $bytes[0] -eq 0x46 -and $bytes[1] -eq 0x4c -and $bytes[2] -eq 0x56) { return 'flv' }
  if ($text -match '(?i)<!DOCTYPE|<html') { return 'html' }
  if ($contentType -match '(?i)mpegurl') { return 'hls-unknown' }
  if ($contentType -match '(?i)video/|audio/') { return 'binary-other' }
  if ($bytes.Count -eq 0) { return 'empty' }
  return 'other'
}

# ---------- inputs ----------
$inputPath = if ([System.IO.Path]::IsPathRooted($InputJson)) { $InputJson } else { Join-Path $root $InputJson }
$parsed = Get-Content $inputPath -Raw -Encoding UTF8 | ConvertFrom-Json
$all = @($parsed.lives)
$seen = @{}
$urls = @()
foreach ($l in $all) {
  $u = [string]$l.url
  if (-not $u -or $seen.ContainsKey($u)) { continue }
  $seen[$u] = $true
  $urls += [pscustomobject]@{ key = $u; url = $u; name = [string]$l.name }
}
if ($SampleSize -gt 0 -and $urls.Count -gt $SampleSize) {
  $step = $urls.Count / $SampleSize
  $picked = @()
  for ($i = 0; $i -lt $SampleSize; $i++) { $picked += $urls[[int][Math]::Floor($i * $step)] }
  $urls = $picked
}
"media types to probe: $($urls.Count)"

# ---------- probe ----------
$results = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt $urls.Count; $i += $ChunkSize) {
  "probe $($i + 1)-$([Math]::Min($i + $ChunkSize, $urls.Count)) / $($urls.Count)"
  $rows = Invoke-FetchBatch @($urls | Select-Object -Skip $i -First $ChunkSize)
  foreach ($row in $rows) {
    $p = $row -split "`t", 3
    if ($p.Count -lt 3) { continue }
    $tag = $p[0]; $key = $p[1]; $url = $p[2]
    $bodyFile = "$probeDir\f$tag.bin"; $hdrFile = "$probeDir\f$tag.hdr"
    $code = Get-HttpCode $hdrFile
    $ct = Get-HeaderValue $hdrFile 'Content-Type'
    $ar = Get-HeaderValue $hdrFile 'Accept-Ranges'
    $cl = Get-HeaderValue $hdrFile 'Content-Length'
    $bytes = @()
    if (Test-Path $bodyFile) { $bytes = [System.IO.File]::ReadAllBytes($bodyFile) }
    $nText = [Math]::Min(8192, $bytes.Count)
    $text = ''
    if ($nText -gt 0) { $text = [System.Text.Encoding]::GetEncoding(65001).GetString($bytes[0..($nText - 1)]) }
    $nHex = [Math]::Min(16, $bytes.Count)
    $hex = ''
    if ($nHex -gt 0) { $hex = (($bytes[0..($nHex - 1)] | ForEach-Object { $_.ToString('x2') }) -join '') }
    $scheme = ''
    if ($url -match '^([a-zA-Z][a-zA-Z0-9+.-]*):') { $scheme = $matches[1].ToLowerInvariant() }
    $type = Detect-MediaType $scheme $text $bytes $ct
    $detail = ''
    if ($type -eq 'hls-media') {
      if ($text -match '(?i)#EXT-X-ENDLIST') { $detail = 'endlist' }
      elseif ($text -match '(?i)#EXT-X-PLAYLIST-TYPE:(\w+)') { $detail = $matches[1] }
      elseif ($text -match '(?i)[?&](range|start)=') { $detail = 'range-segment' }
      else { $detail = 'sliding-or-static' }
    }
    [void]$results.Add([pscustomobject][ordered]@{
      name = $key
      url = $url
      type = $type
      detail = $detail
      http = $code
      contentType = $ct
      acceptRanges = $ar
      contentLength = $cl
      extension = Get-UrlExtension $url
      firstHex = $hex
    })
  }
  Clear-ProbePayloads
}

# ---------- output ----------
$out = [ordered]@{ generated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); total = $results.Count; items = $results }
[System.IO.File]::WriteAllText((Join-Path $root $OutputJson), ($out | ConvertTo-Json -Depth 8), $utf8)

$lines = New-Object System.Collections.ArrayList
[void]$lines.Add("# 直播媒体流类型统计（研究快照，不影响订阅分组）")
[void]$lines.Add("")
[void]$lines.Add("生成时间：$($out.generated)")
[void]$lines.Add("探测数量：$($results.Count)")
[void]$lines.Add("")
[void]$lines.Add("## 按容器/协议类型")
[void]$lines.Add("")
[void]$lines.Add('| 类型 | 数量 | 占比 |')
[void]$lines.Add('|---|---:|---:|')
foreach ($g in @($results | Group-Object type | Sort-Object Count -Descending)) {
  [void]$lines.Add("| $($g.Name) | $($g.Count) | $([math]::Round(100.0 * $g.Count / $results.Count, 1))% |")
}
[void]$lines.Add("")
[void]$lines.Add("## HLS media playlist 细分（endlist / VOD / range 等线索）")
[void]$lines.Add("")
[void]$lines.Add('| 细分 | 数量 |')
[void]$lines.Add('|---|---:|')
foreach ($g in @(($results | Where-Object { $_.type -eq 'hls-media' }) | Group-Object detail | Sort-Object Count -Descending)) {
  [void]$lines.Add("| $($g.Name) | $($g.Count) |")
}
[void]$lines.Add("")
[void]$lines.Add("## 按响应 Content-Type（前 15）")
[void]$lines.Add("")
[void]$lines.Add('| Content-Type | 数量 |')
[void]$lines.Add('|---|---:|')
foreach ($g in @($results | Group-Object contentType | Sort-Object Count -Descending | Select-Object -First 15)) {
  [void]$lines.Add("| $(if ($g.Name) { $g.Name } else { '(empty)' }) | $($g.Count) |")
}
[void]$lines.Add("")
[void]$lines.Add("## 按 URL 扩展名")
[void]$lines.Add("")
[void]$lines.Add('| 扩展名 | 数量 |')
[void]$lines.Add('|---|---:|')
foreach ($g in @($results | Group-Object extension | Sort-Object Count -Descending | Select-Object -First 15)) {
  [void]$lines.Add("| $($g.Name) | $($g.Count) |")
}
[void]$lines.Add("")
[void]$lines.Add("## 各类示例（前 3 条）")
[void]$lines.Add("")
foreach ($g in @($results | Group-Object type | Sort-Object Count -Descending)) {
  [void]$lines.Add("### $($g.Name) ($($g.Count))")
  [void]$lines.Add("")
  foreach ($r in @($g.Group | Select-Object -First 3)) { [void]$lines.Add("- $($r.url)") }
  [void]$lines.Add("")
}
[void]$lines.Add("## 说明")
[void]$lines.Add("")
[void]$lines.Add("- 判定依据为首次响应头 + 前 8KB 体：#EXTM3U → HLS（再分 master/media），MPD → DASH，ftyp → MP4，styp/moof → fMP4，TS 同步字节 → MPEG-TS，FLV 头 → FLV，HTML → 网页。")
[void]$lines.Add("- `endlist` / `VOD` / `range-segment` 只是文件回放线索，不能单独作为直播/文件二分依据（实测误判较多），因此本次只统计不分类。")
[void]$lines.Add("- 超时或被源站拒绝的流记为 `empty` / `other`，不代表源一定失效。")
[void]$lines.Add("")
[System.IO.File]::WriteAllText((Join-Path $root $ReportFile), (($lines -join "`r`n") + "`r`n"), $utf8)

$summary = @($results | Group-Object type | Sort-Object Count -Descending | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' '
"media types: $summary"
"outputs: $OutputJson / $ReportFile"
Remove-Item $probeDir -Recurse -Force -ErrorAction SilentlyContinue
