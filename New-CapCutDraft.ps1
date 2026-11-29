# Writes a ready-made CapCut project from a clip's edit kit, so it can be opened straight from
# CapCut's project list: gameplay on the main track, camera on a track above it (placed at the top),
# and every caption as its own editable text item.
#
#   .\New-CapCutDraft.ps1 -KitPath "<...>\CapCut\<clip name>" [-Name "My clip"]
#
# The media is copied into the project folder, so the project keeps working if the clip files move.
# CapCut reads its project list when it starts: close and reopen CapCut to see a new project.
param([string]$KitPath, [string]$Name,
      [string]$ClipFile,   # a finished clip: it goes in whole, as one piece, with everything already on it (captions, socials, zooms, ending)
      [string]$DraftsRoot)   # CapCut's project folder (Common.ps1 Get-CapCutDraftsDir: this machine's, or CLIP_CAPCUT_DIR); unset: the Windows folder as always

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
$draftsRoot = $(if ($DraftsRoot) { $DraftsRoot } else { Join-Path $env:LOCALAPPDATA 'CapCut\User Data\Projects\com.lveditor.draft' })
if (-not (Test-Path $draftsRoot)) { throw 'CapCut project folder not found. Is CapCut installed?' }
$mainName = 'gameplay.mp4'
if ($ClipFile) {
    if (-not (Test-Path -LiteralPath $ClipFile)) { throw "The clip file is gone: $ClipFile" }
    $gameSrc = (Get-Item -LiteralPath $ClipFile).FullName; $none = Join-Path (Get-ClipTempDir) 'clipstudio-no-such-file'; $camSrc = "$none.mp4"; $srtSrc = "$none.srt"; $mainName = 'clip.mp4'
    if (-not $Name) { $Name = [IO.Path]::GetFileNameWithoutExtension($gameSrc) }
} else {
    if (-not $KitPath) { throw 'Give either -KitPath or -ClipFile.' }
    $kit = Get-Item $KitPath
    $gameSrc = Join-Path $kit.FullName 'gameplay.mp4'; $camSrc = Join-Path $kit.FullName 'camera.mp4'; $srtSrc = Join-Path $kit.FullName 'captions.srt'
    if (-not (Test-Path $gameSrc)) { throw "No gameplay.mp4 in $($kit.FullName)" }
    if (-not $Name) { $Name = $kit.Name }
}
$Name = ($Name -replace '[\\/:*?"<>|]', '-').Trim()
$draftDir = Join-Path $draftsRoot $Name
$n = 1; while (Test-Path $draftDir) { $n++; $draftDir = Join-Path $draftsRoot "$Name ($n)" }
$Name = Split-Path $draftDir -Leaf
$mediaDir = Join-Path $draftDir 'media'
New-Item -ItemType Directory -Force $mediaDir | Out-Null

$ffmpeg = Get-ClipFfmpeg; $ffprobe = Join-Path (Split-Path $ffmpeg) (Get-ClipToolName 'ffprobe')
function Get-Media([string]$src, [string]$destName) {
    $dest = Join-Path $mediaDir $destName
    Copy-Item $src $dest -Force
    $p = (& $ffprobe -v error -select_streams v:0 -show_entries stream=width,height:format=duration -of csv=p=0 $dest) -join ','
    $parts = $p -split ','
    return [pscustomobject]@{ Path = ($dest -replace '\\', '/'); Name = $destName; Width = [int]$parts[0]; Height = [int]$parts[1]; Duration = [long]([double]::Parse($parts[2], [Globalization.CultureInfo]::InvariantCulture) * 1000000) }
}
function New-Id { [Guid]::NewGuid().ToString().ToUpper() }

$game = Get-Media $gameSrc $mainName
$cam = if (Test-Path $camSrc) { Get-Media $camSrc 'camera.mp4' } else { $null }
$total = $game.Duration
$CW = 1080; $CH = 1920

