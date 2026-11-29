# Records the camera on its own while Streamlabs is recording, so clips can cut the creator out of their
# green screen and place them anywhere. Started by the background part (ClipHotkeys.ps1) when a recording
# begins; stops by itself when the recording ends. One at a time.
#   Output: Videos\Camera\cam <date time>.mkv, with real clock times kept so it can be lined up with the recording.
#   The camera is the device chosen in settings ("camDevice"). When that is Streamlabs' Virtual Webcam, this
#   starts the webcam, pointed at the "Clip Studio camera" scene (see Cam-Setup.ps1).
#   -Seconds N     record for N seconds whatever Streamlabs is doing (for testing)
#   -TestPattern   with -Seconds: use a made-up picture instead of a camera
# ASCII-only source.
param([int]$Seconds = 0, [switch]$TestPattern)      # -TestPattern: record a made-up moving picture instead of a camera (checks everything but the camera itself)

. (Join-Path $PSScriptRoot 'Common.ps1')
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [camera] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The camera is read through DirectShow and Streamlabs Desktop's pipe: Windows only. Elsewhere this records nothing and says so in the log.
if (-not (Test-ClipIsWindows)) { Write-Log 'not available on this machine: recording the camera needs Windows and Streamlabs Desktop'; return }
$createdNew = $false
$mutex = New-Object Threading.Mutex($true, 'ClipStudioCamRecord', [ref]$createdNew)
if (-not $createdNew) { return }
try {
    $cs = Get-CamSettings
    if ($TestPattern) { $cs = [pscustomobject]@{ On = $true; Device = 'test pattern' } }
    if (-not $cs.Device) { Write-Log 'no camera is chosen, so the camera was not recorded'; return }
    $ff = Get-FullFfmpeg; if (-not $ff) { Write-Log 'the video tool is missing, so the camera was not recorded'; return }
    $raw = $null; try { $raw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }

    # Streamlabs' own Virtual Webcam has to be switched on, showing the camera-only scene.
    $startedVcam = $false
    if ($cs.Device -match 'Streamlabs') {
        $st = (Invoke-SlobsCall 'VirtualWebcamService' 'state').result
        if (-not $st -or [string]$st.installStatus -ne 'installed') { Write-Log 'the Streamlabs Virtual Webcam is not installed, so the camera was not recorded (Home, Set up camera recording)'; return }
        if ($raw -and [string]$raw.camScene) { [void](Invoke-SlobsCall 'VirtualWebcamService' 'update' @(1, [string]$raw.camScene)) }
        if (-not $st.running) { [void](Invoke-SlobsCall 'VirtualWebcamService' 'start' @()); $startedVcam = $true; Start-Sleep -Milliseconds 1500 }
    }

    # A microphone, so the camera file can be lined up with the recording by the sound of the voice.
    $mic = if ($raw -and [string]$raw.camMic) { [string]$raw.camMic } else { '' }
    if (-not $mic) { $aud = @((Get-CamDevices).Audio); $mic = $aud | Where-Object { $_ -match 'QuadCast|Yeti|Shure|Rode|Wave|Podcast' } | Select-Object -First 1; if (-not $mic) { $mic = $aud | Where-Object { $_ -match '^Microphone' -and $_ -notmatch 'BRIO|Webcam|Chat|Virtual' } | Select-Object -First 1 } }

    New-Item -ItemType Directory -Force $script:CamDir | Out-Null
    $out = Join-Path $script:CamDir ("cam {0}.mkv" -f (Get-Date -Format 'yyyy-MM-dd HH-mm-ss'))
    if ($TestPattern) { $mic = '' }
    $in = "video=`"$($cs.Device)`"" + $(if ($mic) { ":audio=`"$mic`"" } else { '' })
    $source = if ($TestPattern) { '-re -f lavfi -use_wallclock_as_timestamps 1 -i testsrc2=s=1280x720:r=30' } else { "-f dshow -use_wallclock_as_timestamps 1 -rtbufsize 512M -i $in" }
    $enc = if (Test-Nvenc $ff) { '-c:v h264_nvenc -preset p3 -rc vbr -cq 24 -b:v 0 -g 60' } else { '-c:v libx264 -preset ultrafast -crf 22 -g 60' }
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $ff; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardInput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = "-hide_banner -loglevel error -y $source -copyts -vf `"scale=-2:1080,fps=30,format=yuv420p`" $enc $(if ($mic) { '-c:a aac -b:a 128k' }) `"$out`""
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    try { $p.PriorityClass = 'AboveNormal' } catch { Add-SilentError $_ }      # dropped camera frames are worse than a slightly slower clip job
    Write-Log "recording the camera ($($cs.Device)$(if ($mic) { ", with $mic for lining up" } else { ', no microphone found so it is lined up by the clock only' }))"

    $began = Get-Date; $idle = 0
    while (-not $p.HasExited) {
        Start-Sleep -Seconds 2
        if ($Seconds -gt 0) { if (((Get-Date) - $began).TotalSeconds -ge $Seconds) { break }; continue }
        $rec = [string](Invoke-SlobsCall 'StreamingService' 'getModel').result.status.horizontal.recording
        if ($rec -and $rec -ne 'offline') { $idle = 0 } else { $idle++ }
        if ($idle -ge 3) { break }                                        # the recording has ended (or Streamlabs has gone)
        if (((Get-Date) - $began).TotalHours -ge 12) { break }
    }
    if (-not $p.HasExited) { try { $p.StandardInput.Write('q'); $p.StandardInput.Flush() } catch { Add-SilentError $_ }; if (-not $p.WaitForExit(15000)) { try { $p.Kill() } catch { Add-SilentError $_ } } }
    [void]$errTask.Wait(3000)
    if ($startedVcam) { [void](Invoke-SlobsCall 'VirtualWebcamService' 'stop' @()) }
    if ((Test-Path $out) -and (Get-Item $out).Length -gt 100KB) {
        $t = Get-CamFileTimes $out
        Write-Log ("camera recording saved: {0}, {1:N0} minutes, {2:N0} MB" -f (Split-Path $out -Leaf), $(if ($t) { ($t.End - $t.Start) / 60 } else { 0 }), ((Get-Item $out).Length / 1MB))
    } else {
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        Write-Log "the camera could not be recorded: $((([string]$errTask.Result) -split "`r?`n" | Where-Object { $_ } | Select-Object -Last 2) -join ' ')"
    }
} finally { try { $mutex.ReleaseMutex() } catch { Add-SilentError $_ }; $mutex.Dispose() }
