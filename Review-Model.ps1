# The Found clips model: what Clip-Review.ps1 (the WPF screen) works out about the found clips, as engine functions the web route (Routes\review.ps1) and the +15 s
# script (Extend-FoundClip.ps1) call. Host-neutral: no WPF, no Windows-only call outside a Test-ClipIsWindows guard, paths by Join-Path. Needs Common.ps1 loaded first
# (Get-FoundClipFiles, Get-ClipSettings, Update-ClipMeta, Get-ClipFfmpeg, Invoke-ClipFfmpeg, Get-AudioTrackCount, Send-ClipToCapCut ...); Ready to post also needs
# Stages.ps1 (Save-ClipToPost, through Post-Rule.ps1), which the route loads. Inside the server the record writes are held under its lock (Use-ClipLock); outside it
# (a child script, a test) Update-ClipMeta's own cross-process lock is what holds them.
# A function that does something answers a result: [ordered]@{ Ok; Code (the HTTP status of a refusal); Error (its sentence); Log (what changed, for the log); Data }.
# ASCII-only source.

$script:RvLayouts = [ordered]@{ gameplay = 'Camera on top'; fill = 'Full screen'; fit = 'Whole picture'; hook = 'Opening cut'; story = 'Story cut' }
$script:RvRawName = "Before it's made"
$script:RvMadeName = [ordered]@{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version' }
$script:RvLayoutKey = @{ hook = 'layoutHook'; gameplay = 'layoutGameplay'; story = 'layoutStory'; fill = 'layoutFill'; fit = 'layoutFit' }
$script:RvStatusLabel = @{ made = 'Made'; saved = 'In Post'; capcut = 'In CapCut'; skipped = 'Not a clip' }
$script:RvInv = [Globalization.CultureInfo]::InvariantCulture
$script:RvPathCmp = $(if (Test-ClipIsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })

function New-RvDone([string]$Log, $Data = @{}) { return [ordered]@{ Ok = $true; Code = 200; Error = ''; Log = $Log; Data = $Data } }
function New-RvRefusal([int]$Code, [string]$Why) { return [ordered]@{ Ok = $false; Code = $Code; Error = $Why; Log = ''; Data = @{} } }
# The server's lock when this runs inside it, else the block as it is (Update-ClipMeta holds its own lock across processes).
function Invoke-RvLocked([scriptblock]$Do) { if (Get-Command Use-ClipLock -ErrorAction SilentlyContinue) { return (Use-ClipLock $Do) }; return (& $Do) }
# A path under the recordings folder, with forward slashes (the server's Get-RelPath when it is there).
function Get-RvRel([string]$Full) {
    if (Get-Command Get-RelPath -ErrorAction SilentlyContinue) { return (Get-RelPath $Full) }
    $rootFull = [IO.Path]::GetFullPath((Get-RecordingFolder)).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $Full.StartsWith($rootFull, $script:RvPathCmp)) { return $null }
    return ($Full.Substring($rootFull.Length) -replace '\\', '/')
}

