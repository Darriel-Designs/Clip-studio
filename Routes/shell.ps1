# Routes for the shell itself (the menu, the status line, what is remembered between starts, a clean stop). Loaded by Serve-Core.ps1 into every worker. ASCII-only source.
#   GET  /api/shell          the pages that exist, the menu's counts, the status line, the menu's fold (and FoldSaved: whether he ever chose it) and the last page (settings.json, as the app keeps them), Missing (a tool)
#   POST /api/shell/fold     { state: 'open' | 'folded' }   Save-MenuFold (Skin-Picker.ps1), the very function the app's window uses
#   POST /api/shell/page     { page: '<name>' }             the last page shown, key 'webPage' in settings.json (written the way Save-MenuFold writes 'menu')
#   POST /api/shell/quit     {}                             the server stops cleanly (the window's Close)
#   GET  /api/shell/looks    the looks a picker offers (Skin-Picker.ps1 $script:SkinList, in its order), each with its colours (Get-ClipTheme), the saved one, the question;
#                            and the font sets and the accents (Skin-Picker.ps1), the ones worn, and Foot, the menu's footer line
#   POST /api/shell/look     { look: '<name>', fonts: 'a'|'b'|'c', accent: '<name>' }   any one or more: Save-SkinChoice (Skin-Picker.ps1), the function the app's own look picker saves with:
#                            settings.json 'skin', 'fontSet', 'accent'

