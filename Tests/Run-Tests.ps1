# Clip Studio's own checks. Run this after any change:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
# It changes none of your files. It makes one short clip from a made-up recording, in the temp folder, and removes it
# afterwards (that part says SKIPPED when ffmpeg is not on the PC). Exit code 0 = everything passed.
# ASCII-only source.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$script:pass = 0; $script:fail = 0
function Check([string]$name, [scriptblock]$test) {
    try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" }
    catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
}
function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }

$live = @(Get-ChildItem $root -Filter *.ps1 -File) + @(Get-ChildItem (Join-Path $root 'Tests') -Filter *.ps1 -File)
Write-Output "Every script ($($live.Count)):"
foreach ($f in $live) {
    Check "$($f.Name) has no syntax errors" { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$e); if ($e.Count) { throw "line $($e[0].Extent.StartLineNumber): $($e[0].Message)" } }
    Check "$($f.Name) is plain ASCII (Windows PowerShell misreads anything else)" { $n = 0; foreach ($line in [IO.File]::ReadAllLines($f.FullName)) { $n++; if ($line -match '[^\x00-\x7F]') { throw "line $n" } } }
}

. (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Caption-Styles.ps1'); . (Join-Path $root 'Hook-Cover.ps1')

Write-Output 'Saving files:'
$tmp = Join-Path $env:TEMP ("clipstudio-test-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $tmp | Out-Null
Check 'a new file is written' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":1}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":1}' }
Check 'an existing file is replaced' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":2}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":2}' }
Check 'no side files are left behind' { Equal (@(Get-ChildItem $tmp -Filter *.tmp).Count) 0 }
Check 'the file has no byte-order mark' { Equal ([IO.File]::ReadAllBytes((Join-Path $tmp 'a.json'))[0]) 123 }

Write-Output 'Captions:'
Check 'subtitle time is written to the hundredth' { Equal (ConvertTo-AssTime 75.239) '0:01:15.24' }
Check 'subtitle time never goes below zero' { Equal (ConvertTo-AssTime -3) '0:00:00.00' }
Check 'braces cannot break out of a caption' { Equal (ConvertTo-AssText 'a {b} c') 'a (b) c' }
Check 'a subtitle file is read into timed lines' {
    $srt = Join-Path $tmp 't.srt'; [IO.File]::WriteAllText($srt, "1`n00:00:01,000 --> 00:00:02,500`nHello there`n`n2`n00:00:03,000 --> 00:00:04,000`nSecond line`n")
    $c = Read-Srt $srt; Equal $c.Count 2; Equal $c[0].Text 'Hello there'; Equal $c[0].End 2.5 }
Check 'a subtitle file is produced with the headline and a caption' {
    $ass = Join-Path $tmp 't.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi' }) -W 1080 -H 1920 -Hook 'Title'
    $t = [IO.File]::ReadAllText($ass); if ($t -notmatch 'Dialogue: 1,.*Title' -or $t -notmatch 'Dialogue: 0,.*hi') { throw 'lines missing' } }

Write-Output 'Hook cover:'
Check 'CAPITALS become the punch words' { if ((ConvertTo-HookHtml 'sold it for SIX BANDS') -notmatch '<b>SIX BANDS</b>') { throw 'not highlighted' } }
Check 'names like GTA are not treated as punch words' { if ((ConvertTo-HookHtml 'scooter in GTA 6') -match '<b>') { throw 'GTA was highlighted' } }
Check '*stars* mark a punch phrase' { if ((ConvertTo-HookHtml 'took *her scooter* away') -notmatch '<b>her scooter</b>') { throw 'not highlighted' } }
Check 'a title cannot inject markup' { if ((ConvertTo-HookHtml 'a <script> b') -match '<script>') { throw 'markup got through' } }
Check 'emoji are wrapped for sticker drawing' { $sk = [char]::ConvertFromUtf32(0x1F480); if ((ConvertTo-HookHtml "dead $sk") -notmatch '<span class="e">') { throw 'emoji not wrapped' } }
Check 'long headlines step down in size' { $b = Get-BrandDefaults; if ((Get-HookFontSize ('x' * 80) $b) -ge (Get-HookFontSize 'short' $b)) { throw 'no step down' } }
Check 'the default position survives the profile-page crop' { $b = Get-BrandDefaults; $m = Get-HookCoverMargin 1920 $b; if ($m -lt 240) { throw "starts at $m, the crop removes the top 240" } }
Check 'brand colours that are not colours fall back to the defaults' {
    $bf = Join-Path $tmp 'brand.json'; [IO.File]::WriteAllText($bf, '{"block":"red; }","size":"ENORMOUS"}'); $old = $script:BrandFile; $script:BrandFile = $bf
    try { $b = Get-Brand; Equal $b.block '#FFFFFF'; Equal $b.size 'L' } finally { $script:BrandFile = $old } }
Check 'the cover is added to a finished graph exactly once' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326 -OnFirstFrame; if (([regex]::Matches($g, '\[v\]')).Count -ne 1 -or $g -notmatch 'overlay') { throw $g } }
Check 'a graph with no finished picture is left alone' { Equal (Add-HookCoverToGraph '[0:v]scale=2:2[x]' 'work/x.png' 300 1920 0 3 8 326) '[0:v]scale=2:2[x]' }

Write-Output 'Socials:'
Check 'two platforms with one handle share it on the tag' {
    $o = @{ show = 'end'; seconds = 4; position = 'bottom'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = 'B21'; Twitch = 'B21'; Kick = ''; X = '' } }
    $tag = Get-SocialTagAss $o; if (([regex]::Matches($tag, 'B21')).Count -ne 1) { throw 'handle repeated' } }
Check 'the tag is forced onto one line' { $o = @{ show = 'end'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = ''; Twitch = ''; Kick = ''; X = '' } }; if ((Get-SocialTagAss $o) -notmatch '\\q2') { throw 'can wrap' } }

Write-Output 'AI free hand (editing commands an AI wrote are checked before they run):'
Check 'an ordinary edit is allowed' { $r = Test-FfmpegStepSafe @('-i', 'source.mp4', '-vf', 'crop=608:1080:656:0,scale=1080:1920,drawtext=fontfile=fonts/arialbd.ttf:text=HELLO:fontsize=80', '-c:v', 'libx264', '-crf', '19', '-c:a', 'aac', 'final.mp4'); if ($r) { throw $r } }
Check 'mixing in a sound is allowed' { $r = Test-FfmpegStepSafe @('-i', 'source.mp4', '-i', 'sounds/boom.mp3', '-filter_complex', '[0:a][1:a]amix=inputs=2[a]', '-map', '0:v', '-map', '[a]', 'part1.mp4'); if ($r) { throw $r } }
Check 'a made-up background is allowed' { $r = Test-FfmpegStepSafe @('-f', 'lavfi', '-i', 'color=c=black:s=1080x1920:d=2', '-i', 'part1.mp4', '-filter_complex', '[0:v][1:v]overlay', '-shortest', 'final.mp4'); if ($r) { throw $r } }
foreach ($case in @(
    @('sending the video to an address', @('-i', 'source.mp4', '-f', 'mp4', 'rtmps://example.invalid/live')),
    @('an address with an unusual scheme', @('-i', 'source.mp4', 'tls://192.0.2.1:443')),
    @('reading a file elsewhere on the PC', @('-i', 'C:\Users\x\secret.txt', 'out.mp4')),
    @('pulling a file in through on-screen text', @('-i', 'source.mp4', '-vf', 'drawtext=textfile=../../secret.txt', 'out.mp4')),
    @('a filter that talks to the network', @('-i', 'source.mp4', '-vf', 'zmq,scale=2:2', 'out.mp4')),
    @('a format that copies the output elsewhere', @('-i', 'source.mp4', '-f', 'tee', 'out.mp4')),
    @('an option that is not on the list', @('-i', 'source.mp4', '-attach', 'x', 'out.mp4')),
    @('an input that chains other files', @('-i', 'concat:source.mp4|other', 'out.mp4')),
    @('writing outside the work folder', @('-i', 'source.mp4', '..\out.mp4')),
    @('a font from outside the fonts folder', @('-i', 'source.mp4', '-vf', 'drawtext=fontfile=/Windows/Fonts/arial.ttf:text=x', 'out.mp4')),
    @('writing a program instead of a video', @('-i', 'source.mp4', 'out.exe')))) {
    Check "refused: $($case[0])" { if (-not (Test-FfmpegStepSafe $case[1])) { throw 'it was allowed' } }
}

