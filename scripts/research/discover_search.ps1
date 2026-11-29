$ErrorActionPreference = 'Continue'
$root = 'C:\NAS\SynologyDrive\Demo\TV'
$p = "$root\sources"
$out = @()
$repos = New-Object System.Collections.ArrayList
$pages = New-Object System.Collections.ArrayList
$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'

$queries = @(
  'TVBox 订阅地址 json github',
  'TVBox 配置文件 sites lives github',
  'tvbox config.json raw github 2026',
  'tvbox 直播源 live.txt github',
  'TVBox 影视源 订阅地址 分享',
  'tvbox subscription config github repository'
)

$i = 0
foreach ($q in $queries) {
  $i++
  $eq = [uri]::EscapeDataString($q)
  $f = "$p\search_q{0:d2}.xml" -f $i
  $code = & curl.exe -sSL -A $ua --max-time 40 "https://www.bing.com/search?format=rss&q=$eq&count=30" -o $f -w '%{http_code}|%{size_download}' 2>$null
  $out += "BING q=$i [$q] => $code"
  try {
    $x = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::GetEncoding(65001))
    foreach ($m in [regex]::Matches($x, '<item>.*?</item>', 'Singleline')) {
      $v = $m.Value
      $t = [regex]::Match($v, '<title>(.*?)</title>').Groups[1].Value
      $l = [regex]::Match($v, '<link>(.*?)</link>').Groups[1].Value
      if ($l) {
        [void]$pages.Add("$t`t$l")
        $rm = [regex]::Match($l, 'github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)')
        if ($rm.Success) {
          $slug = "$($rm.Groups[1].Value)/$($rm.Groups[2].Value)"
          if ($slug -notmatch '/(topics|search|features|sponsors|settings)$') { [void]$repos.Add($slug) }
        }
      }
    }
  } catch { $out += "BING parse error q=$i $_" }
}

# GitHub repository search (also a search-engine discovery channel)
foreach ($q in @('tvbox config', 'tvbox iptv live', 'tvbox json subscription')) {
  $eq = [uri]::EscapeDataString($q)
  $tmp = [System.IO.Path]::GetTempFileName()
  $code = & curl.exe -sSL -A $ua -H 'Accept: application/vnd.github+json' --max-time 40 "https://api.github.com/search/repositories?q=$eq&sort=stars&per_page=20" -o $tmp -w '%{http_code}' 2>$null
  try {
    $j = Get-Content $tmp -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($it in @($j.items)) { [void]$repos.Add($it.full_name) }
    $out += "GHSEARCH [$q] => $code items=$(@($j.items).Count)"
  } catch { $out += "GHSEARCH [$q] => $code parse-error" }
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}

$uniqRepos = @($repos | Where-Object { $_ } | Sort-Object -Unique)
$uniqPages = @($pages | Sort-Object -Unique)
[System.IO.File]::WriteAllLines("$p\search_discovered_repos.txt", $uniqRepos, (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllLines("$p\search_discovered_pages.tsv", $uniqPages, (New-Object System.Text.UTF8Encoding($false)))
$out += "discovered repos: $($uniqRepos.Count)"
$out += "discovered pages: $($uniqPages.Count)"
$out += '--- repos ---'
$out += $uniqRepos
$out | Out-File "$root\reports\discover_result.txt" -Encoding UTF8
$out[0..([Math]::Min(12, $out.Count - 1))] -join "`n"
"repos=$($uniqRepos.Count) pages=$($uniqPages.Count)"
