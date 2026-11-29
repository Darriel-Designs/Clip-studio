# Machine round 1: the clip record, the render rule, the library rows, the Mac page, and a smoke test that makes a 30 second clip
# from a made-up recording through all of them.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal, Skip and $root.
# Not meant to be run by itself. Everything here is made up, in $env:TEMP\clipstudio-machine-tests (removed at the end); no AI, nothing leaves the PC.
# The makes say SKIPPED when ffmpeg is not on the PC. Set CLIPSTUDIO_SMOKE_FRAMES to a folder to keep the smoke test's frames (1, 15 and 29 s) there. ASCII-only source.
Write-Output 'Machine round 1: the record, the render rule, the library, the page, the smoke test:'
. (Join-Path $root 'Clip-Record.ps1')
$script:mtInv = [Globalization.CultureInfo]::InvariantCulture
$script:mtBase = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-machine-tests') ([Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:mtBase | Out-Null
$script:mtOld = @{}; foreach ($n in 'CLIPSTUDIO_RECORDINGS', 'CLIP_BRAND_FILE', 'CLIP_SOCIALS_FILE') { $script:mtOld[$n] = [Environment]::GetEnvironmentVariable($n) }
$script:mtFf = Get-ClipFfmpeg; $script:mtProbe = $null; if ($script:mtFf) { $script:mtProbe = Join-Path (Split-Path $script:mtFf) 'ffprobe.exe' }
$script:mtHaveFf = [bool]($script:mtFf -and (Test-Path $script:mtProbe))
$script:mtSet = Join-Path $script:mtBase 'settings.json'
[IO.File]::WriteAllText($script:mtSet, '{"captions":false,"hook":false,"aiPicks":false,"smartPicks":false,"editKit":false,"ratio":"9:16","layoutFill":true,"layoutFit":false,"layoutGameplay":false,"layoutStory":false,"layoutHook":false,"layoutMix":false,"highlightCount":1,"highlightSeconds":12,"autoBrighten":false,"faceCentre":false}')
[IO.File]::WriteAllText((Join-Path $script:mtBase 'brand.json'), '{"camPlace":"band"}'); [IO.File]::WriteAllText((Join-Path $script:mtBase 'socials.json'), '{"show":"off"}')
$env:CLIP_BRAND_FILE = Join-Path $script:mtBase 'brand.json'; $env:CLIP_SOCIALS_FILE = Join-Path $script:mtBase 'socials.json'

