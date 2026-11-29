$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$out = Join-Path $root 'output'
$res = @()
foreach ($name in @('tvbox_config.json', 'tvbox_vod.json', 'tvbox_live.json')) {
    $path = "$out\$name"
    $txt = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::GetEncoding(65001))
    try {
        $j = $txt | ConvertFrom-Json
        $sites = @($j.sites).Count
        $lives = @($j.lives).Count
        $res += "$name OK size=$((Get-Item $path).Length) sites=$sites lives=$lives keys=$((@($j.PSObject.Properties.Name)) -join ',')"
        if ($name -eq 'tvbox_config.json') {
            $keys = @($j.sites | ForEach-Object { [string]$_.key })
            $dup = @($keys | Group-Object | Where-Object { $_.Count -gt 1 })
            $res += "duplicate site keys: $($dup.Count)"
            $res += "sample site: $(($j.sites[0] | ConvertTo-Json -Compress -Depth 5))"
            $res += "sample live: $(($j.lives[0] | ConvertTo-Json -Compress -Depth 5))"
            $res += "sample site 1000: $(($j.sites[1000] | ConvertTo-Json -Compress -Depth 5))"
        }
    } catch { $res += "$name INVALID: $($_.Exception.Message)" }
}
$res | Out-File "$root\validate_result.txt" -Encoding UTF8
$res | ForEach-Object { $_ }