# ---------- the clips and their records ----------
function Get-RvTemp { $d = Join-Path ([IO.Path]::GetTempPath()) 'clip-review'; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Force $d) }; return $d }
# One found clip as Clip-Review.ps1 holds it (its $clips list, line 44): the file, its name, its folder, its recording, its rank and where in the recording it was found.
function ConvertTo-RvClip($f) {
    $m = [regex]::Match($f.BaseName, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
    return [pscustomobject]@{ Path = $f.FullName; Base = $f.BaseName; Dir = $f.DirectoryName; Rec = $m.Groups['rec'].Value; Rank = [int]$m.Groups['rank'].Value
        At = ($m.Groups['at'].Value -replace '-', ':'); Rel = (Get-RvRel $f.FullName) }
}
function Get-RvClips { return @(Get-FoundClipFiles | ForEach-Object { ConvertTo-RvClip $_ }) }
# A found clip named by its full path: only a file Get-FoundClipFiles lists (the +15 s script is handed a full path).
function Find-RvClip([string]$Full) {
    if (-not $Full) { return $null }
    $full2 = [IO.Path]::GetFullPath($Full)
    foreach ($f in @(Get-FoundClipFiles)) { if ([string]::Equals($f.FullName, $full2, $script:RvPathCmp)) { return (ConvertTo-RvClip $f) } }
    return $null
}
# Clip-Review.ps1:29-35 (Read-Meta, Get-ClipMeta): the clip's entry in clips.json beside it.
function Read-RvMeta([string]$Dir) {
    $f = Join-Path $Dir 'clips.json'
    if (Test-Path -LiteralPath $f) { try { return @((Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @()
}
function Get-RvMeta($Clip) { return (Read-RvMeta $Clip.Dir | Where-Object { $_.clip -eq $Clip.Base } | Select-Object -First 1) }
function Set-RvMeta($Clip, [hashtable]$Values) { Invoke-RvLocked { Update-ClipMeta (Join-Path $Clip.Dir 'clips.json') $Clip.Base $Values } }
function Get-RvProp($o, [string]$k) { if ($o -and $o.PSObject.Properties[$k]) { return $o.$k }; return $null }
# The settings as Clip-Review.ps1 reads them (line 14-15: layoutHook and rehookText are read from the file itself when Get-ClipSettings leaves them out). No
# settings file is the normal first start (a fresh copy): both are then unset, and nothing is written to errors.log (M17 item 5, M20).
function Get-RvSettings {
    $s = Get-ClipSettings; $there = [bool]($script:SettingsFile -and (Test-Path -LiteralPath $script:SettingsFile -PathType Leaf))
    foreach ($k in 'layoutHook', 'rehookText') { if (-not $s.PSObject.Properties[$k]) { $v = $null; if ($there) { try { $v = (Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ } }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
    return $s
}
function Get-RvTag($s) { $t = ([string]$s.ratio) -replace ':', 'x'; if (-not $t) { $t = '9x16' }; return $t }
# Clip-Review.ps1:39-43 (Get-MadeFiles): the versions made of this clip, by kind.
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
# Clip-Review.ps1:290 (Fmt) and 799 (Get-RecLabel)
function Format-RvTime([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Get-RvRecLabel([string]$Rec) { try { return [DateTime]::ParseExact($Rec, 'yyyy-MM-dd HH-mm-ss', $script:RvInv).ToString('ddd d MMM, h:mm tt', $script:RvInv) } catch { $t = Get-RvRecFileTime $Rec; if ($t) { return $t.ToString('ddd d MMM, h:mm tt', $script:RvInv) }; return $Rec } }
function Get-RvRecDay([string]$Rec) { try { return [DateTime]::ParseExact($Rec, 'yyyy-MM-dd HH-mm-ss', $script:RvInv).ToString('ddd d MMM', $script:RvInv) } catch { $t = Get-RvRecFileTime $Rec; if ($t) { return $t.ToString('ddd d MMM', $script:RvInv) }; return $Rec } }
# M23: off Windows a recording of any name (Home-Model.ps1 Test-HomeRecordingFile) has no time in its name: the film's own LastWriteTime, by its base name in the
# recordings folder. $null on Windows (today's label: the name) or when no film of that name is there.
function Get-RvRecFileTime([string]$Rec) {
    if (-not $Rec -or (Test-ClipIsWindows)) { return $null }
    foreach ($f in @(Get-ChildItem -LiteralPath (Get-RecordingFolder) -File -ErrorAction SilentlyContinue)) { if ($f.BaseName -ceq $Rec -and @('.mp4', '.mov', '.mkv', '.m4v') -contains $f.Extension.ToLowerInvariant()) { return $f.LastWriteTime } }
    return $null
}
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
# Clip-Review.ps1:333-337 (Show-Payoff): the Hook cut is built backwards from the payoff (up to 14 s of bridge before it, about 6 s after). An estimate, said as one.
function Get-RvPayoffText([double]$p) { if ($p -lt 8) { return "Payoff at $(Format-RvTime $p): too early, no room for a build-up" }; return "Payoff at $(Format-RvTime $p). Opening cut: about $([int](2 + [Math]::Min(14, $p) + 6)) s" }
# Clip-Review.ps1:699-704 (Get-VideoSeconds): a file's length as ffmpeg reads it, 0 when it cannot.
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
# M24d: off Windows a recording may have any name (M23), so there the streams are newest first by the recording's own time (Common.ps1 Get-ClipRecFileTimes,
# the time the Recordings list shows), else, when its film is gone, by the time of the folder its clips are in; the same time by name (Get-ClipNewestFirst).
# Index 0 is still the newest, so Newer (RecIndex - 1) and Older (RecIndex + 1) still step forward and back in time. Windows: today's line, unchanged.
function Get-RvRecs($Clips) {
    if (Test-ClipIsWindows) { return @($Clips | ForEach-Object { $_.Rec } | Sort-Object -Unique -Descending) }
    $rvTimes = Get-ClipRecFileTimes; $rvDirOf = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    foreach ($c in @($Clips)) { if ($null -ne $c -and -not $rvDirOf.ContainsKey([string]$c.Rec)) { $rvDirOf[[string]$c.Rec] = [string]$c.Dir } }
    return @(Get-ClipNewestFirst @($rvDirOf.Keys) { param($r) $rt = [DateTime]::MinValue; if ($rvTimes.TryGetValue($r, [ref]$rt)) { $rt } else { [IO.Directory]::GetLastWriteTimeUtc($rvDirOf[$r]) } } { param($r) $r })
}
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
    foreach ($l in $made.Keys) { $versions += [ordered]@{ Key = $l; Name = [string]$script:RvMadeName[$l]; Rel = (Get-RvRel $made[$l]); Made = $true } }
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
        Bin = (Get-ClipBinWord)      # where Delete clip sends it, the page's word (M7; Platform.ps1)
        RecLabel = $(if ($filter) { Get-RvRecLabel $filter } else { 'All streams' })
        CanNewer = [bool]($filter -and $i -gt 0); CanOlder = $(if ($filter) { [bool]($i -ge 0 -and $i -lt $recs.Count - 1) } else { [bool]($recs.Count -gt 0) }); CanAll = [bool]$filter
        Head = $head; Count = $n; Total = $clips.Count; Empty = $empty; EmptyTip = $emptyTip; Note = $note; NoteTip = $noteTip
        Rows = @($shown | ForEach-Object { Get-RvRow $_ $metas[$_.Path] })
        Clip = $(if ($pick) { Get-RvDetail $pick $metas[$pick.Path] $s } else { $null })
        Layouts = @($script:RvLayouts.Keys | ForEach-Object { [ordered]@{ Key = $_; Name = $script:RvLayouts[$_] } })
    }
}

# ---------- the form's fields ----------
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
# Clip-Review.ps1:393-398 (Save-Fields): the form into the clip's record, with the time it was reviewed.
function Save-RvFields($Clip, [hashtable]$Fields, [hashtable]$More = @{}) {
    $v = @{ title = $Fields.title; story = $Fields.story; rehook = $Fields.rehook; payoff = $Fields.payoff; formats = @($Fields.formats); reviewed = (Get-Date -Format 's') }
    foreach ($k in $More.Keys) { $v[$k] = $More[$k] }
    Set-RvMeta $Clip $v
}

# ---------- the pictures and the sound ----------
# Clip-Review.ps1:300-305 (Get-Thumb): the list still, 432 x 244, 30 seconds in (usually near the moment); a clip shorter than that gets its picture from its first second.
# Cached in the temp folder and made again when the clip was re-cut since. Returns the picture's path, or $null when no still could be made (no ffmpeg, a broken file).
function Get-RvThumb($Clip) {
    $d = Join-Path (Get-RvTemp) 'thumbs'; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Force $d) }
    $t = Join-Path $d ("{0}-432.jpg" -f $Clip.Base)
    if ((Test-Path -LiteralPath $t) -and (Get-Item -LiteralPath $t).LastWriteTimeUtc -lt (Get-Item -LiteralPath $Clip.Path).LastWriteTimeUtc) { Remove-Item -LiteralPath $t -Force -ErrorAction SilentlyContinue }      # the clip was re-cut since
    $ff = Get-ClipFfmpeg
    foreach ($at in '30', '1') { if (-not (Test-Path -LiteralPath $t) -and $ff) { [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $at, '-i', $Clip.Path, '-frames:v', '1', '-update', '1', '-vf', 'scale=432:244', '-q:v', '4', $t) 'Normal') } }
    if (-not (Test-Path -LiteralPath $t)) { return $null }
    return $t
}
function Get-RvSoloFile($Clip, [string]$Who) { return (Join-Path (Get-RvTemp) ("solo-{0}-{1}.mp4" -f $Who, (($Clip.Base -replace '[^\w\- ]', '_') -replace ' ', '_'))) }
# The copy with one sound track, when it was made after the clip's last change; else $null.
function Get-RvSoloCopy($Clip, [string]$Who) {
    $f = Get-RvSoloFile $Clip $Who
    if (-not (Test-Path -LiteralPath $f) -or (Get-Item -LiteralPath $f).LastWriteTimeUtc -lt (Get-Item -LiteralPath $Clip.Path).LastWriteTimeUtc) { return $null }
    return $f
}
# Clip-Review.ps1:674-689 (Hear both / me / game): the same picture with one sound, copied without re-encoding so it is instant. $Src is the address the page plays.
function New-RvSoloCopy($Clip, [string]$Who, [string]$Src) {
    if ($Who -eq 'both') { return (New-RvDone '' @{ Who = 'both'; Src = $Src; Said = '' }) }
    if ((Get-AudioTrackCount $Clip.Path) -lt 3) { return (New-RvRefusal 409 'One mixed sound track: your mic and the game cannot be split.') }
    $ff = Get-ClipFfmpeg; if (-not $ff) { return (New-RvRefusal 409 'ffmpeg is not on this computer.') }
    $out = Get-RvSoloFile $Clip $Who
    $r = Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $Clip.Path, '-map', '0:v:0', '-map', "0:a:$(Get-AudioTrackIndex $Clip.Path $Who)", '-c', 'copy', $out) 'Normal'
    if ($r.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $out)) { return (New-RvRefusal 500 'That track could not be played on its own.') }
    return (New-RvDone "made a copy of $($Clip.Base) with only $(if ($Who -eq 'me') { 'the mic' } else { 'the game' }) (temp folder)" @{ Who = $Who; Src = ($Src + '&hear=' + $Who); Said = $(if ($Who -eq 'me') { 'Hearing only your mic.' } else { 'Hearing only the game.' }) })
}
# Where the format stills job puts its pictures, one <layout>.png each (Convert-Clip.ps1 -PreviewDir), and one still if it is there.
function Get-RvFormatDir($Clip) { return (Join-Path (Join-Path (Get-RvTemp) 'web-formats') (($Clip.Base -replace '[^\w\- ]', '_') -replace ' ', '_')) }
function Get-RvFormatStill($Clip, [string]$Layout) {
    if (-not $script:RvLayouts.Contains($Layout)) { return $null }
    $f = Join-Path (Get-RvFormatDir $Clip) "$Layout.png"; if (-not (Test-Path -LiteralPath $f)) { return $null }
    return $f
}

# ---------- the chat (Chat-Clip.ps1's history file) ----------
# The chat itself is P6's Chat-Model.ps1, the one copy the Library and Found clips share (J2, 11-29): its file (Get-ClipChatFile: Chat-Clip.ps1's rule, <temp>\clip-chat
# or the CLIP_CHAT_DIR seam), its reading (Read-ClipChat) and a note from Clip Studio (Add-ClipChatNote). What stays here is only how Found clips shows it.
if (-not (Get-Command Get-ClipChatFile -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Chat-Model.ps1') }
function Get-RvChatFile($Clip) { return (Get-ClipChatFile ([string]$Clip.Base)) }
# The chat as the page shows it (Clip-Review.ps1:632-648 Load-Chat): who said each line (you, Claude, or a note the app kept), its words, and the plan of the last answer.
function Get-RvChatItems($Clip) {
    $hist = @(Read-ClipChat (Get-RvChatFile $Clip)); $last = $hist.Count - 1; $k = 0
    $items = @(foreach ($h in $hist) {
        $txt = [string]$h.text
        $who = $(if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' })
        [ordered]@{ Who = $who; Text = ($txt -replace '^\[Clip Studio\]\s*', ''); Fill = $(if ($k -eq $last) { [string]$h.fill } else { '' }) }
        $k++
    })
    return [ordered]@{ Items = @($items); Empty = [bool](-not $hist.Count); Opening = 'Talk this clip through before you make it. Say "make it" when happy.' }
}
function Clear-RvChat($Clip) {
    $f = Get-RvChatFile $Clip; if (-not (Test-Path -LiteralPath $f)) { return (New-RvDone '') }
    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    return (New-RvDone "cleared the chat of $($Clip.Base) (temp clip-chat)")
}
# Clip-Review.ps1:586-594 (Add-ChatNote): what the app did with a plan, kept in the chat as a "[Clip Studio]" line.
function Add-RvChatNote($Clip, [string]$Text) {
    $f = Get-RvChatFile $Clip
    Invoke-RvLocked { Add-ClipChatNote $f "[Clip Studio] $Text" }
    return (New-RvDone "a note in the chat of $($Clip.Base) (temp clip-chat)")
}
# Clip-Review.ps1:596-616 (Set-FormFromChat): the chat's plan into the form and the record. Nothing is made here: the page then presses Make clip, as today.
function Set-RvFormFromChat($Clip, [hashtable]$Fields, [string]$Plan) {
    $f = $null; try { $f = $Plan | ConvertFrom-Json } catch { $f = $null }
    if (-not $f) { return (New-RvDone '' @{ Did = ''; Said = 'Nothing in that plan could be used, so nothing was made.' }) }
    $did = @(); $has = { param($k) $f.PSObject.Properties[$k] -and $null -ne $f.$k }
    $dur = Get-RvSeconds $Clip.Path
    if (& $has 'headline') { $Fields.title = ([string]$f.headline).Trim(); if ($Fields.title.Length -gt 60) { $Fields.title = $Fields.title.Substring(0, 60) }; $did += 'headline' }
    if (& $has 'story') { $Fields.story = ([string]$f.story).Trim(); if ($Fields.story.Length -gt 400) { $Fields.story = $Fields.story.Substring(0, 400) }; $did += 'story' }
    if (& $has 'rehook') { $Fields.rehook = ([string]$f.rehook).Trim(); if ($Fields.rehook.Length -gt 40) { $Fields.rehook = $Fields.rehook.Substring(0, 40) }; $did += 're-hook line' }
    if (& $has 'payoff') { try { $p = [double]$f.payoff; if ($p -ge 0 -and $p -lt $dur) { $Fields.payoff = [Math]::Round($p, 1); $did += "payoff at $(Format-RvTime $Fields.payoff)" } } catch { Add-SilentError $_ } }
    if (& $has 'formats') { $want = @($f.formats | ForEach-Object { ([string]$_).ToLower() }); if (@($want | Where-Object { $script:RvLayouts.Contains($_) })) { $Fields.formats = @($script:RvLayouts.Keys | Where-Object { $want -contains $_ }); $did += 'formats' } }
    $metaSet = @{}
    $tracks = ((Get-AudioTrackCount $Clip.Path) -ge 3)
    if (& $has 'caption_from') { $cf = ([string]$f.caption_from).ToLower(); if (@('me', 'game', 'both') -contains $cf -and ($cf -eq 'both' -or $tracks)) { $metaSet.captionFrom = $cf; $did += "captions from $cf" } }
    if (& $has 'ending') { $en = ([string]$f.ending).ToLower(); if (@('none', 'wasted') -contains $en) { $metaSet.ending = $en; $did += $(if ($en -eq 'wasted') { 'WASTED ending' } else { 'no ending effect' }) } }
    if ($f.PSObject.Properties['zooms'] -and $null -ne $f.zooms) {
        $zs = @($f.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at } | ForEach-Object { $tg = ([string]$_.target).ToLower(); if (@('game', 'face', 'all') -notcontains $tg) { $tg = 'game' }
            [pscustomobject]@{ at = [Math]::Round([Math]::Max(0.0, [double]$_.at), 2); seconds = [Math]::Round([Math]::Min(8.0, [Math]::Max(0.4, [double]$_.seconds)), 2); amount = [Math]::Round([Math]::Min(2.5, [Math]::Max(1.05, [double]$_.amount)), 2); target = $tg } } | Select-Object -First 12)
        $metaSet.zooms = @($zs); $did += "$($zs.Count) zoom$(if ($zs.Count -ne 1) { 's' })"
    }
    Save-RvFields $Clip $Fields $metaSet
    if (-not $did) { return (New-RvDone '' @{ Did = ''; Said = 'Nothing in that plan could be used, so nothing was made.' }) }
    return (New-RvDone "the chat's plan put into the form of $($Clip.Base): $($did -join ', ') (clips.json)" @{ Did = ($did -join ', '); Title = $Fields.title; Story = $Fields.story; Rehook = $Fields.rehook; Payoff = $Fields.payoff
        PayoffText = (Get-RvPayoffText $Fields.payoff); Formats = @($Fields.formats); CaptionFrom = $(if ($metaSet.captionFrom) { $metaSet.captionFrom } else { '' }) })
}
# Clip-Review.ps1:658-668 (Start-Chat): the form is saved first so Claude sees it as it stands; the message goes in a file beside the result. Returns the script's arguments.
function New-RvChatRequest($Clip, [hashtable]$Fields, [string]$Text, [string]$ResultFile) {
    Save-RvFields $Clip $Fields
    $msgFile = "$ResultFile.msg.txt"
    [IO.File]::WriteAllText($msgFile, $Text, (New-Object Text.UTF8Encoding($false)))
    return @('-File', $Clip.Path, '-MessageFile', $msgFile, '-ResultFile', $ResultFile)
}

# ---------- sending it on ----------
# Clip-Review.ps1:540-559 (Ready to post): every made version through the Post rule (Save-ClipToPost, Post-Rule.ps1); the refused ones are said with the rule's reason.
function Send-RvToPost($Clip, [hashtable]$Fields) {
    $s = Get-RvSettings; $made = Get-RvMadeFiles $Clip (Get-RvTag $s)
    if ($made.Count -eq 0) { return (New-RvRefusal 409 'Make the clip first, then press Ready to post.') }
    $posted = Get-PostedFolder; [void](New-Item -ItemType Directory -Force $posted)
    $title = $Fields.title -replace '[\\/:*?"<>|]', ''
    $okN = 0; $refused = @()
    foreach ($l in $made.Keys) {
        $name = $(if ($title) { "$title ($($script:RvMadeName[$l])).mp4" } else { Split-Path $made[$l] -Leaf })
        $res = $null; try { $file = $made[$l]; $kind = $l; $res = Invoke-RvLocked { Save-ClipToPost $file $posted $name (Join-Path $Clip.Dir 'clips.json') $Clip.Base $kind } } catch { Add-SilentError $_ }
        if ($res -and $res.Ok) { $okN++ } else { $refused += "$($script:RvMadeName[$l]): $(if ($res) { $res.Gate.Why } else { 'it could not be saved.' })" }
    }
    if ($okN) { Save-RvFields $Clip $Fields @{ status = 'saved' } } else { Save-RvFields $Clip $Fields }
    $said = $(if ($okN) { "Sent $okN version$(if ($okN -ne 1) { 's' }) to the Post tab." } else { 'Nothing was sent to the Post tab.' })
    $tip = $(if ($refused) { "Not sent. " + ($refused -join ' ') + ' To overrule that, use Ready to post anyway in the Library, under Finished: it is written in the clip''s history as your call.' } else { '' })
    if ($refused) { $said += ' Some were not checked: see why.' }
    return (New-RvDone "ready to post: $($Clip.Base): saved $okN file(s) to Posted$(if ($refused) { "; not saved: $($refused -join ' | ')" })" @{ Saved = $okN; Refused = @($refused); Said = $said; Tip = $tip; Status = $(if ($okN) { 'saved' } else { [string](Get-RvProp (Get-RvMeta $Clip) 'status') }) })
}
# Clip-Review.ps1:524-539 (Send to CapCut): only a version you made and are watching goes, exactly as made, through Send-ClipToCapCut (Common.ps1). Off Windows it is not
# tried: the CapCut folder is Windows-only in the engine today (P2's Get-CapCutDraftsDir is to give the Mac's), so it is said plainly and nothing is sent.
function Send-RvToCapCut($Clip, [hashtable]$Fields, $Version) {
    $made = Get-RvMadeFiles $Clip (Get-RvTag (Get-RvSettings))
    if ($made.Count -eq 0) { return (New-RvRefusal 409 'Make the clip first, then pick a made version.') }
    $pick = $null
    if ($Version -is [string] -and $Version) { foreach ($l in $made.Keys) { if ((Get-RvRel $made[$l]) -eq $Version) { $pick = $l } } }
    if (-not $pick) { return (New-RvRefusal 409 "Pick a made version next to $($script:RvRawName), then send it.") }
    Save-RvFields $Clip $Fields
    # every machine: Common.ps1's Send-ClipToCapCut finds this machine's CapCut folder (Get-CapCutDraftsDir) and says plainly when there is none
    $title = $Fields.title; if (-not $title) { $title = "Clip $($Clip.Rank)" }
    try { $msg = Send-ClipToCapCut $made[$pick] "$title ($($script:RvMadeName[$pick]))" } catch { return (New-RvRefusal 500 "It could not be sent to CapCut: $($_.Exception.Message)") }
    if ($msg -like 'CapCut is not installed*') { return (New-RvDone "send to CapCut: $($Clip.Base) $pick not sent (CapCut is not installed)" @{ Said = 'CapCut is not on this computer: nothing was sent.'; Tip = $msg; Status = [string](Get-RvProp (Get-RvMeta $Clip) 'status') }) }
    Set-RvMeta $Clip @{ status = 'capcut' }
    return (New-RvDone "$($Clip.Base): $pick version sent to CapCut as made (clips.json status capcut)" @{ Said = (Get-RvShort $msg).Text; Tip = $msg; Status = 'capcut' })
}
# Clip-Review.ps1:572-584 (Delete clip): the found clip to the Recycle Bin (the Trash on a Mac); the versions made from it stay. Through Platform.ps1's Remove-ClipFileToBin
# (piece P1: -Path <full> -> @{ ok; said }) when this engine has it; without it nothing is deleted and that is said, as the page did before.
function Remove-RvFoundClip($Clip) {
    if (-not (Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue)) { return (New-RvRefusal 501 'Not available on this machine yet: sending a clip to the bin. Nothing was deleted.') }
    $r = $null; try { $r = Remove-ClipFileToBin -Path $Clip.Path } catch { return (New-RvRefusal 500 "Could not delete it: $($_.Exception.Message)") }
    if (Test-Path -LiteralPath $Clip.Path) { $why = $(if ($r -and $r.said) { [string]$r.said } else { 'the file is still there.' }); return (New-RvRefusal 500 "It was not deleted: $why") }
    return (New-RvDone "$($Clip.Base): found clip sent to the bin$(if ($r -and $r.said) { " ($($r.said))" })" @{ Said = 'Sent to the bin. Versions made from it stay in the Library, under Finished.' })
}

# ---------- +15 s start / end (Extend-FoundClip.ps1 does the work) ----------
# The full recording a found clip was cut from: in the recordings folder, by the recording's name, as Clip-Review.ps1:719 finds it.
function Find-RvRecording($Clip) {
    return (Get-ChildItem -LiteralPath (Get-RecordingFolder) -File -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -eq $Clip.Rec -and $_.Extension -match '^\.(mp4|mkv|mov)$' } | Select-Object -First 1)
}
# Where the clip starts in its recording now: where it was found, less what +15 s start has added before.
function Get-RvClipStart($Clip) {
    $meta = Get-RvMeta $Clip; $lead = $(if (Get-RvProp $meta 'leadAdded') { [double]$meta.leadAdded } else { 0.0 })
    return [Math]::Max(0.0, (Get-RvAtSeconds $Clip.At) - $lead)
}
# What can be said before anything is cut (Clip-Review.ps1:719-724, 745-746): the recording is gone, or the clip already starts at the recording's start. $null = go on.
function Test-RvExtend($Clip, [string]$Side) {
    if (-not (Find-RvRecording $Clip)) { return (New-RvRefusal 409 "The full recording is gone: no $(if ($Side -eq 'start') { 'earlier' } else { 'later' }) footage to add.") }
    if (-not (Get-ClipFfmpeg)) { return (New-RvRefusal 409 'ffmpeg is not on this computer.') }
    if ($Side -eq 'start' -and (Get-RvClipStart $Clip) -lt 1) { return (New-RvRefusal 409 'This clip already starts at the start of the recording.') }
    return $null
}

# ---------- the long jobs: what each one runs ----------
# Clip-Review.ps1:400-419 (Start-Convert) and 479-490 (Start-MakeFromForm): one format is Convert-Clip.ps1; two or more are Make-Story.ps1, ONE clip using them together.
# AI decides is Make-AiCut.ps1, AI free hand Make-FreeCut.ps1 (498-516). A copy of the settings with the form's choices is what Convert-Clip / Make-Story read.
function Get-RvSettingsCopy([hashtable]$Change) {
    $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $o = [ordered]@{}; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value }
    foreach ($k in $Change.Keys) { $o[$k] = $Change[$k] }
    $sf = Join-Path (Get-RvTemp) ('job-settings-' + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($sf, ($o | ConvertTo-Json -Depth 5))
    return $sf
}
# The make: which script with which arguments, or a refusal (a result with Ok false). Saves the form first for "me", as today. Data = @{ Script; Args; Kinds; Mixed; Note; ResultFile }.
function Get-RvMakePlan($Clip, [hashtable]$Fields, [string]$Who, [string]$ResultFile) {
    $peak = $Fields.payoff.ToString('0.0', $script:RvInv)
    if ($Who -eq 'me') {
        if (-not $Fields.formats.Count) { return (New-RvRefusal 400 'Tick at least one format first.') }
        if ($Fields.formats -contains 'hook' -and $Fields.payoff -lt 8) { return (New-RvRefusal 400 "Payoff at $(Format-RvTime $Fields.payoff) is too early for an Opening cut.") }
        if ($Fields.formats -contains 'hook' -and -not $Fields.title) { return (New-RvRefusal 400 'The Opening cut needs a headline: type one on the Edit tab.') }
        Save-RvFields $Clip $Fields
        $ch = @{}; foreach ($l in $script:RvLayouts.Keys) { $ch[$script:RvLayoutKey[$l]] = ($Fields.formats.Count -lt 2 -and $Fields.formats -contains $l) }
        $ch.blur = $ch.layoutFit; $ch.crop = $ch.layoutFill; $ch.editKit = $false; $ch.hook = $true; $ch.hookText = $Fields.title; $ch.rehookText = $Fields.rehook
        $sf = Get-RvSettingsCopy $ch
        if ($Fields.formats.Count -ge 2) {
            return (New-RvDone '' @{ Script = 'Make-Story.ps1'; Args = @('-Path', $Clip.Path, '-Formats', ($Fields.formats -join ','), '-PeakOffset', $peak, '-SettingsOverride', $sf, '-Quiet'); Kinds = @('mix'); Mixed = $true
                Note = "make $($Clip.Base): $((($Fields.formats | ForEach-Object { $script:RvLayouts[$_] }) -join ', ')) together"; ResultFile = $null })
        }
        return (New-RvDone '' @{ Script = 'Convert-Clip.ps1'; Args = @('-Path', $Clip.Path, '-PeakOffset', $peak, '-SettingsOverride', $sf, '-Quiet'); Kinds = @($Fields.formats); Mixed = $false
            Note = "make $($Clip.Base): $($script:RvLayouts[$Fields.formats[0]])"; ResultFile = $null })
    }
    if ($Who -eq 'free') { $sc = 'Make-FreeCut.ps1'; $a = @('-Path', $Clip.Path, '-PeakOffset', $peak, '-ResultFile', $ResultFile, '-Quiet') }
    else { $fm = @($Fields.formats); if (-not $fm) { $fm = @('none') }; $sc = 'Make-AiCut.ps1'; $a = @('-Path', $Clip.Path, '-Formats', ($fm -join ','), '-PeakOffset', $peak, '-ResultFile', $ResultFile, '-Quiet') }
    return (New-RvDone '' @{ Script = $sc; Args = $a; Kinds = @(); Mixed = $false; Note = "$(if ($Who -eq 'free') { 'AI free hand' } else { 'AI''s cut' }) of $($Clip.Base)"; ResultFile = $ResultFile })
}
# The line while a make runs.
function Get-RvMakeProgress($Info, [int]$Seconds) {
    $what = $(switch ($Info.Who) { 'ai' { 'The AI is cutting it' } 'free' { 'The AI is editing free-hand' } default { $(if ($Info.Mixed) { 'Making one clip of your formats' } else { "Making the $($script:RvLayouts[$Info.Kinds[0]])" }) } })
    return "$what, $Seconds s so far."
}
# Clip-Review.ps1:420-453 (Finish-Job), once, when the make has ended: which versions are new, the record's status, and what is said. $Info is the job's own record
# (@{ Path; Base; Dir; Who; Kinds; Mixed; Started; Said; Tip; Made }); its Said, Tip and Made are filled in. $State is the job's state, $ResultFile the AI cut's answer.
function Complete-RvMake($Info, [string]$State, [string]$ResultFile) {
    $clip = [pscustomobject]@{ Path = $Info.Path; Base = $Info.Base; Dir = $Info.Dir }
    if ($Info.Who -eq 'me') {
        $made = Get-RvMadeFiles $clip (Get-RvTag (Get-RvSettings))
        $fresh = @($Info.Kinds | Where-Object { $made.Contains($_) -and (Get-Item -LiteralPath $made[$_]).LastWriteTime -ge $Info.Started.AddSeconds(-2) })
        $missing = @($Info.Kinds | Where-Object { $fresh -notcontains $_ })
        if ($fresh) {
            try { Update-ClipMeta (Join-Path $Info.Dir 'clips.json') $Info.Base @{ status = 'made' } } catch { Add-SilentError $_ }
            $Info.Made = [string](Get-RvRel $made[$fresh[0]])
            $Info.Said = "Made: $((($fresh | ForEach-Object { $script:RvMadeName[$_] }) -join ', ')). It is in the Library, under Finished."
            if ($Info.Mixed -and $made.Contains('alt') -and (Get-Item -LiteralPath $made['alt']).LastWriteTime -ge $Info.Started.AddSeconds(-2)) { $Info.Said = 'Made one clip of your formats, plus an Other version.'; $Info.Tip = 'Made one clip that uses your formats together, plus an Other version of the same clip. Both are in the Library, under Finished.' }
            elseif ($Info.Mixed) { $Info.Said = 'Made one clip of your formats. It is in the Library.'; $Info.Tip = 'Made one clip that uses your formats together. It is in the Library, under Finished.' }
            if ($missing) { $Info.Tip = "$($Info.Said) Not made: $((($missing | ForEach-Object { $script:RvMadeName[$_] }) -join ', ')). The details are in the app's activity list on Home."; $Info.Said += ' Some were not made.' }
        } else { $Info.Said = 'Nothing was made. The details are in the activity list.'; $Info.Tip = 'Nothing was made. The details are in the app''s activity list on Home.' }
        $line = "review: $($Info.Base): made $($fresh -join ', ')$(if ($missing) { '; not made ' + ($missing -join ', ') })"
    } else {
        $ar = $null; try { if ($ResultFile -and (Test-Path -LiteralPath $ResultFile)) { $ar = Get-Content -LiteralPath $ResultFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
        if ($ar) { $full = "$([string]$ar.summary)$(if ($ar.ok) { ' It is in the Library, under Finished.' })"; $Info.Said = (Get-RvShort $full).Text; $Info.Tip = $full }
        elseif ($State -eq 'cancelled') { $Info.Said = 'Stopped.' }
        else { $Info.Said = 'The AI''s cut did not finish. See the activity log.'; $Info.Tip = 'The AI''s cut did not finish. The reason is in the activity log on the Home tab.' }
        $line = ''
    }
    if ($State -eq 'cancelled' -and $Info.Who -eq 'me' -and -not $Info.Made) { $Info.Said = 'Stopped. Nothing was made.' }
    $Info.Done = $true
    return $line
}
# The make job's word once it has ended, for the page: { Said, Tip, Made } as one line of JSON (the page's parseSaid). Made, the finished clip's path under the
# recordings folder, is what sends the page on to the Library under Finished on that clip (Clip-Review.ps1 went there itself).
function Get-RvEndWord($x) { return (ConvertTo-Json -Compress -InputObject ([ordered]@{ Said = [string]$x.Said; Tip = [string]$x.Tip; Made = [string]$x.Made })) }
# Clip-Review.ps1:357-363 (Start-FormatPreview): the format tiles' stills, made by Convert-Clip.ps1 at the given second into the job's own folder.
function Get-RvFormatArgs($Clip, [double]$At) { return @('-Path', $Clip.Path, '-PreviewDir', (Get-RvFormatDir $Clip), '-PreviewAt', $At.ToString('0.0', $script:RvInv), '-Quiet') }
