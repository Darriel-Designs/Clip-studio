# AI free hand: Claude Opus edits one found moment with no template at all. It writes its own ffmpeg commands,
# the way it would if you handed the video to the Claude app, so it can do things the app has no button for
# (freeze frames, speed ramps, slow motion, its own text and layouts).
#   1. A work folder gets the source clip, what is said (with times), frames to look at, your fonts and sounds.
#   2. Opus writes the edit as a list of ffmpeg commands. This script runs them. ONLY ffmpeg is ever run, inside
#      that folder, and a command that names a file outside it is refused.
#   3. If a command fails, Opus sees the error and fixes its edit. When it works, Opus looks at frames of its
#      own result and either approves it or does one more pass.
#   4. The clip lands in the Library, under Finished, as "AI free hand". The commands it used are kept in Feedback\free-hand,
#      so anything it invents that works can be turned into a proper tool.
# The app's own tools (editor, chat, markers) cannot change a free-hand clip, because it was not made from settings.
# Needs the Claude login (Settings tab). Slower and heavier on your Claude usage than the AI's cut.
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Path, [double]$PeakOffset = -1, [string]$ResultFile, [switch]$Quiet,
      [string]$StopFile = '')      # Cancel: when this file appears the free cut stops (Claude and its ffmpeg end too), says so in the result and exits 3 (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1'); . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1'); . (Join-Path $PSScriptRoot 'Check-Clip.ps1')      # the check every finished clip gets
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file, the sounds folder and the font files
Start-ClipStopWatch $StopFile
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [free hand] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Finish([bool]$ok, [string]$summary, [string]$file = '') {
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $ok; summary = $summary; file = $file })), $utf8) } catch { Add-SilentError $_ } }
    if (-not $Quiet) { $summary }
    Remove-ClipJobFile
    exit $(if ($ok) { 0 } else { 1 })
}
function Stop-FreeCutIfAsked {
    if (-not (Test-ClipStop)) { return }
    $said = Get-ClipCancelledSaid 'AI free hand'; Write-Log "$([IO.Path]::GetFileName($Path)): $said"
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $false; summary = $said; file = ''; cancelled = $true })), $utf8) } catch { Add-SilentError $_ } }
    if (-not $Quiet) { $said }
    Remove-ClipJobFile; exit $script:ClipCancelledCode      # the finally below removes the work folder
}
$work = $null
try {
    $found = Get-Item -LiteralPath $Path; $base = $found.BaseName
    Set-ClipJobFile 'starting' 0 "AI free hand on $($found.Name)." 'freecut' $found.FullName
    $srcDir = if ((Split-Path $found.DirectoryName -Leaf) -eq 'AI cuts') { Split-Path $found.DirectoryName } else { $found.DirectoryName }
    $aiDir = Join-Path $srcDir 'AI cuts'; $outDir = Join-Path $aiDir 'Formatted'; New-Item -ItemType Directory -Force $outDir | Out-Null
    $settings = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json
    $tag = ([string]$settings.ratio) -replace ':', 'x'; if (-not $tag) { $tag = '9x16' }
    $outFile = Join-Path $outDir "$base alt $tag.mp4"
    if (-not (Test-ClipFileFree $outFile)) { Finish $false 'The free-hand clip of this moment is open somewhere (the player or CapCut). Close it and try again.' }
    $cli = $null; try { $st = Get-ClaudeCliStatus; if ($st.LoggedIn) { $cli = $st.Exe } } catch { Add-SilentError $_ }
    if (-not $cli) { Finish $false 'AI free hand needs the Claude login. Sign in on the Settings tab first.' }
    function Read-From([string]$dir) { $f = Join-Path $dir 'clips.json'; if (Test-Path $f) { try { return @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }; return @() }
    $srcMeta = Read-From $srcDir | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    function S([string]$k) { if ($srcMeta -and $srcMeta.PSObject.Properties[$k]) { return $srcMeta.$k }; return $null }

    # ---------- 1. the work folder ----------
    $ffmpeg = Get-ClipFfmpeg; $probe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
    $work = Join-Path (Get-ClipTempDir) ("clip-free-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $work | Out-Null
    $srcCopy = Join-Path $work 'source.mp4'
    try { New-Item -ItemType HardLink -Path $srcCopy -Target $found.FullName -ErrorAction Stop | Out-Null } catch { Copy-Item -LiteralPath $found.FullName -Destination $srcCopy -Force }
    function Probe([string]$file, [string]$entries, [string]$stream = '') { $a = @('-v', 'error'); if ($stream) { $a += @('-select_streams', $stream) }; $a += @('-show_entries', $entries, '-of', 'csv=p=0', $file); return ((& $probe @a | Select-Object -First 1) -as [string]) }
    $dur = 0.0; try { $dur = [double]::Parse((Probe $srcCopy 'format=duration'), $inv) } catch { Add-SilentError $_ }
    if ($dur -lt 6) { Finish $false 'This found clip is too short to cut.' }
    $vid = Probe $srcCopy 'stream=width,height,r_frame_rate' 'v:0'
    $tracks = Get-AudioTrackCount $srcCopy
    $payoff = if ($PeakOffset -ge 0) { $PeakOffset } elseif ($null -ne (S 'payoff')) { [double](S 'payoff') } else { [Math]::Min(30.0, $dur / 2) }
    $segs = @(); try { if (Test-CaptionSupport) { $segs = @(Get-SpeechSegments $srcCopy 0 ([int][Math]::Ceiling($dur))) } } catch { Add-SilentError $_ }
    $lines = if ($segs) { ($segs | ForEach-Object { '[{0,5:0.0}-{1,5:0.0}] {2}' -f $_.Start, $_.End, $_.Text }) -join "`n" } else { '(no speech found)' }
    if ($segs) {      # the same lines as a subtitle file, ready to burn in
        $k = 0; $srt = foreach ($sg in $segs) { $k++; $a = [TimeSpan]::FromSeconds([double]$sg.Start); $b = [TimeSpan]::FromSeconds([double]$sg.End); "$k`n$($a.ToString('hh\:mm\:ss\,fff')) --> $($b.ToString('hh\:mm\:ss\,fff'))`n$([string]$sg.Text)`n" }
        [IO.File]::WriteAllText((Join-Path $work 'captions.srt'), ($srt -join "`n"), $utf8)
    }
    $fontDir = Join-Path (Join-Path $PSScriptRoot 'tools') 'fonts'; $soundDir = Get-ClipSoundsDir
    New-Item -ItemType Directory -Force (Join-Path $work 'fonts'), (Join-Path $work 'sounds') | Out-Null
    $fonts = @(Get-ChildItem $fontDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(otf|ttf)$' }); foreach ($f in $fonts) { Copy-Item $f.FullName (Join-Path $work 'fonts') -Force }
    # the three system faces it may use, under the same names on every machine (Get-ClipFontFile: a face this machine has not got is left out and said)
    # (P1's Get-ClipFontFile, when loaded, takes -Fallback: a face this machine lacks is stood in for by one it has, under the same name, and said)
    $fb = @{}; $ff = Get-Command Get-ClipFontFile -ErrorAction SilentlyContinue; if ($ff -and $ff.Parameters.ContainsKey('Fallback')) { $fb = @{ Fallback = $true } }
    $noFace = @(); foreach ($wf in 'arialbd', 'impact', 'seguisb') { $p = Get-ClipFontFile $wf @fb; if ($p) { Copy-Item -LiteralPath $p (Join-Path (Join-Path $work 'fonts') "$wf.ttf") -Force } else { $noFace += $wf }
        if (Get-Command Get-ClipFontFileSaid -ErrorAction SilentlyContinue) { $said = [string](Get-ClipFontFileSaid $wf); if ($said) { Write-Log "$base : $said" } } }
    if ($noFace) { Write-Log "$base : not available on this machine: the font file(s) $(($noFace | ForEach-Object { "$_.ttf" }) -join ', '), so the free cut cannot use them" }
    $sounds = @(Get-ChildItem $soundDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(mp3|wav|m4a|ogg)$' }); foreach ($f in $sounds) { Copy-Item $f.FullName (Join-Path $work 'sounds') -Force }
    $step = $dur / 12.0
    function New-Sheet([string]$video, [string]$name, [double]$length) { $st = $length / 12.0; [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', ($st / 2).ToString('0.###', $inv), '-i', $video, '-vf', "fps=$((12.0 / $length).ToString('0.####', $inv)),scale=-2:300,tile=4x3", '-frames:v', '1', '-update', '1', '-q:v', '4', (Join-Path $work $name)) 'Normal'); return (Test-Path (Join-Path $work $name)) }
    [void](New-Sheet $srcCopy 'frames.jpg' $dur)
    $cam = $settings.cam

    $system = @"
You are a video editor with a free hand. You are given one moment from a game stream and you make the best short vertical clip (TikTok, Shorts, Reels) you can from it, by your own judgement. There is no template. Decide what the clip is about, then build it however serves that: your own cut, your own layout, your own text, your own effects. A viewer who has never seen this streamer should understand it, feel something, and watch to the end. Make the version you would be proud to post, not a safe average one. Restraint is a creative choice too: every effect must earn its place.

How you work: you write the edit as a list of ffmpeg commands and they are run for you, in order, in a folder that holds your files. ffmpeg is the only program available. You cannot play video; you look at frames.

The folder:
- source.mp4: the moment, as recorded. The wide stream picture.
- frames.jpg: twelve frames spread evenly through source.mp4, read left to right, top to bottom. Read it before you plan.
- captions.srt: what is said, with times on the source clock (when there is speech).
- fonts/: font files you may use with drawtext (fontfile=fonts/NAME) or subtitles (fontsdir=fonts).
- sounds/: the streamer's own sound effects, if any.

Rules for the commands:
- Each step is the argument list for one ffmpeg run, one argument per list item, exactly as ffmpeg should receive it. No shell: no quotes around arguments, no pipes, no variables. Do not include the word ffmpeg. "-hide_banner -y -nostdin" is added for you.
- Use only relative file names in this folder (source.mp4, fonts/..., sounds/..., and files your earlier steps made). Never an absolute path, a drive letter, ".." or an address of any kind. Use ordinary editing options and filters only: a step with an option or filter that is not on the allowed list is refused, and you are told which one.
- Intermediate files are fine (part1.mp4, held.png). The last step must write final.mp4.
- final.mp4 must be 1080x1920, 30 or 60 frames a second, H.264 video (libx264 -preset veryfast -crf 19 -pix_fmt yuv420p$(if (Test-ClipIsWindows) { ', or h264_nvenc' })) with AAC audio, and normally 10 to 45 seconds. Sound and picture must stay in sync: whatever you do to the video's timing, do the same to the audio.
- Inside a filter, a file name must not contain a colon or a backslash, which is another reason to keep names simple and relative. You cannot create text files, so on-screen text goes straight into drawtext: keep it simple, escape : % and \ in it, and avoid apostrophes and commas in on-screen text altogether (reword instead).
- Captions: burning captions.srt uses the source clock, so burn them onto the source timing BEFORE you trim or cut, or write the lines yourself with drawtext and enable='between(t,a,b)'. Keep captions and headline inside the middle of the frame: the top 10 percent and bottom 20 percent of a phone screen are covered by the app's buttons.
- Keep the number of steps small (usually 1 to 6). Long filter graphs are fine.

What good looks like:
- Find the story first: set-up, turn, payoff, reaction. Cut everything else. Start where the story starts and end on the strongest beat.
- The streamer's face is the human hook; the game is the action. You know where the camera sits in the wide picture (given in the request), so you can crop it out and place it anywhere, at any size, or leave it out when the game is the point.
- Text on screen at the start that makes someone want to see what happens, without giving the outcome away.
- Emphasis where it counts: a punch-in, a freeze on the key frame, slow motion into the moment, a beat of silence. One or two that land beat many that do not.

Also return:
- headline: the opening text you put on screen (or would use as the post caption).
- note: two or three plain sentences for the streamer: what the clip is about and the main choices you made.
- wishes: things you still could not do with ffmpeg alone and these files (a sound you do not have, footage from before the clip, the camera recorded separately). One sentence each. Empty if none.
"@
    $house = ''; try { $house = Get-HouseRulesText } catch { Add-SilentError $_ }
    if ($house) { $system += "`n" + $house + "`nThese are the streamer's standing preferences. Follow them unless doing so would clearly make this clip worse.`n" }
    $request = "source.mp4: $vid (width,height,frame rate), $($dur.ToString('0.0', $inv)) seconds, $tracks audio track(s)$(if ($tracks -ge 3) { ': track 1 = everything mixed, track 2 = the streamer''s mic, track 3 = the game. Use track 1 (0:a:0) unless you want them apart' }).`nThe twelve frames in frames.jpg are at about seconds $((0..11 | ForEach-Object { ($_ * $step + $step / 2).ToString('0', $inv) }) -join ', ').`nWhere the streamer's camera sits in the wide picture: $(if ($cam) { "x=$($cam.x), y=$($cam.y), width=$($cam.w), height=$($cam.h) (pixels in source.mp4). It is the streamer cut out over the game with a green screen, so around their body you see the game." } else { 'not recorded; look at the frames' })`nThe tool's guess for the payoff: second $($payoff.ToString('0.0', $inv)).`nHeadline the tool wrote (yours to replace): $([string](S 'title'))`nWhy the moment was picked: $([string]$(if (S 'why') { S 'why' } else { S 'reason' }))`nThe streamer's note on the story: $([string](S 'story'))`nFonts in fonts/: $(((Get-ChildItem (Join-Path $work 'fonts') -File | ForEach-Object Name) -join ', '))`nSounds in sounds/: $(if ($sounds) { ($sounds | ForEach-Object Name) -join ', ' } else { 'none yet' })`n`nWhat is said in source.mp4 (seconds):`n$lines"
    [IO.File]::WriteAllText((Join-Path $work 'brief.md'), $system, $utf8)
    $schema = @{ type = 'object'; additionalProperties = $false; required = @('approve', 'steps', 'headline', 'note', 'wishes')
        properties = @{ approve = @{ type = 'boolean' }
            steps = @{ type = 'array'; items = @{ type = 'object'; additionalProperties = $false; required = @('what', 'args'); properties = @{ what = @{ type = 'string' }; args = @{ type = 'array'; items = @{ type = 'string' } } } } }
            headline = @{ type = 'string' }; note = @{ type = 'string' }; wishes = @{ type = 'array'; items = @{ type = 'string' } } } }
    $common = @('--output-format', 'json', '--json-schema', ($schema | ConvertTo-Json -Depth 20 -Compress), '--system-prompt-file', (Join-Path $work 'brief.md'), '--tools', 'Read', '--allowedTools', 'Read', '--no-session-persistence')
    function Ask-Editor([string]$requestText, [string]$prompt) {
        [IO.File]::WriteAllText((Join-Path $work 'request.md'), $requestText, $utf8)
        $r = Invoke-ClaudeCli $cli (@('-p', $prompt, '--model', 'opus') + $common) $work 600
        $j = $null; try { $j = $r.Out | ConvertFrom-Json } catch { Add-SilentError $_ }
        if (-not $j -or $j.is_error) { Write-Log "$base : Claude did not answer ($(([string]$r.Err).Trim()))"; return $null }
        if ($j.structured_output) { return $j.structured_output }
        try { return ((([string]$j.result).Trim() -replace '^```(json)?\s*', '' -replace '\s*```$', '') | ConvertFrom-Json) } catch { return $null }
    }
    # Runs one plan. Only ffmpeg, only inside the work folder. Returns $null when final.mp4 came out right, else what went wrong.
    function Run-Steps($plan) {
        Remove-Item (Join-Path $work 'final.mp4') -Force -ErrorAction SilentlyContinue
        $steps = @($plan.steps | ForEach-Object { $_ } | Where-Object { $_ }); if (-not $steps) { return 'The edit had no steps.' }
        if ($steps.Count -gt 12) { return 'The edit had more than 12 steps. Use fewer, longer commands.' }
        $n = 0
        foreach ($s in $steps) { $n++
            $a = @($s.args | ForEach-Object { [string]$_ }); if ($a.Count -and $a[0] -match '^(ffmpeg|ffmpeg\.exe)$') { $a = @($a | Select-Object -Skip 1) }
            $why = Test-FfmpegStepSafe $a; if ($why) { return "Step $n was refused: $why. Use only ordinary editing options and plain file names in the folder." }
            $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $ffmpeg; $psi.WorkingDirectory = $work
            $psi.Arguments = ((@('-hide_banner', '-y', '-nostdin') + $a) | ForEach-Object { if ($_ -match '[\s"]' -or $_ -eq '') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
            $p = [Diagnostics.Process]::Start($psi); try { $p.PriorityClass = 'BelowNormal' } catch { Add-SilentError $_ }
            $errTask = $p.StandardError.ReadToEndAsync()
            $waited = 0; while (-not $p.WaitForExit(500)) { $waited += 500; if (Test-ClipStop) { try { $p.Kill() } catch { Add-SilentError $_ }; Stop-FreeCutIfAsked }; if ($waited -ge 600000) { break } }
            if (-not $p.HasExited) { try { $p.Kill() } catch { Add-SilentError $_ }; return "Step $n ($([string]$s.what)) ran for more than 10 minutes and was stopped. Make it lighter." }
            [void]$errTask.Wait(5000); $err = [string]$errTask.Result
            if ($p.ExitCode -ne 0) { $tail = ($err -split "`r?`n" | Where-Object { $_ -and $_ -notmatch '^\s*(frame=|size=|\[libx264|\[aac)' } | Select-Object -Last 14) -join "`n"; return "Step $n ($([string]$s.what)) failed. ffmpeg said:`n$tail" }
        }
        $fin = Join-Path $work 'final.mp4'; if (-not (Test-Path $fin)) { return 'Every step ran, but none of them wrote final.mp4.' }
        $wh = Probe $fin 'stream=width,height' 'v:0'; $fd = 0.0; try { $fd = [double]::Parse((Probe $fin 'format=duration'), $inv) } catch { Add-SilentError $_ }
        $ac = Probe $fin 'stream=codec_name' 'a:0'
        if ($wh -ne '1080,1920') { return "final.mp4 is $wh, but it must be 1080,1920 (width,height)." }
        if ($fd -lt 5 -or $fd -gt 90) { return "final.mp4 is $($fd.ToString('0.0', $inv)) seconds long. It should normally be 10 to 45, and must be between 5 and 90." }
        if (-not $ac) { return 'final.mp4 has no sound. Keep the audio.' }
        return $null
    }

    # ---------- 2 and 3. write the edit, run it, fix it, then look at it once ----------
    Stop-FreeCutIfAsked; Set-ClipJobFile 'planning' 10 "Claude is writing the edit of $($found.Name)."
    $plan = Ask-Editor $request 'Read request.md and frames.jpg in the current folder with the Read tool, then write your edit, following your instructions. Set approve to false.'
    Stop-FreeCutIfAsked
    if (-not $plan) { Finish $false 'Claude did not come back with an edit. Nothing was made. Try again in a minute.' }
    Set-ClipJobFile 'making' 40 "Running the AI's edit of $($found.Name)."
    $problem = Run-Steps $plan; $tries = 1
    while ($problem -and $tries -lt 3) {
        Stop-FreeCutIfAsked; $tries++; Write-Log "$base : attempt $($tries - 1) did not work ($(($problem -split "`n")[0])); asking for a fix"
        $fix = Ask-Editor ($request + "`n`n---`nYour last edit was:`n" + ($plan | ConvertTo-Json -Depth 8) + "`n`nIt did not work:`n$problem`n`nGive the complete edit again with that fixed. If one idea keeps failing, do it a simpler way.") 'Read request.md in the current folder with the Read tool (frames.jpg is still there if you need it), then give the complete corrected edit. Set approve to false.'
        if (-not $fix) { break }
        $plan = $fix; $problem = Run-Steps $plan
    }
    Stop-FreeCutIfAsked
    if ($problem) { Write-Log "FAILED: free hand for $base - $(($problem -split "`n")[0])"; Finish $false "The AI's free-hand edit did not run after $tries tries, so nothing was made. Last problem: $(($problem -split "`n")[0])" }
    $good = Join-Path $work 'good.mp4'; Copy-Item (Join-Path $work 'final.mp4') $good -Force; $goodPlan = $plan; $passes = 1
    $gd = [double]::Parse((Probe $good 'format=duration'), $inv)
    if (New-Sheet $good 'result.jpg' $gd) {
        $rev = Ask-Editor ($request + "`n`n---`nYour edit ran. It made a clip $($gd.ToString('0.0', $inv)) seconds long. result.jpg shows twelve frames spread evenly through it, at about seconds $((0..11 | ForEach-Object { ($_ * $gd / 12 + $gd / 24).ToString('0', $inv) }) -join ', ') of the finished clip.`nYour edit was:`n" + ($plan | ConvertTo-Json -Depth 8) + "`n`nLook at result.jpg as a viewer would. Is the streamer or the action framed properly? Is the text readable, inside the frame, and not covering a face? Did a crop land on the wrong part of the picture? If it is good, set approve to true and repeat your edit unchanged. If something is wrong, set approve to false and give the complete improved edit.") 'Read request.md and result.jpg in the current folder with the Read tool, then answer as instructed.'
        if ($rev -and -not $rev.approve -and $rev.steps) {
            $p2 = Run-Steps $rev
            if (-not $p2) { Copy-Item (Join-Path $work 'final.mp4') $good -Force; $goodPlan = $rev; $passes = 2 } else { Write-Log "$base : the second pass did not run ($(($p2 -split "`n")[0])); keeping the first" }
        } elseif ($rev -and $rev.approve) { $goodPlan | Add-Member -NotePropertyName note -NotePropertyValue ([string]$rev.note) -Force }
    }

    # ---------- 4. hand it over ----------
    # The AI's render is finished the way the clip maker finishes its own (Complete-MadeClip in Common.ps1): levelled to
    # -14 LUFS on a side file, put in place only when it is good, then checked. Its notes are written first, through
    # Update-ClipMeta like everyone else's, so the check has a clip to write its result to.
    Stop-FreeCutIfAsked; Set-ClipJobFile 'finishing' 90 "Putting the free-hand clip of $($found.Name) in place."
    $metaFile = Join-Path $aiDir 'clips.json'; $had = Read-From $aiDir | Where-Object { $_.clip -eq $base } | Select-Object -First 1
    $noteNow = ([string]$goodPlan.note).Trim(); $headNow = ([string]$goodPlan.headline).Trim()
    $vals = @{ freeNote = $noteNow; freeHeadline = $headNow; freeWishes = @($goodPlan.wishes | ForEach-Object { $_ } | Where-Object { ([string]$_).Trim() } | ForEach-Object { ([string]$_).Trim() }); freeMade = (Get-Date -Format 'yyyy-MM-dd HH:mm'); freeSteps = @($goodPlan.steps | ForEach-Object { [string]$_.what }) }
    if ((-not $had -or -not $had.PSObject.Properties['title'] -or -not $had.title) -and $headNow) { $vals['title'] = $headNow }
    Update-ClipMeta $metaFile $base $vals
    $side = Get-RenderTempPath $outFile; Copy-Item $good $side -Force
    $fin = Complete-MadeClip $side $outFile $metaFile $base 'alt'      # what the AI drew on the picture is not known to the app, so the checks that need it say "not checked"
    if (-not $fin.Ok) { Write-Log "FAILED: free hand for $base - the clip could not be put in place (it may be open in another window)"; Finish $false 'The AI made its clip, but it could not be put in place. Close the clip if it is open somewhere and try again.' }
    Write-Log "$(Split-Path $outFile -Leaf): $($fin.Level)"
    if ($fin.Check) { Write-Log "$(Split-Path $outFile -Leaf): CHECK: $($fin.Check.said)" } else { Write-Log "$(Split-Path $outFile -Leaf): the check could not be run, so this clip is NOT passed as clean" }
    (Get-Item $outFile).LastWriteTime = Get-Date
    $len = [double]::Parse((Probe $outFile 'format=duration'), $inv)
    $note = ([string]$goodPlan.note).Trim(); $headline = ([string]$goodPlan.headline).Trim()
    $wishes = @($goodPlan.wishes | ForEach-Object { $_ } | Where-Object { ([string]$_).Trim() } | ForEach-Object { ([string]$_).Trim() })
    $keepDir = Join-Path $script:FeedbackDir 'free-hand'; New-Item -ItemType Directory -Force $keepDir | Out-Null
    $recipe = Join-Path $keepDir ("$base $(Get-Date -Format 'yyyy-MM-dd HH-mm').json")
    [IO.File]::WriteAllText($recipe, (ConvertTo-Json ([ordered]@{ clip = $base; made = (Get-Date -Format 'yyyy-MM-dd HH:mm'); seconds = $len; tries = $tries; passes = $passes; headline = $headline; note = $note; wishes = @($wishes); steps = @($goodPlan.steps) }) -Depth 8), $utf8)
    try { [void](Add-AppIdea ("AI free hand made '$headline' with its own commands ($(@($goodPlan.steps).Count) steps: $((@($goodPlan.steps | ForEach-Object { [string]$_.what }) -join '; '))). Recipe kept in Feedback\free-hand\$([IO.Path]::GetFileName($recipe)).$(if ($wishes) { ' It still wanted: ' + ($wishes -join ' ') })") 'AI free hand') } catch { Add-SilentError $_ }
    Write-Log "$base : free-hand clip made, $($len.ToString('0.0', $inv)) s, $tries tr$(if ($tries -eq 1) { 'y' } else { 'ies' }), $passes pass(es). $note"
    Finish $true "AI free hand made a $($len.ToString('0', $inv)) second clip. $note$(if ($fin.NeedsLook) { ' It needs a look before posting: the reasons are on its card in the Library, under Finished.' })" $outFile
} catch {
    Stop-FreeCutIfAsked
    Write-Log "FAILED free hand for $([IO.Path]::GetFileName($Path)): $($_.Exception.Message)"
    Finish $false "AI free hand did not work: $($_.Exception.Message)"
} finally {
    if ($work -and (Test-Path $work)) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}