function Invoke-MtFf([string[]]$a) { $r = Invoke-ClipFfmpeg $script:mtFf (@('-hide_banner', '-loglevel', 'error', '-y') + $a) 'Normal'; if ($r.ExitCode -ne 0) { throw "ffmpeg said: $(([string]$r.Error).Trim())" } }
# the rows inside a page, as a list (a JSON array piped to ConvertFrom-Json arrives as ONE object in Windows PowerShell 5.1)
function Read-MtPageRows([string]$html) { $m = [regex]::Match($html, '<script id="rows" type="application/json">(.*?)</script>', 'Singleline'); if (-not $m.Success) { throw 'the rows are not in the page' }; return @($m.Groups[1].Value | ConvertFrom-Json | ForEach-Object { $_ }) }
function Get-MtNum($v) { return [double]::Parse(([string]$v).Trim(), $script:mtInv) }
function Get-MtLength([string]$f) { return (Get-MtNum (& $script:mtProbe -v error -show_entries format=duration -of csv=p=0 $f | Select-Object -First 1)) }
function Get-MtStreams([string]$f) { return @(& $script:mtProbe -v error -show_entries stream=codec_type,width,height -of json $f | Out-String | ConvertFrom-Json).streams }
# a recordings folder for one test: <base>\<name>\recs, and the clips folder Highlights\<recording>
function New-MtRecs([string]$name) { $d = Join-Path $script:mtBase $name; New-Item -ItemType Directory -Force (Join-Path $d 'recs') | Out-Null; return (Join-Path $d 'recs') }
function Save-MtEntries([string]$mf, $entries) { New-Item -ItemType Directory -Force (Split-Path $mf -Parent) | Out-Null; Save-TextSafe $mf (ConvertTo-Json -InputObject @($entries) -Depth 8) }
# every file under a folder, as name -> hash and time (clips.json is left out: it is the one file a record may change)
function Get-MtSnap([string]$dir) {
    $h = @{}; foreach ($f in @(Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'clips.json' })) { $h[$f.FullName.Substring($dir.Length)] = "$((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash)|$($f.LastWriteTimeUtc.Ticks)|$($f.Length)" }
    return $h
}
function Compare-MtSnap($a, $b) { $d = @(); foreach ($k in $a.Keys) { if (-not $b.ContainsKey($k)) { $d += "gone: $k" } elseif ($b[$k] -ne $a[$k]) { $d += "changed: $k" } }; return $d }
function Invoke-MtConvert([string]$clipPath, [string]$word = '') {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Convert-Clip.ps1'), '-Path', $clipPath, '-Quiet', '-SettingsOverride', $script:mtSet); if ($word) { $a += @('-HisWord', $word) }
    $o = & (Get-ClipHostExe) @a; return [pscustomobject]@{ Code = $LASTEXITCODE; Out = (@($o) -join "`n").Trim() }
}
# a found clip of $seconds (picture and a tone) in <recs>\Highlights\<rec>\, with an entry in clips.json and no record
function New-MtFoundClip([string]$recs, [string]$rec, [string]$base, [double]$seconds) {
    $cd = Join-Path (Join-Path $recs 'Highlights') $rec; New-Item -ItemType Directory -Force $cd | Out-Null
    Invoke-MtFf @('-f', 'lavfi', '-i', "testsrc=s=640x360:r=30:d=$($seconds.ToString('0.###', $script:mtInv))", '-f', 'lavfi', '-i', 'sine=f=300:r=48000', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', (Join-Path $cd "$base.mp4"))
    Save-MtEntries (Join-Path $cd 'clips.json') @([pscustomobject]@{ clip = $base; title = 'A made-up headline' })
    return $cd
}

Check 'the record is saved inside the clip''s entry, and nothing else in the entry changes' {
    $recs = New-MtRecs 'basic'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec one') 'clips.json'
    Save-MtEntries $mf @([pscustomobject]@{ clip = 'rec one highlight 01 at 0-00-05'; title = ''; needsHeadline = $true; score = 4.5; why = 'loud' }, [pscustomobject]@{ clip = 'other'; title = 'x' })
    $before = @(Read-ClipRecordEntries $mf)[0] | ConvertTo-Json -Depth 8
    $r = New-ClipRecord $mf 'rec one highlight 01 at 0-00-05' 'new'
    Equal $r.v 1; Equal $r.rev 1; Equal $r.how 'new'; Equal $r.stage 'found'; Equal $r.stageBy 'the app'; Equal $r.profile 'gameplay short'; Equal @($r.stages).Count 1
    $after = @(Read-ClipRecordEntries $mf); Equal $after.Count 2; Equal (($after[0] | Select-Object -Property * -ExcludeProperty record | ConvertTo-Json -Depth 8)) $before
    if ($after[1].PSObject.Properties['record']) { throw 'the other clip got a record too' }
    $again = New-ClipRecord $mf 'rec one highlight 01 at 0-00-05' 'new'; Equal $again.rev 1 }
Check 'every field of the schema is there, with its kind' {
    $recs = New-MtRecs 'basic'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec one') 'clips.json'; $r = @(Read-ClipRecordEntries $mf)[0].record
    foreach ($f in 'v', 'rev', 'made', 'how', 'source', 'fps', 'fpsHow', 'audioOffset', 'audioOffsetHow', 'profile', 'options', 'stage', 'stageWhen', 'stageBy', 'stageWhy', 'stages', 'versions', 'built', 'numbers', 'notFilled') { if (-not $r.PSObject.Properties[$f]) { throw "no $f" } }
    foreach ($f in 'recording', 'size', 'modified', 'foundClip', 'foundSize', 'foundModified') { if (-not $r.source.PSObject.Properties[$f]) { throw "no source.$f" } }
    foreach ($f in 'likes', 'saves', 'shares', 'views', 'when', 'by') { if (-not $r.numbers.PSObject.Properties[$f]) { throw "no numbers.$f" } }
    if ($r.made -notmatch '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$') { throw $r.made }; Equal $r.fpsHow 'not measured'; Equal $r.audioOffsetHow 'not measured'; if (@($r.notFilled).Count -lt 2) { throw 'nothing says what could not be filled' }
    foreach ($s in @($r.notFilled)) { if ($s -match '[\\/]' -and $s -match '[A-Za-z]:') { throw "a path in: $s" } } }
Check 'a clip with a written headline and pieces is "designed", one without is "found"' {
    $recs = New-MtRecs 'designed'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec two') 'clips.json'
    $mo = [pscustomobject]@{ pieces = @([pscustomobject]@{ start = 1.0; end = 9.0; what = 'song' }); cuts = @() }
    Save-MtEntries $mf @([pscustomobject]@{ clip = 'a'; title = 'Big one'; needsHeadline = $false; moment = $mo }, [pscustomobject]@{ clip = 'b'; title = ''; needsHeadline = $true; moment = $mo }, [pscustomobject]@{ clip = 'c'; title = 'Big'; needsHeadline = $false })
    Equal (New-ClipRecord $mf 'a' 'new').stage 'designed'; Equal (New-ClipRecord $mf 'b' 'new').stage 'found'; Equal (New-ClipRecord $mf 'c' 'new').stage 'found' }
Check 'Get-ClipRecord shows the record and each part of the plan with the field it lives in' {
    $recs = New-MtRecs 'designed'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec two') 'clips.json'; $v = Get-ClipRecord $mf 'a'
    Equal $v.Record.stage 'designed'; $p = @($v.Parts | Where-Object { $_.Name -eq 'pieces' }); Equal $p.Count 1; Equal $p[0].From 'moment.pieces'; Equal @($p[0].Value).Count 1
    foreach ($n in 'cuts', 'why this moment', 'mix') { if (-not @($v.Parts | Where-Object { $_.Name -eq $n })) { throw "no part called $n" } }
    if ($null -ne (Get-ClipRecord $mf 'nobody')) { throw 'a clip that is not there has a view' } }

Check 'the render rule on its own: no record refuses; approved needs his word; below approved is as it was' {
    $recs = New-MtRecs 'rule'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec three') 'clips.json'
    Save-MtEntries $mf @([pscustomobject]@{ clip = 'p' }, [pscustomobject]@{ clip = 'q' }); [void](New-ClipRecord $mf 'q' 'new')
    $a = Test-ClipMakeAllowed $mf 'p' ''; Equal $a.Allowed 'False'; Equal $a.Refusal 'This clip has no record yet, so it was not made. Open the Library and it is given one.'
    $a = Test-ClipMakeAllowed $mf 'nobody' 'W-1'; Equal $a.Allowed 'False'
    $a = Test-ClipMakeAllowed $mf 'q' ''; Equal $a.Allowed 'True'; Equal $a.NewVersion 'False'; Equal $a.Refusal ''
    $a = Test-ClipMakeAllowed $mf 'q' 'W-1'; Equal $a.NewVersion 'False'
    foreach ($st in 'approved', 'rendered', 'posted') {
        [void](Set-ClipRecordStage $mf 'q' $st 'you' "set in the test" 'W-0001')
        foreach ($w in '', '   ') { $a = Test-ClipMakeAllowed $mf 'q' $w; Equal $a.Allowed 'False'; Equal $a.Refusal 'This clip is approved, so it is not made again without your word.' }
        $a = Test-ClipMakeAllowed $mf 'q' 'W-0538'; Equal $a.Allowed 'True'; Equal $a.NewVersion 'True' } }
Check 'approved and rendered cannot be set without his word; an unknown stage is refused; nothing changes when refused' {
    $recs = New-MtRecs 'rule2'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec four') 'clips.json'; Save-MtEntries $mf @([pscustomobject]@{ clip = 'q' }); [void](New-ClipRecord $mf 'q' 'new')
    foreach ($st in 'approved', 'rendered') { $thrown = ''; try { [void](Set-ClipRecordStage $mf 'q' $st 'you' 'x' '') } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'only with your word') { throw "$st : $thrown" } }
    $thrown = ''; try { [void](Set-ClipRecordStage $mf 'q' 'finished' 'you' 'x' 'W-1') } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'no stage called') { throw $thrown }
    $r = @(Read-ClipRecordEntries $mf)[0].record; Equal $r.stage 'found'; Equal $r.rev 1
    $r = Set-ClipRecordStage $mf 'q' 'approved' 'you' 'He said so.' 'W-0538'; Equal $r.stage 'approved'; Equal $r.rev 2; Equal @($r.stages)[-1].hisWord 'W-0538'; Equal $r.stageBy 'you' }