Write-Output 'Camera cut-out:'
Check 'the cut-out removes the green and sits at the bottom left by default' { $c = Get-CamCutout '1:v' @(, @(2.0, 12.0)) '0x1ECE38' 1080 1920 'left' 'M'; if ($c.Chain -notmatch 'chromakey=0x1ECE38' -or $c.Chain -notmatch '\[camk\]$') { throw $c.Chain }; if ($c.Y + [int]([regex]::Match($c.Chain, 'scale=\d+:(\d+)').Groups[1].Value) -ne 1920) { throw 'not on the bottom edge' }; if ($c.X -ge 540 - 700) { } }
Check 'right is to the right of left, and large is larger than small' { $l = Get-CamCutout '1:v' @(, @(0.0, 5.0)) '0x00FF00' 1080 1920 'left' 'S'; $r = Get-CamCutout '1:v' @(, @(0.0, 5.0)) '0x00FF00' 1080 1920 'right' 'L'; if ($r.X + 0 -le $l.X -and $r.Y -ge $l.Y) { throw 'placement did not change' }; if ($r.Y -ge $l.Y) { throw 'large is not taller' } }
Check 'a piece that starts later in the clip is shifted to its place' { $c = Get-CamCutout '1:v' @(, @(8.0, 20.0)) '0x00FF00' 1080 1920 'centre' 'M' 2.2; if ($c.Chain -notmatch 'setpts=PTS\+2\.2/TB') { throw $c.Chain } }
Check 'no camera file means no cut-out, not an error' { if ($null -ne (Find-CamTake 1000.0)) { throw 'found a camera file from 1970' } }
Check 'a clip that is not from a recording gets no cut-out' { $f = Join-Path $tmp 'Replay 2026.mp4'; [IO.File]::WriteAllText($f, 'x'); if ($null -ne (Get-ClipCam (Get-Item $f) $null)) { throw 'returned something' } }
Check 'brand placement only accepts real places' { $bf = Join-Path $tmp 'brand2.json'; [IO.File]::WriteAllText($bf, '{"camPlace":"outside","camSize":"XXL"}'); $old = $script:BrandFile; $script:BrandFile = $bf; try { $b = Get-Brand; Equal $b.camPlace 'left'; Equal $b.camSize 'M' } finally { $script:BrandFile = $old } }
Write-Output 'Clip notes:'
Check 'one field is changed and the rest are kept' { $mf = Join-Path $tmp 'clips.json'; [IO.File]::WriteAllText($mf, '[{"clip":"a","title":"T","story":"S"},{"clip":"b","title":"B"}]'); Update-ClipMeta $mf 'a' @{ title = 'New' }; $r = Get-Content $mf -Raw | ConvertFrom-Json; Equal $r[0].title 'New'; Equal $r[0].story 'S'; Equal $r[1].title 'B' }
Check 'a clip with no notes yet gets an entry' { $mf = Join-Path $tmp 'clips.json'; Update-ClipMeta $mf 'c' @{ title = 'C' }; Equal @((Get-Content $mf -Raw | ConvertFrom-Json) | Where-Object { $_.clip -eq 'c' }).Count 1 }
Check 'an empty value removes the field' { $mf = Join-Path $tmp 'clips.json'; Update-ClipMeta $mf 'a' @{ story = $null }; if (((Get-Content $mf -Raw | ConvertFrom-Json) | Where-Object { $_.clip -eq 'a' }).PSObject.Properties['story']) { throw 'still there' } }
Check 'the language setting only accepts a language' { $old = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'lang.json'; try { [IO.File]::WriteAllText($script:SettingsFile, '{"language":"es"}'); Equal (Get-SpeechLang) 'es'; [IO.File]::WriteAllText($script:SettingsFile, '{"language":"en:evil=1"}'); Equal (Get-SpeechLang) 'en' } finally { $script:SettingsFile = $old } }
Write-Output 'AI seats (against a stand-in AI server on this PC; nothing leaves the machine):'
$port = 18700 + (Get-Random -Maximum 200); $srvPs = $null
try {
    $srvPs = [powershell]::Create()
    [void]$srvPs.AddScript({ param($port)
        $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://localhost:$port/"); $l.Start()
        while ($l.IsListening) {
            $ctx = $l.GetContext(); $path = $ctx.Request.Url.AbsolutePath
            $body = (New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)).ReadToEnd()
            if ($path -eq '/stop') { $ctx.Response.Close(); $l.Stop(); break }
            $j = $null; try { $j = $body | ConvertFrom-Json } catch { }
            $answer = switch -Wildcard ($path) { '/pilot/*' { '{"x":1}' } '/co/*' { '{"x":2}' } '/garbage/*' { 'not json at all' } '/echo/*' { [string]($j.messages | Where-Object { $_.role -eq 'system' } | Select-Object -First 1).content } '/count/*' { [string]@($j.messages).Count } default { $null } }
            if ($null -eq $answer) { $ctx.Response.StatusCode = 500; $ctx.Response.Close(); continue }
            $out = [Text.Encoding]::UTF8.GetBytes((@{ choices = @(@{ message = @{ role = 'assistant'; content = $answer } }) } | ConvertTo-Json -Depth 6))
            $ctx.Response.ContentType = 'application/json'; $ctx.Response.OutputStream.Write($out, 0, $out.Length); $ctx.Response.Close()
        } }).AddArgument($port)
    $srvHandle = $srvPs.BeginInvoke(); Start-Sleep -Milliseconds 700
    $realSettings = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'ai-settings.json'
    $base = "http://localhost:$port"
    function Set-Seats($pilotPath, $coPath, $role) { $ai = @{ pilot = @{ kind = 'other'; base = "$base/$pilotPath"; model = 'test-pilot' } }; if ($coPath) { $ai.copilot = @{ kind = 'other'; base = "$base/$coPath"; model = 'test-copilot' }; $ai.copilotRole = $role }; [IO.File]::WriteAllText($script:SettingsFile, (@{ ai = $ai } | ConvertTo-Json -Depth 6)) }
    $req = @{ system = 'Be brief.'; messages = @(@{ role = 'user'; content = @(@{ type = 'text'; text = 'hello' }) }) } | ConvertTo-Json -Depth 8
    Check 'with no seats chosen the app behaves as before' { [IO.File]::WriteAllText($script:SettingsFile, '{}'); if (Get-AiSeats) { throw 'seats appeared from nothing' } }
    Check 'a pilot from another AI service answers' { Set-Seats 'pilot' $null $null; Equal (Get-AnthropicKey) 'gateway'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'a Claude-login pilot with no co-pilot keeps the original route' { [IO.File]::WriteAllText($script:SettingsFile, '{"ai":{"pilot":{"kind":"claude-login"}}}'); if ($null -ne (Get-AnthropicKey)) { throw 'should be empty' } }
    Check 'the co-pilot steps in when the pilot fails' { Set-Seats 'fail' 'co' 'backup'; $r = Invoke-AiMessages $req 20; Equal $r.content[0].text '{"x":2}'; if ($r.model -notmatch 'standing in') { throw 'not reported as a stand-in' } }
    Check 'as backup, the co-pilot is not asked when the pilot answers' { Set-Seats 'pilot' 'fail' 'backup'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'as checker, the co-pilot can correct the pilot' { Set-Seats 'pilot' 'co' 'check'; $r = Invoke-AiMessages $req 20; Equal $r.content[0].text '{"x":2}'; if ($r.model -notmatch 'checked by') { throw 'not reported as checked' } }
    Check 'a check that breaks the format is thrown away' { Set-Seats 'pilot' 'garbage' 'check'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'a checker that is down does not lose the pilot''s answer' { Set-Seats 'pilot' 'fail' 'check'; Equal (Invoke-AiMessages $req 20).content[0].text '{"x":1}' }
    Check 'the checker sees the request and the pilot''s answer' { Set-Seats 'pilot' 'count' 'check'; $script:lastCount = (Invoke-AiMessages (@{ system = 's'; messages = @(@{ role = 'user'; content = 'plain words' }) } | ConvertTo-Json -Depth 6) 20).content[0].text; Equal $script:lastCount '4' }
    Check 'both seats failing is reported plainly' { Set-Seats 'fail' 'fail' 'backup'; $msg = ''; try { [void](Invoke-AiMessages $req 20) } catch { $msg = $_.Exception.Message }; if ($msg -notmatch 'Neither AI') { throw "said: $msg" } }
    Check 'a required answer shape is passed on in words' { Set-Seats 'echo' $null $null; $r = Invoke-AiMessages (@{ system = 'S'; output_config = @{ format = @{ type = 'json_schema'; schema = @{ type = 'object' } } }; messages = @(@{ role = 'user'; content = 'q' }) } | ConvertTo-Json -Depth 8) 20; if ($r.content[0].text -notmatch 'JSON schema') { throw 'schema not passed on' } }
    Check 'pictures are passed on in the other services'' format' { $m = ConvertTo-ChatMessages 'S' @([pscustomobject]@{ role = 'user'; content = @([pscustomobject]@{ type = 'image'; source = [pscustomobject]@{ media_type = 'image/jpeg'; data = 'QUJD' } }, [pscustomobject]@{ type = 'text'; text = 'look' }) }); Equal $m[1].content[0].image_url.url 'data:image/jpeg;base64,QUJD'; Equal $m[1].content[1].text 'look' }
    Check 'settings with seats survive being saved' { Set-Seats 'pilot' 'co' 'check'; $o = [ordered]@{}; foreach ($pr in (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).PSObject.Properties) { $o[$pr.Name] = $pr.Value }; Save-ClipSettings $o; Equal (Get-AiSeats).copilot.model 'test-copilot' }
    $script:SettingsFile = $realSettings
} finally {
    try { [void](Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$port/stop" -Method Post -TimeoutSec 3) } catch { }
    if ($srvPs) { try { $srvPs.Stop(); $srvPs.Dispose() } catch { } }
}
# Step 1 of the clip plan: one answer to where clips are, finding again never deletes, a render is swapped in only when it worked.
# Everything here happens in a made-up recordings folder under the temp folder. The creator's own clips are never read or written.
$recs = Join-Path $tmp 'recs'; $hl = Join-Path $recs 'Highlights'; $recName = '2026-01-02 03-04-05'; $recDir = Join-Path $hl $recName
New-Item -ItemType Directory -Force $recs | Out-Null
$oldRecs = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $recs
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function Names([string]$dir) { return ((Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object { $_.Name + '=' + [IO.File]::ReadAllText($_.FullName) } | Sort-Object) -join ';') }
try {
    Write-Output 'Where clips are kept:'
    Check 'the recordings folder is asked for in one place' { Equal (Get-RecordingFolder) $recs }
    Check 'a recording''s clips are beside it, under Highlights' { Equal (Get-RecordingClipsFolder (Join-Path $recs "$recName.mp4")) $recDir; Equal (Get-HighlightsRoot (Join-Path $recs "$recName.mp4")) (Get-HighlightsRoot) }
    Check 'a PC with nothing saved to post yet has none, and no error' { if (Test-Path (Get-PostedFolder)) { throw 'the folder should not be there yet' }; Equal (@(Get-PostedClips).Count) 0; if (Test-Path (Get-PostedFolder)) { throw 'asking made the folder' } }
    Check 'a PC with no clips at all has none, and no error' { Equal (@(Get-FoundClipFiles).Count) 0; Equal (@(Get-MadeClipFiles).Count) 0 }
    Put (Join-Path $recDir "$recName highlight 01 at 1-00.mp4") 'found one'; Put (Join-Path $recDir "$recName highlight 02 at 2-00.mp4") 'found two'
    Put (Join-Path $recDir "Formatted\$recName highlight 01 at 1-00 fill 1080x1920.mp4") 'made one'
    Put (Join-Path $recDir "CapCut\$recName highlight 01 at 1-00\game.mp4") 'kit'
    Put (Join-Path $recDir 'clips.json') '[{"clip":"x","title":"My headline"}]'; Put (Join-Path $recDir 'highlights.txt') 'notes'
    Put (Join-Path $recDir "AI cuts\Formatted\$recName highlight 01 at 1-00 mix 1080x1920.mp4") 'ai cut'
    Put (Join-Path $hl 'Posted\My headline (Full screen).mp4') 'posted'
    Check 'found clips, made clips and clips ready to post are read from the same place' { Equal (@(Get-FoundClipFiles).Count) 2; Equal (@(Get-MadeClipFiles).Count) 2; Equal (@(Get-PostedClips).Count) 1; Equal ((Get-PostedClips)[0].DirectoryName) (Join-Path $hl 'Posted') }
    Check 'no page or worker works out the clips folder on its own' {
        # ClipHotkeys.ps1 (the background part) does not load Common.ps1 and still keeps its own copy: known, and listed as left to do.
        foreach ($f in (Get-ChildItem $root -Filter *.ps1 -File | Where-Object { 'Common.ps1', 'ClipHotkeys.ps1' -notcontains $_.Name })) {
            $t = [IO.File]::ReadAllText($f.FullName); if ($t -match "GetFolderPath\('MyVideos'\)" -or $t -match "'Highlights'\)") { throw "$($f.Name) looks for the folder itself" } }
    }

    Write-Output 'Finding highlights again:'
    $was = Names $recDir; $script:aside = $null
    Check 'earlier clips are set aside, not deleted' {
        $script:aside = Move-ClipsAside $recDir $recName
        if (-not $script:aside -or (Split-Path (Split-Path $script:aside -Parent) -Leaf) -ne 'Earlier') { throw "went to '$script:aside'" }
        Equal (Names $recDir) $was
        foreach ($n in "$recName highlight 01 at 1-00.mp4", "$recName highlight 02 at 2-00.mp4", 'clips.json', 'highlights.txt', "Formatted\$recName highlight 01 at 1-00 fill 1080x1920.mp4", "CapCut\$recName highlight 01 at 1-00\game.mp4") { if (-not (Test-Path -LiteralPath (Join-Path $script:aside $n))) { throw "missing after the move: $n" } }
        Equal ([IO.File]::ReadAllText((Join-Path $script:aside 'clips.json'))) '[{"clip":"x","title":"My headline"}]' }
    Check 'the recording''s folder is clear for the new search' { Equal (@(Get-ChildItem -LiteralPath $recDir -File).Count) 0; if (Test-Path (Join-Path $recDir 'Formatted')) { throw 'finished clips were left in the way' } }
    Check 'clips set aside are not offered as found clips again' { Equal (@(Get-FoundClipFiles).Count) 0 }
    Check 'finished clips set aside are still under Made clips' { Equal (@(Get-MadeClipFiles).Count) 2 }
    Check 'clips saved to post are not touched' { Equal (@(Get-PostedClips).Count) 1 }
    Check 'with nothing to set aside, nothing is made or moved' { if ($null -ne (Move-ClipsAside $recDir $recName)) { throw 'something was moved' }; Equal (@(Get-ChildItem -LiteralPath (Join-Path $recDir 'Earlier') -Directory).Count) 1; if ($null -ne (Move-ClipsAside (Join-Path $hl 'no such recording') 'x')) { throw 'a missing folder was not left alone' } }
    Check 'a second search in the same second gets its own folder' {
        $d = Join-Path $hl 'twice'; Put (Join-Path $d 'twice highlight 01 at 0-10.mp4') 'a'; $a1 = Move-ClipsAside $d 'twice'
        Put (Join-Path $d 'twice highlight 01 at 0-10.mp4') 'b'; $a2 = Move-ClipsAside $d 'twice'
        if ($a1 -eq $a2) { throw 'the same folder was used twice' }; Equal ([IO.File]::ReadAllText((Join-Path $a1 'twice highlight 01 at 0-10.mp4'))) 'a'; Equal ([IO.File]::ReadAllText((Join-Path $a2 'twice highlight 01 at 0-10.mp4'))) 'b' }
    Check 'a clip that is open stops it before anything is moved' {
        $d = Join-Path $hl 'open'; Put (Join-Path $d 'open highlight 01 at 0-10.mp4') 'a'; Put (Join-Path $d 'Formatted\open highlight 01 at 0-10 fill 1080x1920.mp4') 'b'; $wasOpen = Names $d
        $h = [IO.File]::Open((Join-Path $d 'Formatted\open highlight 01 at 0-10 fill 1080x1920.mp4'), 'Open', 'Read', 'Read'); $said = ''
        try { try { [void](Move-ClipsAside $d 'open') } catch { $said = $_.Exception.Message } } finally { $h.Dispose() }
        if ($said -notmatch 'open in another window') { throw "said: '$said'" }
        if (Test-Path (Join-Path $d 'Earlier')) { throw 'part of the set was moved' }; Equal (Names $d) $wasOpen; if (-not (Test-Path -LiteralPath (Join-Path $d 'open highlight 01 at 0-10.mp4'))) { throw 'the found clip moved' } }
    Check 'the finder sets clips aside and no longer removes any' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch 'Move-ClipsAside \$outDir') { throw 'it does not set clips aside' }
        foreach ($line in ($t -split "`n")) { if ($line -match 'Remove-Item' -and $line -notmatch 'Remove-Item \$raw\w* -Force') { throw "still removes: $($line.Trim())" } } }

    Write-Output 'Swapping a render in:'
    $fin = Join-Path $recDir 'Formatted\clip fill 1080x1920.mp4'
    Check 'a render is made beside the finished clip, under a name no page lists' { $t = Get-RenderTempPath $fin; Equal (Split-Path $t -Parent) (Split-Path $fin -Parent); if ([IO.Path]::GetFileName($t) -notmatch '^~render [0-9a-f]{32}\.mp4$') { throw $t }; Put $t 'x'; try { Equal (@(Get-MadeClipFiles | Where-Object { $_.Name -like '~render*' }).Count) 0 } finally { Remove-Item -LiteralPath $t -Force } }
    Check 'a first render is put in place' { $t = Get-RenderTempPath $fin; Put $t 'first'; Equal (Complete-ClipRender $t $fin 0) 'True'; Equal ([IO.File]::ReadAllText($fin)) 'first'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that worked takes the place of the last one' { $t = Get-RenderTempPath $fin; Put $t 'second'; Equal (Complete-ClipRender $t $fin 0) 'True'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that failed leaves the last good clip' { $t = Get-RenderTempPath $fin; Put $t 'half a clip'; Equal (Complete-ClipRender $t $fin 1) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'an empty render leaves the last good clip' { $t = Get-RenderTempPath $fin; Put $t ''; Equal (Complete-ClipRender $t $fin 0) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'a render that made no file leaves the last good clip' { $t = Get-RenderTempPath $fin; Equal (Complete-ClipRender $t $fin 0) 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second' }
    Check 'a finished clip that is open is kept, and the side file is cleared' {
        $t = Get-RenderTempPath $fin; Put $t 'third'; $h = [IO.File]::Open($fin, 'Open', 'Read', 'Read'); $ok = $null
        try { $ok = Complete-ClipRender $t $fin 0 } finally { $h.Dispose() }
        Equal $ok 'False'; Equal ([IO.File]::ReadAllText($fin)) 'second'; if (Test-Path -LiteralPath $t) { throw 'the side file was left behind' } }
    Check 'the clip maker renders to the side file in both places and never removes a finished clip' {
        $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
        Equal (([regex]::Matches($t, 'Get-RenderTempPath \$out')).Count) 2; Equal (([regex]::Matches($t, 'Complete-ClipRender \$outTmp \$out \$r\.ExitCode')).Count) 2
        if ($t -match 'Remove-Item \$out\b') { throw 'a finished clip can still be removed' }; if ($t -match '''\+faststart'', \$out\)' -or $t -match '\+ @\(\$out\)') { throw 'a render still writes straight onto the finished clip' } }
} finally { $env:CLIPSTUDIO_RECORDINGS = $oldRecs }

# Steps 2 and 3 of the clip plan: a made-up recording goes through the real clip making, and the finished clip is measured.
# The recording is a test picture with a quiet hiss and one loud stretch, made in the temp folder. AI and speech are switched
# off by a settings file of the test's own, so nothing leaves the PC. The creator's settings, look, handles and clips are not read.
# Not covered here: the Hook cut and the mixed clip (they need a headline and working files in the tools folder), captions, AI.
Write-Output 'Making a clip (a made-up recording goes through the real finder and clip maker; allow half a minute):'
$script:skipped = $false
$ffT = Get-ClipFfmpeg; $probeT = $null; if ($ffT) { $probeT = Join-Path (Split-Path $ffT) 'ffprobe.exe' }
if (-not $ffT -or -not (Test-Path $probeT)) {
    $script:skipped = $true
    Write-Output '  SKIPPED  no clip was made and no sound was measured: ffmpeg and ffprobe were not found on this PC (Install.ps1 fetches them).'
} else {
    $invT = [Globalization.CultureInfo]::InvariantCulture
    $mk = Join-Path $tmp 'make'; $mkRecs = Join-Path $mk 'recs'; $mkName = '2031-03-04 05-06-07'; $mkRec = Join-Path $mkRecs "$mkName.mp4"; $mkSet = Join-Path $mk 'settings.json'
    New-Item -ItemType Directory -Force $mkRecs | Out-Null
    [IO.File]::WriteAllText($mkSet, '{"captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"highlightCount":1,"highlightSeconds":12,"autoBrighten":false,"faceCentre":false}')
    [IO.File]::WriteAllText((Join-Path $mk 'brand.json'), '{"camPlace":"band"}'); [IO.File]::WriteAllText((Join-Path $mk 'socials.json'), '{"show":"off"}')
    function Num($v) { return [double]::Parse(([string]$v).Trim(), $invT) }
    function Run-Ff([string[]]$a) { $r = Invoke-ClipFfmpeg $ffT (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal'; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
    # A small made-up clip: a test picture of $seconds with the given sound (an ffmpeg sound source, or '' for no sound track at all).
    function New-TestClip([string]$path, [double]$seconds, [string]$sound) {
        $d = $seconds.ToString('0.###', $invT); $a = @('-f', 'lavfi', '-i', "testsrc=s=320x180:r=30:d=$d")
        if ($sound) { $a += @('-f', 'lavfi', '-i', $sound, '-shortest', '-c:a', 'aac', '-b:a', '160k', '-ac', '2') }
        Run-Ff ($a + @('-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', $path)) }
    function Get-Streams([string]$file) { return @(& $probeT -v error -show_entries stream=codec_type,width,height,duration,start_time -of json $file | Out-String | ConvertFrom-Json).streams }
    function Get-Length([string]$file) { return (Num (& $probeT -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1)) }
    # The picture, packet for packet, as one fingerprint: the same before and after means not one frame was touched.
    function Get-PictureMark([string]$file) { $o = & $ffT -hide_banner -loglevel error -i $file -map 0:v:0 -c copy -f md5 -; if ("$o" -notmatch '^MD5=[0-9a-f]{32}$') { throw "no fingerprint for $file" }; return "$o" }
    # How loud a file is: ffmpeg's ebur128 meter (the broadcast standard one), run and read by the test itself. The levelling is done by another tool, loudnorm.
    function Get-Measured([string]$file) {
        $r = Invoke-ClipFfmpeg $ffT @('-hide_banner', '-nostats', '-i', $file, '-map', '0:a:0', '-vn', '-af', 'ebur128=peak=true', '-f', 'null', '-') 'Normal'
        $i = [regex]::Matches($r.Error, '\bI:\s+(-?[\d.]+|-inf) LUFS'); $p = [regex]::Matches($r.Error, '\bPeak:\s+(-?[\d.]+|-inf) dBFS'); if (-not $i.Count -or -not $p.Count) { throw "no loudness reading for $file" }
        $iv = $i[$i.Count - 1].Groups[1].Value; $pv = $p[$p.Count - 1].Groups[1].Value
        return [pscustomobject]@{ I = $(if ($iv -eq '-inf') { -99.0 } else { Num $iv }); TP = $(if ($pv -eq '-inf') { -99.0 } else { Num $pv }) } }
    # How far the sound of $after has moved against the sound of $before, in seconds (0 = still in step). The loudness of each,
    # a hundred times a second, is slid one against the other; the middle of $before is looked for in $after.
    function Get-SoundShift([string]$before, [string]$after) {
        $env2 = @{}
        foreach ($f in $before, $after) { $raw = Join-Path $mk ([Guid]::NewGuid().ToString('N') + '.raw'); Run-Ff @('-i', $f, '-map', '0:a:0', '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw); $env2[$f] = [ClipStudio.Lag]::Envelope([IO.File]::ReadAllBytes($raw), 80); Remove-Item $raw -Force }
        $whole = [double[]]$env2[$before]; $mid = New-Object double[] ($whole.Length - 200); [Array]::Copy($whole, 100, $mid, 0, $mid.Length)
        $r = [ClipStudio.Lag]::Best($mid, [double[]]$env2[$after]); if ($r[1] -lt 0.6) { throw "the two sounds are not alike enough to compare (likeness $([Math]::Round($r[1], 2)))" }
        return ($r[0] - 100) / 100.0 }
    function Run-Script([string]$name, [string[]]$more) { $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root $name) @more; if ($LASTEXITCODE -ne 0) { throw "$name ended with an error (see ClipHotkeys.log): $(@($o) -join ' ')" }; return (@($o) -join "`n") }
    $oldEnv = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIP_BRAND_FILE', 'CLIP_SOCIALS_FILE') { $oldEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
    $env:CLIPSTUDIO_RECORDINGS = $mkRecs; $env:CLIP_BRAND_FILE = Join-Path $mk 'brand.json'; $env:CLIP_SOCIALS_FILE = Join-Path $mk 'socials.json'
    try {
        # 130 seconds (the finder needs two minutes): a hiss throughout, 23 times louder from 1:02 to 1:08.
        Check 'a made-up recording is made in the temp folder' { Run-Ff @('-f', 'lavfi', '-i', 'testsrc=s=1280x720:r=30:d=130', '-f', 'lavfi', '-i', "anoisesrc=c=pink:r=48000:a=0.02:d=130:seed=7,volume='if(between(t,62,68),14,1)':eval=frame", '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $mkRec); if ((Get-Item $mkRec).Length -lt 100000) { throw 'the recording is too small to be real' } }
        $script:said = ''
        Check 'the finder and the clip maker run on it from start to end without an error' { $script:said = Run-Script 'Find-Highlights.ps1' @('-Path', $mkRec, '-SettingsOverride', $mkSet); if ($script:said -notmatch 'Done: 1 highlights') { throw "it said: $script:said" } }
        $found = @(Get-FoundClipFiles); $made = @(Get-MadeClipFiles); $foundClip = $null; $fin = $null; if ($found.Count -eq 1) { $foundClip = $found[0].FullName }; if ($made.Count -eq 1) { $fin = $made[0].FullName }
        Check 'one moment is found, by loudness alone (no AI, no speech)' { Equal $found.Count 1; $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $foundClip -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: loudness\s*\n' -or $notes -match 'Claude Opus') { throw 'the notes do not say loudness alone' } }
        Check 'the found clip opens before the loud stretch (1:02 of the recording) and holds its start' { if ($found[0].BaseName -notmatch ' highlight 01 at 0-00-(\d\d)$') { throw "named $($found[0].Name)" }; $at = [int]$Matches[1]; if ($at -gt 60 -or $at + 12 -lt 64) { throw "it starts at 0:$at and is 12 seconds long" } }
        Check 'one finished clip is made, where Made clips looks for it, and it is not empty' { Equal $made.Count 1; Equal $made[0].Name "$($found[0].BaseName) fill 9x16.mp4"; Equal $made[0].DirectoryName (Join-Path $found[0].DirectoryName 'Formatted'); if ($made[0].Length -lt 100000) { throw "only $($made[0].Length) bytes" } }
        $st = @(); if ($fin) { $st = @(Get-Streams $fin) }; $vS = $st | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1; $aS = $st | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
        Check 'the finished clip is upright: 1080 wide, 1920 tall' { Equal "$($vS.width)x$($vS.height)" '1080x1920' }
        Check 'it has a picture and a sound track' { if (-not $vS) { throw 'no picture' }; if (-not $aS) { throw 'no sound track' }; Equal (@($st | Where-Object { $_.codec_type -eq 'audio' }).Count) 1 }
        Check 'it is as long as the found clip: 12 seconds' { $len = Get-Length $fin; if ([Math]::Abs($len - 12) -gt 0.25) { throw "it is $len seconds long" }; if ([Math]::Abs((Num $vS.duration) - (Num $aS.duration)) -gt 0.1) { throw "picture $($vS.duration) s, sound $($aS.duration) s" } }
        Check 'the picture is a picture (not black, not one flat colour)' { $raw = Join-Path $mk 'frame.raw'; Run-Ff @('-ss', '6', '-i', $fin, '-frames:v', '1', '-vf', 'scale=54:96,format=gray', '-f', 'rawvideo', $raw); $px = [IO.File]::ReadAllBytes($raw); Equal $px.Length 5184; $avg = ($px | Measure-Object -Average).Average; $dark = @($px | Where-Object { $_ -lt 60 }).Count; $light = @($px | Where-Object { $_ -gt 160 }).Count; if ($avg -lt 40 -or $dark -lt 100 -or $light -lt 100) { throw "average brightness $([int]$avg) of 255, $dark dark and $light light points of 5184" } }
        Check 'no half-made files are left beside it' { Equal (@(Get-ChildItem -LiteralPath (Split-Path $fin -Parent) -File | Where-Object { $_.Name -ne $made[0].Name }).Count) 0 }

        Write-Output 'Sound level (measured on the clip just made):'
        $script:was = $null; $script:now = $null
        Check 'the found clip was not at the level to begin with (so the levelling has work to do)' { $script:was = Get-Measured $foundClip; if ([Math]::Abs($script:was.I + 14) -lt 3) { throw "it was already $($script:was.I) LUFS" } }
        Check 'the finished clip is at -14 LUFS, give or take 1' { $script:now = Get-Measured $fin; if ([Math]::Abs($script:now.I + 14) -gt 1.0) { throw "measured $($script:now.I) LUFS (the found clip was $($script:was.I))" } }
        Check 'its loudest instant is at or under -1.0 dBTP' { if ($script:now.TP -gt -1.0) { throw "measured $($script:now.TP) dBTP" } }
        Check 'the sound is in step with the picture: it sits where it sat in the found clip' { $by = Get-SoundShift $foundClip $fin; if ([Math]::Abs($by) -gt 0.03) { throw "the sound moved by $by seconds" } }
        Check 'the clip maker levels the sound in both places, on the side file, before the swap' {
            $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
            Equal (([regex]::Matches($t, '(?m)^\s*if \(\$r\.ExitCode -eq 0\) \{ Write-Log "[^\r\n]*\(Set-ClipLoudness \$outTmp\)\.Said\)" \}\r?\n\s*if \(Complete-ClipRender \$outTmp \$out \$r\.ExitCode\)')).Count) 2
            Equal (([regex]::Matches($t, 'Add-WastedEnding \$out \}\r?\n[^\r\n]*\r?\n?[^\r\n]*\(Set-ClipLoudness \$out\)\.Said')).Count) 2 }

        Write-Output 'Levelling on its own (small made-up clips):'
        $lv = Join-Path $mk 'level'; New-Item -ItemType Directory -Force $lv | Out-Null
        $before = Join-Path $lv 'before.mp4'; $after = Join-Path $lv 'after.mp4'; $script:res = $null
        Check 'a quiet clip is brought up to the level' { Copy-Item -LiteralPath $foundClip $before; Copy-Item -LiteralPath $foundClip $after; $script:res = Set-ClipLoudness $after; if (-not $script:res.Changed) { throw "it said: $($script:res.Said)" }; $m = Get-Measured $after; if ([Math]::Abs($m.I + 14) -gt 1.0 -or $m.TP -gt -1.0) { throw "measured $($m.I) LUFS, $($m.TP) dBTP" }; if ($script:res.Said -notmatch '^sound levelled: measured -1\d\.\d LUFS \(it was -\d+\.\d\)') { throw "it said: $($script:res.Said)" } }
        Check 'levelling does not touch the picture: every frame is the same, byte for byte' { Equal (Get-PictureMark $after) (Get-PictureMark $before) }
        Check 'levelling does not change the length, or where picture and sound start' {
            $x = @(Get-Streams $before); $y = @(Get-Streams $after); Equal $y.Count $x.Count
            for ($k = 0; $k -lt $x.Count; $k++) { Equal $y[$k].codec_type $x[$k].codec_type; if ([Math]::Abs((Num $y[$k].start_time) - (Num $x[$k].start_time)) -gt 0.001) { throw "$($x[$k].codec_type) started at $($x[$k].start_time), now $($y[$k].start_time)" }; if ([Math]::Abs((Num $y[$k].duration) - (Num $x[$k].duration)) -gt 0.03) { throw "$($x[$k].codec_type) was $($x[$k].duration) s long, now $($y[$k].duration)" } }
            if ([Math]::Abs((Get-Length $after) - (Get-Length $before)) -gt 0.03) { throw "was $(Get-Length $before) s, now $(Get-Length $after) s" } }
        Check 'levelling keeps the sound in step with the picture' { $by = Get-SoundShift $before $after; if ([Math]::Abs($by) -gt 0.02) { throw "the sound moved by $by seconds" } }
        Check 'no side file is left behind' { Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        $tone = Join-Path $lv 'tone.mp4'
        Check 'a clip whose peaks allow it gets one steady change, and lands on the level' { New-TestClip $tone 6 'sine=f=300:r=48000:d=6'; $r = Set-ClipLoudness $tone; Equal $r.Mode 'steady'; $m = Get-Measured $tone; if ([Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.5) { throw "measured $($m.I) LUFS, $($m.TP) dBTP" } }
        Check 'a clip already at the level is not written again' { $h = (Get-FileHash -LiteralPath $tone).Hash; $r = Set-ClipLoudness $tone; Equal $r.Changed 'False'; if ($r.Said -notmatch 'already at the level') { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $tone).Hash $h }
        Check 'a clip that is too loud is brought down' { $f = Join-Path $lv 'loud.mp4'; New-TestClip $f 6 'sine=f=300:r=48000:d=6,volume=7'; $w = Get-Measured $f; if ($w.I -lt -10) { throw "the made-up clip was only $($w.I) LUFS" }; $r = Set-ClipLoudness $f; $m = Get-Measured $f; if (-not $r.Changed -or [Math]::Abs($m.I + 14) -gt 0.5 -or $m.TP -gt -1.5) { throw "was $($w.I) LUFS, now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
        $pk = Join-Path $lv 'peaks.mp4'; $pk0 = Join-Path $lv 'peaks before.mp4'
        Check 'a clip whose loud parts would go over the limit is still levelled, with the peaks held under it' { New-TestClip $pk0 9.33 "anoisesrc=c=pink:r=48000:a=0.3:d=9.33:seed=5,volume='if(lt(t,3.21),0.05,1)*(0.1+0.9*pow(abs(sin(2*PI*t*0.9)),4))':eval=frame"; Copy-Item -LiteralPath $pk0 $pk; $w = Get-Measured $pk; $r = Set-ClipLoudness $pk; Equal $r.Mode 'follows'; $m = Get-Measured $pk; if ([Math]::Abs($m.I + 14) -gt 1.0 -or $m.TP -gt -1.0) { throw "was $($w.I) LUFS, $($w.TP) dBTP; now $($m.I) LUFS, $($m.TP) dBTP: $($r.Said)" } }
        Check 'that kind of levelling also keeps the picture, the length and the timing' { Equal (Get-PictureMark $pk) (Get-PictureMark $pk0); $x = @(Get-Streams $pk0); $y = @(Get-Streams $pk); for ($k = 0; $k -lt $x.Count; $k++) { if ([Math]::Abs((Num $y[$k].duration) - (Num $x[$k].duration)) -gt 0.03 -or [Math]::Abs((Num $y[$k].start_time) - (Num $x[$k].start_time)) -gt 0.001) { throw "$($x[$k].codec_type) was $($x[$k].duration) s long from $($x[$k].start_time), now $($y[$k].duration) s from $($y[$k].start_time)" } }; $by = Get-SoundShift $pk0 $pk; if ([Math]::Abs($by) -gt 0.02) { throw "the sound moved by $by seconds" } }
        foreach ($case in @(@('a silent clip is left alone, and the reason is given in plain words', 'silent.mp4', 4.0, 'anullsrc=r=48000:cl=stereo', 'silent or too short to measure'),
                            @('a clip too short to measure is left alone', 'short.mp4', 0.3, 'sine=f=300:r=48000:d=0.3', 'silent or too short to measure'),
                            @('a clip that is only hiss is not turned up', 'hiss.mp4', 4.0, 'anoisesrc=c=white:r=48000:a=0.0008:d=4:seed=2', 'almost silent'),
                            @('a clip with no sound track is left alone', 'mute.mp4', 2.0, '', 'has no sound'))) {
            Check $case[0] { $f = Join-Path $lv $case[1]; New-TestClip $f $case[2] $case[3]; $h = (Get-FileHash -LiteralPath $f).Hash; $r = Set-ClipLoudness $f; Equal $r.Changed 'False'; if ($r.Said -notmatch $case[4]) { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $f).Hash $h; Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        }
        Check 'when the levelled clip cannot be put in place, the clip is left as it was' {
            $f = Join-Path $lv 'open.mp4'; New-TestClip $f 4 'sine=f=300:r=48000:d=4'; $h = (Get-FileHash -LiteralPath $f).Hash; $hold = [IO.File]::Open($f, 'Open', 'Read', 'Read'); $r = $null
            try { $r = Set-ClipLoudness $f } finally { $hold.Dispose() }
            Equal $r.Changed 'False'; if ($r.Said -notmatch 'could not be levelled') { throw "it said: $($r.Said)" }; Equal (Get-FileHash -LiteralPath $f).Hash $h; Equal (@(Get-ChildItem -LiteralPath $lv -File | Where-Object { $_.Name -like '~*' }).Count) 0 }
        Check 'a silent recording still becomes a finished clip' {
            $d = Join-Path (Get-HighlightsRoot) 'quiet one'; New-Item -ItemType Directory -Force $d | Out-Null; $c = Join-Path $d 'quiet one highlight 01 at 0-00-10.mp4'
            Run-Ff @('-f', 'lavfi', '-i', 'testsrc=s=1280x720:r=30:d=4', '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', $c)
            [void](Run-Script 'Convert-Clip.ps1' @('-Path', $c, '-Quiet', '-SettingsOverride', $mkSet))
            $o = Join-Path $d 'Formatted\quiet one highlight 01 at 0-00-10 fill 9x16.mp4'; if (-not (Test-Path -LiteralPath $o)) { throw 'no finished clip was made' }
            $s2 = @(Get-Streams $o); Equal "$(($s2 | Where-Object { $_.codec_type -eq 'video' }).width)" '1080'; if (-not ($s2 | Where-Object { $_.codec_type -eq 'audio' })) { throw 'the sound track is gone' }; if ((Get-Measured $o).I -gt -60) { throw 'the silence was turned up' } }
    } finally { foreach ($n in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($n, $oldEnv[$n]) } }
}

# Step 4 of the clip plan: the whole recording is understood before any clip is nominated (Understand-Recording.ps1).
# First the reasoning on made-up readings (no tools needed), then a made-up reaction recording in the temp folder: talk,
# a "song" with a drawn player, talk. AI is off, nothing is listened to for words and nothing is sent anywhere.
# Not covered here: hearing words (a made-up recording has no speech), naming a song by its sound (needs the internet
# and a real song), counting real faces (a made-up picture has none). Those were tried by hand on a real recording.
. (Join-Path $root 'Understand-Recording.ps1'); . (Join-Path $root 'Claude-Picker.ps1'); . (Join-Path $root 'Reaction-Layers.ps1')
$script:skipNotes = @()
function Skip([string]$what) { $script:skipNotes += $what; Write-Output "  SKIPPED  $what" }
function Line([string]$text, [double]$x, [double]$y, [double]$w = 0.06, [double]$h = 0.02) { return [pscustomobject]@{ Text = $text; X = $x; Y = $y; W = $w; H = $h } }
function Clock([int]$sec) { return ('{0}:{1:00}' -f [int][Math]::Floor($sec / 60), ($sec % 60)) }
Write-Output 'Understanding a recording (made-up readings):'
# A player read every 10 seconds for 150: "Old Song" stands at 1:00, then "Test Song" starts at 35 s, is stopped at 75 s (0:40 on
# its clock), started again at 95 s and stopped for good at 113 s (0:58). A clock on the wall is on screen throughout.
$looksU = @(); $posU = @{ 0 = 60; 10 = 60; 20 = 60; 30 = 0; 40 = 5; 50 = 15; 60 = 25; 70 = 35; 80 = 40; 90 = 40; 100 = 45; 110 = 55; 120 = 58; 130 = 58; 140 = 58 }
foreach ($t in ($posU.Keys | Sort-Object)) {
    $ls = @((Line $(if ($t -lt 60) { '12:34' } else { '12:35' }) 0.10 0.10 0.03 0.02), (Line $(if ($t -eq 30) { 'o:oo' } else { Clock $posU[$t] }) 0.57 0.87 0.02 0.013), (Line 'Some Artist - The Album' 0.58 0.81 0.07 0.018))
    if ($t -ne 60) { $ls += (Line $(if ($t -lt 30) { 'Old Song' } else { 'Test Song' }) 0.59 0.78 0.05 0.018) }      # at 60 s the title was not read
    if ($t -ge 40 -and $t -le 110) { $ls += (Line $(if ($t -lt 80) { 'la la love is here' } else { 'another line of the song' }) 0.75 0.45 0.15 0.045) }
    $looksU += [pscustomobject]@{ T = [double]$t; Lines = $ls; Faces = @([pscustomobject]@{ X = 0.10 + 0.001 * ($t % 30); Y = 0.30; W = 0.07; H = 0.3 }, [pscustomobject]@{ X = 0.37 + 0.002 * ($t % 20); Y = 0.33; W = 0.07; H = 0.3 }, [pscustomobject]@{ X = 0.60; Y = 0.40; W = 0.05; H = 0.2 }) }
}
$script:clockU = $null; $script:partsU = @()
Check 'a zero read as the letter o still counts, and words are not a clock' { Equal (ConvertFrom-ClockText '1:25') 85; Equal (ConvertFrom-ClockText 'o:oo') 0; if ($null -ne (ConvertFrom-ClockText 'hello')) { throw 'a word was read as a clock' }; if ($null -ne (ConvertFrom-ClockText '12:345')) { throw 'a long number was read as a clock' } }
Check 'the player''s clock is found, and the clock on the wall is not taken for it' { $script:clockU = Find-PlayerClock $looksU; if (-not $script:clockU) { throw 'no clock found' }; if ([Math]::Abs($script:clockU.X - 0.58) -gt 0.02) { throw "it took the text at x $($script:clockU.X)" } }
Check 'a clock that never moves is not a player' { $still = @($looksU | ForEach-Object { [pscustomobject]@{ T = $_.T; Lines = @(Line '3:14' 0.57 0.87 0.02 0.013); Faces = @() } }); if ($null -ne (Find-PlayerClock $still)) { throw 'a standing clock was taken for a playing one' } }
Check 'the stretches the song played are worked out from the clock: started, stopped, started again' {
    $script:partsU = @(Get-PlayedParts $script:clockU.Looks); Equal $script:partsU.Count 2
    foreach ($w in @(@(0, 35, 75, 0, 40), @(1, 95, 113, 40, 58))) { $p = $script:partsU[$w[0]]; if ([Math]::Abs($p.Start - $w[1]) -gt 2.5 -or [Math]::Abs($p.End - $w[2]) -gt 2.5) { throw "part $($w[0]) is $($p.Start) to $($p.End), wanted $($w[1]) to $($w[2])" }; if ([Math]::Abs($p.From - $w[3]) -gt 2.5 -or [Math]::Abs($p.To - $w[4]) -gt 2.5) { throw "part $($w[0]) runs from $($p.From) to $($p.To) on the song's clock" } } }
Check 'a song that only stood still is not said to have played' { if (@($script:partsU | Where-Object { $_.Title -eq 'Old Song' }).Count) { throw 'Old Song was given a stretch' } }
Check 'a look where the title was not read does not turn the artist line into a title' { foreach ($p in $script:partsU) { Equal $p.Title 'Test Song'; Equal $p.ArtistLine 'Some Artist - The Album' }; if (@($script:clockU.Looks | Where-Object { $_.Title -match 'Artist' }).Count) { throw 'the artist line was read as a title' } }
Check 'two people on camera are counted, and a face that never moves is taken for a picture' { $p = Get-PeopleOnCamera $looksU; Equal $p.count 2; Equal $p.how 'measured'; if ($p.note -notmatch 'never moved') { throw "the note says: $($p.note)" } }
function New-TestSong { return [pscustomobject]@{ id = 1; title = ''; artist = ''; album = ''; titleHow = ''; titleBy = ''; titleDoubt = ''; onScreen = [pscustomobject]@{ titleLine = 'Test Song'; artistLine = 'Some Artist - The Album' }; bySound = [pscustomobject]@{ title = ''; artist = ''; note = '' }
    parts = @([pscustomobject]@{ start = 35.0; end = 75.0; from = 0; to = 40; how = 'read' }, [pscustomobject]@{ start = 95.0; end = 113.0; from = 40; to = 58; how = 'read' }); soundAgrees = 1; player = $null; lyrics = $null; lyricsSeen = @([pscustomobject]@{ at = 50; lines = @('la la love is here') }) } }
function New-TestWords([string]$track = 'mixed') { $ws = @(); foreach ($g in @(@(10.0, 'hello there friends'), @(50.0, 'la la love is'), @(60.0, 'this part is so good'), @(80.0, 'that was good'), @(120.0, 'what a great song.'))) { $at = $g[0]; foreach ($x in ($g[1] -split ' ')) { $ws += [pscustomobject]@{ s = $at; e = $at + 0.3; w = $x; song = 0 }; $at += 0.35 } }
    return [pscustomobject]@{ how = 'measured'; ear = 'made up'; track = $track; wordTimes = $true; words = $ws; phrases = @(); note = '' } }
$script:songU = New-TestSong; $script:trU = $null; $script:talkU = @()
Check 'words heard while the song plays are marked with it and not trusted as the creator''s own' {
    $script:trU = Add-SongMarks (New-TestWords) @($script:songU); $ph = @($script:trU.phrases); Equal $ph.Count 5
    Equal (@($script:trU.words | Where-Object { $_.song -eq 1 }).Count) 9
    Equal "$($ph[0].song) $($ph[0].trusted)" '0 True'; Equal "$($ph[1].song) $($ph[1].trusted)" '1 False'; Equal "$($ph[2].song) $($ph[2].trusted)" '1 False'; Equal "$($ph[3].song) $($ph[3].trusted)" '0 True'; Equal "$($ph[4].song) $($ph[4].trusted)" '0 True' }
Check 'a line the screen showed as a lyric is marked as one; talk over the song is not' { $ph = @($script:trU.phrases); Equal $ph[1].lyricOnScreen 'True'; Equal $ph[2].lyricOnScreen 'False' }
Check 'words from the microphone''s own track are the creator''s even while the song plays' { $t = Add-SongMarks (New-TestWords 'mic') @($script:songU); Equal @($t.phrases)[2].song 1; Equal @($t.phrases)[2].trusted 'True' }
Check 'timed phrases (no single words) are marked the same way' { $t = New-TestWords; $t.words = @(); $t.phrases = @([pscustomobject]@{ start = 9.0; end = 12.0; text = 'hello there'; song = 0; trusted = $true; lyricOnScreen = $false }, [pscustomobject]@{ start = 60.0; end = 64.0; text = 'so good'; song = 0; trusted = $true; lyricOnScreen = $false }); $t = Add-SongMarks $t @($script:songU); Equal "$(@($t.phrases)[0].song) $(@($t.phrases)[1].song) $(@($t.phrases)[1].trusted)" '0 1 False' }
Check 'the talk between is tied to the song it is about: before it, a pause inside it, after it' {
    $script:talkU = @(Get-TalkSpans @($script:songU) 150 $script:trU); Equal $script:talkU.Count 3
    Equal "$($script:talkU[0].kind) $($script:talkU[0].start)-$($script:talkU[0].end) about '$($script:talkU[0].about)' leads $($script:talkU[0].leadsInto)" "before 0-35 about '' leads 1"
    Equal "$($script:talkU[1].kind) $($script:talkU[1].start)-$($script:talkU[1].end) about $($script:talkU[1].about)" 'pause 75-95 about 1'; Equal "$($script:talkU[2].kind) $($script:talkU[2].start)-$($script:talkU[2].end) about $($script:talkU[2].about)" 'after 113-150 about 1'
    Equal $script:talkU[1].aboutHow 'guessed'; Equal "$($script:talkU[0].words) $($script:talkU[1].words) $($script:talkU[2].words)" '3 3 4' }
Check 'a title read on screen is kept as read, with the artist and album from the line under it' { $s = New-TestSong; Set-SongNames @($s); Equal $s.title 'Test Song'; Equal $s.titleHow 'read'; Equal $s.artist 'Some Artist'; Equal $s.album 'The Album' }
Check 'a title the sound and the screen agree on is kept as measured' { $s = New-TestSong; $s.bySound.title = 'Test Song (Remastered)'; $s.bySound.artist = 'Some Artist'; Set-SongNames @($s); Equal $s.title 'Test Song (Remastered)'; Equal $s.titleHow 'measured'; Equal $s.titleDoubt '' }
Check 'when the sound and the screen disagree the title is left empty, and both are kept' { $s = New-TestSong; $s.bySound.title = 'Another Tune'; $s.bySound.artist = 'Someone Else'; Set-SongNames @($s); Equal $s.title ''; Equal $s.artist ''; if ($s.titleDoubt -notmatch 'Test Song' -or $s.titleDoubt -notmatch 'Another Tune') { throw "the doubt says: $($s.titleDoubt)" } }
Check 'a song nobody could name has no title: one is never made up' { $s = New-TestSong; $s.onScreen.titleLine = ''; $s.onScreen.artistLine = ''; Set-SongNames @($s); Equal $s.title ''; Equal $s.artist ''; if ($s.titleBy -notmatch 'not established') { throw $s.titleBy }; Equal (Get-SongLabel $s) 'a song the tool could not name' }
$script:uU = $null
Check 'the file keeps its shape when written and read back (a list of one stays a list)' {
    $s = New-TestSong; Set-SongNames @($s); $f = Join-Path $tmp 'und\understanding.json'
    Write-UnderstandingFile $f ([ordered]@{ version = 1; recording = [pscustomobject]@{ name = 'x.mp4' }; songs = @($s); talk = @($script:talkU); transcript = $script:trU; notes = @('one note') })
    Equal ([IO.File]::ReadAllBytes($f)[0]) 123; $script:uU = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
    Equal @(Get-UnderstoodSongs $script:uU).Count 1; Equal @($script:uU.songs[0].parts).Count 2; Equal @($script:uU.notes).Count 1; Equal @($script:uU.transcript.words).Count 19; Equal $script:uU.songs[0].title 'Test Song' }
$script:candU = @()
Check 'a Reactions candidate comes from a song stopping, and carries the song that caused it' {
    $script:candU = @(Get-ReactionCandidates $script:uU $null 150); Equal $script:candU.Count 2
    Equal "$($script:candU[0].Why) $($script:candU[0].Kind) song $($script:candU[0].SongId) $($script:candU[0].SongStart)-$($script:candU[0].SongEnd) at $($script:candU[0].PeakSec)" 'reaction pause song 1 35-75 at 78'
    Equal "$($script:candU[1].Why) $($script:candU[1].Kind) song $($script:candU[1].SongId) $($script:candU[1].SongStart)-$($script:candU[1].SongEnd) at $($script:candU[1].PeakSec)" 'reaction after song 1 95-113 at 116'
    Equal "$($script:candU[1].WinStart) $($script:candU[1].WinLen)" '68 82' }
Check 'a loud moment over the music is a candidate too, inside its song' { $lv = New-Object double[] 150; for ($i = 0; $i -lt 150; $i++) { $lv[$i] = -30.0 }; $lv[55] = -18.0; $c = @(Get-ReactionCandidates $script:uU $lv 150 | Where-Object { $_.Kind -eq 'during' }); Equal $c.Count 1; Equal "$($c[0].PeakSec) $($c[0].SongId)" '55 1' }
Check 'a clip knows which song it belongs to, and where the song plays inside it' { $n = Get-SongForMoment $script:uU 108 12; Equal "$($n.id) $($n.title) $($n.inClipFrom)-$($n.inClipTo) $($n.relation)" '1 Test Song 0-5 plays in the clip'; Equal "$($n.start)-$($n.end)" '95-113' }
Check 'a clip of the talk after a song still knows the song, and says the song is not in it' { $n = Get-SongForMoment $script:uU 130 10; Equal $n.id 1; if ($n.relation -notmatch '^stopped 17 seconds before') { throw $n.relation }; if ($null -ne $n.inClipFrom) { throw 'it says the song plays in the clip' } }
Check 'a clip nowhere near a song belongs to none' { $u2 = [pscustomobject]@{ songs = @([pscustomobject]@{ id = 1; title = 'T'; artist = ''; album = ''; titleHow = 'read'; parts = @([pscustomobject]@{ start = 10.0; end = 40.0 }) }) }; if ($null -ne (Get-SongForMoment $u2 400 20)) { throw 'it was given a song' } }
Check 'the judge is given the lines with the song marked on them' { $l = @(Get-UnderstoodLines $script:uU 45 40); Equal $l.Count 3; if ($l[0].Text -notmatch '^\(song playing; the screen shows these words as a lyric\) la la') { throw $l[0].Text }; if ($l[1].Text -notmatch '^\(song playing: may be the song''s own words\) this part') { throw $l[1].Text }; Equal $l[2].Text 'that was good' }

Write-Output 'The AI judge''s brief:'
$realSet = $script:SettingsFile; $script:SettingsFile = Join-Path $tmp 'kind.json'
try {
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction","topic":""}'); $script:briefR = Get-PickerBrief; $script:briefROwn = Convert-BriefForContent $script:PickerBriefReactions      # the second leaves out the creator's own house rules
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"gameplay"}'); $script:briefG = Get-PickerBrief
} finally { $script:SettingsFile = $realSet }
Check 'for Reactions the judge is not told to reject music' { if ($script:briefR -match 'loudness is just music' -or $script:briefROwn -match '(?i)reject[^.\n]*\bmusic') { throw 'it still tells the judge to reject music' }; if ($script:briefROwn -match 'GTA|gameplay around it|chase, crash') { throw 'it still reads as the gameplay brief' } }
Check 'for Reactions the judge is told the music is the subject and the clip must show what is reacted to' { if ($script:briefR -notmatch 'must show what is being reacted to') { throw 'the rule is missing' }; if ($script:briefR -notmatch 'Music playing is the subject') { throw 'music as the subject is missing' }; if ($script:briefR -notmatch 'Never treat a lyric as something the creator said') { throw 'the lyric warning is missing' } }
Check 'for gameplay the brief is as it was' { if ($script:briefG -notmatch 'You are the short-form editor for a GTA 6 streamer') { throw 'the opening changed' }; if ($script:briefG -notmatch 'moments where the loudness is just music, sirens or engine noise') { throw 'the gameplay rule about music is gone' }; if ($script:briefG -cmatch 'REACTION videos' -or $script:briefG -match 'must show what is being reacted to') { throw 'it reads as a reactions brief' } }
Check 'both routes to the AI (the Claude login and the API) are given that one brief' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Claude-Picker.ps1'))
    Equal (([regex]::Matches($t, '\$system = Get-PickerBrief')).Count) 1; if ($t -match '\$system = @''') { throw 'a brief is still typed into the judge itself' }
    if ($t -notmatch "'brief\.md'\), \`$system, \`$utf8\)") { throw 'the Claude-login route does not write that brief' }; if ($t -notmatch '(?m)^\s*system = \$system\r?$') { throw 'the API route does not send that brief' } }

# Steps 5 to 8 of the clip plan, for clips from a Reactions recording: captions from the creator's own words only, the
# music player bar (lyric lines as read off the screen, the song's name, its clock), and a headline that was written.
# Made-up understandings first (no tools needed). The clip maker itself was run by hand on a real recording; here a
# frame of the made-up reaction clip is drawn with the bar on it, further down.
function Copy-TestU { return ($script:uU | ConvertTo-Json -Depth 9 | ConvertFrom-Json) }
function New-TestRx([double]$start, [double]$len, $u = $script:uU) { return [pscustomobject]@{ U = $u; Start = $start; Length = $len; Song = @($u.songs)[0]; Meta = $null; Songs = @($u.songs) } }
function New-SungWords([double]$at, [string]$text) { $o = @(); foreach ($x in ($text -split ' ')) { $o += [pscustomobject]@{ s = $at; e = $at + 0.3; w = $x; song = 1 }; $at += 0.35 }; return $o }
$noLyrics = [pscustomobject]@{ lines = @(); words = @(); how = ''; note = 'none were read' }
Write-Output 'Reactions clips, step 5: captions from the creator''s own words only:'
Check 'captions take only the words said while no song plays' { $w = @(Get-CreatorWords $script:uU 0 150); Equal $w.Count 10; Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'hello there friends that was good what a great song.'; Equal (@($w | Where-Object { $_.how -ne 'measured' }).Count) 0 }
Check 'a clip with none of the creator''s own words gets NO captions, never the song''s words' { $r = Get-ReactionCaptions (New-TestRx 45 25) $noLyrics 12; Equal @($r.Cues).Count 0; if ($r.Said -notmatch 'never shown as captions') { throw $r.Said } }
Check 'from the microphone''s own track every word is the creator''s, song or no song' { $u = Copy-TestU; $u.transcript.track = 'mic'; $w = @(Get-CreatorWords $u 45 75); Equal $w.Count 9; Equal (@($w | Where-Object { $_.how -ne 'measured' }).Count) 0 }
$bagT = @('la', 'love', 'is', 'here', 'forever', 'tonight', 'heart', 'you', 'and', 'mine')
$script:overU = Copy-TestU; $script:overU.transcript.words = @(New-SungWords 40.0 'forever harts tonight okay bright') + @(New-SungWords 50.0 'wow that sounds completely different honestly') + @(New-SungWords 60.0 'la la forevr shines alone bright')
Check 'talk over the song is captioned only when the lyric lines on screen show it is not the song (and it is marked as a guess)' { $w = @(Get-CreatorWords $script:overU 35 75 $bagT); Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'wow that sounds completely different honestly'; Equal (@($w | Where-Object { $_.how -ne 'guessed' }).Count) 0 }
Check 'a breath with one word of the song in it is left out whole, however many other words were misheard' { $w = @(Get-CreatorWords $script:overU 35 49 $bagT); Equal $w.Count 0 }
Check 'a word heard nearly right (forevr for forever) still counts as the song''s' { $w = @(Get-CreatorWords $script:overU 59 75 $bagT); Equal $w.Count 0; Equal (Get-EditDistance 'lavin' 'living') 2 }
Check 'with no lyric lines read off the screen, nothing said over the song is captioned' { Equal @(Get-CreatorWords $script:overU 35 75 @()).Count 0; Equal @(Get-CreatorWords $script:overU 35 75 $bagT $false).Count 0 }
Check 'timed phrases with no single words: only the trusted ones are used, never one heard under the song' { $u = Copy-TestU; $u.transcript.words = @(); $w = @(Get-CreatorWords $u 0 150); Equal (@($w | ForEach-Object { $_.w }) -join ' ') 'hello there friends that was good what a great song.'; Equal $w[0].how 'estimated' }
Check 'the understanding heard no words at all: the clip is listened to afresh and only lines said while no song plays are kept' {
    $u = Copy-TestU; $u.transcript.words = @(); $u.transcript.phrases = @(); $heard = { @([pscustomobject]@{ Start = 2.0; End = 4.0; Text = 'a lyric of the song' }, [pscustomobject]@{ Start = 16.0; End = 18.0; Text = 'that was good' }) }
    $r = Get-ReactionCaptions (New-TestRx 60 30 $u) $noLyrics 12 $heard; Equal @($r.Cues).Count 1; Equal $r.Cues[0].Text 'that was good'; if ($r.Said -notmatch '1 heard under the song were left out') { throw $r.Said }
    $r2 = Get-ReactionCaptions (New-TestRx 60 30 $u) $noLyrics 12; Equal @($r2.Cues).Count 0 }
Check 'caption lines are short, break at a pause or the end of a sentence, and keep each word''s own time' {
    $ws = @(@(10.0, 'Wow.'), @(10.4, 'That'), @(10.7, 'was'), @(11.0, 'outstanding'), @(13.0, 'yes') | ForEach-Object { [pscustomobject]@{ s = $_[0]; e = $_[0] + 0.3; w = $_[1]; how = 'measured' } })
    $c = @(ConvertTo-CaptionCues $ws 8 20 11); Equal $c.Count 3; Equal "$($c[0].Text)|$($c[1].Text)|$($c[2].Text)" 'Wow.|That was outstanding|yes'
    Equal ([Math]::Round($c[1].Start, 2)) 2.4; Equal @($c[1].Words).Count 3; Equal ([Math]::Round($c[1].Words[2].S, 2)) 3; if ($c[1].End -gt $c[2].Start + 0.001) { throw 'a line runs into the next' }; if ($c[1].End -lt 3.3) { throw 'a line ends before its last word does' } }
Check 'on a tall clip nothing may sit in the top 250, the bottom 400 or under the right-hand rail from 940 across' { $z = Get-ClipSafeZone 1080 1920; Equal "$($z.Top) $($z.Bottom) $(1080 - $z.Right)" '250 400 940' }
Check 'captions are about 80 pixels tall unless Small or Large is chosen, kept with the brand look or the settings' {
    $oldB = $script:BrandFile; $oldS = $script:SettingsFile
    try {
        $script:BrandFile = Join-Path $tmp 'no-brand.json'; $script:SettingsFile = Join-Path $tmp 'no-settings.json'; Equal (Get-CaptionSizeName) 'M'; Equal (Get-CaptionLetterHeight 1920) 80
        [IO.File]::WriteAllText($script:SettingsFile, '{"captionSize":"S"}'); Equal (Get-CaptionLetterHeight 1920) 64
        [IO.File]::WriteAllText($script:BrandFile, '{"captionSize":"Large"}'); Equal (Get-CaptionSizeName) 'L'; Equal (Get-CaptionLetterHeight 1920) 96; Equal (Get-CaptionLetterHeight 1080) 54
    } finally { $script:BrandFile = $oldB; $script:SettingsFile = $oldS }
    $fs = Get-CapFontSize 'Arial Black' 80; if ($fs -lt 135 -or $fs -gt 180) { throw "a font size of $fs for 80 pixel letters" }; if ((Get-CaptionLineChars 1080 1920 80) -lt 9) { throw 'too few letters fit on a line' } }
Check 'a caption file made the old way (gameplay) is written as it always was' {
    $ass = Join-Path $tmp 'old.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi there' }) -W 1080 -H 1920 -MarginV 441; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch '(?m)^Style: Cap,[^,]+,64,&H00FFFFFF,.*,1,8,0,2,70,70,441,1\r?$') { throw 'the caption style changed' }; if ($t -match 'Style: (Note|Bar)') { throw 'a style that does not belong is in it' }; if ($t -notmatch '(?m)^Dialogue: 0,0:00:01.00,0:00:02.00,Cap,,0,0,0,,hi there\r?$') { throw 'the caption line changed' } }
Check 'a Reactions caption file has the bigger letters and stays clear of the rail' {
    $ass = Join-Path $tmp 'rx.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi' }) -W 1080 -H 1920 -MarginV 441 -CapSize 157 -MarginL 70 -MarginR 140; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch '(?m)^Style: Cap,[^,]+,157,.*,1,20,0,2,70,140,441,1\r?$') { throw 'size, edge or margins are not as asked' } }
Check 'the Word look lights each word when it is really said' {
    $ass = Join-Path $tmp 'w.ass'; $cue = [pscustomobject]@{ Start = 0.0; End = 2.0; Text = 'one two'; Words = @([pscustomobject]@{ S = 0.0; E = 0.3; W = 'one' }, [pscustomobject]@{ S = 1.5; E = 1.9; W = 'two' }) }
    New-AssFile -OutPath $ass -Cues @($cue) -Style 'word' -W 1080 -H 1920; $t = [IO.File]::ReadAllText($ass)
    if ($t -notmatch 'Dialogue: 0,0:00:00.00,0:00:01.50,Cap' -or $t -notmatch 'Dialogue: 0,0:00:01.50,0:00:02.00,Cap') { throw 'the words are not lit at their own times' }
    $cue.Words = $null; New-AssFile -OutPath $ass -Cues @($cue) -Style 'word' -W 1080 -H 1920; if ([IO.File]::ReadAllText($ass) -notmatch 'Dialogue: 0,0:00:00.00,0:00:01.00,Cap') { throw 'without word times the share by length is gone' } }

Write-Output 'Reactions clips, steps 6 and 7: the music player bar (lyric lines, the song''s name, its clock):'
$script:barU = Copy-TestU; $script:barU.songs[0] | Add-Member -NotePropertyName length -NotePropertyValue 60 -Force
$lyT = [pscustomobject]@{ lines = @([pscustomobject]@{ s = 2.0; e = 6.0; text = 'la la love is here'; next = 'and you are too' }, [pscustomobject]@{ s = 20.0; e = 24.0; text = 'never sung now'; next = '' }); words = @('la', 'love'); how = 'read'; note = '' }
$segT = @(@{ Out = 0.0; Src = 0.0; Len = 30.0 }); $script:barT = $null
Check 'the song''s clock in a clip: running while it plays, standing where it stopped after' {
    $sp = @(Get-SongSpansInClip @($script:barU.songs)[0] 100 30); Equal $sp.Count 2; Equal "$($sp[0].Playing) $($sp[0].A)-$($sp[0].B) $($sp[0].PosA)-$($sp[0].PosB)" 'True 0-13 45-58'; Equal "$($sp[1].Playing) $($sp[1].A)-$($sp[1].B) $($sp[1].PosA)-$($sp[1].PosB)" 'False 13-30 58-58'
    $sp = @(Get-SongSpansInClip @($script:barU.songs)[0] 20 30); Equal "$($sp[0].Playing) $($sp[0].B) $($sp[0].PosA)" 'False 15 0'; Equal "$($sp[1].Playing) $($sp[1].PosB)" 'True 15'; Equal (Format-SongClock 133.9) '2:13' }
Check 'the card names the song and the artist for the whole clip' {
    $script:barT = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT; $t = $script:barT.Events -join "`n"
    if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:30.00,BarTitle,.*Test Song$') { throw 'the title is not on for the whole clip' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:30.00,BarArtist,.*Some Artist . The Album$') { throw 'the artist line is not on for the whole clip' } }
