# The desks of the Stages page (piece P5 of the engine build plan, 11-28): what each job's desk shows for one recording, worked out from the engine's record.
# Before 11-28 this was copied into Routes\stages.ps1 out of the WPF screens (Seat-Desk.ps1, Clip-Stages.ps1); it lives here now, one copy. Each function says which
# WPF lines it came from ("FROM <file>:<lines>") and where the audit of 11-28 changed it ("AUDIT <ruling>").
#   Get-StStoryBody / Get-StEditorBody / Get-StDesignerBody / Get-StUnderstandBody / Get-StCheckBody    a desk's body: a list of items the page draws by T
#   Get-StGiven / Get-StNote / Get-StThisRun / Get-StNotesPassed    what a seat was given, the note it left, what this run sent, the notes passed on
# Reads only. Loaded by Stages-Model.ps1 (which this uses for the clip's name, the clock and the words). ASCII-only source.

# ---------- a seat's desk ----------
function New-StAct([string]$Text, [string]$Tip = '', [hashtable]$More = @{}) { $o = [ordered]@{ Text = $Text; Tip = $Tip }; foreach ($k in $More.Keys) { $o[$k] = $More[$k] }; return $o }
function New-StRow([string]$Label, [string]$Text, [string]$Who = '', [bool]$Dim = $false) { return [ordered]@{ Label = $Label; Text = (W $Text); Who = $(if ($Who) { Get-StWho $Who } else { '' }); Dim = $Dim } }
function Get-StDirtyLine($cl, [string]$what) { if ($cl.Meta.PSObject.Properties['seatDirty'] -and $cl.Meta.seatDirty) { return [ordered]@{ T = 'line'; Text = "Changed by you, not made again yet. Press Hand on, at the top of the page, to make $what. The version there is now is set aside first, never deleted." } }; return $null }

