# The seats on the Stages page: who sits where on the rail, the notes passed along, what this run sent, and a seat's
# desk (its brief and rules, what it was given, what it wrote, its note to the next seat).
# Clip-Stages.ps1 dot-sources this file, so everything here shares that page's helpers (N, New-Xaml, Esc, Get-Brush,
# the theme in $c). It is not a page of its own and is never run by itself.
# What you do at a desk is recorded through Seats.ps1 and nowhere else: a headline (Set-CrewHeadline), the order
# (Move-CrewRank), the cut list (Edit-CrewCut), what the next seat must keep (Set-CrewSeatNote), a seat's own rule
# (Add-CrewSeatRule), who sits there (Set-CrewSeatWho). Handing on runs Seat-Run.ps1 in its own hidden process.
# To draw a chosen desk clip without the app:  $env:CLIP_PREVIEW_DESKCLIP = '2'
# ASCII-only source; glyphs are character codes.

$SeatWhoWord = @{ 'measured' = 'Measured'; 'the rules' = 'The rules'; 'the AI' = 'The AI'; 'you' = 'You' }
$script:deskClip = ''; $script:deskSaid = ''; $script:deskOk = $true; $script:deskSeat = ''
function Get-Bare([string]$x) { return ($x -replace " xmlns='[^']+'", '') }
function Get-SeatWhoChip([string]$who, [string]$margin = '0,0,6,0') { return (Get-ClipStateChipXaml $c $(if ($SeatWhoWord.ContainsKey($who)) { $SeatWhoWord[$who] } else { $who }) $who $margin) }
# CALM (W-0558): red only where the clip cannot move on until you do something; every other state is quiet grey.
function Get-NowColour([string]$kind) { switch ($kind) { 'bad' { return $c.Bad } 'wait' { return $c.Bad } 'ready' { return $c.Sub } 'saved' { return $c.Sub } 'again' { return $c.Sub } 'held' { return $c.Sub } default { return $c.Text } } }
function Get-CardOpen([string]$margin = '0') { return "<Border $NS CornerRadius='12' Background='$($c.Track)' BorderBrush='$($c.Hair)' BorderThickness='1' Padding='14,12,14,14' Margin='$margin'>" }
# A recording clock typed by hand: "4:12", "4:12.5" or plain seconds. $null when it is neither.
function Read-Clock([string]$t) {
    $t = ([string]$t).Trim() -replace ',', '.'; $v = 0.0
    if ($t -match '^(\d+):(\d{1,2}(?:\.\d+)?)$') { return ([double]$Matches[1] * 60 + [double]::Parse($Matches[2], $inv)) }
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, $inv, [ref]$v)) { return $v }
    return $null
}
function Get-ClockTenth([double]$s) { $m = [int][Math]::Floor($s / 60); return ('{0}:{1}' -f $m, ($s - 60 * $m).ToString('00.0', $inv)) }

# ---------- the rail: the seat under each stage, and who sat there ----------
function Show-SeatRail {
    $d = $script:data
    foreach ($s in $stageList) {
        $seat = Get-CrewSeatOfStage $s.id; $rw = N "RW_$($s.id)"; if (-not $rw) { continue }
        $rw.Children.Clear()
        $who = @($d.Clips | ForEach-Object { if ($_.Seats) { [string]$_.Seats.$seat.by } } | Where-Object { $_ } | Select-Object -Unique)
        if (-not $who.Count) { $who = @((Get-CrewSeatWorker $seat).By) }
        if ($seat -eq 'story' -and $d.IsWaiting) { $who = @($(if ($d.DecidedBy -cmatch 'AI') { 'the AI' } else { 'the rules' })) }
        foreach ($w in ($script:StageWhos | Where-Object { $who -contains $_ })) { [void]$rw.Children.Add((New-Xaml (Get-SeatWhoChip $w '0,0,4,4'))) }
        $set = Get-CrewSeat $seat
        if ($set.who -eq 'you' -and $who -notcontains 'you') { [void]$rw.Children.Add((New-Xaml (Get-ClipStateChipXaml $c 'Yours next run' 'plain' '0,0,4,4'))) }
        elseif ($set.wait -and $seat -ne 'poster') { [void]$rw.Children.Add((New-Xaml (Get-ClipStateChipXaml $c 'Waits for you' 'plain' '0,0,4,4'))) }
    }
}

# ---------- notes passed along ----------
function Show-NotesPassed {
    $p = N 'NotesList'; if (-not $p) { return }; $p.Children.Clear()
    $notes = @(Get-CrewNotesPassed $script:data.Clips 4)
    if (-not $notes.Count) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'Nobody has left a note for the next job yet. A note is only ever what a job recorded: nothing is written to fill the space.'))); return }
    $first = $true
    foreach ($n in $notes) {
        $col = $c.Text
        $x = "<StackPanel $NS Margin='0,$(if ($first) { 4 } else { 12 }),0,0'>" + $(if (-not $first) { "<Border Height='1' Background='$($c.Hair)' Margin='0,0,0,12'/>" } else { '' }) +
             "<TextBlock FontSize='12' TextTrimming='CharacterEllipsis'><Run FontWeight='SemiBold' Foreground='$col' Text='$(Esc "$($n.From) to $($n.To)")'/><Run Foreground='$($c.Faint)' Text='$(if ($c.Room) { ', ' } else { "  $([char]0xB7)  " })'/><Run Foreground='$($c.Sub)' Text='$(Esc (Get-StageShort $n.Clip 34))'/></TextBlock>" +
             "<TextBlock Text='$(Esc (Get-StageShort $n.Text 210))' FontSize='13' TextWrapping='Wrap' LineHeight='19' Margin='0,4,0,0'/></StackPanel>"
        [void]$p.Children.Add((New-Xaml $x)); $first = $false
    }
}

# ---------- this run: what the seats sent, read from the run's ledger ----------
function Show-ThisRun {
    $p = N 'RunFacts'; if (-not $p) { return }; $p.Children.Clear(); $d = $script:data; $l = Get-CrewRunLedger $d.Dir; $u = $d.Understood
    if ($l.Known) {
        Add-Fact $p 'Calls to the AI' "$($l.Calls) of $($l.Limit)"
        if ($l.Calls) { Add-Fact $p 'On' $l.On; Add-Fact $p 'Sent off this PC' "the words heard, once ($($l.Lines) lines of text); $(Get-StagePlural $l.Stills 'still picture')" }
        else { Add-Fact $p 'Sent off this PC' 'nothing'; if ($l.NotAsked) { [void]$p.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc $l.NotAsked)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,6,0,0'/>")) } }
        if ($l.Stayed.Count) { Add-Fact $p 'Stayed on this PC' ($l.Stayed -join ', ') }
        if ($l.Login) { Add-Fact $p 'Claude login used' $l.Login }
        foreach ($sw in @($l.Switches)) { [void]$p.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc $sw)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,6,0,0'/>")) }
    } else {
        [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'This recording was made before the app kept a count for the jobs, so no call is on record for it. The next run writes one.')))
    }
    if ($u) { Add-Fact $p 'Naming a song by its sound' $(if ($u.SongBySound -match '^switched off') { 'off: nothing sent' } elseif ($u.SongBySound) { 'on: a piece of each song was sent' } else { 'not on record' }) }
    # the Claude logins as they stand now (read from settings and the app's own note of them: nothing is asked of the Claude tool)
    $lgs = @(); try { $lgs = @(Get-ClaudeLoginStates) } catch { Add-SilentError $_ }
    if ($lgs.Count -gt 1 -or @($lgs | Where-Object { $_.State -ne 'ready' }).Count) { foreach ($lg in $lgs) { Add-Fact $p "Claude login: $($lg.Name)" "$($lg.Said). $($lg.UsedSaid)." $(if ($lg.State -eq 'out') { $c.Sub } elseif ($lg.State -eq 'off') { $c.Sub } else { '' }) } }
    [void]$p.Children.Add((New-Xaml "<Border $NS Height='1' Background='$($c.Hair)' Margin='0,12,0,0'/>"))
    $waits = switch (Get-RunWaits) { 'story' { 'A run waits for you after Story.' } 'never' { 'A run does not wait: clips that pass their check go into the post queue.' } default { 'A run waits for you before Post.' } }
    $ws = @(Get-CrewWaitSeats | ForEach-Object { Get-CrewSeatName $_ }); if ($ws.Count) { $waits += " It also stops at: $($ws -join ', ')." }
    [void]$p.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc "No video and no sound is ever sent by a job. $waits Nothing is posted without your yes.")' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,8,0,0'/>"))
}

