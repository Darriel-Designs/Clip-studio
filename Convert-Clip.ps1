# Turns one clip into the formats chosen in Settings (tray icon > Settings):
#   Shape:    9:16, 16:9, 1:1 or 4:5
#   Layouts:  fill     - gameplay zoomed to fill the frame, sides cut off
#             fit      - whole picture in the middle, blurred copy filling the rest
#             gameplay - facecam on top, gameplay underneath
#   Captions: spoken words burned in (Whisper)
# Output goes to a "Formatted" folder next to the clip, named "<clip> <layout> <shape>.mp4".
# Runs at low priority, one clip at a time.
param([Parameter(Mandatory = $true)][string]$Path, [switch]$Quiet,
      [double]$PeakOffset = -1,   # seconds into the clip where the big moment is (used by the Story cut)
      [string]$PreviewDir,        # instead of converting: draw one still of every layout into this folder (used by Settings)
      [double]$PreviewAt = -1,    # which second of the clip the preview stills come from (-1 = a third of the way in)
      [string]$SettingsOverride,  # read settings from this file instead of settings.json (lets Settings preview unsaved choices)
      [string]$HisWord = '',      # his own word (a W-number or what he said): the only way an approved, rendered or posted clip is made again, and then as a NEW VERSION beside the old files (Clip-Record.ps1)
      [string]$StopFile = '')     # Cancel: when this file appears the make stops, ends its ffmpeg and exits 3 ("cancelled"); the clip made before is kept (Jobs.ps1)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
