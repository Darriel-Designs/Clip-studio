# Turns one clip into vertical 1080x1920 versions for TikTok / Shorts:
#   "<name> blur.mp4"  - whole game picture in the middle, blurred fill above and below
#   "<name> crop.mp4"  - centre crop, gameplay fills the whole frame
# Which versions are made, and whether captions are burned in, comes from settings.json
# (tray icon > Settings). Output goes to a "Vertical" folder next to the clip.
# Runs at low priority, one clip at a time.
# Each version is finished the way the clip maker finishes its own (Complete-MadeClip in Common.ps1): rendered to a
# side file, its sound levelled to -14 LUFS, put in place only when it is good, then checked (Check-Clip.ps1), with
# the result kept in the clip's notes as check_blur / check_crop.
param([Parameter(Mandatory = $true)][string]$Path, [switch]$Quiet,
      [string]$SettingsOverride,   # read settings from this file instead of settings.json (the tests use it)
      [string]$StopFile = '')      # Cancel: when this file appears the conversion stops, ends its ffmpeg and exits 3; the versions made before are kept (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1')
. (Join-Path $PSScriptRoot 'Reaction-Layers.ps1')
. (Join-Path $PSScriptRoot 'Check-Clip.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file, the make queue's lock, the encoder
Start-ClipStopWatch $StopFile
if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $script:SettingsFile = $SettingsOverride }
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0}  [vertical] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch { Add-SilentError $_ }
}
function Show-Tip([string]$text, [bool]$isError = $false) {
    if ($Quiet -or -not (Test-ClipIsWindows)) { return }      # the tray balloon is a Windows thing: off Windows it is not even tried
    try {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        $n = New-Object Windows.Forms.NotifyIcon
        $n.Icon = [Drawing.SystemIcons]::Application; $n.Visible = $true
        $icon = if ($isError) { [Windows.Forms.ToolTipIcon]::Error } else { [Windows.Forms.ToolTipIcon]::Info }
        $n.ShowBalloonTip(4000, 'Vertical clips', $text, $icon)
        Start-Sleep -Seconds 5; $n.Visible = $false; $n.Dispose()
    } catch { Add-SilentError $_ }
}

$settings = Get-ClipSettings
$ffmpeg = Get-ClipFfmpeg
if (-not $ffmpeg) { Write-Log 'ffmpeg not found'; exit 1 }
if (-not (Test-Path $Path)) { Write-Log "clip not found: $Path"; exit 1 }
if (-not $settings.blur -and -not $settings.crop) { Write-Log "vertical versions are turned off in settings; skipped $(Split-Path $Path -Leaf)"; exit 0 }

$clip = Get-Item $Path
$outDir = Join-Path $clip.DirectoryName 'Vertical'
New-Item -ItemType Directory -Force $outDir | Out-Null

$encode = @('-c:v', 'h264_nvenc', '-preset', 'p5', '-rc', 'vbr', '-cq', '21', '-b:v', '0', '-maxrate', '20M', '-bufsize', '40M', '-pix_fmt', 'yuv420p', '-c:a', 'copy', '-movflags', '+faststart')
$style = 'Fontname=Arial Black,Fontsize=10,PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,BorderStyle=1,Outline=1.2,Shadow=0'
$jobs = @()
# Captions sit just under the game picture in the blur version, and in the lower third of the crop version.
if ($settings.blur) { $jobs += @{ Name = 'blur'; Filter = '[0:v]split[a][b];[a]scale=270:480:force_original_aspect_ratio=increase,crop=270:480,gblur=sigma=8,scale=1080:1920:flags=bilinear[bg];[b]scale=1080:-2:flags=lanczos[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2'; CaptionPos = 'Alignment=6,MarginV=195' } }
if ($settings.crop) { $jobs += @{ Name = 'crop'; Filter = '[0:v]crop=trunc(ih*9/16/2)*2:ih,scale=1080:1920:flags=lanczos'; CaptionPos = 'Alignment=2,MarginV=66' } }