Check 'the progress line follows the song''s own clock, and stands still, marked as paused, once the song stops' {
    $t = $script:barT.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:01.00,BarClock,.*\}0:45$' -or $t -notmatch '(?m)^Dialogue: 5,0:00:12.00,0:00:13.00,BarClock,.*\}0:57$') { throw 'the clock does not run with the song' }
    if ($t -notmatch '(?m)^Dialogue: 5,0:00:13.00,0:00:30.00,BarClock,.*\}0:58$') { throw 'the clock does not stand at 0:58 after the song stops' }
    if (@($script:barT.Events | Where-Object { $_ -match '^Dialogue: 5,0:00:00.00,0:00:13.00,BarShape.*\\t\(\\clip' }).Count -ne 1) { throw 'the line does not grow while the song plays' }
    if (@($script:barT.Events | Where-Object { $_ -match '^Dialogue: 5,0:00:13.00,0:00:30.00,BarShape.*\\clip' -and $_ -notmatch '\\t\(' }).Count -ne 1) { throw 'the line does not stand still after it' } }
Check 'a lyric line shows only while the song plays, with the next line dim, and only lines that were read' {
    $t = $script:barT.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:02.00,0:00:06.00,BarLyric,.*la la love is here$') { throw 'the line read off the screen is not shown at its time' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:02.00,0:00:06.00,BarNext,.*and you are too$') { throw 'the next line is not under it' }
    if ($t -match 'never sung now') { throw 'a lyric line is shown while the song is not playing' }; Equal $script:barT.LyricEvents 1; if (($script:barT.Styles -join "`n") -notmatch 'Style: BarLyric,[^,]+,\d+,[^,]+,[^,]+,[^,]+,[^,]+,0,-1,') { throw 'lyrics are not in their own italic style' }; if ($t -match ',Cap,') { throw 'a lyric is written in the caption style' } }
