# The Preview monitor's engine, on any host (Preview-Model.ps1; moved out of Preview-Tests.ps1 on 11-29, engine leftovers M4): the pure functions it is drawn with
# (the timecode, the click to a time and back, the opening page, the ruler, the blocks, the waveform) and what it reads off a finished clip and its record (the clips to
# preview, every number of the model, a thin record), on two small made-up clips in a temp folder (made with ffmpeg; those three checks say SKIPPED without it).
# Nothing here needs a window, WPF or System.Drawing: Preview-Tests.ps1 keeps the page checks and skips whole off Windows. Run by Tests\Run-Tests.ps1 (which dot-sources this file:
# it uses that file's Check, Equal, Skip and $root), or on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Preview-Model-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Preview-Model-Tests.ps1
# New-PmFixture is the one copy of the made-up clips: Preview-Tests.ps1 reads it out of this file with the parser, so the page checks run on the same two clips. ASCII-only source.
$pmAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($pmAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "Preview monitor, the engine (PowerShell $($PSVersionTable.PSVersion)):"
. (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Preview-Model.ps1')
$pmDir = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-preview-model-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $pmDir)
$pmOld = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIP_CACHE_DIR') { $pmOld[$n] = [Environment]::GetEnvironmentVariable($n) }
$pmOldSeen = $script:SeenFile; $pmSeen = Join-Path $pmDir 'seen.json'; [IO.File]::WriteAllText($pmSeen, '{}'); $script:SeenFile = $pmSeen      # nobody has watched the made-up clips; the real list of watched clips is never read or written
$pmDot = [string][char]0xB7
$pmHaveFf = $false; try { $pmHaveFf = [bool](Get-ClipFfmpeg) } catch { $pmHaveFf = $false }

# Two finished clips in a made-up recordings folder. RICH: a headline, a moment with one song span that opens on the hook line, a map with one cut, six checks (four pass), and three Resolve notes (one beyond the clip).
# THIN: only the entry and a bare record: no headline, no moment, no checks, no notes.
function New-PmFixture([string]$Recs) {
    $ff = Get-ClipFfmpeg; $recName = '2026-11-20 10-00-00'
    $hl = Join-Path $Recs "Highlights\$recName"; $fm = Join-Path $hl 'Formatted'; New-Item -ItemType Directory -Force $fm | Out-Null
    $rich = "$recName highlight 01 at 0-09-47"; $thin = 'thin clip'
    foreach ($b in $rich, $thin) {
        $out = Join-Path $fm "$b mix 9x16.mp4"
        [void](Invoke-ClipFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=270x480:rate=30:duration=12', '-f', 'lavfi', '-i', 'sine=frequency=330:duration=12', '-t', '12', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', $out) 'Normal')
    }
    (Get-Item -LiteralPath (Join-Path $fm "$thin mix 9x16.mp4")).LastWriteTime = (Get-Date).AddMinutes(-30)
    $ck = { param($id, $name, $res, $val, $said) [pscustomobject]@{ id = $id; name = $name; result = $res; value = $val; said = $said } }
    $checks = @(
        (& $ck 'song-heard' 'The song is heard, and is about 75 percent of the clip' 'pass' '7.5 s of the song in a clip of 12.0 s (63%)' '')
        (& $ck 'song-first' 'The song is heard inside the first 3 seconds' 'pass' '0.0 s' '')
        (& $ck 'reaction-shown' 'The reaction shows while the song plays' 'pass' '' '')
        (& $ck 'first-frame' 'The first frame is not black and has a face' 'fail' 'no face found' 'The first frame has no face on it.')
        (& $ck 'loudness' 'Loudness' 'pass' '-14.2 LUFS' '')
        (& $ck 'song-card' 'The song card shows the song''s title' 'not checked' '' 'no song title was established'))
    $note = { param($t, $f, $s) [pscustomobject]@{ when = '2026-11-20 12:00:00'; by = 'you'; text = $t; frame = $f; seconds = $s } }
    $rec = [pscustomobject]@{ v = 1; rev = 1; made = '2026-11-20 11:00:00'; how = 'new'; fps = 30; stage = 'built'; stageWhen = '2026-11-20 11:00:00'; stageBy = 'the app'; stageWhy = 'made up'; versions = @(); built = @(); numbers = [pscustomobject]@{ likes = $null }
        timelines = @([pscustomobject]@{ name = 'Let me love v1'; version = 1; notes = @((& $note '[Resolve v1, frame 90, 3.0 s] Fix this cut' 90 3.0), (& $note '[Resolve v1, frame 285, 9.5 s] Louder here' 285 9.5), (& $note '[Resolve v1, frame 2970, 99.0 s] far away' 2970 99.0)) }) }
    $e1 = [pscustomobject]@{ clip = $rich; title = 'Let me love U better'
        moment = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 587.0; end = 595.5; seconds = 8.5; by = 'measured'; opens = 'hook line'; line = 'let me love u better'; part = 'hook' }; pieces = @(); songSeconds = 7.5; songShare = 0.63; length = 12 }
        map_mix = [pscustomobject]@{ s0 = 0; e = 13; T0 = 0; cuts = @([pscustomobject]@{ from = 7; to = 8 }) }
        check_mix = [pscustomobject]@{ result = 'needs a look'; checks = $checks }; record = $rec }
    $e2 = [pscustomobject]@{ clip = $thin; title = ''; record = [pscustomobject]@{ v = 1; rev = 1; fps = 30; stage = 'built'; stageWhen = 'x'; stageBy = 'read from disk'; stageWhy = 'made up'; versions = @(); built = @() } }
    $mf = Join-Path $hl 'clips.json'; [IO.File]::WriteAllText($mf, (ConvertTo-Json -InputObject @($e1, $e2) -Depth 12), (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Recs = $Recs; Hl = $hl; Formatted = $fm; MetaFile = $mf; RichFile = (Join-Path $fm "$rich mix 9x16.mp4"); ThinFile = (Join-Path $fm "$thin mix 9x16.mp4") }
}

