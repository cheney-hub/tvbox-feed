$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$out = "$root\output"
$probe = "$dir\stream_probe"

function Decode-Text([byte[]]$b) {
  if ($null -eq $b -or $b.Length -eq 0) { return '' }
  $u = [System.Text.Encoding]::GetEncoding(65001).GetString($b)
  $g = [System.Text.Encoding]::GetEncoding(936).GetString($b)
  $badU = @($u.ToCharArray() | Where-Object { $_ -eq [char]0xFFFD }).Count
  $badG = @($g.ToCharArray() | Where-Object { $_ -eq [char]0xFFFD }).Count
  if ($badU -le $badG) { return $u.Trim([char]0) }
  return $g.Trim([char]0)
}
function Get-TsService([string]$path) {
  if (-not (Test-Path $path)) { return $null }
  $b = [System.IO.File]::ReadAllBytes($path)
  if ($b.Length -lt 376) { return $null }
  $start = -1
  $lim = [Math]::Min(3000, $b.Length - 188)
  for ($i = 0; $i -lt $lim; $i++) {
    if ($b[$i] -eq 0x47 -and $b[$i + 188] -eq 0x47) { $start = $i; break }
  }
  if ($start -lt 0) { return $null }
  $buf = New-Object 'System.Collections.Generic.List[byte]'
  for ($i = $start; $i + 188 -le $b.Length; $i += 188) {
    if ($b[$i] -ne 0x47) { break }
    $tsPid = (($b[$i + 1] -band 0x1F) -shl 8) -bor $b[$i + 2]
    if ($tsPid -ne 17) { continue }
    $pusi = ($b[$i + 1] -band 0x40) -ne 0
    $afc = ($b[$i + 3] -shr 4) -band 3
    $ps = $i + 4
    if ($afc -eq 2 -or $afc -eq 3) { $ps = $i + 5 + [int]$b[$i + 4] }
    if ($ps -ge $i + 188) { continue }
    if ($pusi) {
      $ptr = [int]$b[$ps]
      $ps += 1 + $ptr
      if ($ps -ge $i + 188) { continue }
    }
    for ($k = $ps; $k -lt $i + 188; $k++) { $buf.Add($b[$k]) }
  }
  if ($buf.Count -lt 16) { return $null }
  $a = $buf.ToArray()
  for ($j = 0; $j + 8 -lt $a.Length; $j++) {
    if ($a[$j] -ne 0x42 -and $a[$j] -ne 0x46) { continue }
    $slen = (($a[$j + 1] -band 0x0F) -shl 8) -bor $a[$j + 2]
    if ($slen -lt 9 -or $j + 3 + $slen -gt $a.Length) { continue }
    $end = $j + 3 + $slen - 4
    $p = $j + 11
    while ($p + 5 -le $end) {
      $dlen = (($a[$p + 3] -band 0x0F) -shl 8) -bor $a[$p + 4]
      $d = $p + 5
      $de = [Math]::Min($d + $dlen, $a.Length)
      $svc = ''; $prov = ''
      while ($d + 2 -le $de) {
        $tag = $a[$d]; $dl = [int]$a[$d + 1]
        if ($d + 2 + $dl -le $a.Length -and $dl -gt 1) {
          $seg = New-Object byte[] ($dl - 1)
          [Array]::Copy($a, $d + 3, $seg, 0, $dl - 1)
          if ($tag -eq 0x48) { $svc = Decode-Text $seg }
          if ($tag -eq 0x49) { $prov = Decode-Text $seg }
        }
        $d += 2 + $dl
      }
      if ($svc -or $prov) { return [pscustomobject]@{ service = $svc; provider = $prov } }
      $p = $de
    }
  }
  return $null
}

function Normalize([string]$s) {
  $s = $s.ToLower() -replace '\s*\(\s*(?:1080p|720p|576i|4k|hd|sd)\s*\)\s*', ''
  $s = $s -replace '\[[^\]]*\]', ''
  $s = $s -replace '[^\p{L}\p{N}]+', ''
  return $s
}

$hmt = Get-Content "$dir\hmt_channels.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$white = @{}
$officialHosts = @{}
foreach ($c in $hmt) {
  $n = Normalize ([string]$c.name)
  if ($n.Length -ge 2) { $white[$n] = $true }
  if ([string]$c.tvgId -ne '') {
    $tid = ([string]$c.tvgId -split '@')[0]
    if ($tid.Length -ge 3) { $white[(Normalize $tid)] = $true }
    try { $h = ([uri]$c.url).Host.ToLower(); $officialHosts[$h] = $true } catch {}
  }
}

