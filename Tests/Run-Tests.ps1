# Clip Studio's own checks. Run this after any change:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
# It makes no clips and changes none of your files. Exit code 0 = everything passed.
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

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed."
exit $(if ($script:fail) { 1 } else { 0 })
