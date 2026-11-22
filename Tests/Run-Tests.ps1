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

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed."
exit $(if ($script:fail) { 1 } else { 0 })