Check 'a version''s name: the next number not taken, and a taken name is refused' {
    $fm = Join-Path $script:mtBase 'fmt'; New-Item -ItemType Directory -Force $fm | Out-Null
    Equal (Get-ClipNextVersion $fm 'c') 1; Equal (Get-ClipVersionName $fm 'c fill 9x16') 'c fill 9x16 v1'
    [IO.File]::WriteAllText((Join-Path $fm 'c fill 9x16.mp4'), 'old'); Equal (Get-ClipNextVersion $fm 'c') 1
    [IO.File]::WriteAllText((Join-Path $fm 'c fill 9x16 v1.mp4'), 'v1'); [IO.File]::WriteAllText((Join-Path $fm 'c hook 9x16 v3 check x.jpg'), 'j')
    Equal (Get-ClipNextVersion $fm 'c') 4; Equal (Get-ClipVersionName $fm 'c fill 9x16') 'c fill 9x16 v2'; Equal (Get-ClipVersionName $fm 'c hook 9x16') 'c hook 9x16 v1'; Equal (Get-ClipVersionName $fm 'c fill 9x16' 4) 'c fill 9x16 v4'
    $thrown = ''; try { [void](Get-ClipVersionName $fm 'c fill 9x16' 1) } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'not written over') { throw "taken name allowed: $thrown" }
    $thrown = ''; try { [void](Get-ClipVersionName $fm 'c hook 9x16' 3) } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'not written over') { throw 'the name of a check picture was allowed' }
    Equal (Get-ClipNextVersion $fm 'other clip') 1 }
Check 'every name the clip maker writes into Formatted comes from one place, so the version suffix covers all of them' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Convert-Clip.ps1')); $lines = @($t -split "`r?`n" | Where-Object { $_ -match '\$outDir' }); $left = @()
    foreach ($l in $lines) {
        if ($l -match '^\$outDir = Join-Path \$clip\.DirectoryName ''Formatted''' -or $l -match '^if \(\$jobs\) \{ New-Item -ItemType Directory -Force \$outDir' -or $l -match '^\$verN = 0; if \(\$makeNewVersion\) \{ \$verN = Get-ClipNextVersion \$outDir' -or
            $l -match '^\s*\$out = Join-Path \$outDir \("\{0\} \{1\} \{2\}\.mp4"' -or $l -match '^\s*if \(\$verN -gt 0\) \{ \$out = Join-Path \$outDir \(\(Get-ClipVersionName \$outDir') { continue }
        $left += $l.Trim() }
    if ($left.Count) { throw "a line that uses the output folder is not one of the known ones: $($left[0])" }
    foreach ($m in 'Get-RenderTempPath \$out', 'Complete-ClipRender \$outTmp \$out') { if (([regex]::Matches($t, $m)).Count -ne 2) { throw "$m is not in both render paths" } }
    Equal (([regex]::Matches($t, '(?m)^\s*Save-RecordBuild \$out ')).Count) 2 }
Check 'the finder gives every clip it writes a record before anything is made from it' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Find-Highlights.ps1')); $i = $t.IndexOf('New-ClipRecord ('); $j = $t.IndexOf('$converter -Path $c.Path'); if ($i -lt 0 -or $j -lt 0 -or $i -gt $j) { throw 'the record is not made before the clip maker is run' }
    $k = $t.IndexOf('ConvertTo-Json @($script:titles)'); if ($k -lt 0 -or $k -gt $i) { throw 'the record is made before the entry is written' } }

