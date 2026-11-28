# Routes for the Found clips page (Web\pages\review): today's Clip-Review.ps1, with what it runs behind its tabs (Convert-Clip.ps1, Make-Story.ps1, Make-AiCut.ps1,
# Make-FreeCut.ps1, Chat-Clip.ps1). Every word and number the page shows about a clip comes from here, read from the engine: Get-FoundClipFiles, the clip's record in
# clips.json (Update-ClipMeta writes it), Get-MadeClipFiles' naming, Get-AudioTrackCount, Save-ClipToPost, Send-ClipToCapCut. ASCII-only source.
#   GET  /api/review?rec=<name|all>&clip=<rel>&want=<name>   the streams, the clips of the one shown, and the chosen clip's details (Get-RvPage)
#   GET  /api/review/thumb?path=<rel>         the found clip's list still (Clip-Review.ps1 Get-Thumb: 432 x 244, 30 s in, else 1 s in), cached in the temp folder
#   GET  /api/review/clip?path=<rel>[&hear=me|game]   the found clip itself (HTTP Range), or the copy with one sound track that POST hear made
#   GET  /api/review/format?path=<rel>&layout=<k>     a format tile's still, from the format preview job's folder
#   GET  /api/review/chat?path=<rel>          the chat so far for this clip (Chat-Clip.ps1's history file)
#   POST /api/review/save         { path, title, story, rehook, payoff, formats }   Save-Fields: the record's title, story, rehook, payoff, formats, reviewed
#   POST /api/review/payoff       { path, at }        Payoff is here: the payoff at this second, saved with the fields
#   POST /api/review/caption-from { path, who }       whose words become the captions (record 'captionFrom'); me or game only with separate tracks
#   POST /api/review/hear         { path, who }       both, or a copy with only your mic or only the game (ffmpeg, copied without re-encoding)
#   POST /api/review/skip         { path, ...fields } Not a clip: status 'skipped', nothing deleted
#   POST /api/review/delete       { path }            Delete clip: not available yet (the Recycle Bin is Windows-only); says so and deletes nothing
#   POST /api/review/ready        { path, title }     Ready to post: every made version through Save-ClipToPost (the Post rule), the refusals said
#   POST /api/review/capcut       { path, version }   Send to CapCut: the made version being watched, through Send-ClipToCapCut
#   POST /api/review/earlier      { path }            +15 s start: 15 more seconds from the full recording onto the start (ffmpeg copy; the found clip is replaced)
#   POST /api/review/later        { path }            +15 s end: the same at the end
#   POST /api/review/chat-clear   { path }            forget this clip's chat
#   POST /api/review/chat-plan    { path, plan }      Make it this way: the chat's plan put into the form and the record (Set-FormFromChat)
#   POST /api/review/chat-note    { path, text }      a "[Clip Studio]" note in the chat (what the app did with a plan)
#   jobs (Register-ClipJob; watched by GET /api/jobs/status, stopped by POST /api/jobs/cancel):
#   POST /api/review/make         { path, title, story, rehook, payoff, formats, who: me|ai|free }   Make clip: Convert-Clip.ps1 (one format), Make-Story.ps1 (two or
#                                  more), Make-AiCut.ps1 (AI decides), Make-FreeCut.ps1 (AI free hand). One of yours at a time, one of the AI's at a time, as today.
#   POST /api/review/formats      { path, at }        the format tiles' stills (Convert-Clip.ps1 -PreviewDir)
#   POST /api/review/chat         { path, text }      one chat message to Claude about this clip (Chat-Clip.ps1)

. (Join-Path $script:CoreRoot 'Stages.ps1')      # Ready to post asks the Post rule, as Clip-Review.ps1:11 does (Save-ClipToPost: Stages.ps1 loads Post-Rule.ps1)