# The empty-project skeleton CapCut 9.8 itself writes; the timeline is filled in below.
$content = @'
{"canvas_config":{"background":null,"height":1920,"ratio":"9:16","width":1080},"color_space":0,"config":{"adjust_max_index":1,"attachment_info":[],"combination_max_index":1,"export_range":null,"extract_audio_last_index":1,"hdr_vivid":false,"lyrics_recognition_id":"","lyrics_sync":true,"lyrics_taskinfo":[],"maintrack_adsorb":true,"material_save_mode":0,"multi_language_current":"none","multi_language_list":[],"multi_language_main":"none","multi_language_mode":"none","original_sound_last_index":1,"record_audio_last_index":1,"sticker_max_index":1,"subtitle_keywords_config":null,"subtitle_recognition_id":"","subtitle_sync":true,"subtitle_taskinfo":[],"system_font_list":[],"use_float_render":false,"video_mute":false,"voice_change_sync":false,"zoom_info_params":null},"cover":null,"create_time":0,"draft_type":"video","duration":0,"extra_info":null,"fps":60.0,"free_render_index_mode_on":false,"group_container":null,"id":"","is_drop_frame_timecode":false,"keyframe_graph_list":[],"keyframes":{"adjusts":[],"audios":[],"effects":[],"filters":[],"handwrites":[],"stickers":[],"texts":[],"videos":[]},"lyrics_effects":[],"materials":{"ai_generate_holders":[],"ai_text_effects":[],"ai_translates":[],"audio_balances":[],"audio_effects":[],"audio_fades":[],"audio_pannings":[],"audio_pitch_shifts":[],"audio_track_indexes":[],"audios":[],"beats":[],"canvases":[],"chromas":[],"color_curves":[],"common_mask":[],"digital_human_model_dressing":[],"digital_humans":[],"drafts":[],"effects":[],"flowers":[],"green_screens":[],"handwrites":[],"hsl":[],"hsl_curves":[],"images":[],"log_color_wheels":[],"loudnesses":[],"manual_beautys":[],"manual_deformations":[],"material_animations":[],"material_colors":[],"multi_language_refs":[],"placeholder_infos":[],"placeholders":[],"plugin_effects":[],"primary_color_wheels":[],"realtime_denoises":[],"shapes":[],"smart_crops":[],"smart_relights":[],"sound_channel_mappings":[],"speeds":[],"stickers":[],"tail_leaders":[],"text_templates":[],"texts":[],"time_marks":[],"transitions":[],"video_effects":[],"video_radius":[],"video_shadows":[],"video_strokes":[],"video_trackings":[],"videos":[],"vocal_beautifys":[],"vocal_separations":[]},"mixed_track_mode_on":false,"mutable_config":null,"name":"","new_version":"193.0.0","path":"","relationships":[],"render_index_track_mode_on":true,"retouch_cover":null,"smart_ads_info":{"draft_url":"","page_from":"","routine":""},"source":"default","static_cover_image_path":"","time_marks":null,"tracks":[],"uneven_animation_template_info":{"composition":"","content":"","order":"","sub_template_info_list":[]},"update_time":0,"version":360000}
'@ | ConvertFrom-Json
$content.id = New-Id
$content.duration = $total

$videos = @(); $speeds = @(); $texts = @(); $tracks = @()
function New-VideoMaterial($m) {
    return [ordered]@{ audio_fade = $null; category_id = ''; category_name = 'local'; check_flag = 63487
        crop = [ordered]@{ lower_left_x = 0.0; lower_left_y = 1.0; lower_right_x = 1.0; lower_right_y = 1.0; upper_left_x = 0.0; upper_left_y = 0.0; upper_right_x = 1.0; upper_right_y = 0.0 }
        crop_ratio = 'free'; crop_scale = 1.0; duration = $m.Duration; height = $m.Height; id = (New-Id); local_material_id = ''; material_id = ''; material_name = $m.Name; media_path = ''; path = $m.Path; type = 'video'; width = $m.Width }
}
function New-Segment([string]$materialId, [long]$start, [long]$duration, [double]$scale, [double]$tx, [double]$ty, [int]$renderIndex, [bool]$isVideo, [string[]]$refs) {
    $seg = [ordered]@{ enable_adjust = $true; enable_color_correct_adjust = $false; enable_color_curves = $true; enable_color_match_adjust = $false; enable_color_wheels = $true; enable_lut = $true; enable_smart_color_adjust = $false
        last_nonzero_volume = 1.0; reverse = $false; track_attribute = 0; track_render_index = 0; visible = $true
        id = (New-Id); material_id = $materialId; target_timerange = [ordered]@{ duration = $duration; start = $start }
        common_keyframes = @(); keyframe_refs = @()
        source_timerange = $(if ($isVideo) { [ordered]@{ duration = $duration; start = 0 } } else { $null })
        speed = 1.0; volume = 1.0; extra_material_refs = @($refs); is_tone_modify = $false
        clip = [ordered]@{ alpha = 1.0; flip = [ordered]@{ horizontal = $false; vertical = $false }; rotation = 0.0; scale = [ordered]@{ x = $scale; y = $scale }; transform = [ordered]@{ x = $tx; y = $ty } }
        uniform_scale = [ordered]@{ on = $true; value = 1.0 }
        hdr_settings = [ordered]@{ intensity = 1.0; mode = 1; nits = 1000 }
        render_index = $renderIndex }
    return $seg
}
function New-Track([string]$type, $segments) {
    return [ordered]@{ attribute = 0; flag = 0; id = (New-Id); is_default_name = $true; name = ''; segments = @($segments); type = $type }
}
function Add-VideoTrack($m, [double]$scale, [double]$ty, [int]$renderIndex) {
    $mat = New-VideoMaterial $m
    $speed = [ordered]@{ curve_speed = $null; id = (New-Id); mode = 0; speed = 1.0; type = 'speed' }
    $script:videos += $mat; $script:speeds += $speed
    $script:tracks += (New-Track 'video' @((New-Segment $mat.id 0 ([Math]::Min($m.Duration, $total)) $scale 0.0 $ty $renderIndex $true @($speed.id))))
}

