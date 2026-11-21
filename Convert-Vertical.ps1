# Turns one clip into vertical 1080x1920 versions for TikTok / Shorts:
#   "<name> blur.mp4"  - whole game picture in the middle, blurred fill above and below
#   "<name> crop.mp4"  - centre crop, gameplay fills the whole frame
# Which versions are made, and whether captions are burned in, comes from settings.json
# (tray icon > Settings). Output goes to a "Vertical" folder next to the clip.
# Runs at low priority, one clip at a time.
param([Parameter(Mandatory = $true)][string]$Path, [switch]$Quiet)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0}  [vertical] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch { Add-SilentError $_ }
}
function Show-Tip([string]$text, [bool]$isError = $false) {
    if ($Quiet) { return }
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
$mutex = New-Object Threading.Mutex($false, 'StreamClipVerticalQueue')
[void]$mutex.WaitOne()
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
    if (-not (Test-Nvenc $ffmpeg)) {
        $encode = @('-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-c:a', 'copy', '-movflags', '+faststart')
    }
    $done = @()
    foreach ($job in $jobs) {
        $out = Join-Path $outDir ("{0} {1}.mp4" -f $clip.BaseName, $job.Name)
        $filter = $job.Filter
        if ($srtRel) { $filter += ",subtitles=f=$($srtRel):force_style='$style,$($job.CaptionPos)'" }
        $filter += '[v]'
        $ffArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-filter_complex', $filter, '-map', '[v]', '-map', '0:a?') + $encode + @($out)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-ClipFfmpeg $ffmpeg $ffArgs 'Idle' $ToolsDir
        if ($r.ExitCode -eq 0 -and (Test-Path $out) -and (Get-Item $out).Length -gt 0) {
            $done += $job.Name
            Write-Log ("{0} -> {1} ({2:N0}s)" -f $clip.Name, (Split-Path $out -Leaf), $sw.Elapsed.TotalSeconds)
        } else {
            if (Test-Path $out) { Remove-Item $out -Force }
            Write-Log ("FAILED {0} for {1}: exit {2}: {3}" -f $job.Name, $clip.Name, $r.ExitCode, $r.Error)
        }
    }
    if ($done.Count -eq $jobs.Count) { Show-Tip ("Vertical versions ready: {0}" -f $clip.BaseName) }
    else { Show-Tip ("Vertical conversion had a problem for {0}. See ClipHotkeys.log." -f $clip.Name) $true }
} finally {
    if ($srtRel) { Remove-Item (Join-Path $ToolsDir $srtRel) -Force -ErrorAction SilentlyContinue }
    $mutex.ReleaseMutex()
}