$stationTokens = @('tvb','jade','pearl','翡翠','明珠','无线','viutv','hoy','rthk','港台','香港电台','tdm','澳视','莲花','台视','ttv','中视','华视','cts','民视','ftv','公视','pts','三立','settv','东森','ettv','中天','cti','tvbs','年代','era','壹电视','博斯','爱尔达','elta','龙华','国视','新唐','镜电视','非凡','寰宇','nhk','cnn','bbc','dw','凤凰','phoenix','cctv','央视','卫视','bloomberg','discovery','nationalgeographic','hktv','nowtv','mytvsuper','asian drama','celestial movies','meiah','kix','hgtv')
$neg = '(?i)(成人|无码|無碼|伦理|倫理|自拍|偷拍|jav|paco|imnotyourmommy|ba-\d|蜜桃|麻豆|诱惑|诱惑|激情|写真|福利|性感|高清完整|全集|连续剧|电视剧|电影|影院|剧场|综艺|动漫|卡通|游戏|电竞|短视频|解说|录像回放|磁力|种子|bt种子|资源网|导航|收藏|爱好者|交流群|发布|分享|最新|更新至|第\d+集|合集)'
$encoderSdt = '(?i)(ffmpeg|service01|encoder|alibaba cloud|wowza|nginx|obs|streaming)'

$verified = Get-Content "$dir\live_verified.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = @($verified.lives)
foreach ($row in (Get-Content "$dir\recheck_recovered.tsv" -Encoding UTF8)) {
  $p = $row -split "`t", 3
  if ($p.Count -ge 3) { $lives += [pscustomobject]@{ name = $p[1]; url = $p[2] } }
}
$idxByUrl = @{}
foreach ($row in (Get-Content "$dir\stream_check.tsv" -Encoding UTF8)) {
  $p = $row -split "`t", 6
  if ($p.Count -ge 6) { $idxByUrl[$p[5]] = $p[0] }
}

$results = New-Object System.Collections.ArrayList
$sdtCount = 0
foreach ($l in $lives) {
  $name = [string]$l.name
  $url = [string]$l.url
  $nn = Normalize $name
  $score = 0
  $ev = New-Object System.Collections.ArrayList
  $sdtService = ''
  $sdtProvider = ''
  if ($idxByUrl.ContainsKey($url)) {
    $s = Get-TsService "$probe\p$($idxByUrl[$url]).bin"
    if ($null -eq $s) { $s = Get-TsService "$probe\s$($idxByUrl[$url]).bin" }
    if ($null -ne $s) {
      $sdtCount++
      $sdtService = ($s.service -replace '[\x00-\x1F]', '').Trim()
      $sdtProvider = ($s.provider -replace '[\x00-\x1F]', '').Trim()
      [void]$ev.Add("TS-SDT:$sdtService|$sdtProvider")
      if ($sdtService -match $encoderSdt -or $sdtProvider -match $encoderSdt) {
        [void]$ev.Add('SDT编码器签名(非台标)')
        $score -= 2
      } else {
        $score += 3
        foreach ($t in $stationTokens) {
          if ($sdtService -match $t -or $sdtProvider -match $t) { $score += 3; [void]$ev.Add("SDT台标:$t"); break }
        }
      }
    }
  }
  if ($white.ContainsKey($nn)) { $score += 5; [void]$ev.Add('EPTV台名库') }
  $urlHost = ''
  try { $urlHost = ([uri]$url).Host.ToLower() } catch {}
  if ($urlHost -and $officialHosts.ContainsKey($urlHost)) { $score += 4; [void]$ev.Add("官方域名:$urlHost") }
  foreach ($t in $stationTokens) {
    if ($name -match $t) { $score += 2; [void]$ev.Add("名称台标:$t"); break }
  }
  if ($score -lt 6 -and $name -match $neg) { $score -= 6; [void]$ev.Add('非电视台关键词') }
  if ($score -lt 0) { $score = 0 }
  $level = if ($score -ge 6) { '疑似电视台' } elseif ($score -ge 3) { '待确认' } else { '其他视频源' }
  [void]$results.Add([pscustomobject][ordered]@{
    name = $name; url = $url; score = $score; level = $level
    sdtService = $sdtService; sdtProvider = $sdtProvider; evidence = ($ev -join ';')
  })
}

[System.IO.File]::WriteAllText("$out\tv_station_candidates.json", ($results | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
$sb = New-Object System.Text.StringBuilder
foreach ($r in ($results | Where-Object { $_.level -eq '疑似电视台' })) { [void]$sb.AppendLine("$($r.name),$($r.url)") }
[System.IO.File]::WriteAllText("$out\tv_station_candidates.txt", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$g = $results | Group-Object level
$rep = @(
  "verified lives scored: $($results.Count)",
  "TS SDT service names found: $sdtCount",
  "疑似电视台: $(@($results|Where-Object{$_.level -eq '疑似电视台'}).Count)",
  "待确认: $(@($results|Where-Object{$_.level -eq '待确认'}).Count)",
  "其他视频源: $(@($results|Where-Object{$_.level -eq '其他视频源'}).Count)",
  "--- SDT service samples ---"
)
$results | Where-Object { $_.sdtService -ne '' } | Select-Object -First 15 | ForEach-Object { $rep += "  $($_.sdtService) | $($_.sdtProvider) <- $($_.name)" }
$rep += '--- rejected samples ---'
$results | Where-Object { $_.level -eq '其他视频源' } | Select-Object -First 10 | ForEach-Object { $rep += "  $($_.name)" }
[System.IO.File]::WriteAllLines("$root\reports\classify_report.txt", $rep, (New-Object System.Text.UTF8Encoding($false)))
$rep
