param(
  [Parameter(Mandatory = $true)][string]$RepoUrl,
  [Parameter(Mandatory = $true)][string]$Token,
  [string]$Branch = 'main',
  [string]$SubscribeUrl = '',
  [string]$CommitMessage = 'Weekly clean live update',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pipeline = "$root\scripts\pipeline"

if ($RepoUrl -match 'github\.com[:/]([^/]+)/([^/]+?)(?:\.git)?$') {
  $repoPath = "$($matches[1])/$($matches[2])"
} elseif ($RepoUrl -match '^[^/]+/[^/]+$') {
  $repoPath = $RepoUrl
} else {
  throw "Cannot parse repository from: $RepoUrl"
}
if (-not $SubscribeUrl) {
  $SubscribeUrl = "https://raw.githubusercontent.com/$repoPath/$Branch/output/live_clean_byline.txt"
}
if ($SubscribeUrl -notmatch '^https?://') { throw "SubscribeUrl must be http(s): $SubscribeUrl" }

"==> regenerate clean pointer: $SubscribeUrl"
& powershell -NoProfile -ExecutionPolicy Bypass -File "$pipeline\export_clean.ps1" -Url $SubscribeUrl
if ($LASTEXITCODE -ne 0) { throw "export_clean.ps1 failed" }

$files = @(
  'output\tvbox_config_clean.json',
  'output\tvbox_live_clean.json',
  'output\tvbox_config_clean_byline.json',
  'output\live_clean.txt',
  'output\live_clean_byname.txt',
  'output\live_clean_byline.txt',
  'reports\export_clean_result.txt'
)
if ($DryRun) {
  "DRY RUN - would publish to $repoPath ($Branch)"
  foreach ($f in $files) { "  $f" }
  "  subscribe: $SubscribeUrl"
  return
}

$tmp = Join-Path $env:TEMP ("tvbox-publish-" + [guid]::NewGuid().ToString('N'))
$cloneUrl = "https://x-access-token:$Token@github.com/$repoPath.git"
try {
  "==> clone $repoPath"
  & git clone --quiet --depth 1 --branch $Branch $cloneUrl $tmp
  if ($LASTEXITCODE -ne 0) { throw "git clone failed" }
  New-Item -ItemType Directory -Force -Path "$tmp\output" | Out-Null
  New-Item -ItemType Directory -Force -Path "$tmp\reports" | Out-Null
  foreach ($f in $files) {
    Copy-Item -Path (Join-Path $root $f) -Destination (Join-Path $tmp $f) -Force
  }
  & git -C $tmp add -- $files
  $changed = & git -C $tmp diff --cached --quiet
  if ($LASTEXITCODE -eq 0) {
    "no clean changes to commit"
  } else {
    & git -C $tmp -c user.name='tvbox-bot' -c user.email='tvbox-bot@users.noreply.github.com' commit -m $CommitMessage
    if ($LASTEXITCODE -ne 0) { throw "git commit failed" }
    & git -C $tmp push origin "HEAD:$Branch"
    if ($LASTEXITCODE -ne 0) { throw "git push failed" }
    "published clean outputs to $repoPath ($Branch)"
  }
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
