$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$p = "$root\sources"
$outDir = "$root\output"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$stats = New-Object System.Collections.ArrayList

function Norm-Str($v) {
    if ($null -eq $v) { return '' }
    if ($v -is [string]) { return $v.Trim().ToLowerInvariant() }
    try { return (($v | ConvertTo-Json -Compress -Depth 12) -replace '\s+', '').ToLowerInvariant() } catch { return [string]$v }
}

function Load-Config($path) {
    $txt = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::GetEncoding(65001))
    $clean = [regex]::Replace($txt, '(?m)^\s*//.*$', '')
    try { return ($clean | ConvertFrom-Json) } catch { return $null }
}

$allFiles = @(Get-ChildItem "$p\*.json" -File | Sort-Object Name)
$sites = New-Object System.Collections.ArrayList
$lives = New-Object System.Collections.ArrayList
$siteSeen = @{}
$liveSeen = @{}
$usedKeys = @{}
$primary = $null
$primarySize = -1
$primaryScore = -1
$globalKeys = @('spider','parses','rules','headers','hosts','flags','exts','proxy','doh','logo','danmaku','wallpaper','warningText')

foreach ($f in $allFiles) {
    $j = Load-Config $f.FullName
    if ($null -eq $j -or $j -isnot [pscustomobject]) { continue }
    $props = @($j.PSObject.Properties.Name)
    $hasSites = $props -contains 'sites'
    $hasUrls = $props -contains 'urls'
    $hasLives = $props -contains 'lives'
    if (-not ($hasSites -or $hasUrls -or $hasLives)) { continue }

    # Choose the base config by richness of global fields first, then size.
    # Generated parsed-live JSON has no global fields and must never become the base.
    if ($f.Name -notmatch '^(live_all_parsed|live_parsed_)' -and @(@($j.sites) + @($j.urls)).Count -gt 0) {
        $score = 0
        foreach ($gk in $globalKeys) { if ($props -contains $gk) { $score++ } }
        if ($score -gt $primaryScore -or ($score -eq $primaryScore -and $f.Length -gt $primarySize)) {
            $primaryScore = $score; $primarySize = $f.Length; $primary = $j
        }
    }

    $nSite = 0; $nLive = 0
    $siteArr = @()
    if ($hasSites) { $siteArr += @($j.sites) }
    if ($hasUrls) { $siteArr += @($j.urls) }
    foreach ($s in $siteArr) {
        if ($null -eq $s) { continue }
        if ($s -isnot [pscustomobject]) { continue }
        $apiN = Norm-Str $s.api
        $extN = Norm-Str $s.ext
        $typeN = Norm-Str $s.type
        $fp = "$typeN|$apiN|$extN"
        if ($siteSeen.ContainsKey($fp)) { continue }
        $siteSeen[$fp] = $true
        $k = [string]$s.key
        if ([string]::IsNullOrWhiteSpace($k)) { $k = "site_$($sites.Count)" }
        $candidate = $k
        $n = 1
        while ($usedKeys.ContainsKey($candidate)) {
            $n++
            $candidate = "${k}_$n"
        }
        $k = $candidate
        $usedKeys[$k] = 1
        if ([string]$s.key -ne $k) { $s | Add-Member -NotePropertyName key -NotePropertyValue $k -Force }
        [void]$sites.Add($s)
        $nSite++
    }
    if ($hasLives) {
        foreach ($l in @($j.lives)) {
            if ($null -eq $l -or $l -isnot [pscustomobject]) { continue }
            $u = Norm-Str $l.url
            if ([string]::IsNullOrWhiteSpace($u)) { continue }
            if ($u -notmatch '^(https?|rtmps?)://') { continue }
            if ($u -match '^(https?://)?(127\.|localhost|192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)' -or $u -match '^\./|^/') { continue }
            if ($u -match 'iill\.top|nn666\.shop|parklogic\.com|halonice\.com') { continue }
            # list entry URLs, not channel streams (their channels are expanded separately or empty)
            if ($u -match '281049519\.github\.io/tvbox-live-config/nba\.txt|easyzz\.dpdns\.org/api/tv\.png') { continue }
            if ($liveSeen.ContainsKey($u)) { continue }
            $liveSeen[$u] = $true
            [void]$lives.Add($l)
            $nLive++
        }
    }
    if ($nSite -gt 0 -or $nLive -gt 0) { [void]$stats.Add("$($f.Name) : +$nSite sites, +$nLive lives") }
}

# Base config: keep global settings from the largest comprehensive config
$base = @{}
if ($null -ne $primary) {
    foreach ($prop in $primary.PSObject.Properties) {
        if ($prop.Name -notin @('sites', 'urls', 'lives')) { $base[$prop.Name] = $prop.Value }
    }
}
$base['sites'] = $sites.ToArray()
$base['lives'] = $lives.ToArray()
$finalJson = $base | ConvertTo-Json -Depth 30
[System.IO.File]::WriteAllText("$outDir\tvbox_config.json", $finalJson, (New-Object System.Text.UTF8Encoding($false)))

# VOD only
$vod = @{}
foreach ($k in $base.Keys) { if ($k -ne 'lives') { $vod[$k] = $base[$k] } }
$vod['lives'] = @()
[System.IO.File]::WriteAllText("$outDir\tvbox_vod.json", ($vod | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))

# Live only
$live = @{}
foreach ($k in $base.Keys) { if ($k -ne 'sites') { $live[$k] = $base[$k] } }
$live['sites'] = @()
[System.IO.File]::WriteAllText("$outDir\tvbox_live.json", ($live | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))

$summary = @()
$summary += "configs scanned: $($allFiles.Count)"
$summary += "base: $($primarySize) bytes"
$summary += "merged sites (VOD): $($sites.Count)"
$summary += "merged lives (live): $($lives.Count)"
$summary += "output bytes: $((Get-Item "$outDir\tvbox_config.json").Length)"
$summary += '--- per file ---'
$summary += $stats.ToArray()
$summary | Out-File "$root\merge_result.txt" -Encoding UTF8
$summary[0..5] -join "`n"