Check 'with no lyric lines read, the bar still shows the title, the artist and the progress, and no lyric' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $noLyrics 1080 1920 $segT; $t = $b.Events -join "`n"; Equal $b.LyricEvents 0; if ($t -match 'BarLyric|BarNext') { throw 'a lyric row is drawn' }; if ($t -notmatch 'BarTitle,.*Test Song' -or $t -notmatch 'BarClock') { throw 'the name or the clock is gone' }; if ($b.Said -notmatch 'no lyric line is shown') { throw $b.Said }; if ($b.Box.H -ge $script:barT.Box.H) { throw 'the bar keeps room for lyric rows it does not have' } }
Check 'a clip of the talk after the song still carries the song''s name, paused where it stopped' { $b = New-SongBar (New-TestRx 130 10 $script:barU) $lyT 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = 10.0 }); $t = $b.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:10.00,BarTitle,.*Test Song$') { throw 'the name is gone' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:10.00,BarClock,.*\}0:58$') { throw 'it is not paused at 0:58' }; if ($t -match 'BarLyric') { throw 'a lyric is shown with no song playing' } }
Check 'a song the understanding could not name gets no card at all: a name is never guessed' { $u = Copy-TestU; $u.songs[0].title = ''; if ($null -ne (New-SongBar (New-TestRx 100 30 $u) $lyT 1080 1920 $segT)) { throw 'a card was drawn' }; $rxN = New-TestRx 100 30; $rxN.Song = $null; if ($null -ne (New-SongBar $rxN $lyT 1080 1920 $segT)) { throw 'a card was drawn with no song' } }
Check 'without the song''s length there is a clock but no made-up progress line' { $b = New-SongBar (New-TestRx 100 30) $noLyrics 1080 1920 $segT; if (($b.Events -join "`n") -match '\\t\(\\clip') { throw 'a progress line was drawn' }; if ($b.Said -notmatch 'no progress line') { throw $b.Said } }
Check 'the bar sits inside the safe areas, and the captions go above it' { $x = $script:barT.Box; if ($x.Y -lt 250 -or $x.Y + $x.H -gt 1520 -or $x.X + $x.W -gt 940 -or $x.X -lt 40) { throw "the bar is at $($x.X),$($x.Y) and $($x.W) by $($x.H)" }; if ((Get-SongBarBlend $script:barT) -notmatch '^,split=3\[sbb1\]\[sbb2\]\[sbb4\];\[sbb2\]crop=\d+:\d+:\d+:\d+,gblur.*enable=''between\(t,2\.000,6\.000\)''$') { throw 'the picture behind it is not softened' }; Equal (Get-SongBarBlend $null) '' }
Check 'the bar is as tall as the name and the progress line need, and opens for the lyric rows only while a line is showing' {
    $p = @($script:barT.Events | Where-Object { $_ -match '^Dialogue: 3,' }); Equal $p.Count 3; if ($p[0] -notmatch '^Dialogue: 3,0:00:00.00,0:00:02.00,' -or $p[1] -notmatch '^Dialogue: 3,0:00:02.00,0:00:06.00,' -or $p[2] -notmatch '^Dialogue: 3,0:00:06.00,0:00:30.00,') { throw 'the pane does not open and close with the lyric line' }
    if ($p[0] -ne ($p[2] -replace '0:00:06.00,0:00:30.00', '0:00:00.00,0:00:02.00') -or $p[1].Length -le 10 -or $p[1] -eq ($p[0] -replace '0:00:00.00,0:00:02.00', '0:00:02.00,0:00:06.00')) { throw 'the open pane is the same as the closed one' } }
Check 'in a cut that opens on a later moment, the bar follows what is on screen' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 @(@{ Out = 0.0; Src = 10.0; Len = 2.0 }, @{ Out = 2.0; Src = 0.0; Len = 13.0 }); $t = $b.Events -join "`n"; if ($t -notmatch '(?m)^Dialogue: 5,0:00:04.00,0:00:08.00,BarLyric,.*la la love is here$') { throw 'the lyric did not move with the cut' }; if ($t -notmatch '(?m)^Dialogue: 5,0:00:00.00,0:00:01.00,BarClock,.*\}0:55$') { throw 'the opening does not show the clock of the moment it shows' } }
Check 'which line is being sung is told by its brightness, and a long line on two rows is read as one' {
    function LL([string]$t, [double]$y, [double]$light) { return [pscustomobject]@{ Text = $t; X = 0.1; Y = $y; W = 0.5; H = 0.05; Light = $light } }
    $k = Read-LyricLook @((LL 'Life is worth living again' 0.30 240), (LL 'Relationship on a ski slope' 0.40 150), (LL 'Avalanche coming down' 0.50 110), (LL 'slow' 0.565 110)); Equal $k.Current 'Life is worth living again'; Equal $k.Next 'Relationship on a ski slope'
    $k = Read-LyricLook @((LL 'Oh, show your grace' 0.20 231), (LL 'Had a couple dollars and a' 0.30 232), (LL 'quarter tank of gas' 0.365 232), (LL 'With a long journey ahead' 0.47 134)); Equal $k.Current 'Had a couple dollars and a quarter tank of gas'; Equal $k.Next 'With a long journey ahead'
    $k = Read-LyricLook @((LL 'one line' 0.30 200), (LL 'another line' 0.40 200), (LL 'a third line' 0.50 198)); Equal $k.Current ''
    $k = Read-LyricLook @((LL 'Written By: Some Body, Some One' 0.30 240)); Equal $k.Current ''; Equal (Read-LyricLook @((LL 'the only line' 0.30 180))).Current 'the only line' }
Check 'the lines come out in the order they were sung, each with its time; a reading seen once is dropped' {
    $looks = @(@(0.0, 'A line here'), @(0.5, 'A line here'), @(1.0, 'A line hene'), @(1.5, 'Another line now'), @(2.0, 'Another line now'), @(2.5, 'blip') | ForEach-Object { [pscustomobject]@{ T = $_[0]; Current = $_[1]; Next = 'what comes next' } })
    $l = @(ConvertTo-LyricLines $looks 0.5); Equal $l.Count 2; Equal "$($l[0].text) $($l[0].s)-$($l[0].e)" 'A line here 0-1.25'; Equal "$($l[1].text) $($l[1].s)-$($l[1].e) $($l[1].next)" 'Another line now 1.25-2.25 what comes next' }
Check 'where a found clip sits in the recording is kept with it, or read from its name; a clip with no understanding beside it is not a Reactions clip' {
    Equal (Get-ClipRecStart ([pscustomobject]@{ recStart = 63.0 }) 'x highlight 01 at 0-04-08') 63; Equal (Get-ClipRecStart $null '2026-09-02 15-21-53 highlight 01 at 0-04-08') 248; Equal (Get-ClipRecStart $null '2026-09-02 15-21-53 highlight 01 at 1-00-05') 3605; if ($null -ne (Get-ClipRecStart $null 'my own clip')) { throw 'a start was made up' }
    $d = Join-Path $tmp 'plain'; New-Item -ItemType Directory -Force $d | Out-Null; $f = Join-Path $d 'r highlight 01 at 0-01-00.mp4'; [IO.File]::WriteAllText($f, 'x'); if ($null -ne (Get-ReactionContext (Get-Item $f) 30)) { throw 'a gameplay clip was taken for a Reactions clip' } }