Check 'a record read from disk: found, designed, built and posted each derived; never approved; what could not be filled says so; the entries change only by their record' {
    $recs = New-MtRecs 'disk'; $cd = Join-Path (Join-Path $recs 'Highlights') 'rec five'; $mf = Join-Path $cd 'clips.json'
    $mo = [pscustomobject]@{ pieces = @([pscustomobject]@{ start = 1.0; end = 9.0; what = 'song' }); cuts = @([pscustomobject]@{ start = 3.0; end = 4.0; why = 'dead air' }) }
    Save-MtEntries $mf @([pscustomobject]@{ clip = 'c1'; title = ''; needsHeadline = $true; score = 1.5 }, [pscustomobject]@{ clip = 'c2'; title = 'Two'; needsHeadline = $false; moment = $mo; song = [pscustomobject]@{ title = 'A song' } },
                         [pscustomobject]@{ clip = 'c3'; title = 'Three'; needsHeadline = $false; check_fill = [pscustomobject]@{ result = 'passed' } }, [pscustomobject]@{ clip = 'c4'; title = 'Four' })
    New-Item -ItemType Directory -Force (Join-Path $cd 'Formatted') | Out-Null; foreach ($n in 'c3 fill 9x16.mp4', 'c4 fill 9x16.mp4', 'c4 hook 9x16 v1.mp4') { [IO.File]::WriteAllText((Join-Path (Join-Path $cd 'Formatted') $n), 'made') }
    $pd = Join-Path (Join-Path $recs 'Highlights') 'Posted'; New-Item -ItemType Directory -Force $pd | Out-Null
    Save-TextSafe (Join-Path $pd 'posted-from.json') (ConvertTo-Json -InputObject ([pscustomobject]@{ 'Four (full screen).mp4' = [pscustomobject]@{ dir = $cd; clip = 'c4'; layout = 'fill'; saved = '2031-03-04T05:06:07'; checked = '' }; 'Elsewhere.mp4' = [pscustomobject]@{ dir = (Join-Path $recs 'Highlights\other'); clip = 'c3'; layout = 'fill'; saved = '2031-01-01T01:01:01' } }) -Depth 4)
    $before = @(Read-ClipRecordEntries $mf | ForEach-Object { $_ | ConvertTo-Json -Depth 8 })
    $n = Add-MissingClipRecords $recs; Equal $n 4
    $after = @(Read-ClipRecordEntries $mf); Equal $after.Count 4
    for ($i = 0; $i -lt 4; $i++) { Equal ($after[$i] | Select-Object -Property * -ExcludeProperty record | ConvertTo-Json -Depth 8) $before[$i] }
    $want = @{ c1 = 'found'; c2 = 'designed'; c3 = 'built'; c4 = 'posted' }
    foreach ($e in $after) { $r = $e.record; Equal $r.stage $want[[string]$e.clip]; Equal $r.how 'from disk'; Equal $r.stageBy 'read from disk'; if (-not [string]$r.stageWhy) { throw "$($e.clip): no reason" }
        if ($r.stage -in 'approved', 'rendered') { throw 'a stage of his was made up' }
        if (-not (@($r.notFilled) -match 'approved')) { throw "$($e.clip): notFilled does not name approval" }
        if (-not (@($r.notFilled) -match 'recording is not on this PC')) { throw "$($e.clip): notFilled does not say the recording is missing" } }
    Equal @($after[2].record.versions).Count 1; Equal @($after[3].record.versions).Count 2; Equal $after[3].record.stageWhen '2031-03-04 05:06:07'
    if (-not (@($after[2].record.notFilled) -match 'build stamp')) { throw 'a built clip does not say it has no build stamp' }
    Equal (Add-MissingClipRecords $recs) 0; Equal (@(Read-ClipRecordEntries $mf)[0].record.rev) 1
    Equal @(Get-LibraryRows $recs).Count 4 }

Check 'numbers: -1, "lots" and 1.5 are refused with a plain sentence and change nothing; they are set, replaced and cleared with an empty value' {
    $recs = New-MtRecs 'nums'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec six') 'clips.json'; Save-MtEntries $mf @([pscustomobject]@{ clip = 'n' }); [void](New-ClipRecord $mf 'n' 'new')
    foreach ($bad in @(@{ likes = -1 }, @{ views = 'lots' }, @{ saves = 1.5 }, @{ shares = '12k' }, @{ likes = '-3' }, @{ likes = 5; views = 'lots' }, @{ colour = 3 })) {
        $thrown = ''; try { [void](Set-ClipRecordNumbers $mf 'n' $bad) } catch { $thrown = $_.Exception.Message }
        if ($thrown -notmatch 'whole number|no number called') { throw "$(ConvertTo-Json $bad -Compress) was not refused plainly: $thrown" }
        $nu = @(Read-ClipRecordEntries $mf)[0].record.numbers; if ($null -ne $nu.likes -or $null -ne $nu.views -or $null -ne $nu.saves) { throw 'a refused number was kept' }; Equal (@(Read-ClipRecordEntries $mf)[0].record.rev) 1 }
    $r = Set-ClipRecordNumbers $mf 'n' @{ likes = 120; saves = '45'; views = 9000 }; Equal $r.numbers.likes 120; Equal $r.numbers.saves 45; Equal $r.numbers.views 9000; if ($null -ne $r.numbers.shares) { throw 'shares was invented' }; Equal $r.numbers.by 'you'; if (-not $r.numbers.when) { throw 'no time' }; Equal $r.rev 2
    $r = Set-ClipRecordNumbers $mf 'n' @{ likes = 0; saves = '' }; Equal $r.numbers.likes 0; if ($null -ne $r.numbers.saves) { throw 'an empty value did not clear' }; Equal $r.numbers.views 9000
    $r = Set-ClipRecordNumbers $mf 'n' @{ likes = $null; views = '' }; if ($null -ne $r.numbers.likes -or $null -ne $r.numbers.views -or $null -ne $r.numbers.when -or $null -ne $r.numbers.by) { throw 'the numbers were not all cleared' }
    $row = @(Get-LibraryRows $recs)[0]; if ($null -ne $row.Likes -or $null -ne $row.Views) { throw 'the library shows a number that was cleared' } }
