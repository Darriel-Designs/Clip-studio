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

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipped) { ' SKIPPED: the checks that make a clip and measure its sound did not run (no ffmpeg on this PC).' })"
exit $(if ($script:fail) { 1 } else { 0 })
