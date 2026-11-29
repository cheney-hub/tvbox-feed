$ErrorActionPreference = 'Continue'
$root = 'C:\NAS\SynologyDrive\Demo\TV'
$p = "$root\sources"
$ua = 'Mozilla/5.0'
$out = @()

$skip = @(
  'hgtuj5688/tvbox-desktop',
  'ktkd/linux-5.7-h6-mainline',
  'ilyakurdyukov/rk3528-tvbox',
  'FanchangWang/tvbox_config',
  'junhong044/tvbox-ysc-config',
  'looomix/TVbox-Configs',
  'scovis/TVBox'
)
$repos = @(Get-Content "$p\search_discovered_repos.txt" -Encoding UTF8 | Where-Object { $_ -and $_ -notin $skip } | Select-Object -First 24)

$n = 0
foreach ($repo in $repos) {
  $tmp = [System.IO.Path]::GetTempFileName()
  $code = & curl.exe -sSL -A $ua -H 'Accept: application/vnd.github+json' --max-time 45 "https://api.github.com/repos/$repo/git/trees/HEAD?recursive=1" -o $tmp -w '%{http_code}' 2>$null
  try {
    $j = Get-Content $tmp -Raw -Encoding UTF8 | ConvertFrom-Json
    $tree = @($j.tree)
  } catch {
    $tree = @()
    $out += "TREE $repo => $code parse-error"
  }
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  if ($tree.Count -eq 0) { continue }

  $files = @($tree | Where-Object {
    $_.type -eq 'blob' -and
    $_.path -match '\.(json|txt|m3u)$' -and
    $_.size -ge 200 -and $_.size -le 800000 -and
    $_.path -notmatch '(?i)adult|r18|porn|node_modules|/docs?/|/test'
  })
  $scored = @($files | ForEach-Object {
    $score = 0
    if ($_.path -match '(?i)config|tvbox|live|iptv|m3u|list|subscription') { $score -= 10 }
    $score += ([regex]::Matches($_.path, '/')).Count
    [pscustomobject]@{ path = $_.path; size = $_.size; score = $score }
  } | Sort-Object score, path | Select-Object -First 6)

  $out += "REPO $repo tree=$($tree.Count) candidates=$($files.Count) take=$($scored.Count) http=$code"
  foreach ($f in $scored) {
    $n++
    $name = ($f.path -split '/')[-1]
    $dest = "$p\search_{0:d3}_{1}" -f $n, $name
    $u = "https://raw.githubusercontent.com/$repo/HEAD/$($f.path)"
    $dl = & curl.exe -sSL -A $ua --max-time 40 -o $dest -w '%{http_code}|%{size_download}' $u 2>$null
    $txt = ''
    try { $txt = [System.IO.File]::ReadAllText($dest, [System.Text.Encoding]::GetEncoding(65001)) } catch {}
    $flag = if ($txt -match '"sites"|"urls"') { 'SITES' } elseif ($txt -match '"lives"') { 'LIVES' } elseif ($txt -match '#EXTM3U|,#genre#|m3u8') { 'M3U' } else { 'other' }
    $out += "  DL $n $($f.path) => $dl flag=$flag dest=$dest"
  }
}

$out | Out-File "$root\reports\fetch_search_result.txt" -Encoding UTF8
"repos=$($repos.Count) files=$n lines=$($out.Count)"