# Sizes on a 1080x1920 canvas. A video at scale 1.0 is fitted inside the canvas (full width here);
# position is in half-canvas units, with up as positive.
$camH = if ($cam) { $CW * $cam.Height / $cam.Width } else { 0 }
$gameFitH = $CW * $game.Height / $game.Width
if ($cam) {
    $bottomH = $CH - $camH
    $gameScale = [Math]::Round([Math]::Max(1.0, $bottomH / $gameFitH), 4)     # fill the area under the camera
    $gameY = [Math]::Round(-(($CH / 2) - ($bottomH / 2)) / ($CH / 2), 4)
    $camY = [Math]::Round((($CH / 2) - ($camH / 2)) / ($CH / 2), 4)
    Add-VideoTrack $game $gameScale $gameY 0
    Add-VideoTrack $cam 1.0 $camY 1
    $capY = [Math]::Round((($CH / 2) - $camH - 70) / ($CH / 2), 4)
} else {
    Add-VideoTrack $game 1.0 0.0 0
    $capY = -0.55
}

# Captions: one text item per line, so each can be restyled, retimed or deleted in CapCut.
$capCount = 0
if (Test-Path $srtSrc) {
    Copy-Item $srtSrc (Join-Path $mediaDir 'captions.srt') -Force
    $textSegs = @()
    foreach ($b in (([IO.File]::ReadAllText($srtSrc) -replace "`r", '') -split "`n\s*`n")) {
        $lines = @($b.Trim() -split "`n")
        $ti = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '-->') { $ti = $i; break } }
        if ($ti -lt 0 -or $lines[$ti] -notmatch '(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)') { continue }
        $a = [long](([int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3]) * 1000000 + [int]$Matches[4] * 1000)
        $e = [long](([int]$Matches[5] * 3600 + [int]$Matches[6] * 60 + [int]$Matches[7]) * 1000000 + [int]$Matches[8] * 1000)
        $text = (($lines[($ti + 1)..($lines.Count)] | Where-Object { $_ }) -join ' ').Trim()
        if (-not $text -or $e -le $a -or $a -ge $total) { continue }
        $e = [Math]::Min($e, $total)
        $style = [ordered]@{ styles = @([ordered]@{ fill = [ordered]@{ alpha = 1.0; content = [ordered]@{ render_type = 'solid'; solid = [ordered]@{ alpha = 1.0; color = @(1.0, 1.0, 1.0) } } }
                    range = @(0, $text.Length); size = 9.0; bold = $true; italic = $false; underline = $false
                    strokes = @([ordered]@{ content = [ordered]@{ solid = [ordered]@{ alpha = 1.0; color = @(0.0, 0.0, 0.0) } }; width = 0.08 }) }); text = $text }
        $mat = [ordered]@{ id = (New-Id); content = ($style | ConvertTo-Json -Depth 10 -Compress); typesetting = 0; alignment = 1; letter_spacing = 0.0; line_spacing = 0.02; line_feed = 1; line_max_width = 0.82; force_apply_line_max_width = $false; check_flag = 15; type = 'subtitle'; global_alpha = 1.0 }
        $texts += $mat
        $textSegs += (New-Segment $mat.id $a ($e - $a) 1.0 0.0 $capY 15000 $false @())
        $capCount++
    }
    if ($textSegs) { $tracks += (New-Track 'text' $textSegs) }
}