# The finished clips in the order the Preview goes through them, the menu's counts, and the window's one status word.
function Get-ShellFacts {
    $rows = @(Get-PreviewClipFiles)
    $unseen = @($rows | Where-Object { -not $_.Seen }).Count
    $posted = @(Get-ReadyToPostClips).Count
    $folder = Get-RecordingFolder; $found = 0
    foreach ($r in @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { Test-HomeRecordingFile $_ })) {      # M23: the list's own rule (Home-Model.ps1)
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

# A colour of the app's (WPF '#AARRGGBB') as a page writes it: '#RRGGBB', or rgba() when it is see-through. '' when it is not a colour.
function ConvertTo-ShellColour([string]$Hex) {
    if ($Hex -notmatch '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{6})$') { return '' }
    $a = [Convert]::ToInt32($Matches[1], 16); $rgb = $Matches[2].ToUpper()
    if ($a -eq 255) { return "#$rgb" }
    $r = [Convert]::ToInt32($rgb.Substring(0, 2), 16); $g = [Convert]::ToInt32($rgb.Substring(2, 2), 16); $b = [Convert]::ToInt32($rgb.Substring(4, 2), 16)
    return ('rgba({0}, {1}, {2}, {3})' -f $r, $g, $b, ([Math]::Round($a / 255.0, 3)).ToString([Globalization.CultureInfo]::InvariantCulture))
}
# The looks a picker offers, for a page's own picker (the shared dial in Web/ui): what the app's look picker (Skin-Picker.ps1) offers, in its order, with each look's colours by
# job (Get-ClipTheme <name>: the page, a panel, the words, the quieter words, the selected thing, the main button and its words, an "on" thing) so each choice can show itself.
# Saved is the look in settings.json (Get-SkinPick: Control room when none is saved); Ask is whether the Windows app asks when it opens (Get-SkinAsk).
# Worn is the look the web pages wear: the saved one (L5, 11-29: the pages have six looks now, Web\ui\ui.css). FontSet and Accent are the saved font set and accent, FontSets and Accents their
# lists, and Foot the menu's footer line, "Look: Control room" with the default type, "Look: Control room, set A" when one of his sets is worn (sentence case, no dots). Applies says where the Windows app wears the saved look: its windows read the same key;
# on a machine without them (a Mac) the Windows app is not there, and the page is told so rather than shown a change that does not happen (the web pages wear it either way).
function Get-ShellLooks {
    $saved = Get-SkinPick; $fonts = Get-FontSetPick; $accent = Get-AccentPick
    $looks = @(foreach ($k in $script:SkinList) {
        $t = @{}; try { $t = Get-ClipTheme ([string]$k.Name) } catch { Add-SilentError $_ }      # a look that cannot be read gives empty colours, never made-up ones
        [ordered]@{
            Name = [string]$k.Name; Label = [string]$k.Label; Saved = ([string]$k.Name -eq $saved)
            Colours = [ordered]@{ Page = (ConvertTo-ShellColour $t.Bottom); Panel = (ConvertTo-ShellColour $t.Group); Text = (ConvertTo-ShellColour $t.Text); Sub = (ConvertTo-ShellColour $t.Sub)
                Accent = (ConvertTo-ShellColour $t.Accent); Main = (ConvertTo-ShellColour $t.Main); MainText = (ConvertTo-ShellColour $t.MainText); On = (ConvertTo-ShellColour $t.On) }
        }
    })
    $fontSets = @(foreach ($f in $script:FontSetList) { [ordered]@{ Name = [string]$f.Name; Label = [string]$f.Label; Words = [string]$f.Words; Face = [string]$f.Face; Mono = [string]$f.Mono; Saved = ([string]$f.Name -eq $fonts) } })
    $accents = @(foreach ($a in $script:AccentList) { [ordered]@{ Name = [string]$a.Name; Label = [string]$a.Label; Accent = [string]$a.Accent; Main = [string]$a.Main; Saved = ([string]$a.Name -eq $accent) } })
    $lookLabel = [string](@($script:SkinList | Where-Object { $_.Name -eq $saved })[0].Label); $fontFoot = [string](@($script:FontSetList | Where-Object { $_.Name -eq $fonts })[0].Foot)
    $win = [bool](Test-ClipIsWindows)
    return [ordered]@{
        Looks = $looks; Saved = $saved; Ask = [bool](Get-SkinAsk); Worn = $saved; Applies = $(if ($win) { 'windows' } else { 'none' })
        FontSet = $fonts; FontSets = $fontSets; Accent = $accent; Accents = $accents; Foot = ('Look: ' + $lookLabel + $(if ($fontFoot) { ', ' + $fontFoot } else { '' }))
        Said = $(if ($win) { 'These pages and the Windows app both wear the look you save.' } else { 'Not available on this machine: the Windows app. These pages wear the look you save.' })
    }
}

Register-ClipRoute -Method GET -Page shell -Path '/api/shell' -Handler {
    param($R)
    $s = Get-ShellFacts
    $running = @(Get-ClipJobList | ForEach-Object { Update-ClipJobState $_; $_ } | Where-Object { $_.State -eq 'running' }).Count
    Out-ClipJson ([ordered]@{
        Pages = @(Get-ClipPageNames); Fold = (Get-MenuFold); FoldSaved = [bool](Test-MenuFoldSaved); LastPage = (Get-WebLastPage); Opening = $(if ((Get-OpeningPage $s.Rows.Count) -eq 'preview' -and @(Get-StRecordings).Count) { 'stages' } else { Get-OpeningPage $s.Rows.Count })
        Unseen = $s.Unseen; Found = $s.Found; Posted = $s.Posted; Status = $s.Status; Running = $running; TestHooks = [bool]$ClipShared.TestHooks
        Remote = (Get-ClipRemoteView $R)      # Remote-View.ps1 (M8): did this request come from another device, and what may one do; Remote and Lan false without -Lan
        Version = $(if ($ClipShared.ContainsKey('Version')) { [string]$ClipShared.Version } else { [string](Get-ClipCodeVersion) })      # M22: the code this engine runs (Serve-Core.ps1 Get-ClipCodeVersion, read at its start)
        Missing = (Get-ClipToolsMissingSaid)      # M22: the start's "Missing tool: ..." sentence for the pages to show once ('' when nothing is missing; Serve-Core.ps1)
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
    if (@(Get-ClipPageNames) -cnotcontains $pg) { return (Out-ClipError 400 'Not a page.') }      # only a page the shell has (Serve-Core.ps1 Get-ClipPageNames): a made-up name is never saved (JOIN 3, M2's note)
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
Register-ClipRoute -Method GET -Page shell -Path '/api/shell/looks' -Handler {
    param($R)
    Out-ClipJson (Get-ShellLooks)
}
Register-ClipRoute -Method POST -Page shell -Path '/api/shell/look' -MaxBody 256 -Handler {
    param($R)
    $b = $R.Body
    if (-not ($b -is [Management.Automation.PSCustomObject])) { return (Out-ClipError 400 'No look was sent.') }
    foreach ($k in $b.PSObject.Properties.Name) { if ($k -cnotin 'look', 'fonts', 'accent') { return (Out-ClipError 400 "'$k' is not part of a look.") } }
    if (-not @($b.PSObject.Properties).Count) { return (Out-ClipError 400 'No look was sent.') }
    # each of the three, when sent, must be one of the offered names; one wrong name refuses the whole request and writes nothing
    $parts = @(
        @{ Key = 'look'; Now = (Get-SkinPick); Names = @(Get-SkinNames); What = 'looks'; Log = "the look: {0} -> {1} (settings.json 'skin')"; Kind = 'look'; Labels = @($script:SkinList) },
        @{ Key = 'fonts'; Now = (Get-FontSetPick); Names = @(Get-FontSetNames); What = 'font sets'; Log = "the font set: {0} -> {1} (settings.json 'fontSet')"; Kind = 'font'; Labels = @($script:FontSetList) },
        @{ Key = 'accent'; Now = (Get-AccentPick); Names = @(Get-AccentNames); What = 'accents'; Log = "the accent: {0} -> {1} (settings.json 'accent')"; Kind = 'accent'; Labels = @($script:AccentList) })
    $changes = @(); $logs = @(); $said = @(); $want = @{}
    foreach ($p in $parts) {
        if ($b.PSObject.Properties.Name -cnotcontains $p.Key) { continue }
        $v = $b.($p.Key)
        if (-not ($v -is [string]) -or $p.Names -cnotcontains $v) { return (Out-ClipError 400 "Not one of the $($p.What): $($p.Names -join ', ').") }
        $want[$p.Key] = $v
        if ($v -cne $p.Now) {
            $lab = [string](@($p.Labels | Where-Object { $_.Name -eq $v })[0].Label); $changes += $p.Key; $logs += ($p.Log -f $p.Now, $v)
            $said += $(if ($p.Key -eq 'accent') { "Saved: accent $($lab.Substring(0, 1).ToLower() + $lab.Substring(1))." } elseif ($p.Key -eq 'fonts') { "Saved: type $($lab.Substring(0, 1).ToLower() + $lab.Substring(1))." } else { "Saved: $lab." })
        }
    }
    if (-not $changes.Count) { return (Out-ClipDone '' ([ordered]@{ Said = $(if ($want.ContainsKey('look') -and $want.Count -eq 1) { "$([string](@($script:SkinList | Where-Object { $_.Name -eq $want.look })[0].Label)) is the saved look already." } else { 'That is saved already.' }); Looks = (Get-ShellLooks) })) }
    $ok = Use-ClipLock { Save-SkinChoice $(if ($want.ContainsKey('look')) { $want.look } else { '' }) $null $(if ($want.ContainsKey('fonts')) { $want.fonts } else { '' }) $(if ($want.ContainsKey('accent')) { $want.accent } else { '' }) }
    if (-not $ok) { return (Out-ClipError 500 'That look could not be saved.') }
    $tail = $(if ($changes -contains 'look' -and (Test-ClipIsWindows)) { ' The Windows app opens in it next time.' } else { '' })
    Out-ClipDone ($logs -join '; ') ([ordered]@{ Said = ($said -join ' ') + $tail; Looks = (Get-ShellLooks) })
}