# ---------- a seat's desk ----------
function Get-DeskClip {
    $d = $script:data; if (-not $d -or -not $d.Clips.Count) { return $null }
    if (-not $script:deskClip -and $env:CLIP_PREVIEW_DESKCLIP -and ($Preview -or $Embedded)) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_DESKCLIP, [ref]$n) -and $n -ge 1 -and $n -le $d.Clips.Count) { $script:deskClip = [string]$d.Clips[$n - 1].Clip } }
    $cl = $d.Clips | Where-Object { $_.Clip -eq $script:deskClip } | Select-Object -First 1
    if (-not $cl) { $cl = $d.Clips[0]; $script:deskClip = [string]$cl.Clip }
    return $cl
}
function Set-DeskSaid($r) { if ($r) { $script:deskOk = [bool]$r.Ok; $script:deskSaid = [string]$r.Said } }
function Invoke-Desk([scriptblock]$do, [string]$what) {
    try { Set-DeskSaid (& $do); Write-Log "$what $($script:deskSaid)" } catch { $script:deskOk = $false; $script:deskSaid = "It could not be saved: $($_.Exception.Message)"; Write-Log "$what failed: $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Add-DeskSaid($panel) {
    if (-not $script:deskSaid) { return }
    $col = if ($script:deskOk) { $c.Sub } else { $c.Bad }
    [void]$panel.Children.Add((New-Xaml "<Border $NS CornerRadius='10' Padding='12,8' Margin='0,0,0,12' Background='$(Get-ClipTint $col '18')' BorderBrush='$col' BorderThickness='1'><TextBlock Text='$(Esc $script:deskSaid)' FontSize='13' TextWrapping='Wrap' LineHeight='19'/></Border>"))
}
function New-LinkButton([string]$text, [string]$tip, $tag, [scriptblock]$click, [string]$style = 'Link') {
    $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource($style); $b.Content = $text; if ($tip) { $b.ToolTip = $tip }; $b.DataContext = $tag; $b.Margin = New-Object Windows.Thickness 0, 0, 16, 0
    if ($style -ne 'Link') { $b.Margin = New-Object Windows.Thickness 0, 0, 8, 8; $b.Padding = New-Object Windows.Thickness 4, 0, 4, 0 }
    $b.Add_Click($click); return $b
}
# One row of a moment: a small label, the words, and who wrote them.
function Get-DeskRowXaml([string]$label, [string]$text, [string]$who = '', [string]$colour = '') {
    return "<Grid Margin='0,8,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='78'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
           "<TextBlock Text='$(Esc $label)' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Faint)' Margin='0,2,0,0'/><TextBlock Grid.Column='1' Text='$(Esc $text)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Text })' TextWrapping='Wrap' LineHeight='19'/>" +
           $(if ($who) { "<Border Grid.Column='2' VerticalAlignment='Top' Margin='10,0,0,0'>$(Get-Bare (Get-SeatWhoChip $who '0,0,0,0'))</Border>" } else { '' }) + '</Grid>'
}

# The Story writer's desk: every moment with its headline open for you to write, its place in the order, and the four
# things a moment is written as. What you change is yours; the seat's own line stays beside it.
function Add-StoryDesk($panel) {
    $d = $script:data; Add-DeskSaid $panel
    if ($d.IsWaiting) {
        [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "PICKED, WAITING FOR YOU ($($d.Waiting.Count)): NOTHING IS CUT YET")))
        foreach ($w in $d.Waiting) {
            $mo = $w.Moment; $rows = ''
            if ($mo) {
                $rows += Get-DeskRowXaml 'SONG' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording." 'measured'
                if ($mo.after -and [string]$mo.after.words) { $rows += Get-DeskRowXaml 'AFTER' ('"' + (Get-StageShort ([string]$mo.after.words) 130) + '"') 'measured' }
                $rows += Get-DeskRowXaml 'WHY' ([string]$mo.standsAlone)
            }
            $card = New-Xaml ("<Border $NS CornerRadius='12' Padding='12,10,12,10' Margin='0,0,0,8' Background='$($c.Group)' BorderBrush='$(if ($w.HeldByYou) { $c.Sub } else { $c.Hair })' BorderThickness='1'><StackPanel>" +
                "<Grid><Grid.ColumnDefinitions><ColumnDefinition Width='36'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border Width='26' Height='26' CornerRadius='13' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(if ($w.HeldByYou) { Get-ClipTint $c.Sub } else { $c.On })'><TextBlock Text='$($w.Rank)' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($w.HeldByYou) { $c.Sub } else { $c.OnText })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
                "<TextBox Grid.Column='1' Style='{DynamicResource Txt}' FontSize='14' FontWeight='SemiBold' MaxLength='60' Text='$(Esc $w.Title)' AutomationProperties.Name='Headline of clip $($w.Rank)' ToolTip='The headline. Three to six words, never a line of the song. Leave it empty and none is put on.'/></Grid>" +
                "<TextBlock Text='$(Esc ("$(Fmt $w.Length)$(if ($c.Room) { ', ' } else { "  $([char]0xB7)  " })$(if ($w.HeldByYou) { 'held back by you: it will not be cut' } else { 'picked, not cut yet' })"))' FontSize='12' Foreground='$($c.Sub)' Margin='36,6,0,0'/>$rows<WrapPanel Margin='36,10,0,0'/></StackPanel></Border>")
            $sp = $card.Child; $box = $sp.Children[0].Children[1]; $acts = $sp.Children[$sp.Children.Count - 1]; $rank = [int]$w.Rank
            [void]$acts.Children.Add((New-LinkButton 'Save the headline' 'Written down as yours. The clip is cut with it.' @{ Rank = $rank; Box = $box } { param($src, $e) $t = $src.DataContext; $dir = $script:data.Dir; Invoke-Desk { Set-StoryWaitingTitle $dir ([int]$t.Rank) ([string]$t.Box.Text) } "moment $($t.Rank): headline by you." }))
            [void]$acts.Children.Add((New-LinkButton 'Up' 'Moves it up the order. The clips are cut in your order.' $rank { param($src, $e) $r = [int]$src.DataContext; $dir = $script:data.Dir; Invoke-Desk { [pscustomobject]@{ Ok = [bool](Move-StoryWaiting $dir $r -1); Said = "Moved number $r up. The clips are cut in your order." } } "moment ${r}: moved up by you." }))
            [void]$acts.Children.Add((New-LinkButton 'Down' 'Moves it down the order.' $rank { param($src, $e) $r = [int]$src.DataContext; $dir = $script:data.Dir; Invoke-Desk { [pscustomobject]@{ Ok = [bool](Move-StoryWaiting $dir $r 1); Said = "Moved number $r down. The clips are cut in your order." } } "moment ${r}: moved down by you." }))
            if ($w.HeldByYou) { [void]$acts.Children.Add((New-LinkButton 'Keep it again' 'Takes the hold off: it is cut with the rest.' $rank { param($src, $e) Set-WaitChoice ([int]$src.DataContext) 'kept' })) }
            else { [void]$acts.Children.Add((New-LinkButton 'Hold it back' 'Your call: this clip is not cut. It is listed as held back by you.' $rank { param($src, $e) Set-WaitChoice ([int]$src.DataContext) 'held' })) }
            [void]$panel.Children.Add($card)
        }
    }
    if ($d.Clips.Count) { [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "MADE INTO CLIPS ($($d.Clips.Count))$(if ($d.IsWaiting) { ', IN AN EARLIER SEARCH' })" $(if ($d.IsWaiting) { '0,8,0,8' } else { '0,0,0,8' })))) }
    elseif (-not $d.IsWaiting) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No clip was kept from this recording.'))) }
    $open = Get-DeskClip; $n = 0
    foreach ($cl in $d.Clips) {
        $n++; $mo = $cl.Meta.moment; $who = [string]$cl.Stages.story.by; $held = ([string]$cl.Stages.story.state -eq 'held'); $isOpen = ($open -and $cl.Clip -eq $open.Clip)
        $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['headline']) { $own = $cl.Meta.seatOwn.headline }
        $headBy = if ($own -or ($cl.Meta.PSObject.Properties['titleBy'] -and [string]$cl.Meta.titleBy -eq 'you')) { 'you' } elseif ($cl.Title -and $mo -and (Get-StageWho ([string]$mo.headlineBy)) -eq 'the AI') { 'the AI' } elseif ($cl.Title) { 'you' } else { '' }
        $rows = ''
        if ($own) { $rows += "<TextBlock Margin='36,6,0,0' FontSize='12' TextWrapping='Wrap'><Run Foreground='$($c.Sub)' Text='$(Esc ("$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) wrote: "))'/><Run Foreground='$($c.Sub)' TextDecorations='Strikethrough' Text='$(Esc $(if ([string]$own.text) { [string]$own.text } else { 'no headline' }))'/></TextBlock>" }
        if ($isOpen) {
            if ($mo) {
                $rows += Get-DeskRowXaml 'SONG' "$(Get-StageSongLabel $mo.song), $(Get-StageClock ([double]$mo.songSpan.start)) to $(Get-StageClock ([double]$mo.songSpan.end)) of the recording. $([int][Math]::Round([double]$mo.songSeconds)) seconds of it are in the clip." 'measured'
                if ($mo.reaction -and [string]$mo.reaction.what -and [string]$mo.reaction.what -ne 'not written') { $rows += Get-DeskRowXaml 'DURING' ([string]$mo.reaction.what) $who } else { $rows += Get-DeskRowXaml 'DURING' 'Not written: the plain rules know when it happens, not what it is.' '' $c.Sub }
                if ($mo.after -and [string]$mo.after.words) { $rows += Get-DeskRowXaml 'AFTER' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') 'measured' }
                if ($mo.firstThreeSeconds) { $rows += Get-DeskRowXaml 'FIRST 3 S' ((@([string]$mo.firstThreeSeconds.sees, [string]$mo.firstThreeSeconds.hears) | Where-Object { $_ }) -join ' ') $who }
                $rows += Get-DeskRowXaml 'WHY' ([string]$mo.standsAlone) $who
            } else { $rows += Get-DeskRowXaml 'WHY' $(if ([string]$cl.Meta.why) { [string]$cl.Meta.why } else { 'Not on record.' }) $who }
        }
        $card = New-Xaml ("<Border $NS CornerRadius='12' Padding='12,10,12,10' Margin='0,0,0,8' Background='$(if ($isOpen) { (Get-ClipSelFill $c) } else { $c.Group })' BorderBrush='$(if ($isOpen) { (Get-ClipSelEdge $c) } elseif ($held) { $c.Sub } else { $c.Hair })' BorderThickness='1'><StackPanel>" +
            "<Grid><Grid.ColumnDefinitions><ColumnDefinition Width='36'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><Border Width='26' Height='26' CornerRadius='13' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(if ($held) { Get-ClipTint $c.Sub } else { $c.On })'><TextBlock Text='$n' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($held) { $c.Sub } else { $c.OnText })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
            "<TextBox Grid.Column='1' Style='{DynamicResource Txt}' FontSize='14' FontWeight='SemiBold' MaxLength='60' Text='$(Esc $cl.Title)' AutomationProperties.Name='Headline of clip $n' ToolTip='The headline. Three to six words, never a line of the song. What you write here is held to the same test as any other.'/>" +
            "<Border Grid.Column='2' VerticalAlignment='Center' Margin='10,0,0,0'>$(if ($headBy) { Get-Bare (Get-SeatWhoChip $headBy '0,0,0,0') } else { Get-Bare (Get-ClipStateChipXaml $c 'No headline' 'held' '0,0,0,0') })</Border></Grid>" +
            "<TextBlock Text='$(Esc ((Get-ClipSubLine $cl) + $(if ($held) { "$(if ($c.Room) { ', ' } else { "  $([char]0xB7)  " })held back by you" } else { '' })))' FontSize='12' Foreground='$($c.Sub)' Margin='36,6,0,0' TextTrimming='CharacterEllipsis'/>$rows<WrapPanel Margin='36,10,0,0'/></StackPanel></Border>")
        $sp = $card.Child; $box = $sp.Children[0].Children[1]; $acts = $sp.Children[$sp.Children.Count - 1]; $base = [string]$cl.Clip
        [void]$acts.Children.Add((New-LinkButton 'Save the headline' 'Written in the history as yours, with the job''s own line kept beside it. It is put on the clip when the clip is made again.' @{ Clip = $base; Box = $box } { param($src, $e) $t = $src.DataContext; $mf = Join-Path $script:data.Dir 'clips.json'; $script:deskClip = [string]$t.Clip; Invoke-Desk { Set-CrewHeadline $mf ([string]$t.Clip) ([string]$t.Box.Text) } "$($t.Clip): headline by you." }))
        [void]$acts.Children.Add((New-LinkButton 'Up' 'Moves it up the order: the order the clips are listed in, and which are the top ones that get worked on.' $base { param($src, $e) $b = [string]$src.DataContext; $dir = $script:data.Dir; Invoke-Desk { $ok = [bool](Move-CrewRank $dir $b -1); [pscustomobject]@{ Ok = $ok; Said = $(if ($ok) { 'Moved up. The order is yours now.' } else { 'It is already first.' }) } } "${b}: moved up by you." }))
        [void]$acts.Children.Add((New-LinkButton 'Down' 'Moves it down the order.' $base { param($src, $e) $b = [string]$src.DataContext; $dir = $script:data.Dir; Invoke-Desk { $ok = [bool](Move-CrewRank $dir $b 1); [pscustomobject]@{ Ok = $ok; Said = $(if ($ok) { 'Moved down. The order is yours now.' } else { 'It is already last.' }) } } "${b}: moved down by you." }))
        if ($mo) { [void]$acts.Children.Add((New-LinkButton 'Move the times' 'Opens this clip at the Editor''s desk, where the start, the end and what is taken out are changed.' $base { param($src, $e) $script:deskClip = [string]$src.DataContext; $script:deskSaid = ''; Show-Stage 'cut' })) }
        if ($held) { [void]$acts.Children.Add((New-LinkButton 'Keep it again' 'Takes the hold off. It goes on from where it was.' $base { param($src, $e) Set-StoryChoice ([string]$src.DataContext) 'kept' })) }
        else { [void]$acts.Children.Add((New-LinkButton 'Hold it back' 'Your call: this clip is held at Post and marked as held back. It is kept, and you can keep it again.' $base { param($src, $e) Set-StoryChoice ([string]$src.DataContext) 'held' })) }
        if (-not $isOpen) { [void]$acts.Children.Add((New-LinkButton 'Open it' 'Shows the four things this clip is written as, and its note to the Editor.' $base { param($src, $e) $script:deskClip = [string]$src.DataContext; $script:deskSaid = ''; Show-Stage 'story' })) }
        [void]$panel.Children.Add($card)
    }
    Add-StoryBody $panel -HeldOnly
}

