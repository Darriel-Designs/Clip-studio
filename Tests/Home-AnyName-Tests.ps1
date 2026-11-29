# M23: on a Mac a film of ANY name in the recordings folder is a recording (Home-Model.ps1 Test-HomeRecordingFile: the list, Find-HomeRecording, the menu's count), its
# time is the file's own when the name has none (Get-HomeRecWhen, Review-Model.ps1 Get-RvRecLabel / Get-RvRecDay), and /api/home's Skipped counts only what is still
# left out (found-clip look-alikes, empty films, partial downloads). The SAME made-up folder with no seam (this PC: Windows) lists only the date-named one, as before.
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
            Test-AnSame (@($l | ForEach-Object { $_.File.Name }) -join '|') 'IMG_1234.MOV|Grammys review.mov|2026-10-17 22-19-16.mkv' 'the list'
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
