$ErrorActionPreference = 'Continue'
$p = 'C:\NAS\SynologyDrive\Demo\TV\sources'
$out = @()

function Get-Url($url, $file) {
    & curl.exe -sSL -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" --max-time 25 -o $file -w "%{http_code}|%{size_download}" $url 2>$null
}

# GitHub repo contents
foreach ($repo in @('yoursmile66/TVBox', 'fantaiying7/EX', 'scovis/TVBox')) {
    $f = "$p\gh_$($repo.Replace('/','_')).json"
    $code = Get-Url "https://api.github.com/repos/$repo/contents/" $f
    $out += "REPO $repo => $code"
    try {
        $items = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
        $out += ($items | ForEach-Object { "  $($_.type) $($_.name) $($_.download_url)" } | Select-Object -First 40)
    } catch { $out += "  parse err: $($_.Exception.Message)" }
}

# GitHub repo search
$f = "$p\gh_search.json"
$code = Get-Url "https://api.github.com/search/repositories?q=tvbox+config+in:name,description&sort=updated&per_page=20" $f
$out += "SEARCH => $code"
try {
    $r = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
    $out += ($r.items | ForEach-Object { "  $($_.full_name) | $($_.description)" })
} catch { $out += "  parse err: $($_.Exception.Message)" }

# Nav with TVBox-like UAs
$uas = @(
  'okhttp/3.12.12',
  'TVBox/3.0',
  'Mozilla/5.0 (Linux; Android 9) AppleWebKit/537.36',
  'Dalvik/2.1.0 (Linux; U; Android 11)'
)
$i = 0
foreach ($ua in $uas) {
  $i++
  $f = "$p\nav_ua_$i.bin"
  $code = & curl.exe -sSL -A $ua --max-time 20 -o $f -w "%{http_code}|%{size_download}" "http://www.xn--sss604efuw.cc/tv" 2>$null
  $head = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::GetEncoding(65001))
  if ($head.Length -gt 120) { $head = $head.Substring(0, 120) }
  $out += "NAV UA [$ua] => $code head=$head"
}

$out | Out-File 'C:\NAS\SynologyDrive\Demo\TV\explore_result.txt' -Encoding UTF8
"lines=$($out.Count)"