# The Editor's desk: one clip's cut list, open for your hands. Put a stretch back, take one out, move the start or the
# end. Every change is held to the same rules as anyone's, and a refusal says which rule.
function Add-EditorDesk($panel) {
    $d = $script:data; Add-DeskSaid $panel
    if (-not $d.Clips.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml $(if ($d.IsWaiting) { 'Nothing is cut yet: the run is waiting at the Story writer''s desk.' } else { 'No clip has reached this job.' })))); return }
    $cl = Get-DeskClip; $mo = $cl.Meta.moment; $mf = Join-Path $d.Dir 'clips.json'; $base = [string]$cl.Clip
    if (-not $mo) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml "`"$(Get-ClipName $cl)`" was found by loudness, so it is one stretch with no cut list: $([string]$cl.Stages.cut.line) To change it, use the editor (open it from the Library, under Finished), or send it back to the Editor with a note such as `"end earlier by 4 seconds`"."))); return }
    $who = [string]$cl.Stages.cut.by; if ($mo.PSObject.Properties['cutBy'] -and [string]$mo.cutBy -eq 'you') { $who = 'you' }
    $own = $null; if ($cl.Meta.PSObject.Properties['seatOwn'] -and $cl.Meta.seatOwn -and $cl.Meta.seatOwn.PSObject.Properties['cut']) { $own = $cl.Meta.seatOwn.cut }
    $pieces = @(Get-StageList2 $mo.pieces | Sort-Object { [double]$_.start }); $cuts = @(Get-StageList2 $mo.cuts | Sort-Object { [double]$_.start })
    $head = "<Grid $NS Margin='0,0,0,4'><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><StackPanel><TextBlock Text='$(Esc (Get-ClipName $cl))' FontSize='15' FontWeight='SemiBold' TextTrimming='CharacterEllipsis'/>" +
            "<TextBlock Text='$(Esc ("$(Get-StagePlural $pieces.Count 'piece'), $([int][Math]::Round([double]$mo.length)) s. $([int][Math]::Round([double]$mo.songSeconds)) s of it is the song. $(if ($cuts.Count) { "$(Get-StagePlural $cuts.Count 'stretch' 'stretches') taken out." } else { 'Nothing taken out.' })"))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,2,0,0'/>" +
            $(if ($own) { "<TextBlock Text='$(Esc ("$((Get-CrewSentence ([string]$own.by)).TrimEnd('.')) had cut it to $([string]$own.line). That cut is kept beside yours."))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,2,0,0'/>" } else { '' }) +
            "</StackPanel><Border Grid.Column='1' VerticalAlignment='Top' Margin='10,2,0,0'>$(Get-Bare (Get-SeatWhoChip $who '0,0,0,0'))</Border></Grid>"
    [void]$panel.Children.Add((New-Xaml $head))
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml 'THE CUT LIST, BY THE RECORDING''S CLOCK' '0,12,0,4')))
    $rows = @(); foreach ($p in $pieces) { $rows += [pscustomobject]@{ At = [double]$p.start; Kind = 'piece'; It = $p; N = 0 } }; $k = 0; foreach ($x in $cuts) { $k++; $rows += [pscustomobject]@{ At = [double]$x.start; Kind = 'cut'; It = $x; N = $k } }
    foreach ($r in ($rows | Sort-Object At, Kind)) {
        $it = $r.It; $span = "$(Get-ClockTenth ([double]$it.start)) to $(Get-ClockTenth ([double]$it.end))"
        if ($r.Kind -eq 'piece') {
            [void]$panel.Children.Add((New-Xaml ("<Grid $NS Margin='0,4,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='8'/><ColumnDefinition Width='132'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><Border Width='3' CornerRadius='1.5' Background='$($c.Accent)' HorizontalAlignment='Left'/>" +
                "<TextBlock Grid.Column='1' Text='$(Esc $span)' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='4,6,0,6'/><TextBlock Grid.Column='2' Text='$(Esc ("Kept: $([string]$it.what)"))' FontSize='13' TextWrapping='Wrap' VerticalAlignment='Center'/>" +
                "<TextBlock Grid.Column='3' Text='$(Esc ((([double]$it.end - [double]$it.start)).ToString('0.0', $inv) + ' s'))' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='8,0,0,0'/></Grid>")))
        } else {
            $said = ''; if ([string]$it.words) { $said = '  Said there: "' + (Get-StageShort ([string]$it.words) 70) + '"' }
            $g = New-Xaml ("<Border $NS CornerRadius='8' Padding='0,4,8,6' Margin='0,4,0,0' Background='$(Get-ClipTint $c.Sub '14')'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='8'/><ColumnDefinition Width='132'/><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><Border Width='3' CornerRadius='1.5' Background='$($c.Sub)' HorizontalAlignment='Left' Margin='0,2,0,0'/>" +
                "<TextBlock Grid.Column='1' Text='$(Esc $span)' FontSize='12' Foreground='$($c.Sub)' Margin='4,4,0,0'/><StackPanel Grid.Column='2'><TextBlock Text='$(Esc ("Out, $(([double]$it.seconds).ToString('0.0', $inv)) s: $([string]$it.why).$said"))' FontSize='13' TextWrapping='Wrap' LineHeight='18' Margin='0,2,0,0'/></StackPanel>" +
                "<Border Grid.Column='3' VerticalAlignment='Top' Margin='8,3,0,0'>$(Get-Bare (Get-SeatWhoChip (Get-StageWho ([string]$it.by) -Choice) '0,0,0,0'))</Border></Grid></Border>")
            $b = New-LinkButton 'Put it back' 'This stretch goes back into the clip. Held to the same rules as any cut.' @{ Clip = $base; N = [int]$r.N } { param($src, $e) $t = $src.DataContext; $mf2 = Join-Path $script:data.Dir 'clips.json'; Invoke-Desk { Edit-CrewCut $mf2 ([string]$t.Clip) 'putBack' ([int]$t.N) } "$($t.Clip): a stretch put back by you." }
            $b.Margin = New-Object Windows.Thickness 0, 4, 0, 0; [void]$g.Child.Children[2].Children.Add($b); [void]$panel.Children.Add($g)
        }
    }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml 'MOVE THE START OR THE END' '0,16,0,8')))
    $wp = New-Object Windows.Controls.WrapPanel
    foreach ($pair in @(@('Start 1 s earlier', 'startEarlier'), @('Start 1 s later', 'startLater'), @('End 1 s earlier', 'endEarlier'), @('End 1 s later', 'endLater'))) {
        [void]$wp.Children.Add((New-LinkButton $pair[0] 'Held to the same rules as any cut. Nothing outside the found clip can be shown.' @{ Clip = $base; Act = $pair[1] } { param($src, $e) $t = $src.DataContext; $mf2 = Join-Path $script:data.Dir 'clips.json'; Invoke-Desk { Edit-CrewCut $mf2 ([string]$t.Clip) ([string]$t.Act) 0 0 0 1 } "$($t.Clip): $($t.Act) by you." } 'PillS'))
    }
    [void]$panel.Children.Add($wp)
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml 'TAKE A STRETCH OUT' '0,8,0,8')))
    $row = New-Xaml ("<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='84'/><ColumnDefinition Width='Auto'/><ColumnDefinition Width='84'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
        "<TextBlock Text='From' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='0,0,8,0'/><TextBox Grid.Column='1' Style='{DynamicResource Txt}' FontSize='13' MaxLength='9' AutomationProperties.Name='Take out from' ToolTip='A time on the recording&apos;s clock, as in the list above: 4:12 or 4:12.5'/>" +
        "<TextBlock Grid.Column='2' Text='to' FontSize='12' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='12,0,8,0'/><TextBox Grid.Column='3' Style='{DynamicResource Txt}' FontSize='13' MaxLength='9' AutomationProperties.Name='Take out to'/><StackPanel Grid.Column='4' Orientation='Horizontal' Margin='12,0,0,0'/></Grid>")
    $b = New-LinkButton 'Take it out' 'The stretch comes out of the clip, as yours. It must lie inside one kept piece.' @{ Clip = $base; A = $row.Children[1]; B = $row.Children[3] } { param($src, $e) $t = $src.DataContext; $a = Read-Clock ([string]$t.A.Text); $b2 = Read-Clock ([string]$t.B.Text); $mf2 = Join-Path $script:data.Dir 'clips.json'
        if ($null -eq $a -or $null -eq $b2) { $script:deskOk = $false; $script:deskSaid = 'Type both times as they stand in the cut list, such as 4:12 and 4:15.5.'; Show-Recording -Keep; return }
        Invoke-Desk { Edit-CrewCut $mf2 ([string]$t.Clip) 'takeOut' 0 $a $b2 } "$($t.Clip): a stretch taken out by you." } 'PillS'
    $b.Margin = New-Object Windows.Thickness 0; [void]$row.Children[4].Children.Add($b); [void]$panel.Children.Add($row)
    if ($cl.Meta.PSObject.Properties['seatDirty'] -and $cl.Meta.seatDirty) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='Changed by you, not made again yet. Press Hand on, at the top of the page, to make the clip with your cut. The version there is now is set aside first, never deleted.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,12,0,0'/>")) }
    [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(if ($c.Room) { 'Times are word times. Your cuts stay where you put them.' } else { 'The times are word times, and a cut you place is where you put it, not on a pause in the sound.' })' ToolTip='The times are word times, and a cut you place is where you put it, not on a pause in the sound.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,12,0,0'/>"))
}
# The Designer's desk: the picture of the desk's clip. Who is on top is yours to choose here (the same choice as in
# Settings), the two faces' measured sizes and the panel split are shown as they were kept when the clip was made, and
# under them every clip's own lines of this stage, as before.
function Add-DesignerDesk($panel) {
    $d = $script:data; Add-DeskSaid $panel
    if (-not $d.Clips.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No clip has reached this stage.'))); return }
    $cl = Get-DeskClip; $pic = Get-CrewPicture $cl.Meta; $top = Get-CrewTop
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml $(if ($c.Room) { 'Who is on top' } else { 'WHO IS ON TOP' }) '0,0,0,8')))
    $seg = New-Xaml "<Border $NS CornerRadius='12' Background='$($c.Track)' Padding='3'><StackPanel/></Border>"
    foreach ($pair in @(@('left', 'The person on the left of the camera'), @('right', 'The person on the right of the camera'))) {
        $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.GroupName = 'desktop'; $rb.Content = $pair[1]; $rb.DataContext = [string]$pair[0]; $rb.IsChecked = ($top -eq $pair[0]); $rb.Height = 30
        $rb.ToolTip = 'Who has the top close-up when two are stacked. Your choice, for every clip from now on.'; [Windows.Automation.AutomationProperties]::SetName($rb, "On top: $($pair[1])")
        $rb.Add_Click({ param($src, $e) $t = [string]$src.DataContext; $dir = $script:data.Dir; Invoke-Desk { Set-CrewTop $dir $t } "who is on top: the person on the $t, chosen by you." })
        [void]$seg.Child.Children.Add($rb)
    }
    [void]$panel.Children.Add($seg)
    [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(if ($c.Room) { 'Who is on top when two faces are stacked. Same as in Settings.' } else { 'When two close-ups are stacked. It is your choice, and the same one as in Settings. The panels are equal while nobody speaks, and each close-up has its own zoom so that both faces come out the same size.' })' ToolTip='When two close-ups are stacked. It is your choice, and the same one as in Settings. The panels are equal while nobody speaks, and each close-up has its own zoom so that both faces come out the same size.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,8,0,0'/>"))
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml $(if ($c.Room) { "The two faces in `"$(Get-StageShort (Get-ClipName $cl) 40)`"" } else { "THE TWO FACES IN `"$((Get-StageShort (Get-ClipName $cl) 40).ToUpper())`"" }) '0,16,0,4')))
    if (-not $pic.Stacked) { $qx = New-Xaml (Get-QuietXaml $(if ($c.Room) { 'Not a stacked clip: no two faces to compare.' } else { 'This clip was not made as two close-ups stacked, so there are no two faces to compare.' })); if ($c.Room) { $qx.ToolTip = 'This clip was not made as two close-ups stacked, so there are no two faces to compare.' }; [void]$panel.Children.Add($qx) }
    else {
        $rows = Get-PairXaml 'Made with on top' $(if ($pic.Top) { "The person on the $($pic.Top) of the camera." } else { 'Not on record: it was made before this was kept. The person on the left, unless Settings said otherwise then.' }) $c.Text 132
        if ($pic.Faces) {
            $ic = @(Get-StageList2 $pic.Faces.inClip); $bar = ''
            if ($ic.Count -ge 2) { $mx = [Math]::Max(1.0, [Math]::Max([double]$ic[0], [double]$ic[1])); foreach ($pr in @(@('Top face', [double]$ic[0]), @('Lower face', [double]$ic[1]))) {
                $bar += "<Grid Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='132'/><ColumnDefinition Width='*'/><ColumnDefinition Width='150'/></Grid.ColumnDefinitions><TextBlock Text='$($pr[0])' FontSize='12' Foreground='$($c.Faint)' VerticalAlignment='Center'/>" +
                        "<Border Grid.Column='1' Height='8' CornerRadius='4' Background='$($c.Hair)'><Border HorizontalAlignment='Left' Width='$([int](220 * $pr[1] / $mx))' CornerRadius='4' Background='$($c.On)'/></Border><TextBlock Grid.Column='2' Text='$([int][Math]::Round($pr[1])) px, eye to chin' FontSize='13' Foreground='$($c.Text)' TextAlignment='Right' VerticalAlignment='Center'/></Grid>" } }
            $rows += $bar
            $rows += Get-PairXaml 'How far apart' "$([double]$pic.Faces.apart)%. $(if ($pic.Faces.even) { 'The same size, within 5 percent.' } else { 'NOT the same size.' })" '' 132
            if ($pic.Line) { $rows += Get-PairXaml 'How' $pic.Line '' 132 }
            if ([string]$pic.Faces.said -match ':\s*([^:]+)$') { $rows += Get-PairXaml 'What was done' ((Get-CrewSentence $Matches[1])) '' 132 }
            if ($pic.Split) { $rows += Get-PairXaml 'The panels' ((Get-CrewSentence $pic.Split)) $c.Text 132 }
            $rows += Get-PairXaml 'Measured' 'When the clip was made, from the face boxes followed through it. The check measures both faces again on the finished file.' '' 132
        } else { $rows += Get-PairXaml 'The two faces' 'Not measured: this clip was made before the faces were matched. Make it again and the sizes are kept here.' $c.Sub 132 }
        $ck = $null; foreach ($v in @($cl.Meta.PSObject.Properties | Where-Object { $_.Name -like 'check_*' })) { $cm = $v.Value; if ($cm) { $x = @(Get-StageList2 $cm.checks | Where-Object { [string]$_.id -eq 'faces-even' }) | Select-Object -First 1; if ($x) { $ck = $x; break } } }
        if ($ck) { $rows += Get-PairXaml 'On the finished file' "$((Get-CrewSentence ([string]$ck.value)))" $(if ([string]$ck.result -eq 'fail') { $c.Bad } else { '' }) 132 }
        [void]$panel.Children.Add((New-Xaml "<StackPanel $NS>$rows</StackPanel>"))
    }
    if ($cl.Meta.PSObject.Properties['seatDirty'] -and $cl.Meta.seatDirty) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='Changed by you, not made again yet. Press Hand on, at the top of the page, to make the clip again. The version there is now is set aside first, never deleted.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,12,0,0'/>")) }
    [void]$panel.Children.Add((New-Xaml "<Border $NS Height='1' Background='$($c.Hair)' Margin='0,16,0,12'/>"))
    $first = $true; foreach ($x in $d.Clips) { Add-ClipBlock $panel $x 'look' $first; $first = $false }
}
# Which clip a per-clip desk is showing: a chip per clip, the open one lit.
function Show-DeskPick([string]$stage) {
    $p = N 'DeskPick'; $p.Children.Clear(); $d = $script:data
    if ($stage -in 'understand', 'story', 'check' -or $d.Clips.Count -lt 2) { (N 'DeskPickBox').Visibility = 'Collapsed'; return }
    (N 'DeskPickBox').Visibility = 'Visible'; $open = Get-DeskClip; $n = 0
    foreach ($cl in $d.Clips) {
        $n++; $rb = New-Object Windows.Controls.RadioButton; $rb.Style = $win.FindResource('Seg'); $rb.GroupName = 'deskclip'; $rb.Content = $(if ($c.Room) { Get-StageShort (Get-ClipName $cl) 26 } else { "$n. $(Get-StageShort (Get-ClipName $cl) 26)" }); $rb.DataContext = [string]$cl.Clip; $rb.IsChecked = ($open -and $cl.Clip -eq $open.Clip)
        $rb.Add_Click({ param($src, $e) $script:deskClip = [string]$src.DataContext; $script:deskSaid = ''; Show-Stage $script:stage }); [void]$p.Children.Add($rb)
    }
}

# What a seat was given: read from the record, never from what the app meant to give it.
function Show-DeskGiven([string]$seat) {
    $p = N 'DeskGiven'; $p.Children.Clear(); $d = $script:data; $u = $d.Understood; $cl = Get-DeskClip; $rows = ''
    $prev = { param([string]$id) if ($cl -and $cl.Seats -and [string]$cl.Seats.$id.note.did) { return [string]$cl.Seats.$id.note.did }; return 'Nothing yet.' }
    switch ($seat) {
        'labeller' { $rows += Get-PairXaml 'The recording' $(if ($u -and $u.Seconds -gt 0) { "$([int][Math]::Max(1, [Math]::Round($u.Seconds / 60.0))) minutes of it. Nothing else: this job reads no other job's work." } else { 'Nothing is on record: this recording was not understood first.' }) '' 112 }
        'story' {
            $rows += Get-PairXaml 'From the Labeller' $(if ($u) { "$(Get-StagePlural $u.SongCount 'song'), $($u.Named) named. $(if ($u.WordCount) { "$($u.WordCount) words $($u.Words)." } else { "Words $($u.Words)." }) $(if ($null -ne $u.People) { "$(Get-StagePlural $u.People 'person' 'people') on camera." })" } else { 'Nothing: this recording was not understood first, so its clips were found by loudness.' }) '' 112
            $rows += Get-PairXaml 'From the rules' "$(Get-StagePlural ($d.Clips.Count + $d.Waiting.Count) 'clip') found, $($d.Held.Count) held back." '' 112
            $focus = ''; try { $focus = ([string](Get-ClipSettings).focus).Trim() } catch { Add-SilentError $_ }
            $rows += Get-PairXaml 'From you' $(if ($focus) { '"' + (Get-StageShort $focus 110) + '"' } else { 'Nothing typed under "Clips to include" in Settings.' }) '' 112
            if ($cl -and $cl.Seats -and [string]$cl.Seats.labeller.note.unsure) { $rows += Get-PairXaml 'The Labeller''s note' ([string]$cl.Seats.labeller.note.unsure) $c.Sub 112 }
        }
        'editor' {
            $rows += Get-PairXaml 'From the Story writer' (& $prev 'story') '' 132
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.keep) { $rows += Get-PairXaml 'It must keep' ([string]$cl.Seats.story.note.keep) $c.Text 132 }
            if ($cl -and $cl.Seats -and [string]$cl.Seats.story.note.unsure) { $rows += Get-PairXaml 'It was unsure of' ([string]$cl.Seats.story.note.unsure) $c.Sub 132 }
            $rows += Get-PairXaml 'From the Labeller' $(if ($u) { "The words in and around the clip, $($u.Words), and where the song plays." } else { 'No words: this recording was not understood first.' }) '' 132
        }
        'designer' { $rows += Get-PairXaml 'From the Editor' (& $prev 'editor') '' 112; if ($cl -and $cl.Seats -and [string]$cl.Seats.editor.note.keep) { $rows += Get-PairXaml 'It must keep' ([string]$cl.Seats.editor.note.keep) $c.Text 112 }; $rows += Get-PairXaml 'From you' 'Your Brand: the caption look, the kit and the cover template.' '' 112 }
        'sound' { $rows += Get-PairXaml 'From the Designer' (& $prev 'designer') '' 124; $rows += Get-PairXaml 'The finished file' 'Measured with the broadcast loudness meter, before and after.' '' 124 }
        'gate' { $rows += Get-PairXaml 'From Sound' (& $prev 'sound') '' 112; $rows += Get-PairXaml 'From the Designer' (& $prev 'designer') '' 112; $rows += Get-PairXaml 'The finished file' 'Its frames, its sound and the word times: measured, not heard.' '' 112 }
        'poster' { $rows += Get-PairXaml 'From the check' (& $prev 'gate') '' 112 }
    }
    $sends = (Get-CrewSeatWorker $seat).Sends
    (N 'DeskSent').Child = New-Xaml (Get-ClipStateChipXaml $c $(if ($sends) { 'Sends off this PC: ' + ((Get-CrewSeat $seat).leaves -replace '\.$', '').ToLower() } else { 'Nothing leaves this PC' }) $(if ($sends) { 'held' } else { 'plain' }) '0,0,0,0')
    [void]$p.Children.Add((New-Xaml "<StackPanel $NS>$rows</StackPanel>"))
}
# The note a seat left the next one for the desk's clip: did, why, keep, unsure. Only what was recorded.
function Show-DeskNote([string]$seat) {
    $p = N 'DeskNote'; $p.Children.Clear(); $cl = Get-DeskClip; $next = Get-CrewNextSeat $seat
    (N 'NoteTitle').Text = $(if ($next) { "Its note to $(Get-CrewThe $next)" } else { 'Its note to you' })
    $s = $null; if ($cl -and $cl.Seats) { $s = $cl.Seats.$seat }
    (N 'NoteFor').Text = $(if ($cl) { "For `"$(Get-StageShort (Get-ClipName $cl) 40)`". It goes with the clip." } else { 'There is no clip yet, so there is no note.' })
    $any = $false
    if ($s) { foreach ($pair in @(@('DID', 'did'), @('WHY', 'why'), @('KEEP', 'keep'), @('UNSURE', 'unsure'))) { $t = ([string]$s.note.($pair[1])) -replace "this seat's job", 'this job'; if (-not $t) { continue }; $any = $true
        [void]$p.Children.Add((New-Xaml ("<Grid $NS Margin='0,10,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='60'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><TextBlock Text='$($pair[0])' FontSize='11' FontWeight='SemiBold' Foreground='$($c.Faint)' Margin='0,2,0,0'/>" +
            "<TextBlock Grid.Column='1' Text='$(Esc (Get-StageShort $t 300))' FontSize='13' TextWrapping='Wrap' LineHeight='19' Foreground='$(if ($pair[1] -eq 'unsure') { $c.Sub } else { $c.Text })'/></Grid>"))) } }
    if (-not $any) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'Nothing yet: this job has not worked on this clip.'))) }
    $kb = N 'KeepBox'; $own = ''; if ($cl -and $cl.Meta.PSObject.Properties['seatNotes'] -and $cl.Meta.seatNotes -and $cl.Meta.seatNotes.PSObject.Properties[$seat]) { $own = [string]$cl.Meta.seatNotes.$seat.keep }
    $kb.Text = $own; (N 'KeepPanel').Visibility = $(if ($cl -and $next) { 'Visible' } else { 'Collapsed' })
    (N 'KeepHead').Text = $(if ($next -and $c.Room) { "What $(Get-CrewThe $next) must keep, in your words" } elseif ($next) { "WHAT $((Get-CrewThe $next).ToUpper()) MUST KEEP, IN YOUR WORDS" } else { '' })
    $kt = New-Object Windows.Controls.TextBlock; $kt.Text = "Also make it a rule for $(Get-CrewThe $seat)"; $kt.TextWrapping = 'Wrap'; $kt.MaxWidth = 190; $kt.FontSize = 12
    (N 'KeepRule').Content = $kt; (N 'KeepRule').IsChecked = $false
}
function Save-DeskKeep {
    $cl = Get-DeskClip; $seat = $script:deskSeat; if (-not $cl -or -not $seat) { return }
    $text = ([string](N 'KeepBox').Text).Trim(); $rule = [bool](N 'KeepRule').IsChecked; $mf = Join-Path $script:data.Dir 'clips.json'; $base = [string]$cl.Clip
    Invoke-Desk { $ok = [bool](Set-CrewSeatNote $mf $base $seat $text); $r2 = $false; if ($rule -and $text) { $r2 = [bool](Add-CrewSeatRule $seat $text) }
        [pscustomobject]@{ Ok = ($ok -or $r2); Said = $(if ($ok) { 'Your note is written down, as yours, and goes with the clip.' } else { 'That is the note it already has.' }) + $(if ($r2) { " It is now a rule for $(Get-CrewThe $seat), and for no other job." } else { '' }) } } "${base}: note at $(Get-CrewThe $seat) by you."
}
# The brief in use, the seat's own rules (each with a delete) and what holds whatever the brief says.
function Show-DeskBrief([string]$seat) {
    $s = Get-CrewSeat $seat
    (N 'BriefChip').Child = New-Xaml (Get-ClipStateChipXaml $c $(if ($s.briefIs -eq 'yours') { 'Your version' } else { 'The app''s plan' }) $(if ($s.briefIs -eq 'yours') { 'the AI' } else { 'plain' }) '0,0,0,0')
    (N 'BriefUse').Text = "$($s.briefWords) words. $(Get-CrewBriefUse $seat $s)"; (N 'BriefText').Text = [string]$s.brief
    $p = N 'SeatRules'; $p.Children.Clear()
    if (-not $s.rules.Count) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml $(if ($seat -eq 'ops') { 'The app takes no rules of yours: its limits are in Settings.' } else { 'None yet. A note you write can be made a rule for this job alone.' })))) }
    foreach ($r in $s.rules) {
        $g = New-Xaml ("<Border $NS CornerRadius='8' Padding='10,6,6,6' Margin='0,0,0,6' Background='$($c.Field)' BorderBrush='$($c.FieldBorder)' BorderThickness='1'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><TextBlock Text='$(Esc $r)' FontSize='13' TextWrapping='Wrap' LineHeight='18' VerticalAlignment='Center'/></Grid></Border>")
        $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Round'); $b.Width = 24; $b.Height = 24; $b.Margin = New-Object Windows.Thickness 6, 0, 0, 0; $b.VerticalAlignment = 'Top'; $b.ToolTip = 'Delete this rule'; $b.DataContext = @{ Seat = $seat; Rule = [string]$r }
        [Windows.Automation.AutomationProperties]::SetName($b, "Delete the rule: $r"); [Windows.Controls.Grid]::SetColumn($b, 1)
        $b.Content = New-Xaml "<TextBlock $NS Text='&#xE8BB;' FontFamily='$iconFont' FontSize='11' Margin='0,2,0,0'/>"
        $b.Add_Click({ param($src, $e) $t = $src.DataContext; Invoke-Desk { $ok = [bool](Remove-CrewSeatRule ([string]$t.Seat) ([string]$t.Rule)); [pscustomobject]@{ Ok = $ok; Said = 'The rule was deleted.' } } "a rule of $(Get-CrewThe ([string]$t.Seat)) deleted by you." })
        [void]$g.Child.Children.Add($b); [void]$p.Children.Add($g)
    }
    (N 'RulePanel').Visibility = $(if ($seat -eq 'ops') { 'Collapsed' } else { 'Visible' })
    $h = N 'SeatHolds'; $h.Children.Clear()
    foreach ($x in $s.holds) { [void]$h.Children.Add((New-Xaml "<Grid $NS Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='22'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><TextBlock Text='&#xE72E;' FontFamily='$iconFont' FontSize='12' Foreground='$($c.Faint)' Margin='0,2,0,0'/><TextBlock Grid.Column='1' Text='$(Esc $x)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17'/></Grid>")) }
}
function Add-DeskRule {
    $seat = $script:deskSeat; $t = ([string](N 'RuleNew').Text).Trim(); if (-not $seat -or -not $t) { return }
    Invoke-Desk { $ok = [bool](Add-CrewSeatRule $seat $t); [pscustomobject]@{ Ok = $ok; Said = $(if ($ok) { "That is now a rule for $(Get-CrewThe $seat), and for no other job." } else { 'That rule is already there, or it is longer than 300 letters.' }) } } "a rule for $(Get-CrewThe $seat) by you."
    (N 'RuleNew').Text = ''
}
# The whole desk of the seat whose stage is picked on the rail. Show-Stage calls this once it has filled the stage's own words.
function Show-Desk([string]$stage) {
    $seat = Get-CrewSeatOfStage $stage; $script:deskSeat = $seat; $s = Get-CrewSeat $seat; $w = Get-CrewSeatWorker $seat $s; $d = $script:data
    (N 'DetailTitle').Text = $s.name
    (N 'DetailScope').Text = $(if ($c.Room) { "Job $($s.number) of 7: $((Get-StageTitle $stage))" } else { "Job $($s.number) of 7  $([char]0xB7)  $((Get-StageTitle $stage))  $([char]0xB7)  $($s.job)" }); if ($c.Room) { (N 'DetailScope').ToolTip = [string]$s.job }
    $script:quiet = $true
    foreach ($k in 'ai', 'rules', 'you') { $rb = N "DeskWho_$k"; $rb.Visibility = $(if ($s.may -contains $k) { 'Visible' } else { 'Collapsed' }); $rb.IsChecked = ($s.who -eq $k) }
    $script:quiet = $false
    (N 'DeskWhoBox').Visibility = $(if ($s.may.Count) { 'Visible' } else { 'Collapsed' }); (N 'DeskLock').Visibility = $(if ($s.may.Count) { 'Collapsed' } else { 'Visible' })
    (N 'DeskLock').Child = New-Xaml (Get-ClipStateChipXaml $c $s.lock 'measured' '0,0,0,0')
    $says = [string]$w.Says; $wait = $d.CrewWait
    if ($wait -and $wait.Seat -eq $seat) { $says = "Waiting for you at this desk$(if ($seat -eq 'story') { ': nothing is cut until you hand on' } elseif ($seat -in 'editor', 'designer') { ': the clips are cut and nothing is made until you hand on' } else { ': nothing goes on to Post until you hand on' }). " + $says }
    (N 'DeskSays').Text = $says; (N 'DeskSays').Foreground = Get-Brush $(if ($w.NotBuilt) { $c.Sub } else { $c.Text })
    Show-DeskBrief $seat; Show-DeskGiven $seat; Show-DeskPick $stage; Show-DeskNote $seat
    $nw = N 'DeskWroteNote'; $nw.Text = switch ($stage) { 'story' { "$($d.Clips.Count + $d.Waiting.Count) kept$(if ($c.Room) { ', ' } else { "  $([char]0xB7)  " })$($d.Held.Count) held back" } 'understand' { $(if ($d.Understood) { "$($d.Understood.SongCount) song(s)" } else { '' }) } default { "$(Get-StagePlural $d.Clips.Count 'clip')" } }
}
function Set-DeskWho([string]$who) {
    if ($script:quiet -or -not $script:deskSeat) { return }
    $seat = $script:deskSeat
    try { Set-CrewSeatWho $seat $who; $script:deskOk = $true; $script:deskSaid = "$(Get-CrewSeatName $seat) is now worked by $(([string]$script:CrewWhoWord[$who]).ToLower()), from the next run on. What is already made stays as it is."; Write-Log "seats: $seat is now worked by $who, set by you" }
    catch { $script:deskOk = $false; $script:deskSaid = $_.Exception.Message }
    Show-Recording -Keep
}
# "Hand on to the <next seat>": Seat-Run.ps1 in its own hidden process (a clip that passes the Designer is made, which takes minutes).
function Start-HandOn([string]$clip = '') {
    $d = $script:data; if (-not $d -or $script:resting) { return }
    try {
        $more = ''; if ($clip) { $more = " -Clip `"$clip`"" }
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Seat-Run.ps1')`" -HandOn -Dir `"$($d.Dir)`"$more"
        $script:resting = @{ Proc = $proc; What = 'Handed on. The clips are moving down the line: making a clip takes a few minutes. You can leave this page.' }; $script:restSaid = ''; $script:deskSaid = ''
        Write-Log "$($d.Name): Hand on, pressed by you"
    } catch { $script:restSaid = "It could not be handed on: $($_.Exception.Message)"; Write-Log "hand on could not start for $($d.Name): $($_.Exception.Message)" }
    Show-Recording -Keep
}

# ---------- one clip's page: the rounds, and the card of a send-back ----------
function Show-Rounds($clip) {
    $p = N 'RoundsBox'; if (-not $p) { return }; $p.Children.Clear(); $r = Get-CrewRounds $clip.Meta
    $bars = ''; for ($i = 1; $i -le [Math]::Max(1, $r.Limit); $i++) { $bars += "<Border Width='48' Height='4' CornerRadius='2' Margin='0,0,6,0' Background='$(if ($i -le $r.ByApp) { $c.Sub } else { $c.Hair })'/>" }
    $text = if ($r.Limit -le 0) { 'The app does not send a clip back by itself: the limit is 0, in Settings, under Who does what.' } elseif ($r.Stopped) { "The app stopped it: $([string]$clip.Meta.seatStop.why) Every version is kept." } else { "The app has sent this clip back $($r.ByApp) of $($r.Limit) times. After $($r.Limit) it waits for you." }
    if ($r.ByYou) { $text += " You sent it back $(Get-StagePlural $r.ByYou 'time')." }
    [void]$p.Children.Add((New-Xaml "<StackPanel $NS><StackPanel Orientation='Horizontal' Margin='0,0,0,8'>$bars</StackPanel><TextBlock Text='$(Esc $text)' FontSize='12' Foreground='$(if ($r.Stopped) { $c.Bad } else { $c.Sub })' TextWrapping='Wrap' LineHeight='17'/></StackPanel>"))
}
# The card under a "sent back" line of the history: who sent it, the reason, what would fix it, what is done again.
function Get-SentBackCardXaml($clip, $h) {
    $n = 0; if ([string]$h.key -match '^ops:back:(\d+)$') { $n = [int]$Matches[1] }
    $sb = Get-CrewSendBacks $clip.Meta | Where-Object { [int]$_.n -eq $n } | Select-Object -First 1; if (-not $sb) { return '' }
    $by = switch ([string]$sb.by) { 'you' { 'You.' } 'the AI' { 'The check''s own read, by the AI.' } default { 'The measured check. No AI chose this.' } }
    $rows = Get-PairXaml 'SENT BY' $by $c.Text 132
    if ([string]$sb.reason) { $rows += Get-PairXaml 'THE REASON' (Get-CrewSentence ([string]$sb.reason)) $c.Text 132 }
    if ([string]$sb.fix) { $rows += Get-PairXaml 'WHAT WOULD FIX IT' ([string]$sb.fix) $c.Text 132 }
    if ([string]$sb.note) { $rows += Get-PairXaml 'YOUR NOTE' ('"' + [string]$sb.note + '"' + $(if ($sb.rule) { " Now a rule for $(Get-CrewThe ([string]$sb.seat))." } else { '' })) $c.Text 132 }
    $ag = @(Get-StageList2 $sb.again | ForEach-Object { [string]$_ -replace '^Gate$', 'Check' }); if ($ag.Count) { $rows += Get-PairXaml 'DONE AGAIN' ("$($ag -join ', '), after $(Get-CrewThe ([string]$sb.seat)).") $c.Text 132 }
    if ([string]$sb.said) { $rows += Get-PairXaml 'WHAT HAPPENED' (Get-StageShort ([string]$sb.said) 320) $c.Sub 132 }
    $col = $c.Sub
    return "<Border CornerRadius='10' Padding='12,10,12,12' Margin='0,10,0,0' Background='$(Get-ClipTint $col '14')' BorderBrush='$col' BorderThickness='1'><StackPanel><Grid><StackPanel Orientation='Horizontal'><TextBlock Text='&#xE72B;' FontFamily='$iconFont' FontSize='13' Foreground='$col' VerticalAlignment='Center' Margin='0,1,8,0'/>" +
           "<TextBlock Text='$(Esc ("Sent back to $(Get-CrewThe ([string]$sb.seat))"))' FontSize='14' FontWeight='SemiBold'/></StackPanel><TextBlock Text='$(Esc $(if ([int]$sb.round -gt 0) { "round $([int]$sb.round) of $([int]$sb.of)" } else { 'by you' }))' FontSize='12' Foreground='$($c.Sub)' HorizontalAlignment='Right' VerticalAlignment='Center'/></Grid>$rows</StackPanel></Border>"
}