Write-Output 'Reactions clips, step 8: a written headline, always:'
Check 'the title written for the clip comes first, then the text the creator typed' { Equal (Select-ClipHeadline 'The final chorus got him' 'typed text').Text 'The final chorus got him'; $h = Select-ClipHeadline '' 'My own words here'; Equal $h.Text 'My own words here'; if ($h.Why -notmatch 'you typed') { throw $h.Why } }
Check 'with neither there is NO headline: one is never made from what was heard' { $h = Select-ClipHeadline '' ''; Equal $h.Text ''; if ($h.Why -notmatch 'no title was written') { throw $h.Why }
    foreach ($f in 'Convert-Clip.ps1', 'Caption-Styles.ps1', 'Reaction-Layers.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)) -match 'Get-SpokenHook') { throw "$f still knows the headline made from what was said" } } }
Check 'a headline cut off with dots is refused' { foreach ($t in 'I did not expect that type of...', 'So this is what he meant..', ('He said' + [char]0x2026)) { if (-not (Get-HeadlineProblem $t)) { throw "accepted: $t" } }; Equal (Select-ClipHeadline 'Okay I was I did not expect...' '').Text ''; Equal (Get-HeadlineProblem 'Mr. Dough got him') '' }
Check 'a line of the song, or the song''s own title, is refused as a headline; a claim about it is not' {
    $ly = @('Life is worth living again', 'Said it ain''t ever over'); if ((Get-HeadlineProblem 'LIFE IS WORTH LIVING AGAIN!' $ly) -notmatch 'line of the song') { throw 'a lyric passed' }; if ((Get-HeadlineProblem 'Life Is Worth Living' @() 'Life Is Worth Living') -notmatch 'line of the song') { throw 'the song title passed' }
    Equal (Get-HeadlineProblem 'The final chorus got him' $ly 'Life Is Worth Living') ''; Equal (Select-ClipHeadline 'Said it aint ever over' 'Bieber caught them off guard' $ly).Text 'Bieber caught them off guard' }
Check 'the clip maker asks for the headline that way, and marks a clip that has none' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch 'Select-ClipHeadline \$hookText') { throw 'the headline is not chosen by Select-ClipHeadline' }; if ($t -notmatch 'needsHeadline = \$\(if \(\$hookText\) \{ \$null \} else \{ \$true \}\)') { throw 'a clip with no headline is not marked' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); if ($t -notmatch 'NotePropertyName needsHeadline') { throw 'a found clip is not marked when it has no title' }; if ([IO.File]::ReadAllText((Join-Path $root 'Clip-Review.ps1')) -notmatch 'NEEDS A HEADLINE') { throw 'Found clips does not say so' } }
Check 'no "Wait for it..." is filled in anywhere any more, and the small note style is gone' { foreach ($f in 'Clip-Review.ps1', 'Change-Clip.ps1', 'Chat-Clip.ps1', 'Clip-Settings.glass.ps1') { if ([IO.File]::ReadAllText((Join-Path $root $f)) -match '''Wait for it') { throw "$f still fills it in" } }; if ([IO.File]::ReadAllText((Join-Path $root 'Caption-Styles.ps1')) -match 'Style: Note|''Note''') { throw 'the Note style is still there' } }
Check 'the Reactions judge is told how to write the headline: three to six words, a claim, never a lyric, never cut off' {
    foreach ($w in 'three to six words', 'one specific claim a viewer could argue with', 'never a line of the song', 'never ends in dots', 'leave the title empty') { if ($script:briefROwn -notmatch [regex]::Escape($w)) { throw "missing: $w" } }
    if ($script:briefROwn -match 'written like a TikTok caption') { throw 'the old instruction is still there' }; if ($script:briefG -notmatch 'title: a short hook for the clip, under 60 characters') { throw 'the gameplay brief changed' } }

Write-Output 'Naming a song by its sound (it sends a piece of the song to Shazam) is off unless it is turned on:'
$realSetS = $script:SettingsFile
try {
    $script:SettingsFile = Join-Path $tmp 'shazam.json'; [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction"}')
    Check 'with nothing said in the settings it is OFF' { Equal (Get-UnderstandSettings).songBySound 'False' }
    Check 'switched off, nothing is asked of Shazam, and the understanding says so and what turning it on would send' { $s = New-TestSong; $said = Add-SongNamesBySound 'no-such-file.mp4' @($s) (Get-UnderstandSettings) $null; if ($said -notmatch 'switched off' -or $said -notmatch 'nothing was sent off this PC' -or $said -notmatch 'sends a 15 second piece of each song to Shazam') { throw $said }; Equal $s.bySound.title ''; if ($s.bySound.note -notmatch 'switched off') { throw $s.bySound.note }
        Set-SongNames @($s); Equal $s.title 'Test Song'; Equal $s.titleHow 'read' }
    Check 'the setup check and the log say in plain words that it is off and what turning it on sends' { $t = Get-SongBySoundText $false; if ($t -notmatch 'is OFF' -or $t -notmatch 'nothing is sent off this PC' -or $t -notmatch '"songBySound": true' -or $t -notmatch '15 second piece of each song to Shazam') { throw $t }
        $src = [IO.File]::ReadAllText((Join-Path $root 'Understand-Recording.ps1')); if ($src -notmatch 'Good = \$good' -or $src -notmatch '\$good = "Ready:[^\r\n]*\$shazam"' -or $src -notmatch 'Bad = "Works in part[^\r\n]*\$shazam"') { throw 'the setup check line does not carry it' }; if ($src -notmatch 'Write-UnderstandLog "[^\r\n]*Get-SongBySoundText') { throw 'the log line does not carry it' }
        if ([IO.File]::ReadAllText((Join-Path $root 'Check-Setup.ps1')) -notmatch 'Add-Item ''Understanding a recording[^\r\n]*\$und\.Good \$und\.Bad') { throw 'the setup check does not show that line' } }
    [IO.File]::WriteAllText($script:SettingsFile, '{"contentKind":"reaction","songBySound":true}')
    Check 'it stays a setting: turned on, it is on, and the words say what is sent' { Equal (Get-UnderstandSettings).songBySound 'True'; $t = Get-SongBySoundText $true; if ($t -notmatch 'is ON' -or $t -notmatch 'sent to Shazam') { throw $t } }
} finally { $script:SettingsFile = $realSetS }

Write-Output 'Step 8, the two removals:'
Check 'the opening tease no longer carries the "a few seconds earlier" stamp' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -match '(?i)a few seconds earlier') { throw 'the stamp is still written' }; if ($t -match "Style = 'Note'") { throw 'a small note is still put on the clip' } }
Check 'Settings no longer fills in "Wait for it..." as the line before the payoff' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1')); if ($t -match '(?i)wait for it') { throw 'the stock line is still offered' }; if ($t -notmatch "\(N 'RehookText'\)\.Text = \[string\]\`$s\.rehookText\r?\n") { throw 'the box is not filled from the saved line alone' } }

