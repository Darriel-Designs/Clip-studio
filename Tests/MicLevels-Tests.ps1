# The microphone's own level along a clip (Get-MicLevels in Reaction-Layers.ps1), run for real (11-28).
# Why this file exists: on 11-28 errors.log showed the reading had failed on every clip since it was written ("The regular expression pattern \ is not valid", then a path
# ffmpeg refused), and the clip maker took the empty answer as "he did not talk over the song". The only test read the source text and never ran it.
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Skip and $root. Everything here is made up with ffmpeg in a temp folder. ASCII-only source.
Write-Output 'Microphone level:'
if (-not (Get-Command Get-MicLevels -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Reaction-Layers.ps1') }
$mlFf = $null; try { $mlFf = Get-ClipFfmpeg } catch { $mlFf = $null }
if (-not $mlFf -or -not (Test-Path -LiteralPath $mlFf)) { Skip 'the microphone level read off a made-up clip with two sound tracks (no ffmpeg on this PC)' }
else {
    $mlDir = Join-Path (Get-ClipTempDir) ('clipstudio-miclv-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $mlDir | Out-Null
    try {
        $mlClip = Join-Path $mlDir 'two tracks.mp4'
        # track 1 (the game or song): a steady tone. Track 2 (his microphone): silent for 2 s, then a loud tone for 2 s.
        & $mlFf -hide_banner -loglevel error -y -f lavfi -i 'testsrc=size=160x120:rate=30:duration=4' -f lavfi -i 'sine=frequency=440:duration=4' -f lavfi -i "aevalsrc='if(lt(t,2),0,0.5*sin(2*PI*880*t))':d=4:s=48000" -map 0:v -map 1:a -map 2:a -c:v libx264 -c:a aac $mlClip 2>$null
        Check 'the microphone level is really read off a clip with two sound tracks: readings come back, quiet where the microphone is silent and loud where it is not' {
            if (-not (Test-Path -LiteralPath $mlClip)) { throw 'the made-up clip was not made' }
            $m = @(Get-MicLevels $mlClip)
            if ($m.Count -lt 8) { throw "only $($m.Count) readings came back (an empty answer is what the fault of 11-28 gave)" }
            $early = @($m | Where-Object { $_.T -lt 1.5 }); $late = @($m | Where-Object { $_.T -gt 2.5 })
            if (-not $early.Count -or -not $late.Count) { throw 'no readings on one side of the 2 s mark' }
            $e = ($early | Measure-Object -Property Db -Maximum).Maximum; $l = ($late | Measure-Object -Property Db -Minimum).Minimum
            if (-not ($l -gt ($e + 20))) { throw "the loud half ($l dB) is not at least 20 dB above the silent half ($e dB)" }
        }
        Check 'a clip with one sound track gives no microphone readings and no error (there is no second track to read)' {
            $one = Join-Path $mlDir 'one track.mp4'
            & $mlFf -hide_banner -loglevel error -y -f lavfi -i 'testsrc=size=160x120:rate=30:duration=2' -f lavfi -i 'sine=frequency=440:duration=2' -map 0:v -map 1:a -c:v libx264 -c:a aac $one 2>$null
            $m = @(Get-MicLevels $one); if ($m.Count -ne 0) { throw "got $($m.Count) readings from a clip with one track" }
        }
        Check 'no page file of the app has the broken pattern again: -replace with a lone backslash' {
            $bad = @(Get-ChildItem -LiteralPath $root -Filter *.ps1 | Where-Object { [IO.File]::ReadAllText($_.FullName).Contains("-replace '\', ") } | ForEach-Object { $_.Name })
            if ($bad.Count) { throw ('a lone backslash is not a pattern: ' + ($bad -join ', ')) }
        }
    } finally { Remove-Item -LiteralPath $mlDir -Recurse -Force -ErrorAction SilentlyContinue }
}
