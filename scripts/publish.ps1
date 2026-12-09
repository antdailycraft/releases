[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9-]*$')][string]$App,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][ValidateSet('stable', 'beta')][string]$Channel,
    [Parameter(Mandatory)][string]$MakeDir,
    [string]$Notes,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed ($LASTEXITCODE)." }
}
function Write-Utf8([string]$Path, [string]$Text) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)) | Out-Null
    [IO.File]::WriteAllText($Path, $Text + "`n", [Text.UTF8Encoding]::new($false))
}
if ($Version -match '(?i)alpha' -or $Version -notmatch '^\d+\.\d+\.\d+(?:-beta(?:\.\d+)?)?$') {
    throw 'Only x.y.z or x.y.z-beta[.n] versions are allowed; alpha belongs on Google Drive.'
}
if (($Channel -eq 'stable' -and $Version.Contains('-')) -or ($Channel -eq 'beta' -and $Version -notmatch '-beta')) {
    throw 'Stable requires x.y.z; beta requires x.y.z-beta[.n].'
}
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'site.ps1')
$appDir = Join-Path $root $App
if (!(Test-Path (Join-Path $appDir 'app.json'))) { throw "Unknown app: $App" }
$config = Get-Content -Encoding UTF8 (Join-Path $appDir 'app.json') -Raw | ConvertFrom-Json
if ($Channel -notin $config.channels -or 'win32-x64' -notin $config.platforms) { throw 'Unsupported channel/platform.' }
$make = (Resolve-Path -LiteralPath $MakeDir).Path
$releaseFiles = @(Get-ChildItem -LiteralPath $make -Recurse -File -Filter RELEASES)
if ($releaseFiles.Count -ne 1) { throw 'MakeDir must contain exactly one Squirrel RELEASES file.' }
$releaseFile = $releaseFiles[0]
$tag = "$App-v$Version"
$repository = 'antdailycraft/releases'
$assetBase = "https://github.com/$repository/releases/download/$tag"
$assets = @()
$feed = @()
foreach ($line in Get-Content -LiteralPath $releaseFile.FullName) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    if ($line -notmatch '^([a-fA-F0-9]{40})\s+(\S+)\s+(\d+)\s*$') { throw "Invalid RELEASES entry: $line" }
    $hash = $Matches[1]; $name = $Matches[2]; $size = [long]$Matches[3]
    if ($name -notmatch '^[A-Za-z0-9._-]+\.nupkg$' -or $name -match '(?i)alpha' -or !$name.Contains($Version)) { throw "Unexpected package: $name" }
    $package = Join-Path $releaseFile.DirectoryName $name
    if (!(Test-Path -LiteralPath $package)) { throw "Missing package: $name" }
    if ((Get-Item -LiteralPath $package).Length -ne $size -or (Get-FileHash -LiteralPath $package -Algorithm SHA1).Hash -ne $hash) { throw "Package checksum/size mismatch: $name" }
    $assets += $package
    $feed += "$hash $assetBase/$name $size"
}
if ($feed.Count -eq 0) { throw 'RELEASES is empty.' }
$installers = @(Get-ChildItem -LiteralPath $releaseFile.DirectoryName -File -Filter '*.exe')
if ($installers.Count -eq 0) { throw 'No Windows installer beside RELEASES.' }
$assets += $installers.FullName
$notesText = if ($Notes) { Get-Content -Encoding UTF8 -LiteralPath (Resolve-Path -LiteralPath $Notes).Path -Raw } else { "$($config.name) $Version 릴리스입니다." }
$note = "![$($config.name)](../$($config.icon))`n`n# $($config.name) $Version`n`n채널: $Channel`n`n$notesText"
$feedRelative = "$App/update/$Channel/win32/x64/RELEASES"
$noteRelative = "$App/notes/$Version.md"
$originalIndex = Get-Content -Encoding UTF8 (Join-Path $root 'apps.json') -Raw
$index = $originalIndex | ConvertFrom-Json
$entry = @($index.apps | Where-Object id -eq $App)
if ($entry.Count -ne 1) { throw 'apps.json must contain exactly one matching app.' }
$entry[0].channels.$Channel.latestVersion = $Version
$entry[0].channels.$Channel.releaseUrl = "https://github.com/$repository/releases/tag/$tag"
if ($Channel -eq 'stable') { $entry[0].latestVersion = $Version }
$pages = @{}
if ($Channel -eq 'stable') {
    $setupNames = @($installers | Where-Object Name -Match '(?i)setup\.exe$')
    if ($setupNames.Count -ne 1) { throw 'Expected exactly one Setup.exe installer.' }
    $setupAssetName = $setupNames[0].Name -replace '\s', '.'
    $pages = Get-SitePages $root $index $App $Version "$assetBase/$([Uri]::EscapeDataString($setupAssetName))"
}
if ($DryRun) {
    Write-Output "DRY RUN: gh release create $tag --repo $repository (prerelease=$($Channel -eq 'beta'))"
    Write-Output "Assets: $($assets -join ', ')"
    Write-Output "Feed: $feedRelative`n$($feed -join "`n")"
    Write-Output "Would update apps.json, $noteRelative and pages: $($pages.Keys -join ", "); commit and push main. No files or remote state changed."
    return
}
Push-Location $root
try {
    if ((& git branch --show-current) -ne 'main') { throw 'Publishing requires main.' }
    $dirty = & git status --porcelain
    if ($LASTEXITCODE -ne 0 -or $dirty) { throw 'Publishing requires a clean working tree.' }
    Invoke-Checked 'git' @('pull', '--ff-only', 'origin', 'main')
    Invoke-Checked 'gh' @('auth', 'status')
    # Reload prevention: fail if pull changed the metadata prepared above.
    if ((Get-Content -Encoding UTF8 (Join-Path $root 'apps.json') -Raw) -ne $originalIndex) { throw 'Metadata changed; rerun.' }
    $tempNotes = [IO.Path]::GetTempFileName()
    try {
        Write-Utf8 $tempNotes $notesText
        $releaseArgs = @('release', 'create', $tag, '--repo', $repository, '--target', 'main', '--title', "$($config.name) $Version", '--notes-file', $tempNotes, '--draft')
        if ($Channel -eq 'beta') { $releaseArgs += '--prerelease' } else { $releaseArgs += '--latest' }
        Invoke-Checked 'gh' $releaseArgs
        Invoke-Checked 'gh' (@('release', 'upload', $tag, '--repo', $repository) + $assets)
        Invoke-Checked 'gh' @('release', 'edit', $tag, '--repo', $repository, '--draft=false')
    } finally { Remove-Item -LiteralPath $tempNotes -Force }
    Write-Utf8 (Join-Path $root $feedRelative) ($feed -join "`n")
    Write-Utf8 (Join-Path $root $noteRelative) $note
    Write-Utf8 (Join-Path $root 'apps.json') ($index | ConvertTo-Json -Depth 10)
    foreach ($relative in $pages.Keys) { Write-Utf8 (Join-Path $root $relative) $pages[$relative] }
    Invoke-Checked 'git' (@('add', '--', $feedRelative, $noteRelative, 'apps.json') + @($pages.Keys))
    Invoke-Checked 'git' @('commit', '-m', "Release $App $Version ($Channel)")
    Invoke-Checked 'git' @('push', 'origin', 'main')
} finally { Pop-Location }