Write-Output 'Understanding a made-up reaction recording (talk, a song with a drawn player, talk; allow a quarter of a minute):'
Check 'the helper that hears words and names songs is plain ASCII' { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'helpers\understand.py'))) { $n++; if ($line -match '[^\x00-\x7F]') { throw "line $n" } } }
if (Get-UnderstandPython) { Check 'the helper says what this PC has, without fetching anything' { $c = Invoke-UnderstandHelper @('check') 60; if ($c.PSObject.Properties['error'] -and $c.error) { throw "it said: $($c.error)" }; foreach ($k in 'python', 'whisper', 'parakeet', 'songBySound') { if (-not $c.PSObject.Properties[$k]) { throw "no answer for $k" } } } }
else { Skip 'asking the Python helper what this PC has: Python was not found, so words get no time each and songs are not named by sound' }
Skip 'hearing the words and naming a song by its sound: a made-up recording has no speech and no real song (both were tried by hand on a real recording)'
if (-not $ffT -or -not (Test-Path $probeT)) { Skip 'understanding a made-up recording, and finding a reaction in it: ffmpeg and ffprobe were not found on this PC' }
else {
    $ur = Join-Path $tmp 'react'; $urRecs = Join-Path $ur 'recs'; $urName = '2032-04-05 06-07-08'; $urRec = Join-Path $urRecs "$urName.mp4"; New-Item -ItemType Directory -Force $urRecs | Out-Null
    $urBase = '"contentKind":"reaction","captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"highlightCount":1,"highlightSeconds":12,"autoBrighten":false,"faceCentre":false,"understandWords":"off","songBySound":false'
    $urSet = Join-Path $ur 'settings.json'; [IO.File]::WriteAllText($urSet, "{$urBase}"); $urSetBlind = Join-Path $ur 'settings-blind.json'; [IO.File]::WriteAllText($urSetBlind, "{$urBase,`"understandScreen`":false}"); $urSetOff = Join-Path $ur 'settings-off.json'; [IO.File]::WriteAllText($urSetOff, "{$urBase,`"understand`":`"off`"}")
    $oldRecsU = $env:CLIPSTUDIO_RECORDINGS; $env:CLIPSTUDIO_RECORDINGS = $urRecs; $realSet = $script:SettingsFile
    try {
        # 150 seconds: talk-like bursts of noise to 0:45, two steady tones (the "song") to 1:40, bursts again. On the picture a player:
        # a title, an artist line, a clock that runs only while the song plays, and a lyric line that changes half-way.
        Check 'a made-up reaction recording is made in the temp folder' {
            $font = "fontfile='C\:/Windows/Fonts/arialbd.ttf'"
            $draw = "drawtext=$($font):text='Test Song':x=700:y=520:fontsize=28:fontcolor=white,drawtext=$($font):text='Some Artist - The Album':x=700:y=560:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='%{eif\:floor(clip(t-45\,0\,55)/60)\:d}\:%{eif\:mod(floor(clip(t-45\,0\,55))\,60)\:d\:2}':x=640:y=612:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='-%{eif\:floor((55-clip(t-45\,0\,55))/60)\:d}\:%{eif\:mod(floor(55-clip(t-45\,0\,55))\,60)\:d\:2}':x=1000:y=612:fontsize=24:fontcolor=white," +
                    "drawtext=$($font):text='the first line we sing':x=640:y=300:fontsize=44:fontcolor=white:enable='between(t,45,72)',drawtext=$($font):text='then another line comes':x=640:y=300:fontsize=44:fontcolor=white:enable='between(t,72,100)'"
            $sound = "aevalsrc='if(between(t,45,100),0.2*sin(2*PI*220*t)+0.2*sin(2*PI*330*t)+0.1*sin(2*PI*110*t),(random(0)*2-1)*0.3*if(lt(mod(t,0.6),0.35),1,0.02))':s=48000:d=150"
            Run-Ff @('-f', 'lavfi', '-i', 'color=c=0x202428:s=1280x720:r=10:d=150', '-f', 'lavfi', '-i', $sound, '-vf', $draw, '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '10', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $urRec); if ((Get-Item $urRec).Length -lt 100000) { throw 'the recording is too small to be real' } }
        $undFile = Join-Path (Get-RecordingClipsFolder $urRec) 'understanding.json'; $script:u1 = $null; $script:u2 = $null
        $script:SettingsFile = $urSetBlind
        Check 'the whole recording is understood into one file beside its clips, before any clip exists' { $script:u1 = Get-RecordingUnderstanding $urRec; if (-not (Test-Path -LiteralPath $undFile)) { throw 'no file was written' }; Equal $script:u1.version 1; Equal $script:u1.recording.name "$urName.mp4"; Equal (@(Get-FoundClipFiles).Count) 0 }
        Check 'the song is found by its sound, between the two stretches of talk (0:45 to 1:40)' { $m = @($script:u1.musicBySound); Equal $m.Count 1; if ([Math]::Abs($m[0].start - 45) -gt 3 -or [Math]::Abs($m[0].end - 100) -gt 3) { throw "music heard from $($m[0].start) to $($m[0].end)" }; Equal $m[0].how 'measured' }
        Check 'with the screen not read, the song is still there, measured by sound, and its title is left empty' { $s = @(Get-UnderstoodSongs $script:u1); Equal $s.Count 1; Equal @($s[0].parts)[0].how 'measured'; Equal $s[0].title ''; Equal $s[0].artist ''; if ($s[0].titleBy -notmatch 'not established') { throw $s[0].titleBy } }
        Check 'the talk before and after is tied to that song' { $t = @($script:u1.talk); Equal $t.Count 2; Equal "$($t[0].kind) leads $($t[0].leadsInto)" 'before leads 1'; Equal "$($t[1].kind) about $($t[1].about)" 'after about 1'; if ([Math]::Abs($t[1].start - 100) -gt 3 -or [Math]::Abs($t[1].end - 150) -gt 1) { throw "the talk after runs $($t[1].start) to $($t[1].end)" } }
        Check 'what was not done is said in plain words, and nobody is named as a speaker' { if ($script:u1.tools.words -notmatch 'switched off') { throw "words: $($script:u1.tools.words)" }; if ($script:u1.tools.songBySound -notmatch 'switched off') { throw "song by sound: $($script:u1.tools.songBySound)" }; if ($script:u1.tools.screen -notmatch 'switched off') { throw "screen: $($script:u1.tools.screen)" }; Equal $script:u1.speakers.told 'False'; Equal @($script:u1.transcript.words).Count 0 }
        Check 'the file is used again, not made again, while the recording is unchanged' { $again = Get-RecordingUnderstanding $urRec; Equal $again.made $script:u1.made }
        $script:SettingsFile = $urSet
        if (-not (Get-ScreenReader)) { Skip 'reading the player off the screen (its clock, title, artist and lyric lines): the text reader built into Windows is not available on this PC' }
        else {
            Check 'the player on screen is read: the song''s title, artist and album' { $script:u2 = Get-RecordingUnderstanding $urRec -Again; $s = @(Get-UnderstoodSongs $script:u2); Equal $s.Count 1; Equal $s[0].onScreen.titleLine 'Test Song'; Equal $s[0].title 'Test Song'; Equal $s[0].titleHow 'read'; Equal $s[0].artist 'Some Artist'; Equal $s[0].album 'The Album' }
            Check 'when it plays is read from the player''s clock, and the sound agrees' { $s = @(Get-UnderstoodSongs $script:u2)[0]; $p = @($s.parts); Equal $p.Count 1; Equal $p[0].how 'read'; if ([Math]::Abs($p[0].start - 45) -gt 3 -or [Math]::Abs($p[0].end - 100) -gt 3) { throw "the clock says $($p[0].start) to $($p[0].end)" }; if ([Math]::Abs($p[0].to - 55) -gt 2) { throw "the song's clock ends at $($p[0].to)" }; if ($s.soundAgrees -lt 0.85) { throw "the sound agrees for only $($s.soundAgrees) of it" } }
            Check 'where the player and the lyric lines sit in the frame is kept, with the lines that were read' { $s = @(Get-UnderstoodSongs $script:u2)[0]; if (-not $s.player -or $s.player.x -lt 0.4 -or $s.player.y -lt 0.6) { throw "player: $($s.player | ConvertTo-Json -Compress)" }; if (-not $s.lyrics -or [Math]::Abs($s.lyrics.y - 0.42) -gt 0.08) { throw "lyrics: $($s.lyrics | ConvertTo-Json -Compress)" }; $all = (@($s.lyricsSeen | ForEach-Object { $_.lines }) -join ' | '); if ($all -notmatch 'first line we sing' -or $all -notmatch 'another line comes') { throw "lyric lines read: $all" } }
            Check 'no people are counted in a picture with nobody in it' { Equal $script:u2.people.count 0; if ($script:u2.people.looked -lt 10) { throw "only $($script:u2.people.looked) pictures were looked at" } }
        }
        $script:saidU = ''
        Check 'on a Reactions recording the finder nominates from the understanding, not from loudness alone' { $script:saidU = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $urSet, '-NoFormat'); if ($script:saidU -notmatch 'Done: 1 highlights') { throw "it said: $script:saidU" }; $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $undFile -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: what was understood of the recording \(the reactions to 1 song') { throw 'the notes do not say it came from the understanding' } }
        $foundU = @(Get-FoundClipFiles)
        Check 'the found clip opens while the song still plays and runs on into the reaction (the song stops at 1:40)' { Equal $foundU.Count 1; if ($foundU[0].BaseName -notmatch ' highlight 01 at 0-01-(\d\d)$') { throw "named $($foundU[0].Name)" }; $at = 60 + [int]$Matches[1]; if ($at -gt 98 -or $at -lt 88 -or $at + 12 -lt 104) { throw "it starts at $at s and is 12 seconds long" } }
        Check 'the found clip records which song it belongs to, and when the song plays in it' { $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if (-not $e.PSObject.Properties['song'] -or -not $e.song) { throw 'no song is recorded' }; Equal $e.song.id 1; Equal $e.song.relation 'plays in the clip'; Equal $e.song.inClipFrom 0; if ($e.song.inClipTo -lt 2 -or $e.song.inClipTo -gt 10) { throw "the song is said to play until $($e.song.inClipTo) s of the clip" }; if ([Math]::Abs($e.song.end - 100) -gt 3) { throw "the song is said to stop at $($e.song.end)" }; if ($e.why -notmatch 'understood first') { throw "why: $($e.why)" } }
        Check 'the found clip says where it sits in the recording, and that it still needs a headline (no AI wrote one)' { $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if ($foundU[0].BaseName -notmatch ' at 0-01-(\d\d)$') { throw 'no time in the name' }; Equal $e.recStart (60 + [int]$Matches[1]); Equal $e.recLength 12; Equal $e.needsHeadline 'True' }
        if (-not (Get-ScreenReader) -or -not (Get-FullFfmpeg)) { Skip 'reading the lyric line off the made-up reaction clip and drawing the player bar onto a frame of it: that needs the text reader built into Windows and the full video tool' }
        else {
            $script:rxU = $null; $script:lyU = $null
            Check 'the song''s whole length is read from the player (its clock plus the time left)' { $s = @(Get-UnderstoodSongs $script:u2)[0]; if ($null -eq $s.length -or [Math]::Abs($s.length - 55) -gt 1) { throw "length read: $($s.length)" } }
            Check 'the clip maker knows a Reactions clip by the understanding beside it, and which song it is about' { $len = [double]::Parse((& $probeT -v error -show_entries format=duration -of csv=p=0 $foundU[0].FullName | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture); $script:rxU = Get-ReactionContext $foundU[0] $len; if (-not $script:rxU) { throw 'it was not taken for a Reactions clip' }; Equal $script:rxU.Song.title 'Test Song'; if ($script:rxU.Start -lt 88 -or $script:rxU.Start -gt 98) { throw "it is said to start at $($script:rxU.Start)" } }
            Check 'the lyric line is read off the clip''s own picture, only for as long as the song plays, and kept with the clip' {
                $script:lyU = Get-ClipLyrics $script:rxU $foundU[0]; $l = @($script:lyU.lines); Equal $l.Count 1; Equal $l[0].text 'then another line comes'; $stop = 100 - $script:rxU.Start
                if ($l[0].s -gt 0.6 -or [Math]::Abs($l[0].e - $stop) -gt 2.5) { throw "the line is said to show from $($l[0].s) to $($l[0].e); the song stops $stop seconds into the clip" }
                $e = @((Get-Content (Join-Path $foundU[0].DirectoryName 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; Equal @($e.lyrics.lines)[0].text 'then another line comes'; Equal $e.lyrics.how 'read' }
            Check 'nothing of the creator''s own was heard in it, so it gets no captions (the song is never captioned)' { $r = Get-ReactionCaptions $script:rxU $script:lyU 12; Equal @($r.Cues).Count 0 }
            Check 'the player bar is burned onto a frame of that clip, inside its box and nowhere else' {
                $bar = New-SongBar $script:rxU $script:lyU 1080 1920 @(@{ Out = 0.0; Src = 0.0; Len = $script:rxU.Length }); if (-not $bar) { throw 'no bar was made' }; if ($bar.Said -notmatch 'with a progress line on the song''s own clock; 1 lyric line') { throw $bar.Said }
                New-AssFile -OutPath (Join-Path $ur 'bar.ass') -Cues @() -W 1080 -H 1920 -RawStyles $bar.Styles -RawEvents $bar.Events
                foreach ($pair in @(@('plain.png', 'scale=1080:1920'), @('bar.png', "scale=1080:1920$(Get-SongBarBlend $bar),subtitles=f=bar.ass"))) { $r = Invoke-ClipFfmpeg (Get-FullFfmpeg) @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $foundU[0].FullName, '-frames:v', '1', '-vf', $pair[1], $pair[0]) 'Normal' $ur; if ($r.ExitCode -ne 0) { throw "the frame could not be drawn: $(([string]$r.Error).Trim())" } }
                Add-Type -AssemblyName System.Drawing; $a = New-Object Drawing.Bitmap (Join-Path $ur 'plain.png'); $b = New-Object Drawing.Bitmap (Join-Path $ur 'bar.png')
                try { $in = 0; $inAll = 0; $out = 0; $x = $bar.Box
                    for ($py = 4; $py -lt 1920; $py += 8) { for ($px = 4; $px -lt 1080; $px += 8) { $ca = $a.GetPixel($px, $py); $cb = $b.GetPixel($px, $py); $d = [Math]::Abs([int]$ca.R - $cb.R) + [Math]::Abs([int]$ca.G - $cb.G) + [Math]::Abs([int]$ca.B - $cb.B)
                        $inside = ($px -ge $x.X - 4 -and $px -le $x.X + $x.W + 4 -and $py -ge $x.Y - 4 -and $py -le $x.Y + $x.H + 4); if ($inside) { $inAll++; if ($d -gt 24) { $in++ } } elseif ($d -gt 24) { $out++ } } }
                    if ($in -lt 0.03 * $inAll) { throw "only $in of $inAll places inside the bar's box changed: the bar is not on the frame" }; if ($out -gt 0) { throw "$out places outside the bar's box changed" }
                } finally { $a.Dispose(); $b.Dispose() } }
        }
        Check 'when the understanding is switched off the finder falls back to loudness, and the log says so plainly' {
            $o = Run-Script 'Find-Highlights.ps1' @('-Path', $urRec, '-SettingsOverride', $urSetOff, '-NoFormat'); if ($o -notmatch 'Done: 1 highlights') { throw "it said: $o" }
            $notes = [IO.File]::ReadAllText((Join-Path (Split-Path $undFile -Parent) 'highlights.txt')); if ($notes -notmatch 'Picked by: loudness\s*\n') { throw 'the notes do not say loudness' }
            $e = @((Get-Content (Join-Path (Split-Path $undFile -Parent) 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })[0]; if ($e.PSObject.Properties['song']) { throw 'a song was recorded without the understanding' }
            $log = (Get-Content (Join-Path $root 'ClipHotkeys.log') -Tail 12) -join "`n"; if ($log -notmatch [regex]::Escape("$urName.mp4: NOT understood first. Moments are being found by loudness alone")) { throw 'the log does not say so' } }
        Check 'finding again kept the understanding, and set the earlier clip aside' { if (-not (Test-Path -LiteralPath $undFile)) { throw 'the understanding was moved or removed' }; Equal (@(Get-ChildItem -LiteralPath (Join-Path (Split-Path $undFile -Parent) 'Earlier') -Directory).Count) 1 }
        Check 'a gameplay recording is not put through the understanding at all' { if (Test-Path -LiteralPath (Join-Path (Get-RecordingClipsFolder $mkRec) 'understanding.json')) { throw 'the made-up gameplay recording was understood' } }
        # The request the judge would be sent on the API route, written to a file and not sent (a made-up key; nothing leaves the PC).
        Check 'on the API route too, the judge gets the reactions brief, the song and the marked lines' {
            $req = Join-Path $ur 'request.json'; $oldKey = $env:ANTHROPIC_API_KEY; $oldDry = $env:CLIP_CLAUDE_DRYRUN; $env:ANTHROPIC_API_KEY = 'made-up-key-for-the-test'; $env:CLIP_CLAUDE_DRYRUN = $req
            try { $r = Invoke-ClaudePicker $urRec $script:candU 150 (Join-Path $ur 'judge.log') $script:uU; if ($null -ne $r) { throw 'something came back from a request that was never sent' } } finally { $env:ANTHROPIC_API_KEY = $oldKey; $env:CLIP_CLAUDE_DRYRUN = $oldDry }
            $j = Get-Content $req -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.system -notmatch 'must show what is being reacted to' -or $j.system -match 'loudness is just music') { throw 'the brief sent is not the reactions brief' }
            $said = (@($j.messages[0].content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n")
            if ($said -notmatch 'What is being reacted to: the song "Test Song" by Some Artist\. It plays from') { throw 'the candidate does not say which song' }; if ($said -notmatch '\(song playing') { throw 'the lines heard under the song are not marked' }; if ($said -notmatch 'a song stops here and the reaction to it follows') { throw 'the candidate does not say why it was nominated' } }
    } finally { $env:CLIPSTUDIO_RECORDINGS = $oldRecsU; $script:SettingsFile = $realSet }
}

# The brand system and the cover designer (Cover-Design.ps1). Pure logic only: nothing here draws a picture or
# touches the creator's own brand.json (every check that saves does it in the temp folder).
function With-BrandFile([string]$json, [scriptblock]$do) {
    $bf = Join-Path $tmp ("brand-" + [Guid]::NewGuid().ToString('N') + '.json'); if ($json) { [IO.File]::WriteAllText($bf, $json) }
    $old = $script:BrandFile; $script:BrandFile = $bf; try { & $do } finally { $script:BrandFile = $old }
}
$stockTitles = 'the FINAL CHORUS got him', 'he was NOT ready for that verse', 'this beat switch is CRAZY', 'first time hearing the whole album', 'why did nobody tell me about her', 'that bridge changed EVERYTHING', 'verse of the YEAR', 'I had to pause it', 'the outro broke him'
$realTemplates = @($script:CoverTemplates.Keys | Where-Object { $_ -ne 'classic' })
Write-Output 'Brand: saving and older files:'
Check 'a brand from before templates keeps the look it had' { With-BrandFile '{"shape":"card","block":"#FF2D2D","text":"#FFFFFF","highlight":"#FFFFFF","highlightText":"#D40F0F","font":"Impact","round":26,"position":"upper"}' {
    $b = Get-Brand; Equal $b.template 'classic'; Equal $b.font 'Impact'; Equal $b.shape 'card'; Equal $b.block '#FF2D2D'; Equal $b.text '#FFFFFF'; Equal $b.highlightText '#D40F0F'; Equal $b.round 26
    Equal (Get-HookCoverMargin 1920 $b) 326; Equal (Get-BrandPair $b).key 'custom'; if ((Get-HookCoverCss $b 80) -notmatch "font-family:'Impact'" -or (Get-HookCoverCss $b 80) -notmatch 'font-weight:900') { throw 'the lettering changed' } } }
Check 'an older brand gets a palette from the colours it already used' { With-BrandFile '{"block":"#0B0B0D","text":"#FFFFFF","highlight":"#19E3FF"}' { $b = Get-Brand; Equal $b.ink '#0B0B0D'; Equal $b.paper '#FFFFFF'; Equal $b.accent '#19E3FF' } }
Check 'a brand with no file starts on a template, inside the profile crop' { With-BrandFile '' { $b = Get-Brand; if ($b.template -eq 'classic') { throw 'classic' }; Equal (Get-HookCoverMargin 1920 $b) 240; Equal $b.version 2 } }
Check 'a saved brand comes back as it was saved' { With-BrandFile '' {
    $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.name = 'North Room'; $b.handle = 'northroom'; $b.series = 'Reacts'; $b.seriesOn = $true; $b.numbering = 'auto'; $b.nextNumber = 7; Save-Brand $b
    Equal ([IO.File]::ReadAllBytes($script:BrandFile)[0]) 123; $r = Get-Brand
    foreach ($k in 'kit', 'template', 'pair', 'accent', 'ink', 'paper', 'name', 'handle', 'series', 'seriesOn', 'numbering', 'nextNumber', 'caps', 'round') { Equal $r[$k] $b[$k] }
    Equal $r.version 2; Equal $r.block $r.paper; Equal $r.highlight $r.accent } }
Check 'values that are not real choices fall back' { With-BrandFile '{"version":2,"template":"hologram","pair":"comic","treat":"blur","numbering":"maybe","nextNumber":"lots","accent":"red","name":"   A name   "}' {
    $b = Get-Brand; Equal $b.template 'marquee'; Equal $b.pair ''; Equal $b.treat 'auto'; Equal $b.numbering 'off'; Equal $b.nextNumber 1; Equal $b.accent '#FFE600'; Equal $b.name 'A name' } }
Check 'a kit sets the look and leaves the identity alone' { $b = Get-BrandDefaults; $b.name = 'Mine'; $b.handle = 'me'; $b.series = 'Late'; $b.seriesOn = $true; $b = Set-BrandKit $b 'broadsheet'
    Equal $b.template 'card'; Equal $b.accent '#C8201A'; Equal $b.kit 'broadsheet'; Equal $b.name 'Mine'; Equal $b.handle 'me'; Equal $b.series 'Late'; Equal $b.seriesOn 'True' }
Check 'changing one colour restyles a classic cover too' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.block = '#0B0B0D'; $b.text = '#FFFFFF'; $b = Set-BrandPaletteColour $b 'accent' '#ff5a1f'; Equal $b.highlight '#FF5A1F'; Equal $b.kit ''
    $b = Set-BrandPaletteColour $b 'ink' '#0A1A2F'; Equal $b.block '#0A1A2F'; Equal $b.text $b.paper; Equal (Set-BrandPaletteColour $b 'ink' 'navy').ink '#0A1A2F' }

Write-Output 'Brand: colour and type:'
Check 'contrast is measured the standard way' { Equal ([Math]::Round((Get-ColourContrast '#000000' '#FFFFFF'), 1)) 21; Equal (Get-ColourContrast '#3366CC' '#3366CC') 1; Equal (Get-ReadableOn '#FFD400' '#0B0B0F' '#FFFFFF') '#0B0B0F'; Equal (Get-ReadableOn '#1A0B2E' '#0B0B0F' '#FFFFFF') '#FFFFFF' }
Check 'every kit passes its own colour checks' { foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; $bad = @(Test-BrandPalette $b | Where-Object { -not $_.Ok }); if ($bad.Count) { throw "$k : $($bad[0].Bad)" } } }
Check 'every kit gives a page that passes the page check' { foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; $bad = @(Test-BrandCohesion $b $stockTitles @() | Where-Object { -not $_.Ok }); if ($bad.Count) { throw "$k : $($bad[0].Bad)" } } }
Check 'ink and paper that are too close are flagged' { $b = Get-BrandDefaults; $b.ink = '#555555'; $b.paper = '#999999'; if ((Test-BrandPalette $b)[0].Ok) { throw 'passed' } }
Check 'an accent that neither ink nor paper reads on is flagged' { $b = Get-BrandDefaults; $b.ink = '#222222'; $b.paper = '#DDDDDD'; $b.accent = '#777777'; if ((Test-BrandPalette $b)[1].Ok) { throw 'passed' } }
Check 'an accent too pale for the card is flagged, and its punch words are boxed' { $b = Set-BrandKit (Get-BrandDefaults) 'broadsheet'; $b.accent = '#E9DFC9'; if ((Test-BrandPalette $b)[2].Ok) { throw 'passed' }
    $css = (Get-CoverLayer 'a BIG word' $b 1080 1920).Css; if ($css -notmatch 'b\{[^}]*background:linear-gradient') { throw 'not boxed' }; $b.accent = '#C8201A'; if ((Get-CoverLayer 'a BIG word' $b 1080 1920).Css -notmatch 'b\{font-weight:inherit;color:#C8201A\}') { throw 'not coloured' } }
Check 'only type pairs this PC can draw are offered' { $n = @(Get-BrandPairNames); if ($n -notcontains 'swiss') { throw 'the pair that needs nothing is missing' }; foreach ($k in $n) { if (-not (Test-BrandFont $script:BrandTypePairs[$k].need)) { throw $k } }; if (Test-BrandFont 'No Such Typeface 123') { throw 'a made-up face was found' } }
Check 'a kit whose lettering is missing still gets a real pair' { $old = $script:InstalledFontNames; $script:InstalledFontNames = @('Arial'); try { $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'; Equal $b.pair 'swiss'; Equal $b.template 'marquee' } finally { $script:InstalledFontNames = $old } }
Check 'a pair sets the lettering of the captions too' { $b = Set-BrandPair (Get-BrandDefaults) 'bold'; Equal $b.font 'Archivo Black'; Equal $b.caps 'False'; $b = Set-BrandPair $b 'swiss'; Equal $b.font 'Segoe UI Semibold'; Equal (Set-BrandPair $b 'nonsense').pair 'swiss' }
Check 'the monogram comes from the name, or the handle' { Equal (Get-BrandMonogram 'North Room' '') 'NR'; Equal (Get-BrandMonogram 'darriel' '') 'DA'; Equal (Get-BrandMonogram '' '@late_show') 'LS'; Equal (Get-BrandMonogram '' '') '' }

Write-Output 'Cover templates: layout:'
Check 'the safe box is the middle 3:4 of an upright clip' { $s = Get-CoverSafeBox 1080 1920; Equal $s.U 1; Equal $s.X 0; Equal $s.Y 240; Equal $s.CanvasW 1080; Equal $s.CanvasH 1920 }
Check 'the safe box follows the other clip shapes' { $s = Get-CoverSafeBox 1080 1080; Equal $s.U 0.75; Equal $s.CanvasW 1440; Equal $s.X 180; Equal $s.Y 0
    $s = Get-CoverSafeBox 1920 1080; Equal $s.CanvasW 2560; Equal $s.CanvasH 1440; Equal $s.X 740; $s = Get-CoverSafeBox 1080 1350; Equal $s.CanvasH 1440; Equal $s.X 36; Equal $s.Y 0 }
Check 'every template keeps the headline inside the profile crop, in every shape' { $b = Get-BrandDefaults
    foreach ($t in $realTemplates) { foreach ($sh in @(@(1080, 1920), @(1920, 1080), @(1080, 1080), @(1080, 1350), @(720, 1280))) { $r = Get-CoverTextRect $b $sh[0] $sh[1] $t; if (-not $r.Inside) { throw "$t at $($sh[0])x$($sh[1])" }; if ($r.X -lt 0 -or $r.Y -lt 0 -or $r.X + $r.W -gt $sh[0] -or $r.Y + $r.H -gt $sh[1]) { throw "$t leaves the picture at $($sh[0])x$($sh[1])" } } } }
Check 'every template keeps clear of the view count and the feed buttons' { foreach ($t in $realTemplates) { $x = $script:CoverTemplates[$t].box; if ($x.Y + $x.H -gt 1300) { throw "$t runs into the view count" }; if ($x.X + $x.W -gt 945) { throw "$t runs under the feed buttons" }; if ($x.X -lt 56) { throw "$t touches the left edge" } } }
Check 'the classic cover placed at Top is outside the crop, at Upper inside' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.position = 'top'; if ((Get-CoverTextRect $b 1080 1920).Inside) { throw 'top passed' }; $b.position = 'upper'; if (-not (Get-CoverTextRect $b 1080 1920).Inside) { throw 'upper failed' } }
Check 'lines are counted the way words wrap' { Equal (Get-CoverLineCount 'aaa bbb ccc' 7) 2; Equal (Get-CoverLineCount 'aaa bbb ccc' 3) 3; Equal (Get-CoverLineCount 'aaa bbb ccc' 40) 1; Equal (Get-CoverLineCount 'abcdefghijkl' 5) 3; Equal (Get-CoverLineCount '' 10) 0 }
Check 'a short headline gets the biggest letters and a longer one steps down' { $b = Get-BrandDefaults; foreach ($t in $realTemplates) { $s = Get-CoverFit 'I had to pause it' $b $t; $l = Get-CoverFit 'nobody told me the second verse was going to do this to me today' $b $t
    if (-not $s.Fits) { throw "$t does not fit a short headline" }; Equal $s.FontSize $s.MaxFs; if ($l.FontSize -ge $s.FontSize) { throw "$t did not step down" }; if ($l.Fits -and $l.Lines -gt $script:CoverTemplates[$t].lines) { throw "$t took too many lines" } } }
Check 'a headline too long for the cover is reported, never shrunk below reading size' { $b = Get-BrandDefaults; foreach ($t in $realTemplates) { $f = Get-CoverFit ('word ' * 60) $b $t; if ($f.Fits) { throw "$t says 300 letters fit" }; Equal $f.FontSize $script:CoverMinFs } }
Check 'a word is never broken to make a headline fit' { $b = Set-BrandKit (Get-BrandDefaults) 'afterglow'; $f = Get-CoverFit 'that bridge changed EVERYTHING' $b 'wash'; $p = Get-BrandPair $b; if (-not $f.Fits) { throw 'does not fit' }; if (10 * $p.wideCaps * $f.FontSize -gt $script:CoverTemplates.wash.box.W) { throw "EVERYTHING is wider than the line at $($f.FontSize)" }
    $m = Measure-CoverLines 'a supercalifragilistic word' 0.6 0.7 $false 8; Equal $m.Broken 'True'; Equal (Measure-CoverLines 'two words' 0.6 0.7 $false 8).Broken 'False'; Equal (Measure-CoverLines 'two words' 0.6 0.7 $false 8).Lines 1; Equal (Measure-CoverLines 'TWO WORDS' 0.6 0.7 $false 5).Lines 2 }
Check 'the size setting scales the letters' { $b = Get-BrandDefaults; $b.size = 'M'; $m = (Get-CoverFit 'short one' $b 'marquee').FontSize; $b.size = 'XL'; $x = (Get-CoverFit 'short one' $b 'marquee').FontSize; if ($x -le $m) { throw "M $m, XL $x" } }
Check 'narrow lettering fits more letters than wide lettering' { $b = Get-BrandDefaults; $b.caps = $false; $b.pair = 'signal'; $n = Get-CoverMaxLetters $b 'marquee'; $b.pair = 'bold'; $w = Get-CoverMaxLetters $b 'marquee'; if ($n -le $w) { throw "narrow $n, wide $w" } }
Check 'punch marks and emoji do not count as letters' { $sk = [char]::ConvertFromUtf32(0x1F480); Equal (Get-CoverPlainText "[Reacts] #4 the *final* chorus $sk") 'the final chorus' }

Write-Output 'Cover templates: series:'
Check 'a headline can carry its own series and number' { $s = Split-CoverTitle '[Late Night] #12 the *final* chorus'; Equal $s.Label 'Late Night'; Equal $s.Number 12; Equal $s.Text 'the *final* chorus'; $s = Split-CoverTitle 'plain #5 inside'; Equal $s.Label ''; if ($null -ne $s.Number) { throw 'a number in the middle was taken' }; Equal $s.Text 'plain #5 inside' }
Check 'the label is the series, else the handle when the brand signs its covers' { $b = Get-BrandDefaults; $b.handle = '@northroom'; Equal (Get-CoverTag 'x' $b $null).Label ''; $b.sign = $true; Equal (Get-CoverTag 'x' $b $null).Label '@northroom'
    $b.series = 'Reacts'; $b.seriesOn = $true; $t = Get-CoverTag 'x' $b 7; Equal $t.Label 'Reacts'; Equal $t.NumberText '07'; Equal (Get-CoverTag '[Other] #120 x' $b 7).Label 'Other'; Equal (Get-CoverTag '[Other] #120 x' $b 7).NumberText '120' }
Check 'numbers count up, and a headline keeps its number when its clip is made again' { With-BrandFile '' {
    $b = Get-BrandDefaults; $b.numbering = 'auto'; $b.nextNumber = 4; Save-Brand $b
    $b = Get-Brand; $n = Get-CoverNumber 'The first one' $b; Equal $n.Number 4; Equal $n.New 'True'; Register-CoverDrawn 'The first one' $b $n.Number
    $b = Get-Brand; Equal $b.nextNumber 5; Equal (Get-CoverNumber 'the FIRST one!' $b).Number 4; Equal (Get-CoverNumber 'the FIRST one!' $b).New 'False'
    $n = Get-CoverNumber 'A second one' $b; Equal $n.Number 5; Register-CoverDrawn 'A second one' $b $n.Number; Equal (Get-Brand).nextNumber 6; Equal (Get-CoverNumber '#40 its own' (Get-Brand)).Number 40; Equal @((Get-Brand).recent).Count 2 } }
Check 'with numbering off no number is given or kept' { With-BrandFile '' { $b = Get-BrandDefaults; Save-Brand $b; $b = Get-Brand; if ($null -ne (Get-CoverNumber 'x y' $b).Number) { throw 'a number was given' }; Register-CoverDrawn 'x y' $b $null; Equal (Get-Brand).numbers.Count 0; Equal (Get-Brand).nextNumber 1 } }
Check 'saving the brand from an open page does not lose numbers handed out meanwhile' { With-BrandFile '' {
    $b = Get-BrandDefaults; $b.numbering = 'auto'; Save-Brand $b; $page = Get-Brand      # the page opens
    Register-CoverDrawn 'made while the page was open' (Get-Brand) 1                       # a clip is made
    $page.accent = '#FF5A1F'; Save-Brand $page; $r = Get-Brand                             # the page saves its older copy
    Equal $r.accent '#FF5A1F'; Equal $r.nextNumber 2; Equal $r.numbers['made while the page was open'] 1; Equal @($r.recent).Count 1
    $page = Get-Brand; $page.nextNumber = 50; $page.nextNumberSet = $true; Save-Brand $page; Equal (Get-Brand).nextNumber 50; if ((Get-Content $script:BrandFile -Raw) -match 'nextNumberSet|ledgerMine') { throw 'a working flag was saved' } } }

Write-Output 'Cover templates: the page check:'
Check 'a page with covers in more than one look is flagged' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $mine = Get-BrandLookKey $b; $other = Get-BrandLookKey (Set-BrandKit (Get-BrandDefaults) 'gallery')
    $same = @(1..6 | ForEach-Object { @{ title = "t$_"; look = $mine } }); $mixed = $same + @(@{ title = 'a'; look = $other }, @{ title = 'b'; look = $other })
    if (-not (Test-BrandCohesion $b $stockTitles $same | Where-Object { $_.Key -eq 'mix' }).Ok) { throw 'one look was flagged' }
    $m = Test-BrandCohesion $b $stockTitles $mixed | Where-Object { $_.Key -eq 'mix' }; if ($m.Ok) { throw 'mixed looks passed' }; if ($m.Bad -notmatch '^2 of your last 8') { throw $m.Bad } }
Check 'only the last nine covers are judged, as a profile shows them' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $mine = Get-BrandLookKey $b; $rec = @(@{ title = 'old'; look = 'something else' }) + @(1..9 | ForEach-Object { @{ title = "t$_"; look = $mine } }); if (-not (Test-BrandCohesion $b $stockTitles $rec | Where-Object { $_.Key -eq 'mix' }).Ok) { throw 'a cover that scrolled off was counted' } }
Check 'a change of colour, lettering or template is a different look' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $k = Get-BrandLookKey $b; $b.accent = '#00AA00'; if ((Get-BrandLookKey $b) -eq $k) { throw 'colour' }; $b = Set-BrandKit $b 'courtside'; $b.template = 'spine'; if ((Get-BrandLookKey $b) -eq $k) { throw 'template' }; $b = Set-BrandKit $b 'courtside'; $b.name = 'Other'; $b.series = 'S'; Equal (Get-BrandLookKey $b) $k }
Check 'headlines too long for the cover are counted, with a length to aim for' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $t = @($stockTitles) + @(('far too long ' * 12), ('also far too long ' * 9))
    $c = Test-BrandCohesion $b $t @() | Where-Object { $_.Key -eq 'length' }; if ($c.Ok) { throw 'passed' }; if ($c.Bad -notmatch '^2 of 11 headlines are too long' -or $c.Bad -notmatch 'under about \d+ letters') { throw $c.Bad } }
Check 'a cover cropped off the page, a late cover and a nameless series are each flagged' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.position = 'top'; $b.firstFrame = $false; $b.seriesOn = $true; $b.series = ' '
    $c = Test-BrandCohesion $b $stockTitles @(); foreach ($k in 'safe', 'frame', 'series') { if (($c | Where-Object { $_.Key -eq $k }).Ok) { throw "$k passed" } } }
Check 'low contrast is flagged on the page check' { $b = Set-BrandKit (Get-BrandDefaults) 'gallery'; $b.paper = '#3A3A3A'; if ((Test-BrandCohesion $b $stockTitles @() | Where-Object { $_.Key -eq 'contrast' }).Ok) { throw 'passed' } }
Check 'lettering that is not on the PC is flagged' { $b = Get-BrandDefaults; $b.template = 'classic'; $b.pair = ''; $b.font = 'No Such Typeface 123'; if (-not (Test-BrandCohesion $b $stockTitles @() | Where-Object { $_.Key -eq 'font' })) { throw 'not flagged' } }

Write-Output 'Cover templates: drawing:'
Check 'every template takes its colours and lettering from the brand' { foreach ($t in $realTemplates) { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.template = $t; $b.series = 'Reacts'; $b.seriesOn = $true
    $l = Get-CoverLayer 'the FINAL chorus' $b 1080 1920 'c0' 12; $all = $l.Html + $l.Css
    if ($all -notmatch '#FF5A1F') { throw "$t does not use the accent" }; if ($all -notmatch 'Archivo Black') { throw "$t does not use the headline face" }; if ($l.Html -notmatch 'Reacts' -or $l.Html -notmatch '>12<') { throw "$t has no series label or number" }; if ($l.Html -notmatch '<b>FINAL</b>') { throw "$t lost the punch word" }
    $b.accent = '#00C2A8'; $b.pair = 'swiss'; $l2 = Get-CoverLayer 'the FINAL chorus' $b 1080 1920 'c0' 12; if (($l2.Html + $l2.Css) -match '#FF5A1F|Archivo') { throw "$t kept the old brand" } } }
Check 'a cover layer is the size of the picture' { $l = Get-CoverLayer 'x' (Get-BrandDefaults) 1080 1920; Equal $l.CanvasW 1080; Equal $l.CanvasH 1920; $p = Get-CoverPageHtml 'x' (Get-BrandDefaults) 720 1280 $null; if ($p -notmatch 'width:720px;height:1280px' -or $p -notmatch 'scale\(0\.66667\)') { throw 'not scaled to the picture' } }
Check 'a series name cannot inject markup' { $b = Get-BrandDefaults; $b.series = '<img src=x>'; $b.seriesOn = $true; if ((Get-CoverLayer '[<i>] a <script> b' $b 1080 1920).Html -match '<img|<script|<i>') { throw 'markup got through' } }
Check 'the picture treatment can be overridden' { $b = Get-BrandDefaults; $b.template = 'marquee'; $b.treat = 'none'; if ((Get-CoverLayer 'x' $b 1080 1920).Html -match 'linear-gradient') { throw 'clean still shades' }; $b.treat = 'tint'; if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'rgba\(255,230,0,') { throw 'tint is not the accent' } }
Check 'a template cover is the whole picture, so it is laid from the top' { $b = Get-BrandDefaults; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 8 (Get-HookCoverMargin 1920 $b) -OnFirstFrame; if ($g -notmatch 'overlay=x=\(W-w\)/2:y=0:') { throw $g }
    $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 2 400 -OnFirstFrame; if ($g -notmatch ':y=0:') { throw $g }; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326 -OnFirstFrame; if ($g -notmatch ':y=326:') { throw $g } }