. (Join-Path $PSScriptRoot 'Reaction-Layers.ps1')
. (Join-Path $PSScriptRoot 'Reaction-Picture.ps1')
. (Join-Path $PSScriptRoot 'Reaction-Moments.ps1')
. (Join-Path $PSScriptRoot 'Check-Clip.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the stop file, the progress file, the make queue's lock, the work and sounds folders, the encoder
Start-ClipStopWatch $StopFile
if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $script:SettingsFile = $SettingsOverride }
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0}  [format] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch { Add-SilentError $_ }
}
function Show-Tip([string]$text, [bool]$isError = $false) {
    if ($Quiet -or -not (Test-ClipIsWindows)) { return }      # the tray balloon is a Windows thing: off Windows it is not even tried
    try {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        $n = New-Object Windows.Forms.NotifyIcon
        $n.Icon = [Drawing.SystemIcons]::Application; $n.Visible = $true
        $icon = if ($isError) { [Windows.Forms.ToolTipIcon]::Error } else { [Windows.Forms.ToolTipIcon]::Info }
        $n.ShowBalloonTip(4000, 'Clip formats', $text, $icon)
        Start-Sleep -Seconds 5; $n.Visible = $false; $n.Dispose()
    } catch { Add-SilentError $_ }
}
# Cancel (Jobs.ps1): asked between the steps of a make and right after each render; the finally at the end lets the queue go and removes the work files.
function Stop-ClipMakeIfAsked { if (Test-ClipStop) { Write-Log "$($clip.Name): cancelled; nothing more is made, and what was finished before is kept"; exit $script:ClipCancelledCode } }
function Even([double]$x) { return [int]([Math]::Floor($x / 2) * 2) }
# What a finished version leaves on the clip's record (Clip-Record.ps1): the build stamp and the stage. A failure is said plainly and never loses the made file.
function Save-RecordBuild([string]$file, [string]$layoutName) {
    if ($PreviewDir) { return }
    try { [void](Add-ClipRecordBuild (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName $file $layoutName $HisWord ([string]$script:SettingsFile)) }
    catch { Add-SilentError $_; Write-Log "$(Split-Path $file -Leaf): the record of this version could not be written ($($_.Exception.Message)). The finished clip is kept." }
}

$s = Get-ClipSettings
$soc = $null; $socialText = ''; $socialRaw = ''; try { $soc = Get-Socials; $socialText = Get-SocialTag $soc; $socialRaw = Get-SocialTagAss $soc } catch { Add-SilentError $_ }
# one boxed line for the subtitle file: the socials tag, for the last few seconds or the whole clip
function Get-SocialCue([double]$length) {
    if (-not $socialText -or $length -le 0) { return $null }
    $tagSec = [double]$soc.seconds; if (Get-Command Get-SocialSeconds -ErrorAction SilentlyContinue) { try { $tagSec = [double](Get-SocialSeconds -Saved $soc.seconds) } catch { Add-SilentError $_ } }      # P12: the seconds the Socials form shows (3, 4, 6 or 8; a value the form saved is unchanged)
    $from = if ([string]$soc.show -eq 'whole') { 0.0 } else { [Math]::Max(0.0, $length - $tagSec) }
    return [pscustomobject]@{ Start = $from; End = $length; Text = $socialText; Align = $(if ([string]$soc.position -eq 'top') { 8 } else { 2 }); MarginV = $(if ($H -gt $W) { if ([string]$soc.position -eq 'top') { [int]($H * 0.075) } else { [int]($H * 0.185) } } else { 44 }); Style = 'Social'; Raw = $socialRaw }      # vertical: clear of TikTok's own caption and buttons, and just under the spoken captions
}
# Settings that Get-ClipSettings may not know about yet are read straight from the file.
foreach ($k in 'layoutHook', 'rehookText', 'hookTease', 'bridgeSeconds', 'resolutionSeconds', 'ending', 'captionFrom', 'layoutMix', 'mixVariant', 'mixLayouts', 'mixHook', 'faceCentre', 'clipStart', 'clipEnd', 'autoBrighten', 'lowChinWords', 'starSwears') { if (-not $s.PSObject.Properties[$k]) { $v = $null; try { $v = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).$k } catch { Add-SilentError $_ }; $s | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force } }
# Where words go on a one-person clip while he leans in and there is no room under his chin: 'above' (the default) puts them over his hair and loosens the picture; 'below' keeps the round 2 look.
$lowAbove = ([string]$s.lowChinWords -ne 'below')
# Swears in the captions and the headline are starred, and muted in his own voice, unless settings.json says "starSwears": false (Caption-Styles.ps1).
$script:StarSwears = ($s.starSwears -ne $false)
if ($PreviewDir) { $s.layoutFill = $true; $s.layoutFit = $true; $s.layoutGameplay = $true; $s.layoutStory = $true; $s.layoutHook = $true; $PeakOffset = 0 }   # a preview shows every layout
$ffmpeg = Get-ClipFfmpeg
# ---------- dark footage: lift the game picture, leave the camera alone ----------
# The clip's average brightness is measured once (a frame every 2 seconds, shrunk small). Night scenes that would be
# unreadable on a phone get a gamma lift; normal footage is not touched. "autoBrighten": false in settings.json turns it off.
$script:liftGamma = $null
function Get-LiftGamma {
    if ($null -ne $script:liftGamma) { return $script:liftGamma }
    $script:liftGamma = 1.0
    if ($s.PSObject.Properties['autoBrighten'] -and $s.autoBrighten -eq $false) { return 1.0 }
    $raw = Join-Path (Get-ClipTempDir) ("clip-luma-" + [Guid]::NewGuid().ToString('N') + '.raw')
    try {
        $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-an', '-vf', 'fps=1/2,scale=32:18,format=gray', '-f', 'rawvideo', $raw) 'Idle' $ToolsDir
        if ($r.ExitCode -eq 0 -and (Test-Path $raw)) {
            $bytes = [IO.File]::ReadAllBytes($raw)
            if ($bytes.Length -gt 0) {
                $sum = 0L; foreach ($b in $bytes) { $sum += $b }; $avg = $sum / $bytes.Length
                if ($avg -lt 62) { $script:liftGamma = [Math]::Round([Math]::Min(1.5, 1.0 + (62 - $avg) / 62 * 0.75), 2); Write-Log ("{0}: dark footage (average brightness {1:N0} of 255), so the game picture is brightened (gamma {2})" -f $clip.Name, $avg, $script:liftGamma) }
            }
        }
    } catch { Write-Log "$($clip.Name): could not measure brightness: $($_.Exception.Message)" } finally { Remove-Item $raw -Force -ErrorAction SilentlyContinue }
    return $script:liftGamma
}
# Rewrites a filter graph so everything that read the picture ([0:v]) reads the brightened one instead.
function Add-Brighten([string]$graph) {
    $g = Get-LiftGamma; if ($g -le 1.0) { return $graph }
    $n = ([regex]::Matches($graph, '\[0:v\]')).Count; if ($n -eq 0) { return $graph }
    $gs = $g.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)
    $c = $s.cam; $pre = ''
    if ($c -and [int]$c.w -gt 0 -and [int]$c.h -gt 0) { $pre = "[0:v]split[lfa][lfb];[lfa]eq=gamma=$($gs):saturation=1.06[lfc];[lfb]crop=$([int]$c.w):$([int]$c.h):$([int]$c.x):$([int]$c.y)[lfd];[lfc][lfd]overlay=$([int]$c.x):$([int]$c.y)" }
    else { $pre = "[0:v]eq=gamma=$($gs):saturation=1.06" }
    if ($n -eq 1) { return "$pre[lsrc];" + $graph.Replace('[0:v]', '[lsrc]') }
    $script:lfi = 0; $body = [regex]::Replace($graph, '\[0:v\]', { param($m) $script:lfi++; "[lsrc$($script:lfi)]" })
    return "$pre,split=$n" + ((1..$n | ForEach-Object { "[lsrc$_]" }) -join '') + ';' + $body
}
if (-not $ffmpeg) { Write-Log 'ffmpeg not found'; exit 1 }
if (-not (Test-Path $Path)) { Write-Log "clip not found: $Path"; exit 1 }
$clip = Get-Item $Path
# The render rule (Clip-Record.ps1): a make reads the clip's record. No record, no make. A clip that is approved, rendered or posted is made again only on his word,
# and then as a NEW VERSION beside the old files (" v1", " v2" before the extension), so no earlier finished file is ever opened for writing. Below approved the make is as it always was.
$makeNewVersion = $false
if (-not $PreviewDir) {
    $gate = $null; try { $gate = Test-ClipMakeAllowed (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName $HisWord } catch { Add-SilentError $_ }
    if (-not $gate) { $gate = [pscustomobject]@{ Allowed = $false; NewVersion = $false; Refusal = 'The record of this clip could not be read, so it was not made.' } }
    if (-not $gate.Allowed) { Write-Log "$($clip.Name): $($gate.Refusal)"; Write-Output $gate.Refusal; Show-Tip $gate.Refusal $true; exit 2 }
    $makeNewVersion = [bool]$gate.NewVersion
}

$shapes = @{ '9:16' = @(1080, 1920); '16:9' = @(1920, 1080); '1:1' = @(1080, 1080); '4:5' = @(1080, 1350) }
$ratio = if ($shapes.ContainsKey([string]$s.ratio)) { [string]$s.ratio } else { '9:16' }
$W = $shapes[$ratio][0]; $H = $shapes[$ratio][1]
$tag = $ratio -replace ':', 'x'

# Source size.
$probe = & (Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')) -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 $clip.FullName
$sw, $sh = ($probe | Select-Object -First 1) -split ',' | ForEach-Object { [int]$_ }
if (-not $sw -or -not $sh) { Write-Log "could not read the size of $($clip.Name)"; exit 1 }

# A clip from a Reactions recording: what was understood of that recording (understanding.json beside the clip).
# $null for every other clip, which is then made exactly as before. See Reaction-Layers.ps1.
$rx = $null
if (-not $PreviewDir) {
    try {
        $lenRx = 0.0; try { $lenRx = [double]::Parse((& (Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture) } catch { Add-SilentError $_ }
        $rx = Get-ReactionContext $clip $lenRx
    } catch { Write-Log "$($clip.Name): what was understood of the recording could not be read ($($_.Exception.Message)), so this clip is made the plain way"; $rx = $null }
}

# The picture of a Reactions clip: the faces fill the frame (two stacked close-ups, or one), cut from the recording
# around where the understanding says the people sit, and the song is named by the player bar instead of by a
# screenshot of the music app. $rxPic stays empty, and the camera-on-top layout is used as before, when the clip is
# not a tall one, nobody was found on camera, the camera picture is too small to fill the frame without blowing it
# up, or settings.json says "reactionPicture": "camera". See Reaction-Picture.ps1.
$rxPic = $null
if ($rx -and $ratio -eq '9:16') {
    try {
        if ((Get-ReactionPictureChoice) -ne 'faces') { Write-Log "$($clip.Name): the camera-on-top picture is used, as settings.json asks (reactionPicture)" }
        else {
            $topRx = Get-ReactionTopChoice; $seatsRx = @(Get-SeatOrder @(Get-SeatBoxes $rx.U $sw $sh) $topRx)      # the first seat is the top close-up: the person on the left, or on the right when Settings says so
            if (-not $seatsRx) { Write-Log "$($clip.Name): the faces picture cannot be made (nobody was found on camera when the recording was understood), so the camera-on-top picture is used" }
            else {
                $mRx = Measure-ReactionPicture $clip.FullName $sw $sh $lenRx $seatsRx
                $avoidRx = @(); foreach ($bxRx in @($(if ($rx.Song) { $rx.Song.player; $rx.Song.lyrics }))) { if ($bxRx) { $avoidRx += [pscustomobject]@{ X = [double]$bxRx.x * $sw; Y = [double]$bxRx.y * $sh; W = [double]$bxRx.w * $sw; H = [double]$bxRx.h * $sh } } }
                $regRx = Get-CameraRegion $sw $sh $seatsRx $mRx.V $mRx.H $avoidRx
                $layRx = Get-FaceLayout $W $H $sw $sh $seatsRx $regRx
                if ($layRx.Ok) {
                    $rxPic = [pscustomobject]@{ Layout = $layRx; Motion = $mRx.Motion; Seats = $seatsRx; Region = $regRx; Shots = $null; Open = $null; Top = $topRx; Follow = $null; Tracks = $null; Plan = $null }
                    # Two people: each face is followed through the clip, so a close-up keeps it in frame and sits right for a phone
                    # (Reaction-Picture.ps1, the last part). Worked out here with the top person taken as speaking throughout, which is
                    # when that chin is lowest: it settles where the band for the words starts before the captions are sized.
                    if ($layRx.People -eq 2) {
                        $rxPic.Follow = Get-ReactionFollowChoice
                        if ($rxPic.Follow.Follow) {
                            try { $rxPic.Tracks = Get-FaceTracks $clip.FullName $sw $sh $lenRx $seatsRx; $rxPic.Plan = Get-FollowPlan $layRx $rxPic.Tracks.Seats @([pscustomobject]@{ A = 0.0; B = $lenRx; Who = 0 }) $lenRx $regRx $W $H $false }
                            catch { Add-SilentError $_; $rxPic.Plan = $null }
                        }
                    }
                    elseif ($layRx.OwnBand) {
                        # one person filling the frame: the close-up follows the face, so a head that leans over stays in the picture and off the words
                        $rxPic.Follow = Get-ReactionFollowChoice
                        if ($rxPic.Follow.Follow) {
                            try {
                                $rxPic.Tracks = Get-FaceTracks $clip.FullName $sw $sh $lenRx $seatsRx
                                if ($rxPic.Tracks.Tracked) { $headWin = @(, @(0.0, 3.4)); try { foreach ($spH in @(Get-SongSpansInClip $rx.Song $rx.Start $rx.Length | Where-Object { $_.Playing } | Select-Object -First 1)) { $headWin += , @([double]$spH.A, [double]$spH.A + 2.6) } } catch { Add-SilentError $_ }; $panRx = Set-OnePersonPan $layRx $rxPic.Tracks.Seats[0] $regRx $W $H $headWin; Write-Log "$($clip.Name): $(if ($panRx.Ok) { $panRx.Said } else { 'the close-up stays still: ' + $panRx.Why })" }
                                else { Write-Log "$($clip.Name): the close-up stays where the understanding says the person sits ($($rxPic.Tracks.By))" }
                            } catch { Add-SilentError $_ }
                        }
                    }
                    Write-Log ("{0}: the picture is the faces: {1} ({2}). The camera is the part of the recording from {3} to {4} across and {5} to {6} down ({7}: {8}). No close-up is blown up more than {9:N2} times." -f $clip.Name, $(if ($layRx.People -eq 2) { "two close-ups stacked, the person on the $topRx on top" } else { 'one close-up' }), 'from where the understanding says each person sits', $regRx.X, ($regRx.X + $regRx.W), $regRx.Y, ($regRx.Y + $regRx.H), $regRx.How, $regRx.By, (($layRx.Panels | ForEach-Object { $_.SMax } | Measure-Object -Maximum).Maximum))
                } else { Write-Log "$($clip.Name): the faces picture cannot be made ($($layRx.Why)), so the camera-on-top picture is used" }
            }
        }
    } catch { Write-Log "$($clip.Name): the faces picture could not be worked out ($($_.Exception.Message)), so the camera-on-top picture is used"; $rxPic = $null }
}

# Each job: a filter chain that ends on the finished picture, plus where captions go
# (Align 2 = bottom centre, 6 = top centre; Margin in output pixels from that edge).
$jobs = @()
if ($ratio -eq '16:9') {
    # Widescreen stays widescreen: the only thing to add is captions.
    if ($s.captions) { $jobs += @{ Name = 'captioned'; Filter = "[0:v]scale=$($W):$($H):flags=lanczos,setsar=1"; Align = 2; Margin = 70; HookAlign = 8; HookMargin = 70 } }
} else {
    if ($s.layoutFill) {
        $cw = Even ([Math]::Min($sw, $sh * $W / $H)); $ch = Even ([Math]::Min($sh, $sw * $H / $W))
        $jobs += @{ Name = 'fill'; Filter = "[0:v]crop=$($cw):$($ch),scale=$($W):$($H):flags=lanczos,setsar=1"; Align = 2; Margin = [int]($H * 0.23); HookAlign = 8; HookMargin = [int]($H * 0.11) }
    }
    if ($s.layoutFit) {
        $r = switch ([string]$s.fitCrop) { '4:3' { 4 / 3 } '1:1' { 1.0 } default { $sw / $sh } }
        $fcw = Even ([Math]::Min($sw, $sh * $r))
        $fh = [Math]::Min($H, (Even ($W * $sh / $fcw)))
        $bandBottom = ($H + $fh) / 2
        $below = $H - $bandBottom
        $cap = if ($below -ge 260) { @{ Align = 6; Margin = [int]($bandBottom + 36) } } else { @{ Align = 2; Margin = [int]($H * 0.12) } }
        $bw = Even ($W / 4); $bh = Even ($H / 4)
        $jobs += @{ Name = 'fit'; Filter = "[0:v]split[a][b];[a]scale=$($bw):$($bh):force_original_aspect_ratio=increase,crop=$($bw):$($bh),gblur=sigma=8,scale=$($W):$($H):flags=bilinear[bg];[b]crop=$($fcw):$($sh),scale=$($W):$($H):force_original_aspect_ratio=decrease:flags=lanczos[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1"; Align = $cap.Align; Margin = $cap.Margin
                    HookAlign = 8; HookMargin = [int]$(if (($H - $fh) / 2 -ge 240) { [Math]::Max(60, ($H - $fh) / 4 - 50) } else { $H * 0.11 }) }   # headline sits in the blurred band above the picture when there is room
    }
    # Camera-on-top geometry, shared by the Gameplay and Story layouts.
    $cam = $s.cam
    # move the camera box so the streamer's face is in the middle for this clip ("faceCentre": false in settings.json turns this off)
    if ($cam -and -not $rxPic -and -not ($s.PSObject.Properties['faceCentre'] -and $s.faceCentre -eq $false)) {
        $fc = Get-FaceCentredCam $clip.FullName $cam
        if ($fc) { if (-not $PreviewDir -and ($fc.x -ne [int]$cam.x -or $fc.y -ne [int]$cam.y)) { Write-Log "$($clip.Name): camera centred on the face (moved $([int]($fc.x - $cam.x)) across, $([int]($fc.y - $cam.y)) down)" }; $cam = $fc }
        elseif (-not $PreviewDir) { Write-Log "$($clip.Name): no face found for centring, so the saved camera box is used" }
    }
    $camOk = $cam -and [int]$cam.w -gt 20 -and [int]$cam.h -gt 20
    # The camera recorded on its own (Cam-Record.ps1): when there is one for this clip, the creator is cut out of
    # their green screen and placed over the full-screen picture, where and as big as the Brand page says.
    # "Camera on top" then means "the creator over the picture", and no camera box from Streamlabs is needed.
    $cut = $null
    if (-not $PreviewDir) {
        try {
            $bp = Get-Brand
            if ([string]$bp.camPlace -ne 'band') {
                $mc = $null; $tfc = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfc) { $mc = @((Get-Content $tfc -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1 }
                $cc = Get-ClipCam $clip $mc
                if ($cc) { $cropC = $null; try { $cropC = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).camCrop } catch { Add-SilentError $_ }
                    $cut = @{ File = $cc.File; At = [double]$cc.At; Key = $cc.Key; Place = [string]$bp.camPlace; Size = [string]$bp.camSize; Crop = $cropC }; Write-Log "$($clip.Name): using your camera recording for a cut-out ($(if ($cc.Matched) { 'lined up by the sound of your voice' } else { 'lined up by the clock only, so check the lip sync' }))" }
            }
        } catch { Add-SilentError $_ }
    }
    $cfw = Even ([Math]::Min($sw, $sh * $W / $H)); $cfh = Even ([Math]::Min($sh, $sw * $H / $W))
    if ($cut -and -not $camOk) { $camOk = $true; $th = 0 }
    if ($camOk -and $cam -and [int]$cam.w -gt 20) {
        # Facecam area is stored for a 1920x1080 picture; scale it to this clip.
        $k = $sw / 1920.0
        $cx = Even ([Math]::Max(0, $cam.x * $k)); $cy = Even ([Math]::Max(0, $cam.y * $k))
        $cwid = Even ([Math]::Min($sw - $cx, $cam.w * $k)); $chei = Even ([Math]::Min($sh - $cy, $cam.h * $k))
        $th = Even ($W * $chei / $cwid)
        $maxTop = Even ($H * 0.42)
        if ($th -gt $maxTop) { $newH = Even ($cwid * $maxTop / $W); $cy += Even (($chei - $newH) / 2); $chei = $newH; $th = $maxTop }
        $bh = $H - $th
        $gw = Even ([Math]::Min($sw, $sh * $W / $bh)); $gh = Even ([Math]::Min($sh, $sw * $bh / $W))
    }
    # Under the camera goes "the game": the middle of the picture. On a reaction the thing being reacted to is the
    # player, wherever it sits, so the lower picture is taken around the player the understanding found, not the middle.
    $gpos = ''
    if ($rx -and $rx.Song -and $rx.Song.player -and $gw -and $gw -lt $sw) {
        $pcx = ([double]$rx.Song.player.x + [double]$rx.Song.player.w / 2) * $sw
        $gpos = ":$(Even ([Math]::Max(0, [Math]::Min($sw - $gw, $pcx - $gw / 2)))):$(Even (($sh - $gh) / 2))"
        Write-Log "$($clip.Name): the lower picture is taken around the player on screen (what is being reacted to), not the middle of the frame"
    }
    function Get-CamTopChain([string]$in, [string]$x) {
        if ($rxPic -and $script:rxChainFollow) { return (Get-FacesChain $in $x $rxPic.Layout $W $H @() $script:rxChainFollow) }      # ... following the faces and the speaker, on this cut's clock
        if ($rxPic) { return (Get-FacesChain $in $x $rxPic.Layout $W $H $script:rxChainZooms) }      # a Reactions clip: the faces, not a camera strip over the music app
        if ($cut) { return "[$in]crop=$($cfw):$($cfh),scale=$($W):$($H):flags=lanczos,setsar=1" }      # full-screen picture; the cut-out goes on top later
        return "[$in]split[c$x][g$x];[c$x]crop=$($cwid):$($chei):$($cx):$($cy),scale=$($W):$($th):flags=lanczos[top$x];[g$x]crop=$($gw):$($gh)$gpos,scale=$($W):$($bh):flags=lanczos[bot$x];[top$x][bot$x]vstack,setsar=1"
    }
    $rxSlotMargin = 0; if ($rxPic) { $rxSlotMargin = [int]($H - $rxPic.Layout.Slot.Bottom) }
    if ($rxPic -and ($s.layoutGameplay -or $s.layoutStory)) {
        $jobs += @{ Name = 'gameplay'; Faces = $true; Filter = (Get-FacesChain '0:v' '' $rxPic.Layout $W $H); Align = 2; Margin = $(if ($rxPic.Layout.OwnBand) { [int]($H - $rxPic.Layout.WordsBottom) } else { [int]($H * 0.23) }); HookAlign = 2; HookMargin = $rxSlotMargin }
        if ($s.layoutStory) { Write-Log "$($clip.Name): no Story cut for a Reactions clip (it goes to the full-screen picture, which here is the music app); the faces picture is made instead" }
    }
    elseif ($s.layoutGameplay) {
        if ($cut) { $jobs += @{ Name = 'gameplay'; Filter = (Get-CamTopChain '0:v' ''); Align = 2; Margin = [int]($H * 0.23); HookAlign = 8; HookMargin = [int]($H * 0.11) } }
        elseif ($camOk) { $jobs += @{ Name = 'gameplay'; Filter = (Get-CamTopChain '0:v' ''); Align = 6; Margin = [int]($th + 30); HookAlign = 2; HookMargin = [int]($H - $th + 28) } }   # headline sits just above the line between camera and gameplay
        else { Write-Log 'Gameplay layout is on but no facecam area is set (Settings > Detect from Streamlabs); skipped that layout' }
    }
    # Story cut: camera on top for the build-up, full-screen gameplay around the big moment, camera back for the reaction.
    if ($s.layoutStory -and -not $rxPic) {
        if (-not $camOk) { Write-Log 'Story cut is on but no facecam area is set; skipped that layout' }
        elseif ($PeakOffset -lt 0) { Write-Log "Story cut skipped for $($clip.Name): it needs to know where the big moment is, which only automatic highlights have" }
        else {
            $inv0 = [Globalization.CultureInfo]::InvariantCulture
            $a = [Math]::Max(0, $PeakOffset - 3); $b = $PeakOffset + 6
            $fw = Even ([Math]::Min($sw, $sh * $W / $H)); $fhh = Even ([Math]::Min($sh, $sw * $H / $W))
            $jobs += @{ Name = 'story'; Filter = "[0:v]split[s1][s2];$(Get-CamTopChain 's1' 'x')[lay1];[s2]crop=$($fw):$($fhh),scale=$($W):$($H):flags=lanczos,setsar=1[lay2];[lay1][lay2]overlay=enable='between(t,$($a.ToString('0.0', $inv0)),$($b.ToString('0.0', $inv0)))'"; Align = 2; Margin = [int]($H * 0.23); HookAlign = $(if ($cut) { 8 } else { 2 }); HookMargin = $(if ($cut) { [int]($H * 0.11) } else { [int]($H - $th + 28) }) }
        }
    }
    # Hook cut: hook (headline over the seconds just before the payoff, cut off before it lands), bridge (the build-up),
    # re-hook line, the payoff full screen, a short resolution, then a hard cut. The payoff is never shown early.
    if ($s.layoutHook) {
        if (-not $camOk -and -not $rxPic) { Write-Log 'Hook cut is on but no facecam area is set; skipped that layout' }
        elseif ($PeakOffset -lt 0) { Write-Log "Hook cut skipped for $($clip.Name): it needs to know where the payoff is, which only automatic highlights have" }
        else {
            $hfw = Even ([Math]::Min($sw, $sh * $W / $H)); $hfh = Even ([Math]::Min($sh, $sw * $H / $W))
            # Filter here is the opening shot (used for the Settings preview); the real cut is built in the convert loop.
            $jobs += @{ Name = 'hook'; Complex = $true; Filter = "[0:v]crop=$($hfw):$($hfh),scale=$($W):$($H):flags=lanczos,setsar=1"; Align = 2; Margin = $(if ($rxPic -and $rxPic.Layout.OwnBand) { [int]($H - $rxPic.Layout.WordsBottom) } else { [int]($H * 0.23) }); HookAlign = $(if ($rxPic) { 2 } else { 8 }); HookMargin = $(if ($rxPic) { $rxSlotMargin } else { [int]($H * 0.11) }); Faces = [bool]$rxPic }
        }
    }
    # Story mix: ONE clip that switches between the chosen layouts as the story needs (camera on top, full-screen game,
    # the whole picture with blurred bars). The shot list comes from clips.json; "alt" is the alternate version of it.
    if ($s.layoutMix) {
        $hfw = Even ([Math]::Min($sw, $sh * $W / $H)); $hfh = Even ([Math]::Min($sh, $sw * $H / $W))
        $jobs += @{ Name = $(if ([string]$s.mixVariant -eq 'alt') { 'alt' } else { 'mix' }); Complex = $true; Mix = $true; Filter = "[0:v]crop=$($hfw):$($hfh),scale=$($W):$($H):flags=lanczos,setsar=1"; Align = 2; Margin = $(if ($rxPic -and $rxPic.Layout.OwnBand) { [int]($H - $rxPic.Layout.WordsBottom) } else { [int]($H * 0.23) }); HookAlign = $(if ($rxPic) { 2 } else { 8 }); HookMargin = $(if ($rxPic) { $rxSlotMargin } else { [int]($H * 0.11) }); Faces = [bool]$rxPic }
    }
}
# ---------- Preview: one still of every layout, with sample captions and headline ----------
if ($PreviewDir) {
    $invP = [Globalization.CultureInfo]::InvariantCulture
    New-Item -ItemType Directory -Force $PreviewDir | Out-Null
    Get-ChildItem $PreviewDir -Include *.png, preview.json -Recurse -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $full = Get-FullFfmpeg; $pf = if ($full) { $full } else { $ffmpeg }
    $dur = 0.0
    try { $dur = [double]::Parse((& (Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $invP) } catch { Add-SilentError $_ }
    $at = if ($PreviewAt -ge 0) { $PreviewAt } else { $dur / 3 }
    if ($dur -gt 2) { $at = $at % ($dur - 1) }
    $atS = $at.ToString('0.00', $invP)
    $work = Get-ClipWorkFolder
    Set-ClipJobFile 'stills' 0 "Drawing a still of every layout from $($clip.Name)." 'stills' $clip.FullName
    $images = @()
    # The untouched frame, with the facecam area outlined.
    $box = ''
    $pc = $s.cam
    if ($pc -and [int]$pc.w -gt 20 -and [int]$pc.h -gt 20) { $pk = $sw / 1920.0; $box = "drawbox=x=$([int]($pc.x * $pk)):y=$([int]($pc.y * $pk)):w=$([int]($pc.w * $pk)):h=$([int]($pc.h * $pk)):color=0x30D158:t=8," }
    $r = Invoke-ClipFfmpeg $pf @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $atS, '-i', $clip.FullName, '-frames:v', '1', '-vf', "$($box)scale=960:-2", (Join-Path $PreviewDir 'source.png')) 'BelowNormal' $ToolsDir
    if ($r.ExitCode -eq 0) { $images += 'source' }
    # The headline is shown the way clips really get it: the hook cover in your brand look.
    $pvBrand = $null; $pvCover = $null
    if ($full -and $s.hook) { try { $pvBrand = Get-Brand; $pvCover = New-HookCover $(if ($s.hookText) { [string]$s.hookText } else { 'Your HEADLINE goes here' }) $W $work $pvBrand; if ($pvCover) { $pvCover.Rel = Get-ClipWorkRel (Split-Path $pvCover.Path -Leaf) } } catch { Add-SilentError $_ } }
    foreach ($job in $jobs) {
        if (Test-ClipStop) { Write-Log "$($clip.Name): the layout stills were cancelled"; if ($pvCover) { Remove-Item (Get-ClipWorkFull $pvCover.Rel) -Force -ErrorAction SilentlyContinue }; Remove-ClipJobFile; exit $script:ClipCancelledCode }
        $filter = $job.Filter; $assRel = $null
        if ($full -and ($s.captions -or $s.hook)) {
            $assRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).ass"
            $sample = if ($s.captions -and -not $job.Complex) { @([pscustomobject]@{ Start = 0; End = 5; Text = 'This is how your captions look' }) } else { @() }   # the Hook cut opens with the headline only
            $sampleHook = if ($pvCover) { $null } elseif ($s.hook) { if ($s.hookText) { [string]$s.hookText } else { 'Your headline goes here' } } else { $null }
            New-AssFile -OutPath (Get-ClipWorkFull $assRel) -Cues $sample -Style ([string]$s.captionStyle) -W $W -H $H -Align $(if ($job.Align -eq 6) { 8 } else { 2 }) -MarginV ([int]$job.Margin) -Hook $sampleHook -HookAlign ([int]$job.HookAlign) -HookMarginV ([int]$job.HookMargin) -NoFade
            $filter += ",subtitles=f=$assRel"
        }
        if ($pvCover) { $pa = [int]$job.HookAlign; $withCover = Add-HookCoverToGraph ($filter + '[v]') $pvCover.Rel $pvCover.Height $H 0 5 $pa $(if ($pa -eq 8) { Get-HookCoverMargin $H $pvBrand } else { [int]$job.HookMargin }) -OnFirstFrame; if ($withCover.EndsWith('[v]') -and $withCover -ne ($filter + '[v]')) { $filter = $withCover.Substring(0, $withCover.Length - 3) } }
        $filter += ',scale=540:-2[v]'
        $r = Invoke-ClipFfmpeg $pf @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $atS, '-i', $clip.FullName, '-filter_complex', $filter, '-map', '[v]', '-frames:v', '1', (Join-Path $PreviewDir "$($job.Name).png")) 'BelowNormal' $ToolsDir
        if ($assRel) { Remove-Item (Get-ClipWorkFull $assRel) -Force -ErrorAction SilentlyContinue }
        if ($r.ExitCode -eq 0) { $images += $job.Name } else { Write-Log "preview of $($job.Name) failed: $($r.Error)" }
    }
    # a layout with no still says why, in words a page can show (Camera on top, the Story cut and the Hook cut are built on the camera's
    # place in the picture: with none set the real make skips them too, so no still is drawn that would promise a clip that cannot be made)
    $pvWhy = [ordered]@{}
    foreach ($ln in 'fill', 'fit', 'gameplay', 'story', 'hook') {
        if ($images -contains $ln) { continue }
        $pvWhy[$ln] = $(if (@('gameplay', 'story', 'hook') -contains $ln -and -not $camOk) { "Not made: $(Get-ClipLayoutWords $ln) needs to know where the camera is in the picture, and none is set. Set it in Settings (Detect from Streamlabs)." }
                       elseif (@($jobs | Where-Object { $_.Name -eq $ln }).Count) { "Not made: ffmpeg could not draw this still (the activity log says why)." }
                       else { "Not made for this clip." })
    }
    $pvInfo = [ordered]@{ clip = $clip.Name; at = [Math]::Round($at, 1); duration = [Math]::Round($dur, 1); ratio = $ratio; images = $images; captions = [bool]$full }
    if ($pvWhy.Count) { $pvInfo['notMade'] = [pscustomobject]$pvWhy }      # only when a still is missing: otherwise preview.json is as it always was
    [IO.File]::WriteAllText((Join-Path $PreviewDir 'preview.json'), ([pscustomobject]$pvInfo | ConvertTo-Json))
    if ($pvCover) { Remove-Item (Get-ClipWorkFull $pvCover.Rel) -Force -ErrorAction SilentlyContinue }      # the stills' cover picture was left in the work folder before
    Remove-ClipJobFile
    exit 0
}

if (-not $jobs -and -not $s.editKit) { Write-Log "nothing to make for $($clip.Name) with the current settings"; exit 0 }

$outDir = Join-Path $clip.DirectoryName 'Formatted'
if ($jobs) { New-Item -ItemType Directory -Force $outDir | Out-Null }
$verN = 0; if ($makeNewVersion) { $verN = Get-ClipNextVersion $outDir $clip.BaseName; Write-Log "$($clip.Name): made again on his word, as version $verN beside the earlier files: nothing already finished is written over" }
$videoEnc = @('-c:v', 'h264_nvenc', '-preset', 'p5', '-rc', 'vbr', '-cq', '21', '-b:v', '0', '-maxrate', '20M', '-bufsize', '40M', '-pix_fmt', 'yuv420p')
$encode = $videoEnc + @('-c:a', 'copy', '-movflags', '+faststart')

# One conversion at a time across all clips.
Set-ClipJobFile 'waiting' 0 'Waiting for the make before it to finish.' 'convert' $clip.FullName
$queueLock = Enter-ClipFileLock -Name 'StreamClipVerticalQueue' -TimeoutMs -1 -StopCheck { Test-ClipStop }      # THE LOCK (Platform.ps1): on Windows the named mutex as always, then the lock file
if (-not $queueLock -or (Test-ClipStop)) { Exit-ClipFileLock $queueLock; Write-Log "$($clip.Name): cancelled before it started"; Remove-ClipJobFile; exit $script:ClipCancelledCode }
Set-ClipJobFile 'starting' 0 "Making $($clip.Name)."
$srtRel = $null; $hasOwn = $false
try {
    # ---------- a clip from a Reactions recording ----------
    # When the recording was understood first (understanding.json beside the clip), the words on this clip come from
    # that, not from listening to the clip afresh: captions are the creator's own words only, the song is named in a
    # small player bar with its lyric lines as read off the screen, and the headline is one that was written.
    # Any other clip ($rx stays empty) is made exactly as before. See Reaction-Layers.ps1.
    $rxLyrics = $null; $rxCues = @(); $rxBrand = $null; $rxCapSize = 0; $rxLineChars = 12; $rxOverSong = $true; $rxSaid = @{}
    try {
        if ($rx) {
            $rxLyrics = Get-ClipLyrics $rx $clip
            try { $rxBrand = Get-Brand } catch { Add-SilentError $_ }
            $letter = Get-CaptionLetterHeight $H; $rxCapSize = Get-CapFontSize (Get-CaptionFontName) $letter; $rxLineChars = Get-CaptionLineChars $W $H $letter
            # between two stacked faces there is room for one line of words at this size, or two: never so many that they reach the chin above
            if ($rxPic -and $rxPic.Layout.OwnBand -and 2.1 * $rxCapSize -gt ($rxPic.Layout.WordsBottom - $rxPic.Layout.Slot.Top)) { $rxLineChars = [Math]::Max(6, [int](($rxLineChars + 2) / 2)) }
            try { if ([string](Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).captionOverSong -eq 'off') { $rxOverSong = $false } } catch { Add-SilentError $_ }
            $rxAbout = if (-not $rx.Song) { 'no song is near it' } elseif ([string]$rx.Song.title) { 'about "' + [string]$rx.Song.title + '"' } else { 'about a song that could not be named' }
            Write-Log "$($clip.Name): a Reactions clip, made from what was understood of the recording (it starts $([int]$rx.Start) seconds in; $rxAbout)"
        }
    } catch { Write-Log "$($clip.Name): what was understood of the recording could not be used ($($_.Exception.Message)), so this clip is made the plain way"; $rx = $null }
    # A Reactions clip that is a moment (Reaction-Moments.ps1): the found clip runs from the moment's first piece to its
    # last, and the clip is made of those pieces only, in order. The found clip keeps ONE clock (seconds from its start),
    # which is what the captions, the lyric lines, the player's clock and the editor all count in; the stretches between
    # the pieces are cut out of each finished version afterwards (Get-ClipCuts, Remove-ClipSections), on whole frames with
    # a short fade of the sound, and the map of what was kept goes into clips.json with the other notes.
    $script:mPieces = @(); $script:mCuts = @(); $script:startFromMoment = $false
    if ($rx -and $rx.Meta) {
        try { $script:mPieces = @(Get-MomentPiecesInClip $rx.Meta $rx.Start $rx.Length) } catch { Add-SilentError $_ }
        for ($kP = 1; $kP -lt $script:mPieces.Count; $kP++) { if ($script:mPieces[$kP].A - $script:mPieces[$kP - 1].B -ge 0.2) { $script:mCuts += [pscustomobject]@{ from = [double]$script:mPieces[$kP - 1].B; to = [double]$script:mPieces[$kP].A } } }
        if ($script:mPieces) { Write-Log ("{0}: this clip is a moment made of {1} piece(s) of the found clip ({2:N1} s kept of {3:N1}); {4} stretch(es) between them are cut out (dead talk, and lines a new viewer could not follow)" -f $clip.Name, $script:mPieces.Count, (($script:mPieces | ForEach-Object { $_.B - $_.A } | Measure-Object -Sum).Sum), $rx.Length, $script:mCuts.Count) }
    }
    if ($s.captions) {
        if (Test-CaptionSupport) {
            $sw2 = [Diagnostics.Stopwatch]::StartNew()
            # whose words become captions: the setting handed in, else what is noted with the clip, else everyone (the mixed track)
            $capFrom = 'me'; $capAsked = $false      # by default only your own words are captioned: the game shows its own subtitles
            if ($s.PSObject.Properties['captionFrom'] -and [string]$s.captionFrom) { $capFrom = [string]$s.captionFrom; $capAsked = $true }
            else { try { $tfF = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfF) { $tF = @((Get-Content $tfF -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($tF -and $tF.captionFrom) { $capFrom = [string]$tF.captionFrom; $capAsked = $true } } } catch { Add-SilentError $_ } }
            if ($capAsked -and $capFrom -ne 'both' -and (Get-AudioTrackIndex $clip.FullName $capFrom) -eq 0) { Write-Log "$($clip.Name): captions asked for from '$capFrom' but this clip has one mixed audio track, so everyone is captioned" }
            # Caption lines edited in the clip editor are used as they are; otherwise the clip is listened to afresh.
            $ownCues = @(); try { $tfO = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfO) { $tO = @((Get-Content $tfO -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($tO -and $tO.PSObject.Properties['captionCues'] -and $null -ne $tO.captionCues) { $ownCues = @($tO.captionCues | ForEach-Object { $_ } | Where-Object { $_ -and ([string]$_.text).Trim() -and [double]$_.end -gt [double]$_.start }) ; $hasOwn = $true } } } catch { Add-SilentError $_ }
            if ($hasOwn) {
                if ($ownCues) {
                    $srtRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).srt"; $n0 = 0
                    $tc = { param([double]$x) $ts = [TimeSpan]::FromSeconds([Math]::Max(0.0, $x)); '{0:00}:{1:00}:{2:00},{3:000}' -f [int]$ts.TotalHours, $ts.Minutes, $ts.Seconds, $ts.Milliseconds }
                    $sbO = New-Object Text.StringBuilder
                    foreach ($oc in ($ownCues | Sort-Object { [double]$_.start })) { $n0++; [void]$sbO.Append("$n0`n$(& $tc ([double]$oc.start)) --> $(& $tc ([double]$oc.end))`n$((([string]$oc.text) -replace '\s+', ' ').Trim())`n`n") }
                    [IO.File]::WriteAllText((Get-ClipWorkFull $srtRel), $sbO.ToString())
                }
                Write-Log ("{0}: captions from your edited lines ({1})" -f $clip.Name, $ownCues.Count)
            } elseif ($rx) {
                # only the creator's own words, as the recording was understood. None of their own: no captions at all,
                # never "everything that was said" (on a reaction that is the song).
                $listen = { $relL = New-ClipCaptions $clip.FullName $capFrom; if ($relL) { $pL = Get-ClipWorkFull $relL; try { Read-Srt $pL } finally { Remove-Item $pL -Force -ErrorAction SilentlyContinue } } }
                if ($rx.U.PSObject.Properties['transcript'] -and $rx.U.transcript -and [string]$rx.U.transcript.track -eq 'mic' -and -not $rx.PSObject.Properties['MicDb']) { try { Add-Member -InputObject $rx -NotePropertyName MicDb -NotePropertyValue @(Get-MicLevels $clip.FullName) } catch { Add-SilentError $_ } }
                $rc = Get-ReactionCaptions $rx $rxLyrics $rxLineChars $listen $rxOverSong
                $rxCues = @($rc.Cues)
                # a line whose speaker the understanding knows is shown in that person's colour (from the brand); the rest keep the usual look
                try { $nTint = Set-CueSpeakerColours $rxCues $rxBrand; if ($nTint) { Write-Log "$($clip.Name): captions: $nTint of $($rxCues.Count) line(s) show who speaks: the word being said lights up in that person's colour (person 1 in the brand's accent, person 2 in its companion); a line whose speaker is not told lights up in plain white" } } catch { Add-SilentError $_ }
                if ($rxCues) { $srtRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).srt"; [IO.File]::WriteAllText((Get-ClipWorkFull $srtRel), (ConvertTo-SrtText $rxCues)) }
                Write-Log ("{0}: captions: {1} ({2:N0}s)" -f $clip.Name, $rc.Said, $sw2.Elapsed.TotalSeconds)
            } else {
            $srtRel = New-ClipCaptions $clip.FullName $capFrom
            if (-not $srtRel -and -not $capAsked -and $capFrom -ne 'both') { $srtRel = New-ClipCaptions $clip.FullName 'both'; if ($srtRel) { Write-Log "$($clip.Name): nothing was heard on your mic track, so the captions come from everything that was said" } }
            Write-Log ("{0}: captions {1} ({2:N0}s)" -f $clip.Name, $(if ($srtRel) { 'transcribed' } else { 'none (no speech found)' }), $sw2.Elapsed.TotalSeconds)
            }
        } else { Write-Log 'captions are on but the caption tools are missing; converting without captions' }
    }
    if ($ratio -eq '16:9' -and -not $srtRel) { Write-Log "$($clip.Name): widescreen with no speech to caption, nothing to make"; return }

    # Captions need the full ffmpeg build; without captions the one Streamlabs ships is enough.
    # Use the graphics card's encoder when this ffmpeg supports the installed driver, otherwise the processor.
    # Headline for the first seconds: the title written for the clip, else the text the creator typed. Never what was heard.
    $cues = @(); if ($srtRel) { $cues = @(Read-Srt (Get-ClipWorkFull $srtRel)) }
    if ($rxCues) { $cues = $rxCues }      # the same lines, with each word's own time
    # Words the streamer corrected for this clip (kept in clips.json) replace what was heard.
    try {
        $tfC = Join-Path $clip.DirectoryName 'clips.json'
        if ($cues -and (Test-Path $tfC)) {
            $tC = @((Get-Content $tfC -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1
            foreach ($fx in @($tC.captionFixes | ForEach-Object { $_ })) {
                if (-not $fx -or -not [string]$fx.from) { continue }
                $pat = [regex]::Escape([string]$fx.from); if ([string]$fx.from -match '^\w') { $pat = '\b' + $pat }; if ([string]$fx.from -match '\w$') { $pat = $pat + '\b' }
                $to = ([string]$fx.to) -replace '\$', '$$$$'
                foreach ($cu in $cues) { $cu.Text = [regex]::Replace([string]$cu.Text, $pat, $to, 'IgnoreCase') }
            }
        }
    } catch { Write-Log "caption fixes skipped for $($clip.Name): $($_.Exception.Message)" }
    $hookText = $null
    if ($s.hook -and (Get-FullFfmpeg)) {
        $tf = Join-Path $clip.DirectoryName 'clips.json'
        if (Test-Path $tf) { try { $t = @((Get-Content $tf -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($t -and $t.title) { $hookText = [string]$t.title } } catch { Add-SilentError $_ } }
        # A headline is only ever one that was WRITTEN: the title kept with the clip (the AI's, or the creator's own),
        # else the text typed for this run. Never the first words heard, never a line of the song, never a sentence
        # cut off with dots. With none, nothing is burned in and the clip is marked as needing a headline.
        $rxLyricText = @(); $rxSongTitle = ''; if ($rx) { $rxLyricText = @($rxLyrics.lines | ForEach-Object { [string]$_.text }) + @($rx.Song.lyricsSeen | ForEach-Object { $_.lines } | ForEach-Object { [string]$_ }); $rxSongTitle = [string]$rx.Song.title }
        $pickH = Select-ClipHeadline $hookText ([string]$s.hookText) $rxLyricText $rxSongTitle
        $hookText = $(if ($pickH.Text) { $pickH.Text } else { $null })
        if ($hookText) { Write-Log "$($clip.Name): headline `"$hookText`" ($($pickH.Why))" } else { Write-Log "$($clip.Name): NO headline is put on this clip: $($pickH.Why). It is marked as needing a headline; write one in Found clips." }
        if (-not $PreviewDir) { try { Update-ClipMeta $tf $clip.BaseName @{ needsHeadline = $(if ($hookText) { $null } else { $true }) } -OnlyIfExists } catch { Add-SilentError $_ } }
    }
    # Who the picture goes to. When the understanding worked out who speaks (speakers.turns: by voice, taught by the
    # mouths), the picture follows that: the speaker's close-up eases tighter and takes a larger share of the frame.
    # When it did not, it is only said where it can be measured on the clip: a caption line goes to a person when that
    # person's mouth clearly moved through it and the other's did not. Everything else keeps both faces as they are.
    if ($rxPic) {
        try {
            $spk = [pscustomobject]@{ Turns = @(); Told = 0; Breaths = @($cues | Where-Object { $_ }).Count }; $spkFrom = 'mouth'
            $uSp = $null; if ($rx.U.PSObject.Properties['speakers']) { $uSp = $rx.U.speakers }
            if ($rxPic.Layout.People -eq 2 -and $uSp -and $uSp.told) {
                $spkFrom = 'understanding'
                # person 1 is the one on the left of the camera picture: the top close-up unless Settings puts the right on top
                $spk.Turns = @(foreach ($tU in @($uSp.turns | ForEach-Object { $_ } | Where-Object { $_ })) { $aU = [double]$tU.start - [double]$rx.Start; $bU = [double]$tU.end - [double]$rx.Start; if ($bU -gt 0.05 -and $aU -lt [double]$rx.Length - 0.05 -and [int]$tU.seat -ge 1 -and [int]$tU.seat -le 2) { [pscustomobject]@{ A = [Math]::Max(0.0, $aU); B = [Math]::Min([double]$rx.Length, $bU); Seat = $(if ($rxPic.Top -eq 'right') { 2 - [int]$tU.seat } else { [int]$tU.seat - 1 }); How = [string]$tU.how } } })
                $spk.Told = @($cues | Where-Object { $_ -and $_.PSObject.Properties['Speaker'] -and [int]$_.Speaker -gt 0 }).Count
            } else { $spk = Get-SpeakerTurns $cues $rxPic.Motion }
            if ($rxPic.Plan) {
                try {
                    $statesRx = @(Get-SpeakerStates $spk.Turns ([double]$rx.Length))
                    $rxPic.Plan = Get-FollowPlan $rxPic.Layout $rxPic.Tracks.Seats $statesRx ([double]$rx.Length) $rxPic.Region $W $H ([bool]$rxPic.Follow.Full)
                    if ($rxPic.Plan.Ok) { Write-Log "$($clip.Name): the close-ups follow the faces: $($rxPic.Tracks.By); $($rxPic.Plan.Said)" } else { Write-Log "$($clip.Name): the close-ups stay still ($($rxPic.Plan.Why))"; $rxPic.Plan = $null }
                } catch { Write-Log "$($clip.Name): the close-ups could not be made to follow the faces ($($_.Exception.Message)); they stay still"; $rxPic.Plan = $null }
            }
            $cutPts = @(); if ($rxLyrics) { $cutPts = @($rxLyrics.lines | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [double]$_.s }) }
            $rxPic.Shots = @(Get-PictureShots $rx.Length $rxPic.Layout.Panels $spk.Turns $cutPts @($script:mCuts | ForEach-Object { [double]$_.to }))      # the picture is cut again where a stretch was cut out, so a join is a new shot and not a jump
            $spkSaid = if ($rxPic.Layout.People -lt 2) { 'one person on camera, so there is nobody to cut between: a slow push in, cut again every 8 to 14 seconds' } elseif ($spkFrom -eq 'understanding') { "who is speaking was worked out when the recording was understood (by $([string]$uSp.method)): of $($spk.Breaths) caption line(s), $($spk.Told) are given to a person and $($spk.Breaths - $spk.Told) are not told; $(@($spk.Turns).Count) stretch(es) of one person talking fall in this clip, and the picture leans to that person" } elseif (-not $spk.Breaths) { 'none of your own words are in this clip, so both faces stay as they are on a slow push' } else { "who is speaking is not known for this recording, so it was measured: of $($spk.Breaths) caption line(s), $($spk.Told) could be given to the person whose mouth clearly moved ($(@($spk.Turns).Count) punch-in(s) to a tighter crop of that person); for the rest both faces stay as they are" }
            Write-Log "$($clip.Name): the picture follows the talk: $spkSaid"
            # the two faces' sizes, as they were worked out (each close-up has its own zoom so both come out the same size), kept with the clip
            $facesRx = $null
            if ($rxPic.Layout.People -eq 2) {
                if ($rxPic.Plan -and $rxPic.Plan.Faces) { $facesRx = Get-FaceNotes $rxPic.Plan.Faces $(if ($rxPic.Tracks.Tracked) { 'the face boxes followed through the clip (the face finder that comes with OpenCV), the middle value' } else { 'where the understanding says each person sits (the faces could not be followed through the clip)' }) ([double]$rxPic.Plan.Seam) $H }
                elseif ($rxPic.Layout.Faces) { $facesRx = Get-FaceNotes $rxPic.Layout.Faces 'where the understanding says each person sits (the close-ups stay still)' ([double]$rxPic.Layout.Seam) $H }
                if ($facesRx) { Write-Log "$($clip.Name): the two faces: $($facesRx.said). The panels are $($facesRx.split[0])% and $($facesRx.split[1])% of the frame while nobody speaks." }
            }
            Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ picture = ([pscustomobject]@{ layout = $(if ($rxPic.Layout.People -eq 2) { 'two faces stacked' } else { 'one face' }); camera = ([pscustomobject]@{ x = $rxPic.Region.X; y = $rxPic.Region.Y; w = $rxPic.Region.W; h = $rxPic.Region.H; how = $rxPic.Region.How }); top = [string]$rxPic.Top; faces = $facesRx; speakerHow = $(if ($spkFrom -eq 'understanding') { "worked out when the recording was understood, by $([string]$uSp.method) (the two voices were learned from the recording itself); a line that could not be told is not given to anybody" } else { 'guessed from mouth movement, line by line; not from the sound' }); lines = $spk.Breaths; told = $spk.Told; turns = @($spk.Turns | ForEach-Object { [pscustomobject]@{ from = [Math]::Round($_.A, 2); to = [Math]::Round($_.B, 2); seat = [int]$_.Seat + 1 } })
                follow = $(if ($rxPic.Plan) { [pscustomobject]@{ tracked = [bool]$rxPic.Tracks.Tracked; by = [string]$rxPic.Tracks.By; said = [string]$rxPic.Plan.Said; topShare = @($rxPic.Plan.Share); mostBlownUp = [Math]::Round([double]$rxPic.Plan.MaxScale, 3); lowerChinClear = [int]$rxPic.Plan.MinChinClear; eyeShare = @($rxPic.Plan.EyeShare); fullAsked = [bool]$rxPic.Follow.Full; seamDown = [Math]::Round([double]$rxPic.Plan.DDown, 1); seamUp = [Math]::Round([double]$rxPic.Plan.DUp, 1); leans = @($rxPic.Plan.States | ForEach-Object { [pscustomobject]@{ from = [Math]::Round($_.A, 2); to = [Math]::Round($_.B, 2); panel = [int]$_.Who + 1; full = [bool]$_.Full } }) } } else { $null }) }) } -OnlyIfExists
        } catch { Write-Log "$($clip.Name): who the picture goes to could not be worked out ($($_.Exception.Message)); both faces stay on screen"; $rxPic.Shots = $null; $rxPic.Plan = $null }
    }
    # The song's real cover for the player bar, cut from the player the understanding found on screen. Where it is, is
    # kept with the clip. None found: the bar keeps its drawn note.
    $rxArtRel = ''; $artBox = $null; $artSaid = ''      # the cover is looked for whenever a player was found on screen (the artist on top needs it too), title or none
    if ($rx -and $rx.Song -and $rx.Song.player) {
        try {
            $artBox = $null; $artKnown = ($rx.Meta -and $rx.Meta.PSObject.Properties['art'] -and $rx.Meta.art)
            if ($rx.Song.PSObject.Properties['art'] -and $rx.Song.art) { $artBox = $rx.Song.art } elseif ($artKnown) { if (-not $rx.Meta.art.none) { $artBox = $rx.Meta.art } }
            else { $artBox = Get-SongArtBox $clip.FullName $rx.Song.player $sw $sh $rx.Length (Get-ClipWorkFolder); Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ art = $(if ($artBox) { $artBox } else { [pscustomobject]@{ none = $true } }) } -OnlyIfExists }
            if ($artBox) { $kT = $W / 1080.0; if ($H -lt $W) { $kT = $H / 1080.0 }; $tileF = New-SongArtTile $clip.FullName $artBox $sw $sh ($rx.Length / 2) ([int][Math]::Round(86 * $kT)) ([int][Math]::Round(18 * $kT)) (Get-ClipWorkFolder); if ($tileF) { $rxArtRel = Get-ClipWorkRel (Split-Path $tileF -Leaf) } }
        } catch { Add-SilentError $_ }
    }
    # What a Reactions clip adds to the subtitle file of one version: bigger captions kept inside the safe edges, and the
    # music player bar. $segments says which seconds of the found clip the version shows and when (Out, Src, Len).
    # Returns Args (more arguments for New-AssFile), MarginV (where the captions go so they clear the bar) and Bar.
    # $faces: this version is the faces picture, which says where the bar and the words go. $capCues: the caption lines
    # of this version on its own clock (the lyric line gives way to them where the two share a place).
    # Slot: the band a headline may use without touching a face or the bar (Top, Bottom), or nothing.
    function Get-RxLayer($segments, [int]$align, [int]$margin, [bool]$faces = $false, $capCues = @(), $coverTime = $null) {
        $o = [pscustomobject]@{ Args = @{}; MarginV = $margin; Bar = $null; Slot = $null }
        if (-not $rx) { return $o }
        $z = Get-ClipSafeZone $W $H
        $place = $null; $quiet = @(); $lay = $(if ($faces -and $rxPic) { $rxPic.Layout } else { $null })
        $one = [bool]($lay -and $lay.OwnBand -and [int]$lay.People -eq 1)      # one person fills the frame: the short card, no lyric rows, and the captions take its place
        if ($lay -and $lay.OwnBand) { $place = @{ Y = [int]$lay.BarY; LyricsAbove = (-not $one) }; $quiet = @($capCues | Where-Object { $_ } | ForEach-Object { , @([double]$_.Start, [double]$_.End) }); if ($coverTime) { $quiet += , @([double]$coverTime[0], [double]$coverTime[1]) } }      # the lyric line gives way to a spoken caption, and to the headline
        $o.Args = @{ CapSize = $rxCapSize; MarginL = [Math]::Max(70, $z.Left); MarginR = [Math]::Max(70, $z.Right) }
        $wp = $null; if ($one -and $script:wordPlan) { $wp = $script:wordPlan }      # the one-person clip's decision (Set-OneWordsPicture): UNDER or OVER
        $over = [bool]($wp -and [string]$wp.Kind -eq 'over')      # OVER: every word, the headline and the card live in the slot at the top of the frame
        if ($over) { $place = @{ Y = [int][Math]::Round($script:OverSlotTop * $H / 1920.0); LyricsAbove = $false } }      # the card's top is the slot's top
        $hideTo = 0.0; if ($lay -and $lay.OwnBand -and $coverTime -and ($over -or ([int]$lay.Slot.Bottom -gt [int]$lay.BarY -and [int]$lay.Slot.Top -lt [int]$lay.BarY + [int](160 * $H / 1920.0)))) { $hideTo = [double]$coverTime[1] }      # the headline's band is where the bar is (or in an OVER clip, the card's own place): the bar waits until the headline is gone
        if ($script:artHideEnd -gt $hideTo) { $hideTo = [double]$script:artHideEnd }      # one song card on screen at a time: the small card waits while the big one on top is up
        $barLyrics = $rxLyrics; $goneCard = @()
        if ($one) {
            $barLyrics = [pscustomobject]@{ lines = @(); words = @(); note = 'one person fills the frame, so the card has no lyric rows: they open upward over the chin and mouth' }
            # the card gives way (a) while a caption is up: the caption stands in the card's own place, and (b) while the chin, as seen, is down in the card by more than 25 px (past what the words-over-face check lets through)
            $cs = @(); foreach ($cc in @($capCues | Where-Object { $_ })) { $cs += , @([double]$cc.Start, [double]$cc.End) }
            $chinSpans = @()
            if ($over) {
                # OVER: the card stands in the slot (its top at 250 px) whenever no caption is up for at least 2.0 s at a time, and not while the headline is up; it never steps aside for the chin, which is far below it
                $goneCard = @(Get-CardStepAside $cs @() $true)
                $barLyrics = [pscustomobject]@{ lines = @(); words = @(); note = 'one person fills the frame, so the card has no lyric rows' }
                if (-not $rxSaid['capchin']) { $rxSaid['capchin'] = 1; Write-Log "$($clip.Name): the song card stands in the slot with its top at $([int]$place.Y) px whenever no caption is up for 2.0 s or more and the headline is not up: it steps aside for $($goneCard.Count) stretch(es)" }
            }
            else {
                if ($lay.PSObject.Properties['Pan'] -and $lay.Pan) {
                    $endAll = 0.0; foreach ($sgP in @($segments)) { $endAll = [Math]::Max($endAll, [double]$sgP.Out + [double]$sgP.Len) }
                    for ($tt = 0.0; $tt -lt $endAll; $tt += 0.2) {
                        foreach ($sgP in @($segments)) { if ($tt -ge [double]$sgP.Out - 0.001 -and $tt -lt [double]$sgP.Out + [double]$sgP.Len) { $src = [double]$sgP.Src + $tt - [double]$sgP.Out; if ((Get-PanChinMax $lay.Pan ($src - 0.1) ($src + 0.1)) -gt [double]$lay.BarY + $script:BarChinSlack * $H / 1920.0) { $chinSpans += , @($tt, [Math]::Min($endAll, $tt + 0.2)) }; break } }
                    }
                }
                $goneCard = @(Get-CardStepAside $cs $chinSpans $false)
                # a caption whose top would still meet the chin as seen at that moment: said in plain words (no crop within the limit prevents it); the caption's top is its real box (Get-CaptionBoxH), not a guess
                if (-not $rxSaid['capchin'] -and $lay.PSObject.Properties['Pan'] -and $lay.Pan -and $cs.Count) {
                    $rxSaid['capchin'] = 1; $capTop = [double]$lay.WordsBottom - (Get-CaptionBoxH 1 ([double]$rxCapSize)); $meet = 0; $deep = 0.0
                    foreach ($cc in $cs) { foreach ($sgP in @($segments)) { if ([double]$cc[0] -ge [double]$sgP.Out - 0.001 -and [double]$cc[0] -lt [double]$sgP.Out + [double]$sgP.Len) { $wa = [double]$sgP.Src + [double]$cc[0] - [double]$sgP.Out; $cm = Get-PanChinMax $lay.Pan $wa ($wa + [double]$cc[1] - [double]$cc[0]); if ($cm -gt $capTop + 10.0 * $H / 1920.0) { $meet++; $deep = [Math]::Max($deep, $cm) }; break } } }
                    Write-Log "$($clip.Name): captions stand with their bottom at $([int]$lay.WordsBottom) px and their top at about $([int]$capTop) px (one row, its real box); $meet of $($cs.Count) caption lines are up while the chin, as seen, is lower than that top$(if ($meet) { " (as low as $([int]$deep) px): there the words lie over the chin" }); the card steps aside for $($goneCard.Count) stretch(es)"
                }
            }
        }
        try { $o.Bar = New-SongBar $rx $barLyrics $W $H $segments $rxBrand $place $quiet $rxArtRel $hideTo $goneCard } catch { Write-Log "$($clip.Name): the song card could not be drawn ($($_.Exception.Message))" }
        if ($o.Bar) { $o.Args.RawStyles = $o.Bar.Styles; $o.Args.RawEvents = $o.Bar.Events; if (-not $rxSaid['bar']) { $rxSaid['bar'] = 1; Write-Log "$($clip.Name): $($o.Bar.Said)" } }
        elseif (-not $rxSaid['bar']) { $rxSaid['bar'] = 1; Write-Log "$($clip.Name): no song card: $(if (-not $rx.Song) { 'no song belongs to this clip' } else { 'the song''s name could not be established when the recording was understood, and a name is never guessed' })" }
        if ($lay -and $lay.OwnBand) { $o.MarginV = [int]($H - $lay.WordsBottom) }
        elseif ($align -eq 2) { $o.MarginV = [Math]::Max($margin, $(if ($o.Bar) { $H - $o.Bar.Box.Y + [int](26 * $H / 1920.0) } else { $z.Bottom })) } else { $o.MarginV = [Math]::Max($margin, $z.Top) }
        $slotTop = if ($lay) { [int]$lay.Slot.Top } else { 0 }
        # a face (or two) that is followed: the band starts under the top chin AS IT IS WHILE THE HEADLINE IS UP (not under the lowest it ever gets in the whole clip)
        $followPlan = $null; if ($faces -and $rxPic -and $rxPic.Plan -and $rxPic.Plan.Ok) { $followPlan = $rxPic.Plan }
        if ($lay -and $coverTime -and -not $over -and (($lay.PSObject.Properties['Pan'] -and $lay.Pan) -or $followPlan)) {
            $cm0 = 0.0; foreach ($sgP in @($segments)) { $oa = [Math]::Max([double]$coverTime[0], [double]$sgP.Out); $ob = [Math]::Min([double]$coverTime[1], [double]$sgP.Out + [double]$sgP.Len); if ($ob -gt $oa) { $wa = [double]$sgP.Src + $oa - [double]$sgP.Out; $wb = [double]$sgP.Src + $ob - [double]$sgP.Out; $cm0 = [Math]::Max($cm0, $(if ($followPlan) { Get-FollowChinMax $followPlan $wa $wb } else { Get-PanChinMax $lay.Pan $wa $wb })) } }
            if ($cm0 -gt 0) { $slotTop = [int][Math]::Min([double]$lay.Slot.Bottom - $(if ($followPlan) { 110.0 } else { 150.0 }) * $H / 1920.0, $cm0 + 12.0 * $H / 1920.0); $script:bandChin = [int]$cm0 }
        }
        if ($lay) { $o.Slot = [pscustomobject]@{ Top = $slotTop; Bottom = [int]$(if ($o.Bar -and -not $lay.OwnBand) { [Math]::Min([int]$lay.Slot.Bottom, $o.Bar.Box.Y - [int](14 * $H / 1920.0)) } else { [int]$lay.Slot.Bottom }) } }
        elseif ($o.Bar) { $o.Slot = [pscustomobject]@{ Top = [int]$z.Top; Bottom = [int]($o.Bar.Box.Y - 16 * $H / 1920.0) } }
        # One person (low-chin words: above): in an OVER clip the headline stands in the slot at the top, from 250 px to his face box
        # as seen less 30 px; whether a slim song line rides as the last row of the headline block (the full card is not on screen for
        # good by 3.5 s: the song is named by 3.5 s in every clip that has one). In an UNDER clip the block, slim line included,
        # ends at or above 1520 px.
        Add-Member -InputObject $o -NotePropertyName HeadPlace -NotePropertyValue 'under' -Force; Add-Member -InputObject $o -NotePropertyName Slim -NotePropertyValue $null -Force
        if ($wp -and [string]$wp.Setting -eq 'above' -and $coverTime -and $o.Slot) {
            $kk = $H / 1920.0; $endL = 0.0; foreach ($sgP in @($segments)) { $endL = [Math]::Max($endL, [double]$sgP.Out + [double]$sgP.Len) }
            $fsn = $null; $slimText = ''; if ($o.Bar) { $fsn = Get-CardFirstShown $o.Bar $endL; $slimText = Get-SlimSongText ([string]$rx.Song.title) ([string]$rx.Song.artist) }
            $needSlim = [bool]($slimText -and (Test-SlimRides $cs $chinSpans ([bool]$over) $hideTo $endL 3.5));      # the one rule the choice uses too (Reaction-Layers.ps1)
            $slimFs = Get-SlimFontSize $kk; $slimRoom = $(if ($needSlim) { Get-SlimRoom $slimFs $kk } else { 0.0 })
            if ($over) {
                $o.HeadPlace = 'over'
                $fa = 1e9; $fb = -1e9; foreach ($sgP in @($segments)) { $oa = [Math]::Max([double]$coverTime[0], [double]$sgP.Out); $ob = [Math]::Min([double]$coverTime[1], [double]$sgP.Out + [double]$sgP.Len); if ($ob -gt $oa) { $fa = [Math]::Min($fa, [double]$sgP.Src + $oa - [double]$sgP.Out); $fb = [Math]::Max($fb, [double]$sgP.Src + $ob - [double]$sgP.Out) } }
                $band = Get-OneHeadlineBand ([double[]]$wp.Pan.FaceTop) ([double]$wp.Pan.Step) $fa $fb $kk $slimRoom
                $bandBottom = [int]$band.Bottom; $short = ''
                if (-not $band.Ok) { $bandBottom = [int]($band.Top + 150.0 * $kk); $short = ' (the band there is only {0:N0} px tall, so the headline is set in 150 px and lies over his forehead; its capitals will be under 80 px)' -f [Math]::Max(0.0, $band.Bottom - $band.Top) }
                $o.Slot = [pscustomobject]@{ Top = [int]$band.Top; Bottom = $bandBottom; MaxLines = 2 }
                if (-not $rxSaid['headabove']) { $rxSaid['headabove'] = 1; Write-Log ("{0}: the headline stands in the slot, in the band from {1} px down to {2} px (his face box starts at {3:N0} px at its highest while the headline is up, less 30 px{4}), at most two lines, and holds that place for its whole time{5}" -f $clip.Name, $o.Slot.Top, $o.Slot.Bottom, $band.FaceTop, $(if ($needSlim) { ", less $([int]$slimRoom) px for the slim song line" } else { '' }), $short) }
            } elseif ($needSlim) {
                $o.Slot = [pscustomobject]@{ Top = [int]$o.Slot.Top; Bottom = [int](Get-UnderSlimBottom ([double]$o.Slot.Top) ([double]$o.Slot.Bottom) $slimRoom $kk) }
            }
            if ($needSlim -and $o.Args.ContainsKey('RawStyles')) {
                $fs = $slimFs; $y = [int]([double]$o.Slot.Bottom + [double]$script:SlimGap * $kk)
                $fit = ''; $need = Get-CaptionTextWidth ([string]$o.Bar.Look.Head) ([double]$fs) $slimText; $room = $W - 2.0 * [Math]::Max(70, $z.Left); if ($need -gt $room) { $fit = "\fscx$([int][Math]::Max(60, [Math]::Floor(100 * $room / $need)))" }
                $slimStyle = "Style: SongLine,$($o.Bar.Look.Head),$fs,&H00FFFFFF,&H000000FF,&H00000000,&H78000000,0,0,0,0,100,100,0,0,1,$([int][Math]::Max(2, [Math]::Round(4 * $kk))),$([int][Math]::Max(1, [Math]::Round(2 * $kk))),8,70,70,0,1"
                $slimEvent = "Dialogue: 6,$(ConvertTo-AssTime ([double]$coverTime[0])),$(ConvertTo-AssTime ([double]$coverTime[1])),SongLine,,0,0,0,,{\an8\pos($([int]($W / 2)),$y)\fad(0,240)$fit}$(ConvertTo-AssText $slimText)"
                $o.Args.RawStyles = @($o.Args.RawStyles) + @($slimStyle); $o.Args.RawEvents = @($o.Args.RawEvents) + @($slimEvent)      # with a drawn headline (a cover) Add-SlimAfterCover takes these two out and burns them in after the cover
                $o.Slim = [pscustomobject]@{ Text = $slimText; Y = $y; FirstShown = $fsn; Fs = $fs; Room = $slimRoom; Style = $slimStyle; Event = $slimEvent }
                if (-not $rxSaid['slim']) { $rxSaid['slim'] = 1; Write-Log ("{0}: a slim song line `"{1}`" rides as the last row of the headline block (ASS size {2}, capitals about {3:N0} px, it reserves {4:N0} px: its gap and the row it takes), because the full song card is {5}" -f $clip.Name, $slimText, $fs, ([double]$fs * [double]$script:SlimCapRatio), $slimRoom, $(if ($null -eq $fsn) { 'never on screen for good in this clip' } else { 'first on screen for good at {0:N1} s, later than 3.5 s' -f [double]$fsn })) }
            } elseif (-not $rxSaid['slim']) { $rxSaid['slim'] = 1; Write-Log ("{0}: no slim song line: {1}" -f $clip.Name, $(if (-not $o.Bar) { 'there is no song card, so no song is named' } else { 'the full song card is on screen for good at {0:N1} s, by 3.5 s' -f [double]$fsn })) }
        }
        return $o
    }
    $assFiles = @()
# The headline is drawn once as a picture (the hook cover) and laid over each version. No picture: the plain box is used.
$cover = $null; if ($hookText -and -not $PreviewDir) { try { $brand = Get-Brand; $cover = New-HookCover $hookText $W (Get-ClipWorkFolder) $brand } catch { Add-SilentError $_ }; if ($cover) { $cover.Rel = Get-ClipWorkRel (Split-Path $cover.Path -Leaf); $assFiles += $cover.Rel } else { Write-Log "$($clip.Name): the hook cover could not be drawn, so the plain headline box is used" } }
    # A version that keeps faces or a player bar where a template's headline would go gives the headline a band of its
    # own (Get-RxLayer's Slot), and the cover is drawn for that band: once per band, kept for the versions that share it.
    # A trimmed (Classic) cover is not redrawn: it is placed in the band and made smaller if it is taller than it.
    $script:slotCovers = @{}
    function Get-CoverFor($slot) {
        if (-not $cover -or -not $slot -or -not $cover.Layer) { return $cover }
        $key = "$([int]$slot.Top)-$([int]$slot.Bottom)"
        if (-not $script:slotCovers.ContainsKey($key)) {
            $cv = $null; try { $cv = New-HookCover $hookText $W (Get-ClipWorkFolder) $brand -NoRecord -Slot $slot } catch { Add-SilentError $_ }
            if ($cv) { $cv.Rel = Get-ClipWorkRel (Split-Path $cv.Path -Leaf); $script:assFilesMore += $cv.Rel } else { $cv = $cover }
            Write-Log "$($clip.Name): the headline's band is $([int]$slot.Top) to $([int]$slot.Bottom) down the frame ($(if ($slot.PSObject.Properties['MaxLines']) { 'above his face: from 250 px to his face box as seen less 30 px, in at most two lines' } elseif ($script:bandChin) { "under the chin as it is while the headline is up, which is $([int]$script:bandChin) px down, above the lower face and the player card" } else { 'the room kept for it by the layout, away from every face it knows of' }))"
            if ($cv -and $cv.ContainsKey('InSlot') -and $cv.InSlot) {
                Write-Log "$($clip.Name): the headline is set in $([int]$cv.FontSize) px letters (the brand's own size for it: $([int]$cv.MaxFs)), $([int]$cv.Lines) line(s), capital letters about $([int]$cv.CapPx) px tall$(if ($cv.Level) { ", with the $($cv.Level) above it to win room" })"
                if ($cv.CapPx -lt [int]$script:CoverSlotMinCaps) { Write-Log "$($clip.Name): THE HEADLINE IS SMALLER THAN IT SHOULD BE: the band holds only $([int]$cv.Room) px, and capital letters of $([int]$script:CoverSlotMinCaps) px need more; these are about $([int]$cv.CapPx) px. The headline was not made smaller silently: the layout needs more room for it (the person framed lower, or the headline over the chest) and that is the owner's call" }
            }
            $script:slotCovers[$key] = $cv
        }
        return $script:slotCovers[$key]
    }
    $script:assFilesMore = @()
    # The slim song line rides as the last row of the headline, but the cover (the drawn headline, with its dark shade) is laid over
    # the picture AFTER the captions' file is burned in, so a slim line kept in that file sits under the shade and reads grey (round 4,
    # clip 05). When the cover was really added ($before is the filter without it, $after with it), the slim line is written to a file
    # of its own and burned in after the cover, and taken out of the captions' file. On any failure the line stays where it was.
    function Add-SlimAfterCover([string]$before, [string]$after, $layer, [string]$mainRel) {
        if ($after -eq $before -or -not $layer -or -not $layer.Slim -or -not $layer.Slim.PSObject.Properties['Style'] -or -not $layer.Slim.Style) { return $after }
        if (([regex]::Matches($after, '\[v\]')).Count -ne 1) { return $after }
        try {
            $rel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N'))-slim.ass"; $script:assFilesMore += $rel
            New-AssFile -OutPath (Get-ClipWorkFull $rel) -Cues @() -W $W -H $H -RawStyles @([string]$layer.Slim.Style) -RawEvents @([string]$layer.Slim.Event)
            $enc = New-Object Text.UTF8Encoding($false); $main = Get-ClipWorkFull $mainRel
            $kept = @([IO.File]::ReadAllLines($main, $enc) | Where-Object { $_ -ne [string]$layer.Slim.Style -and $_ -ne [string]$layer.Slim.Event })
            [IO.File]::WriteAllText($main, (($kept -join [Environment]::NewLine) + [Environment]::NewLine), $enc)
            return $after.Replace('[v]', ",subtitles=f=$rel[v]")
        } catch { Add-SilentError $_; return $after }
    }
    # In the faces picture the words and the headline share one band, so while the headline is up the caption lines wait.
    function Get-CuesClearOfCover($list, [double]$from, [double]$to) {
        return @(foreach ($c in @($list)) { if ([double]$c.End -le $from -or [double]$c.Start -ge $to - 0.05) { $c } elseif ([double]$c.End - $to -ge 0.6) { $n = [pscustomobject]@{ Start = $to; End = [double]$c.End; Text = [string]$c.Text; Words = $null }; foreach ($pn in 'Tint', 'Lit', 'Speaker', 'Place', 'BottomY', 'FsOver') { if ($c.PSObject.Properties[$pn]) { $n | Add-Member -NotePropertyName $pn -NotePropertyValue $c.$pn } }; if ($c.PSObject.Properties['Words'] -and $c.Words) { $kept = @($c.Words | Where-Object { [double]$_.S -ge $to - 0.05 }); if ($kept.Count) { $n.Text = (($kept | ForEach-Object { [string]$_.W }) -join ' '); $n.Words = $kept; $n.Start = [Math]::Max($to, [double]$kept[0].S) } else { continue } }; $n } })
    }
    # ---------- one person: one clip, one place for its words (round 4) ----------
    # A one-person clip (OwnBand, the picture following the face) is decided ONCE here, before the render, as UNDER (the tight pick
    # of Set-OnePersonPan, the words under his chin: the round 2 look, not moved by a pixel) or OVER (every word in one fixed slot at
    # the top of the frame, over his hair). The order is fixed and there is no loop: the tight pick -> every caption line, the
    # headline and the card tested for room under the chin (their real heights) -> UNDER for 0 or 1 without room, else OVER -> for
    # OVER: one enlargement for the whole clip, his face aimed low enough for the slot -> the one bottom edge B from the eye line ->
    # the size of each line. Words never change place inside a clip. $foundCues: the caption lines of this version (Start, End in
    # seconds of the found clip); the headline is up from $headFrom to $headTo of the found clip, and hides the lines under it when
    # $hide; $endT is where the version ends (found-clip seconds). With "lowChinWords": "below" in settings the clip is always
    # UNDER and nothing is changed. Leaves $script:wordPlan for Get-RxLayer and the record, and Place, BottomY and FsOver on each cue.
    $script:wordPlan = $null
    function Set-OneWordsPicture($foundCues, [double]$headFrom, [double]$headTo, [bool]$hasHead, [bool]$hide, [double]$endT = 0.0) {
        $script:wordPlan = $null
        if (-not $rxPic -or -not $rxPic.Layout.OwnBand -or [int]$rxPic.Layout.People -ne 1) { return }
        $lay = $rxPic.Layout
        if (-not $lay.PSObject.Properties['PanBase'] -or -not $lay.PanBase) { return }
        $base = $lay.PanBase; $lay.Pan = $base
        $k = $H / 1920.0; $step = [double]$base.Step; $pa = $base.Path; $setting = $(if ($lowAbove) { 'above' } else { 'below' })
        $spanText = { param($sp) if (-not @($sp).Count) { 'none' } else { (@($sp | ForEach-Object { '{0:N1} s to {1:N1} s' -f [double]$_[0], [double]$_[1] }) -join ', ') } }
        $cl = @($foundCues | Where-Object { $_ -and ([string]$_.Text).Trim() -and -not ($hasHead -and $hide -and [double]$_.Start -lt $headTo - 0.05 -and [double]$_.End - $headTo -lt 0.6 -and [double]$_.End -gt $headFrom) } | Sort-Object { [double]$_.Start })
        if ($endT -le 0) { $endT = $headTo + 3.0; foreach ($c in $cl) { $endT = [Math]::Max($endT, [double]$c.End) } }
        # the captions as the drawing will have them: trimmed at the headline's end as Get-CuesClearOfCover trims them (a word said under
        # the headline is not shown), so the card's stretches, and with them the slim line, are worked out from the very lines drawn (round 5, clip 02)
        # a line keeps its word times on the clip's clock only when it starts at or after the clip's start and ends by its end (the
        # cues are shifted that way below); without them clearing trims the line rather than dropping it, so the same is done here
        # (round 5, clip 06: "crazy." starts before the clip, is drawn from 3.2 s, and hides the card)
        $clW = @(foreach ($c in $cl) { if ($c.PSObject.Properties['Words'] -and $c.Words -and -not ([double]$c.Start -ge $headFrom -and [double]$c.End -le $endT)) { $n = [pscustomobject]@{ Start = [double]$c.Start; End = [double]$c.End; Text = [string]$c.Text; Words = $null }; $n } else { $c } })
        $clCard = $(if ($hasHead -and $hide) { @(Get-CuesClearOfCover $clW $headFrom $headTo) } else { $clW })
        # the items that need room, at the tight pick, at their real heights
        $zS = Get-ClipSafeZone $W $H; $rowRoom = [double]($W - [Math]::Max(70, $zS.Left) - [Math]::Max(70, $zS.Right)); $font = Get-CaptionFontName
        $items = @(); $rowsBy = @{}
        foreach ($c in $cl) { $rw = [int](Get-CaptionRows ([string]$c.Text) $font ([double]$rxCapSize) $rowRoom); $rowsBy["$([double]$c.Start)|$([double]$c.End)"] = $rw; $items += [pscustomobject]@{ Name = [string]$c.Text; Kind = 'caption'; From = [double]$c.Start; To = [double]$c.End; BoxH = (Get-CaptionBoxH $rw ([double]$rxCapSize)); Stand = [double]$lay.WordsBottom } }
        # what the headline needs at 80 px capitals: its lines (at most two) at that size and the cover's own chrome in a band
        $headLines = 2; $fsHead = [double][Math]::Ceiling(80.0 / $(if ($script:CoverCapRatio) { [double]$script:CoverCapRatio } else { 0.86 })); $lhHead = 1.10
        try { $bHd = $rxBrand; if (-not $bHd) { $bHd = Get-Brand }; $pHd = Get-BrandPair $bHd; $lhHead = [double]$pHd.lh; $tHd = $script:CoverTemplates['marquee']; $mHd = Measure-CoverLines (Get-CoverPlainText $hookText) ([double]$pHd.wide) ([double]$pHd.wideCaps) ([bool]$bHd.caps) ($tHd.box.W * 0.96 / $fsHead); $headLines = [int][Math]::Max(1, [Math]::Min(2, [int]$mHd.Lines)) } catch { Add-SilentError $_ }
        $headNeed = [double](17.0 + $headLines * $fsHead * [Math]::Min($lhHead, 1.04))      # px of a 1920 frame: the cover's thin rule and its gap, and the lines set at 80 px capitals (the cover's own floor when a band is short)
        # Under his chin the headline needs its lines at 80 px capitals with the cover's last way to win room (no rule, lines set
        # close), and the slim song line's real height when that line would ride in the UNDER look: the full card not on screen for
        # good by 3.5 s, worked out the way Get-RxLayer hides it (the card waits for the headline, and steps aside while a caption is
        # up or the chin is down in it by more than 25 px). Round 4: clip 05's headline came out at 70 px because the slim line was
        # not counted here.
        $slimUnder = 0.0
        if ($hasHead -and $rx -and $rx.Song) {
            try {
                $chinSp = @(); for ($j = 0; $j -lt @($base.Chin).Count; $j++) { $tS = $j * $step; if ((Get-PanChinMax $base ($tS - 0.1) ($tS + 0.1)) -gt [double]$lay.BarY + $script:BarChinSlack * $k) { $chinSp += , @(($tS - $headFrom), ($tS + $step - $headFrom)) } }
                $capRel = @($clCard | ForEach-Object { , @(([double]$_.Start - $headFrom), ([double]$_.End - $headFrom)) })
                if (Test-SlimRides $capRel $chinSp $false ($headTo - $headFrom) ($endT - $headFrom)) { $slimUnder = Get-SlimRoom (Get-SlimFontSize $k) $k }      # the drawing's own rule (Reaction-Layers.ps1)
            } catch { Add-SilentError $_ }
        }
        $headNeedUnder = [double]($headLines * $fsHead * 1.0 * $k + $slimUnder)
        if ($hasHead) { $items += [pscustomobject]@{ Name = 'the headline'; Kind = 'headline'; From = $headFrom; To = $headTo; BoxH = $headNeedUnder; Stand = [double]$lay.Slot.Bottom } }
        # the card, in the seconds it would be shown in the UNDER look: after the headline, with no caption up (gaps under 0.7 s do not show it)
        $capPairs = @($cl | ForEach-Object { , @([double]$_.Start, [double]$_.End) }); $goneU = @(Get-CardGoneSpans $capPairs 0.08 0.7); $tC = $(if ($hasHead) { $headTo } else { $headFrom })
        foreach ($g in $goneU) { if ([double]$g[0] -gt $tC + 0.3) { $items += [pscustomobject]@{ Name = 'the song card'; Kind = 'card'; From = $tC; To = [double]$g[0]; BoxH = 160.0 * $k; Stand = [double]$lay.BarY + 160.0 * $k } }; $tC = [Math]::Max($tC, [double]$g[1]) }
        if ($endT -gt $tC + 0.3) { $items += [pscustomobject]@{ Name = 'the song card'; Kind = 'card'; From = $tC; To = $endT; BoxH = 160.0 * $k; Stand = [double]$lay.BarY + 160.0 * $k } }
        $tested = @(Get-OneNoRoom $items ([double[]]$pa.Chin) $step $k)
        $capNo = @($tested | Where-Object { $_.Kind -eq 'caption' -and $_.NoRoom }); $headNo = @($tested | Where-Object { $_.Kind -eq 'headline' -and $_.NoRoom }); $cardNo = @($tested | Where-Object { $_.Kind -eq 'card' -and $_.NoRoom })
        $noRoom = $capNo.Count + $headNo.Count + $(if ($cardNo.Count) { 1 } else { 0 })
        $nCap = @($tested | Where-Object { $_.Kind -eq 'caption' }).Count
        $noText = @(@($capNo | ForEach-Object { '"' + $_.Name + '" at ' + ('{0:N1}' -f $_.From) + ' s' }) + @($headNo | ForEach-Object { 'the headline' }) + @($(if ($cardNo.Count) { 'the song card' }))) -join ', '
        $kind = Get-OneWordsKind $setting $noRoom ($headNo.Count -gt 0)
        $tellCount = "{0} of the {1} caption line(s), {2} for the headline (it needs {6:N0} px under his chin{7}) and {3} for the song card have no room under his chin at the tight pick ({4:N2} times): {5}" -f $capNo.Count, $nCap, $(if ($headNo.Count) { 'yes' } else { 'no' }), $(if ($cardNo.Count) { 'yes' } else { 'no' }), [double]$base.S, $(if ($noText) { $noText } else { 'none' }), $headNeedUnder, $(if ($slimUnder -gt 0) { ", the slim song line included, because the card would not be on screen for good by 3.5 s" } else { '' })
        # the cues start with no place of their own; an OVER clip gives every line one
        foreach ($c in @($foundCues)) { Add-Member -InputObject $c -NotePropertyName Place -NotePropertyValue 'under' -Force; Add-Member -InputObject $c -NotePropertyName BottomY -NotePropertyValue $null -Force; Add-Member -InputObject $c -NotePropertyName FsOver -NotePropertyValue $null -Force }
        if ($kind -eq 'under') {
            $script:wordPlan = [pscustomobject]@{ Kind = 'under'; Setting = $setting; NoRoom = $noRoom; Items = $tested; Pan = $lay.Pan; HeadFrom = $headFrom; HeadTo = $headTo; B = 0.0; AtEye = 0; Touch = 0; Worst = 0.0; Scaled = 0; Raised = $false; CapAim = 0.0; HeadAim = 0.0 }
            Write-Log ("{0}: words (low-chin words: {1}): this is an UNDER clip: {2}; {3}" -f $clip.Name, $setting, $tellCount, $(if ($setting -eq 'below') { 'the setting says below, so every word stands under his chin (the round 2 look)' } else { '0 or 1 without room: the words stand under his chin, the picture is the tight pick, as in round 2' }))
            return
        }
        # ---- OVER ----
        $nSteps = @($pa.X).Count; $capAim = [double]$script:OverFaceTopAim * $k
        $slimFs = Get-SlimFontSize $k; $slimNeed = $false
        try { $slimNeed = [bool](Test-SlimRides @($clCard | ForEach-Object { , @(([double]$_.Start - $headFrom), ([double]$_.End - $headFrom)) }) @() $true ($headTo - $headFrom) ($endT - $headFrom)) } catch { Add-SilentError $_ }
        $slimPx = $(if ($slimNeed) { Get-SlimRoom $slimFs $k } else { 0.0 })
        $headAim = [double]($script:OverSlotTop * $k + $headNeed * $k + $slimPx + $script:OverHeadGap * $k)
        $aim = Get-OneAimSeries $nSteps $step $capAim $(if ($hasHead) { $headAim } else { 0.0 }) $headFrom $headTo
        $op = $null; try { $op = Get-OneOverPan $base $W $H 1.0 $aim } catch { Add-SilentError $_; Write-Log "$($clip.Name): the OVER picture could not be made ($($_.Exception.Message)), so the words stay under his chin" }
        if (-not $op) { $script:wordPlan = [pscustomobject]@{ Kind = 'under'; Setting = $setting; NoRoom = $noRoom; Items = $tested; Pan = $lay.Pan; HeadFrom = $headFrom; HeadTo = $headTo; B = 0.0; AtEye = 0; Touch = 0; Worst = 0.0; Scaled = 0; Raised = $false; CapAim = 0.0; HeadAim = 0.0 }; return }
        $script:OverFaceTopAimUsed = $capAim; $lay.Pan = $op
        $oneRow = Get-CaptionBoxH 1 ([double]$rxCapSize)
        $sbm = Get-OneSlotBottom ([double[]]$op.EyeLine) $step $capPairs $oneRow $k; $B = [double]$sbm.B
        $atEye = 0; $touch = 0; $worst = 0.0; $scaled = 0; $minScale = 1.0; $unfit = 0; $cap2 = 0
        foreach ($c in @($foundCues)) {
            $txt = ([string]$c.Text).Trim(); if (-not $txt) { continue }
            $rw0 = Get-CaptionRows $txt $font ([double]$rxCapSize) $rowRoom; $ft = Get-OneOverFit $txt $font ([double]$rxCapSize) $rowRoom $B $k
            Add-Member -InputObject $c -NotePropertyName Place -NotePropertyValue 'over' -Force; Add-Member -InputObject $c -NotePropertyName BottomY -NotePropertyValue ([int][Math]::Round($B)) -Force
            Add-Member -InputObject $c -NotePropertyName FsOver -NotePropertyValue $(if ([int]$ft.Fs -lt [int]$rxCapSize) { [int]$ft.Fs } else { $null }) -Force
            if ([int]$ft.Fs -lt [int]$rxCapSize) { $scaled++; $minScale = [Math]::Min($minScale, [double]$ft.Scale) }; if (-not $ft.Fit) { $unfit++ }
            $boxH = Get-CaptionBoxH $ft.Rows ([double]$ft.Fs)
            $j0 = [int][Math]::Max(0, [Math]::Floor(([double]$c.Start) / $step)); $j1 = [int][Math]::Min($nSteps - 1, [Math]::Ceiling(([double]$c.End) / $step)); if ($j1 -lt $j0) { $j1 = $j0 }
            $hitEye = $false; $hitFace = $false
            for ($j = $j0; $j -le $j1; $j++) { if ($B -gt [double]$op.EyeLine[$j] - 20.0 * $k + 0.5) { $hitEye = $true }; if ($B -gt [double]$op.FaceTop[$j] -and $B - $boxH -lt [double]$op.Chin[$j]) { $hitFace = $true; $worst = [Math]::Max($worst, $B - [double]$op.FaceTop[$j]) } }
            if ($hitEye) { $atEye++ }; if ($hitFace) { $touch++ }; $cap2++
        }
        $raisedSay = $(if ($sbm.Raised) { "; B was raised to $([int]$B) px because one row did not fit under 250 px" } else { '' })
        $script:wordPlan = [pscustomobject]@{ Kind = 'over'; Setting = $setting; NoRoom = $noRoom; Items = $tested; Pan = $op; HeadFrom = $headFrom; HeadTo = $headTo; B = $B; Raised = [bool]$sbm.Raised; AtEye = $atEye; Touch = $touch; Worst = $worst; Scaled = $scaled; CapAim = $capAim; HeadAim = $headAim; HeadNeed = $headNeed; SlimPx = $slimPx; SlimNeed = $slimNeed; Lines = $cap2 }
        Write-Log ("{0}: words (low-chin words: above): this is an OVER clip: {1}; 2 or more without room, so every word lives in one slot at the top of the frame, for the whole clip" -f $clip.Name, $tellCount)
        $ftMin = ($op.FaceTop | Measure-Object -Minimum).Minimum; $ftMax = ($op.FaceTop | Measure-Object -Maximum).Maximum
        $vy = 0.0; for ($j = 1; $j -lt $nSteps; $j++) { $vy = [Math]::Max($vy, [Math]::Abs([double]$op.FaceTop[$j] - [double]$op.FaceTop[$j - 1]) / $step) }
        Write-Log ("{0}: the OVER picture is one enlargement of {1:N2} times for the whole clip (no zooming in and out); the top of his face box is aimed at {2:N0} px while captions are up and at {3:N0} px while the headline is up (the headline needs {4:N0} px of band{5}), and as seen it stands between {6:N0} and {7:N0} px; where the camera picture's edge stops the crop lowering him he stands higher. The crop slides {8:N0} px a second across at the fastest (limit {9:N0}), his face top {10:N0} px a second up and down" -f $clip.Name, [double]$op.S, $capAim, $(if ($hasHead) { $headAim } else { 0.0 }), ($headNeed * $k), $(if ($slimNeed) { " and $([int]$slimPx) px for the slim song line" } else { '' }), $ftMin, $ftMax, $op.Speed, [double]$script:PanSpeedMax, $vy)
        Write-Log ("{0}: the captions' one bottom edge B is {1:N0} px (the least of 480 and the eye line less 20 px, which is at its lowest {2:N0} px as seen while captions are up{3}); a two-row line grows upward and nothing rises above 250 px: {4} of {5} line(s) were set smaller to keep to that (the smallest at {6:N0} percent of the size){7}" -f $clip.Name, $B, ($sbm.EyeLeast - 20.0 * $k), $raisedSay, $scaled, $cap2, (100 * $minScale), $(if ($unfit) { "; $unfit line(s) did not fit even at 60 percent" } else { '' }))
        Write-Log ("{0}: caption lines whose box reaches the eye line less 20 px at any moment: {1}; lines whose box touches his face box (forehead and hair): {2}, the worst by {3:N0} px" -f $clip.Name, $atEye, $touch, $worst)
    }
    if (-not $srtRel -and -not $hookText -and -not $socialText -and -not $rx) { $b = Get-BundledFfmpeg; if ($b) { $ffmpeg = $b } }
    if (-not (Test-ClipNvenc $ffmpeg)) { $videoEnc = @(Get-ClipSoftEncoder $ffmpeg); $encode = $videoEnc + @('-c:a', 'copy', '-movflags', '+faststart') }

    # Caption text size is set in units of 1/288 of the picture height; keep it about 64 px tall.
    $u = 288.0 / $H
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $done = @(); $skipped = @()
    # Ending effect: asked for through the settings handed in, else whatever is noted with the clip.
    $ending = ''
    if ($s.PSObject.Properties['ending'] -and [string]$s.ending) { $ending = [string]$s.ending }
    else { try { $tfE = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfE) { $tE = @((Get-Content $tfE -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($tE -and $tE.ending) { $ending = [string]$tE.ending } } } catch { Add-SilentError $_ } }
    if ($PreviewDir) { $ending = '' }
    # Punch-in zooms asked for on this clip (kept in clips.json). Times are seconds into the source highlight, like the payoff.
    $zooms = @()
    if (-not $PreviewDir) { try { $tfZ = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfZ) { $tZ = @((Get-Content $tfZ -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; $zooms = @($tZ.zooms | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.at }) } } catch { Add-SilentError $_ } }
    # One zoom as a piece of the picture: Start/End on the finished clip's clock, how far in, and which part of the frame.
    function New-ZoomItem([double]$start, [double]$end, $z, [bool]$camTop) {
        $amt = [Math]::Min(2.5, [Math]::Max(1.05, [double]$z.amount)); if ([double]$z.amount -le 0) { $amt = 1.3 }
        $tg = [string]$z.target; $x = 0; $y = 0; $w = $W; $h = $H
        if ($camTop -and $tg -eq 'face') { $h = Even $th } elseif ($camTop -and $tg -ne 'all') { $y = Even $th; $h = $H - $y }
        return [pscustomobject]@{ Start = $start; End = $end; Amount = $amt; X = $x; Y = $y; W = $w; H = $h }
    }
    # Filter text that takes the stream labelled $in and zooms the chosen part smoothly in and out. Captions are added after it, so they stay still.
    function Get-ZoomGraph([string]$in, $items) {
        $g = ''; $cur = $in; $i = 0; $fz = { param([double]$v) $v.ToString('0.###', $inv) }
        foreach ($it in @($items)) {
            $a = & $fz $it.Start; $b = & $fz $it.End
            $zexp = "(1+$(& $fz ($it.Amount - 1))*min(1,max(0,(t-$a)/0.18))*min(1,max(0,($b-t)/0.22)))"
            $g += "[$cur]split[zb$i][zr$i];[zr$i]crop=$($it.W):$($it.H):$($it.X):$($it.Y),split[rb$i][rs$i];" +
                  "[rs$i]scale=w='trunc($($it.W)*$zexp/2)*2':h='trunc($($it.H)*$zexp/2)*2':eval=frame:flags=bilinear[rz$i];" +
                  "[rb$i][rz$i]overlay=x='(W-w)/2':y='(H-h)/2'[rc$i];[zb$i][rc$i]overlay=$($it.X):$($it.Y):enable='between(t,$a,$b)'"
            $i++; if ($i -lt @($items).Count) { $g += "[zo$i];"; $cur = "zo$i" }
        }
        return $g
    }
    # An exact start and end, in seconds of the found clip, when one was asked for (settings handed in, else kept with the clip).
    # They win over the automatic start (counted back from the payoff and nudged to a sentence) and the automatic end.
    $exactStart = $null; $exactEnd = $null
    $metaX = $null; if (-not $PreviewDir) { try { $tfX = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfX) { $metaX = @((Get-Content $tfX -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1 } } catch { Add-SilentError $_ } }
    # Sets $exactStart / $exactEnd for one layout: the setting handed in for this run, else what is kept for that version of the clip.
    function Set-ExactCut([string]$layoutName) {
        $script:exactStart = $null; $script:exactEnd = $null; $script:startFromMoment = $false
        if ($PreviewDir) { return }
        # a clip that is a moment opens on its first piece and ends with its last, unless a start or end was asked for by the second
        if ($script:mPieces) { $script:exactStart = [double]$script:mPieces[0].A; $script:exactEnd = [double]$script:mPieces[-1].B; $script:startFromMoment = $true }
        foreach ($pairX in @(@('clipStart', 'exactStart'), @('clipEnd', 'exactEnd'))) {
            $vX = $null; $keyX = "$($pairX[0])_$layoutName"
            if ($s.PSObject.Properties[$pairX[0]] -and $null -ne $s.($pairX[0]) -and [string]$s.($pairX[0]) -ne '') { $vX = [double]$s.($pairX[0]) }
            elseif ($metaX -and $metaX.PSObject.Properties[$keyX] -and $null -ne $metaX.$keyX) { $vX = [double]$metaX.$keyX }
            if ($null -ne $vX -and $vX -ge 0) { Set-Variable -Scope Script -Name $pairX[1] -Value $vX; if ($pairX[1] -eq 'exactStart') { $script:startFromMoment = $false } }
        }
    }
    # How a finished clip lines up with the found clip: it shows found-clip seconds s0..e, after an opening of T0 seconds.
    # Sections cut out of one version of the clip (kept in clips.json as cuts_<layout>): from / to, in seconds of the found clip.
    # A clip that is a moment (a Reactions clip, see Reaction-Moments.ps1) is made of pieces of the found clip: the
    # stretches between its pieces are cut out of every version too. Stretches that overlap are joined into one.
    function Get-ClipCuts([string]$layoutName) {
        if ($PreviewDir) { return @() }
        $own = @(); if ($metaX) { $own = @($metaX."cuts_$layoutName" | ForEach-Object { $_ } | Where-Object { $_ -and $null -ne $_.from -and [double]$_.to - [double]$_.from -ge 0.2 }) }
        $all = @(@($own) + @($script:mCuts) | Where-Object { $_ } | Sort-Object { [double]$_.from }); $out = @()
        foreach ($cx in $all) { if ($out.Count -and [double]$cx.from -le [double]$out[-1].to + 0.01) { if ([double]$cx.to -gt [double]$out[-1].to) { $out[-1].to = [double]$cx.to } } else { $out += [pscustomobject]@{ from = [double]$cx.from; to = [double]$cx.to } } }
        return @($out)
    }
    # Removes time ranges (seconds of the finished clip) from a finished clip, picture and sound together. The cuts are
    # put on whole frames, so the picture and the sound are cut at the same instants and stay in step, and the sound
    # fades out and in for a twenty-fifth of a second either side of each cut, so a join does not click.
    function Remove-ClipSections([string]$file, $ranges) {
        $rs = @($ranges | Where-Object { $_ -and $_[1] - $_[0] -ge 0.2 } | Sort-Object { [double]$_[0] }); if (-not $rs) { return $false }
        $full = Get-FullFfmpeg; if (-not $full) { $full = $ffmpeg }; $probe = Join-Path (Split-Path $full) (Get-ClipToolName 'ffprobe')
        $aud = [bool](& $probe -v error -select_streams a -show_entries stream=index -of csv=p=0 $file | Select-Object -First 1)
        $dur = 0.0; try { $dur = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        $fps = 30.0; try { $fr = [string](& $probe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 $file | Select-Object -First 1); if ($fr -match '^(\d+)/(\d+)') { if ([int]$Matches[2] -gt 0) { $fps = [int]$Matches[1] / [double][int]$Matches[2] } } } catch { Add-SilentError $_ }
        if ($dur -le 0 -or $fps -le 1) { Write-Log "FAILED cutting sections from $(Split-Path $file -Leaf): its length could not be read"; return $false }
        $keep = @(); $at = 0.0
        foreach ($rg in $rs) { $a = [Math]::Ceiling([double]$rg[0] * $fps - 1e-6) / $fps; $b = [Math]::Floor([double]$rg[1] * $fps + 1e-6) / $fps; if ($b - $a -lt 0.1) { continue }; if ($a - $at -gt 0.02) { $keep += , @($at, $a) }; $at = [Math]::Max($at, $b) }
        if ($dur - $at -gt 0.02) { $keep += , @($at, $dur + 1.0) }
        if (-not $keep) { return $false }
        $n = $keep.Count; $half = 0.5 / $fps; $fd = [double]$script:MomentRules.Fade; $f6 = { param([double]$x) $x.ToString('0.######', $inv) }
        $g = "[0:v]split=$n" + ((0..($n - 1) | ForEach-Object { "[xv$_]" }) -join '') + ';'
        if ($aud) { $g += "[0:a:0]asplit=$n" + ((0..($n - 1) | ForEach-Object { "[xa$_]" }) -join '') + ';' }
        for ($k = 0; $k -lt $n; $k++) {
            $a = [double]$keep[$k][0]; $b = [double]$keep[$k][1]; $len = [Math]::Min($b, $dur) - $a
            $g += "[xv$k]trim=start=$(& $f6 ([Math]::Max(0.0, $a - $half))):end=$(& $f6 ($b - $half)),setpts=PTS-STARTPTS[yv$k];"
            if ($aud) { $g += "[xa$k]atrim=start=$(& $f6 $a):end=$(& $f6 $b),asetpts=PTS-STARTPTS$(if ($k -gt 0) { ",afade=t=in:st=0:d=$(& $f6 $fd)" })$(if ($k -lt $n - 1 -and $len -gt 2 * $fd) { ",afade=t=out:st=$(& $f6 ($len - $fd)):d=$(& $f6 $fd)" })[ya$k];" }
        }
        $g += ((0..($n - 1) | ForEach-Object { "[yv$_]$(if ($aud) { "[ya$_]" })" }) -join '') + "concat=n=$($n):v=1:a=$(if ($aud) { 1 } else { 0 })[v]$(if ($aud) { '[a]' })"
        $mp = @('-map', '[v]'); if ($aud) { $mp += @('-map', '[a]', '-c:a', 'aac', '-b:a', '192k') }
        $tmpOut = [IO.Path]::Combine((Split-Path $file), ('~cut ' + [Guid]::NewGuid().ToString('N') + '.mp4'))
        $r = Invoke-ClipFfmpeg $full (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $file, '-filter_complex', $g) + $mp + $videoEnc + @('-movflags', '+faststart', $tmpOut)) 'Idle' $ToolsDir
        if ($r.ExitCode -eq 0 -and (Test-Path $tmpOut) -and (Get-Item $tmpOut).Length -gt 0) { Move-Item -LiteralPath $tmpOut -Destination $file -Force; Write-Log "$(Split-Path $file -Leaf): $($n - 1) section(s) cut out, each on a whole frame with a short fade of the sound either side"; return $true }
        Remove-Item $tmpOut -Force -ErrorAction SilentlyContinue; Write-Log "FAILED cutting sections from $(Split-Path $file -Leaf): exit $($r.ExitCode): $($r.Error)"; return $false
    }
    # Where a second of the finished clip ends up once ranges are removed ($null if it was inside one).
    # A span (pair of seconds before the cuts) after the cut pieces are taken out: an end inside a cut piece goes to that piece's edge;
    # $null when nothing of it is left. $fps > 0: each piece is first put on whole frames the way Remove-ClipSections takes it out (its
    # start up, its end down), so a time after it lands where the finished file has it (round 5: unrounded, a mute ended up to a frame early).
    function Convert-SpanAfterCuts($span, $ranges, [double]$fps = 0.0) {
        $a = [double]$span[0]; $b = [double]$span[1]
        if ($fps -gt 1) { $ranges = @(foreach ($rg in @($ranges)) { $ra = [Math]::Ceiling([double]$rg[0] * $fps - 1e-6) / $fps; $rb = [Math]::Floor([double]$rg[1] * $fps + 1e-6) / $fps; if ($rb - $ra -ge 0.1) { , @($ra, $rb) } }) }
        foreach ($rg in @($ranges)) { if ($a -gt $rg[0] -and $a -lt $rg[1]) { $a = [double]$rg[1] }; if ($b -gt $rg[0] -and $b -lt $rg[1]) { $b = [double]$rg[0] } }
        if ($b -le $a) { return }
        $fa = Get-TimeAfterCuts $a $ranges; $fb = Get-TimeAfterCuts $b $ranges; if ($null -eq $fa -or $null -eq $fb -or $fb -le $fa) { return }
        return , @($fa, $fb)
    }
    # The swears he says, muted in the finished file's sound (Get-SwearMuteFilter: silent for the word, 20 ms fades, no tone). Last of
    # all, after the final levelling, so nothing round them moves; the picture is copied as it is. On any failure the clip is left as it was.
    # $spans: on the clip's clock before the cut pieces ($cuts) were taken out; they are carried through them here, on whole frames.
    function Add-SwearMute([string]$file, $spans, $cuts = @()) {
        $full = Get-FullFfmpeg; if (-not $full) { $full = $ffmpeg }; $probe = Join-Path (Split-Path $full) (Get-ClipToolName 'ffprobe')
        $fps = 30.0; try { $fr = [string](& $probe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 $file | Select-Object -First 1); if ($fr -match '^(\d+)/(\d+)') { if ([int]$Matches[2] -gt 0) { $fps = [int]$Matches[1] / [double][int]$Matches[2] } } } catch { Add-SilentError $_ }
        $ps = @(@(foreach ($sp in @($spans | Where-Object { $_ })) { Convert-SpanAfterCuts $sp $cuts $fps }) | Where-Object { $_ }); $mf = Get-SwearMuteFilter $ps; if (-not $mf) { return }
        $tmpOut = [IO.Path]::Combine((Split-Path $file), ('~mute ' + [Guid]::NewGuid().ToString('N') + '.mp4'))
        $r = Invoke-ClipFfmpeg $full @('-hide_banner', '-loglevel', 'error', '-y', '-i', $file, '-map', '0:v:0', '-c:v', 'copy', '-map', '0:a:0', '-af', $mf, '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', $tmpOut) 'Idle' $ToolsDir
        if ($r.ExitCode -eq 0 -and (Test-Path $tmpOut) -and (Get-Item $tmpOut).Length -gt 0) { Move-Item -LiteralPath $tmpOut -Destination $file -Force; try { Write-Log "$(Split-Path $file -Leaf): after the mute, $((Set-ClipPeakGuard $file).Said)" } catch { Add-SilentError $_ }; Write-Log "$(Split-Path $file -Leaf): $($ps.Count) swear(s) of his starred in the captions and muted in the sound ($((@($ps | ForEach-Object { '{0:N2}-{1:N2} s' -f $_[0], $_[1] })) -join ', '), on the finished clip's clock, 20 ms fades, no tone, after the levelling)" }
        else { Remove-Item $tmpOut -Force -ErrorAction SilentlyContinue; Write-Log "FAILED muting the swears in $(Split-Path $file -Leaf): exit $($r.ExitCode): $($r.Error). The clip keeps its sound as it was." }
    }
    # The sound of a Reactions clip (round 3, Get-ClipMixGraph in Common.ps1): his voice comes up to meet the song and the song is never turned
    # down under him; the music under his talk only when this clip's record says so (off otherwise). $in: the sound to take (0:a:0 or a label),
    # $trimM: what each input is cut to first, $shiftM: how much earlier the clip's seconds fall on that graph's clock. Returns the plan (its Graph
    # is the audio part, ending in [$outL]), or $null when the sound is left as it was. What was done is said once and kept with the clip.
    $script:mixSaid = @{}
    function Get-RxMixFor($cuesM, [string]$in, [string]$trimM, [string]$outL, [double]$shiftM, [string]$layoutM) {
        if (-not $rx -or -not $rx.Song -or $PreviewDir) { return $null }
        try {
            $spansS = @(Get-SongSpansInClip $rx.Song $rx.Start $rx.Length)
            # his own words, straight from what was understood (the same ones the captions are made from), so the mix does not depend on the captions being on; the caption lines are used only when none can be read
            $cueM = @(); try { $lyM = @(); if ($rxLyrics) { $lyM = @($rxLyrics.words) }; $cueM = @(Get-CreatorWords $rx.U $rx.Start ($rx.Start + $rx.Length) $lyM $rxOverSong $(if ($rx.PSObject.Properties['MicDb']) { @($rx.MicDb) } else { @() }) | ForEach-Object { [pscustomobject]@{ Start = [double]$_.s - [double]$rx.Start; End = [double]$_.e - [double]$rx.Start } }) } catch { Add-SilentError $_ }
            if (-not $cueM) { $cueM = @($cuesM) }
            $overM = @(Get-TalkSpansBySong $cueM $spansS 'over'); $onlyM = @(Get-TalkSpansBySong $cueM $spansS 'only')
            $mic = ''; if ($rx.U.PSObject.Properties['transcript'] -and $rx.U.transcript -and [string]$rx.U.transcript.track -eq 'mic' -and (Get-AudioTrackCount $clip.FullName) -ge 2) { $mic = '0:a:1' }
            $bed = ''; $bedRange = $null; $bedFile = ''
            $opt = Get-ClipMusicUnderTalk (Get-ClipMetaEntry $clip)
            if ($opt) { $bed = $opt.Mode; if ($bed -eq 'song') { $sp1 = @($spansS | Where-Object { $_.Playing } | Select-Object -First 1); if ($sp1) { $bedRange = @([double]$sp1.A, [double]$sp1.B) } } else { $bedFile = Get-ClipSoundRel ([string]$opt.File) } }
            $m = Get-ClipMixGraph $in $mic $trimM $outL $overM $onlyM $shiftM -1.0 $bed $bedRange $bedFile
            if (-not $script:mixSaid.ContainsKey($layoutM)) {
                $script:mixSaid[$layoutM] = 1; Write-Log "$($clip.Name): sound of the $layoutM version: $($m.Said)"
                $rd = { param($sp) @($sp | ForEach-Object { [pscustomobject]@{ from = [Math]::Round([double]$_[0], 2); to = [Math]::Round([double]$_[1], 2) } }) }
                Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "sound_$layoutM" = ([pscustomobject]@{ mode = $m.Mode; liftDb = $m.LiftDb; talkOverSong = (& $rd $overM); talkWithNoSong = (& $rd $onlyM); microphoneTrack = [bool]$mic; musicUnderTalk = $(if ($opt) { $opt.Mode } else { 'off' }); limiterDbfs = -1.0; said = $m.Said }) } -OnlyIfExists
            }
            if ($m.Graph) { return $m }; return $null
        } catch { Add-SilentError $_; Write-Log "$($clip.Name): the sound of the $layoutM version could not be worked out ($($_.Exception.Message)), so it is as it was"; return $null }
    }
    # The audio of a Hook cut's body (what follows the tease): the old chain, or the mix's. $teaseB: it follows a tease (a label, and a short fade in).
    function Get-HookBodyAudio([bool]$teaseB, $cuesM, [double]$s0M, [double]$eM) {
        $f3 = { param([double]$x) $x.ToString('0.000', $inv) }
        $trimM = "atrim=start=$(& $f3 $s0M):end=$(& $f3 $eM),asetpts=PTS-STARTPTS"; if ($teaseB) { $trimM += ',afade=t=in:st=0:d=0.12' }
        $mixH = $null; if ($hasAudio) { $mixH = Get-RxMixFor $cuesM $(if ($teaseB) { 'ab' } else { '0:a:0' }) $trimM $(if ($teaseB) { 'ba' } else { 'a' }) $s0M 'hook' }
        if ($mixH) { return $mixH.Graph }
        if ($teaseB) { return "[ab]$trimM[ba]" }; return "[0:a]$trimM[a]"
    }
    # The artist on top from frame 0 (round 3, Reaction-Picture.ps1 Get-ArtCoverPlan): the plan, the picture cut for it, and what was decided said once
    # in the log and kept with the clip (artCover_<layout>). $faceFrom: where in the found clip the picture's first second comes from (where his face is looked for);
    # $outFrom: where on the graph's clock the cover starts. Returns the cover to draw, or $null (the first frame stays as it was, and the clip says why).
    $script:artCoverRec = @{}
    function Get-ArtCoverFor([double]$faceFrom, [double]$outFrom, [string]$layoutM, [bool]$canHand = $true, $cutAts = @()) {
        if (-not $rx -or -not $rx.Song -or $PreviewDir) { return $null }
        $res = $null
        try {
            $overW = [bool]($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over'); $layA = $null; if ($rxPic) { $layA = $rxPic.Layout }
            $look = Get-SongBarLook $(if ($rxBrand) { $rxBrand } else { Get-Brand })
            $pl = Get-ArtCoverPlan $layA $W $H $faceFrom $overW $canHand ([string]$rx.Song.title) ([string]$rx.Song.artist) ([string]$look.Head); $script:artCoverRec.Remove($layoutM)
            $real = Get-RealCoverImage $rx.Meta
            $note = [pscustomobject]@{ shown = $false; kind = 'none'; why = $pl.Why }
            if ($pl.Ok) {
                $pngLeaf = 'card-' + [Guid]::NewGuid().ToString('N') + '.png'; $pngRel = Get-ClipWorkRel $pngLeaf; $png = Get-ClipWorkFull $pngRel
                [void](New-FirstFrameCardPng $png $pl.Fit $look ($H / 1920.0))
                $len = [double]($pl.To - $pl.From); if ($pl.Mode -eq 'stacked') { $len = (Get-StackedOpeningEnd $outFrom $cutAts) - $outFrom }; $hf = $null; if ($null -ne $pl.Handoff) { $hf = $outFrom + [double]$pl.Handoff }
                $res = [pscustomobject]@{ Plan = $pl; Rel = $pngRel; From = $outFrom; To = ($outFrom + $len); HeadFrom = $hf; Real = $real }; $script:assFilesMore += $res.Rel
                $script:artCoverRec[$layoutM] = [pscustomobject]@{ x = [int]$pl.X; y = [int]$pl.Y; w = [int]$pl.Width; h = [int]$pl.Height; from = 0.0; to = [Math]::Round($len, 2); mode = [string]$pl.Mode; kind = 'song card'; bandPx = $(if ($pl.Mode -eq 'stacked') { [int]$pl.Band } else { $null }) }
                $note = [pscustomobject]@{ shown = $true; kind = 'song card'; mode = $pl.Mode; from = 0.0; to = [Math]::Round($len, 2); headlineLandsAt = $(if ($null -ne $pl.Handoff) { [double]$pl.Handoff } else { $null }); widthPx = $pl.Width; heightPx = $pl.Height; x = $pl.X; y = $pl.Y; roomPx = $pl.Room; faceTopPx = $pl.FaceTop; titleCapsPx = $pl.Fit.CapsPx; artistPx = $pl.Fit.ArtistPx; titleLines = @($pl.Fit.Lines).Count; bandPx = $(if ($pl.Mode -eq 'stacked') { [int]$pl.Band } else { $null })
                    why = $(if ($real) { 'a real cover image is on top' } else { 'song card on top: no real cover image yet (the picture cut from the player on screen is never used as a cover: it looks broken)' }) + $(if ($pl.Mode -eq 'under') { "; it is on from the first frame for $($script:ArtCoverHold) seconds with a 0.25 s fade, with him underneath" } elseif ($pl.Mode -eq 'stacked') { "; there was no room above his head for even 48 px capitals (his head is at the top edge), so the opening is STACKED: a band of $($pl.Band) px (30 percent of the height) holds the card and his whole picture, scaled so nothing is cut off, sits under it; it stays up $([Math]::Round($len, 1)) s, $(if ((Get-StackedOpeningEnd $outFrom $cutAts) -lt $outFrom + $script:ArtCoverHold - 0.01 -or (Get-StackedOpeningEnd $outFrom $cutAts) -gt $outFrom + $script:ArtCoverHold + 0.01) { 'to the first cut, where the change of framing hides' } else { 'for the hold line of 3 s (no cut falls 2 to 4 s in)' }), and then it is the normal framing" } else { "; it is on from the first frame, the headline comes in at $($pl.Handoff) s while the card fades out over 0.25 s, gone at $($pl.To - $pl.From) s ($(if ($pl.Mode -eq 'two') { 'across the seam between the two faces' } else { 'in the slot over his head' })), and the ordinary song card takes over" }) }
            }
            Write-Log "$($clip.Name): the first frame (the $layoutM version): $($note.why)$(if ($note.shown) { " (the title's capitals are $($pl.Fit.CapsPx) px tall, the artist's lettering $($pl.Fit.ArtistPx) px, the card $($pl.Width) x $($pl.Height) px at $($pl.X), $($pl.Y))" })"
            Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "artCover_$layoutM" = $note } -OnlyIfExists
        } catch { Add-SilentError $_; Write-Log "$($clip.Name): the song card on top could not be worked out ($($_.Exception.Message)), so the first frame is as it was"; $res = $null }
        return $res
    }    # Where the big song card on top ends (graph clock), or 0 when none will be drawn: the small song card waits until then (worked out before the layer is, from the same plan).
    function Get-ArtCardEnd([double]$faceFrom, [double]$outFrom, $cutAts = @()) {
        $script:artHideEnd = 0.0; if (-not $rx -or -not $rx.Song -or $PreviewDir) { return 0.0 }
        try {
            $overW = [bool]($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over'); $layA = $null; if ($rxPic) { $layA = $rxPic.Layout }
            $look = Get-SongBarLook $(if ($rxBrand) { $rxBrand } else { Get-Brand })
            $pl = Get-ArtCoverPlan $layA $W $H $faceFrom $overW $true ([string]$rx.Song.title) ([string]$rx.Song.artist) ([string]$look.Head)
            if ($pl.Ok -and $pl.Mode -eq 'stacked') { return [double](Get-StackedOpeningEnd $outFrom $cutAts) }
            if ($pl.Ok) { return [double]($outFrom + ($pl.To - $pl.From)) }
        } catch { Add-SilentError $_ }
        return 0.0
    }
    function Add-ArtCover([string]$graph, $artC) {
        if (-not $artC) { return $graph }
        if ($artC.Plan.Mode -eq 'stacked') { $g3 = Add-StackedOpeningToGraph $graph $artC.Rel $W $H ([int]$artC.Plan.Band) ([int]$artC.Plan.X) ([int]$artC.Plan.Y) $artC.From $artC.To; if ($g3 -eq $graph) { Write-Log "$($clip.Name): the stacked opening could not be laid on this picture (its graph has no single finished picture), so the first frame is as it was" }; return $g3 }
        $g2 = $(if ($artC.Real) { Add-RealCoverToGraph $graph $artC.Real $artC.Plan $artC.From $artC.To } else { Add-ArtCoverToGraph $graph $artC.Rel $artC.Plan.X $artC.Plan.Y $artC.From $artC.To })
        if ($g2 -eq $graph) { Write-Log "$($clip.Name): the cover could not be put on this picture (its graph has no single finished picture to lay it on), so the first frame is as it was" }
        return $g2
    }
    function Get-TimeAfterCuts([double]$t, $ranges) { $gone = 0.0; foreach ($rg in @($ranges)) { if ($t -ge $rg[1]) { $gone += $rg[1] - $rg[0] } elseif ($t -gt $rg[0]) { return $null } }; return $t - $gone }
    # $openFrom: where in the found clip the opening seconds (T0) come from, when the version opens on a tease.
    function Save-ClipMap([string]$layoutName, [double]$s0v, [double]$ev, [double]$t0v, $cutList = @(), $openFrom = $null) {
        try { Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "map_$layoutName" = ([pscustomobject]@{ s0 = [Math]::Round($s0v, 3); e = [Math]::Round($ev, 3); T0 = [Math]::Round($t0v, 3); cuts = @($cutList); open = $(if ($null -ne $openFrom -and $t0v -gt 0.01) { [Math]::Round([double]$openFrom, 3) } else { $null }) }) } } catch { Add-SilentError $_ }
    }
    # Sounds added in the clip editor (kept in clips.json): a file from tools\sounds, a moment in the source clip, and how loud.
    $sounds = @()
    if (-not $PreviewDir) { try { $tfS = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfS) { $tS = @((Get-Content $tfS -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; $sounds = @($tS.sounds | ForEach-Object { $_ } | Where-Object { $_ -and ($null -ne $_.at -or $null -ne $_.atClip) -and [string]$_.file }) } } catch { Add-SilentError $_ } }
    # Mixes sounds into a finished clip. $items: At (seconds into the finished clip), File, Volume. The picture is copied untouched.
    function Add-ClipSounds([string]$file, $items) {
        $use = @($items | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path (Get-ClipSoundsDir) ([string]$_.File))) }); if (-not $use) { return }
        $full = Get-FullFfmpeg; if (-not $full) { $full = $ffmpeg }; $probe = Join-Path (Split-Path $full) (Get-ClipToolName 'ffprobe')
        $aud = [bool](& $probe -v error -select_streams a -show_entries stream=index -of csv=p=0 $file | Select-Object -First 1)
        $len = 0.0; try { $len = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        $in = @('-i', $file); $g = if ($aud) { '[0:a:0]aresample=48000,aformat=channel_layouts=stereo[m0];' } else { "anullsrc=r=48000:cl=stereo,atrim=0:$($len.ToString('0.###', $inv))[m0];" }
        $labels = '[m0]'; $k = 0
        foreach ($it in $use) { $k++; $in += @('-i', (Join-Path (Get-ClipSoundsDir) ([string]$it.File)))
            $vol = [Math]::Min(2.0, [Math]::Max(0.05, [double]$it.Volume)); if ([double]$it.Volume -le 0) { $vol = 0.8 }
            $g += "[$($k):a:0]aresample=48000,aformat=channel_layouts=stereo,volume=$($vol.ToString('0.##', $inv)),adelay=$([int]([Math]::Max(0.0, [double]$it.At) * 1000)):all=1[s$k];"; $labels += "[s$k]" }
        $g += "$($labels)amix=inputs=$($k + 1):duration=first:normalize=0[a]"
        $tmpOut = [IO.Path]::Combine((Split-Path $file), ('~sound ' + [Guid]::NewGuid().ToString('N') + '.mp4'))
        $r = Invoke-ClipFfmpeg $full (@('-hide_banner', '-loglevel', 'error', '-y') + $in + @('-filter_complex', $g, '-map', '0:v:0', '-c:v', 'copy', '-map', '[a]', '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', $tmpOut)) 'Idle' $ToolsDir
        if ($r.ExitCode -eq 0 -and (Test-Path $tmpOut) -and (Get-Item $tmpOut).Length -gt 0) { Move-Item -LiteralPath $tmpOut -Destination $file -Force; Write-Log "$(Split-Path $file -Leaf): $($use.Count) sound(s) added" }
        else { Remove-Item $tmpOut -Force -ErrorAction SilentlyContinue; Write-Log "FAILED adding sounds to $(Split-Path $file -Leaf): exit $($r.ExitCode): $($r.Error)" }
    }
    # GTA-style ending: the last frame freezes and turns grey, a dark band and red WASTED come up, with a low hit sound.
    function Add-WastedEnding([string]$file) {
        $full = Get-FullFfmpeg; if (-not $full) { Write-Log "WASTED ending skipped for $(Split-Path $file -Leaf): it needs the full ffmpeg"; return }
        $probe = Join-Path (Split-Path $full) (Get-ClipToolName 'ffprobe')
        $len = 0.0; try { $len = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $file | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        if ($len -le 1) { return }
        $aud = [bool](& $probe -v error -select_streams a -show_entries stream=index -of csv=p=0 $file | Select-Object -First 1)
        $hold = 2.8; $f3 = { param([double]$x) $x.ToString('0.000', $inv) }
        # Your own sound: a file named wasted (mp3, wav, m4a or ogg) in tools\sounds replaces the built-in hit.
        $snd = $null; try { $snd = Get-ChildItem (Get-ClipSoundsDir) -File -ErrorAction Stop | Where-Object { $_.BaseName -eq 'wasted' -and $_.Extension -match '^\.(mp3|wav|m4a|ogg)$' } | Select-Object -First 1 } catch { Add-SilentError $_ }
        if ($snd -and $aud) { try { $sd = [double]::Parse((& $probe -v error -show_entries format=duration -of csv=p=0 $snd.FullName | Select-Object -First 1), $inv); $hold = [Math]::Min(6.0, [Math]::Max(2.8, $sd + 0.2)) } catch { Add-SilentError $_ } } else { $snd = $null }
        $assRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).ass"
        # GTA's own lettering is the Pricedown font (free from its maker, Typodermic; the licence is kept next to it). Without the file, Impact is used.
        $hasPd = Test-Path (Join-Path (Join-Path $ToolsDir 'fonts') 'Pricedown Bl.otf')
        $wFont = if ($hasPd) { 'Pricedown Black' } else { 'Impact' }; $wSize = if ($hasPd) { 0.125 } else { 0.105 }; $wSpace = if ($hasPd) { 3 } else { 6 }
        $bandH = [int]($H * 0.15); $bandY = [int](($H - $bandH) / 2)
        $ass = @('[Script Info]', 'ScriptType: v4.00+', "PlayResX: $W", "PlayResY: $H", 'ScaledBorderAndShadow: yes', '', '[V4+ Styles]',
                 'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
                 "Style: Wasted,$wFont,$([int]($H * $wSize)),&H002020D8,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,$wSpace,0,1,7,3,5,20,20,0,1",
                 'Style: Band,Arial,20,&H00000000,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1', '', '[Events]',
                 'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
                 "Dialogue: 0,$(ConvertTo-AssTime ($len + 0.25)),$(ConvertTo-AssTime ($len + $hold)),Band,,0,0,0,,{\pos(0,$bandY)\1a&H50&\fad(200,0)\p1}m 0 0 l $W 0 $W $bandH 0 $bandH{\p0}",
                 "Dialogue: 1,$(ConvertTo-AssTime ($len + 0.35)),$(ConvertTo-AssTime ($len + $hold)),Wasted,,0,0,0,,{\fad(180,0)\fscx125\fscy125\t(0,260,\fscx100\fscy100)}WASTED")
        [IO.File]::WriteAllLines((Get-ClipWorkFull $assRel), $ass, (New-Object Text.UTF8Encoding($false)))
        $tmpOut = [IO.Path]::Combine((Split-Path $file), ('~ending ' + [Guid]::NewGuid().ToString('N') + '.mp4'))
        $g = "gte(t,$(& $f3 $len))"
        $filter = "[0:v]tpad=stop_mode=clone:stop_duration=$(& $f3 $hold),hue=s=0:enable='$g',eq=contrast=1.12:brightness=-0.07:enable='$g',subtitles=f=$assRel$(if ($hasPd) { ':fontsdir=fonts' })[v]"
        $maps = @('-map', '[v]')
        if ($aud) {
            $filter += ";[0:a]aresample=48000,aformat=channel_layouts=stereo,apad=pad_dur=$(& $f3 $hold)[a0];$(if ($snd) { "[1:a]aresample=48000,aformat=channel_layouts=stereo,atrim=0:$(& $f3 $hold)" } else { "aevalsrc='0.75*sin(2*PI*(72-16*t)*t)*exp(-2.2*t)|0.75*sin(2*PI*(72-16*t)*t)*exp(-2.2*t)':d=$(& $f3 $hold):s=48000" }),adelay=$([int]($len * 1000)):all=1[hit];[a0][hit]amix=inputs=2:duration=first:normalize=0[a]"
            $maps += @('-map', '[a]', '-c:a', 'aac', '-b:a', '192k')
        }
        $r = Invoke-ClipFfmpeg $full (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $file) + $(if ($snd) { @('-i', $snd.FullName) } else { @() }) + @('-filter_complex', $filter) + $maps + $videoEnc + @('-movflags', '+faststart', $tmpOut)) 'Idle' $ToolsDir
        Remove-Item (Get-ClipWorkFull $assRel) -Force -ErrorAction SilentlyContinue
        if ($r.ExitCode -eq 0 -and (Test-Path $tmpOut) -and (Get-Item $tmpOut).Length -gt 0) { Move-Item -LiteralPath $tmpOut -Destination $file -Force; Write-Log "$(Split-Path $file -Leaf): WASTED ending added ($([Math]::Round($hold, 1)) s)" }
        else { Remove-Item $tmpOut -Force -ErrorAction SilentlyContinue; Write-Log "FAILED WASTED ending for $(Split-Path $file -Leaf): exit $($r.ExitCode): $($r.Error)" }
    }
    # Step 11: every finished version is checked before it is shown as made (Check-Clip.ps1). What the clip maker put on
    # the picture is noted first (the caption lines, the headline and how long it is up, the player bar's box), so the
    # check knows what to look for on the finished frames. A version that fails, or could not be checked, is marked
    # "needs a look" in clips.json with its reasons; it is never passed as clean. The check cannot listen.
    $script:needLook = @()
    # What the picture MOVES through, kept as KEY POINTS in clips.json (machine round 2, W-0568), so the clip can be rebuilt as a timeline whose
    # framing moves as this clip's does. Facts only: nothing here is used to make anything. Everything is on the found clip's clock (seconds).
    #   one person   the pan path the make really used (Layout.Pan: its x and y text read back into the points it was written from)
    #   two people   the follow plan's panels at its own key times and at the speaker leans: crop box, scale, where the panel sits
    #   a still      the slow push (Get-PictureShots) where it is drawn
    function Get-ExprPoints([string]$expr) {
        $pts = @(); $m = [regex]::Match($expr, '^-?[0-9.]+'); if (-not $m.Success) { return @() }
        $v = [double]::Parse($m.Value, $script:PicInv); $pts += [pscustomobject]@{ T = 0.0; V = $v }
        foreach ($mm in [regex]::Matches($expr, '([+-])([0-9.]+)\*clip\(\(TT-([0-9.]+)\)/([0-9.]+)\\,0\\,1\)')) {
            $dv = [double]::Parse($mm.Groups[2].Value, $script:PicInv); if ($mm.Groups[1].Value -eq '-') { $dv = -$dv }
            $t0 = [double]::Parse($mm.Groups[3].Value, $script:PicInv); $dt = [double]::Parse($mm.Groups[4].Value, $script:PicInv)
            $pts += [pscustomobject]@{ T = $t0; V = $v }; $v += $dv; $pts += [pscustomobject]@{ T = ($t0 + $dt); V = $v }
        }
        return @($pts)
    }
    function Get-PointsAt($pts, [double]$t) {
        $ps = @($pts); if (-not $ps.Count) { return 0.0 }; if ($t -le $ps[0].T) { return [double]$ps[0].V }
        for ($i = 1; $i -lt $ps.Count; $i++) { if ($t -le $ps[$i].T) { $a = $ps[$i - 1]; $b = $ps[$i]; if ($b.T - $a.T -lt 1e-9) { return [double]$b.V }; return [double]($a.V + ($b.V - $a.V) * ($t - $a.T) / ($b.T - $a.T)) } }
        return [double]$ps[-1].V
    }
    function Save-PictureMotion([string]$layoutName) {
        if (-not $rxPic) { return }
        $r3 = { param([double]$v) [Math]::Round($v, 3) }
        $o = [ordered]@{ layout = $layoutName; people = [int]$rxPic.Layout.People; clock = 'seconds of the found clip'; frame = [pscustomobject]@{ w = $W; h = $H }; kind = 'still'; points = @(); push = @() }
        if ($rxPic.Plan -and $rxPic.Plan.Ok) {
            $o.kind = 'two-person follow'; $pl = $rxPic.Plan; $ts = @(0.0); $last = [double]($pl.Samples[-1].T)
            foreach ($pn in @($pl.Panels)) { foreach ($pp in @($pn.ExPoints) + @($pn.EyPoints)) { $ts += [double]$pp[0] } }
            foreach ($st in @($pl.States)) { foreach ($d in 0.0, [double]$script:PicEase) { $ts += [double]$st.A + $d; $ts += [double]$st.B + $d } }
            $ts += $last
            $ts = @($ts | ForEach-Object { [Math]::Round([Math]::Max(0.0, [Math]::Min($last, $_)) * 10) / 10 } | Sort-Object -Unique)
            $pts = @()
            foreach ($t in $ts) {
                $row = @($pl.Samples | Where-Object { [Math]::Abs([double]$_.T - $t) -lt 0.05 } | Select-Object -First 1); if (-not $row.Count) { continue }; $row = $row[0]; $pp2 = @()
                for ($i = 0; $i -lt 2; $i++) { $pp2 += [pscustomobject][ordered]@{ x = (& $r3 $row."X$i"); y = (& $r3 $row."Y$i"); w = (& $r3 $row."W$i"); h = (& $r3 $row."H$i"); s = (& $r3 $row."S$i"); top = (& $r3 $row."Top$i"); vis = (& $r3 $row."Vis$i") } }
                $pts += [pscustomobject][ordered]@{ t = (& $r3 $t); panels = @($pp2) }
            }
            $o.points = @($pts)
        } elseif ($rxPic.Layout.PSObject.Properties['Pan'] -and $rxPic.Layout.Pan) {
            $o.kind = 'one-person pan'; $pan = $rxPic.Layout.Pan; $px = @(Get-ExprPoints ([string]$pan.X)); $py = @(Get-ExprPoints ([string]$pan.Y))
            $ts = @(@($px | ForEach-Object { $_.T }) + @($py | ForEach-Object { $_.T }) | Sort-Object -Unique); $pts = @()
            foreach ($t in $ts) { $pts += [pscustomobject][ordered]@{ t = (& $r3 $t); panels = @([pscustomobject][ordered]@{ x = (& $r3 (Get-PointsAt $px $t)); y = (& $r3 (Get-PointsAt $py $t)); w = [int]$pan.Cw; h = [int]$pan.Ch; s = (& $r3 ([double]$pan.S)); top = 0; vis = [int]$H }) } }
            $o.points = @($pts)
        } elseif ($rxPic.Shots) {
            $o.kind = 'still push'; $o.push = @(foreach ($sp in @($rxPic.Shots)) { , @(@($sp | ForEach-Object { [pscustomobject][ordered]@{ a = (& $r3 [double]$_.A); b = (& $r3 [double]$_.B); z0 = [Math]::Round([double]$_.Z0, 4); z1 = [Math]::Round([double]$_.Z1, 4) } })) })
        }
        Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "motion_$layoutName" = ([pscustomobject]$o) }
    }
    function Invoke-FinishedCheck([string]$file, [string]$layoutName, $capList, [double]$headSeconds, $layer) {
        try {
            $drawn = [pscustomobject][ordered]@{
                captions = @($capList | Where-Object { $_ -and ([string]$_.Text).Trim() } | ForEach-Object { [pscustomobject]@{ s = [Math]::Round([double]$_.Start, 2); e = [Math]::Round([double]$_.End, 2); text = [string]$_.Text; place = $(if ($_.PSObject.Properties['Place'] -and [string]$_.Place) { [string]$_.Place } else { 'under' }) } })
                wordsKind = $(if ($script:wordPlan) { [string]$script:wordPlan.Kind } else { $null })
                slotBottom = $(if ($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over') { [int][Math]::Round([double]$script:wordPlan.B) } else { $null })
                noRoom = $(if ($script:wordPlan) { [int]$script:wordPlan.NoRoom } else { $null })
                captionsAtEyeLine = $(if ($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over') { [int]$script:wordPlan.AtEye } else { $null })
                captionsTouchingFace = $(if ($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over') { [int]$script:wordPlan.Touch } else { $null })
                captionsFrom = $(if ($hasOwn) { 'lines typed in the editor' } elseif ($rx) { 'your own words, from what was understood of the recording' } elseif ($srtRel) { 'everything heard in the clip' } else { 'none' })
                headline = $(if ($hookText -and $headSeconds -gt 0) { [pscustomobject]@{ text = [string]$hookText; seconds = [Math]::Round($headSeconds, 2); capPx = $(if ($layer -and $layer.PSObject.Properties['HeadCapPx']) { $layer.HeadCapPx } else { $null }); place = $(if ($layer -and $layer.PSObject.Properties['HeadPlace']) { [string]$layer.HeadPlace } else { 'under' }); songLine = $(if ($layer -and $layer.PSObject.Properties['Slim'] -and $layer.Slim) { [string]$layer.Slim.Text } else { '' }) } } else { $null })
                bar = $(if ($layer -and $layer.Bar) { [pscustomobject]@{ x = [int]$layer.Bar.Box.X; y = [int]$layer.Bar.Box.Y; w = [int]$layer.Bar.Box.W; h = [int]$layer.Bar.Box.H; title = [string]$rx.Song.title; artist = [string]$rx.Song.artist; clock = 'version'; from = [Math]::Round([double]$layer.Bar.HideUntil, 2); gone = @($layer.Bar.CardGone | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ a = [Math]::Round([double]$_[0], 2); b = [Math]::Round([double]$_[1], 2) } }) } } else { $null })
                artCover = $(if ($script:artCoverRec.ContainsKey($layoutName)) { $script:artCoverRec[$layoutName] } else { $null }); ending = [string]$ending; faces = [bool]($job.Faces -and $rxPic); people = $(if ($rxPic) { [int]$rxPic.Layout.People } else { 0 }) }
            Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "drawn_$layoutName" = $drawn }
            if ($job.Faces -and $rxPic) { try { Save-PictureMotion $layoutName } catch { Add-SilentError $_ } }
            $res = Test-FinishedClip $file
            if ($res) { Write-Log "$(Split-Path $file -Leaf): CHECK: $($res.said)"; if ([string]$res.result -ne 'passed') { $script:needLook += $layoutName } }
            elseif ($verN -gt 0) { Write-Log "$(Split-Path $file -Leaf): the check does not read the name of a new version yet, so this clip is NOT passed as clean"; $script:needLook += $layoutName }
        } catch { Write-Log "$(Split-Path $file -Leaf): the check could not be run ($($_.Exception.Message)), so this clip is NOT passed as clean"; $script:needLook += $layoutName
            try { Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ "check_$layoutName" = ([pscustomobject]@{ result = 'needs a look'; said = "The check could not be run ($($_.Exception.Message)). Nobody has listened to this clip."; reasons = @('the check itself failed to run'); checks = @(); listened = $false }) } -OnlyIfExists } catch { Add-SilentError $_ } }
        # the record of stages (Stages.ps1): this version's sound level before and after, then where the clip is now and its history
        try { Save-ClipStageNotes (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName $layoutName } catch { Add-SilentError $_ }
    }
    $jobAt = 0
    foreach ($job in $jobs) {
        $jobAt++; Stop-ClipMakeIfAsked
        Set-ClipJobFile 'making' ([int](100 * ($jobAt - 1) / [Math]::Max(1, @($jobs).Count))) "Making $(Get-ClipLayoutWords ([string]$job.Name)) ($jobAt of $(@($jobs).Count)) from $($clip.Name)."
        Set-ExactCut ([string]$job.Name); $exactStart = $script:exactStart; $exactEnd = $script:exactEnd
        $out = Join-Path $outDir ("{0} {1} {2}.mp4" -f $clip.BaseName, $job.Name, $tag)
        if ($verN -gt 0) { $out = Join-Path $outDir ((Get-ClipVersionName $outDir ("{0} {1} {2}" -f $clip.BaseName, $job.Name, $tag) $verN) + '.mp4') }      # a new version: the name the files below are all made from (the check pictures, the side files) carries it
        $filter = $job.Filter
        if ($job.Complex) {
            # ----- Hook cut: hook > bridge > re-hook > payoff > resolution -----
            # What the words mean here, in Clip Review and in the brief given to Claude:
            #   hook       - the first 1 to 3 seconds: the reason to keep watching. It raises a question and never shows the outcome.
            #   bridge     - the build-up between hook and payoff: only what is needed to understand what is about to happen.
            #   re-hook    - a line just before the payoff, for a viewer who is about to leave: something is coming.
            #   payoff     - the event that answers the hook. It comes late; nothing important happens after it.
            #   resolution - the few seconds of reaction or aftermath after the payoff. Then the clip ends.
            # Rules: the payoff is never shown early, it lands in the last part of the clip, and the clip ends within
            # a few seconds of it. No hook line or no room to build up to the payoff means it is not a clip.
            $p = [double]$PeakOffset
            $clipDur = 0.0
            try { $clipDur = [double]::Parse((& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
            $hasAudio = [bool](& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -select_streams a:0 -show_entries stream=index -of csv=p=0 $clip.FullName)
            $isMix = [bool]$job.Mix; $useHook = (-not $isMix) -or [bool]$s.mixHook
            $mixMeta = $null
            if ($isMix) { try { $tfM = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfM) { $mixMeta = @((Get-Content $tfM -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1 } } catch { Add-SilentError $_ } }
            if ($useHook -and $isMix -and (-not $hookText -or $p -lt 8 -or $clipDur -lt 12 -or $p -gt $clipDur - 2.5)) { $useHook = $false; Write-Log "$($clip.Name): the Hook structure does not fit this clip (no headline, or the payoff is too early or too late), so the mix shows the whole clip" }
            $why = $null
            if (-not $useHook) { $why = $null }
            elseif (-not $hookText) { $why = 'no hook line (no title was written for it and no headline text was typed; one is never made from what was heard)' }
            elseif ($p -lt 8) { $why = "the payoff is only $([int]$p) seconds into the clip, which leaves no room to build up to it. The viewer has to be hooked first and wait for it" }
            elseif ($clipDur -lt 12 -or $p -gt $clipDur - 2.5) { $why = 'the payoff is too close to the end to show any resolution' }
            if ($why) { Write-Log "$($clip.Name): NOT A CLIP for the Hook cut - $why"; $skipped += $job.Name; continue }

            # Hook picture: the two seconds leading up to the payoff, cut off a second before it lands, so it teases
            # without giving the outcome away. With "hookTease": false in settings.json the clip opens on the bridge instead.
            $tease = $useHook -and -not ($s.PSObject.Properties['hookTease'] -and $s.hookTease -eq $false)
            $co1 = $p - 1.0; $co0 = [Math]::Max(0.0, $co1 - 2.2); $T0 = if ($tease) { $co1 - $co0 } else { 0.0 }
            # A Reactions clip shows what is reacted to FIRST: the verdict comes after the song part. The seconds before the
            # payoff of such a clip are the people talking over the song's last bars, which is the verdict. So its tease is
            # a stretch where the song plays and nobody talks (the faces while the song plays: Find-SongOnlyStretch), and
            # when there is no such stretch the version has no tease and opens on the song part itself.
            if ($tease -and $rx) {
                $lyW = @(); if ($rxLyrics) { $lyW = @($rxLyrics.words) }
                $so = $null; try { $so = Find-SongOnlyStretch $rx.U $rx.Song ([double]$rx.Start) ([double]$rx.Start + [Math]::Min($clipDur, $p)) 2.2 $lyW } catch { Add-SilentError $_ }
                if ($so -and $null -ne $so.Start) { $co0 = [Math]::Max(0.0, [double]$so.Start - [double]$rx.Start); $co1 = $co0 + 2.2; $T0 = $co1 - $co0; Write-Log "$($clip.Name): the Hook cut opens on the song, not on talk about it: $($so.Said)" }
                else { $tease = $false; $T0 = 0.0; Write-Log "$($clip.Name): the Hook cut has no tease: $(if ($so) { $so.Said } else { 'a stretch of the song with nobody talking could not be looked for' }). A reaction clip never opens on talk about a song not yet heard, so it opens on the song part." }
            }
            # Bridge: start where a thought starts, about 14 seconds before the payoff.
            # "Ask for changes" can set how long the build-up and the resolution are (bridgeSeconds, resolutionSeconds).
            $B = 14.0; if ($s.bridgeSeconds) { $B = [Math]::Min(45.0, [Math]::Max(5.0, [double]$s.bridgeSeconds)) }
            $R = 6.0; if ($s.resolutionSeconds) { $R = [Math]::Min(15.0, [Math]::Max(2.5, [double]$s.resolutionSeconds)) }
            $s0 = [Math]::Max(0.0, $p - $B)
            $starts = @()
            for ($i = 0; $i -lt $cues.Count; $i++) {
                $c = $cues[$i]
                if ($c.Start -lt $p - $B - 6 -or $c.Start -gt [Math]::Min($p - 4, $p - $B + 6)) { continue }
                if ($i -eq 0 -or $cues[$i - 1].Text -match '[.!?]["'']?$' -or ($c.Start - $cues[$i - 1].End) -ge 0.6) { $starts += [double]$c.Start }
            }
            if ($starts) { $s0 = [Math]::Max(0.0, ($starts | Sort-Object { [Math]::Abs($_ - ($p - $B)) } | Select-Object -First 1) - 0.25) }
            if ($null -ne $exactStart) { $s0 = [Math]::Max(0.0, [Math]::Min($exactStart, $p - 2)) }          # asked for by the second: no nudging
            # The Hook cut's first frame gets the same face check as the faces picture (Get-OpeningShift): when the very first
            # frame hides a face and a frame within the next second does not, the cut opens there. The frame checked is the
            # one the cut really opens on: the start of the tease, or of the build-up when there is no tease.
            if ($rxPic) {
                try {
                    $fromH = $(if ($tease) { $co0 } else { $s0 }); $openH = Get-OpeningShift $clip.FullName $rxPic.Seats $fromH
                    Write-Log "$($clip.Name): the Hook cut's first frame: $($openH.Said)"
                    if ($openH.Shift -gt 0) {
                        if ($tease) { if (($co1 - ($co0 + $openH.Shift)) -ge 1.0) { $co0 += [double]$openH.Shift; $T0 = $co1 - $co0 } }
                        elseif ($null -eq $exactStart -or $script:startFromMoment) { $s0 = [Math]::Min($s0 + [double]$openH.Shift, [Math]::Max($s0, $p - 2)) }
                    }
                } catch { Write-Log "$($clip.Name): the Hook cut's first frame could not be checked for faces ($($_.Exception.Message))" }
            }
            $payA = [Math]::Max($s0 + 2, $p - 1.5); $payB = [Math]::Min($clipDur, $p + 3.5)                  # the payoff is shown full screen
            # Resolution: a few seconds of reaction, ending when a sentence ends if one does. Then the clip stops.
            $e = [Math]::Min($clipDur, $p + $R)
            $endCue = $cues | Where-Object { $_.End -ge [Math]::Max($p + 2.5, $p + $R - 3) -and $_.End -le $p + $R + 1 -and $_.Text -match '[.!?]["'']?$' } | Select-Object -First 1
            if ($endCue) { $e = [Math]::Min($clipDur, [double]$endCue.End + 0.3) }
            # The payoff has to land in the last part of the clip (at least 60% of the way through).
            $maxEnd = $s0 + ($T0 + $p - $s0) / 0.6 - $T0
            if ($e -gt $maxEnd) { $e = [Math]::Max($p + 2.5, $maxEnd) }
            if ($null -ne $exactEnd) { $e = [Math]::Max($p + 1, [Math]::Min($clipDur, $exactEnd)) }
            if (-not $useHook) { $s0 = $(if ($null -ne $exactStart) { [Math]::Min($exactStart, [Math]::Max(0.0, $clipDur - 3)) } else { 0.0 }); $e = $(if ($null -ne $exactEnd) { [Math]::Max($s0 + 3, [Math]::Min($clipDur, $exactEnd)) } else { $clipDur }); $payA = [Math]::Max(0.0, $p - 1.5); $payB = [Math]::Min($clipDur, $p + 3.5) }      # the whole clip, start to end
            $f = { param([double]$x) $x.ToString('0.000', $inv) }

            # One person: UNDER or OVER, decided once for the whole clip (the cues get Place, BottomY and FsOver)
            if ($rxPic) { $hsW = $(if ($tease) { $T0 } else { 3.2 }); $hFr = $(if ($tease) { $co0 } else { $s0 }); Set-OneWordsPicture @($cues | Where-Object { $_.End -gt $s0 + 0.1 -and $_.Start -lt $e - 0.1 }) $hFr ($hFr + $hsW) ([bool]$hookText) (-not $tease) $e }
            # Captions move with the bridge; the headline is the hook; the re-hook ends just before the payoff.
            $shifted = @(foreach ($c in $cues) { if ($c.End -gt $s0 + 0.1 -and $c.Start -lt $e - 0.1) { [pscustomobject]@{ Start = [Math]::Max($c.Start, $s0) - $s0 + $T0; End = [Math]::Min($c.End, $e) - $s0 + $T0; Text = $c.Text; Tint = $(if ($c.PSObject.Properties['Tint']) { $c.Tint }); Lit = $(if ($c.PSObject.Properties['Lit']) { $c.Lit }); Place = $(if ($c.PSObject.Properties['Place']) { $c.Place }); BottomY = $(if ($c.PSObject.Properties['BottomY']) { $c.BottomY }); FsOver = $(if ($c.PSObject.Properties['FsOver']) { $c.FsOver })
                                                                                                                              Words = $(if ($c.PSObject.Properties['Words'] -and $c.Words -and $c.Start -ge $s0 -and $c.End -le $e) { @($c.Words | ForEach-Object { [pscustomobject]@{ S = $_.S - $s0 + $T0; E = $_.E - $s0 + $T0; W = $_.W } }) } else { $null }) } } })
            $extra = @()
            # Re-hook: only a line written for this clip is shown. The stock 'Wait for it...' on every clip reads as filler, so it is left off.
            $rehook = ([string]$s.rehookText).Trim()
            try { $tfR = Join-Path $clip.DirectoryName 'clips.json'; if (Test-Path $tfR) { $tR = @((Get-Content $tfR -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($tR -and ([string]$tR.rehook).Trim()) { $rehook = ([string]$tR.rehook).Trim() } } } catch { Add-SilentError $_ }
            if ($rehook -match '^\s*wait for it[\s.!]*$') { $rehook = '' }
            $rs = [Math]::Max($s0 + 2.2, $p - 4.6); $re = $p - 1.2
            if ($rehook -and $useHook -and $re - $rs -ge 1.2) { $extra += [pscustomobject]@{ Start = $rs - $s0 + $T0; End = $re - $s0 + $T0; Text = $rehook; Align = 2; MarginV = $(if ($rxPic) { $rxSlotMargin } elseif ($cut) { [int]($H * 0.62) } else { [int]($H - $th + 28) }); Style = 'ReHook' } }
            $sc = Get-SocialCue ($T0 + $e - $s0); if ($sc) { $extra += $sc }
            $hookSeconds = if ($tease) { $T0 } else { 3.2 }
            $hookAlign = if ($tease -or -not $camOk -or $cut) { 8 } else { 2 }; $hookMargin = if ($tease -or -not $camOk -or $cut) { [int]$job.HookMargin } else { [int]($H - $th + 28) }
            if ($rxPic) { $hookAlign = 2; $hookMargin = $rxSlotMargin; if ($hookText) { $shifted = @(Get-CuesClearOfCover $shifted 0 $hookSeconds) } }      # the headline goes between the faces, and the words wait for it
            $assRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).ass"; $assFiles += $assRel
            $script:artHideEnd = Get-ArtCardEnd $(if ($tease) { $co0 } else { $s0 }) 0.0 @($script:mCuts | ForEach-Object { $T0 + [double]$_.from - $s0 })
            $rxL = Get-RxLayer (@($(if ($tease) { @{ Out = 0.0; Src = $co0; Len = $T0 } })) + @(@{ Out = $T0; Src = $s0; Len = ($e - $s0) })) 2 ([int]$job.Margin) ([bool]$rxPic) $shifted $(if ($hookText) { , @(0.0, [double]$hookSeconds) }); $rxA = $rxL.Args
            $coverJ = Get-CoverFor $rxL.Slot; Add-Member -InputObject $rxL -NotePropertyName HeadCapPx -NotePropertyValue $(if ($coverJ -and $coverJ -is [hashtable] -and $coverJ.ContainsKey('CapPx')) { [int]$coverJ.CapPx } else { $null }) -Force
            New-AssFile -OutPath (Get-ClipWorkFull $assRel) -Cues $shifted -Style ([string]$s.captionStyle) -W $W -H $H -Align 2 -MarginV ([int]$rxL.MarginV) -Hook $(if ($coverJ) { $null } else { $hookText }) -HookAlign $hookAlign -HookMarginV $hookMargin -HookSeconds $hookSeconds -Extra $extra @rxA

            $full = "crop=$($hfw):$($hfh),scale=$($W):$($H):flags=lanczos,setsar=1"
            $body = "trim=start=$(& $f $s0):end=$(& $f $e),setpts=PTS-STARTPTS"
            $maps = @('-map', '[v]')
            # Which layouts this cut uses and when. The Hook cut: camera on top, full screen around the payoff.
            # A Story mix: the layouts ticked for it, switched by the shot list (times in seconds into the source clip).
            $palette = if ($isMix) { @($s.mixLayouts | ForEach-Object { [string]$_ }) } else { @('gameplay', 'fill') }
            if (-not $camOk -and -not $rxPic) { $palette = @($palette | Where-Object { $_ -ne 'gameplay' }) }
            # A Reactions clip is the faces all the way through: the other layouts would show the music app. Each close-up keeps
            # its own shots (the slow push, the punch-in on whoever talks), moved onto this cut's clock.
            if ($rxPic) { $palette = @('gameplay'); $script:rxChainZooms = @(); if ($rxPic.Shots) { $script:rxChainZooms = @($rxPic.Shots | ForEach-Object { Get-ZoomExpression $_ $s0 $s0 $e }) }; $script:rxChainFollow = $(if ($rxPic.Plan) { @{ Plan = $rxPic.Plan; Shift = [double]$s0 } } elseif ($rxPic.Layout.PSObject.Properties['Pan'] -and $rxPic.Layout.Pan) { @{ Plan = $null; Shift = [double]$s0 } } else { $null }) }
            $order = @('gameplay', 'fill', 'fit' | Where-Object { $palette -contains $_ }); if (-not $order) { $order = @('fill') }
            $baseL = $order[0]; $wins = @{}; foreach ($l in $order) { $wins[$l] = @() }
            $shotList = @(); if ($isMix -and $mixMeta) { $shotList = @($(if ($job.Name -eq 'alt') { $mixMeta.altShots } else { $mixMeta.shots }) | ForEach-Object { $_ } | Where-Object { $_ -and $order -contains [string]$_.layout -and [double]$_.to -gt [double]$_.from }) }
            if ($shotList) { foreach ($shot in $shotList) { $wa = [Math]::Max($s0, [double]$shot.from); $wb = [Math]::Min($e, [double]$shot.to); if ($wb - $wa -ge 0.3 -and [string]$shot.layout -ne $baseL) { $wins[[string]$shot.layout] += , @($wa, $wb) } } }
            elseif ($baseL -eq 'gameplay' -and $order -contains 'fill') { $wins['fill'] += , @($payA, $payB) }
            $layers = @($baseL) + @($order | Where-Object { $_ -ne $baseL -and $wins[$_].Count })
            function Get-LayoutAt([double]$t) { for ($q = $layers.Count - 1; $q -ge 1; $q--) { foreach ($w in $wins[$layers[$q]]) { if ($t -ge $w[0] -and $t -lt $w[1]) { return $layers[$q] } } }; return $baseL }
            $mr = switch ([string]$s.fitCrop) { '4:3' { 4 / 3 } '1:1' { 1.0 } default { $sw / $sh } }; $mfw = Even ([Math]::Min($sw, $sh * $mr)); $mbw = Even ($W / 4); $mbh = Even ($H / 4)
            $filter = "[0:v]split=$($layers.Count + $(if ($tease) { 1 } else { 0 }))$(if ($tease) { '[vo]' })$((0..($layers.Count - 1) | ForEach-Object { "[vb$_]" }) -join '');"
            if ($tease -and $rxPic) { $filter += "[vo]trim=start=$(& $f $co0):end=$(& $f $co1),setpts=PTS-STARTPTS[vot];" + (Get-FacesChain 'vot' 'op' $rxPic.Layout $W $H @() $(if ($rxPic.Plan) { @{ Plan = $rxPic.Plan; Shift = [double]$co0 } } elseif ($rxPic.Layout.PSObject.Properties['Pan'] -and $rxPic.Layout.Pan) { @{ Plan = $null; Shift = [double]$co0 } } else { $null })) + '[open];' }
            elseif ($tease) { $filter += "[vo]trim=start=$(& $f $co0):end=$(& $f $co1),setpts=PTS-STARTPTS,$full[open];" }
            for ($k = 0; $k -lt $layers.Count; $k++) {
                switch ($layers[$k]) {
                    'gameplay' { $filter += "[vb$k]$body[b$k];$(Get-CamTopChain "b$k" "m$k")[lay$k];" }
                    'fit'      { $filter += "[vb$k]$body,split[fa$k][fb$k];[fa$k]scale=$($mbw):$($mbh):force_original_aspect_ratio=increase,crop=$($mbw):$($mbh),gblur=sigma=8,scale=$($W):$($H):flags=bilinear[fg$k];[fb$k]crop=$($mfw):$($sh),scale=$($W):$($H):force_original_aspect_ratio=decrease:flags=lanczos[ff$k];[fg$k][ff$k]overlay=(W-w)/2:(H-h)/2,setsar=1[lay$k];" }
                    default    { $filter += "[vb$k]$body,$full[lay$k];" }
                }
            }
            $comp = '[lay0]'
            if ($layers.Count -eq 1) { $filter += '[lay0]null' }
            for ($k = 1; $k -lt $layers.Count; $k++) {
                $en = ($wins[$layers[$k]] | ForEach-Object { "between(t,$(& $f ($_[0] - $s0)),$(& $f ($_[1] - $s0)))" }) -join '+'
                $filter += "$comp[lay$k]overlay=enable='$en'"
                if ($k -lt $layers.Count - 1) { $filter += "[cmp$k];"; $comp = "[cmp$k]" }
            }
            if ($tease) {
                $filter += ",fade=t=in:st=0:d=0.25:color=white[body];[open][body]concat=n=2:v=1:a=0,subtitles=f=$assRel[v]"
                if ($hasAudio) {
                    $filter += ";[0:a]asplit[ao][ab];[ao]atrim=start=$(& $f $co0):end=$(& $f $co1),asetpts=PTS-STARTPTS,afade=t=out:st=$(& $f ($T0 - 0.15)):d=0.15[oa];" +
                               ((Get-HookBodyAudio $true $cues $s0 $e) + ";[oa][ba]concat=n=2:v=0:a=1[a]")
                }
            } else {
                $filter += ",subtitles=f=$assRel[v]"
                if ($hasAudio) { $filter += ";" + (Get-HookBodyAudio $false $cues $s0 $e) }
            }
            # a swear he says is starred in the captions and silent in the sound for that word only (his word of 11-25, W-0471;
            # Caption-Styles.ps1). The spans are taken here, on this graph's clock; the sound is muted LAST, on the finished file after its
            # final levelling (Add-SwearMute), because the -14 LUFS levelling reacts to silent spots and moved the sound round them by up
            # to 1.6 dB (round 5, measured)
            $muteSpans = @(); if ($hasAudio) { try { $muteSpans = @(Get-SwearSpans $shifted) } catch { Add-SilentError $_; $muteSpans = @() } }
            $zi = @(foreach ($z in $zooms) {
                $za = [double]$z.at; if ($za -lt $s0 -or $za -ge $e - 0.3) { continue }
                $zs = $T0 + $za - $s0; $ze = [Math]::Min($T0 + $e - $s0, $zs + [Math]::Min(8.0, [Math]::Max(0.4, [double]$z.seconds)))
                New-ZoomItem $zs $ze $z ((Get-LayoutAt $za) -eq 'gameplay' -and -not $rxPic)
            })
            if ($zi) { $filter = $filter.Replace(",subtitles=f=$assRel[v]", "[zin];" + (Get-ZoomGraph 'zin' $zi) + ",subtitles=f=$assRel[v]"); Write-Log "$($clip.Name): $($zi.Count) zoom(s) in the Hook cut" }
            $camArgs = @()
            if ($cut -and -not $rxPic -and $layers -contains 'gameplay') {
                $marksC = @($s0) + @($layers | Select-Object -Skip 1 | ForEach-Object { $wins[$_] | ForEach-Object { $_[0]; $_[1] } }) + @($e) | Where-Object { $_ -ge $s0 -and $_ -le $e } | Sort-Object -Unique
                $on = @(); for ($q = 0; $q -lt $marksC.Count - 1; $q++) { if ($marksC[$q + 1] - $marksC[$q] -gt 0.05 -and (Get-LayoutAt (($marksC[$q] + $marksC[$q + 1]) / 2)) -eq 'gameplay') { $on += "between(t,$(& $f ($T0 + $marksC[$q] - $s0)),$(& $f ($T0 + $marksC[$q + 1] - $s0)))" } }
                if ($on) {
                    $co = Get-CamCutout '1:v' @(, @($s0, $e)) $cut.Key $W $H $cut.Place $cut.Size $T0 $cut.Crop
                    $filter = $filter.Replace(",subtitles=f=$assRel[v]", "[ccin];$($co.Chain);[ccin][camk]overlay=x=$($co.X):y=$($co.Y):eof_action=pass:enable='$($on -join '+')',subtitles=f=$assRel[v]")
                    $camArgs = @('-ss', (& $f ([Math]::Max(0.0, $cut.At))), '-t', (& $f ($clipDur + 1)), '-i', $cut.File)
                }
            }
            if ($hasAudio) { $maps += @('-map', '[a]', '-c:a', 'aac', '-b:a', '192k') }
            if ($rxL.Bar) { $filter = $filter.Replace(",subtitles=f=$assRel[v]", "$(Get-SongBarBlend $rxL.Bar),subtitles=f=$assRel[v]") }      # the picture behind the player bar is softened, so the bar reads as glass
            if ($rxL.Bar -and $rxL.Bar.ArtRel) { $filter = $filter.Replace(",subtitles=f=$assRel[v]", ",subtitles=f=$assRel$(Get-SongBarArt $rxL.Bar)[v]") }      # the song's real cover on the bar's tile
            $artC = Get-ArtCoverFor $(if ($tease) { $co0 } else { $s0 }) 0.0 'hook' ((-not $hookText -or [bool]$coverJ)) @($script:mCuts | ForEach-Object { $T0 + [double]$_.from - $s0 }); $hOff = 0.0; if ($artC -and $artC.HeadFrom -and $coverJ) { $hOff = [double]$artC.HeadFrom }
            $fNoCover = $filter; if ($coverJ) { $filter = Add-HookCoverToGraph $filter $coverJ.Rel $coverJ.Height $H $hOff $(if ($hOff -gt 0) { [Math]::Max($hookSeconds, $hOff + 1.45) } else { $hookSeconds }) $hookAlign $(if ($hookAlign -eq 8) { Get-HookCoverMargin $H $brand } else { $hookMargin }) -OnFirstFrame:([bool]$brand.firstFrame) -MaxH $(if ($rxL.Slot) { [int]($rxL.Slot.Bottom - $rxL.Slot.Top) } else { 0 }) }; $filter = Add-SlimAfterCover $fNoCover $filter $rxL $assRel
        $filter = Add-Brighten $filter
            $filter = Add-ArtCover $filter $artC
            # rendered to a side file: the finished clip is only replaced once the new one is known to be good (Complete-ClipRender in Common.ps1)
            $outTmp = Get-RenderTempPath $out
            $ffArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName) + $camArgs + @('-filter_complex', $filter) + $maps + $videoEnc + @('-movflags', '+faststart', $outTmp)
            $sw2 = [Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-ClipFfmpeg $ffmpeg $ffArgs 'Idle' $ToolsDir
            if (Test-ClipStop) { Remove-Item -LiteralPath $outTmp -Force -ErrorAction SilentlyContinue; Stop-ClipMakeIfAsked }
            # sound to -14 LUFS (Set-ClipLoudness in Common.ps1): done on the side file, so the clip that takes the finished clip's place is already levelled
            if ($r.ExitCode -eq 0) { Write-Log "$(Split-Path $out -Leaf): $((Set-StageLevel $outTmp (Set-ClipLoudness $outTmp)).Said)" }
            if (Complete-ClipRender $outTmp $out $r.ExitCode) {
                $done += $job.Name
                # sections cut out of this version: only what lies inside the part shown, and never so much that under 3 seconds are left
                $cutSrc = @(); $cutFin = @(); $left = $e - $s0
                foreach ($cc in (Get-ClipCuts $job.Name)) { $ca = [Math]::Max($s0, [double]$cc.from); $cb = [Math]::Min($e, [double]$cc.to); if ($cb - $ca -ge 0.2 -and $left - ($cb - $ca) -ge 3) { $left -= ($cb - $ca); $cutSrc += [pscustomobject]@{ from = [Math]::Round($ca, 3); to = [Math]::Round($cb, 3) }; $cutFin += , @(($T0 + $ca - $s0), ($T0 + $cb - $s0)) } }
                if ($cutFin -and -not (Remove-ClipSections $out $cutFin)) { $cutSrc = @(); $cutFin = @() }
                Save-ClipMap $job.Name $s0 $e $T0 $cutSrc $(if ($tease) { $co0 } else { $null })
                # a sound is pinned to a moment in the found clip ("at"), or, in the opening tease, to a second of the finished clip ("atClip")
                if ($sounds) { Add-ClipSounds $out @($sounds | ForEach-Object { if ($null -ne $_.atClip) { [pscustomobject]@{ At = [double]$_.atClip; File = [string]$_.file; Volume = [double]$_.volume } } elseif ([double]$_.at -ge $s0 -and [double]$_.at -lt $e - 0.1) { $ta = Get-TimeAfterCuts ($T0 + [double]$_.at - $s0) $cutFin; if ($null -ne $ta) { [pscustomobject]@{ At = $ta; File = [string]$_.file; Volume = [double]$_.volume } } } }) }
                if ($ending -eq 'wasted') { Add-WastedEnding $out }
                # sections cut out, sounds added or an ending change how loud the clip is, so it is levelled once more
                if ($cutFin -or $sounds -or $ending -eq 'wasted') { Write-Log "$(Split-Path $out -Leaf), after the changes above: $((Set-StageLevel $out (Set-ClipLoudness $out)).Said)" }
                if ($muteSpans.Count) { try { Add-SwearMute $out $muteSpans $cutFin } catch { Add-SilentError $_; Write-Log "FAILED muting the swears in $(Split-Path $out -Leaf): $($_.Exception.Message). The clip keeps its sound as it was." } }
                $total = $T0 + $e - $s0; $payAt = $T0 + $p - $s0
                # what was cut out is not part of the clip's length, and moves anything after it earlier
                foreach ($cf in @($cutFin)) { $total -= ($cf[1] - $cf[0]) }; $payCut = Get-TimeAfterCuts $payAt $cutFin; if ($null -ne $payCut) { $payAt = $payCut }
                Invoke-FinishedCheck $out ([string]$job.Name) @($cues | Where-Object { $_.End -gt $s0 -and $_.Start -lt $e }) $(if ($hookText) { [double]$hookSeconds } else { 0.0 }) $rxL
                Save-RecordBuild $out ([string]$job.Name)
                if ($isMix) {
                    $names = @{ gameplay = 'camera on top'; fill = 'full screen'; fit = 'whole picture' }; $marks = @($s0) + @($layers | Select-Object -Skip 1 | ForEach-Object { $wins[$_] | ForEach-Object { $_[0]; $_[1] } }) + @($e) | Sort-Object -Unique
                    $parts = @(); for ($q = 0; $q -lt $marks.Count - 1; $q++) { $la = Get-LayoutAt (($marks[$q] + $marks[$q + 1]) / 2); $ta = $T0 + $marks[$q] - $s0; if ($parts -and $parts[-1].L -eq $la) { continue }; $parts += [pscustomobject]@{ L = $la; T = $ta } }
                    $txt = "$(if ($useHook) { 'Hook structure. ' } else { 'The whole clip. ' })" + (($parts | ForEach-Object { "$($names[$_.L]) from 0:$('{0:00}' -f [int]$_.T)" }) -join ', ') + ", ends 0:$('{0:00}' -f [int]$total)"
                    Write-Log ("{0} -> {1} ({2:N0}s): {3}" -f $clip.Name, (Split-Path $out -Leaf), $sw2.Elapsed.TotalSeconds, $txt)
                    try { Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ $(if ($job.Name -eq 'alt') { 'structureAlt' } else { 'structureMix' }) = $txt } -OnlyIfExists } catch { Add-SilentError $_ }
                    continue
                }
                Write-Log ("{0} -> {1} ({2:N0}s): {3:N1}s long. Hook 0-{4:N1}s, bridge {5:N1}s, payoff at {6:N1}s ({7:P0} of the way in), resolution {8:N1}s, re-hook `"{9}`"" -f $clip.Name, (Split-Path $out -Leaf), $sw2.Elapsed.TotalSeconds, $total, $hookSeconds, ($p - $s0), $payAt, ($payAt / $total), ($e - $p), $rehook)
                # keep the structure with the clip so Review can show it
                try {
                    Update-ClipMeta (Join-Path $clip.DirectoryName 'clips.json') $clip.BaseName @{ structure = ("Hook 0:00-0:{0:00}, bridge to 0:{1:00}, payoff at 0:{1:00}, ends 0:{2:00}" -f [int]$hookSeconds, [int]$payAt, [int]$total) }
                } catch { Add-SilentError $_ }
            } else {
                Write-Log ("FAILED {0} for {1}: exit {2}: {3}. The longest expression in the picture graph is {4} characters (ffmpeg refuses a crop path over about 3400). The clip made before, if there was one, was left as it was." -f $job.Name, $clip.Name, $r.ExitCode, ([string]$r.Error).Trim(), (@([regex]::Matches([string]$filter, "'([^']{100,})'") | ForEach-Object { $_.Groups[1].Value.Length } | Measure-Object -Maximum).Maximum))
            }
            continue
        }
        # The faces picture of a Reactions clip, with each close-up's own shots: a slow push, and a cut to a tighter crop of
        # whoever is known to be talking. It opens on a frame where the faces can be read, when the very first cannot.
        if ($job.Faces -and $rxPic) {
            $zf = @(); if ($rxPic.Shots) { $zf = @($rxPic.Shots | ForEach-Object { Get-ZoomExpression $_ }) }
            $filter = Get-FacesChain '0:v' '' $rxPic.Layout $W $H $zf $(if ($rxPic.Plan) { @{ Plan = $rxPic.Plan; Shift = 0.0 } } else { $null }); $faceChainOld = $filter
            # a start that was asked for by the second is left alone; the start of a moment's first piece is checked like any other
            if ($null -eq $exactStart -or $script:startFromMoment) {
                $fromO = $(if ($null -ne $exactStart) { [double]$exactStart } else { 0.0 })
                if (-not $rxPic.Open) { $rxPic.Open = Get-OpeningShift $clip.FullName $rxPic.Seats $fromO; Write-Log "$($clip.Name): the first frame: $($rxPic.Open.Said)" }
                if ($rxPic.Open.Shift -gt 0) { $exactStart = $fromO + [double]$rxPic.Open.Shift }
            }
        }
        if ($zooms) {
            $camTop = (@('gameplay', 'story') -contains [string]$job.Name) -and -not $job.Faces
            $zi = @(foreach ($z in $zooms) {
                $za = [Math]::Max(0.0, [double]$z.at)
                $full = ([string]$job.Name -eq 'story' -and $PeakOffset -ge 0 -and $za -ge ($PeakOffset - 3) -and $za -lt ($PeakOffset + 6))
                New-ZoomItem $za ($za + [Math]::Min(8.0, [Math]::Max(0.4, [double]$z.seconds))) $z ($camTop -and -not $full)
            })
            if ($zi) { $filter = $filter + '[zin];' + (Get-ZoomGraph 'zin' $zi) }
        }
        $cutA = if ($null -ne $exactStart) { $exactStart } else { 0.0 }; $cutB = $null
        $lenAll = 0.0; try { $lenAll = [double]::Parse((& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
        if ($lenAll -gt 0) { $cutA = [Math]::Min($cutA, [Math]::Max(0.0, $lenAll - 3)); if ($null -ne $exactEnd -and $exactEnd -lt $lenAll - 0.2) { $cutB = [Math]::Max($cutA + 3, $exactEnd) } }
        $trimmed = ($cutA -gt 0.05 -or $null -ne $cutB); $shownEnd = $(if ($null -ne $cutB) { $cutB } else { $lenAll })
        # One person: UNDER or OVER, decided once for the whole clip (the cues get Place, BottomY and FsOver; an OVER clip's picture is made again)
        if ($job.Faces -and $rxPic -and $rxPic.Layout.OwnBand -and [int]$rxPic.Layout.People -eq 1) {
            Set-OneWordsPicture @($cues | Where-Object { $_.End -gt $cutA + 0.1 -and ($null -eq $cutB -or $_.Start -lt $cutB - 0.1) }) $cutA ($cutA + 3.5) ([bool]$hookText) $true $(if ($null -ne $cutB) { $cutB } else { $lenAll })
            if ($script:wordPlan -and [string]$script:wordPlan.Kind -eq 'over' -and $faceChainOld) { $filter = $filter.Replace($faceChainOld, (Get-FacesChain '0:v' '' $rxPic.Layout $W $H @() $null)) }
        }
        $extra2 = @()
        $coverSpan = 3.5; $cuesJ = $cues
        if ($job.Faces -and $rxPic -and $hookText) { $cuesJ = @(Get-CuesClearOfCover $cues $cutA ($cutA + $coverSpan)) }      # the headline and the words share the band between the faces
        if ($trimmed -and $hookText -and -not $cover) { $extra2 += [pscustomobject]@{ Start = $cutA; End = $cutA + 3.5; Text = $hookText; Align = [int]$job.HookAlign; MarginV = [int]$job.HookMargin; Style = 'Hook' } }      # the headline follows the new start
        if ($socialText) {
            $len2 = 0.0; try { $len2 = [double]::Parse((& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
            $sc = Get-SocialCue $(if ($trimmed -and $shownEnd -gt 0) { $shownEnd } else { $len2 }); if ($sc) { $extra2 += $sc }
        }
        $camArgs2 = @()
        if ($cut -and -not $job.Faces -and 'gameplay', 'story' -contains [string]$job.Name -and $lenAll -gt 1) {
            $invC = [Globalization.CultureInfo]::InvariantCulture
            $co = Get-CamCutout '1:v' @(, @(0.0, $lenAll)) $cut.Key $W $H $cut.Place $cut.Size 0 $cut.Crop
            $en = if ([string]$job.Name -eq 'story' -and $PeakOffset -ge 0) { ":enable='not(between(t,$(([Math]::Max(0, $PeakOffset - 3)).ToString('0.0', $invC)),$(($PeakOffset + 6).ToString('0.0', $invC))))'" } else { '' }
            $filter += "[pcin];$($co.Chain);[pcin][camk]overlay=x=$($co.X):y=$($co.Y):eof_action=pass$en"
            $camArgs2 = @('-ss', ([Math]::Max(0.0, $cut.At)).ToString('0.###', $invC), '-t', ($lenAll + 1).ToString('0.###', $invC), '-i', $cut.File)
        }
        $capAlign = $(if ($job.Align -eq 6) { 8 } else { 2 })
        $script:artHideEnd = Get-ArtCardEnd $cutA $cutA @($script:mCuts | ForEach-Object { [double]$_.from })
        $rxL = Get-RxLayer @(@{ Out = 0.0; Src = 0.0; Len = $(if ($lenAll -gt 0) { $lenAll } else { 3600.0 }) }) $capAlign ([int]$job.Margin) ([bool]$job.Faces) $cuesJ $(if ($hookText) { , @([double]$cutA, [double]($cutA + $coverSpan)) }); $rxA = $rxL.Args
        $coverJ = Get-CoverFor $rxL.Slot; Add-Member -InputObject $rxL -NotePropertyName HeadCapPx -NotePropertyValue $(if ($coverJ -and $coverJ -is [hashtable] -and $coverJ.ContainsKey('CapPx')) { [int]$coverJ.CapPx } else { $null }) -Force
        if ($srtRel -or $hookText -or $extra2 -or $rxL.Bar) {
            # Captions in the chosen style plus the headline, as one subtitle file sized for this layout.
            $assRel = Get-ClipWorkRel "$([Guid]::NewGuid().ToString('N')).ass"; $assFiles += $assRel
            New-AssFile -OutPath (Get-ClipWorkFull $assRel) -Cues $cuesJ -Style ([string]$s.captionStyle) -W $W -H $H -Align $capAlign -MarginV ([int]$rxL.MarginV) @rxA -Hook $(if ($trimmed -or $cover) { $null } else { $hookText }) -HookAlign ([int]$job.HookAlign) -HookMarginV ([int]$job.HookMargin) -Extra $extra2
            $filter += "$(Get-SongBarBlend $rxL.Bar),subtitles=f=$assRel$(Get-SongBarArt $rxL.Bar)"
        }
        $filter += '[v]'
        $artC = Get-ArtCoverFor $cutA $cutA ([string]$job.Name) ((-not $hookText) -or [bool]$coverJ) @($script:mCuts | ForEach-Object { [double]$_.from }); $hOff = 0.0; if ($artC -and $artC.HeadFrom -and $coverJ) { $hOff = [double]$artC.HeadFrom - $cutA }
        $fNoCover = $filter; if ($coverJ) { $filter = Add-HookCoverToGraph $filter $coverJ.Rel $coverJ.Height $H ($cutA + $hOff) ($cutA + $coverSpan) ([int]$job.HookAlign) $(if ([int]$job.HookAlign -eq 8) { Get-HookCoverMargin $H $brand } else { [int]$job.HookMargin }) -OnFirstFrame:([bool]$brand.firstFrame) -MaxH $(if ($job.Faces -and $rxL.Slot) { [int]($rxL.Slot.Bottom - $rxL.Slot.Top) } else { 0 }) }; $filter = Add-SlimAfterCover $fNoCover $filter $rxL $assRel
        $filter = Add-Brighten $filter
        $filter = Add-ArtCover $filter $artC
        $mixN = $null; if ($rx -and $rx.Song -and (Get-AudioTrackCount $clip.FullName) -ge 1) { $mixN = Get-RxMixFor $cues '0:a:0' '' 'amx' 0.0 ([string]$job.Name) }; $encodeJ = @($encode); if ($mixN) { $filter += ';' + $mixN.Graph; for ($ei = 0; $ei -lt $encodeJ.Count - 1; $ei++) { if ($encodeJ[$ei] -eq '-c:a') { $encodeJ[$ei + 1] = 'aac' } }; $encodeJ += @('-b:a', '192k') }      # the sound was mixed in the graph, so it is written, not copied
        $outTmp = Get-RenderTempPath $out      # a side file, swapped in only when the render worked
        # a swear he says is silent in the sound for that word (Caption-Styles.ps1): the spans on the recording's clock, moved to the clip's
        # (it starts at $cutA) and muted last, after the final levelling (Add-SwearMute)
        $muteJ = @(); try { $muteJ = @(Get-SwearSpans $cuesJ | ForEach-Object { , @(([double]$_[0] - $(if ($trimmed) { $cutA } else { 0.0 })), ([double]$_[1] - $(if ($trimmed) { $cutA } else { 0.0 }))) }) } catch { Add-SilentError $_; $muteJ = @() }
        $ffArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName) + $camArgs2 + @('-filter_complex', $filter, '-map', '[v]', '-map', $(if ($mixN) { '[amx]' } else { '0:a:0?' })) + $encodeJ + $(if ($trimmed) { @('-ss', $cutA.ToString('0.###', $inv)) + $(if ($null -ne $cutB) { @('-to', $cutB.ToString('0.###', $inv)) } else { @() }) } else { @() }) + @($outTmp)
        $sw2 = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-ClipFfmpeg $ffmpeg $ffArgs 'Idle' $ToolsDir
        if (Test-ClipStop) { Remove-Item -LiteralPath $outTmp -Force -ErrorAction SilentlyContinue; Stop-ClipMakeIfAsked }
        # the render above copies the sound as it is; here it is brought to -14 LUFS, on the side file, before the swap (Set-ClipLoudness in Common.ps1)
        if ($r.ExitCode -eq 0) { Write-Log "$(Split-Path $out -Leaf): $((Set-StageLevel $outTmp (Set-ClipLoudness $outTmp)).Said)" }
        if (Complete-ClipRender $outTmp $out $r.ExitCode) {
            $done += $job.Name
            $lenP = 0.0; try { $lenP = [double]::Parse((& (Join-Path (Split-Path (Get-ClipFfmpeg)) (Get-ClipToolName 'ffprobe')) -v error -show_entries format=duration -of csv=p=0 $clip.FullName | Select-Object -First 1), $inv) } catch { Add-SilentError $_ }
            $endP = $(if ($null -ne $cutB) { $cutB } else { $lenP }); $cutSrc = @(); $cutFin = @(); $left = $endP - $cutA
            foreach ($cc in (Get-ClipCuts $job.Name)) { $ca = [Math]::Max($cutA, [double]$cc.from); $cb = [Math]::Min($endP, [double]$cc.to); if ($cb - $ca -ge 0.2 -and $left - ($cb - $ca) -ge 3) { $left -= ($cb - $ca); $cutSrc += [pscustomobject]@{ from = [Math]::Round($ca, 3); to = [Math]::Round($cb, 3) }; $cutFin += , @(($ca - $cutA), ($cb - $cutA)) } }
            if ($cutFin -and -not (Remove-ClipSections $out $cutFin)) { $cutSrc = @(); $cutFin = @() }
            Save-ClipMap $job.Name $cutA $endP 0 $cutSrc
            if ($sounds) { Add-ClipSounds $out @($sounds | ForEach-Object { if ($null -ne $_.atClip) { [pscustomobject]@{ At = [double]$_.atClip; File = [string]$_.file; Volume = [double]$_.volume } } elseif ([double]$_.at -ge $cutA -and [double]$_.at -lt $endP) { $ta = Get-TimeAfterCuts ([double]$_.at - $cutA) $cutFin; if ($null -ne $ta) { [pscustomobject]@{ At = $ta; File = [string]$_.file; Volume = [double]$_.volume } } } }) }
            if ($ending -eq 'wasted') { Add-WastedEnding $out }
            if ($cutFin -or $sounds -or $ending -eq 'wasted') { Write-Log "$(Split-Path $out -Leaf), after the changes above: $((Set-StageLevel $out (Set-ClipLoudness $out)).Said)" }      # cuts, added sounds and endings change the level
            if ($muteJ.Count) { try { Add-SwearMute $out $muteJ $cutFin } catch { Add-SilentError $_; Write-Log "FAILED muting the swears in $(Split-Path $out -Leaf): $($_.Exception.Message). The clip keeps its sound as it was." } }
            Write-Log ("{0} -> {1} ({2:N0}s)" -f $clip.Name, (Split-Path $out -Leaf), $sw2.Elapsed.TotalSeconds)
            Invoke-FinishedCheck $out ([string]$job.Name) @($cuesJ) $(if ($hookText) { [double]$coverSpan } else { 0.0 }) $rxL
            Save-RecordBuild $out ([string]$job.Name)
        } else {
            Write-Log ("FAILED {0} for {1}: exit {2}: {3}. The longest expression in the picture graph is {4} characters (ffmpeg refuses a crop path over about 3400). The clip made before, if there was one, was left as it was." -f $job.Name, $clip.Name, $r.ExitCode, ([string]$r.Error).Trim(), (@([regex]::Matches([string]$filter, "'([^']{100,})'") | ForEach-Object { $_.Groups[1].Value.Length } | Measure-Object -Maximum).Maximum))
        }
    }
    # CapCut edit kit: the same clip as separate pieces, so each can be moved, resized and restyled in an editor.
    if ($s.editKit) {
        Stop-ClipMakeIfAsked; Set-ClipJobFile 'making' 90 "Making the CapCut kit of $($clip.Name)."
        $kitDir = Join-Path (Join-Path $clip.DirectoryName 'CapCut') ($clip.BaseName + $(if ($verN -gt 0) { " v$verN" } else { '' }))
        New-Item -ItemType Directory -Force $kitDir | Out-Null
        $made = @()
        if ($srtRel) { Copy-Item (Get-ClipWorkFull $srtRel) (Join-Path $kitDir 'captions.srt') -Force; $made += 'captions.srt' }
        $kc = $s.cam; $hasCam = $kc -and [int]$kc.w -gt 20 -and [int]$kc.h -gt 20
        $gameFilter = $null
        if ($hasCam) {
            $k = $sw / 1920.0
            $kx = Even ([Math]::Max(0, $kc.x * $k)); $ky = Even ([Math]::Max(0, $kc.y * $k))
            $kw = Even ([Math]::Min($sw - $kx, $kc.w * $k)); $kh = Even ([Math]::Min($sh - $ky, $kc.h * $k))
            # Camera on its own (no sound, so the audio is not doubled when both pieces are on the timeline).
            $r = Invoke-ClipFfmpeg $ffmpeg (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-an', '-vf', "crop=$($kw):$($kh):$($kx):$($ky),scale=iw*2:ih*2:flags=lanczos") + $videoEnc + @('-movflags', '+faststart', (Join-Path $kitDir 'camera.mp4'))) 'Idle' $ToolsDir
            if ($r.ExitCode -eq 0) { $made += 'camera.mp4' } else { Write-Log "FAILED kit camera for $($clip.Name): $($r.Error)" }
            # Gameplay without the camera box: everything to the side of it, when the camera sits at an edge.
            if ($kx + $kw -ge $sw - 8 -and $kx -gt $sw * 0.4) { $gameFilter = "crop=$($kx):$($sh):0:0" }
            elseif ($kx -le 8 -and $kw -lt $sw * 0.6) { $gameFilter = "crop=$(Even ($sw - $kw)):$($sh):$($kw):0" }
        }
        # separate sound pieces, when the clip carries them
        if ((Get-AudioTrackCount $clip.FullName) -ge 3) {
            foreach ($pair in @(@(1, 'voice.m4a'), @(2, 'game audio.m4a'))) {
                $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-map', "0:a:$($pair[0])", '-vn', '-c:a', 'copy', (Join-Path $kitDir $pair[1])) 'Idle' $ToolsDir
                if ($r.ExitCode -eq 0) { $made += $pair[1] }
            }
        }
        $gameOut = Join-Path $kitDir 'gameplay.mp4'
        if ($gameFilter) {
            $r = Invoke-ClipFfmpeg $ffmpeg (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $clip.FullName, '-vf', $gameFilter) + $videoEnc + @('-c:a', 'copy', '-movflags', '+faststart', $gameOut)) 'Idle' $ToolsDir
            if ($r.ExitCode -eq 0) { $made += 'gameplay.mp4' } else { Write-Log "FAILED kit gameplay for $($clip.Name): $($r.Error)" }
        } else { Copy-Item $clip.FullName $gameOut -Force; $made += 'gameplay.mp4' }
        @('CapCut edit kit',
          '',
          'gameplay.mp4  - the game picture with the sound. Put this on the main track.',
          'camera.mp4    - your camera on its own, no sound. Put it on a track above and drag it where you want.',
          'voice.m4a / game audio.m4a - your mic and the game sound on their own, when the recording has separate audio tracks. Mute the sound on gameplay.mp4 and use these to mix them yourself.',
          'captions.srt  - the spoken words with timings. In CapCut: Captions > Import caption file.',
          '',
          'All three start at the same moment, so line them up at the start of the timeline and they stay in sync.') | Set-Content -Path (Join-Path $kitDir 'How to use.txt') -Encoding utf8
        Write-Log ("{0}: edit kit ({1})" -f $clip.Name, ($made -join ', '))
        # And a ready-made CapCut project from the kit, when CapCut is installed.
        if ((Test-ClipIsWindows) -and (Test-Path (Join-Path $env:LOCALAPPDATA 'CapCut\User Data\Projects\com.lveditor.draft'))) {      # CapCut's draft folder is a Windows one (engine list item 19): off Windows Join-Path of no LOCALAPPDATA would end the make here
            try {
                $draftName = $clip.BaseName
                $tf = Join-Path $clip.DirectoryName 'clips.json'
                if (Test-Path $tf) { $t = @((Get-Content $tf -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1; if ($t -and ([string]$t.title).Trim()) { $draftName = "$(([string]$t.title).Trim()) - $($clip.BaseName -replace ' highlight \d+ at .*$', '')" } }
                if ($verN -gt 0) { $draftName += " v$verN" }
                $out = & (Join-Path $PSScriptRoot 'New-CapCutDraft.ps1') -KitPath $kitDir -Name $draftName
                Write-Log ("{0}: {1}" -f $clip.Name, ($out | Select-Object -First 1))
            } catch { Write-Log "FAILED CapCut project for $($clip.Name): $($_.Exception.Message)" }
        }
    }
    if ($script:needLook) { Show-Tip ("Made, but {0} version(s) need a look before posting: {1}. The Library, under Finished, says why." -f $script:needLook.Count, $clip.BaseName) }
    elseif ($done.Count + $skipped.Count -eq $jobs.Count) { Show-Tip ("Formatted versions ready: {0}" -f $clip.BaseName) }
    else { Show-Tip ("Formatting had a problem for {0}. The details are in the app's activity list on Home." -f $clip.Name) $true }
} finally {
    if ($srtRel) { Remove-Item (Get-ClipWorkFull $srtRel) -Force -ErrorAction SilentlyContinue }
    if ($rxArtRel) { $assFiles += $rxArtRel }
    foreach ($a in (@($assFiles) + @($script:assFilesMore))) { if ($a) { Remove-Item (Get-ClipWorkFull $a) -Force -ErrorAction SilentlyContinue } }
    Exit-ClipFileLock $queueLock
    Remove-ClipJobFile
}
