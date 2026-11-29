$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$dir = "$root\sources"
$bodyDir = "$dir\resolve_body"
New-Item -ItemType Directory -Force -Path $bodyDir | Out-Null
Get-ChildItem $bodyDir -File | Remove-Item -Force -ErrorAction SilentlyContinue

$cfg = Get-Content "$root\output\legacy\tvbox_live.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$lives = @($cfg.lives)

function Test-ListUrl([string]$u) {
  if ($u -match '(?i)\.(txt|m3u|json)([?#]|$)') { return $true }
  if ($u -match '(?i)(\.php([?#]|$)|iptv\.php|/api/|/api\.php|/list|playlist|subscribe|/output/)') { return $true }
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
  return $u.Trim()
}
function Clean-Name([string]$s) {
  if (-not $s) { return '' }
  return ($s -replace '[,\r\n|]', ' ').Trim()
}
function Decode-Text([byte[]]$raw) {
  $u = [System.Text.Encoding]::GetEncoding(65001).GetString($raw)
  if ($u.IndexOf([char]0xFFFD) -ge 0) {
    return [System.Text.Encoding]::GetEncoding(936).GetString($raw)
  }
  return $u
}
function Is-BinaryStream([byte[]]$raw) {
  if ($raw.Length -lt 4) { return $false }
  if ($raw[0] -eq 0x47 -and ($raw.Length -lt 188 -or $raw[188] -eq 0x47)) { return $true }
  if ($raw.Length -ge 4 -and $raw[0] -eq 0x46 -and $raw[1] -eq 0x4C -and $raw[2] -eq 0x56) { return $true }
  if ($raw.Length -ge 12 -and $raw[4] -eq 0x66 -and $raw[5] -eq 0x74 -and $raw[6] -eq 0x79 -and $raw[7] -eq 0x70) { return $true }
  return $false
}
function Extract-Ua([string]$line) {
  $m = [regex]::Match($line, '(?i)(?:http-user-agent|user-agent|ua)\s*=\s*"([^"]+)"')
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}

$items = New-Object System.Collections.ArrayList
$listIdx = 0
$direct = New-Object System.Collections.ArrayList
foreach ($l in $lives) {
  if ($null -eq $l -or $l -isnot [pscustomobject]) { continue }
  $u = [string]$l.url
  if (-not $u) { continue }
  $name = Clean-Name ([string]$l.name)
  if (-not $name) { $name = '未命名' }
  if (Test-ListUrl $u) {
    $listIdx++
    [void]$items.Add([pscustomobject]@{ idx = $listIdx; name = $name; url = $u })
  } else {
    [void]$direct.Add([pscustomobject]@{ name = $name; url = $u })
  }
}