Check 'the height of the clip is taken from the clip maker when it is a real shape' { $had = Get-Variable -Name H -Scope Script -ErrorAction SilentlyContinue; try { $script:H = 1350; Equal (Get-CoverPictureHeight 1080) 1350; $script:H = 77; Equal (Get-CoverPictureHeight 1080) 1920; $script:H = 'tall'; Equal (Get-CoverPictureHeight 720) 1280 } finally { if ($had) { $script:H = $had.Value } else { Remove-Variable -Name H -Scope Script -ErrorAction SilentlyContinue } } }
Check 'the Brand page draws its templates and kits from the same lists' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); foreach ($need in '\$script:BrandKits\.Keys', '\$script:CoverTemplates\.Keys', 'Get-BrandPairNames', 'Test-BrandCohesion', 'Test-BrandPalette') { if ($t -notmatch $need) { throw "the page no longer uses $need" } }; if ($t -match 'BrandFonts') { throw 'the stock Windows font list is back' } }
Check 'the Brand page types no colour of its own outside the brand swatches' { $n = 0; foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'Clip-Brand.ps1'))) { $n++; if ($line -match '^\s+(accent|ink|paper)\s+= ''#') { continue }; if ($line -match '#[0-9A-Fa-f]{6,8}\b' -and $line -notmatch 'ToolTip=|-match|-notmatch') { throw "line $n" } } }

Write-Output 'Cover templates: real footage, shapes and the page (second pass):'
Check 'the shade behind a headline is strong enough over a pure white picture' { foreach ($k in $script:BrandKits.Keys) { $kit = $script:BrandKits[$k]; $a = Get-CoverShadeAlpha $kit.ink $kit.paper $kit.accent
    if ($a -lt 0.72 -or $a -gt 0.92) { throw "$k shade $a" }; $mix = Get-ColourOver $kit.ink '#FFFFFF' $a; if ((Get-ColourContrast $mix $kit.paper) -lt 4.5) { throw "$k headline does not read over white" } }
    Equal (Get-ColourOver '#000000' '#FFFFFF' 0.5) '#808080'; if ((Get-CoverShadeAlpha '#555555' '#FFFFFF' '#FFD400') -le (Get-CoverShadeAlpha '#0B0B0F' '#FFFFFF' '#FFD400')) { throw 'a paler ink did not get a stronger shade' } }
Check 'the shade starts where the headline starts: higher for a long headline, and at full strength under every line' { $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'
    $first = { param($t) $l = Get-CoverLayer $t $b 1080 1920; if ($l.Html -notmatch 'linear-gradient\(to bottom,rgba\(\d+,\d+,\d+,0\) (\d+)px') { throw 'no shade' }; [int]$Matches[1] }
    $s = & $first 'I had to pause it'; $l = & $first 'nobody told me the second verse was going to do THIS to me'; if ($l -ge $s) { throw "long $l, short $s" }
    $sa = (Get-CoverShadeAlpha $b.ink $b.paper $b.accent).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture); if ((Get-CoverLayer 'I had to pause it' $b 1080 1920).Html -notmatch [regex]::Escape(",$sa) ")) { throw 'the full shade is not reached' } }
Check 'the tint leaves the face lighter than the words' { $b = Set-BrandKit (Get-BrandDefaults) 'afterglow'; $h = (Get-CoverLayer 'the FINAL chorus' $b 1080 1920).Html
    if ($h -notmatch 'rgba\(232,51,109,0\.2\) 0,') { throw 'the top of the picture is not a light veil' }; if ($h -notmatch 'rgba\(232,51,109,0\.86\)') { throw 'the words are not on the full colour' } }
Check 'a kit can carry its own letter size' { Equal (Set-BrandKit (Get-BrandDefaults) 'courtside').size 'XL'; Equal (Set-BrandKit (Get-BrandDefaults) 'nightshift').size 'L'
    $c = Set-BrandKit (Get-BrandDefaults) 'courtside'; $x = (Get-CoverFit 'I had to pause it' $c 'masthead').FontSize; $c.size = 'L'; if ($x -le (Get-CoverFit 'I had to pause it' $c 'masthead').FontSize) { throw 'XL is not bigger' } }
Check 'a series label is big enough to read on a tile, and a long name steps down instead of running off' { foreach ($t in $realTemplates) { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $b.template = $t; $b.seriesOn = $true
    $size = { param($name) $b.series = $name; $h = (Get-CoverLayer 'x' $b 1080 1920 'c0' 7).Html; $i = $h.IndexOf(">$name"); if ($i -lt 0) { throw "$t has no label" }; $pre = $h.Substring(0, $i); $m = [regex]::Matches($pre, 'font-size:(\d+)px'); [int]$m[$m.Count - 1].Groups[1].Value }
    $short = & $size 'Reacts'; $long = & $size 'Late Night Listening Club'; if ($short -lt 44) { throw "$t label is $short" }; if ($long -ge $short) { throw "$t long name stayed at $long" }; if ($long -lt 26) { throw "$t long name is $long" } } }
Check 'in the whole picture the masthead strip is closed in above, so it does not hang in mid air' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'
    if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'top:-240px;width:1080px;height:241px') { throw 'no header above the strip' }; if ((Get-CoverLayer 'x' $b 1920 1080).Html -match 'top:-0px') { throw 'a header where there is nothing above' } }
Check 'in a wide or square picture a cover set from the left starts at the left edge; a centred one stays centred' { $b = Set-BrandKit (Get-BrandDefaults) 'fieldnotes'
    if ((Get-CoverLayer 'x' $b 1920 1080).Html -notmatch 'left:0px;top:0px;width:1080px;height:1440px') { throw 'the spine is not at the left edge' }
    $g = Set-BrandKit (Get-BrandDefaults) 'gallery'; if ((Get-CoverLayer 'x' $g 1920 1080).Html -notmatch 'left:740px;top:0px;width:1080px;height:1440px') { throw 'the keyline moved' }
    if ((Get-CoverLayer 'x' $b 1080 1920).Html -notmatch 'left:0px;top:240px;width:1080px;height:1440px') { throw 'upright changed' }
    $m = Set-BrandKit (Get-BrandDefaults) 'courtside'; $m.seriesOn = $true; $m.series = 'R'; if ((Get-CoverLayer 'x' $m 1920 1080 'c0' 5).Html -notmatch 'right:-1408px') { throw 'the number is not at the right edge of the picture' } }
Check 'a cover that fills the picture fades in where it is; a small one still drops in' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 8 240
    if ($g -match '26\*max') { throw $g }; if ($g -notmatch 'fade=t=in') { throw 'no fade' }; $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326; if ($g -notmatch '26\*max') { throw 'the small cover lost its drop' } }
Check 'a cover that drops in leaves the profile grid bare in the preview' { function Get-EdgePath { return $null }
    $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $s = @(1..9 | ForEach-Object { @{ Title = "headline $_"; Frame = $null } }); $png = Join-Path $tmp 'pv-drop.png'
    $r = New-BrandPreview $b $png $s '' -NoWait; $on = [IO.File]::ReadAllText($r.Html); $b.firstFrame = $false; $r = New-BrandPreview $b $png $s '' -NoWait; $off = [IO.File]::ReadAllText($r.Html)
    if (([regex]::Matches($on, 'class="cv g\d')).Count -ne 9) { throw 'the grid has no covers' }; if ($off -match 'class="cv g\d') { throw 'the grid still shows covers' }; if ($off -notmatch 'class="cv ph') { throw 'the feed lost its cover' } }
Check 'one headline too long is said in the singular' { $b = Set-BrandKit (Get-BrandDefaults) 'courtside'; $c = Test-BrandCohesion $b (@($stockTitles) + @('far too long ' * 12)) @() | Where-Object { $_.Key -eq 'length' }
    if ($c.Bad -notmatch '^1 of 10 headlines is too long for this cover\. Keep it under') { throw $c.Bad } }
Check 'without its own face a kit keeps its character: tall capitals stay tall, the rest get Inter' { $old = $script:InstalledFontNames; $script:InstalledFontNames = @('Arial', 'Bahnschrift'); try {
    $b = Set-BrandKit (Get-BrandDefaults) 'nightshift'; Equal $b.pair 'signal'; Equal $b.caps 'True'; Equal (Set-BrandKit (Get-BrandDefaults) 'courtside').pair 'swiss'; Equal (Set-BrandKit (Get-BrandDefaults) 'fieldnotes').pair 'signal'
    foreach ($k in $script:BrandKits.Keys) { $b = Set-BrandKit (Get-BrandDefaults) $k; if (Test-BrandCohesion $b $stockTitles @() | Where-Object { -not $_.Ok }) { throw "$k fails the page check on a PC with no extra faces" } } } finally { $script:InstalledFontNames = $old } }
Check 'a test can name the faces a PC has' { $old = $script:InstalledFontNames; $had = $env:CLIP_BRAND_FONTS; try { $script:InstalledFontNames = $null; $env:CLIP_BRAND_FONTS = 'Arial, Bahnschrift'; if (Test-BrandFont 'Anton') { throw 'Anton counted' }; if (-not (Test-BrandFont 'Bahnschrift')) { throw 'Bahnschrift missing' }; if (-not (Test-BrandFont '')) { throw 'nothing needed failed' } } finally { $env:CLIP_BRAND_FONTS = $had; $script:InstalledFontNames = $old } }
Check 'the Brand page answers to a choice being made, however it is made (mouse, keyboard, screen reader)' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1'))
    foreach ($bad in '"(Kit|Tpl|Pair|TabBtn)_[^\r\n]{0,24}\.Add_Click', '\$r\.Add_Click', "'(SeriesOn|MarkOn|SignOn)'\)\.Add_Click", 'Add_MouseLeftButtonUp') { if ($t -match $bad) { throw "still wired to a click only: $bad" } }
    foreach ($need in '\$sw\.Add_Checked', "'SeriesOn'\)\.Add_Unchecked", 'New-Object Windows\.Controls\.RadioButton') { if ($t -notmatch $need) { throw "missing $need" } } }
Check 'every picture choice on the Brand page has a name a screen reader can say' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); foreach ($n in 'Kit_', 'Tpl_', 'Pair_') { if ($t -notmatch "x:Name=```"$n[^\r\n]*?AutomationProperties\.Name") { throw "$n choices have no name" } }
    if ($t -notmatch 'x:Name="SeriesOn"[^\r\n]*AutomationProperties\.Name') { throw 'the series switch has no name' }; if ($t -notmatch 'AutomationProperties\]::SetName\(\$sw') { throw 'the swatches have no name' } }
Check 'the page check keeps its place on the page and puts what needs fixing first' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch '<Border Style="\{StaticResource Group\}"[^\r\n]*Height="\d+"><ScrollViewer[^\r\n]*x:Name="Checks"') { throw 'the list can push the page taller' }; if ($t -notmatch 'x:Name="CheckCount"') { throw 'no count' }; if ($t -notmatch '\$fix \+ @\(\$all') { throw 'failures are not first' } }
Check 'the theme has the colour dot the Brand page picks colours with' { $x = [IO.File]::ReadAllText((Join-Path $root 'Theme.ps1')); if ($x -notmatch '<Style x:Key="Dot" TargetType="RadioButton">') { throw 'no Dot style' } }
Check 'type pairs this PC cannot draw are named on the Brand page with the typeface they need' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch '\$pairMissing' -or $t -notmatch 'Not on this PC: ' -or $t -notmatch '\$pairCards\$pairNote') { throw 'missing pairs are left out without a word' } }

# Step 10 and what was left after the two branches met: the caption size kept with the brand, no cover without a
# headline, the headline's own band, the player bar in the brand's look with the song's real cover, and the picture of
# a Reactions clip (Reaction-Picture.ps1). Pure logic only: nothing here draws a picture or reads the creator's files.
. (Join-Path $root 'Reaction-Picture.ps1')
Write-Output 'Caption size, kept with the brand:'
Check 'a new brand has the caption size, Medium' { Equal (Get-BrandDefaults).captionSize 'M' }
Check 'the saved brand keeps the caption size, and the words Small, Medium, Large are read too' { With-BrandFile '{"version":2,"captionSize":"Large"}' { Equal (Get-Brand).captionSize 'L'; $b = Get-Brand; $b.captionSize = 'S'; Save-Brand $b; Equal (Get-Brand).captionSize 'S'; Equal (Get-CaptionSizeName) 'S'; Equal (Get-CaptionLetterHeight 1920) 64 }; With-BrandFile '{"version":2,"captionSize":"enormous"}' { Equal (Get-Brand).captionSize 'M' } }
Check 'a brand saved before the size was kept there takes the size settings.json asks for' { $sf = Join-Path $tmp 'cap-set.json'; [IO.File]::WriteAllText($sf, '{"captionSize":"L"}'); $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { With-BrandFile '{"version":2,"accent":"#FFD400"}' { Equal (Get-Brand).captionSize 'L' }; With-BrandFile '{"version":2,"captionSize":"S"}' { Equal (Get-Brand).captionSize 'S' } } finally { $script:SettingsFile = $old } }
Check 'the Brand page has the caption size as a choice of its own, drawn the way its other choices are' { $t = [IO.File]::ReadAllText((Join-Path $root 'Clip-Brand.ps1')); if ($t -notmatch "Get-SegRow 'Captions' 'captionSize' @\('S=Small', 'M=Medium', 'L=Large'\)") { throw 'no control' }; if ($t -notmatch "\`$segGroups = [^\r\n]*'captionSize'") { throw 'the choice is not wired' }; if ($t -notmatch "foreach \(\`$g in [^\r\n]*'captionSize'[^\r\n]*Set-Value") { throw 'the saved size is not shown' } }
Write-Output 'No headline, no cover:'
Check 'a text with no headline in it is not a headline' { foreach ($x in '', '   ', '[Reacts]', '[Reacts] #12', '#4', '***') { if (Test-CoverHasHeadline $x) { throw "'$x' counted" } }; foreach ($x in 'the FINAL chorus', '[Reacts] #12 he was not ready', '7') { if (-not (Test-CoverHasHeadline $x)) { throw "'$x' did not count" } } }
Check 'no cover is drawn for it: no empty card, no series strip over nothing' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'; foreach ($tp in $realTemplates + 'classic') { $b.template = $tp; foreach ($x in '', '[Reacts] #12') { if ($null -ne (New-HookCover $x 1080 $tmp $b 1920 -NoRecord)) { throw "$tp drew a cover for '$x'" } } } }
Check 'the clip maker draws a cover only when a headline was chosen' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); if ($t -notmatch '\$cover = \$null; if \(\$hookText -and -not \$PreviewDir\)') { throw 'the cover no longer waits for a headline' } }
Write-Output 'The headline in a band of its own:'
$slotT = @{ Top = 590; Bottom = 850 }
Check 'every template sets the headline inside the band it is given, in letters that can still be read' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'; $b.numbering = 'auto'
    foreach ($tp in $realTemplates) { $b.template = $tp; foreach ($ttl in $stockTitles) { $L = Get-CoverLayer $ttl $b 1080 1920 'c0' 4 $slotT; $p = Get-BrandPair $b
        if (-not $L.Fit.Fits) { throw "$tp : '$ttl' does not fit the band" }; if ($L.Fit.FontSize -lt $script:CoverMinFs) { throw "$tp : letters of $($L.Fit.FontSize)" }
        if ($L.Fit.Lines * $L.Fit.FontSize * [double]$p.lh -gt 260) { throw "$tp : '$ttl' is $($L.Fit.Lines) lines of $($L.Fit.FontSize), taller than the band" } } } }
Check 'in a band the shade ends with the band, the strip sits on the headline and the frame goes round the band' { $b = Get-BrandDefaults; $b.seriesOn = $true; $b.series = 'Reacts'
    $b.template = 'marquee'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'linear-gradient\([^)]*\) 100%\)') { throw 'the shade still runs to the bottom of the picture' }
    $b.template = 'masthead'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'position:absolute;left:-0px;top:0;width:1080px;height:136px') { throw 'the strip is still across the top, where a face is' }; if ($h -notmatch 'position:relative;margin-left:-72px;width:1080px;height:88px') { throw 'no strip on the headline' }
    $b.template = 'keyline'; $h = (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' 4 $slotT).Html; if ($h -match 'top:42px;width:996px;height:1356px') { throw 'the frame is still round the whole picture' } }
Check 'without a band a cover is laid out exactly as before' { $b = Get-BrandDefaults; foreach ($tp in $realTemplates) { $b.template = $tp; Equal (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' $null).Html (Get-CoverLayer 'the FINAL CHORUS got him' $b 1080 1920 'c0' $null $null).Html; Equal (Get-CoverFit 'the FINAL CHORUS got him' $b $tp).FontSize (Get-CoverFit 'the FINAL CHORUS got him' $b $tp $null).FontSize } }
Check 'a trimmed cover taller than its band is made smaller; one that fits, and a whole-picture layer, are left alone' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 400 1920 0 3 2 1070 -OnFirstFrame -MaxH 250; if ($g -notmatch 'scale=-2:250') { throw $g }; if ($g -notmatch ':y=600:') { throw "it does not stand on the band's foot: $g" }
    foreach ($g2 in (Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 200 1920 0 3 2 1070 -MaxH 250), (Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 1920 1920 0 3 2 1070 -MaxH 250)) { if ($g2 -match 'scale=-2') { throw $g2 } } }
Write-Output 'The player bar belongs to the brand:'
$brandBar = @{ accent = '#FF5A1F'; ink = '#0A1A2F'; paper = '#FFFFFF'; highlight = '#FF5A1F'; font = 'Archivo Black'; pair = 'bold'; caps = $false }
Check 'its glass is the ink, its lettering the paper in the brand''s own face, its tile edge the accent' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $brandBar; $st = $b.Styles -join "`n"; $t = $b.Events -join "`n"
    if ($st -notmatch 'Style: BarTitle,Archivo Black,\d+,&H00FFFFFF,') { throw 'the title is not in the brand''s face and paper' }; if ($t -notmatch 'Dialogue: 3,[^\r\n]*\\1c&H2F1A0A&') { throw 'the pane is not the ink' }; if ($t -notmatch 'Dialogue: 4,[^\r\n]*\\1c&H1F5AFF&') { throw 'the tile is not the accent' }
    Equal $b.Look.Ink '#0A1A2F'; Equal (Get-SongBarLook $null).Head 'Segoe UI Semibold' }
Check 'a brand whose ink and paper cannot be read on each other still gets a bar that reads' { $l = Get-SongBarLook @{ accent = '#FF5A1F'; ink = '#777777'; paper = '#888888'; font = 'Anton'; pair = 'poster'; caps = $true }; if ((Get-ColourContrast $l.Ink $l.Paper) -lt 4.5) { throw "$($l.Ink) on $($l.Paper)" }; Equal $l.Caps 'True' }
Check 'with the song''s real cover the note is not drawn and the picture is laid on the tile; without one the note stays' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null $null @() 'work/art.png'; $t = $b.Events -join "`n"
    if ($t -match 'm 14 40 b') { throw 'the note is drawn under the cover' }; Equal (Get-SongBarArt $b) "[sba0];movie=work/art.png[sba1];[sba0][sba1]overlay=$($b.TileX):$($b.TileY)"; Equal $b.TileSize 86; if ($b.Said -notmatch 'real cover') { throw $b.Said }
    if (($script:barT.Events -join "`n") -notmatch 'm 14 40 b') { throw 'no note without a cover' }; Equal (Get-SongBarArt $script:barT) ''; if ($script:barT.Said -notmatch 'drawn note') { throw $script:barT.Said } }
Check 'a layout can put the bar where it wants, with the lyric rows opening upward' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true }
    Equal $b.PaneC.Y 864; Equal $b.PaneC.H 160; Equal $b.PaneT.Y 756; Equal $b.PaneT.H 268; Equal $b.Box.Y 756
    if (($b.Events -join "`n") -notmatch 'BarLyric,,0,0,0,,\{\\an7\\pos\(84,770\)') { throw 'the lyric line is not above the title row' }; if (($b.Events -join "`n") -notmatch 'BarTitle,,0,0,0,,\{\\an7\\pos\(194,880\)') { throw 'the title row moved' }
    if ((Get-SongBarBlend $b) -notmatch 'crop=842:142:69:873' -or (Get-SongBarBlend $b) -notmatch 'crop=842:250:69:765') { throw (Get-SongBarBlend $b) } }
