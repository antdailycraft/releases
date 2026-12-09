# Static page generation shared by publishing and initial site setup.
function ConvertTo-Html([object]$Value) { [Net.WebUtility]::HtmlEncode([string]$Value) }
function Get-SitePages($Root, $Index, [string]$PublishingApp = '', [string]$PublishingVersion = '', [string]$DownloadUrl = '') {
    $pages = @{}
    $rows = @()
    foreach ($item in $Index.apps) {
        $appRoot = Join-Path $Root $item.id
        $config = Get-Content -Encoding UTF8 (Join-Path $appRoot 'app.json') -Raw | ConvertFrom-Json
        $version = [string]$item.channels.stable.latestVersion
        $name = ConvertTo-Html $config.name
        $id = ConvertTo-Html $item.id
        $icon = ConvertTo-Html $config.icon
        $description = if ($config.PSObject.Properties['description'] -and $config.description) { [string]$config.description } else { "$($config.name) 정식 설치 파일과 변경 사항을 확인하세요." }
        $rows += "<article class=`"app-row`"><img src=`"$id/$icon`" alt=`"$name 캐릭터`" width=`"96`" height=`"96`"><div><h2>$name</h2><p>$(ConvertTo-Html $description)</p><p>Windows x64 · 정식 버전 $(ConvertTo-Html $version)</p></div><a class=`"app-link`" href=`"$id/`">다운로드 및 안내 →</a></article>"
        $download = if ($item.id -eq $PublishingApp -and $DownloadUrl) { $DownloadUrl } elseif ($version) {
            # Read actual GitHub asset names; GitHub normalizes spaces in uploaded names.
            $json = & gh release view "$($item.id)-v$version" --repo antdailycraft/releases --json assets
            if ($LASTEXITCODE -ne 0) { throw 'Could not read installer assets.' }
            $setups = @(($json | ConvertFrom-Json).assets | Where-Object name -Match '(?i)setup\.exe$')
            if ($setups.Count -ne 1) { throw 'Expected exactly one Setup.exe asset.' }
            $setups[0].url
        } else { '' }
        $button = if ($download) { "<a class=`"download`" href=`"$(ConvertTo-Html $download)`">Windows 설치 파일 받기 <span aria-hidden=`"true`">↓</span></a>" } else { '<p>정식 설치 파일을 준비 중입니다.</p>' }
        $versions = @(Get-ChildItem (Join-Path $appRoot 'notes') -Filter '*.md' | Where-Object BaseName -Match '^\d+\.\d+\.\d+$' | ForEach-Object BaseName)
        if ($item.id -eq $PublishingApp -and $PublishingVersion -match '^\d+\.\d+\.\d+$') { $versions += $PublishingVersion }
        $sortedVersions = @($versions | Sort-Object {[version]$_} -Descending -Unique)
        $noteRows = @($sortedVersions | ForEach-Object {
            $label = if ($item.id -eq 'memobin' -and [version]$_ -lt [version]'0.11.0') { '이전 버전(노트만)' } else { '정식 릴리스' }
            "<li><a href=`"https://github.com/antdailycraft/releases/releases/tag/$($item.id)-v$_`">버전 $_ 릴리스 노트<span>$label</span></a></li>"
        })
        $links = ($noteRows | Select-Object -First 5) -join "`n"
        if ($noteRows.Count -gt 5) { $links += '<li><a href="notes/">전체 릴리스 노트 보기<span aria-hidden="true">→</span></a></li>' }
        if (!$links) { $links = '<li>아직 공개 릴리스가 없습니다.</li>' }
        $notesTemplate = Get-Content -Encoding UTF8 (Join-Path $Root 'templates/app/notes.html') -Raw
        $allNotes = if ($noteRows.Count) { $noteRows -join "`n" } else { '<li>아직 공개 릴리스가 없습니다.</li>' }
        $pages["$($item.id)/notes/index.html"] = $notesTemplate.Replace('{{APP_NAME}}',$name).Replace('{{NOTES}}',$allNotes)
        $guide = if (Test-Path (Join-Path $appRoot 'docs/agent-api.html')) { '<li><a href="docs/agent-api.html">에이전트 연결 안내<span aria-hidden="true">→</span></a></li>' } else { '' }
        $updateGuide = if ($item.id -eq 'memobin') { '설정 &gt; 일반에서 새 버전을 확인할 수 있습니다.' } else { '릴리스 노트에서 변경 사항과 설치 안내를 확인하세요.' }
        $html = Get-Content -Encoding UTF8 (Join-Path $Root 'templates/app/index.html') -Raw
        $html = $html.Replace('{{APP_NAME}}',$name).Replace('{{VERSION}}',(ConvertTo-Html $version)).Replace('{{ICON}}',$icon).Replace('{{DOWNLOAD}}',$button).Replace('{{NOTES}}',$links).Replace('{{GUIDE}}',$guide).Replace('{{DESCRIPTION}}',(ConvertTo-Html $description)).Replace('{{UPDATE_GUIDE}}',$updateGuide)
        $pages["$($item.id)/index.html"] = $html
    }
    $pages['index.html'] = (Get-Content -Encoding UTF8 (Join-Path $Root 'templates/index.html') -Raw).Replace('{{APPS}}',($rows -join "`n"))
    return $pages
}