Check 'a note of his goes against a version, moves the clip to "his notes", and an approved clip stays approved' {
    $recs = New-MtRecs 'notes'; $mf = Join-Path (Join-Path (Join-Path $recs 'Highlights') 'rec seven') 'clips.json'; Save-MtEntries $mf @([pscustomobject]@{ clip = 'k' }); [void](New-ClipRecord $mf 'k' 'new')
    $thrown = ''; try { [void](Add-ClipRecordNote $mf 'k' 'k fill 9x16.mp4' 'cut the first line') } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'No version called') { throw "a note on a version that is not there: $thrown" }
    $fm = Join-Path (Split-Path $mf -Parent) 'Formatted'; New-Item -ItemType Directory -Force $fm | Out-Null; [IO.File]::WriteAllText((Join-Path $fm 'k fill 9x16.mp4'), 'made'); $r0 = Add-ClipRecordBuild $mf 'k' (Join-Path $fm 'k fill 9x16.mp4') 'fill' '' $script:mtSet
    Equal $r0.stage 'built'; Equal @($r0.built).Count 1; Equal @($r0.built)[0].file 'k fill 9x16.mp4'; Equal @($r0.built)[0].settingsSha1 ((Get-FileHash -LiteralPath $script:mtSet -Algorithm SHA1).Hash.ToLower()); Equal @($r0.built)[0].rev $r0.rev
    $r = Add-ClipRecordNote $mf 'k' 'k fill 9x16' '  cut the first line  '; Equal $r.stage 'his notes'; Equal @(@($r.versions)[0].notes).Count 1; Equal @(@($r.versions)[0].notes)[0].text 'cut the first line'; Equal @(@($r.versions)[0].notes)[0].by 'you'
    $thrown = ''; try { [void](Add-ClipRecordNote $mf 'k' 'k fill 9x16' '   ') } catch { $thrown = $_.Exception.Message }; if ($thrown -notmatch 'nothing in the note') { throw $thrown }
    [void](Set-ClipRecordStage $mf 'k' 'approved' 'you' 'ok' 'W-77'); $r = Add-ClipRecordNote $mf 'k' 'k fill 9x16' 'one more'; Equal $r.stage 'approved'; Equal @(@($r.versions)[0].notes).Count 2 }

