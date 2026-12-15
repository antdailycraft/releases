[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9-]*$')][string]$App,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][ValidateSet('stable', 'beta')][string]$Channel,
    [Parameter(Mandatory)][string]$MakeDir,
    [string]$Notes,
    [switch]$DryRun,
    [switch]$LegacyTransition,
    [string]$SigningScript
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
    if ($name -notmatch '-full\.nupkg$' -and $App -eq 'memobin' -and $Channel -eq 'stable') { throw 'Signed feed must be full-only.' }
    $assets += $package
    $feed += "$hash $assetBase/$name $size"
}
if ($feed.Count -eq 0) { throw 'RELEASES is empty.' }
$installers = @(Get-ChildItem -LiteralPath $releaseFile.DirectoryName -File -Filter '*.exe')
if ($installers.Count -eq 0) { throw 'No Windows installer beside RELEASES.' }
$assets += $installers.FullName
$notesText = if ($Notes) { Get-Content -Encoding UTF8 -LiteralPath (Resolve-Path -LiteralPath $Notes).Path -Raw } else { "$($config.name) $Version 릴리스입니다." }
$note = "![$($config.name)](../$($config.icon))`n`n# $($config.name) $Version`n`n채널: $Channel`n`n$notesText"
if ($LegacyTransition -and (Test-Path (Join-Path $root 'memobin/update/stable/FROZEN-AT-0.11.2'))) { throw 'Legacy feed is frozen.' }
$signedMemoBin = $App -eq 'memobin' -and $Channel -eq 'stable'
if ($LegacyTransition -and (!$signedMemoBin -or $Version -ne '0.11.2')) { throw 'Legacy transition is allowed only for MemoBin stable 0.11.2.' }
if ($signedMemoBin -and (!$SigningScript -or !$env:MEMOBIN_UPDATE_PRIVATE_KEY)) { throw 'SigningScript and private key PATH environment variable are required.' }
$feedRelative = if ($signedMemoBin) { "$App/update-signed/$Channel/win32/x64/RELEASES" } else { "$App/update/$Channel/win32/x64/RELEASES" }
$signedFiles = @()
if (!$DryRun -and (& git -C $root status --porcelain)) { throw 'Preparation requires a clean working tree.' }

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
    Write-Output "Feed: $feedRelative (signed stable uses normalized filename-only RELEASES plus signed manifest/signature)"
    if ($LegacyTransition) { Write-Output "Legacy transition: memobin/update/stable/win32/x64/RELEASES and FROZEN-AT-0.11.2" }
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
    if ($signedMemoBin) {
        $full = @($assets | Where-Object { $_ -match '-full\.nupkg$' })
        if ($full.Count -ne 1) { throw 'Exactly one full package required.' }
        $signedDir = Join-Path $root "$App/update-signed/$Channel/win32/x64"
        if (!$DryRun) {
            [IO.Directory]::CreateDirectory($signedDir) | Out-Null
            $package = Get-Item -LiteralPath $full[0]
            Copy-Item -LiteralPath $package.FullName -Destination $signedDir -Force
            Write-Utf8 (Join-Path $signedDir 'RELEASES') "$((Get-FileHash $package.FullName -Algorithm SHA1).Hash.ToLower()) $($package.Name) $($package.Length)"
            $env:MEMOBIN_UPDATE_PACKAGE_BASE_URL = "$assetBase/"
            Invoke-Checked 'node' @($SigningScript, 'sign', $signedDir, $Channel)
            Remove-Item -LiteralPath (Join-Path $signedDir $package.Name) -Force
            $signedFiles = @("$App/update-signed/$Channel/win32/x64/update-manifest.json", "$App/update-signed/$Channel/win32/x64/update-manifest.sig")
        }
    }
    $tempNotes = [IO.Path]::GetTempFileName()
    try {
        Write-Utf8 $tempNotes $notesText
        $existingJson = & gh api "repos/$repository/releases/tags/$tag" 2>$null
        if ($LASTEXITCODE -eq 0) {
            $existing = $existingJson | ConvertFrom-Json
            if ($existing.draft) { throw 'Existing release must be published before feed deployment.' }
            foreach ($asset in $assets) {
                $local = Get-Item -LiteralPath $asset
                $assetName = $local.Name -replace '\s', '.'
                $remote = @($existing.assets | Where-Object name -eq $assetName)
                $digest = 'sha256:' + (Get-FileHash -LiteralPath $asset -Algorithm SHA256).Hash.ToLower()
                if ($remote.Count -ne 1 -or $remote[0].size -ne $local.Length -or $remote[0].digest -ne $digest) { throw "Existing release asset mismatch: $assetName" }
            }
        } else {
        $releaseArgs = @('release', 'create', $tag, '--repo', $repository, '--target', 'main', '--title', "$($config.name) $Version", '--notes-file', $tempNotes, '--draft')
        if ($Channel -eq 'beta') { $releaseArgs += '--prerelease' } else { $releaseArgs += '--latest' }
        Invoke-Checked 'gh' $releaseArgs
        Invoke-Checked 'gh' (@('release', 'upload', $tag, '--repo', $repository) + $assets)
        Invoke-Checked 'gh' @('release', 'edit', $tag, '--repo', $repository, '--draft=false')
        }
    } finally { Remove-Item -LiteralPath $tempNotes -Force }
    if (!$signedMemoBin) { Write-Utf8 (Join-Path $root $feedRelative) ($feed -join "`n") }
    if ($LegacyTransition) {
        if (Test-Path (Join-Path $root 'memobin/update/stable/FROZEN-AT-0.11.2')) { throw 'Legacy feed is already frozen.' }
        $legacyRelative = "$App/update/$Channel/win32/x64/RELEASES"
        Write-Utf8 (Join-Path $root $legacyRelative) ($feed -join "`n")
        $signedFiles += $legacyRelative
        Write-Utf8 (Join-Path $root 'memobin/update/stable/FROZEN-AT-0.11.2') 'Legacy stable feed frozen at 0.11.2; publish future versions only to update-signed/stable.'
        $signedFiles += 'memobin/update/stable/FROZEN-AT-0.11.2'
    }
    Write-Utf8 (Join-Path $root $noteRelative) $note
    Write-Utf8 (Join-Path $root 'apps.json') ($index | ConvertTo-Json -Depth 10)
    foreach ($relative in $pages.Keys) { Write-Utf8 (Join-Path $root $relative) $pages[$relative] }
    Invoke-Checked 'git' (@('add', '--', $feedRelative, $noteRelative, 'apps.json') + @($pages.Keys) + $signedFiles)
    Invoke-Checked 'git' @('commit', '-m', "Release $App $Version ($Channel)")
    Invoke-Checked 'git' @('push', 'origin', 'main')
} finally { Pop-Location }