$content.materials.videos = @($videos); $content.materials.speeds = @($speeds); $content.materials.texts = @($texts)
$content.tracks = @($tracks)
$now = [long](([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalMilliseconds * 1000)
$content.create_time = [long]($now / 1000000); $content.update_time = [long]($now / 1000000)
$utf8 = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $draftDir 'draft_content.json'), ($content | ConvertTo-Json -Depth 30 -Compress), $utf8)

# Cover image and the project's entry details.
try { & $ffmpeg -hide_banner -loglevel error -y -ss 2 -i $gameSrc -frames:v 1 -vf 'scale=540:-2' (Join-Path $draftDir 'draft_cover.jpg') } catch { Add-SilentError $_ }
$importSec = [long]($now / 1000000)
$binItems = @(); foreach ($m in @($game, $cam) | Where-Object { $_ }) {
    $binItems += [ordered]@{ ai_group_type = ''; create_time = $importSec; duration = $m.Duration; enter_from = 0; extra_info = $m.Name; file_Path = $m.Path; height = $m.Height; id = [Guid]::NewGuid().ToString(); import_time = $importSec; import_time_ms = $now; item_source = 1; material_color_tag = ''; md5 = ''; metetype = 'video'; roughcut_time_range = [ordered]@{ duration = $m.Duration; start = 0 }; sub_time_range = [ordered]@{ duration = -1; start = -1 }; type = 0; width = $m.Width }
}
$meta = [ordered]@{ cloud_draft_cover = $false; cloud_draft_sync = $false; cloud_package_completed_time = ''; draft_cloud_capcut_purchase_info = ''; draft_cloud_last_action_download = $false; draft_cloud_package_type = ''; draft_cloud_purchase_info = ''; draft_cloud_template_id = ''; draft_cloud_tutorial_info = ''; draft_cloud_videocut_purchase_info = ''
    draft_cover = 'draft_cover.jpg'; draft_deeplink_url = ''; draft_enterprise_info = [ordered]@{ draft_enterprise_extra = ''; draft_enterprise_id = ''; draft_enterprise_name = ''; enterprise_material = @() }
    draft_fold_path = ($draftDir -replace '\\', '/'); draft_has_unfinished_aigc_video_effect = $false; draft_id = (New-Id); draft_is_ae_produce = $false; draft_is_ai_packaging_used = $false; draft_is_ai_shorts = $false; draft_is_ai_translate = $false; draft_is_article_video_draft = $false; draft_is_cloud_temp_draft = $false; draft_is_from_deeplink = 'false'; draft_is_infinite_canvas_draft = $false; draft_is_invisible = $false; draft_is_pippit_draft = $false; draft_is_web_article_video = $false
    draft_materials = @([ordered]@{ type = 0; value = @($binItems) }, [ordered]@{ type = 1; value = @() }, [ordered]@{ type = 2; value = @() }, [ordered]@{ type = 3; value = @() }, [ordered]@{ type = 6; value = @() }, [ordered]@{ type = 7; value = @() }, [ordered]@{ type = 8; value = @() })
    draft_materials_copied_info = @(); draft_name = $Name; draft_need_rename_folder = $false; draft_new_version = ''; draft_removable_storage_device = ''; draft_root_path = $draftsRoot; draft_segment_extra_info = @(); draft_timeline_materials_size_ = [long]((Get-ChildItem $mediaDir -File | Measure-Object Length -Sum).Sum)
    draft_type = ''; draft_web_article_video_enter_from = ''; pippit_avatar_url = ''; pippit_extra_info = ''; pippit_id = ''; pippit_user_name = ''; tm_draft_cloud_completed = ''; tm_draft_cloud_entry_id = -1; tm_draft_cloud_modified = 0; tm_draft_cloud_parent_entry_id = -1; tm_draft_cloud_space_id = -1; tm_draft_cloud_user_id = -1
    tm_draft_create = $now; tm_draft_modified = $now; tm_draft_removed = 0; tm_duration = $total }
[IO.File]::WriteAllText((Join-Path $draftDir 'draft_meta_info.json'), ($meta | ConvertTo-Json -Depth 30 -Compress), $utf8)

"CapCut project: $Name  (gameplay$(if ($cam) { ' + camera' }), $capCount captions, $([Math]::Round($total / 1000000.0, 1)) s)"
"Folder: $draftDir"