$script:RvLayouts = [ordered]@{ gameplay = 'Camera on top'; fill = 'Full screen'; fit = 'Whole picture'; hook = 'Hook cut'; story = 'Story cut' }
$script:RvRawName = "Before it's made"
$script:RvMadeName = [ordered]@{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version' }
$script:RvLayoutKey = @{ hook = 'layoutHook'; gameplay = 'layoutGameplay'; story = 'layoutStory'; fill = 'layoutFill'; fit = 'layoutFit' }
$script:RvStatusLabel = @{ made = 'Made'; saved = 'In Post'; capcut = 'In CapCut'; skipped = 'Not a clip' }
$script:RvInv = [Globalization.CultureInfo]::InvariantCulture

# ---------- the clips and their records ----------
function Get-RvTemp { $d = Join-Path ([IO.Path]::GetTempPath()) 'clip-review'; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Force $d) }; return $d }
# One found clip as Clip-Review.ps1 holds it (its $clips list, line 44): the file, its name, its folder, its recording, its rank and where in the recording it was found.
function ConvertTo-RvClip($f) {
    $m = [regex]::Match($f.BaseName, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
    return [pscustomobject]@{ Path = $f.FullName; Base = $f.BaseName; Dir = $f.DirectoryName; Rec = $m.Groups['rec'].Value; Rank = [int]$m.Groups['rank'].Value
        At = ($m.Groups['at'].Value -replace '-', ':'); Rel = (Get-RelPath $f.FullName) }
}
function Get-RvClips { return @(Get-FoundClipFiles | ForEach-Object { ConvertTo-RvClip $_ }) }
# A found clip named by its path under the recordings folder: only an .mp4 that Get-FoundClipFiles lists (the pattern of Serve-Core.ps1's Resolve-ClipFile).
function Resolve-RvClip([string]$Rel) {
    $full = Resolve-InsideRoot (Get-RecordingFolder) $Rel
    if (-not $full -or [IO.Path]::GetExtension($full).ToLower() -ne '.mp4') { return $null }
    foreach ($f in @(Get-FoundClipFiles)) { if ([string]::Equals($f.FullName, $full, $script:PathCmp)) { return (ConvertTo-RvClip $f) } }
    return $null
}
# COPIED FROM Clip-Review.ps1:29-35 (Read-Meta, Get-ClipMeta): the clip's entry in clips.json beside it.
function Read-RvMeta([string]$Dir) {
    $f = Join-Path $Dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Get-RvMeta($Clip) { return (Read-RvMeta $Clip.Dir | Where-Object { $_.clip -eq $Clip.Base } | Select-Object -First 1) }
function Set-RvMeta($Clip, [hashtable]$Values) { Use-ClipLock { Update-ClipMeta (Join-Path $Clip.Dir 'clips.json') $Clip.Base $Values } }
function Get-RvProp($o, [string]$k) { if ($o -and $o.PSObject.Properties[$k]) { return $o.$k }; return $null }
# The settings as Clip-Review.ps1 reads them (line 14-15: layoutHook and rehookText are read from the file itself when Get-ClipSettings leaves them out).
function Get-RvSettings {
    $s = Get-ClipSettings
    foreach ($k in 'layoutHook', 'rehookText') { if (-not $s.PSObject.Properties[$k]) { $v = $null; try { $v = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
    return $s
}
function Get-RvTag($s) { $t = ([string]$s.ratio) -replace ':', 'x'; if (-not $t) { $t = '9x16' }; return $t }
# COPIED FROM Clip-Review.ps1:39-43 (Get-MadeFiles): the versions made of this clip, by kind.
function Get-RvMadeFiles($Clip, [string]$Tag) {
    $made = [ordered]@{}
    foreach ($l in @($script:RvLayouts.Keys) + 'mix', 'alt') { $f = Join-Path (Join-Path $Clip.Dir 'Formatted') "$($Clip.Base) $l $Tag.mp4"; if (Test-Path -LiteralPath $f) { $made[$l] = $f } }
    return $made
}
# The song's name in the clip's record (the moment's song, else the entry's song): the list's title when no headline is written (the audit, ruling 7).
function Get-RvSongTitle($Meta) {
    $mo = Get-RvProp $Meta 'moment'
    foreach ($s in @((Get-RvProp $mo 'song'), (Get-RvProp $Meta 'song'))) { $t = [string](Get-RvProp $s 'title'); if ($t.Trim()) { return $t.Trim() } }
    return ''
}

# ---------- words and times, in the page's one format (the audit, ruling 20) ----------
# COPIED FROM Clip-Review.ps1:290 (Fmt) and 799 (Get-RecLabel)
function Format-RvTime([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Get-RvRecLabel([string]$Rec) { try { return [DateTime]::ParseExact($Rec, 'yyyy-MM-dd HH-mm-ss', $script:RvInv).ToString('ddd d MMM, h:mm tt', $script:RvInv) } catch { return $Rec } }
function Get-RvRecDay([string]$Rec) { try { return [DateTime]::ParseExact($Rec, 'yyyy-MM-dd HH-mm-ss', $script:RvInv).ToString('ddd d MMM', $script:RvInv) } catch { return $Rec } }
# "0:09:47" (where in the recording) as m:ss, or h:mm:ss past an hour
function Format-RvAt([string]$At) {
    $t = 0.0; foreach ($x in ($At -split ':')) { $d = 0.0; [void][double]::TryParse($x, [Globalization.NumberStyles]::Float, $script:RvInv, [ref]$d); $t = $t * 60 + $d }
    $ts = [TimeSpan]::FromSeconds($t); if ($ts.TotalHours -ge 1) { return $ts.ToString('h\:mm\:ss') }; return $ts.ToString('m\:ss')
}
function Get-RvAtSeconds([string]$At) { $t = 0.0; foreach ($x in ($At -split ':')) { $d = 0.0; [void][double]::TryParse($x, [Globalization.NumberStyles]::Float, $script:RvInv, [ref]$d); $t = $t * 60 + $d }; return $t }
# A sentence over 12 words is shown as its first 12 and the whole is its tooltip (the audit, ruling 17). Returns @{ Text; Tip }.
function Get-RvShort([string]$Text, [int]$Words = 12) {
    $t = ([string]$Text).Trim(); $w = @($t -split '\s+' | Where-Object { $_ })
    if ($w.Count -le $Words) { return [ordered]@{ Text = $t; Tip = '' } }
    return [ordered]@{ Text = ((($w | Select-Object -First $Words) -join ' ').TrimEnd(',', ';', ':') + '...'); Tip = $t }
}
# COPIED FROM Clip-Review.ps1:333-337 (Show-Payoff): the Hook cut is built backwards from the payoff (up to 14 s of bridge before it, about 6 s after). An estimate, said as one.
function Get-RvPayoffText([double]$p) { if ($p -lt 8) { return "Payoff at $(Format-RvTime $p): too early, no room for a build-up" }; return "Payoff at $(Format-RvTime $p). Hook cut: about $([int](2 + [Math]::Min(14, $p) + 6)) s" }
# COPIED FROM Clip-Review.ps1:699-704 (Get-VideoSeconds): a file's length as ffmpeg reads it, 0 when it cannot.
function Get-RvSeconds([string]$File) {
    $ff = Get-ClipFfmpeg; if (-not $ff) { return 0.0 }
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-i', $File) 'Normal'
    $m = [regex]::Match([string]$r.Error, 'Duration: (\d+):(\d+):([\d.]+)')
    if ($m.Success) { return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, $script:RvInv) }
    return 0.0
}

# ---------- the page's data ----------
# The streams newest first (Clip-Review.ps1:800 Get-Recs), and which to open on: the one asked for, else the newest that still has a clip you have not dealt with, else the
# newest (Get-StartStream, 826-831).
function Get-RvRecs($Clips) { return @($Clips | ForEach-Object { $_.Rec } | Sort-Object -Unique -Descending) }
function Get-RvStartStream($Clips, $Metas) {
    $recs = @(Get-RvRecs $Clips); if (-not $recs) { return '' }
    foreach ($r in $recs) { foreach ($cl in @($Clips | Where-Object { $_.Rec -eq $r })) { $mt = $Metas[$cl.Path]; if (-not $mt -or -not [string](Get-RvProp $mt 'status')) { return $r } } }
    return $recs[0]
}
# One row of the list (Clip-Review.ps1:306-323 New-ListItem): its headline (else the song's name, else its name "Clip N"), where it came from, and its state chip.
function Get-RvRow($Clip, $Meta) {
    $title = ([string](Get-RvProp $Meta 'title')).Trim(); $song = Get-RvSongTitle $Meta
    $st = [string](Get-RvProp $Meta 'status')
    return [ordered]@{
        Rel = $Clip.Rel; Base = $Clip.Base; Rec = $Clip.Rec; Rank = $Clip.Rank; At = $Clip.At
        Title = $(if ($title) { $title } elseif ($song) { $song } else { "Clip $($Clip.Rank)" }); HasTitle = [bool]$title; Song = $song
        Sub = "Clip $($Clip.Rank): $(Get-RvRecDay $Clip.Rec) stream, at $(Format-RvAt $Clip.At)"
        Status = $st; StatusLabel = $(if ($st -and $script:RvStatusLabel[$st]) { $script:RvStatusLabel[$st] } else { '' })
    }
}
# The chosen clip's details: what Select-Clip (Clip-Review.ps1:364-392) puts into the tabs, Build-Versions (344-356) and Show-Payoff.
function Get-RvDetail($Clip, $Meta, $s) {
    $tag = Get-RvTag $s
    $title = [string](Get-RvProp $Meta 'title')
    $story = $(if (Get-RvProp $Meta 'story') { [string]$Meta.story } elseif (Get-RvProp $Meta 'reason') { [string]$Meta.reason } else { '' })
    $rehook = $(if (Get-RvProp $Meta 'rehook') { [string]$Meta.rehook } elseif ([string]$s.rehookText) { [string]$s.rehookText } else { '' })
    $payoff = $(if ($null -ne (Get-RvProp $Meta 'payoff')) { [double]$Meta.payoff } else { 30.0 })
    $dur = Get-RvSeconds $Clip.Path
    if ($dur -gt 0 -and $payoff -gt $dur - 2) { $payoff = [Math]::Max(0, $dur / 2) }      # Clip-Review.ps1:459: a payoff past the end is put in the middle (shown, saved on the next save)
    $chosen = $(if (Get-RvProp $Meta 'formats') { @($Meta.formats | ForEach-Object { [string]$_ }) } else { @($script:RvLayouts.Keys | Where-Object { [bool]$s.($script:RvLayoutKey[$_]) }) })
    $tracks = ((Get-AudioTrackCount $Clip.Path) -ge 3)
    $cf = $(if (Get-RvProp $Meta 'captionFrom') { [string]$Meta.captionFrom } else { 'both' }); if (-not $tracks) { $cf = 'both' }
    $needs = [bool]((Get-RvProp $Meta 'needsHeadline') -and -not $title.Trim())
    $why = $(if (Get-RvProp $Meta 'why') { [string]$Meta.why } elseif (Get-RvProp $Meta 'reason') { [string]$Meta.reason } else { '' })
    $hook = [string](Get-RvProp $Meta 'hookNote'); $pnote = [string](Get-RvProp $Meta 'payoffNote')
    $made = Get-RvMadeFiles $Clip $tag
    $versions = @([ordered]@{ Key = 'raw'; Name = $script:RvRawName; Rel = $Clip.Rel; Made = $false })
    foreach ($l in $made.Keys) { $versions += [ordered]@{ Key = $l; Name = [string]$script:RvMadeName[$l]; Rel = (Get-RelPath $made[$l]); Made = $true } }
    $recLine = "$(Get-RvRecDay $Clip.Rec) stream, at $(Format-RvAt $Clip.At). Ranked $($Clip.Rank)."
    $whyS = $(if ($why) { [ordered]@{ Text = $why.Trim(); Tip = '' } } else { [ordered]@{ Text = 'No note on record.'; Tip = 'No note was kept for this clip. It was found before the tool started recording its reasons.' } })
    $hookS = $(if ($hook) { [ordered]@{ Text = $hook.Trim(); Tip = '' } } else { [ordered]@{ Text = 'No note on record.'; Tip = '' } })
    $payS = $(if ($pnote) { [ordered]@{ Text = $pnote.Trim(); Tip = '' } } else { [ordered]@{ Text = "Assumed at $(Format-RvTime $payoff). Mark it with Payoff is here."; Tip = "Assumed to be $(Format-RvTime $payoff) into the clip. Mark it yourself with Payoff is here." } })
    return [ordered]@{
        Rel = $Clip.Rel; Base = $Clip.Base; Rec = $Clip.Rec; Rank = $Clip.Rank; At = $Clip.At; Status = [string](Get-RvProp $Meta 'status')
        Title = $title; Story = $story; Rehook = $rehook; Payoff = [Math]::Round($payoff, 1); PayoffText = (Get-RvPayoffText $payoff); Duration = [Math]::Round($dur, 2)
        Formats = @($chosen | Where-Object { $script:RvLayouts.Contains($_) }); HasTracks = $tracks; CaptionFrom = $cf
        Info = $recLine; InfoTip = "From the $($Clip.Rec) stream, at $($Clip.At). Ranked $($Clip.Rank) by the tool."
        Why = $whyS.Text; WhyTip = $whyS.Tip
        NeedsHeadline = $needs; NeedsText = 'Needs a headline. Type one on the Edit tab.'; NeedsTip = 'Needs a headline: none was written for this clip, so none is put on it. Type one on the Edit tab.'
        HookNote = $hookS.Text; HookTip = $hookS.Tip; PayoffNote = $payS.Text; PayoffTip = $payS.Tip
        Versions = @($versions); MadeCount = $made.Count
        TrackTip = $(if ($tracks) { '' } else { 'This clip has one mixed audio track. Recordings made from now on keep your mic and the game apart.' })
    }
}
# Everything the page shows at once: the streams, the list of the one shown, its head line and the chosen clip.
function Get-RvPage([string]$RecArg, [string]$ClipArg, [string]$Want) {
    $s = Get-RvSettings
    $clips = @(Get-RvClips); $metas = @{}; $byDir = @{}
    foreach ($c in $clips) { if (-not $byDir.ContainsKey($c.Dir)) { $byDir[$c.Dir] = @(Read-RvMeta $c.Dir) }; $metas[$c.Path] = ($byDir[$c.Dir] | Where-Object { $_.clip -eq $c.Base } | Select-Object -First 1) }
    $recs = @(Get-RvRecs $clips); $note = ''; $noteTip = ''
    if ($RecArg -eq 'all') { $filter = '' }
    elseif ($RecArg -and $recs -contains $RecArg) { $filter = $RecArg }
    elseif ($Want -and $recs -notcontains $Want) {
        $filter = Get-RvStartStream $clips $metas
        $note = "No clips yet for $(Get-RvRecLabel $Want): showing the newest with some."
        $noteTip = "No clips have been found yet for the $(Get-RvRecLabel $Want) recording, so this is the newest stream that has some. To search that recording, select it on Home and press Find clips."
    }
    elseif ($Want) { $filter = $Want }
    elseif ($ClipArg -and ($hit = $clips | Where-Object { $_.Rel -eq $ClipArg } | Select-Object -First 1)) { $filter = $hit.Rec }      # a clip asked for (api.navigate) opens its own stream
    else { $filter = Get-RvStartStream $clips $metas }
    $shown = @($(if ($filter) { $clips | Where-Object { $_.Rec -eq $filter } } else { $clips }))
    $n = $shown.Count; $i = $(if ($filter) { [array]::IndexOf($recs, $filter) } else { -1 })
    $head = $(if ($filter) { "Found clips [$n], stream $($i + 1) of $($recs.Count)" } else { "Found clips [$n], $($recs.Count) stream$(if ($recs.Count -ne 1) { 's' })" })
    $pick = $null; if ($ClipArg) { $pick = $shown | Where-Object { $_.Rel -eq $ClipArg } | Select-Object -First 1 }; if (-not $pick -and $n) { $pick = $shown[0] }
    $empty = ''; $emptyTip = ''
    if (-not $n) { if ($clips.Count) { $empty = 'No found clips for this stream.' } else { $empty = 'No found clips yet. Find clips on Recordings.'; $emptyTip = 'No found clips yet. On Home, pick a recording and press Find clips. The clips appear here when it is done.' } }
    return [ordered]@{
        Recs = @($recs | ForEach-Object { [ordered]@{ Name = $_; Label = (Get-RvRecLabel $_) } }); Rec = $filter; RecIndex = $i; RecCount = $recs.Count
        RecLabel = $(if ($filter) { Get-RvRecLabel $filter } else { 'All streams' })
        CanNewer = [bool]($filter -and $i -gt 0); CanOlder = $(if ($filter) { [bool]($i -ge 0 -and $i -lt $recs.Count - 1) } else { [bool]($recs.Count -gt 0) }); CanAll = [bool]$filter
        Head = $head; Count = $n; Total = $clips.Count; Empty = $empty; EmptyTip = $emptyTip; Note = $note; NoteTip = $noteTip
        Rows = @($shown | ForEach-Object { Get-RvRow $_ $metas[$_.Path] })
        Clip = $(if ($pick) { Get-RvDetail $pick $metas[$pick.Path] $s } else { $null })
        Layouts = @($script:RvLayouts.Keys | ForEach-Object { [ordered]@{ Key = $_; Name = $script:RvLayouts[$_] } })
    }
}

# ---------- checking what a POST sends ----------
function Get-RvBodyText($Body, [string]$Name, [int]$Max) {
    if (-not $Body -or -not $Body.PSObject.Properties[$Name] -or $null -eq $Body.$Name) { return '' }
    if ($Body.$Name -isnot [string]) { throw "$Name is not text." }
    $t = ([string]$Body.$Name).Trim(); if ($t.Length -gt $Max) { throw "$Name is longer than $Max characters." }
    if ($t -match '[\x00-\x08\x0B\x0C\x0E-\x1F]') { throw "$Name has a control character." }
    return $t
}
function Get-RvBodyNumber($Body, [string]$Name, [double]$Min, [double]$Max) {
    if (-not $Body -or -not $Body.PSObject.Properties[$Name] -or $null -eq $Body.$Name) { throw "No $Name was sent." }
    $v = $Body.$Name; if ($v -is [string] -or $v -is [bool]) { throw "$Name is not a number." }
    $d = 0.0; try { $d = [double]$v } catch { throw "$Name is not a number." }
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d) -or $d -lt $Min -or $d -gt $Max) { throw "$Name is out of range." }
    return $d
}
# The form's fields, checked: title up to 60 characters, story 400, re-hook 40 (today's MaxLength), payoff 0 to 6 hours, formats only the five layouts.
function Get-RvFields($Body) {
    $v = @{ title = (Get-RvBodyText $Body 'title' 60); story = (Get-RvBodyText $Body 'story' 400); rehook = (Get-RvBodyText $Body 'rehook' 40)
            payoff = [Math]::Round((Get-RvBodyNumber $Body 'payoff' 0 21600), 1) }
    $fm = $Body.formats; if ($null -eq $fm) { $fm = @() }
    if ($fm -is [string] -or -not ($fm -is [Array] -or $fm -is [Collections.IList])) { throw 'formats is not a list.' }
    $out = @(); foreach ($x in @($fm)) { if ($x -isnot [string] -or -not $script:RvLayouts.Contains([string]$x)) { throw 'formats names a format that does not exist.' }; if ($out -notcontains $x) { $out += [string]$x } }
    $v.formats = @($script:RvLayouts.Keys | Where-Object { $out -contains $_ })
    return $v
}
# COPIED FROM Clip-Review.ps1:393-398 (Save-Fields): the form into the clip's record, with the time it was reviewed.
function Save-RvFields($Clip, [hashtable]$Fields, [hashtable]$More = @{}) {
    $v = @{ title = $Fields.title; story = $Fields.story; rehook = $Fields.rehook; payoff = $Fields.payoff; formats = @($Fields.formats); reviewed = (Get-Date -Format 's') }
    foreach ($k in $More.Keys) { $v[$k] = $More[$k] }
    Set-RvMeta $Clip $v
}
# The clip a POST names, or a refusal. Usage: $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
function Get-RvPostClip($R) {
    $p = $R.Body.path; if ($p -isnot [string] -or -not $p) { return (Out-ClipError 400 'No clip was named.') }
    $c = Resolve-RvClip ([string]$p); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    return $c
}
function Test-RvJobRunning([string]$Kind, [string]$Key) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq $Kind -and (-not $Key -or $j.Key -eq $Key)) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $j } } }
    return $null
}
function Get-RvShared { Use-ClipLock { if (-not $ClipShared.ContainsKey('ReviewJobs')) { $ClipShared['ReviewJobs'] = [hashtable]::Synchronized(@{}) } }; return $ClipShared['ReviewJobs'] }