# FROM Seat-Desk.ps1:113-171 (Add-StoryDesk) with Clip-Stages.ps1:760-781 (Add-StoryBody -HeldOnly: the held-back moments and the notes)
function Get-StStoryBody($d, $rec, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if ($d.IsWaiting) {
        $b += [ordered]@{ T = 'label'; Text = "Picked, waiting for you [$($d.Waiting.Count)]: nothing is cut yet" }
        foreach ($w in @($d.Waiting)) {
            $mo = $w.Moment; $rows = @()
            if ($mo) {
                $rows += New-StRow 'Song' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording." 'measured'
                if ($mo.after -and [string]$mo.after.words) { $rows += New-StRow 'After' ('"' + ([string]$mo.after.words).Trim() + '"') 'measured' }
                $rows += New-StRow 'Why' ([string]$mo.standsAlone)
            }
            $r = [int]$w.Rank
            $b += [ordered]@{ T = 'card'; Num = $r; Dim = [bool]$w.HeldByYou; Rows = @($rows); Sub = "$(Format-StLen $w.Length), $(if ($w.HeldByYou) { 'held back by you: it will not be cut' } else { 'picked, not cut yet' })"
                Edit = [ordered]@{ Value = [string]$w.Title; Max = 60; Label = "Headline of clip $r"; Tip = 'The headline. Three to six words, never a line of the song. Leave it empty and none is put on.'; Post = '/api/stages/wait-headline'; Body = [ordered]@{ rec = $name; rank = $r } }
                Actions = @(
                    (New-StAct 'Save the headline' 'Written down as yours. The clip is cut with it.' @{ Save = $true }),
                    (New-StAct 'Up' 'Moves it up the order. The clips are cut in your order.' @{ Post = '/api/stages/wait-move'; Body = [ordered]@{ rec = $name; rank = $r; by = -1 } }),
                    (New-StAct 'Down' 'Moves it down the order.' @{ Post = '/api/stages/wait-move'; Body = [ordered]@{ rec = $name; rank = $r; by = 1 } }),
                    $(if ($w.HeldByYou) { New-StAct 'Keep it again' 'Takes the hold off: it is cut with the rest.' @{ Post = '/api/stages/wait-choice'; Body = [ordered]@{ rec = $name; rank = $r; choice = 'kept' } } }
                      else { New-StAct 'Hold it back' 'Your call: this clip is not cut. It is listed as held back by you.' @{ Post = '/api/stages/wait-choice'; Body = [ordered]@{ rec = $name; rank = $r; choice = 'held' } } })) }
        }
    }
    if ($d.Clips.Count) { $b += [ordered]@{ T = 'label'; Text = "Made into clips [$($d.Clips.Count)]$(if ($d.IsWaiting) { ', in an earlier search' })" } }
    elseif (-not $d.IsWaiting) { $b += [ordered]@{ T = 'line'; Text = 'No clip was kept from this recording.' } }
    $open = Get-StDeskClip $d $deskWant; $n = 0
    foreach ($cl in @($d.Clips)) {
        $n++; $mo = $cl.Meta.moment; $who = [string]$cl.Stages.story.by; $held = ([string]$cl.Stages.story.state -eq 'held'); $isOpen = ($open -and $cl.Clip -eq $open.Clip); $base = [string]$cl.Clip
        $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['headline']) { $own = $cl.Meta.seatOwn.headline }
        $headBy = if ($own -or ($cl.Meta.PSObject.Properties['titleBy'] -and [string]$cl.Meta.titleBy -eq 'you')) { 'you' } elseif ($cl.Title -and $mo -and (Get-StageWho ([string]$mo.headlineBy)) -eq 'the AI') { 'the AI' } elseif ($cl.Title) { 'you' } else { '' }
        $rows = @()
        if ($isOpen) {
            if ($mo) {
                $rows += New-StRow 'Song' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording. $([int][Math]::Round([double]$mo.songSeconds)) seconds of it are in the clip." 'measured'
                if ($mo.reaction -and [string]$mo.reaction.what -and [string]$mo.reaction.what -ne 'not written') { $rows += New-StRow 'During' ([string]$mo.reaction.what) $who } else { $rows += New-StRow 'During' 'Not written: the plain rules know when it happens, not what it is.' '' $true }
                if ($mo.after -and [string]$mo.after.words) { $rows += New-StRow 'After' ('"' + ([string]$mo.after.words).Trim() + '"') 'measured' }
                if ($mo.firstThreeSeconds) { $rows += New-StRow 'First 3 s' ((@([string]$mo.firstThreeSeconds.sees, [string]$mo.firstThreeSeconds.hears) | Where-Object { $_ }) -join ' ') $who }
                $rows += New-StRow 'Why' ([string]$mo.standsAlone) $who
            } else { $rows += New-StRow 'Why' $(if ([string]$cl.Meta.why) { [string]$cl.Meta.why } else { 'Not on record.' }) $who }
        }
        $acts = @(
            (New-StAct 'Save the headline' 'Written in the history as yours, with the job''s own line kept beside it. It is put on the clip when the clip is made again.' @{ Save = $true }),
            (New-StAct 'Up' 'Moves it up the order: the order the clips are listed in, and which are the top ones that get worked on.' @{ Post = '/api/stages/move'; Body = [ordered]@{ rec = $name; clip = $base; by = -1 } }),
            (New-StAct 'Down' 'Moves it down the order.' @{ Post = '/api/stages/move'; Body = [ordered]@{ rec = $name; clip = $base; by = 1 } }))
        if ($mo) { $acts += New-StAct 'Move the times' 'Opens this clip at the Editor''s desk, where the start, the end and what is taken out are changed.' @{ Desk = [ordered]@{ Stage = 'cut'; Clip = $base } } }
        if ($held) { $acts += New-StAct 'Keep it again' 'Takes the hold off. It goes on from where it was.' @{ Post = '/api/stages/story-choice'; Body = [ordered]@{ rec = $name; clip = $base; choice = 'kept' } } }
        else { $acts += New-StAct 'Hold it back' 'Your call: this clip is held at Post and marked as held back. It is kept, and you can keep it again.' @{ Post = '/api/stages/story-choice'; Body = [ordered]@{ rec = $name; clip = $base; choice = 'held' } } }
        if (-not $isOpen) { $acts += New-StAct 'Open it' 'Shows the four things this clip is written as, and its note to the Editor.' @{ Desk = [ordered]@{ Stage = 'story'; Clip = $base } } }
        $b += [ordered]@{ T = 'card'; Num = $n; Open = [bool]$isOpen; Dim = $held; Chip = $(if ($headBy) { Get-StWho $headBy } else { 'No headline' })
            Sub = ((Get-StSubLine $cl) + $(if ($held) { ', held back by you' } else { '' }))
            Strike = $(if ($own) { [ordered]@{ Lead = "$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) wrote: "; Text = $(if ([string]$own.text) { [string]$own.text } else { 'no headline' }) } } else { $null })
            Rows = @($rows); Edit = [ordered]@{ Value = [string]$cl.Title; Max = 60; Label = "Headline of clip $n"; Placeholder = (Get-StClipName $cl); Tip = 'The headline. Three to six words, never a line of the song. What you write here is held to the same test as any other.'; Post = '/api/stages/headline'; Body = [ordered]@{ rec = $name; clip = $base } }
            Actions = @($acts) }
    }
    # the held-back moments (Clip-Stages.ps1:760-781)
    $b += [ordered]@{ T = 'label'; Text = "Held back [$(@($d.Held).Count)]" }
    if (-not @($d.Held).Count) { $b += [ordered]@{ T = 'line'; Text = $(if ($d.Understood) { 'Nothing was held back.' } else { 'Holding a clip back with its reason is done for recordings that were understood first.' }) } }
    foreach ($h in @($d.Held)) {
        $kept = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows = @((New-StRow 'Why not' ([string]$h.why)), (New-StRow 'Nominated by' ([string]$h.nominatedBy)))
        if ($null -ne $h.attachedTo -and [string]$h.attachedTo) { $rows += New-StRow 'Where it went' "Kept as the close of the clip about song $([string]$h.attachedTo)." }
        $acts = @()
        if ([string]$h.decidedBy -ne 'you' -and ($d.IsWaiting -or $d.RecordingFile)) {
            $whole = [bool]($h.PSObject.Properties['moment'] -and $h.moment); $at = [double]$h.at
            if ($kept) { $acts += New-StAct 'Leave it held back after all' '' @{ Post = '/api/stages/held-keep'; Body = [ordered]@{ rec = $name; at = $at; keep = $false } } }
            elseif ($d.IsWaiting) { $acts += New-StAct 'Keep it: cut it with the rest' "You overrule the rules for this clip. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you." @{ Post = '/api/stages/held-keep'; Body = [ordered]@{ rec = $name; at = $at; keep = $true } } }
            else { $acts += New-StAct 'Keep it: cut and make it now' "You overrule the rules for this clip. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you. Cutting and making it takes a few minutes." @{ Job = '/api/stages/keep-held'; Body = [ordered]@{ rec = $name; at = $at } } }
        }
        $b += [ordered]@{ T = 'card'; Title = (Get-StHeldTitle $h); Dim = $true; Chips = @($(if ($kept) { 'Kept by you: it will be cut' } else { 'Held back' }), (Get-StWho (Get-StageWho ([string]$h.decidedBy) -Choice))); Rows = @($rows); Actions = @($acts) }
    }
    foreach ($nt in @($d.Notes)) { $b += [ordered]@{ T = 'line'; Text = (W $nt) } }
    return $b
}
# FROM Seat-Desk.ps1:175-221 (Add-EditorDesk: one clip's cut list, open for your hands)
function Get-StEditorBody($d, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if (-not $d.Clips.Count) { return @([ordered]@{ T = 'line'; Text = $(if ($d.IsWaiting) { 'Nothing is cut yet: the run is waiting at the Story writer''s desk.' } else { 'No clip has reached this job.' }) }) }
    $cl = Get-StDeskClip $d $deskWant; $mo = $cl.Meta.moment; $base = [string]$cl.Clip
    if (-not $mo) { return @([ordered]@{ T = 'line'; Text = (W "`"$(Get-StClipName $cl)`" was found by loudness, so it is one stretch with no cut list: $([string]$cl.Stages.cut.line) To change it, use the editor (open it from the Library, under Finished), or send it back to the Editor with a note such as `"end earlier by 4 seconds`".") }) }
    $who = [string]$cl.Stages.cut.by; if ($mo.PSObject.Properties['cutBy'] -and [string]$mo.cutBy -eq 'you') { $who = 'you' }
    $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['cut']) { $own = $cl.Meta.seatOwn.cut }
    $pieces = @(Get-StageList2 $mo.pieces | Sort-Object { [double]$_.start }); $cuts = @(Get-StageList2 $mo.cuts | Sort-Object { [double]$_.start })
    $lines = @("$(Get-StagePlural $pieces.Count 'piece'), $([int][Math]::Round([double]$mo.length)) s. $([int][Math]::Round([double]$mo.songSeconds)) s of it is the song. $(if ($cuts.Count) { "$(Get-StagePlural $cuts.Count 'stretch' 'stretches') taken out." } else { 'Nothing taken out.' })")
    if ($own) { $lines += "$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) had cut it to $([string]$own.line). That cut is kept beside yours." }
    $b += [ordered]@{ T = 'card'; Title = (Get-StClipName $cl); Chips = @((Get-StWho $who)); Lines = @($lines | ForEach-Object { W $_ }) }
    $b += [ordered]@{ T = 'label'; Text = 'The cut list, by the recording''s clock' }
    $all = @(); foreach ($p in $pieces) { $all += [pscustomobject]@{ At = [double]$p.start; Kind = 'piece'; It = $p; N = 0 } }; $k = 0; foreach ($x in $cuts) { $k++; $all += [pscustomobject]@{ At = [double]$x.start; Kind = 'cut'; It = $x; N = $k } }
    foreach ($r in ($all | Sort-Object At, Kind)) {
        $it = $r.It; $span = "$(Get-StClockTenth ([double]$it.start)) to $(Get-StClockTenth ([double]$it.end))"
        if ($r.Kind -eq 'piece') { $b += [ordered]@{ T = 'cutrow'; Kind = 'piece'; Span = $span; Text = (W "Kept: $([string]$it.what)"); Right = ((([double]$it.end - [double]$it.start)).ToString('0.0', $script:StInv) + ' s') } }
        else {
            $said = ''; if ([string]$it.words) { $said = '  Said there: "' + ([string]$it.words).Trim() + '"' }
            $b += [ordered]@{ T = 'cutrow'; Kind = 'cut'; Span = $span; Text = (W "Out, $(([double]$it.seconds).ToString('0.0', $script:StInv)) s: $([string]$it.why).$said"); Who = (Get-StWho (Get-StageWho ([string]$it.by) -Choice))
                Action = (New-StAct 'Put it back' 'This stretch goes back into the clip. Held to the same rules as any cut.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = 'putBack'; index = [int]$r.N } }) }
        }
    }
    $b += [ordered]@{ T = 'label'; Text = 'Move the start or the end' }
    $b += [ordered]@{ T = 'buttons'; Actions = @(foreach ($pair in @(@('Start 1 s earlier', 'startEarlier'), @('Start 1 s later', 'startLater'), @('End 1 s earlier', 'endEarlier'), @('End 1 s later', 'endLater'))) {
        New-StAct $pair[0] 'Held to the same rules as any cut. Nothing outside the found clip can be shown.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = $pair[1] } } }) }
    $b += [ordered]@{ T = 'label'; Text = 'Take a stretch out' }
    $b += [ordered]@{ T = 'takeout'; Tip = 'A time on the recording''s clock, as in the list above: 4:12 or 4:12.5'; Action = (New-StAct 'Take it out' 'The stretch comes out of the clip, as yours. It must lie inside one kept piece.' @{ Post = '/api/stages/cut'; Body = [ordered]@{ rec = $name; clip = $base; act = 'takeOut' } }) }
    $dl = Get-StDirtyLine $cl 'the clip with your cut'; if ($dl) { $b += $dl }
    $b += [ordered]@{ T = 'line'; Text = 'Times are word times. Your cuts stay where you put them.' }      # AUDIT 17, L9 (Seat-Desk.ps1:220)
    return $b
}
# FROM Seat-Desk.ps1:225-262 (Add-DesignerDesk), with AUDIT 17 (L2, L3) and AUDIT 3 (the clips' rows under it in grey: no red rows at the foot of the desk)
function Get-StDesignerBody($d, [string]$deskWant) {
    $b = @(); $name = Split-Path $d.Dir -Leaf
    if (-not $d.Clips.Count) { return @([ordered]@{ T = 'line'; Text = 'No clip has reached this stage.' }) }
    $cl = Get-StDeskClip $d $deskWant; $pic = Get-CrewPicture $cl.Meta; $top = Get-CrewTop
    $b += [ordered]@{ T = 'label'; Text = 'Who is on top' }
    $b += [ordered]@{ T = 'seg'; Label = 'Who is on top'; Value = $top; Tip = 'Equal panels; each face zoomed to the same size.'; Post = '/api/stages/top'; Body = [ordered]@{ rec = $name }
        Items = @([ordered]@{ Value = 'left'; Text = 'The person on the left of the camera' }, [ordered]@{ Value = 'right'; Text = 'The person on the right of the camera' }) }
    $b += [ordered]@{ T = 'line'; Text = 'Who is on top when two faces are stacked. Same as in Settings.'; Tip = 'When two close-ups are stacked. It is your choice, and the same one as in Settings. The panels are equal while nobody speaks, and each close-up has its own zoom so that both faces come out the same size.' }
    $b += [ordered]@{ T = 'label'; Text = "The two faces in `"$(Get-StClipName $cl)`"" }
    if (-not $pic.Stacked) { $b += [ordered]@{ T = 'line'; Text = 'Not a stacked clip: no two faces to compare.' } }
    else {
        $rows = @((New-StRow 'Made with on top' $(if ($pic.Top) { "The person on the $($pic.Top) of the camera." } else { 'Not on record: it was made before this was kept. The person on the left, unless Settings said otherwise then.' })))
        $bars = @()
        if ($pic.Faces) {
            $ic = @(Get-StageList2 $pic.Faces.inClip)
            if ($ic.Count -ge 2) { $mx = [Math]::Max(1.0, [Math]::Max([double]$ic[0], [double]$ic[1])); foreach ($pr in @(@('Top face', [double]$ic[0]), @('Lower face', [double]$ic[1]))) { $bars += [ordered]@{ Label = $pr[0]; Share = [Math]::Round($pr[1] / $mx, 4); Text = "$([int][Math]::Round($pr[1])) px, eye to chin" } } }
            $rows += New-StRow 'How far apart' "$([double]$pic.Faces.apart)%. $(if ($pic.Faces.even) { 'The same size, within 5 percent.' } else { 'Not the same size.' })"
            if ($pic.Line) { $rows += New-StRow 'How' $pic.Line }
            if ([string]$pic.Faces.said -match ':\s*([^:]+)$') { $rows += New-StRow 'What was done' (Get-CrewSentence $Matches[1]) }
            if ($pic.Split) { $rows += New-StRow 'The panels' (Get-CrewSentence $pic.Split) }
            $rows += New-StRow 'Measured' 'When the clip was made, from the face boxes followed through it. The check measures both faces again on the finished file.'
        } else { $rows += New-StRow 'The two faces' 'Not measured: this clip was made before the faces were matched. Make it again and the sizes are kept here.' '' $true }
        $ck = $null; foreach ($v in @($cl.Meta.PSObject.Properties | Where-Object { $_.Name -like 'check_*' })) { $cm = $v.Value; if ($cm) { $x = @(Get-StageList2 $cm.checks | Where-Object { [string]$_.id -eq 'faces-even' }) | Select-Object -First 1; if ($x) { $ck = $x; break } } }
        if ($ck) { $rows += New-StRow 'On the finished file' (Get-CrewSentence ([string]$ck.value)) }
        $b += [ordered]@{ T = 'pairs'; Rows = @($rows); Bars = @($bars) }
    }
    $dl = Get-StDirtyLine $cl 'the clip again'; if ($dl) { $b += $dl }
    $b += [ordered]@{ T = 'rule' }
    foreach ($x in @($d.Clips)) { $b += Get-StBlock $x 'look' }
    return $b
}
# FROM Clip-Stages.ps1:783-803 (Add-UnderstandBody: the songs found, what ran on this PC)
function Get-StUnderstandBody($d) {
    $b = @(); $u = $d.Understood
    if (-not $u) { return @([ordered]@{ T = 'line'; Text = 'Not used for this recording: it was not understood first, so there are no songs, people or words on record for it.' }) }
    $b += [ordered]@{ T = 'label'; Text = "Songs found [$($u.SongCount)]" }
    foreach ($s in @($u.Songs)) {
        $parts = @(Get-StageList2 $s.parts); $named = [bool][string]$s.title
        $when = if ($parts.Count) { (@($parts | ForEach-Object { "$(Get-StageClock ([double]$_.start)) to $(Get-StageClock ([double]$_.end))" }) -join ', ') } else { 'not on record' }
        $rows = @((New-StRow 'Plays' "$when of the recording"), (New-StRow 'How the name is known' $(if ($named) { [string]$s.titleBy } else { 'No name could be read off the player on screen. A name is never guessed.' }) '' (-not $named)))
        if ([string]$s.titleDoubt) { $rows += New-StRow 'In doubt' ([string]$s.titleDoubt) '' $true }
        $b += [ordered]@{ T = 'card'; Title = $(if ($named) { [string]$s.title } else { 'A song the app could not name' }); Right = [string]$s.artist; Chips = @($(if ([string]$s.titleHow) { [string]$s.titleHow })); Rows = @($rows) }
    }
    $b += [ordered]@{ T = 'label'; Text = 'What ran on this PC' }
    $tools = (Read-StageJson (Join-Path $d.Dir 'understanding.json')).tools; $rows = @()
    if ($tools) { foreach ($pair in @(@('Sound', 'sound'), @('The screen', 'screen'), @('Faces', 'faces'), @('Words', 'words'), @('Naming a song by its sound', 'songBySound'))) { if ([string]$tools.($pair[1])) { $rows += New-StRow $pair[0] (([string]$tools.($pair[1])) -replace '\s*Turning it on .*$', '') } } }
    if (-not $u.SpeakersTold -and $u.SpeakersWhy) { $rows += New-StRow 'Who is speaking when' $u.SpeakersWhy '' $true }
    $b += [ordered]@{ T = 'pairs'; Rows = @($rows) }
    return $b
}
# FROM Clip-Stages.ps1:807-872 (Add-CheckBody: each clip's checks as one line that opens to each version; the door to send it back)
function Get-StCheckBody($d) {
    $b = @(); $cols = @()
    foreach ($cl in @($d.Clips)) { $lays = @(@($cl.Made) + @(Get-StageLayouts $cl.Meta) | Select-Object -Unique | Where-Object { $cl.Meta."check_$_" }); if ($lays.Count) { $cols += , @($cl, $lays) } }
    if (-not $cols.Count) { $b += [ordered]@{ T = 'line'; Text = 'No finished clip of this recording has been checked yet. A clip is checked as soon as it is made.' } }
    foreach ($pair in $cols) {
        $cl = $pair[0]; $lays = @($pair[1])
        $all = @(); foreach ($lay in $lays) { $all += @(Get-StageList2 $cl.Meta."check_$lay".checks) }
        $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }).Count; $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' }).Count
        $chips = @(); if ($fail) { $chips += "$fail failed" }; if ($not) { $chips += "$not not checked" }; $chips += $(if ($all.Count) { "$pass of $($all.Count) passed" } else { 'Not checked' })
        $vers = @(foreach ($lay in $lays) {
            $ck = $cl.Meta."check_$lay"; $list = @(Get-StageList2 $ck.checks)
            $bad = @(@($list | Where-Object { [string]$_.result -eq 'fail' }) + @($list | Where-Object { [string]$_.result -notin 'pass', 'fail' }))
            [ordered]@{ Head = ((Get-StageLayoutLabel $lay) + $(if ([string]$ck.checked) { ", checked $(Get-StTimeWord ([string]$ck.checked) -Day)" } else { '' })); Said = $(if (-not $list.Count) { W ([string]$ck.said) } else { '' })
                Bad = @(foreach ($f in $bad) { [ordered]@{ Name = [string]$f.name; Said = (W ([string]$f.said)); Value = [string]$f.value; Failed = ([string]$f.result -eq 'fail') } })
                All = @(foreach ($k in $list) { $r = [string]$k.result; [ordered]@{ Name = [string]$k.name; Value = $(if ($r -eq 'pass' -or $r -eq 'fail') { [string]$k.value } else { 'not checked' }); Result = $r; Tip = (W ([string]$k.said + $(if ([string]$k.value) { ' Measured: ' + [string]$k.value } else { '' }))) } }) } })
        $act = $null
        $stopped = @($lays | Where-Object { [string]$cl.Meta."check_$_".result -ne 'passed' } | Select-Object -First 1)
        if ($stopped.Count) { $sg = Get-SendBackSuggestion $cl.Meta."check_$($stopped[0])"; $act = New-StAct 'Open clip' "$($sg.Why) Send it back to $(Get-CrewThe (Get-CrewSeatOfStage $sg.Stage)) with a note, or pass it anyway, on the clip's page." @{ Open = [string]$cl.Clip } }
        $b += [ordered]@{ T = 'check'; Key = "check|$($cl.Clip)"; Title = (Get-StClipName $cl); Chips = @($chips); Versions = @($vers); Action = $act }
    }
    $unchecked = @($d.Clips | Where-Object { [string]$_.Stages.check.state -eq 'not done yet' })
    if ($unchecked.Count -and $cols.Count) { $b += [ordered]@{ T = 'line'; Text = ('Not checked yet: ' + ((@($unchecked | ForEach-Object { Get-StClipName $_ })) -join ', ') + '.') } }
    $b += [ordered]@{ T = 'line'; Text = 'Measured only: a check cannot hear a bad join.'; Tip = 'The checks measure the finished file: levels, lengths, frames and word times. They cannot hear a bad join or judge whether the clip is a good one.' }      # AUDIT 14, 17 (L10)
    return $b
}
# FROM Seat-Desk.ps1:274-301 (Show-DeskGiven: what a seat was given, read from the record)
function Get-StGiven([string]$seat, $d, $cl) {
    $u = $d.Understood; $rows = @()
    $prev = { param([string]$id) if ($cl -and $cl.Seats -and [string]$cl.Seats.$id.note.did) { return [string]$cl.Seats.$id.note.did }; return 'Nothing yet.' }
    switch ($seat) {
        'labeller' { $rows += New-StRow 'The recording' $(if ($u -and $u.Seconds -gt 0) { "$([int][Math]::Max(1, [Math]::Round($u.Seconds / 60.0))) minutes of it. Nothing else: this job reads no other job's work." } else { 'Nothing is on record: this recording was not understood first.' }) }
        'story' {
            $rows += New-StRow 'From the Labeller' $(if ($u) { "$(Get-StagePlural $u.SongCount 'song'), $($u.Named) named. $(if ($u.WordCount) { "$($u.WordCount) words $($u.Words)." } else { "Words $($u.Words)." }) $(if ($null -ne $u.People) { "$(Get-StagePlural $u.People 'person' 'people') on camera." })" } else { 'Nothing: this recording was not understood first, so its clips were found by loudness.' })
            $rows += New-StRow 'From the rules' "$(Get-StagePlural ($d.Clips.Count + @($d.Waiting).Count) 'clip') found, $(@($d.Held).Count) held back."
            $focus = ''; try { $focus = ([string](Get-ClipSettings).focus).Trim() } catch { Add-SilentError $_ }
            $rows += New-StRow 'From you' $(if ($focus) { '"' + $focus.Trim() + '"' } else { 'Nothing typed under "Clips to include" in Settings.' })
            if ($cl -and $cl.Seats -and [string]$cl.Seats.labeller.note.unsure) { $rows += New-StRow 'The Labeller''s note' ([string]$cl.Seats.labeller.note.unsure) '' $true }
        }
        'editor' {
            $rows += New-StRow 'From the Story writer' (& $prev 'story')
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.keep) { $rows += New-StRow 'It must keep' ([string]$cl.Seats.story.note.keep) }
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.unsure) { $rows += New-StRow 'It was unsure of' ([string]$cl.Seats.story.note.unsure) '' $true }
            $rows += New-StRow 'From the Labeller' $(if ($u) { "The words in and around the clip, $($u.Words), and where the song plays." } else { 'No words: this recording was not understood first.' })
        }
        'designer' { $rows += New-StRow 'From the Editor' (& $prev 'editor'); if ($cl -and $cl.Seats -and [string]$cl.Seats.editor.note.keep) { $rows += New-StRow 'It must keep' ([string]$cl.Seats.editor.note.keep) }; $rows += New-StRow 'From you' 'Your Brand: the caption look, the kit and the cover template.' }
        'sound' { $rows += New-StRow 'From the Designer' (& $prev 'designer'); $rows += New-StRow 'The finished file' 'Measured with the broadcast loudness meter, before and after.' }
        'gate' { $rows += New-StRow 'From Sound' (& $prev 'sound'); $rows += New-StRow 'From the Designer' (& $prev 'designer'); $rows += New-StRow 'The finished file' 'Its frames, its sound and the word times: measured, not heard.' }
        'poster' { $rows += New-StRow 'From the check' (& $prev 'gate') }
    }
    return @($rows)
}
# FROM Seat-Desk.ps1:303-318 (Show-DeskNote: the note a seat left the next one, and your own note of what to keep)
function Get-StNote([string]$seat, $cl) {
    $next = Get-CrewNextSeat $seat; $s = $null; if ($cl -and $cl.Seats) { $s = $cl.Seats.$seat }
    $rows = @(); if ($s) { foreach ($pair in @(@('Did', 'did'), @('Why', 'why'), @('Keep', 'keep'), @('Unsure', 'unsure'))) { $t = ([string]$s.note.($pair[1])) -replace "this seat's job", 'this job'; if ($t) { $rows += New-StRow $pair[0] $t.Trim() '' ($pair[1] -eq 'unsure') } } }
    $own = ''; if ($cl -and $cl.Meta.PSObject.Properties['seatNotes'] -and $cl.Meta.seatNotes -and $cl.Meta.seatNotes.PSObject.Properties[$seat]) { $own = [string]$cl.Meta.seatNotes.$seat.keep }
    return [ordered]@{ Title = $(if ($next) { "Its note to $(Get-CrewThe $next)" } else { 'Its note to you' }); For = $(if ($cl) { "For `"$(Get-StClipName $cl)`". It goes with the clip." } else { 'There is no clip yet, so there is no note.' })
        Rows = @($rows); None = 'Nothing yet: this job has not worked on this clip.'; Keep = [ordered]@{ Show = [bool]($cl -and $next); Head = $(if ($next) { "What $(Get-CrewThe $next) must keep, in your words" } else { '' }); Value = $own; Rule = "Also make it a rule for $(Get-CrewThe $seat)"; Clip = $(if ($cl) { [string]$cl.Clip } else { '' }) } }
}
# FROM Seat-Desk.ps1:59-79 (Show-ThisRun: what the seats sent, read from the run's ledger)
function Get-StThisRun($d) {
    $rows = @(); $lines = @(); $l = Get-CrewRunLedger $d.Dir; $u = $d.Understood
    if ($l.Known) {
        $rows += New-StRow 'Calls to the AI' "$($l.Calls) of $($l.Limit)"
        if ($l.Calls) { $rows += New-StRow 'On' $l.On; $rows += New-StRow 'Sent off this PC' "the words heard, once ($($l.Lines) lines of text); $(Get-StagePlural $l.Stills 'still picture')" }
        else { $rows += New-StRow 'Sent off this PC' 'nothing'; if ($l.NotAsked) { $lines += (W $l.NotAsked) } }
        if ($l.Stayed.Count) { $rows += New-StRow 'Stayed on this PC' ($l.Stayed -join ', ') }
        if ($l.Login) { $rows += New-StRow 'Claude login used' $l.Login }
        foreach ($sw in @($l.Switches)) { $lines += (W $sw) }
    } else { $lines += 'This recording was made before the app kept a count for the jobs, so no call is on record for it. The next run writes one.' }
    if ($u) { $rows += New-StRow 'Naming a song by its sound' $(if ($u.SongBySound -match '^switched off') { 'off: nothing sent' } elseif ($u.SongBySound) { 'on: a piece of each song was sent' } else { 'not on record' }) }
    $lgs = @(); try { $lgs = @(Get-ClaudeLoginStates) } catch { Add-SilentError $_ }
    if ($lgs.Count -gt 1 -or @($lgs | Where-Object { $_.State -ne 'ready' }).Count) { foreach ($lg in $lgs) { $rows += New-StRow "Claude login: $($lg.Name)" "$($lg.Said). $($lg.UsedSaid)." } }
    $waits = switch (Get-RunWaits) { 'story' { 'A run waits for you after Story.' } 'never' { 'A run does not wait: clips that pass their check go into the post queue.' } default { 'A run waits for you before Post.' } }
    $ws = @(Get-CrewWaitSeats | ForEach-Object { Get-CrewSeatName $_ }); if ($ws.Count) { $waits += " It also stops at: $($ws -join ', ')." }
    $lines += "No video and no sound is ever sent by a job. $waits Nothing is posted without your yes."
    return [ordered]@{ Rows = @($rows); Lines = @($lines) }
}
# FROM Seat-Desk.ps1:44-56 (Show-NotesPassed)
function Get-StNotesPassed($d) {
    $named = @($d.Clips | ForEach-Object { $c = $_; [pscustomobject]@{ Clip = $c.Clip; Title = (Get-StClipName $c); Rank = $c.Rank; Meta = $c.Meta; Seats = $c.Seats } })      # AUDIT 7: the clip's name, not "Clip 3"
    return @(Get-CrewNotesPassed $named 4 | ForEach-Object { [ordered]@{ Head = "$($_.From) to $($_.To), $($_.Clip)"; Text = (W ([string]$_.Text).Trim()) } })
}