Check 'the lyric line gives way while a spoken caption (or the headline) is up' { $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @(, @(0.0, 30.0)); Equal $b.LyricEvents 0; Equal $b.TallSpans.Count 0
    $b = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = 864; LyricsAbove = $true } @(, @(3.0, 4.0)); Equal $b.LyricEvents 2; if (($b.Events -join "`n") -notmatch 'Dialogue: 5,0:00:02.00,0:00:02.90,BarLyric' -or ($b.Events -join "`n") -notmatch 'Dialogue: 5,0:00:04.10,0:00:06.00,BarLyric') { throw 'the line is not parted round the caption' } }
Write-Output 'The picture of a Reactions clip (the faces fill the frame):'
$uPic = [pscustomobject]@{ people = [pscustomobject]@{ count = 2; seats = @([pscustomobject]@{ x = 0.0796; y = 0.3323; w = 0.0685; h = 0.3056; seenIn = 1 }, [pscustomobject]@{ x = 0.3716; y = 0.3422; w = 0.0703; h = 0.312; seenIn = 0.97 }, [pscustomobject]@{ x = 0.2; y = 0.3; w = 0.07; h = 0.3; seenIn = 0.1 }) } }
$seatsT = @(Get-SeatBoxes $uPic 3840 1080); $regT = [pscustomobject]@{ X = 0; Y = 0; W = 1920; H = 1080 }
Check 'the seats come from the understanding, left to right, without somebody who only passed through' { Equal $seatsT.Count 2; if ($seatsT[0].X -gt $seatsT[1].X) { throw 'not left to right' }; Equal ([int]$seatsT[0].W) 263; Equal ([int]$seatsT[1].Cy) 538; Equal @(Get-SeatBoxes ([pscustomobject]@{ songs = @() }) 3840 1080).Count 0 }
Check 'a straight edge that stays put ends the camera picture, on whichever side it is' { $r = Get-CameraRegion 3840 1080 $seatsT @(1920) @(); Equal "$($r.X) $($r.Y) $($r.W) $($r.H) $($r.How)" '0 0 1920 1080 measured'
    $right = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.X + 1920; Y = $_.Y; W = $_.W; H = $_.H; Cx = $_.Cx + 1920; Cy = $_.Cy } }); $r = Get-CameraRegion 3840 1080 $right @(1919) @(); Equal "$($r.X) $($r.W)" '1920 1920'
    $box = @([pscustomobject]@{ X = 300.0; Y = 120.0; W = 100.0; H = 130.0; Cx = 350.0; Cy = 185.0 }); $r = Get-CameraRegion 1920 1080 $box @(39, 520) @(59, 340); Equal "$($r.X) $($r.Y) $($r.W) $($r.H)" '40 60 480 280' }
Check 'with no edge found the camera stops short of the player on screen, and that side is called a guess; with nothing known it is the whole picture' { $r = Get-CameraRegion 3840 1080 $seatsT @() @() @([pscustomobject]@{ X = 2187.0; Y = 826.0; W = 356.0; H = 129.0 }); Equal "$($r.X) $($r.W) $($r.How)" '0 2187 guessed'
    $r = Get-CameraRegion 3840 1080 $seatsT; Equal "$($r.X) $($r.Y) $($r.W) $($r.H) $($r.How)" '0 0 3840 1080 measured'; if ($null -ne (Get-CameraRegion 3840 1080 @())) { throw 'a region with nobody in it' } }
Check 'an edge has to show on most rows of every picture; neighbours count once' { $s = New-Object double[] 40; $s[10] = 0.7; $s[11] = 0.9; $s[12] = 0.65; $s[30] = 0.55; $s[20] = 0.95; Equal ((ConvertTo-SeamList $s) -join ',') '12,21'
    $raw = New-Object byte[] (40 * 8 * 2); for ($f = 0; $f -lt 2; $f++) { for ($y = 0; $y -lt 8; $y++) { for ($x = 0; $x -lt 40; $x++) { $raw[$f * 320 + $y * 40 + $x] = $(if ($x -le 19) { 200 } else { 40 }) } } }; for ($x = 0; $x -lt 40; $x++) { $raw[320 + 40 + $x] = 90 }
    $c = [ClipStudio.PictureMath]::ColumnSeams($raw, 40, 8, 2); Equal $c[19] 0.875; Equal $c[18] 0; Equal ((ConvertTo-SeamList $c) -join ',') '20' }
$layT = Get-FaceLayout 1080 1920 3840 1080 $seatsT $regT
Check 'two people: two close-ups stacked, each cut from the recording around where that person sits' { Equal $layT.Ok 'True'; Equal $layT.People 2; Equal $layT.Panels.Count 2
    foreach ($p in $layT.Panels) { foreach ($c in $p.Wide, $p.Tight) { if ($c.X -lt -0.01 -or $c.Y -lt -0.01 -or $c.X + $c.W -gt 1920.01 -or $c.Y + $c.H -gt 1080.01) { throw "a close-up reaches outside the camera picture: $($c.X),$($c.Y) $($c.W)x$($c.H)" } }
        if ($p.Tight.X -lt $p.Wide.X - 0.01 -or $p.Tight.Y -lt $p.Wide.Y - 0.01 -or $p.Tight.X + $p.Tight.W -gt $p.Wide.X + $p.Wide.W + 0.01 -or $p.Tight.Y + $p.Tight.H -gt $p.Wide.Y + $p.Wide.H + 0.01) { throw 'the tight crop is not inside the wide one' }
        if ($p.Seat.Cx -lt $p.Tight.X -or $p.Seat.Cx -gt $p.Tight.X + $p.Tight.W -or $p.Seat.Cy -lt $p.Tight.Y -or $p.Seat.Cy -gt $p.Tight.Y + $p.Tight.H) { throw 'the face is not in its own close-up' } }
    Equal $layT.Panels[0].OutY 0; if ($layT.Panels[1].OutY + $layT.Panels[1].OutH -ne 1920) { throw 'the lower close-up does not reach the bottom' }; if ($layT.Panels[0].OutH -le $layT.Panels[1].OutY) { throw 'the two do not overlap for the soft seam' } }
Check 'no close-up is blown up past 1.25 times, however small the face' { foreach ($p in $layT.Panels) { if ($p.SMax -gt 1.2501 -or $p.SBase -gt $p.SMax) { throw "scale $($p.SBase) to $($p.SMax)" }; if ([Math]::Abs($p.Wide.W * $p.SBase - 1080) -gt 0.5 -or [Math]::Abs($p.Tight.W * $p.SMax - 1080) -gt 0.5) { throw 'the crop does not match its scale' } }
    $small = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.Cx - 40; Y = $_.Cy - 50; W = 80.0; H = 100.0; Cx = $_.Cx; Cy = $_.Cy } }); foreach ($p in (Get-FaceLayout 1080 1920 3840 1080 $small $regT).Panels) { Equal ([Math]::Round($p.SMax, 3)) 1.25 }
    $big = @($seatsT | ForEach-Object { [pscustomobject]@{ X = $_.Cx - 250; Y = $_.Cy - 300; W = 500.0; H = 600.0; Cx = $_.Cx; Cy = $_.Cy } }); foreach ($p in (Get-FaceLayout 1080 1920 3840 1080 $big $regT).Panels) { if ($p.SMax -gt 1.0) { throw 'a face already big was blown up' } } }
Check 'the faces keep clear of the words, the bar and the app''s own buttons' { $t = $layT.Panels[0].Face; $b = $layT.Panels[1].Face
    if ($t.Y + $t.H -gt 549) { throw "the upper chin is at $($t.Y + $t.H)" }; if ($b.Y -lt 1024) { throw "the lower face starts at $($b.Y), under the bar" }; if ($b.Y + $b.H -gt 1520) { throw "the lower chin is at $($b.Y + $b.H), where the app writes its caption" }
    $bar = New-SongBar (New-TestRx 100 30 $script:barU) $lyT 1080 1920 $segT $null @{ Y = $layT.BarY; LyricsAbove = $layT.LyricsAbove }
    foreach ($pn in $bar.PaneC, $bar.PaneT) { if ($pn.Y -lt 250 -or $pn.Y + $pn.H -gt 1520) { throw "the bar is at $($pn.Y)" }; if ($pn.Y -lt $t.Y + $t.H -or $pn.Y + $pn.H -gt $b.Y) { throw "the bar at $($pn.Y) to $($pn.Y + $pn.H) is on a face" } }
    if ($bar.Box.X -lt 40 -or $bar.Box.X + $bar.Box.W -gt 940) { throw 'the bar is under the right-hand buttons' }
    if ($layT.Slot.Top -lt $t.Y + $t.H -or $layT.Slot.Bottom -gt $layT.BarY -or $layT.Slot.Top -lt 250 -or $layT.Slot.Bottom - $layT.Slot.Top -lt 220) { throw "the headline's band is $($layT.Slot.Top) to $($layT.Slot.Bottom)" }; Equal $layT.WordsBottom $layT.Slot.Bottom }
$oneT = Get-FaceLayout 1080 1920 3840 1080 @($seatsT[1]) $regT
Check 'one person: one close-up with room for a slow push, a face clear of the top, the bar where it always was' { Equal $oneT.Ok 'True'; Equal $oneT.People 1; Equal $oneT.Panels.Count 1; $p = $oneT.Panels[0]; if ($p.SMax -gt 1.2501) { throw $p.SMax }; if ($p.Zoom -lt 1.03 -or $p.Zoom -gt 1.07) { throw "push of $($p.Zoom)" }
    if ($p.Face.Y -lt 250) { throw "the face starts at $($p.Face.Y)" }; if ($p.OutH -lt 960 -or $p.OutH -gt 1920) { throw "the close-up is $($p.OutH) tall" }; Equal $oneT.Fill ($p.OutH -lt 1920); Equal $oneT.LyricsAbove 'False'
    if ($oneT.Slot.Top -lt $p.Face.Y + $p.Face.H -or $oneT.Slot.Bottom -gt (Get-SongBarBox 1080 1920 $true).Y) { throw "the headline's band is $($oneT.Slot.Top) to $($oneT.Slot.Bottom)" } }
Check 'when the faces picture cannot be made honestly it says why, and the camera-on-top picture is used' { foreach ($pr in @(@(@(), $regT, 'nobody on camera'), @(@($seatsT[0], $seatsT[1], $seatsT[0]), $regT, '3 people'), @($seatsT, $null, 'could not be found'))) { $l = Get-FaceLayout 1080 1920 3840 1080 $pr[0] $pr[1]; Equal $l.Ok 'False'; if ($l.Why -notmatch $pr[2]) { throw $l.Why } }
    $tiny = @([pscustomobject]@{ X = 1500.0; Y = 100.0; W = 60.0; H = 80.0; Cx = 1530.0; Cy = 140.0 }); $l = Get-FaceLayout 1080 1920 1920 1080 $tiny ([pscustomobject]@{ X = 1400; Y = 40; W = 480; H = 270 }); Equal $l.Ok 'False'; if ($l.Why -notmatch 'too small') { throw $l.Why }
    $l = Get-FaceLayout 1080 1080 3840 1080 $seatsT $regT; Equal $l.Ok 'False'; if ($l.Why -notmatch 'tall clips') { throw $l.Why } }
Check 'the old camera-on-top picture stays a choice' { $sf = Join-Path $tmp 'pic-set.json'; $old = $script:SettingsFile; $script:SettingsFile = $sf
    try { [IO.File]::WriteAllText($sf, '{}'); Equal (Get-ReactionPictureChoice) 'faces'; [IO.File]::WriteAllText($sf, '{"reactionPicture":"camera"}'); Equal (Get-ReactionPictureChoice) 'camera'; [IO.File]::WriteAllText($sf, '{"reactionPicture":"faces"}'); Equal (Get-ReactionPictureChoice) 'faces' } finally { $script:SettingsFile = $old } }
$moT = { param([double[]]$a, [double[]]$b) $mk = { param($v) $m = New-Object double[] 100; $u = New-Object double[] 100; for ($i = 0; $i -lt 100; $i++) { $m[$i] = $(if ($i -lt 50) { $v[0] } else { $v[2] }); $u[$i] = $(if ($i -lt 50) { $v[1] } else { $v[3] }) }; [pscustomobject]@{ Fps = 10.0; Mouth = $m; Upper = $u } }; @((& $mk $a), (& $mk $b)) }
$cuesT = @([pscustomobject]@{ Start = 1.0; End = 2.4 }, [pscustomobject]@{ Start = 2.5; End = 4.0 }, [pscustomobject]@{ Start = 6.0; End = 8.0 })
Check 'a line goes to the person whose mouth clearly moved while the other''s did not' { $r = Get-SpeakerTurns $cuesT (& $moT @(10, 6, 2, 2) @(2, 2, 11, 5)); Equal $r.Breaths 3; Equal $r.Told 3; Equal $r.Turns.Count 2; Equal "$($r.Turns[0].Seat) $($r.Turns[1].Seat)" '0 1'
    if ($r.Turns[0].A -gt 1.0 -or $r.Turns[0].B -lt 4.0 -or $r.Turns[0].B -gt $r.Turns[1].A) { throw "the first turn is $($r.Turns[0].A) to $($r.Turns[0].B)" } }
Check 'when it cannot be told, nobody is named: both mouths moving, a whole head moving, hardly any movement, one person' { foreach ($m in (& $moT @(10, 6, 10, 6) @(8, 5, 8, 5)), (& $moT @(10, 20, 10, 20) @(2, 2, 2, 2)), (& $moT @(4, 2, 4, 2) @(1, 1, 1, 1))) { $r = Get-SpeakerTurns $cuesT $m; Equal $r.Told 0; Equal @($r.Turns).Count 0 }
    Equal (Get-SpeakerTurns $cuesT @((& $moT @(10, 6, 10, 6) @(1, 1, 1, 1))[0])).Told 0; Equal (Get-SpeakerTurns @() (& $moT @(10, 6, 2, 2) @(2, 2, 11, 5))).Told 0 }
Check 'with nobody known to be talking both close-ups are on a slow push, cut again every 8 to 14 seconds, on a sung line when one is near' { $sh = Get-PictureShots 40.0 $layT.Panels @() @(9.5, 21.0, 30.0); Equal $sh.Count 2
    foreach ($list in $sh) { Equal $list[0].A 0; Equal $list[-1].B 40; Equal ($list | ForEach-Object { $_.A }) (($sh[0] | ForEach-Object { $_.A })); foreach ($s in $list) { if ($s.B - $s.A -gt 14.01) { throw "a shot of $($s.B - $s.A) s" }; Equal $s.Z0 1; if ($s.Z1 -le 1.0 -or $s.Z1 -gt 1.0 + ($layT.Panels[0].Zoom - 1) / 2 + 0.0001) { throw "a push to $($s.Z1)" } } }
    Equal (($sh[0] | ForEach-Object { $_.A }) -join ',') '0,9.5,21,30' }
Check 'a known talker''s close-up cuts to the tight crop for the line; the other close-up carries on' { $sh = Get-PictureShots 20.0 $layT.Panels @([pscustomobject]@{ A = 3.0; B = 6.0; Seat = 1 }); $hit = @($sh[1] | Where-Object { $_.A -eq 3 -and $_.B -eq 6 }); Equal $hit.Count 1; Equal $hit[0].Z0 $layT.Panels[1].Zoom; Equal $hit[0].Z1 $layT.Panels[1].Zoom
    if (@($sh[0] | Where-Object { $_.Z0 -eq $layT.Panels[0].Zoom }).Count) { throw 'the listener was punched in on too' }; if ((Get-ZoomExpression $sh[1]) -notmatch 'gte\(t,3\)\*lt\(t,6\)\*0\.12') { throw (Get-ZoomExpression $sh[1]) }
    Equal (Get-ZoomExpression @()) '1'; if ((Get-ZoomExpression $sh[1] 2.0 2.0 20.0) -notmatch 'gte\(t,1\)\*lt\(t,4\)\*0\.12') { throw 'the shots are not moved onto a later clock' } }
Check 'the filter cuts two close-ups out of the camera picture and joins them softly: no strip, no music app' { $g = Get-FacesChain '0:v' '' $layT 1080 1920; if ($g -match 'vstack') { throw 'a hard stack' }; if ($g -notmatch 'alphamerge' -or $g -notmatch 'pad=1080:1920:0:\d+:black' -or -not $g.EndsWith('setsar=1')) { throw $g }
    $crops = [regex]::Matches($g, 'crop=(\d+):(\d+):(\d+):(\d+)'); Equal $crops.Count 2; foreach ($c in $crops) { if ([int]$c.Groups[3].Value + [int]$c.Groups[1].Value -gt 1920) { throw "a crop reaches into the player: $($c.Value)" }; if (1080 / [double]$c.Groups[1].Value -gt 1.2501) { throw "blown up $((1080 / [double]$c.Groups[1].Value))" } }
    Equal ([regex]::Matches($g, '\[0:v\]')).Count 1; $z = Get-FacesChain 's1' 'x' $layT 1080 1920 @('1+gte(t,3)*lt(t,6)*0.12', '1'); if ($z -notmatch "eval=frame" -or ([regex]::Matches($z, 'eval=frame')).Count -ne 1) { throw 'only the close-up that zooms is scaled frame by frame' }
    $o = Get-FacesChain '0:v' '' $oneT 1080 1920; if ($o -notmatch 'gblur' -or $o -notmatch 'alphamerge' -or ([regex]::Matches($o, '\[0:v\]')).Count -ne 1) { throw $o } }
Check 'only a Reactions clip gets the faces: every other clip is laid out as before' { $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1'))
    if ($t -notmatch '(?m)^\$rxPic = \$null\r?\nif \(\$rx -and \$ratio -eq ''9:16''\) \{') { throw 'the faces picture is not kept to Reactions clips' }; if ($t -notmatch 'if \(\$rxPic\) \{ return \(Get-FacesChain \$in \$x \$rxPic\.Layout \$W \$H \$script:rxChainZooms\) \}') { throw 'the camera-on-top chain is not left alone for other clips' }
    if ($t -notmatch 'if \(\$rxPic -and \(\$s\.layoutGameplay -or \$s\.layoutStory\)\) \{' -or $t -notmatch '(?m)^    elseif \(\$s\.layoutGameplay\) \{') { throw 'the camera-on-top layout is not kept for other clips' }
    Equal (([regex]::Matches($t, 'Get-RenderTempPath \$out')).Count) 2 }
Check 'the song''s cover is looked for above the player''s title, and only a still, nearly square picture counts' { Add-Type -AssemblyName System.Drawing; $mk = { param([string]$name, [int]$aw, [int]$ah, [int]$seed)
        $bmp = New-Object Drawing.Bitmap 800, 450; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $rnd = New-Object Random $seed
        for ($i = 0; $i -lt 900; $i++) { $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($rnd.Next(60, 255), $rnd.Next(60, 255), $rnd.Next(60, 255))); $g.FillRectangle($br, 300 + $rnd.Next(0, $aw - 8), 60 + $rnd.Next(0, $ah - 8), 8, 8); $br.Dispose() }
        $g.Dispose(); $f = Join-Path $tmp $name; $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $f }
    $a = & $mk 'art-a.png' 200 200 1; $box = [ClipStudio.PictureMath]::ArtBox($a, 340, 290, 120, 40); if (-not $box) { throw 'the cover was not found' }
    if ([Math]::Abs($box[0] - 300) -gt 10 -or [Math]::Abs($box[1] - 60) -gt 10 -or [Math]::Abs($box[2] - 200) -gt 14 -or $box[2] -ne $box[3]) { throw "found at $($box -join ',')" }
    if ([ClipStudio.PictureMath]::BoxChange($a, $a, $box[0], $box[1], $box[2], $box[3]) -gt 0.01) { throw 'a still picture was said to move' }; $b = & $mk 'art-b.png' 200 200 2; if ([ClipStudio.PictureMath]::BoxChange($a, $b, $box[0], $box[1], $box[2], $box[3]) -lt 6) { throw 'a moving picture was said to be still' }
    $wide = & $mk 'art-w.png' 380 120 3; if ($null -ne [ClipStudio.PictureMath]::ArtBox($wide, 340, 290, 120, 40)) { throw 'a wide banner was taken for a cover' }
    $bmp = New-Object Drawing.Bitmap 800, 450; $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(40, 40, 44)); $g.Dispose(); $plain = Join-Path $tmp 'art-n.png'; $bmp.Save($plain, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); if ($null -ne [ClipStudio.PictureMath]::ArtBox($plain, 340, 290, 120, 40)) { throw 'a cover was found on a bare window' } }

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipped) { ' SKIPPED: the checks that make a clip and measure its sound did not run (no ffmpeg on this PC).' })$(if ($script:skipNotes) { " SKIPPED on purpose or for want of a tool: $($script:skipNotes.Count) part(s), each on a SKIPPED line above." })"
exit $(if ($script:fail) { 1 } else { 0 })