# ---------- reading ----------
Register-ClipRoute -Method GET -Page review -Path '/api/review' -Handler {
    param($R)
    Out-ClipJson (Get-RvPage (Get-ClipQuery $R 'rec') (Get-ClipQuery $R 'clip') (Get-ClipQuery $R 'want'))
}
# COPIED FROM Clip-Review.ps1:300-305 (Get-Thumb): 30 seconds in is usually near the moment; a clip shorter than that gets its picture from its first second instead.
Register-ClipRoute -Method GET -Page review -Path '/api/review/thumb' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $d = Join-Path (Get-RvTemp) 'thumbs'; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Force $d) }
    $t = Join-Path $d ("{0}-432.jpg" -f $c.Base)
    if ((Test-Path -LiteralPath $t) -and (Get-Item -LiteralPath $t).LastWriteTimeUtc -lt (Get-Item -LiteralPath $c.Path).LastWriteTimeUtc) { Remove-Item -LiteralPath $t -Force -ErrorAction SilentlyContinue }      # the clip was re-cut since
    $ff = Get-ClipFfmpeg
    foreach ($at in '30', '1') { if (-not (Test-Path -LiteralPath $t) -and $ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $at, '-i', $c.Path, '-frames:v', '1', '-update', '1', '-vf', 'scale=432:244', '-q:v', '4', $t) 'Normal') } }
    if (-not (Test-Path -LiteralPath $t)) { return (Out-ClipError 404 'No still could be made of this clip.') }
    Out-ClipFile $t
}
function Get-RvSoloFile($Clip, [string]$Who) { return (Join-Path (Get-RvTemp) ("solo-{0}-{1}.mp4" -f $Who, (($Clip.Base -replace '[^\w\- ]', '_') -replace ' ', '_'))) }
Register-ClipRoute -Method GET -Page review -Path '/api/review/clip' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $h = [string](Get-ClipQuery $R 'hear')
    if ($h -eq 'me' -or $h -eq 'game') {
        $f = Get-RvSoloFile $c $h
        if (-not (Test-Path -LiteralPath $f) -or (Get-Item -LiteralPath $f).LastWriteTimeUtc -lt (Get-Item -LiteralPath $c.Path).LastWriteTimeUtc) { return (Out-ClipError 404 'That sound track has not been made: press Me or Game again.') }
        return (Out-ClipFile $f)
    }
    if ($h) { return (Out-ClipError 400 'Hear both, me or game.') }
    Out-ClipFile $c.Path
}
function Get-RvFormatDir($Clip) { return (Join-Path (Join-Path (Get-RvTemp) 'web-formats') (($Clip.Base -replace '[^\w\- ]', '_') -replace ' ', '_')) }
Register-ClipRoute -Method GET -Page review -Path '/api/review/format' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $l = [string](Get-ClipQuery $R 'layout'); if (-not $script:RvLayouts.Contains($l)) { return (Out-ClipError 404 'Not a format.') }
    $f = Join-Path (Get-RvFormatDir $c) "$l.png"; if (-not (Test-Path -LiteralPath $f)) { return (Out-ClipError 404 'No still of this format yet.') }
    Out-ClipFile $f
}
# COPIED FROM Clip-Review.ps1:585 (Get-ChatFile) and 632-648 (Load-Chat): the chat so far, kept by Chat-Clip.ps1 beside the app's other temp files.
function Get-RvChatFile($Clip) { return (Join-Path (Join-Path (Get-ClipTempDir) 'clip-chat') (($Clip.Base -replace '[^\w\- ]', '_') + '.json')) }
function Read-RvChat($Clip) {
    $f = Get-RvChatFile $Clip; $hist = @()
    if (Test-Path -LiteralPath $f) { try { $hist = @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @($hist)
}
Register-ClipRoute -Method GET -Page review -Path '/api/review/chat' -Handler {
    param($R)
    $c = Resolve-RvClip (Get-ClipQuery $R 'path'); if (-not $c) { return (Out-ClipError 404 'Not a found clip.') }
    $hist = @(Read-RvChat $c); $last = $hist.Count - 1; $k = 0
    $items = @(foreach ($h in $hist) {
        $txt = [string]$h.text
        $who = $(if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' })
        [ordered]@{ Who = $who; Text = ($txt -replace '^\[Clip Studio\]\s*', ''); Fill = $(if ($k -eq $last) { [string]$h.fill } else { '' }) }
        $k++
    })
    $run = Test-RvJobRunning 'review.chat' $c.Path
    Out-ClipJson ([ordered]@{ Items = @($items); Empty = [bool](-not $hist.Count); Opening = 'Talk this clip through before you make it. Say "make it" when happy.'
        Running = $(if ($run) { $run.Id } else { '' }) })
}

# ---------- changing ----------
Register-ClipRoute -Method POST -Page review -Path '/api/review/save' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Save-RvFields $c $f
    Out-ClipDone "saved the form of $($c.Base) (clips.json: title, story, rehook, payoff $($f.payoff), formats $($f.formats -join ','))" @{ PayoffText = (Get-RvPayoffText $f.payoff) }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/payoff' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body; $at = [Math]::Round((Get-RvBodyNumber $R.Body 'at' 0 21600), 1) } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $f.payoff = $at; Save-RvFields $c $f
    Out-ClipDone "payoff of $($c.Base) set at $at s (clips.json)" @{ Payoff = $at; PayoffText = (Get-RvPayoffText $at); Said = "Payoff set at $(Format-RvTime $at). The cuts are built around it." }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/caption-from' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $who = $R.Body.who; if ($who -isnot [string] -or @('both', 'me', 'game') -cnotcontains $who) { return (Out-ClipError 400 'Captions from both, me or game.') }
    if ($who -ne 'both' -and (Get-AudioTrackCount $c.Path) -lt 3) { return (Out-ClipError 409 'One mixed sound track: captions cannot be split.') }
    Set-RvMeta $c @{ captionFrom = $who }
    $said = switch ($who) { 'me' { 'Captions: only what you say. Make clip to apply it.' } 'game' { 'Captions: only the game. Make clip to apply it.' } default { 'Captions: everything said. Make clip to apply it.' } }
    Out-ClipDone "captions of $($c.Base) from $who (clips.json captionFrom)" @{ CaptionFrom = $who; Said = $said }
}
# COPIED FROM Clip-Review.ps1:674-689 (Hear both / me / game): the same picture with one sound, copied without re-encoding so it is instant.
Register-ClipRoute -Method POST -Page review -Path '/api/review/hear' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $who = $R.Body.who; if ($who -isnot [string] -or @('both', 'me', 'game') -cnotcontains $who) { return (Out-ClipError 400 'Hear both, me or game.') }
    $src = '/api/review/clip?path=' + [Uri]::EscapeDataString($c.Rel)
    if ($who -eq 'both') { return (Out-ClipDone '' @{ Who = 'both'; Src = $src; Said = '' }) }
    if ((Get-AudioTrackCount $c.Path) -lt 3) { return (Out-ClipError 409 'One mixed sound track: your mic and the game cannot be split.') }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return (Out-ClipError 409 'ffmpeg is not on this computer.') }
    $out = Get-RvSoloFile $c $who
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $c.Path, '-map', '0:v:0', '-map', "0:a:$(Get-AudioTrackIndex $c.Path $who)", '-c', 'copy', $out) 'Normal'
    if ($r.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $out)) { return (Out-ClipError 500 'That track could not be played on its own.') }
    Out-ClipDone "made a copy of $($c.Base) with only $(if ($who -eq 'me') { 'the mic' } else { 'the game' }) (temp folder)" @{ Who = $who; Src = ($src + '&hear=' + $who); Said = $(if ($who -eq 'me') { 'Hearing only your mic.' } else { 'Hearing only the game.' }) }
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/skip' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    Save-RvFields $c $f @{ status = 'skipped' }
    Out-ClipDone "marked not a clip: $($c.Base) (clips.json status skipped; nothing deleted)" @{ Status = 'skipped'; StatusLabel = $script:RvStatusLabel['skipped']; Said = 'Marked as not a clip. Nothing was deleted.' }
}
# Today's Delete clip sends the found clip to the Recycle Bin (Clip-Review.ps1:561-580, through a .NET library only Windows has) and a route file may not load. The
# engine has no portable "move to the bin" yet, so nothing is deleted here and the page says so. Refused while the clip is being made, as today.
Register-ClipRoute -Method POST -Page review -Path '/api/review/delete' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    $j = Test-RvJobRunning 'review.make' 'make'
    if ($j) { $x = (Get-RvShared)[[string]$j.Pid]; if ($x -and $x.Path -eq $c.Path) { return (Out-ClipError 409 'This clip is being made. Delete it when that is done.') } }
    return (Out-ClipError 501 'Not available yet: deleting to the Recycle Bin. Nothing was deleted.')
}
# COPIED FROM Clip-Review.ps1:540-559 (Ready to post): every made version through the Post rule (Save-ClipToPost, Post-Rule.ps1); the refused ones are said with the rule's reason.
Register-ClipRoute -Method POST -Page review -Path '/api/review/ready' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $s = Get-RvSettings; $made = Get-RvMadeFiles $c (Get-RvTag $s)
    if ($made.Count -eq 0) { return (Out-ClipError 409 'Make the clip first, then press Ready to post.') }
    $posted = Get-PostedFolder; [void](New-Item -ItemType Directory -Force $posted)
    $title = $f.title -replace '[\\/:*?"<>|]', ''
    $okN = 0; $refused = @()
    foreach ($l in $made.Keys) {
        $name = $(if ($title) { "$title ($($script:RvMadeName[$l])).mp4" } else { Split-Path $made[$l] -Leaf })
        $res = $null; try { $res = Use-ClipLock { Save-ClipToPost $made[$l] $posted $name (Join-Path $c.Dir 'clips.json') $c.Base $l } } catch { Add-SilentError $_ }
        if ($res -and $res.Ok) { $okN++ } else { $refused += "$($script:RvMadeName[$l]): $(if ($res) { $res.Gate.Why } else { 'it could not be saved.' })" }
    }
    if ($okN) { Save-RvFields $c $f @{ status = 'saved' } } else { Save-RvFields $c $f }
    $said = $(if ($okN) { "Sent $okN version$(if ($okN -ne 1) { 's' }) to the Post tab." } else { 'Nothing was sent to the Post tab.' })
    $tip = $(if ($refused) { "Not sent. " + ($refused -join ' ') + ' To overrule that, use Ready to post anyway in the Library, under Finished: it is written in the clip''s history as your call.' } else { '' })
    if ($refused) { $said += ' Some were not checked: see why.' }
    Out-ClipDone "ready to post: $($c.Base): saved $okN file(s) to Posted$(if ($refused) { "; not saved: $($refused -join ' | ')" })" @{ Saved = $okN; Refused = @($refused); Said = $said; Tip = $tip; Status = $(if ($okN) { 'saved' } else { [string](Get-RvProp (Get-RvMeta $c) 'status') }) }
}
# COPIED FROM Clip-Review.ps1:524-539 (Send to CapCut): only a version you made and are watching goes, exactly as made. Send-ClipToCapCut (Common.ps1) is Windows-only: on
# another computer the page says it is not available yet.
Register-ClipRoute -Method POST -Page review -Path '/api/review/capcut' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $made = Get-RvMadeFiles $c (Get-RvTag (Get-RvSettings))
    if ($made.Count -eq 0) { return (Out-ClipError 409 'Make the clip first, then pick a made version.') }
    $v = $R.Body.version; $pick = $null
    if ($v -is [string] -and $v) { foreach ($l in $made.Keys) { if ((Get-RelPath $made[$l]) -eq $v) { $pick = $l } } }
    if (-not $pick) { return (Out-ClipError 409 "Pick a made version next to $($script:RvRawName), then send it.") }
    Save-RvFields $c $f
    if (-not (Test-ClipIsWindows)) { return (Out-ClipError 501 'Not available yet on this computer: sending to CapCut.') }
    $title = $f.title; if (-not $title) { $title = "Clip $($c.Rank)" }
    try { $msg = Send-ClipToCapCut $made[$pick] "$title ($($script:RvMadeName[$pick]))" } catch { return (Out-ClipError 500 "It could not be sent to CapCut: $($_.Exception.Message)") }
    if ($msg -like 'CapCut is not installed*') { return (Out-ClipDone "send to CapCut: $($c.Base) $pick not sent (CapCut is not installed)" @{ Said = 'CapCut is not on this computer: nothing was sent.'; Tip = $msg; Status = [string](Get-RvProp (Get-RvMeta $c) 'status') }) }
    Set-RvMeta $c @{ status = 'capcut' }
    Out-ClipDone "$($c.Base): $pick version sent to CapCut as made (clips.json status capcut)" @{ Said = (Get-RvShort $msg).Text; Tip = $msg; Status = 'capcut' }
}
# COPIED FROM Clip-Review.ps1:705-753 (+15 s start, +15 s end): footage pulled from the full recording, copied without re-encoding, the found clip replaced. Today this runs
# in the window's own thread; it is a stream copy of seconds, so here it is one action, refused while a clip is being made.
function Find-RvRecording($Clip) {
    return (Get-ChildItem -LiteralPath (Get-RecordingFolder) -File -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -eq $Clip.Rec -and $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1)
}
function Invoke-RvMore($R, [string]$End) {
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (Test-RvJobRunning 'review.make' 'make') { return (Out-ClipError 409 'Wait until the clip being made is done, then try again.') }
    $rec = Find-RvRecording $c
    if (-not $rec) { return (Out-ClipError 409 "The full recording is gone: no $(if ($End -eq 'start') { 'earlier' } else { 'later' }) footage to add.") }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return (Out-ClipError 409 'ffmpeg is not on this computer.') }
    $meta = Get-RvMeta $c
    $lead = $(if (Get-RvProp $meta 'leadAdded') { [double]$meta.leadAdded } else { 0.0 }); $tail = $(if (Get-RvProp $meta 'tailAdded') { [double]$meta.tailAdded } else { 0.0 })
    $curStart = [Math]::Max(0.0, (Get-RvAtSeconds $c.At) - $lead)
    Save-RvFields $c $f
    $oldDur = Get-RvSeconds $c.Path; if ($oldDur -le 0) { return (Out-ClipError 500 'The clip could not be measured. It is unchanged.') }
    $out = Join-Path (Get-RvTemp) ("{0}-{1}.mp4" -f $End, [Guid]::NewGuid().ToString('N'))
    if ($End -eq 'start') {
        if ($curStart -lt 1) { return (Out-ClipError 409 'This clip already starts at the start of the recording.') }
        $add = [Math]::Min(15.0, $curStart); $newStart = $curStart - $add
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $newStart.ToString('0.###', $script:RvInv), '-i', $rec.FullName, '-t', ($oldDur + $add).ToString('0.###', $script:RvInv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $out) 'Normal'
        $newDur = $(if ($r.ExitCode -eq 0) { Get-RvSeconds $out } else { 0.0 })
        if ($newDur -le $oldDur) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue; Write-ClipLog "review: $($c.Base): start earlier failed: $($r.Error)"; return (Out-ClipError 500 'Could not add earlier footage. The clip is unchanged.') }
    } else {
        $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $curStart.ToString('0.###', $script:RvInv), '-i', $rec.FullName, '-t', ($oldDur + 15).ToString('0.###', $script:RvInv), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $out) 'Normal'
        $newDur = $(if ($r.ExitCode -eq 0) { Get-RvSeconds $out } else { 0.0 })
        if ($newDur -le $oldDur + 0.5) {
            Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
            if ($r.ExitCode -eq 0) { return (Out-ClipError 409 'The recording ends here: no later footage to add.') }
            Write-ClipLog "review: $($c.Base): end later failed: $($r.Error)"; return (Out-ClipError 500 'Could not add later footage. The clip is unchanged.')
        }
    }
    try { Move-Item -LiteralPath $out -Destination $c.Path -Force -ErrorAction Stop } catch { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue; return (Out-ClipError 500 "Could not replace the clip: $($_.Exception.Message)") }
    $gained = $newDur - $oldDur
    if ($End -eq 'start') { Set-RvMeta $c @{ leadAdded = [Math]::Round($lead + $gained, 1); payoff = [Math]::Round($f.payoff + $gained, 1) } }
    else { Set-RvMeta $c @{ tailAdded = [Math]::Round($tail + $gained, 1) } }
    $n = [int][Math]::Round($gained)
    if ($End -eq 'start') {
        return (Out-ClipDone "$($c.Base): start moved $([Math]::Round($gained, 1)) s earlier (the found clip replaced; clips.json leadAdded, payoff)" @{ Gained = [Math]::Round($gained, 2); Said = "Added $n seconds to the start. Press again for more."
            Tip = "Added $n seconds to the start. Press again for more. Versions and CapCut projects made before still have the old start: press Send to CapCut (or Make clip) to get one with the new start."; At = 0 })
    }
    return (Out-ClipDone "$($c.Base): end moved $([Math]::Round($gained, 1)) s later (the found clip replaced; clips.json tailAdded)" @{ Gained = [Math]::Round($gained, 2); Said = "Added $n seconds to the end. Press again for more."
        Tip = "Added $n seconds to the end. Press again for more. If the big moment is now later, mark it with Payoff is here. Versions made before still have the old ending: press Make clip to get one with the new one."; At = [Math]::Max(0.0, $oldDur - 3) })
}
Register-ClipRoute -Method POST -Page review -Path '/api/review/earlier' -MaxBody 4096 -Handler { param($R) Invoke-RvMore $R 'start' }
Register-ClipRoute -Method POST -Page review -Path '/api/review/later' -MaxBody 4096 -Handler { param($R) Invoke-RvMore $R 'end' }
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-clear' -MaxBody 2048 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    if (Test-RvJobRunning 'review.chat' $c.Path) { return (Out-ClipError 409 'Claude is still answering. Clear it when the answer is in.') }
    $f = Get-RvChatFile $c; if (-not (Test-Path -LiteralPath $f)) { return (Out-ClipDone '') }
    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    Out-ClipDone "cleared the chat of $($c.Base) (temp clip-chat)"
}
# COPIED FROM Clip-Review.ps1:586-594 (Add-ChatNote): what the app did with a plan, kept in the chat as a "[Clip Studio]" line.
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-note' -MaxBody 4096 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $t = Get-RvBodyText $R.Body 'text' 600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (-not $t) { return (Out-ClipError 400 'No note was sent.') }
    $f = Get-RvChatFile $c
    Use-ClipLock {
        $hist = @(Read-RvChat $c)
        $hist += [pscustomobject]@{ role = 'bot'; text = "[Clip Studio] $t"; apply = ''; fill = '' }
        [void](New-Item -ItemType Directory -Force (Split-Path $f))
        Save-TextSafe $f (ConvertTo-Json @($hist) -Depth 4)
    }
    Out-ClipDone "a note in the chat of $($c.Base) (temp clip-chat)"
}
# COPIED FROM Clip-Review.ps1:596-616 (Set-FormFromChat): the chat's plan into the form and the record. Nothing is made here: the page then presses Make clip, as today.
Register-ClipRoute -Method POST -Page review -Path '/api/review/chat-plan' -MaxBody 16384 -Handler {
    param($R)
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $fields = Get-RvFields $R.Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $plan = $R.Body.plan; if ($plan -isnot [string] -or -not $plan -or $plan.Length -gt 12000) { return (Out-ClipError 400 'No plan was sent.') }
    $f = $null; try { $f = $plan | ConvertFrom-Json } catch { $f = $null }
    if (-not $f) { return (Out-ClipDone '' @{ Did = ''; Said = 'Nothing in that plan could be used, so nothing was made.' }) }
    $did = @(); $has = { param($k) $f.PSObject.Properties[$k] -and $null -ne $f.$k }
    $dur = Get-RvSeconds $c.Path
    if (& $has 'headline') { $fields.title = ([string]$f.headline).Trim(); if ($fields.title.Length -gt 60) { $fields.title = $fields.title.Substring(0, 60) }; $did += 'headline' }
    if (& $has 'story') { $fields.story = ([string]$f.story).Trim(); if ($fields.story.Length -gt 400) { $fields.story = $fields.story.Substring(0, 400) }; $did += 'story' }
    if (& $has 'rehook') { $fields.rehook = ([string]$f.rehook).Trim(); if ($fields.rehook.Length -gt 40) { $fields.rehook = $fields.rehook.Substring(0, 40) }; $did += 're-hook line' }
    if (& $has 'payoff') { try { $p = [double]$f.payoff; if ($p -ge 0 -and $p -lt $dur) { $fields.payoff = [Math]::Round($p, 1); $did += "payoff at $(Format-RvTime $fields.payoff)" } } catch { Add-SilentError $_ } }
    if (& $has 'formats') { $want = @($f.formats | ForEach-Object { ([string]$_).ToLower() }); if (@($want | Where-Object { $script:RvLayouts.Contains($_) })) { $fields.formats = @($script:RvLayouts.Keys | Where-Object { $want -contains $_ }); $did += 'formats' } }
    $metaSet = @{}
    $tracks = ((Get-AudioTrackCount $c.Path) -ge 3)
    if (& $has 'caption_from') { $cf = ([string]$f.caption_from).ToLower(); if (@('me', 'game', 'both') -contains $cf -and ($cf -eq 'both' -or $tracks)) { $metaSet.captionFrom = $cf; $did += "captions from $cf" } }
    if (& $has 'ending') { $en = ([string]$f.ending).ToLower(); if (@('none', 'wasted') -contains $en) { $metaSet.ending = $en; $did += $(if ($en -eq 'wasted') { 'WASTED ending' } else { 'no ending effect' }) } }
    if ($f.PSObject.Properties['zooms'] -and $null -ne $f.zooms) {
        $zs = @($f.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at } | ForEach-Object { $tg = ([string]$_.target).ToLower(); if (@('game', 'face', 'all') -notcontains $tg) { $tg = 'game' }
            [pscustomobject]@{ at = [Math]::Round([Math]::Max(0.0, [double]$_.at), 2); seconds = [Math]::Round([Math]::Min(8.0, [Math]::Max(0.4, [double]$_.seconds)), 2); amount = [Math]::Round([Math]::Min(2.5, [Math]::Max(1.05, [double]$_.amount)), 2); target = $tg } } | Select-Object -First 12)
        $metaSet.zooms = @($zs); $did += "$($zs.Count) zoom$(if ($zs.Count -ne 1) { 's' })"
    }
    Save-RvFields $c $fields $metaSet
    if (-not $did) { return (Out-ClipDone '' @{ Did = ''; Said = 'Nothing in that plan could be used, so nothing was made.' }) }
    Out-ClipDone "the chat's plan put into the form of $($c.Base): $($did -join ', ') (clips.json)" @{ Did = ($did -join ', '); Title = $fields.title; Story = $fields.story; Rehook = $fields.rehook; Payoff = $fields.payoff
        PayoffText = (Get-RvPayoffText $fields.payoff); Formats = @($fields.formats); CaptionFrom = $(if ($metaSet.captionFrom) { $metaSet.captionFrom } else { '' }) }
}