$sbCfg = New-Object System.Text.StringBuilder
$sbMap = New-Object System.Text.StringBuilder
foreach ($it in $items) {
  $outFile = (($bodyDir -replace '\\', '/') + '/{0:d5}.bin' -f $it.idx)
  [void]$sbCfg.AppendLine("url = `"$($it.url)`"")
  [void]$sbCfg.AppendLine("output = `"$outFile`"")
  [void]$sbCfg.AppendLine('max-time = 20')
  [void]$sbCfg.AppendLine('connect-timeout = 8')
  [void]$sbCfg.AppendLine('retry = 2')
  [void]$sbCfg.AppendLine('location')
  [void]$sbCfg.AppendLine('insecure')
  [void]$sbCfg.AppendLine('user-agent = "okhttp/3.12.1"')
  [void]$sbCfg.AppendLine('next')
  [void]$sbMap.AppendLine("$($it.idx)`t$($it.name)`t$($it.url)")
}
$cfgFile = "$dir\resolve_list.cfg"
$mapFile = "$dir\resolve_index.tsv"
[System.IO.File]::WriteAllText($cfgFile, $sbCfg.ToString(), (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText($mapFile, $sbMap.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$curlErr = "$dir\resolve_curl.log"
if ($items.Count -gt 0) {
  & curl.exe -sS --parallel --parallel-max 50 -K $cfgFile 2> $curlErr
}

$final = New-Object System.Collections.ArrayList
$seen = @{}
function Add-Final([string]$nm, [string]$u, [string]$ua) {
  if (-not $u) { return }
  $u = $u.Trim()
  if ($u -notmatch '^(https?|rtmps?)://') { return }
  if ($u -match '[\r\n\t ]') { return }
  $k = $u.ToLowerInvariant()
  if ($seen.ContainsKey($k)) { return }
  $seen[$k] = $true
  $o = [ordered]@{ name = $nm; type = 0; url = $u }
  if ($ua) { $o.ua = $ua }
  [void]$final.Add([pscustomobject]$o)
}
foreach ($d in $direct) { Add-Final $d.name $d.url '' }

$expanded = 0
$emptyLists = 0
$binaryStreams = 0
foreach ($it in $items) {
  $f = ($bodyDir + '\{0:d5}.bin' -f $it.idx)
  if (-not (Test-Path $f)) { $emptyLists++; continue }
  $raw = [System.IO.File]::ReadAllBytes($f)
  if ($raw.Length -lt 8 -or $raw.Length -gt 8000000) { $emptyLists++; continue }
  if (Is-BinaryStream $raw) {
    Add-Final $it.name $it.url ''
    $binaryStreams++
    continue
  }
  $txt = Decode-Text $raw
  $before = $final.Count
  $trim = $txt.TrimStart()

  if ([regex]::IsMatch($txt, '(?m)(?!.*#genre#).*#EXTM3U.*')) {
    $lines = @($txt -replace "`r`n", "`n" -replace "`r", "`n" -split "`n")
    $pending = ''
    $pendingUa = ''
    for ($i = 0; $i -lt $lines.Count; $i++) {
      $s = $lines[$i].Trim()
      if ($s.StartsWith('#EXTVLCOPT:') -or $s.StartsWith('#KODIPROP:')) {
        $u = Extract-Ua $s
        if ($u) { $pendingUa = $u }
        continue
      }
      if ($s.StartsWith('#EXTINF')) {
        $cm = [regex]::Match($s, ',\s*([^,]*)$')
        if ($cm.Success) { $pending = Clean-Name $cm.Groups[1].Value }
        $u = Extract-Ua $s
        if ($u) { $pendingUa = $u }
        continue
      }
      if ($s.StartsWith('#') -or -not $s) { continue }
      $parts = $s -split '\|', 2
      $u = Resolve-Url $parts[0] $it.url
      Add-Final $(if ($pending) { $pending } else { $it.name }) $u $(if ($pendingUa) { $pendingUa } elseif ($parts.Count -gt 1) { Extract-Ua $parts[1] } else { '' })
      $pending = ''
      $pendingUa = ''
    }
  } elseif ($txt -match ',#genre#') {
    $sectionUa = ''
    foreach ($line in ($txt -replace "`r`n", "`n" -replace "`r", "`n" -split "`n")) {
      $s = $line.Trim()
      if (-not $s) { continue }
      $u = Extract-Ua $s
      if ($u) { $sectionUa = $u }
      if ($s.Contains('#genre#')) { $sectionUa = ''; continue }
      $pos = $s.IndexOf(',')
      if ($pos -lt 1) { continue }
      $nm = Clean-Name $s.Substring(0, $pos)
      foreach ($addr in ($s.Substring($pos + 1) -split '#')) {
        $seg = $addr -split '\|', 2
        Add-Final $nm $seg[0].Trim() $(if ($seg.Count -gt 1) { Extract-Ua $seg[1] } else { $sectionUa })
      }
    }
  } elseif ($trim.StartsWith('[') -or $trim.StartsWith('{')) {
    try {
      $j = $txt | ConvertFrom-Json
      foreach ($o in @($j)) {
        if ($null -eq $o -or $o -isnot [pscustomobject]) { continue }
        foreach ($prop in @('lives', 'channels', 'urls', 'sites')) {
          foreach ($e in @($o.$prop)) {
            if ($e -and $e -is [pscustomobject] -and $e.url) {
              Add-Final $(if ($e.name) { Clean-Name ([string]$e.name) } else { $it.name }) ([string]$e.url) $(if ($e.ua) { [string]$e.ua } else { '' })
            }
          }
        }
      }
    } catch {}
  } else {
    $lines = @($txt -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 20)
    foreach ($line in $lines) {
      $s = $line.Trim()
      $m = [regex]::Match($s, '((?:https?|rtmps?)://[^\s"''<>|,]+)')
      if ($m.Success) { Add-Final $it.name $m.Groups[1].Value ''; break }
    }
  }
  $expanded += ($final.Count - $before)
}

$cfgOut = [ordered]@{ name = 'resolved final live streams'; lives = $final.ToArray(); sites = @() }
[System.IO.File]::WriteAllText("$dir\live_final.json", ($cfgOut | ConvertTo-Json -Depth 12), (New-Object System.Text.UTF8Encoding($false)))
$sbUrls = New-Object System.Text.StringBuilder
$i = 0
foreach ($f in $final) { $i++; [void]$sbUrls.AppendLine("$i`t$($f.name)`t$($f.url)") }
[System.IO.File]::WriteAllText("$dir\live_final_urls.tsv", $sbUrls.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$report = @(
  "input lives: $($lives.Count)",
  "list entries fetched: $($items.Count)",
  "empty/failed list bodies: $($emptyLists)",
  "binary stream endpoints kept: $($binaryStreams)",
  "direct streams kept: $($direct.Count)",
  "channels expanded from lists: $($expanded)",
  "final unique stream urls: $($final.Count)",
  "curl log: $curlErr",
  "outputs: live_final.json / live_final_urls.tsv"
)
[System.IO.File]::WriteAllLines("$root\reports\resolve_result.txt", $report, (New-Object System.Text.UTF8Encoding($false)))
$report
