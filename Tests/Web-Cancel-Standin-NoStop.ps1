# TEST ONLY: a script that takes NO -StopFile, for Tests\Web-Cancel-Tests.ps1 (-Seam 'StandIn=<Script.ps1>>Tests/Web-Cancel-Standin-NoStop.ps1'): the route must not
# give it one, and its Cancel must end its process tree at once, its ffmpeg child with it. It records its pid, its arguments and its ffmpeg's pid in
# CLIP_CANCEL_STANDIN_RECORD\<its pid>.json, starts ONE real ffmpeg (two minutes of a test pattern at its own pace, into nothing) and waits on it. ASCII-only source.
param([string]$ResultFile)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Common.ps1')
$nsUtf8 = New-Object Text.UTF8Encoding($false); $nsDir = [string]$env:CLIP_CANCEL_STANDIN_RECORD
$nsRec = [ordered]@{ pid = $PID; standInFor = [string]$env:CLIPSTUDIO_STANDIN_FOR; stopFile = ''; resultFile = $ResultFile; deaf = $true; args = @($args | ForEach-Object { [string]$_ }); ffmpegPid = 0 }
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = (Get-ClipFfmpeg); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$psi.Arguments = '-hide_banner -loglevel error -nostdin -re -f lavfi -i testsrc=size=64x64:rate=5 -t 120 -f null -'
$ff = [Diagnostics.Process]::Start($psi)
$nsRec.ffmpegPid = $ff.Id
if ($nsDir) { [IO.File]::WriteAllText((Join-Path $nsDir "$PID.json"), (ConvertTo-Json $nsRec -Depth 4 -Compress), $nsUtf8) }
$ff.WaitForExit()
exit 0
