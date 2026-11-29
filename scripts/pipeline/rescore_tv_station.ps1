# 用 classify_tv_station.ps1 已保存的 SDT 结果重新打分，避免再次扫描 stream_probe
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$out = "$root\output"

function Normalize([string]$s) {
  $s = $s.ToLower() -replace '\s*\(\s*(?:1080p|720p|576i|4k|hd|sd)\s*\)\s*', ''
  $s = $s -replace '\[[^\]]*\]', ''
  return ($s -replace '[^\p{L}\p{N}]+', '')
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
    try { $officialHosts[([uri]$c.url).Host.ToLower()] = $true } catch {}
  }
}
$stationTokens = @('tvb','jade','pearl','翡翠','明珠','无线','viutv','hoy','rthk','港台','香港电台','tdm','澳视','莲花','台视','ttv','中视','华视','cts','民视','ftv','公视','pts','三立','settv','东森','ettv','中天','cti','tvbs','年代','era','壹电视','博斯','爱尔达','elta','龙华','国视','新唐','镜电视','非凡','寰宇','nhk','cnn','bbc','dw','凤凰','phoenix','cctv','央视','卫视','bloomberg','discovery','nationalgeographic','hktv','nowtv','mytvsuper','asian drama','celestial movies','meiah','kix','hgtv')
$neg = '(?i)(成人|无码|無碼|伦理|倫理|自拍|偷拍|jav|paco|imnotyourmommy|ba-\d|蜜桃|麻豆|诱惑|激情|写真|福利|性感|高清完整|全集|连续剧|电视剧|电影|影院|剧场|综艺|动漫|卡通|游戏|电竞|短视频|解说|录像回放|磁力|种子|bt种子|资源网|导航|收藏|爱好者|交流群|发布|分享|最新|更新至|第\d+集|合集)'
$encoderSdt = '(?i)(ffmpeg|service01|encoder|alibaba cloud|wowza|nginx|obs|streaming)'

# PowerShell 5：先赋值再包数组。直接 @(管道 | ConvertFrom-Json) 会把顶层数组压成单个对象
$parsed = Get-Content "$out\tv_station_candidates.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$items = @($parsed)
$result = New-Object System.Collections.ArrayList
foreach ($it in $items) {
  $name = [string]$it.name
  $url = [string]$it.url
  $svc = (([string]$it.sdtService) -replace '[\x00-\x1F]', '').Trim()
  $prov = (([string]$it.sdtProvider) -replace '[\x00-\x1F]', '').Trim()
  $score = 0
  $ev = New-Object System.Collections.ArrayList
  if ($svc -or $prov) {
    [void]$ev.Add("TS-SDT:$svc|$prov")
    if ($svc -match $encoderSdt -or $prov -match $encoderSdt) {
      [void]$ev.Add('SDT编码器签名(非台标)')
      $score -= 2
    } else {
      $score += 3
      foreach ($t in $stationTokens) {
        if ($svc -match $t -or $prov -match $t) { $score += 3; [void]$ev.Add("SDT台标:$t"); break }
      }
    }
  }
  if ($white.ContainsKey((Normalize $name))) { $score += 5; [void]$ev.Add('EPTV台名库') }
  $urlHost = ''
  try { $urlHost = ([uri]$url).Host.ToLower() } catch {}
  if ($urlHost -and $officialHosts.ContainsKey($urlHost)) { $score += 4; [void]$ev.Add("官方域名:$urlHost") }
  foreach ($t in $stationTokens) {
    if ($name -match $t) { $score += 2; [void]$ev.Add("名称台标:$t"); break }
  }
  if ($score -lt 6 -and $name -match $neg) { $score -= 6; [void]$ev.Add('非电视台关键词') }
  if ($score -lt 0) { $score = 0 }
  $level = if ($score -ge 6) { '疑似电视台' } elseif ($score -ge 3) { '待确认' } else { '其他视频源' }
  [void]$result.Add([pscustomobject][ordered]@{
    name = $name; url = $url; score = $score; level = $level
    sdtService = $svc; sdtProvider = $prov; evidence = ($ev -join ';')
  })
}

[System.IO.File]::WriteAllText("$out\tv_station_candidates.json", ($result | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
$sb = New-Object System.Text.StringBuilder
foreach ($r in ($result | Where-Object { $_.level -eq '疑似电视台' })) { [void]$sb.AppendLine("$($r.name),$($r.url)") }
[System.IO.File]::WriteAllText("$out\tv_station_candidates.txt", $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
$sdtReal = @($result | Where-Object { $_.sdtService -and $_.sdtService -notmatch $encoderSdt -and $_.sdtService -notmatch '^$' }).Count
$rep = @(
  "rescored: $($result.Count)",
  "疑似电视台: $(@($result|Where-Object{$_.level -eq '疑似电视台'}).Count)",
  "待确认: $(@($result|Where-Object{$_.level -eq '待确认'}).Count)",
  "其他视频源: $(@($result|Where-Object{$_.level -eq '其他视频源'}).Count)",
  "SDT 真实台名: $sdtReal",
  "SDT 编码器签名: $(@($result|Where-Object{$_.evidence -match 'SDT编码器签名'}).Count)"
)
[System.IO.File]::WriteAllLines("$root\reports\classify_report.txt", $rep, (New-Object System.Text.UTF8Encoding($false)))
$rep
