# Live channel grouping helpers for TVBox txt subscriptions.
# Marker line format: "<group>,#genre#" - following channels belong to that group.
# Dot-source this file from export scripts.

$script:LiveCountryNames = @{
  cn='中国'; hk='中国香港'; mo='中国澳门'; tw='中国台湾'
  us='美国'; ca='加拿大'; mx='墨西哥'; br='巴西'; ar='阿根廷'; cl='智利'; co='哥伦比亚'; pe='秘鲁'
  gb='英国'; fr='法国'; de='德国'; it='意大利'; es='西班牙'; pt='葡萄牙'
  nl='荷兰'; be='比利时'; ch='瑞士'; at='奥地利'; se='瑞典'; no='挪威'; dk='丹麦'; fi='芬兰'
  pl='波兰'; cz='捷克'; hu='匈牙利'; ro='罗马尼亚'; gr='希腊'; ua='乌克兰'; ru='俄罗斯'
  tr='土耳其'; il='以色列'; ae='阿联酋'; sa='沙特'; eg='埃及'; za='南非'; ng='尼日利亚'
  in='印度'; pk='巴基斯坦'; bd='孟加拉'; np='尼泊尔'; lk='斯里兰卡'
  jp='日本'; kr='韩国'; sg='新加坡'; my='马来西亚'; th='泰国'; vn='越南'; id='印尼'
  ph='菲律宾'; kh='柬埔寨'; mm='缅甸'; la='老挝'; kz='哈萨克斯坦'; uz='乌兹别克斯坦'
  au='澳大利亚'; nz='新西兰'
}
$script:LiveGroupOrder = @('央视','卫视','港澳台','中文其他','国际') + @($script:LiveCountryNames.Values | Sort-Object -Unique)

function Normalize-CountryCode([string]$code) {
  $c = [string]$code
  if ([string]::IsNullOrWhiteSpace($c)) { return '' }
  $c = $c.ToLowerInvariant() -replace '_.*$',''
  if ($c -eq 'uk') { $c = 'gb' }
  return $c
}

function Get-LiveGroupName([string]$name, [string]$country) {
  $c = Normalize-CountryCode $country
  if ($c) {
    if ($c -eq 'hk' -or $c -eq 'mo' -or $c -eq 'tw') { return '港澳台' }
    if ($c -eq 'cn') {
      if ($name -match 'CCTV|央视|中央') { return '央视' }
      if ($name -match '卫视') { return '卫视' }
      return '中文其他'
    }
    if ($script:LiveCountryNames.ContainsKey($c)) { return $script:LiveCountryNames[$c] }
    return $c.ToUpper()
  }
  if ($name -match 'CCTV|央视|中央') { return '央视' }
  if ($name -match '卫视') { return '卫视' }
  if ($name -match '香港|台湾|澳门|港澳|TVB|翡翠|明珠|东森|三立|民视|华视|中视|台视|TVBS|中天|年代|八大') { return '港澳台' }
  if ($name -match '[\u4e00-\u9fa5]') { return '中文其他' }
  return '国际'
}

$script:MediaTypeLabels = @('HLS media','FLV','HLS master','MPEG-TS','空响应','其他二进制','DASH','其他')

function Get-MediaTypeLabel([string]$raw) {
  switch ($raw) {
    'hls-media'    { return 'HLS media' }
    'flv'          { return 'FLV' }
    'hls-master'   { return 'HLS master' }
    'mpeg-ts'      { return 'MPEG-TS' }
    'empty'        { return '空响应' }
    'binary-other' { return '其他二进制' }
    'dash'         { return 'DASH' }
    default        { return '其他' }
  }
}

function Get-MediaTypeGroup([string]$url, $MediaTypeMap) {
  if (-not $MediaTypeMap) { return '' }
  $raw = [string]$MediaTypeMap[$url]
  if (-not $raw) { return '' }
  return '[' + (Get-MediaTypeLabel $raw) + ']'
}

function Write-GroupedLiveTxt {
  param(
    [string]$Path,
    [System.Collections.IEnumerable]$Items,
    [string]$Mode = 'byline',
    $Meta = $null,
    $MediaTypeMap = $null
  )
  $groups = @{}
  foreach ($l in $Items) {
    $nm = [string]$l.name
    $u = [string]$l.url
    $m = if ($Meta) { $Meta[[string]$u] } else { $null }
    $country = if ($m -and $m.country) { [string]$m.country } else { '' }
    $base = Get-LiveGroupName $nm $country
    $g = (Get-MediaTypeGroup $u $MediaTypeMap) + $base
    if (-not $groups.ContainsKey($g)) { $groups[$g] = New-Object System.Collections.ArrayList }
    [void]$groups[$g].Add([pscustomobject]@{ name = $nm; url = $u })
  }
  $ordered = @()
  foreach ($base in $script:LiveGroupOrder) {
    foreach ($label in $script:MediaTypeLabels) {
      $g = "[$label]$base"
      if ($groups.ContainsKey($g)) { $ordered += $g }
    }
  }
  foreach ($g in ($groups.Keys | Where-Object { $ordered -notcontains $_ } | Sort-Object)) { $ordered += $g }
  foreach ($g in ($groups.Keys | Where-Object { $ordered -notcontains $_ } | Sort-Object)) { $ordered += $g }
  $sb = New-Object System.Text.StringBuilder
  foreach ($g in $ordered) {
    [void]$sb.AppendLine("$g,#genre#")
    $items = $groups[$g]
    if ($Mode -eq 'byname') {
      $map = @{}
      $names = New-Object System.Collections.ArrayList
      foreach ($l in $items) {
        $nm = [string]$l.name
        if (-not $map.ContainsKey($nm)) { $map[$nm] = New-Object System.Collections.ArrayList; [void]$names.Add($nm) }
        [void]$map[$nm].Add([string]$l.url)
      }
      foreach ($nm in $names) { [void]$sb.AppendLine("$nm," + (($map[$nm]) -join '#')) }
    } else {
      foreach ($l in $items) { [void]$sb.AppendLine("$($l.name),$($l.url)") }
    }
  }
  [System.IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
  return $groups.Count
}
