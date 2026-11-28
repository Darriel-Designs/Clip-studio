# Routes for the shell itself (the menu, the status line, what is remembered between starts, a clean stop). Loaded by Serve-Core.ps1 into every worker. ASCII-only source.
#   GET  /api/shell          the pages that exist, the menu's counts, the status line, the menu's fold and the last page (settings.json, as the app keeps them)
#   POST /api/shell/fold     { state: 'open' | 'folded' }   Save-MenuFold (Skin-Picker.ps1), the very function the app's window uses
#   POST /api/shell/page     { page: '<name>' }             the last page shown, key 'webPage' in settings.json (written the way Save-MenuFold writes 'menu')
#   POST /api/shell/quit     {}                             the server stops cleanly (the window's Close)

# The finished clips in the order the Preview goes through them, the menu's counts, and the window's one status word.
function Get-ShellFacts {
    $rows = @(Get-PreviewClipFiles)
    $unseen = @($rows | Where-Object { -not $_.Seen }).Count
    $posted = @(Get-ReadyToPostClips).Count
    $folder = Get-RecordingFolder; $found = 0
    foreach ($r in @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' })) {
        $found += @(Get-ChildItem -LiteralPath (Get-RecordingClipsFolder $r.FullName) -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue).Count
    }
    # Today's status word (Clip-Home.ps1 Refresh-Status) without its first and last parts, which read Windows processes: what is running now, and whether the background part is on.
    $word = $(if ($unseen -gt 0) { "$unseen clip$(if ($unseen -ne 1) { 's' }) to watch" } elseif ($posted -gt 0) { "$posted clip$(if ($posted -ne 1) { 's' }) ready to post" } else { '' })
    return [pscustomobject]@{ Rows = $rows; Unseen = $unseen; Posted = $posted; Found = $found; Status = $word }
}
function Get-WebLastPage {
    try { if (Test-Path $script:SettingsFile) { $j = Get-Content $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.webPage) { return ([string]$j.webPage).Trim().ToLower() } } } catch { Add-SilentError $_ }
    return ''
}

Register-ClipRoute -Method GET -Page shell -Path '/api/shell' -Handler {
    param($R)
    $s = Get-ShellFacts
    $running = @($ClipShared.Jobs.Values | ForEach-Object { Update-ClipJobState $_; $_ } | Where-Object { $_.State -eq 'running' }).Count
    Out-ClipJson ([ordered]@{
        Pages = @(Get-ClipPageNames); Fold = (Get-MenuFold); LastPage = (Get-WebLastPage); Opening = (Get-OpeningPage $s.Rows.Count)
        Unseen = $s.Unseen; Found = $s.Found; Posted = $s.Posted; Status = $s.Status; Running = $running; TestHooks = [bool]$ClipShared.TestHooks
    })
}
Register-ClipRoute -Method POST -Page shell -Path '/api/shell/fold' -MaxBody 256 -Handler {
    param($R)
    $st = [string]$R.Body.state
    if ($st -notin 'open', 'folded') { return (Out-ClipError 400 'The menu is open or folded.') }
    $was = Get-MenuFold
    $ok = Use-ClipLock { Save-MenuFold $st }
    if (-not $ok) { return (Out-ClipError 400 'The menu is open or folded.') }
    Out-ClipDone "the menu: $was -> $st (settings.json 'menu')"
}
Register-ClipRoute -Method POST -Page shell -Path '/api/shell/page' -MaxBody 256 -Handler {
    param($R)
    $pg = ([string]$R.Body.page).ToLower()
    if ($pg -cnotmatch '^[a-z][a-z0-9-]{0,30}$') { return (Out-ClipError 400 'Not a page.') }
    $was = Get-WebLastPage
    if ($was -eq $pg) { return (Out-ClipDone '') }
    Set-ClipSettingKey 'webPage' $pg
    Out-ClipDone "the last page: '$was' -> '$pg' (settings.json 'webPage')"
}
Register-ClipRoute -Method POST -Page shell -Path '/api/shell/quit' -MaxBody 256 -Handler {
    param($R)
    $ClipShared.Stop = $true
    Out-ClipDone 'the web server was asked to stop'
}
