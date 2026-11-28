# Reading a picture: the TEXT READER (the lines of text on it, with their boxes) and the FACE FINDER (the faces on it,
# with their boxes), through one door each, for every machine. Every caller in the app asks these two:
#   Read-ClipFrameText <picture>   lines: Text, and X, Y, W, H as parts of the picture (0 to 1, from its top left corner)
#   Find-ClipFaces <picture>       faces: X, Y, Width, Height in the picture's own pixels
# and asks first whether the machine can, with Test-ClipCan 'ReadText' / 'FindFaces' (Platform.ps1).
#
# WHO DOES THE READING (Get-ClipVisionRoute):
#   Windows PowerShell 5.1   the reader and finder built into Windows (WinRT OcrEngine and FaceDetector), asked in this
#                            process by the app's own code below, exactly as before this file existed.
#   PowerShell 7 on Windows  WinRT is not reachable from PowerShell 7, so the same code runs in a Windows PowerShell 5.1
#                            child (Vision-Worker.ps1; powershell.exe is part of every Windows), started on the first
#                            question and kept for the rest of the process: every picture of a run goes to that one child.
#   a Mac                    nothing, until a helper is put in place: every Mac route (Apple's Vision framework through a
#                            small Swift program, Python with pyobjc, Tesseract) needs something installed, which is the
#                            owner's decision. The helper is helpers/clip-vision (or the program CLIP_VISION_HELPER names; a
#                            .ps1 there is run with the PowerShell running now). Without it both answers are "cannot", the
#                            callers take the fall-backs they already have for "no text reader", and nothing is faked.
#
# THE CONTRACT A HELPER KEEPS (the Windows child keeps it too, so a Mac helper can be dropped in without touching a caller):
#   - Started with no arguments. Reads requests from its standard input and writes answers to its standard output, one
#     JSON object per line, in ASCII (anything else written as \uXXXX), and nothing else on standard output.
#   - First line out, once it is ready:  {"ready":true,"can":["ReadText","FindFaces"],"name":"<what it is>"}
#     "can" lists only what really works on this machine (an empty list is allowed; then the app says it cannot).
#   - A request:  {"id":<n>,"op":"text"|"faces","path":"<full path of a PNG or JPEG file>"}
#   - Its answer, in the same order, the same id:
#       {"id":<n>,"ok":true,"width":<px>,"height":<px>,"lines":[{"text":"...","x":<px>,"y":<px>,"w":<px>,"h":<px>}, ...]}
#       {"id":<n>,"ok":true,"width":<px>,"height":<px>,"faces":[{"x":<px>,"y":<px>,"w":<px>,"h":<px>}, ...]}
#       {"id":<n>,"ok":false,"error":"<plain words>"}
#     Boxes are in the picture's own pixels (width x height as the file is, no rotation applied), from its TOP LEFT corner,
#     x to the right, y down (Apple's Vision gives parts of the picture from the bottom left: a Swift helper flips y and
#     multiplies). A line is the words the reader put on one line, its box the union of their boxes, lines in the reader's
#     own order (top to bottom for the Windows reader); its text trimmed. A face box is the face as the finder boxes it.
#     No line or no face is an empty list, not an error. An answer within 60 seconds, or the app stops the helper.
#   - It ends when its standard input closes (the app ended).
# Dot-sourced by Common.ps1 after Text.ps1, and by Vision-Worker.ps1. ASCII-only source.