# One conversion at a time across all clips.
Set-ClipJobFile 'waiting' 0 'Waiting for the make before it to finish.' 'vertical' $clip.FullName
$queueLock = Enter-ClipFileLock -Name 'StreamClipVerticalQueue' -TimeoutMs -1 -StopCheck { Test-ClipStop }      # the same lock as the clip maker's (THE LOCK, Platform.ps1)
if (-not $queueLock -or (Test-ClipStop)) { Exit-ClipFileLock $queueLock; Write-Log "$($clip.Name): cancelled before it started"; Remove-ClipJobFile; exit $script:ClipCancelledCode }
$srtRel = $null
try {
    if ($settings.captions) {
        if (Test-CaptionSupport) {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $srtRel = New-ClipCaptions $clip.FullName
            Write-Log ("{0}: captions {1} ({2:N0}s)" -f $clip.Name, $(if ($srtRel) { 'transcribed' } else { 'none (no speech found)' }), $sw.Elapsed.TotalSeconds)
        } else { Write-Log 'captions are on but the caption tools are missing; converting without captions' }
    }
    # Captions need the full ffmpeg build; without captions the one Streamlabs ships is enough.
    # Use the graphics card's encoder when this ffmpeg supports the installed driver, otherwise the processor.
    if (-not $srtRel) { $b = Get-BundledFfmpeg; if ($b) { $ffmpeg = $b } }
    if (-not (Test-ClipNvenc $ffmpeg)) {
        $encode = @(Get-ClipSoftEncoder $ffmpeg) + @('-c:a', 'copy', '-movflags', '+faststart')
    }
    $done = @(); $look = @()
    # what goes on the picture, and what part of the clip is shown, for the check: the caption lines (when there are any) and the whole clip
    $capList = @(); if ($srtRel) { try { $capList = @(Read-Srt (Get-ClipWorkFull $srtRel) | ForEach-Object { [pscustomobject]@{ s = [Math]::Round([double]$_.Start, 2); e = [Math]::Round([double]$_.End, 2); text = [string]$_.Text } }) } catch { Add-SilentError $_ } }
    $clipLen = 0.0; try { $clipLen = [double]::Parse((& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture) } catch { Add-SilentError $_ }
    $metaFile = Join-Path $clip.DirectoryName 'clips.json'
    $jobAt = 0
    foreach ($job in $jobs) {
        $jobAt++
        if (Test-ClipStop) { Write-Log "$($clip.Name): the vertical versions were cancelled"; exit $script:ClipCancelledCode }
        Set-ClipJobFile 'making' ([int](100 * ($jobAt - 1) / [Math]::Max(1, @($jobs).Count))) "Making the $($job.Name) version ($jobAt of $(@($jobs).Count)) of $($clip.Name)."
        $final = Join-Path $outDir ("{0} {1}.mp4" -f $clip.BaseName, $job.Name)
        $out = Get-RenderTempPath $final      # rendered to a side file: the version made before is only replaced by one that worked
        $filter = $job.Filter
        if ($srtRel) { $filter += ",subtitles=f=$(ConvertTo-ClipFilterPath $srtRel):force_style='$style,$($job.CaptionPos)'" }
        $filter += '[v]'
        $ffArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-filter_complex', $filter, '-map', '[v]', '-map', '0:a?') + $encode + @($out)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-ClipFfmpeg $ffmpeg $ffArgs 'Idle' $ToolsDir
        if (Test-ClipStop) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue; Write-Log "$($clip.Name): the vertical versions were cancelled"; exit $script:ClipCancelledCode }
        $fin = $null
        if ($r.ExitCode -eq 0) {
            $drawn = [pscustomobject][ordered]@{ captions = @($capList); captionsFrom = $(if ($srtRel) { 'everything heard in the clip' } else { 'none' }); headline = $null; bar = $null; ending = ''; faces = $false; people = 0 }
            $map = $(if ($clipLen -gt 0) { [pscustomobject]@{ s0 = 0.0; e = [Math]::Round($clipLen, 3); T0 = 0.0; cuts = @(); open = $null } } else { $null })
            $fin = Complete-MadeClip $out $final $metaFile $clip.BaseName ([string]$job.Name) $drawn $map
        }
        if ($fin -and $fin.Ok) {
            $done += $job.Name
            Write-Log "$(Split-Path $final -Leaf): $($fin.Level)"
            Write-Log ("{0} -> {1} ({2:N0}s)" -f $clip.Name, (Split-Path $final -Leaf), $sw.Elapsed.TotalSeconds)
            if ($fin.Check) { Write-Log "$(Split-Path $final -Leaf): CHECK: $($fin.Check.said)" } else { Write-Log "$(Split-Path $final -Leaf): the check could not be run, so this clip is NOT passed as clean" }
            if ($fin.NeedsLook) { $look += $job.Name }
        } else {
            if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
            Write-Log ("FAILED {0} for {1}: exit {2}: {3}. The version made before, if there was one, was left as it was." -f $job.Name, $clip.Name, $r.ExitCode, $r.Error)
        }
    }
    if ($done.Count -eq $jobs.Count -and $look) { Show-Tip ("Vertical versions made for {0}, but {1} need a look before posting. The reasons are in the activity log." -f $clip.BaseName, $look.Count) $true }
    elseif ($done.Count -eq $jobs.Count) { Show-Tip ("Vertical versions ready: {0}" -f $clip.BaseName) }
    else { Show-Tip ("Vertical conversion had a problem for {0}. The details are in the app's activity list on Home." -f $clip.Name) $true }
} finally {
    if ($srtRel) { Remove-Item (Get-ClipWorkFull $srtRel) -Force -ErrorAction SilentlyContinue }
    Exit-ClipFileLock $queueLock
    Remove-ClipJobFile
}
