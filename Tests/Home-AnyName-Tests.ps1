# M23: on a Mac a film of ANY name in the recordings folder is a recording (Home-Model.ps1 Test-HomeRecordingFile: the list, Find-HomeRecording, the menu's count), its
# time is the file's own when the name has none (Get-HomeRecWhen, Review-Model.ps1 Get-RvRecLabel / Get-RvRecDay), and /api/home's Skipped counts only what is still
# left out (found-clip look-alikes, empty films, partial downloads). The SAME made-up folder with no seam (this PC: Windows) lists only the date-named one, as before.
# M24: on a Mac the list is newest first by the file's own time; on Windows the same made-up films come out in name order, as before.
# In this process: the Mac is the per-test seam (CLIP_PLATFORM_TEST=1, CLIP_PLATFORM=mac), set inside each check and cleared after it. Nothing of the app's own is
# touched: a made-up recordings folder of tiny files in a temp folder, only read (checked). Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Home-AnyName-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Home-AnyName-Tests.ps1
# ASCII-only source.
$anAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($anAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "M23: a recording of any name on a Mac (PowerShell $($PSVersionTable.PSVersion)):"
if ($env:CLIP_PLATFORM -or $env:CLIP_PLATFORM_TEST) { throw 'CLIP_PLATFORM is set in this process: the Mac seam is a check''s own, never a whole run''s' }

$anTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-anyname-tests-' + [Guid]::NewGuid().ToString('N'))
$anRecs = Join-Path $anTmp 'recs'; [void](New-Item -ItemType Directory -Force $anRecs)
foreach ($n in 'Grammys review.mov', 'IMG_1234.MOV', '2026-10-17 22-19-16.mkv', 'x highlight 01 at 0-10.mp4', 'half.mov.part', '.hidden.mov', 'notes.txt') { [IO.File]::WriteAllBytes((Join-Path $anRecs $n), [byte[]](1, 2, 3)) }
[IO.File]::WriteAllBytes((Join-Path $anRecs 'empty.mov'), [byte[]]@())
foreach ($sub in 'Camera', 'Other') { $d = Join-Path $anRecs $sub; [void](New-Item -ItemType Directory -Force $d); [IO.File]::WriteAllBytes((Join-Path $d 'in a folder.mov'), [byte[]](1, 2, 3)) }
$anHd = Join-Path (Join-Path $anRecs 'Highlights') 'Grammys review'; [void](New-Item -ItemType Directory -Force $anHd)
[IO.File]::WriteAllBytes((Join-Path $anHd 'Grammys review highlight 01 at 0-05.mp4'), [byte[]](1, 2, 3))
$anTime = New-Object DateTime 2026, 3, 4, 17, 6, 7; [IO.File]::SetLastWriteTime((Join-Path $anRecs 'Grammys review.mov'), $anTime)
$anBefore = @(Get-ChildItem -LiteralPath $anRecs -Recurse -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$(if (-not $_.PSIsContainer) { "$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" })" }) -join ';'
# M24: a second made-up folder for the list's order: films of any name, each given its own time so that time order and name order differ (two share one time),
# and an empty folder (no rows, not one empty row)
$anOrd = Join-Path $anTmp 'order'; [void](New-Item -ItemType Directory -Force $anOrd)
$anEmpty = Join-Path $anTmp 'empty'; [void](New-Item -ItemType Directory -Force $anEmpty)
$anOrdTimes = [ordered]@{
    'holiday clip.m4v' = (New-Object DateTime 2026, 6, 1, 8, 30, 0); 'take [1].mp4' = (New-Object DateTime 2026, 11, 20, 10, 0, 0); 'a tie.mov' = (New-Object DateTime 2026, 9, 9, 12, 0, 0)
    '2026-10-17 22-19-16.mkv' = (New-Object DateTime 2026, 1, 5, 14, 0, 0); 'IMG_1234.MOV' = (New-Object DateTime 2026, 11, 25, 20, 15, 0); 'b tie.mov' = (New-Object DateTime 2026, 9, 9, 12, 0, 0)
    'Grammys review.mov' = (New-Object DateTime 2026, 3, 4, 17, 6, 7); '2026-01-02 03-04-05.mp4' = (New-Object DateTime 2026, 11, 28, 9, 0, 0)
}
foreach ($n in @($anOrdTimes.Keys)) { $p = Join-Path $anOrd $n; [IO.File]::WriteAllBytes($p, [byte[]](1, 2, 3)); [IO.File]::SetLastWriteTime($p, $anOrdTimes[$n]) }
function Get-AnOrder([string]$Folder) { $env:CLIPSTUDIO_RECORDINGS = $Folder; try { return (@(Get-HomeRecordings | ForEach-Object { $_.File.Name }) -join '|') } finally { $env:CLIPSTUDIO_RECORDINGS = $anRecs } }
function Get-AnCount([string]$Folder) { $env:CLIPSTUDIO_RECORDINGS = $Folder; try { return @(Get-HomeRecordings).Count } finally { $env:CLIPSTUDIO_RECORDINGS = $anRecs } }
# M24d: Found clips' streams (Review-Model.ps1 Get-RvRecs) on a made-up recordings folder: films with set times whose names sort the other way, two with one
# time, and a stream whose film is gone ('gone': its clips folder's own time is used). The clips are made-up rows (Rec, Dir), two for one stream.
$anRv = Join-Path $anTmp 'rv'; [void](New-Item -ItemType Directory -Force $anRv)
$anRvTimes = [ordered]@{ 'b film.mov' = (New-Object DateTime 2026, 11, 20, 10, 0, 0); '2026-01-02 03-04-05.mkv' = (New-Object DateTime 2026, 11, 25, 9, 0, 0); 'Zed.mp4' = (New-Object DateTime 2026, 5, 5, 5, 5, 0)
    'y tie.mov' = (New-Object DateTime 2026, 7, 7, 7, 0, 0); 'x tie.mov' = (New-Object DateTime 2026, 7, 7, 7, 0, 0) }
foreach ($n in @($anRvTimes.Keys)) { $p = Join-Path $anRv $n; [IO.File]::WriteAllBytes($p, [byte[]](1, 2, 3)); [IO.File]::SetLastWriteTime($p, $anRvTimes[$n]) }
$anRvGone = Join-Path (Join-Path $anRv 'Highlights') 'gone'; [void](New-Item -ItemType Directory -Force $anRvGone); [IO.Directory]::SetLastWriteTime($anRvGone, (New-Object DateTime 2026, 9, 1, 12, 0, 0))
$anRvClips = @(foreach ($r in 'Zed', 'b film', 'gone', 'x tie', '2026-01-02 03-04-05', 'y tie', 'b film') { [pscustomobject]@{ Rec = $r; Dir = (Join-Path (Join-Path $anRv 'Highlights') $r) } })
function Get-AnRvOrder { $env:CLIPSTUDIO_RECORDINGS = $anRv; try { return (@(Get-RvRecs $anRvClips) -join '|') } finally { $env:CLIPSTUDIO_RECORDINGS = $anRecs } }

$anEnvWas = @{}; foreach ($k in 'CLIPSTUDIO_RECORDINGS', 'CLIP_PLATFORM', 'CLIP_PLATFORM_TEST') { $anEnvWas[$k] = [Environment]::GetEnvironmentVariable($k, 'Process') }
$env:CLIPSTUDIO_RECORDINGS = $anRecs
. (Join-Path $root 'Common.ps1')
. (Join-Path $root 'Home-Model.ps1')
. (Join-Path $root 'Review-Model.ps1')
function Test-AnSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Use-AnMac([scriptblock]$Do) { $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; try { if (Test-ClipIsWindows) { throw 'the seam did not take' }; & $Do } finally { $env:CLIP_PLATFORM_TEST = $anEnvWas['CLIP_PLATFORM_TEST']; $env:CLIP_PLATFORM = $anEnvWas['CLIP_PLATFORM'] } }
$anFilm = Get-Item -LiteralPath (Join-Path $anRecs 'Grammys review.mov')

try {
    Check 'a Mac: every film of the four kinds in the folder itself is listed whatever its name; a found-clip look-alike, an empty film, a partial, a dot file and films in sub-folders are not' {
        Use-AnMac {
            $l = @(Get-HomeRecordings)
            $ln = [string[]]@($l | ForEach-Object { $_.File.Name }); [Array]::Sort($ln, [StringComparer]::Ordinal)
            Test-AnSame ($ln -join '|') '2026-10-17 22-19-16.mkv|Grammys review.mov|IMG_1234.MOV' 'the list (which films; their order is M24''s check below)'
            Test-AnSame @($l | Where-Object { $_.File.Name -eq 'Grammys review.mov' })[0].Highlights 1 'its found clip (Highlights\Grammys review)'
            Test-AnSame (Find-HomeRecording 'Grammys review.mov').File.FullName $anFilm.FullName 'Find-HomeRecording'
            foreach ($n in 'x highlight 01 at 0-10.mp4', 'half.mov.part', 'empty.mov', '.hidden.mov', 'Camera\in a folder.mov', 'Camera/in a folder.mov', '..\recs\Grammys review.mov', 'grammys review.mov') { if (Find-HomeRecording $n) { throw "found: $n" } }
        }
    }
    Check 'a Mac: /api/home''s Skipped counts only what is still left out (the look-alike, the empty film, the partial), and no film is both listed and skipped' {
        Use-AnMac {
            $door = Get-HomeFolderDoor
            Test-AnSame $door.Skipped 3 'Skipped'; Test-AnSame (@($door.SkippedNames) -join '|') 'empty.mov|half.mov.part|x highlight 01 at 0-10.mp4' 'SkippedNames'
            $listed = @(Get-HomeRecordings | ForEach-Object { $_.File.Name })
            foreach ($n in @($door.SkippedNames)) { if ($listed -contains $n) { throw "both listed and skipped: $n" } }
        }
    }
    Check 'M24c: the skipped-videos sentence is sent whole as SkippedLine in AMBER''s words (0, 1, 2 letter for letter; the Mac door 3; Windows none), and today''s fields stay' {
        Test-AnSame (Get-HomeSkippedLine 0) '' 'none'
        Test-AnSame (Get-HomeSkippedLine 1) '1 video here is not shown. It is still copying, or its name looks like a found clip.' 'one'
        Test-AnSame (Get-HomeSkippedLine 2) '2 videos here are not shown. Each is still copying, or has a name that looks like a found clip.' 'two'
        Use-AnMac {
            $door = Get-HomeFolderDoor
            Test-AnSame $door.SkippedLine '3 videos here are not shown. Each is still copying, or has a name that looks like a found clip.' 'the Mac door'
            Test-AnSame $door.Skipped 3 'Skipped as today'; Test-AnSame $door.ExpectedName 'A film still being copied, or named like a found clip (with "highlight 01 at" in it), is not listed' 'ExpectedName as today'
        }
        if (Test-ClipIsWindows) { $door = Get-HomeFolderDoor; Test-AnSame $door.SkippedLine '' 'Windows'; Test-AnSame $door.Skipped 0 'Windows Skipped as today'; Test-AnSame $door.ExpectedName '' 'Windows ExpectedName as today' }
    }
    Check 'a Mac: the time of a name with no date in it is the file''s own (Get-HomeRecWhen; Found clips'' label and day); a date name keeps the time in its name' {
        Use-AnMac {
            Test-AnSame (Get-HomeRecWhen $anFilm) $anTime.ToString('ddd d MMM, h:mm tt') 'Get-HomeRecWhen'
            $inv = [Globalization.CultureInfo]::InvariantCulture
            Test-AnSame (Get-RvRecLabel 'Grammys review') $anTime.ToString('ddd d MMM, h:mm tt', $inv) 'Get-RvRecLabel'
            Test-AnSame (Get-RvRecDay 'Grammys review') $anTime.ToString('ddd d MMM', $inv) 'Get-RvRecDay'
            Test-AnSame (Get-RvRecLabel 'not in the folder') 'not in the folder' 'a name with no film keeps its name'
            $dated = Get-Item -LiteralPath (Join-Path $anRecs '2026-10-17 22-19-16.mkv')
            Test-AnSame (Get-HomeRecWhen $dated) ((New-Object DateTime 2026, 10, 17, 22, 19, 16).ToString('ddd d MMM, h:mm tt')) 'a date name'
        }
    }
    Check 'this PC (no seam, Windows): the SAME folder lists only the date-named one, nothing of any name is found, nothing is counted, the labels are today''s' {
        if (-not (Test-ClipIsWindows)) { Skip 'not Windows: the Windows answer was not checked'; return }
        Test-AnSame (@(Get-HomeRecordings | ForEach-Object { $_.File.Name }) -join '|') '2026-10-17 22-19-16.mkv' 'the list'
        if (Find-HomeRecording 'Grammys review.mov') { throw 'a film of any name was found on Windows' }
        $door = Get-HomeFolderDoor; Test-AnSame $door.Skipped 0 'Skipped'; Test-AnSame $door.ExpectedName '' 'ExpectedName'
        Test-AnSame (Get-HomeRecWhen $anFilm) 'that day' 'Get-HomeRecWhen (as today)'; Test-AnSame (Get-RvRecLabel 'Grammys review') 'Grammys review' 'Get-RvRecLabel (as today)'
        if (Get-Command Test-HomeRecordingFile -ErrorAction SilentlyContinue) { Test-AnSame (Test-HomeRecordingFile $anFilm) $false 'Test-HomeRecordingFile' }      # absent in the code before M23
    }
    Check 'M24 a Mac: the list is newest first by the file''s own time whatever the name; the same time goes by name (ordinal, Z to A); an empty folder has no rows' {
        Use-AnMac {
            Test-AnSame (Get-AnOrder $anOrd) '2026-01-02 03-04-05.mp4|IMG_1234.MOV|take [1].mp4|b tie.mov|a tie.mov|holiday clip.m4v|Grammys review.mov|2026-10-17 22-19-16.mkv' 'the order'
            Test-AnSame (Get-AnCount $anEmpty) 0 'an empty folder'
        }
    }
    Check 'M24 this PC (no seam, Windows): the SAME order folder is in name order, Z to A, exactly as today (by time it would be the other way round); an empty folder has no rows' {
        if (-not (Test-ClipIsWindows)) { Skip 'not Windows: the Windows order was not checked'; return }
        Test-AnSame (Get-AnOrder $anOrd) '2026-10-17 22-19-16.mkv|2026-01-02 03-04-05.mp4' 'the order'
        $today = @(Get-ChildItem -LiteralPath $anOrd -File -ErrorAction SilentlyContinue | Where-Object { Test-HomeRecordingFile $_ } | Sort-Object Name -Descending | ForEach-Object { $_.Name }) -join '|'      # the pipeline as it was before M24
        Test-AnSame (Get-AnOrder $anOrd) $today 'the same as the code before M24'
        Test-AnSame (Get-AnCount $anEmpty) 0 'an empty folder'
    }
    Check 'M24d a Mac: Found clips'' streams are newest first by the recording''s own time (a gone film: its clips folder''s time; one time: by name, Z to A), so Newer (index - 1) is never older' {
        Use-AnMac {
            Test-AnSame (Get-AnRvOrder) '2026-01-02 03-04-05|b film|gone|y tie|x tie|Zed' 'the streams'
            $when = @{ '2026-01-02 03-04-05' = $anRvTimes['2026-01-02 03-04-05.mkv']; 'b film' = $anRvTimes['b film.mov']; 'gone' = (New-Object DateTime 2026, 9, 1, 12, 0, 0); 'y tie' = $anRvTimes['y tie.mov']; 'x tie' = $anRvTimes['x tie.mov']; 'Zed' = $anRvTimes['Zed.mp4'] }
            $o = @((Get-AnRvOrder) -split '\|')
            for ($i = 1; $i -lt $o.Count; $i++) { if ($when[$o[$i - 1]] -lt $when[$o[$i]]) { throw "Newer from $($o[$i]) would step to the older $($o[$i - 1])" } }      # the page: Newer = RecIndex - 1, CanNewer = RecIndex > 0
            $env:CLIPSTUDIO_RECORDINGS = $anRv; try { Test-AnSame @(Get-RvRecs @()).Count 0 'no clips, no streams' } finally { $env:CLIPSTUDIO_RECORDINGS = $anRecs }
        }
    }
    Check 'M24d this PC (no seam, Windows): Found clips'' streams of the SAME clips are in name order, Z to A, exactly as today' {
        if (-not (Test-ClipIsWindows)) { Skip 'not Windows: the Windows stream order was not checked'; return }
        Test-AnSame (Get-AnRvOrder) 'Zed|y tie|x tie|gone|b film|2026-01-02 03-04-05' 'the streams'
        Test-AnSame (Get-AnRvOrder) (@($anRvClips | ForEach-Object { $_.Rec } | Sort-Object -Unique -Descending) -join '|') 'the same as the code before M24d'
    }
    Check 'the folder was only read: the same names, and the files'' sizes and times (a folder''s own time is not compared: Windows may set it late), nothing added, moved or removed' {
        Test-AnSame (@(Get-ChildItem -LiteralPath $anRecs -Recurse -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$(if (-not $_.PSIsContainer) { "$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" })" }) -join ';') $anBefore 'the folder'
    }
} finally {
    foreach ($k in $anEnvWas.Keys) { [Environment]::SetEnvironmentVariable($k, $anEnvWas[$k], 'Process') }
}
try { Remove-Item -LiteralPath $anTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($anAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