# ---------- the reader and finder built into Windows (Windows PowerShell 5.1; moved here unchanged) ----------
$script:OcrEngine = $null; $script:OcrTried = $false; $script:OcrAsTask = $null
function Get-ScreenReader {
    if ($script:OcrTried) { return $script:OcrEngine }
    $script:OcrTried = $true
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
        $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
        $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
        $script:OcrAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    } catch { $script:OcrEngine = $null; Add-SilentError $_ }
    return $script:OcrEngine
}
# The lines of text in a picture: Text, and X, Y, W, H as parts of the picture (0 to 1).
function Read-ImageText([string]$path) {
    $eng = Get-ScreenReader; if (-not $eng) { return @() }
    $wait = { param($op, [Type]$t) $task = $script:OcrAsTask.MakeGenericMethod($t).Invoke($null, @($op)); [void]$task.Wait(20000); $task.Result }
    $file = & $wait ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    $stream = & $wait ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    try {
        $decoder = & $wait ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bmp = & $wait ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $iw = [double]$bmp.PixelWidth; $ih = [double]$bmp.PixelHeight
        $res = & $wait ($eng.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
        $out = @()
        foreach ($l in $res.Lines) {
            $x0 = 1e9; $y0 = 1e9; $x1 = 0.0; $y1 = 0.0
            foreach ($w in $l.Words) { $b = $w.BoundingRect; if ($b.X -lt $x0) { $x0 = $b.X }; if ($b.Y -lt $y0) { $y0 = $b.Y }; if ($b.X + $b.Width -gt $x1) { $x1 = $b.X + $b.Width }; if ($b.Y + $b.Height -gt $y1) { $y1 = $b.Y + $b.Height } }
            $out += [pscustomobject]@{ Text = ([string]$l.Text).Trim(); X = $x0 / $iw; Y = $y0 / $ih; W = ($x1 - $x0) / $iw; H = ($y1 - $y0) / $ih }
        }
        return $out
    } finally { $stream.Dispose() }
}
# The faces in a picture, by the face finder built into Windows (Common.ps1 had it; Get-FaceCentredCam in Common.ps1 tells what for).
$script:FaceDetector = $null; $script:FaceAsTask = $null
function Find-FacesInImage([string]$path) {
    if (-not $script:FaceDetector) {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
        $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
        $null = [Windows.Media.FaceAnalysis.FaceDetector, Windows.Media.FaceAnalysis, ContentType = WindowsRuntime]
        $script:FaceAsTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $t0 = $script:FaceAsTask.MakeGenericMethod([Windows.Media.FaceAnalysis.FaceDetector]).Invoke($null, @([Windows.Media.FaceAnalysis.FaceDetector]::CreateAsync())); [void]$t0.Wait(20000); $script:FaceDetector = $t0.Result
    }
    $wait = { param($op, [Type]$t) $task = $script:FaceAsTask.MakeGenericMethod($t).Invoke($null, @($op)); [void]$task.Wait(20000); $task.Result }
    $file = & $wait ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    $stream = & $wait ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    try {
        $decoder = & $wait ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bmp = & $wait ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $gray = [Windows.Graphics.Imaging.SoftwareBitmap]::Convert($bmp, [Windows.Graphics.Imaging.BitmapPixelFormat]::Gray8)
        return @((& $wait ($script:FaceDetector.DetectFacesAsync($gray)) ([System.Collections.Generic.IList[Windows.Media.FaceAnalysis.DetectedFace]])) | ForEach-Object { $_.FaceBox })
    } finally { $stream.Dispose() }
}

# ---------- the door ----------
# Who reads pictures on this machine: Kind 'inproc' (this process, Windows PowerShell 5.1), 'child' (a Windows PowerShell 5.1
# child, PowerShell 7 on Windows), 'helper' (a program keeping the contract above) or 'none', with Why in plain words.
function Get-ClipVisionRoute {
    $h = [string]$env:CLIP_VISION_HELPER
    if ($h) {
        if (-not (Test-Path -LiteralPath $h)) { return [pscustomobject]@{ Kind = 'none'; Exe = ''; Args = ''; Why = "CLIP_VISION_HELPER names $h, which is not there" } }
        if ($h -match '\.ps1$') { return [pscustomobject]@{ Kind = 'helper'; Exe = (Get-ClipHostExe); Args = "-NoProfile -ExecutionPolicy Bypass -File `"$h`""; Why = '' } }
        return [pscustomobject]@{ Kind = 'helper'; Exe = $h; Args = ''; Why = '' }
    }
    if ($PSVersionTable.PSEdition -ne 'Core') { return [pscustomobject]@{ Kind = 'inproc'; Exe = ''; Args = ''; Why = '' } }
    if (Test-ClipIsWindows) {
        $sr = [string]$env:SystemRoot; if (-not $sr) { $sr = 'C:\Windows' }
        $ps = Join-Path $sr 'System32\WindowsPowerShell\v1.0\powershell.exe'; $wk = Join-Path $PSScriptRoot 'Vision-Worker.ps1'
        if ((Test-Path -LiteralPath $ps) -and (Test-Path -LiteralPath $wk)) { return [pscustomobject]@{ Kind = 'child'; Exe = $ps; Args = "-NoProfile -ExecutionPolicy Bypass -File `"$wk`""; Why = '' } }
        return [pscustomobject]@{ Kind = 'none'; Exe = ''; Args = ''; Why = 'Windows PowerShell 5.1 (powershell.exe), which reaches the text reader and face finder built into Windows, was not found' }
    }
    $mac = Join-Path (Join-Path $PSScriptRoot 'helpers') 'clip-vision'
    if (Test-Path -LiteralPath $mac) { return [pscustomobject]@{ Kind = 'helper'; Exe = $mac; Args = ''; Why = '' } }
    return [pscustomobject]@{ Kind = 'none'; Exe = ''; Args = ''; Why = 'this machine has no text reader or face finder the app can use: on a Mac they need a helper program (helpers/clip-vision, its contract is in Vision.ps1) that is not installed' }
}
# The child or helper, started on the first question and kept: P (the process), Can (what it said it can), N (requests so far).
$script:ClipVisionWorker = $null; $script:ClipVisionStartMs = 0.0; $script:ClipVisionFaceOk = $null
function Stop-ClipVisionWorker { $w = $script:ClipVisionWorker; $script:ClipVisionWorker = $null; if ($w -and -not $w.P.HasExited) { try { $w.P.StandardInput.Close(); if (-not $w.P.WaitForExit(3000)) { $w.P.Kill() } } catch { } } }
function Start-ClipVisionWorker {
    $w = $script:ClipVisionWorker; if ($w -and -not $w.P.HasExited) { return $w }
    $r = Get-ClipVisionRoute; if ($r.Kind -ne 'child' -and $r.Kind -ne 'helper') { return $null }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $psi = New-Object Diagnostics.ProcessStartInfo $r.Exe, $r.Args; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true
    # Windows PowerShell 5.1's .NET writes the console's input encoding's mark (EF BB BF for UTF-8) into a child's standard input
    # before the first line (measured: the helper read a broken first request), so the child is started with ASCII, which has none
    $ie = $null; if ($PSVersionTable.PSEdition -ne 'Core') { try { $ie = [Console]::InputEncoding; [Console]::InputEncoding = [Text.Encoding]::ASCII } catch { $ie = $null } }
    try { $p = [Diagnostics.Process]::Start($psi) } finally { if ($ie) { try { [Console]::InputEncoding = $ie } catch { } } }
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(60000) -or $null -eq $t.Result) { try { $p.Kill() } catch { }; throw "the text reader ($($r.Exe)) did not say it was ready" }
    $hello = $t.Result | ConvertFrom-Json; if (-not $hello.ready) { try { $p.Kill() } catch { }; throw "the text reader ($($r.Exe)) did not start: $($t.Result)" }
    $script:ClipVisionStartMs = $sw.Elapsed.TotalMilliseconds
    $script:ClipVisionWorker = [pscustomobject]@{ P = $p; Can = @($hello.can | ForEach-Object { [string]$_ }); Name = [string]$hello.name; N = 0; Kind = $r.Kind }
    return $script:ClipVisionWorker
}
# One line of JSON in plain ASCII (the contract's form): ConvertTo-Json, then every other character as \uXXXX.
function ConvertTo-ClipAsciiJson($Value) { return [regex]::Replace(($Value | ConvertTo-Json -Compress -Depth 5), '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value }) }
# Asks the child or helper one question; its answer as an object, or it throws with what went wrong in words.
function Invoke-ClipVision([string]$Op, [string]$Path) {
    $w = Start-ClipVisionWorker; if (-not $w) { throw (Get-ClipVisionRoute).Why }
    $w.N++; $id = $w.N; $full = [IO.Path]::GetFullPath($Path)
    # the request's own ASCII bytes, one line
    $q = [Text.Encoding]::ASCII.GetBytes((ConvertTo-ClipAsciiJson ([ordered]@{ id = $id; op = $Op; path = $full })) + "`n"); $w.P.StandardInput.BaseStream.Write($q, 0, $q.Length); $w.P.StandardInput.BaseStream.Flush()
    $t = $w.P.StandardOutput.ReadLineAsync()
    if (-not $t.Wait(60000)) { Stop-ClipVisionWorker; throw "the text reader did not answer within 60 s about $full" }
    if ($null -eq $t.Result) { $script:ClipVisionWorker = $null; throw "the text reader ended while reading $full" }
    $a = $t.Result | ConvertFrom-Json
    if ([int]$a.id -ne $id) { Stop-ClipVisionWorker; throw "the text reader answered question $($a.id) to question $id" }
    if (-not $a.ok) { throw "the text reader could not read $($full): $($a.error)" }
    return $a
}
# Can this machine read text / find faces (Platform.ps1's Test-ClipCan asks this)?
function Test-ClipVisionReady([string]$What) {
    $r = Get-ClipVisionRoute
    if ($r.Kind -eq 'inproc') {
        if ($What -eq 'ReadText') { return [bool](Get-ScreenReader) }
        if ($null -eq $script:ClipVisionFaceOk) { $script:ClipVisionFaceOk = $false; try { Add-Type -AssemblyName System.Runtime.WindowsRuntime; $script:ClipVisionFaceOk = [bool]([Windows.Media.FaceAnalysis.FaceDetector, Windows.Media.FaceAnalysis, ContentType = WindowsRuntime]::IsSupported) } catch { Add-SilentError $_ } }
        return [bool]$script:ClipVisionFaceOk
    }
    if ($r.Kind -eq 'none') { return $false }
    try { $w = Start-ClipVisionWorker } catch { Add-SilentError $_; return $false }
    return [bool]($w -and ($w.Can -contains $What))
}
# Why this machine cannot read text or find faces, in plain words ('' when it can).
function Get-ClipVisionWhy([string]$What) {
    foreach ($n in @(([string]$env:CLIP_CAN_NOT) -split ',')) { if ($n.Trim() -eq $What) { return "$What is switched off here (CLIP_CAN_NOT)" } }
    $r = Get-ClipVisionRoute; if ($r.Why) { return $r.Why }
    if (-not (Test-ClipCan $What)) { return $(if ($What -eq 'ReadText') { 'the text reader on this machine is not available (no language for it, or it would not start)' } else { 'the face finder on this machine is not available' }) }
    return ''
}
# The lines of text in a picture: Text, and X, Y, W, H as parts of the picture (0 to 1). Throws, in words, when the machine cannot.
function Read-ClipFrameText([string]$Path) {
    if (-not (Test-ClipCan 'ReadText')) { throw "no text read off $([IO.Path]::GetFileName($Path)): $(Get-ClipVisionWhy 'ReadText')" }
    if ((Get-ClipVisionRoute).Kind -eq 'inproc') { return @(Read-ImageText $Path) }
    $a = Invoke-ClipVision 'text' $Path; $iw = [double]$a.width; $ih = [double]$a.height; if ($iw -le 0 -or $ih -le 0) { throw "the text reader gave no size for $Path" }
    return @($a.lines | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Text = ([string]$_.text).Trim(); X = [double]$_.x / $iw; Y = [double]$_.y / $ih; W = [double]$_.w / $iw; H = [double]$_.h / $ih } })
}
# The faces in a picture: X, Y, Width, Height in its pixels. Throws, in words, when the machine cannot.
function Find-ClipFaces([string]$Path) {
    if (-not (Test-ClipCan 'FindFaces')) { throw "no faces looked for in $([IO.Path]::GetFileName($Path)): $(Get-ClipVisionWhy 'FindFaces')" }
    if ((Get-ClipVisionRoute).Kind -eq 'inproc') { return @(Find-FacesInImage $Path) }
    $a = Invoke-ClipVision 'faces' $Path
    return @($a.faces | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ X = [double]$_.x; Y = [double]$_.y; Width = [double]$_.w; Height = [double]$_.h } })
}
