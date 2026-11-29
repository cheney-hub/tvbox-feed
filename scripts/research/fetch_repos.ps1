$ErrorActionPreference = 'Continue'
$p = 'C:\NAS\SynologyDrive\Demo\TV\sources'
$out = @()

function Get-Json($url) {
    $tmp = [System.IO.Path]::GetTempFileName()
    & curl.exe -sSL -A "Mozilla/5.0" --max-time 25 -o $tmp $url 2>$null
    try { $r = Get-Content $tmp -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $r = $null }
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $r
}

$repos = @(
  'jovian-zhibai/tvbox-sync-config',
  'hubeizgd1979/tvbox-config',
  'qingb188/tvbox',
  'junhong044/tvbox-ysc-config',
  '281049519/tvbox-live-config',
  'looomix/TVbox-Configs',
  'jackspool/tvbox-config',
  'FanchangWang/tvbox_config'
)

$candidates = New-Object System.Collections.ArrayList
foreach ($repo in $repos) {
  $root = Get-Json "https://api.github.com/repos/$repo/contents/"
  if (-not $root) { $out += "REPO $repo : no root"; continue }
  $out += "REPO $repo : $(($root | ForEach-Object { $_.name }) -join ', ')"
  $dirs = @($root | Where-Object { $_.type -eq 'dir' -and $_.name -notmatch '^\.|^images$|^screenshots$' } | Select-Object -First 4)
  $all = @($root) + @($dirs | ForEach-Object { Get-Json $_.url })
  foreach ($item in $all) {
    if ($item.type -ne 'file') { continue }
    if ($item.name -notmatch '\.(json|txt|m3u|bmp)$') { continue }
    if ($item.size -gt 800000) { continue }
    [void]$candidates.Add($item)
  }
}

# also specific known files
foreach ($u in @(
  'https://raw.githubusercontent.com/yoursmile66/TVBox/main/live.txt',
  'https://raw.githubusercontent.com/scovis/TVBox/main/R18.json'
)) {
  $name = ($u -split '/')[-1]
  $f = "$p\gh_$name"
  $code = & curl.exe -sSL --max-time 25 -o $f -w "%{http_code}|%{size_download}" $u 2>$null
  $out += "DIRECT $name => $code"
}

$i = 0
foreach ($item in $candidates) {
  $i++
  $name = $item.name
  $ext = [System.IO.Path]::GetExtension($name)
  $f = "$p\repo_{0:d2}_{1}" -f $i, $name
  $code = & curl.exe -sSL --max-time 30 -o $f -w "%{http_code}|%{size_download}" $item.download_url 2>$null
  $txt = ''
  try { $txt = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::GetEncoding(65001)) } catch {}
  $flag = if ($txt -match '"sites"') { 'SITES' } elseif ($txt -match '"lives"') { 'LIVES' } elseif ($txt -match '#EXTM3U|m3u8') { 'M3U' } else { 'other' }
  $out += "DL $i $name $code flag=$flag url=$($item.download_url) file=$f"
}

$out | Out-File 'C:\NAS\SynologyDrive\Demo\TV\fetch_repos_result.txt' -Encoding UTF8
"lines=$($out.Count)"