# ---------- the small pure functions ----------
Check 'the timecode counts frames of the clip''s own rate: 30 and 60 fps (and 25, 29.97), and says "--" for a frame it cannot know' {
    Equal (Format-PreviewTimecode (368 / 30.0) 30) '00:00:12:08'
    Equal (Format-PreviewTimecode 0 30) '00:00:00:00'
    Equal (Format-PreviewTimecode (1799 / 30.0) 30) '00:00:59:29'
    Equal (Format-PreviewTimecode 60 30) '00:01:00:00'
    Equal (Format-PreviewTimecode (3725 + 15 / 30.0) 30) '01:02:05:15'
    Equal (Format-PreviewTimecode 1.5 60) '00:00:01:30'
    Equal (Format-PreviewTimecode (119 / 60.0) 60) '00:00:01:59'
    Equal (Format-PreviewTimecode 60 60) '00:01:00:00'
    Equal (Format-PreviewTimecode (12 / 25.0) 25) '00:00:00:12'
    Equal (Format-PreviewTimecode 1.0 29.97) '00:00:00:29'
    Equal (Format-PreviewTimecode 7.4 0) '00:00:07:--'
    Equal (Format-PreviewTimecode -3 30) '00:00:00:00'
}
Check 'a click on the timeline is a time and a time is a place on it, held inside the clip, and the two agree' {
    Equal (ConvertTo-PreviewSeekTime 646 1292 12) 6; Equal (ConvertTo-PreviewSeekTime 0 1292 12) 0; Equal (ConvertTo-PreviewSeekTime 1292 1292 12) 12
    Equal (ConvertTo-PreviewSeekTime -40 1292 12) 0; Equal (ConvertTo-PreviewSeekTime 5000 1292 12) 12; Equal (ConvertTo-PreviewSeekTime 100 0 12) 0
    Equal (ConvertTo-PreviewX 3 1292 12) 323; Equal (ConvertTo-PreviewX 99 1292 12) 1292; Equal (ConvertTo-PreviewX -1 1292 12) 0
    foreach ($x in 0, 1, 17, 323, 646, 1000, 1292) { $t = ConvertTo-PreviewSeekTime $x 1292 53.4; if ([Math]::Abs((ConvertTo-PreviewX $t 1292 53.4) - $x) -gt 0.000001) { throw "x $x came back as $(ConvertTo-PreviewX $t 1292 53.4)" } }
    Equal (Format-PreviewLength 53) '0:53'; Equal (Format-PreviewLength 125.4) '2:05'; Equal (Format-PreviewLength 0.4) '0:00'
    Equal (Format-PreviewRecClock 587) '9:47'; Equal (Format-PreviewRecClock 482) '8:02'; Equal (Format-PreviewRecClock 3725) '1:02:05'
}
Check 'the opening page rule: Preview when there is a finished clip to preview, else Recordings (the old Home), and Clip-Home applies it when no page is asked for' {
    Equal (Get-OpeningPage 0) 'home'; Equal (Get-OpeningPage 1) 'preview'; Equal (Get-OpeningPage 6) 'preview'
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    if ($h -notmatch '\[string\]\$Page = '''',') { throw 'a window with no page asked for still opens on home' }
    if ($h -notmatch 'if \(-not \$Page\) \{ \$Page = ''home''; try \{ \$Page = Get-OpeningPage @\(Get-MadeClipFiles\)\.Count \}') { throw 'Clip-Home does not ask Get-OpeningPage with the count of finished clips' }
}
Check 'the ruler runs from 0 to the clip''s length, the timeline blocks sit where the spans say, and the waveform is gold under song and grey under talk (pure functions)' {
    $tk = @(Get-PreviewRulerTicks 53 1292); Equal $tk[0].Label '00:00'; Equal $tk[0].X 0; Equal $tk[-1].Label '00:53'; Equal $tk[-1].X 1292; Equal $tk[1].Label '00:10'
    $tk = @(Get-PreviewRulerTicks 12 1292); Equal $tk[0].Label '00:00'; Equal $tk[-1].Label '00:12'; Equal $tk[-1].X 1292
    $bl = @([pscustomobject]@{ Kind = 'song'; A = 0.0; B = 7.5; Label = 'SONG' }, [pscustomobject]@{ Kind = 'you'; A = 7.5; B = 12.0; Label = 'YOU' })
    $rc = @(Get-PreviewBlockRects $bl 12 1292); Equal $rc[0].X 0; Equal $rc[0].Width 808; Equal $rc[1].X 808; Equal $rc[1].Width 484; Equal ($rc[0].Width + $rc[1].Width) 1292
    $peaks = @(1..120 | ForEach-Object { 0.5 }); $bars = @(Get-PreviewWaveBars $peaks 12 1292 100 $bl 4.0)
    Equal $bars.Count 323; foreach ($b in $bars) { $mid = ($b.X + 2) / 1292 * 12; $want = $(if ($mid -lt 7.5) { 'song' } else { 'you' }); if ([Math]::Abs($mid - 7.5) -gt 0.05 -and $b.Kind -ne $want) { throw "the bar at $($b.X) is $($b.Kind), wanted $want" } }
    Equal $bars[0].H 50
    Equal @(Get-PreviewWaveBars @() 12 1292 100 $bl).Count 0
}

# ---------- the clips (needs ffmpeg to make two small ones) ----------
try {
    if (-not $pmHaveFf) { Skip 'the Preview model on made-up clips: the clips to preview, its numbers, a thin record (no ffmpeg on this machine)' }
    else {
        $env:CLIPSTUDIO_RECORDINGS = (Join-Path $pmDir 'recs'); $fx = New-PmFixture $env:CLIPSTUDIO_RECORDINGS
        $richFi = Get-Item -LiteralPath $fx.RichFile; $facts = Get-PreviewFacts $richFi; $model = Get-PreviewModel $richFi $facts $false
        $len = [double]$model.Length
        $files = @(Get-PreviewClipFiles)
    Check 'the clips to preview are the finished clips, newest first, and a clip he has watched goes after the ones he has not' {
        Equal $files.Count 2; Equal $files[0].File.Name (Split-Path $fx.RichFile -Leaf); Equal $files[0].Seen $false
        Equal @(Get-MadeClipFiles).Count 2
        [IO.File]::WriteAllText($pmSeen, ('{"' + $fx.RichFile.ToLower().Replace('\', '\\') + '": "' + $richFi.LastWriteTimeUtc.Ticks + '"}'))
        $f2 = @(Get-PreviewClipFiles); Equal $f2[0].File.Name (Split-Path $fx.ThinFile -Leaf); Equal $f2[1].Seen $true
        Equal (Get-UnseenMadeCount) 1
        [IO.File]::WriteAllText($pmSeen, '{}')
    }
    Check 'the record''s numbers are read as they are: title, where it sits in the recording, opening, song share, checks n of m, the length and picture rate measured off the file' {
        if ([Math]::Abs($len - 12.0) -gt 0.2) { throw "the length is $len" }
        Equal $model.Fps 30; Equal $model.Title 'Let me love U better'; Equal $model.RecClock '9:47'; Equal $model.Opening 'Opens on the hook line'; Equal $model.SongPct 63
        Equal $model.ChecksTotal 6; Equal $model.ChecksPassed 4; Equal $model.Checks[3].Name 'The first frame is not black and has a face'; Equal $model.Checks[3].Result 'fail'; Equal $model.Checks[5].Result 'not checked'
        Equal $model.Markers.Count 2; Equal $model.Markers[0].T 3; Equal $model.Markers[0].Text 'Fix this cut'; Equal $model.Markers[1].T 9.5; Equal $model.Markers[1].Text 'Louder here'
        Equal $model.Blocks.Count 2
        Equal $model.Blocks[0].Kind 'song'; if ([Math]::Abs($model.Blocks[0].A) -gt 0.01 -or [Math]::Abs($model.Blocks[0].B - 7.5) -gt 0.01) { throw "song block $($model.Blocks[0].A) to $($model.Blocks[0].B)" }
        Equal $model.Blocks[1].Kind 'you'; if ([Math]::Abs($model.Blocks[1].A - 7.5) -gt 0.01 -or [Math]::Abs($model.Blocks[1].B - 12.0) -gt 0.01) { throw "talk block $($model.Blocks[1].A) to $($model.Blocks[1].B)" }
        Equal $model.Blocks[0].Label 'SONG, HOOK'; Equal $model.Blocks[1].Label 'YOU'      # a comma between the parts, not a middle dot (engine list item 7)
        Equal $model.Blocks[0].Part 'hook'; Equal $model.Blocks[1].Part ''      # the song part alone, as the record names it, for a page to word itself
        $rc = @(Get-PreviewBlockRects $model.Blocks $len 1292); Equal $rc[0].Part 'hook'; Equal $rc[1].Part ''
        Equal ([string](Get-PreviewBlockRects @([pscustomobject]@{ Kind = 'song'; A = 0.0; B = 1.0; Label = 'SONG' }) 2.0 100)[0].Part) ''      # a block from elsewhere with no Part gives an empty one
        foreach ($b in @($model.Blocks)) { if (([string]$b.Label).Contains($pmDot)) { throw "a label carries a middle dot: $($b.Label)" } }
    }
    Check 'a thin record (no headline, no moment, no checks, no notes) gives a thin model: nothing in it is made up, and it says what is missing' {
        $tm = Get-PreviewModel (Get-Item -LiteralPath $fx.ThinFile) (Get-PreviewFacts (Get-Item -LiteralPath $fx.ThinFile)) $false
        Equal $tm.Title ''; Equal $tm.RecClock ''; Equal $tm.Opening ''; Equal $tm.SongPct $null; Equal $tm.ChecksTotal 0; Equal @($tm.Blocks).Count 0; Equal @($tm.Markers).Count 0
        if ([Math]::Abs([double]$tm.Length - 12.0) -gt 0.2) { throw 'its length is measured from the file, so it is there' }
        $said = @($tm.Missing) -join ' | '
        foreach ($w in 'no headline', 'no moment', 'no checks', 'no Resolve markers') { if ($said -notmatch $w) { throw "the missing list does not say '$w': $said" } }
    }
    Check 'M27 (f): two waveform reads of one clip at once (two threads of one process, as the server''s workers are) each get the whole waveform, leave one whole cache file, and leave no sound or temp file behind' {
        $key = Get-PreviewKey $richFi 'peaks'; $cd = Get-PreviewCacheDir; $cf = Join-Path $cd "peaks-$key.txt"
        if ([IO.File]::Exists($cf)) { [IO.File]::Delete($cf) }      # this made-up clip's own cache entry, so both reads make it
        $st = [hashtable]::Synchronized(@{ Ready = 0 }); $go = New-Object Threading.ManualResetEvent($false)
        $text = 'param($root, $file, $st, $go) $ErrorActionPreference = ''Stop''; . (Join-Path $root ''Common.ps1''); . (Join-Path $root ''Preview-Model.ps1''); $script:m27Err = @(); function Add-SilentError { param($e) $script:m27Err += [string]$e }; $st.Ready++; [void]$go.WaitOne(60000); $p = Get-PreviewPeaks (Get-Item -LiteralPath $file); if ($null -eq $p) { ''null|'' + ($script:m27Err -join '';'') } else { [string]@($p).Count + ''|'' + ($script:m27Err -join '';'') }'
        $turns = @(1..2 | ForEach-Object { $p = [PowerShell]::Create(); [void]$p.AddScript($text).AddArgument($root).AddArgument($fx.RichFile).AddArgument($st).AddArgument($go); [pscustomobject]@{ P = $p; H = $p.BeginInvoke() } })
        $until = (Get-Date).AddSeconds(60); while ($st.Ready -lt 2 -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 50 }
        [void]$go.Set()
        $said = @($turns | ForEach-Object { $o = $_.P.EndInvoke($_.H); $_.P.Dispose(); [string](@($o)[-1]) })
        $counts = @(); foreach ($s in $said) { $n, $err = $s -split '\|', 2; if ($n -eq 'null' -or [int]$n -lt 50) { throw "a read gave $n values ($s)" }; if ($err) { throw "a read logged: $err" }; $counts += $n }
        Equal $counts[0] $counts[1]
        if (-not [IO.File]::Exists($cf)) { throw 'no cache file was left' }
        $cached = @(([IO.File]::ReadAllText($cf) -split ' ') | Where-Object { $_ }); Equal $cached.Count $counts[0]
        $left = @(Get-ChildItem -LiteralPath $cd -File | Where-Object { $_.Name -like "raw-$key-*" -or $_.Name -like "peaks-$key.txt.*" } | ForEach-Object { $_.Name })
        if ($left.Count) { throw "left behind: $($left -join ', ')" }
    }
    }
} finally {
    foreach ($n in $pmOld.Keys) { [Environment]::SetEnvironmentVariable($n, $pmOld[$n]) }
    $script:SeenFile = $pmOldSeen
}
Check 'the model file is plain ASCII, draws nothing, calls no AI, starts no job and writes no record' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Preview-Model.ps1'))
    if ($t -match 'Windows\.Controls|Windows\.Media|PresentationFramework|System\.Drawing') { throw 'Preview-Model.ps1 draws or loads WPF' }
    if ($t -match 'Start-Process|Run-Hidden|Invoke-Claude|claude\.exe|Invoke-WebRequest|Invoke-RestMethod|Update-ClipMeta|Edit-ClipRecord|Add-MissingClipRecords') { throw 'Preview-Model.ps1 calls an AI, starts a job or writes a record' }
    if ($t -match '[^\x00-\x7F]') { throw 'Preview-Model.ps1 is not ASCII' }
}
if (Test-Path $pmDir) { Remove-Item $pmDir -Recurse -Force -ErrorAction SilentlyContinue }

if ($pmAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