# ---------- the long jobs ----------
# COPIED FROM Clip-Review.ps1:400-419 (Start-Convert) and 479-490 (Start-MakeFromForm): one format is Convert-Clip.ps1; two or more are Make-Story.ps1, ONE clip using them
# together. AI decides is Make-AiCut.ps1, AI free hand Make-FreeCut.ps1 (498-516). Yours and the AI's each run one at a time (the key), as today's two slots.
function Get-RvSettingsCopy([hashtable]$Change) {
    $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $o = [ordered]@{}; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value }
    foreach ($k in $Change.Keys) { $o[$k] = $Change[$k] }
    $sf = Join-Path (Get-RvTemp) ('job-settings-' + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 5))
    return $sf
}
Register-ClipJob -Page review -Name make -Key { param($Body) $(if ([string]$Body.who -eq 'ai' -or [string]$Body.who -eq 'free') { 'ai' } else { 'make' }) } -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $Body } catch { return (Out-ClipError 400 $_.Exception.Message) }
    $who = [string]$Body.who; if (@('me', 'ai', 'free') -cnotcontains $who) { return (Out-ClipError 400 'Who edits it: me, ai or free.') }
    $peak = $f.payoff.ToString('0.0', $script:RvInv)
    $res = Join-Path (Get-RvTemp) ("make-" + [Guid]::NewGuid().ToString('N') + '.json')
    if ($who -eq 'me') {
        if (-not $f.formats.Count) { return (Out-ClipError 400 'Tick at least one format first.') }
        if ($f.formats -contains 'hook' -and $f.payoff -lt 8) { return (Out-ClipError 400 "Payoff at $(Format-RvTime $f.payoff) is too early for a Hook cut.") }
        if ($f.formats -contains 'hook' -and -not $f.title) { return (Out-ClipError 400 'The Hook cut needs a headline: type one on the Edit tab.') }
        Save-RvFields $c $f
        $ch = @{}; foreach ($l in $script:RvLayouts.Keys) { $ch[$script:RvLayoutKey[$l]] = ($f.formats.Count -lt 2 -and $f.formats -contains $l) }
        $ch.blur = $ch.layoutFit; $ch.crop = $ch.layoutFill; $ch.editKit = $false; $ch.hook = $true; $ch.hookText = $f.title; $ch.rehookText = $f.rehook
        $sf = Get-RvSettingsCopy $ch
        if ($f.formats.Count -ge 2) {
            $r = Start-ClipJobChild 'Make-Story.ps1' @('-Path', $c.Path, '-Formats', ($f.formats -join ','), '-PeakOffset', $peak, '-SettingsOverride', $sf, '-Quiet')
            $kinds = @('mix'); $mixed = $true; $note = "make $($c.Base): $((($f.formats | ForEach-Object { $script:RvLayouts[$_] }) -join ', ')) together"
        } else {
            $r = Start-ClipJobChild 'Convert-Clip.ps1' @('-Path', $c.Path, '-PeakOffset', $peak, '-SettingsOverride', $sf, '-Quiet')
            $kinds = @($f.formats); $mixed = $false; $note = "make $($c.Base): $($script:RvLayouts[$f.formats[0]])"
        }
    } else {
        $r = $(if ($who -eq 'free') { Start-ClipJobChild 'Make-FreeCut.ps1' @('-Path', $c.Path, '-PeakOffset', $peak, '-ResultFile', $res, '-Quiet') }
               else { $fm = @($f.formats); if (-not $fm) { $fm = @('none') }; Start-ClipJobChild 'Make-AiCut.ps1' @('-Path', $c.Path, '-Formats', ($fm -join ','), '-PeakOffset', $peak, '-ResultFile', $res, '-Quiet') })
        $r.ResultFile = $res; $kinds = @(); $mixed = $false; $note = "$(if ($who -eq 'free') { 'AI free hand' } else { 'AI''s cut' }) of $($c.Base)"
    }
    (Get-RvShared)[[string]$r.Process.Id] = [hashtable]::Synchronized(@{ Path = $c.Path; Rel = $c.Rel; Base = $c.Base; Dir = $c.Dir; Who = $who; Kinds = @($kinds); Mixed = $mixed; Started = (Get-Date); Done = $false; Said = ''; Tip = ''; Made = '' })
    $r.Note = $note
    return $r
} -Progress {
    param($Job)
    $x = (Get-RvShared)[[string]$Job.Pid]; if (-not $x) { return '' }
    if ($Job.State -eq 'running') {
        $sec = [int]([DateTime]::UtcNow - $Job.Started).TotalSeconds
        $what = $(switch ($x.Who) { 'ai' { 'The AI is cutting it' } 'free' { 'The AI is editing free-hand' } default { $(if ($x.Mixed) { 'Making one clip of your formats' } else { "Making the $($script:RvLayouts[$x.Kinds[0]])" }) } })
        return "$what, $sec s so far."
    }
    if ($x.Done) { return (Get-RvEndWord $x) }
    # COPIED FROM Clip-Review.ps1:420-453 (Finish-Job), once, when the job has ended: which versions are new, the record's status, and what is said.
    Use-ClipLock {
        if ($x.Done) { return }
        $clip = [pscustomobject]@{ Path = $x.Path; Base = $x.Base; Dir = $x.Dir }
        if ($x.Who -eq 'me') {
            $made = Get-RvMadeFiles $clip (Get-RvTag (Get-RvSettings))
            $fresh = @($x.Kinds | Where-Object { $made.Contains($_) -and (Get-Item -LiteralPath $made[$_]).LastWriteTime -ge $x.Started.AddSeconds(-2) })
            $missing = @($x.Kinds | Where-Object { $fresh -notcontains $_ })
            if ($fresh) {
                try { Update-ClipMeta (Join-Path $x.Dir 'clips.json') $x.Base @{ status = 'made' } } catch { Add-SilentError $_ }
                $x.Made = [string](Get-RelPath $made[$fresh[0]])
                $x.Said = "Made: $((($fresh | ForEach-Object { $script:RvMadeName[$_] }) -join ', ')). It is in the Library, under Finished."
                if ($x.Mixed -and $made.Contains('alt') -and (Get-Item -LiteralPath $made['alt']).LastWriteTime -ge $x.Started.AddSeconds(-2)) { $x.Said = 'Made one clip of your formats, plus an Other version.'; $x.Tip = 'Made one clip that uses your formats together, plus an Other version of the same clip. Both are in the Library, under Finished.' }
                elseif ($x.Mixed) { $x.Said = 'Made one clip of your formats. It is in the Library.'; $x.Tip = 'Made one clip that uses your formats together. It is in the Library, under Finished.' }
                if ($missing) { $x.Tip = "$($x.Said) Not made: $((($missing | ForEach-Object { $script:RvMadeName[$_] }) -join ', ')). The details are in the app's activity list on Home."; $x.Said += ' Some were not made.' }
            } else { $x.Said = 'Nothing was made. The details are in the activity list.'; $x.Tip = 'Nothing was made. The details are in the app''s activity list on Home.' }
            Write-ClipLog "review: $($x.Base): made $($fresh -join ', ')$(if ($missing) { '; not made ' + ($missing -join ', ') })"
        } else {
            $ar = $null; try { if ($Job.ResultFile -and (Test-Path -LiteralPath $Job.ResultFile)) { $ar = Get-Content -LiteralPath $Job.ResultFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
            if ($ar) { $full = "$([string]$ar.summary)$(if ($ar.ok) { ' It is in the Library, under Finished.' })"; $x.Said = (Get-RvShort $full).Text; $x.Tip = $full }
            elseif ($Job.State -eq 'cancelled') { $x.Said = 'Stopped.' }
            else { $x.Said = 'The AI''s cut did not finish. See the activity log.'; $x.Tip = 'The AI''s cut did not finish. The reason is in the activity log on the Home tab.' }
        }
        if ($Job.State -eq 'cancelled' -and $x.Who -eq 'me' -and -not $x.Made) { $x.Said = 'Stopped. Nothing was made.' }
        $x.Done = $true
    }
    return (Get-RvEndWord $x)
}
# The make job's word once it has ended, for the page: { Said, Tip, Made } as one line of JSON (the page's parseSaid). Made, the finished clip's path under the
# recordings folder, is what sends the page on to the Library under Finished on that clip (Clip-Review.ps1 went there itself); before 11-28 only Said was
# returned, so the page never went on (found by the first end-to-end run on branch one).
function Get-RvEndWord($x) { return (ConvertTo-Json -Compress -InputObject ([ordered]@{ Said = [string]$x.Said; Tip = [string]$x.Tip; Made = [string]$x.Made })) }
# COPIED FROM Clip-Review.ps1:357-363 (Start-FormatPreview): one preview at a time; a new one stops the one before (any clip), as today. So it has no key: a second
# start is never refused, it replaces.
Register-ClipJob -Page review -Name formats -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $at = Get-RvBodyNumber $Body 'at' 0 21600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    foreach ($old in @($ClipShared.Jobs.Values | Where-Object { $_.Kind -eq 'review.formats' })) { if (Stop-ClipJob $old) { Write-ClipLog "review: stopped the format stills before ($($old.Note))" } }
    $out = Get-RvFormatDir $c
    $r = Start-ClipJobChild 'Convert-Clip.ps1' @('-Path', $c.Path, '-PreviewDir', $out, '-PreviewAt', $at.ToString('0.0', $script:RvInv), '-Quiet')
    $r.Note = "format stills of $($c.Base) at $([Math]::Round($at, 1)) s"
    return $r
}
# COPIED FROM Clip-Review.ps1:658-668 (Start-Chat): the form is saved first so Claude sees it as it stands; the message goes in a file beside the result.
Register-ClipJob -Page review -Name chat -Key { param($Body) [string]$Body.path } -Start {
    param($Body)
    $R = [pscustomobject]@{ Body = $Body }
    $c = Get-RvPostClip $R; if ($c -is [hashtable]) { return $c }
    try { $f = Get-RvFields $Body; $t = Get-RvBodyText $Body 'text' 600 } catch { return (Out-ClipError 400 $_.Exception.Message) }
    if (-not $t) { return (Out-ClipError 400 'Type a message first.') }
    Save-RvFields $c $f
    $res = Join-Path (Get-RvTemp) ("chat-" + [Guid]::NewGuid().ToString('N') + '.json'); $msgFile = "$res.msg.txt"
    [IO.File]::WriteAllText($msgFile, $t, (New-Object Text.UTF8Encoding($false)))
    $r = Start-ClipJobChild 'Chat-Clip.ps1' @('-File', $c.Path, '-MessageFile', $msgFile, '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "chat about $($c.Base)"
    return $r
}