Check 'the page: one file, every row, no path, nothing from settings, nothing from outside, and written again after a record changes' {
    $recs = New-MtRecs 'page'; $secret = Join-Path $script:mtBase 'secret-settings.json'
    [IO.File]::WriteAllText($secret, '{"ai":{"pilot":"anthropic","anthropicKey":"sk-ant-MADEUPSECRET123","copilot":"other","otherToken":"tok-MADEUP987"},"loginName":"madeup-login-name"}')
    $oldSet = $script:SettingsFile; $script:SettingsFile = $secret
    try {
        $names = @('green one', 'blue two', 'red three', 'gold four'); $stages = @('found', 'designed', 'built', 'posted'); $mfs = @()
        for ($i = 0; $i -lt 4; $i++) {
            $cd = Join-Path (Join-Path $recs 'Highlights') "recording $($i % 2)"; $mf = Join-Path $cd 'clips.json'; $mfs += $mf
            $en = [pscustomobject]@{ clip = $names[$i]; title = "Headline $($names[$i])"; needsHeadline = $false }; if ($i -gt 0) { $en | Add-Member -NotePropertyName moment -NotePropertyValue ([pscustomobject]@{ pieces = @([pscustomobject]@{ start = 1; end = 5; what = 'x' }) }) }
            $es = @(Read-ClipRecordEntries $mf) + @($en)
            Save-MtEntries $mf $es
        }
        $n = Add-MissingClipRecords $recs; Equal $n 4
        [void](Set-ClipRecordStage $mfs[2] 'red three' 'built' 'the app' 'made in the test'); [void](Set-ClipRecordStage $mfs[3] 'gold four' 'posted' 'the app' 'saved in the test')
        $page = Join-Path (Join-Path $recs 'Library page') 'index.html'; if (-not (Test-Path -LiteralPath $page)) { throw 'no page was written when the records were' }
        $path2 = Export-LibraryPage $recs; Equal $path2 $page
        $html = [IO.File]::ReadAllText($page)
        $rows = @(Read-MtPageRows $html); Equal $rows.Count 4; foreach ($nm in $names) { if (-not @($rows | Where-Object { $_.clip -eq $nm })) { throw "no row for $nm" } }
        foreach ($st in $stages) { if (-not @($rows | Where-Object { $_.stage -eq $st })) { throw "no row at stage $st" } }
        foreach ($bad in ':\', '\\', 'C:/', 'D:/', (Get-ClipTempDir), $script:mtBase, 'clipstudio-machine-tests') { if ($html.Contains($bad)) { throw "the page has ""$bad""" } }
        foreach ($bad in 'sk-ant', 'MADEUPSECRET', 'anthropicKey', 'otherToken', 'tok-MADEUP', 'madeup-login', 'pilot', 'copilot') { if ($html.Contains($bad)) { throw "the page has ""$bad""" } }
        if ($html -match '(?i)key|token|sk-') { throw "the page has $($Matches[0])" }
        if ($html -match '(?i)\bsrc\s*=|href\s*=|url\(|@import|https?:|//cdn|<link|<img|<iframe') { throw "the page reaches outside itself: $($Matches[0])" }
        if (-not ($html -match 'Inter' -and $html -match 'Segoe UI' -and $html -match '#6d4aff')) { throw 'the page is not in the studio look' }
        $before = [IO.File]::GetLastWriteTimeUtc($page).Ticks; Start-Sleep -Milliseconds 30
        [void](Set-ClipRecordNumbers $mfs[3] 'gold four' @{ likes = 4321; views = 98765 })
        $rows2 = @(Read-MtPageRows ([IO.File]::ReadAllText($page))); $g = @($rows2 | Where-Object { $_.clip -eq 'gold four' })[0]
        Equal $g.likes 4321; Equal $g.views 98765; if ([IO.File]::GetLastWriteTimeUtc($page).Ticks -eq $before) { throw 'the page was not written again' }
        $by = @(Get-LibraryRows $recs); Equal $by.Count 4; $row = @($by | Where-Object { $_.Clip -eq 'gold four' })[0]; Equal $row.Stage 'posted'; Equal $row.Likes 4321; Equal $row.Recording 'recording 1'; Equal $row.Title 'Headline gold four'; Equal $row.MetaFile $mfs[3]
    } finally { $script:SettingsFile = $oldSet } }

# ---------- the makes: the render rule and the smoke test (they need ffmpeg) ----------
if (-not $script:mtHaveFf) { $why = 'the makes of the render rule and the smoke test: ffmpeg and ffprobe were not found on this PC'; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $why } else { Write-Output "  SKIPPED  $why" } }
else {
    $script:mtRecs = New-MtRecs 'make'; $env:CLIPSTUDIO_RECORDINGS = $script:mtRecs
    $script:mtBaseName = 'rule rec highlight 01 at 0-00-05'; $script:mtCd = New-MtFoundClip $script:mtRecs 'rule rec' $script:mtBaseName 6; $script:mtMf = Join-Path $script:mtCd 'clips.json'; $script:mtFound = Join-Path $script:mtCd "$script:mtBaseName.mp4"
    Check 'NO RECORD: the clip maker says so in one sentence, makes nothing and ends with 2; the clip''s folder is untouched' {
        $snap = Get-MtSnap $script:mtCd; $r = Invoke-MtConvert $script:mtFound
        Equal $r.Code 2; Equal $r.Out 'This clip has no record yet, so it was not made. Open the Library and it is given one.'
        Equal (@(Compare-MtSnap $snap (Get-MtSnap $script:mtCd)).Count) 0; Equal ((Get-MtSnap $script:mtCd).Count) 1; if (Test-Path -LiteralPath (Join-Path $script:mtCd 'Formatted')) { throw 'a Formatted folder was made' }
        Equal (@(Get-ChildItem -LiteralPath $script:mtCd -Recurse -File | Where-Object { $_.Name -ne 'clips.json' -and $_.Name -ne "$script:mtBaseName.mp4" }).Count) 0 }
    Check 'no clips.json at all, or a clip with no entry in it, is refused the same way' {
        $lone = Join-Path $script:mtBase 'lone'; New-Item -ItemType Directory -Force $lone | Out-Null; Copy-Item -LiteralPath $script:mtFound -Destination (Join-Path $lone 'lone.mp4')
        $r = Invoke-MtConvert (Join-Path $lone 'lone.mp4'); Equal $r.Code 2; Equal $r.Out 'This clip has no record yet, so it was not made. Open the Library and it is given one.'; Equal (@(Get-ChildItem -LiteralPath $lone -Recurse).Count) 1
        Save-MtEntries (Join-Path $lone 'clips.json') @([pscustomobject]@{ clip = 'somebody else' }); $r = Invoke-MtConvert (Join-Path $lone 'lone.mp4'); Equal $r.Code 2
        Equal (@(Get-ChildItem -LiteralPath $lone -Recurse -File).Count) 2 }
    Check 'a clip with a record below approved is made as it always was: the same name, no suffix, the record says built' {
        [void](New-ClipRecord $script:mtMf $script:mtBaseName 'new'); $r = Invoke-MtConvert $script:mtFound; if ($r.Code -ne 0) { throw "ended with $($r.Code): $($r.Out)" }
        $fm = Join-Path $script:mtCd 'Formatted'; $files = @(Get-ChildItem -LiteralPath $fm -File | ForEach-Object { $_.Name }); if ($files -notcontains "$script:mtBaseName fill 9x16.mp4") { throw "made: $($files -join ', ')" }
        if (@($files | Where-Object { $_ -match ' v\d+' -or $_ -like '~*' }).Count) { throw "unexpected: $($files -join ', ')" }
        $rc = @(Read-ClipRecordEntries $script:mtMf)[0].record; Equal $rc.stage 'built'; Equal @($rc.built).Count 1; Equal @($rc.built)[0].file "$script:mtBaseName fill 9x16.mp4"; if ($null -ne @($rc.built)[0].hisWord) { throw 'a word of his was invented' }
        Equal @($rc.built)[0].layout 'fill'; if (@($rc.built)[0].size -lt 1000) { throw 'no size' }; Equal @($rc.built)[0].app ([IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()); Equal @($rc.built)[0].foundClip.name "$script:mtBaseName.mp4"
        Equal @($rc.built)[0].foundClip.size ((Get-Item -LiteralPath $script:mtFound).Length) }
    Check 'APPROVED WITHOUT HIS WORD: refused in one sentence, ends with 2, and every file in the clip''s folder is byte for byte as it was' {
        [void](Set-ClipRecordStage $script:mtMf $script:mtBaseName 'approved' 'you' 'He approved it in the test.' 'W-9001')
        $snap = Get-MtSnap $script:mtCd; $r = Invoke-MtConvert $script:mtFound; if ($r.Code -ne 2) { throw "ended with $($r.Code): $($r.Out)" }; Equal $r.Out 'This clip is approved, so it is not made again without your word.'
        $d = @(Compare-MtSnap $snap (Get-MtSnap $script:mtCd)); if ($d.Count) { throw ($d -join '; ') }; Equal ((Get-MtSnap $script:mtCd).Count) $snap.Count
    }
    Check 'APPROVED WITH HIS WORD: a new " v1" and then " v2" are made beside the old files, which keep their bytes and times; the record says rendered, with his word' {
        $snap0 = Get-MtSnap $script:mtCd; $r = Invoke-MtConvert $script:mtFound 'W-0538: re-make it'; if ($r.Code -ne 0) { throw "ended with $($r.Code): $($r.Out)" }
        $snap1 = Get-MtSnap $script:mtCd; $d = @(Compare-MtSnap $snap0 $snap1); if ($d.Count) { throw "after v1: $($d -join '; ')" }
        $new1 = @($snap1.Keys | Where-Object { -not $snap0.ContainsKey($_) }); if (-not ($new1 -match "fill 9x16 v1\.mp4$")) { throw "no v1 file: $($new1 -join ', ')" }; foreach ($n in $new1) { if ($n -notmatch ' v1(\.| )') { throw "a file without the suffix was written: $n" } }
        $r = Invoke-MtConvert $script:mtFound 'W-0538: again'; if ($r.Code -ne 0) { throw "ended with $($r.Code): $($r.Out)" }
        $snap2 = Get-MtSnap $script:mtCd; $d = @(Compare-MtSnap $snap1 $snap2); if ($d.Count) { throw "after v2: $($d -join '; ')" }
        $new2 = @($snap2.Keys | Where-Object { -not $snap1.ContainsKey($_) }); if (-not ($new2 -match "fill 9x16 v2\.mp4$")) { throw "no v2 file: $($new2 -join ', ')" }; foreach ($n in $new2) { if ($n -notmatch ' v2(\.| )') { throw "a file without the suffix was written: $n" } }
        if (@($snap2.Keys | Where-Object { $_ -match '~' }).Count) { throw 'a side file was left behind' }
        $rc = @(Read-ClipRecordEntries $script:mtMf)[0].record; Equal $rc.stage 'rendered'; Equal @($rc.built).Count 3; Equal @($rc.built)[1].file "$script:mtBaseName fill 9x16 v1.mp4"; Equal @($rc.built)[1].hisWord 'W-0538: re-make it'; Equal @($rc.built)[2].file "$script:mtBaseName fill 9x16 v2.mp4"
        Equal @($rc.stages)[-1].hisWord 'W-0538: again'; Equal @($rc.stages)[-1].stage 'rendered'; Equal @($rc.versions).Count 3; Equal @($rc.built)[0].file "$script:mtBaseName fill 9x16.mp4"
        $row = @(Get-LibraryRows $script:mtRecs)[0]; Equal $row.Stage 'rendered'; Equal $row.Versions 3; Equal (Split-Path $row.Finished -Leaf) "$script:mtBaseName fill 9x16 v2.mp4" }
    Check 'a re-made version is a finished clip: right size, picture and sound' {
        $v1 = Join-Path (Join-Path $script:mtCd 'Formatted') "$script:mtBaseName fill 9x16 v1.mp4"; $st = @(Get-MtStreams $v1); Equal "$(($st | Where-Object { $_.codec_type -eq 'video' }).width)x$(($st | Where-Object { $_.codec_type -eq 'video' }).height)" '1080x1920'; if (-not ($st | Where-Object { $_.codec_type -eq 'audio' })) { throw 'no sound' }
        if ([Math]::Abs((Get-MtLength $v1) - 6) -gt 0.3) { throw "length $(Get-MtLength $v1)" } }

    # ---- the smoke test: a made-up 40 s recording -> a found clip of 30 s -> record -> make under the rule -> library -> page ----
    $script:smRecs = New-MtRecs 'smoke'; $env:CLIPSTUDIO_RECORDINGS = $script:smRecs
    $script:smName = '2031-05-06 07-08-09'; $script:smRec = Join-Path $script:smRecs "$($script:smName).mp4"; $script:smCd = Join-Path (Join-Path $script:smRecs 'Highlights') $script:smName; $script:smBase = "$($script:smName) highlight 01 at 0-00-05"; $script:smFound = Join-Path $script:smCd "$($script:smBase).mp4"
    $script:smOk = $true
    Check 'smoke: a made-up 40 s recording is made, and a found clip of 30 s is cut from it with an entry' {
        Invoke-MtFf @('-f', 'lavfi', '-i', 'testsrc=s=1280x720:r=30:d=40', '-f', 'lavfi', '-i', 'sine=f=300:r=48000', '-shortest', '-c:v', 'libx264', '-preset', 'ultrafast', '-g', '30', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-ac', '2', $script:smRec)
        New-Item -ItemType Directory -Force $script:smCd | Out-Null
        Invoke-MtFf @('-ss', '5', '-i', $script:smRec, '-t', '30', '-c', 'copy', $script:smFound)
        Save-MtEntries (Join-Path $script:smCd 'clips.json') @([pscustomobject]@{ clip = $script:smBase; title = ''; needsHeadline = $true; recStart = 5.0; recLength = 30.0 })
        if ([Math]::Abs((Get-MtLength $script:smFound) - 30) -gt 0.5) { throw "the found clip is $(Get-MtLength $script:smFound) s" } }
    Check 'smoke: the record is made from the recording (its name, size, time, 30 picture rate) and starts at "found"' {
        $r = New-ClipRecord (Join-Path $script:smCd 'clips.json') $script:smBase 'new' $script:smRec
        Equal $r.stage 'found'; Equal $r.source.recording "$($script:smName).mp4"; Equal $r.source.size ((Get-Item -LiteralPath $script:smRec).Length); Equal $r.source.foundSize ((Get-Item -LiteralPath $script:smFound).Length); Equal $r.fpsHow 'measured'; Equal $r.fps 30; Equal $r.audioOffsetHow 'measured'
        if ([Math]::Abs([double]$r.audioOffset) -gt 0.2) { throw "offset $($r.audioOffset)" }; if (@($r.notFilled) -match 'recording is not on this PC') { throw 'the recording was there' } }
    Check 'smoke: the clip is made under the rule, 30 s long with picture and sound, and the record says built' {
        $r = Invoke-MtConvert $script:smFound; if ($r.Code -ne 0) { throw "ended with $($r.Code): $($r.Out)" }
        $script:smFin = Join-Path (Join-Path $script:smCd 'Formatted') "$($script:smBase) fill 9x16.mp4"; if (-not (Test-Path -LiteralPath $script:smFin)) { throw 'no finished clip' }
        $len = Get-MtLength $script:smFin; if ([Math]::Abs($len - 30) -gt 0.2) { throw "it is $len seconds long" }
        $st = @(Get-MtStreams $script:smFin); $v = $st | Where-Object { $_.codec_type -eq 'video' }; if (-not $v -or -not ($st | Where-Object { $_.codec_type -eq 'audio' })) { throw 'picture or sound is missing' }; Equal "$($v.width)x$($v.height)" '1080x1920'
        $rc = @(Read-ClipRecordEntries (Join-Path $script:smCd 'clips.json'))[0].record; Equal $rc.stage 'built'; Equal @($rc.built).Count 1; Equal @($rc.built)[0].settingsSha1 ((Get-FileHash -LiteralPath $script:mtSet -Algorithm SHA1).Hash.ToLower()); Equal @($rc.stages).Count 2 }
    Check 'smoke: the library row says built and has the finished clip, and the page shows it' {
        $row = @(Get-LibraryRows $script:smRecs); Equal $row.Count 1; Equal $row[0].Stage 'built'; Equal $row[0].Finished $script:smFin; Equal $row[0].Recording $script:smName; Equal $row[0].Title 'not written'
        $html = [IO.File]::ReadAllText((Join-Path (Join-Path $script:smRecs 'Library page') 'index.html')); $rows = @(Read-MtPageRows $html)
        Equal $rows.Count 1; Equal $rows[0].stage 'built'; Equal $rows[0].finished 'True'; if ($html.Contains($script:smRecs)) { throw 'a path is in the page' } }
    Check 'smoke: frames at 1, 15 and 29 seconds are real pictures (kept in CLIPSTUDIO_SMOKE_FRAMES when that is set)' {
        $keep = $env:CLIPSTUDIO_SMOKE_FRAMES; if ($keep) { New-Item -ItemType Directory -Force $keep | Out-Null }; $fr = Join-Path $script:mtBase 'frames'; New-Item -ItemType Directory -Force $fr | Out-Null
        foreach ($t in 1, 15, 29) {
            $jpg = Join-Path $fr "machine-r1-smoke-$($t)s.jpg"; Invoke-MtFf @('-ss', "$t", '-i', $script:smFin, '-frames:v', '1', '-update', '1', '-q:v', '2', $jpg); if (-not (Test-Path -LiteralPath $jpg) -or (Get-Item -LiteralPath $jpg).Length -lt 3000) { throw "no frame at $t s" }
            if ($keep) { Copy-Item -LiteralPath $jpg -Destination (Join-Path $keep "machine-r1-smoke-$($t)s.jpg") -Force } } }
}
$env:CLIPSTUDIO_RECORDINGS = $script:mtOld['CLIPSTUDIO_RECORDINGS']; $env:CLIP_BRAND_FILE = $script:mtOld['CLIP_BRAND_FILE']; $env:CLIP_SOCIALS_FILE = $script:mtOld['CLIP_SOCIALS_FILE']
Remove-Item -LiteralPath $script:mtBase -Recurse -Force -ErrorAction SilentlyContinue
try { $mtParent = Split-Path $script:mtBase -Parent; if (-not @(Get-ChildItem -LiteralPath $mtParent -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $mtParent -Force -ErrorAction SilentlyContinue } } catch { Add-SilentError $_ }
