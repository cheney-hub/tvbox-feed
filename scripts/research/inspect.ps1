$ErrorActionPreference = 'Stop'
$p = 'C:\NAS\SynologyDrive\Demo\TV\sources'
$out = 'C:\NAS\SynologyDrive\Demo\TV\inspect_result.txt'
$lines = New-Object System.Collections.ArrayList

$rows = @([System.IO.File]::ReadAllLines("$p\config_nanfeng_XC.json") | Where-Object { $_.Trim().Length -gt 0 })
[void]$lines.Add("XC line count: $($rows.Count)")
[void]$lines.Add("First line len: $($rows[0].Length)")
foreach ($i in 0..([Math]::Min(4, $rows.Count - 1))) {
    $h = $rows[$i].Trim()
    try {
        $bytes = New-Object byte[] ([int]($h.Length / 2))
        for ($k = 0; $k -lt $h.Length; $k += 2) { $bytes[$k / 2] = [Convert]::ToByte($h.Substring($k, 2), 16) }
        $txt = [System.Text.Encoding]::UTF8.GetString($bytes)
        [void]$lines.Add("[$i] decoded ($($txt.Length)): $($txt.Substring(0, [Math]::Min(300, $txt.Length)))")
    } catch { [void]$lines.Add("[$i] ERR $($_.Exception.Message)") }
}

# Try concatenating all decoded lines
$sb = New-Object System.Text.StringBuilder
foreach ($h in $rows) {
    $h = $h.Trim()
    if ($h.Length % 2 -ne 0) { continue }
    try {
        $bytes = New-Object byte[] ([int]($h.Length / 2))
        for ($k = 0; $k -lt $h.Length; $k += 2) { $bytes[$k / 2] = [Convert]::ToByte($h.Substring($k, 2), 16) }
        [void]$sb.Append([System.Text.Encoding]::UTF8.GetString($bytes))
    } catch {}
}
$decoded = $sb.ToString()
[System.IO.File]::WriteAllText("$p\config_nanfeng_decoded.txt", $decoded, (New-Object System.Text.UTF8Encoding($false)))
[void]$lines.Add("CONCAT len: $($decoded.Length)")
[void]$lines.Add("CONCAT start: $($decoded.Substring(0, [Math]::Min(400, $decoded.Length)))")
[void]$lines.Add("CONCAT end: $($decoded.Substring([Math]::Max(0, $decoded.Length - 200)))")
try {
    $clean = [regex]::Replace($decoded, '(?m)^\s*//.*$', '')
    $j = $clean | ConvertFrom-Json
    [void]$lines.Add("JSON OK. keys: $($j.PSObject.Properties.Name -join ', ')")
    [void]$lines.Add("sites: $(@($j.sites).Count) lives: $(@($j.lives).Count) urls: $(@($j.urls).Count)")
} catch { [void]$lines.Add("JSON ERR: $($_.Exception.Message)") }

$lines | Out-File $out -Encoding UTF8
"written $($lines.Count) lines"
