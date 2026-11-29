# TEST ONLY: stands in for the clip maker's scripts (Change-Clip.ps1, Chat-Clip.ps1, Convert-Clip.ps1) when a test web server runs with
# -Seam 'StandIn=<Script.ps1>>Tests/Web-Cancel-Standin.ps1' (Tests\Web-Cancel-Tests.ps1). It takes -StopFile and -ResultFile like the real ones; every other argument
# it is given lands in $args and is only recorded. It does what a maker does while it waits on its ffmpeg, with the engine's own Cancel parts (Jobs.ps1):
# Start-ClipStopWatch on the stop file, then ONE real ffmpeg child (two minutes of a test pattern at its own pace, into nothing: no file is written), waited on; when the stop file
# ends that child the script answers "cancelled" (exit 3), as P3's makers do. With CLIP_CANCEL_STANDIN_DEAF=1 it never looks at the stop file (a script that
# does not stop by itself: the route's fallback must end it). What it did goes to CLIP_CANCEL_STANDIN_RECORD\<its pid>.json (and <pid>.stopped when it stopped
# by itself). It changes no clip, asks no AI, renders nothing. ASCII-only source.
param([string]$StopFile, [string]$ResultFile)
$ErrorActionPreference = 'Stop'
$cnRoot = Split-Path $PSScriptRoot -Parent
. (Join-Path $cnRoot 'Common.ps1'); . (Join-Path $cnRoot 'Jobs.ps1')
$cnUtf8 = New-Object Text.UTF8Encoding($false)
$cnDir = [string]$env:CLIP_CANCEL_STANDIN_RECORD
$cnDeaf = ($env:CLIP_CANCEL_STANDIN_DEAF -eq '1')
$cnRec = [ordered]@{ pid = $PID; standInFor = [string]$env:CLIPSTUDIO_STANDIN_FOR; stopFile = $StopFile; resultFile = $ResultFile; deaf = $cnDeaf; args = @($args | ForEach-Object { [string]$_ }); ffmpegPid = 0 }
function Save-CnRec { if ($cnDir) { [IO.File]::WriteAllText((Join-Path $cnDir "$PID.json"), (ConvertTo-Json $cnRec -Depth 4 -Compress), $cnUtf8) } }
Save-CnRec
if (-not $cnDeaf) { Start-ClipStopWatch $StopFile }
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = (Get-ClipFfmpeg); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$psi.Arguments = '-hide_banner -loglevel error -nostdin -re -f lavfi -i testsrc=size=64x64:rate=5 -t 120 -f null -'
$ff = [Diagnostics.Process]::Start($psi)
$cnRec.ffmpegPid = $ff.Id; Save-CnRec
$ff.WaitForExit()
if (-not $cnDeaf -and (Test-ClipStop)) {
    if ($cnDir) { [IO.File]::WriteAllText((Join-Path $cnDir "$PID.stopped"), $StopFile, $cnUtf8) }
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $false; cancelled = $true; said = (Get-ClipCancelledSaid 'the test stand-in') })), $cnUtf8) }
    exit $script:ClipCancelledCode
}
exit 0
