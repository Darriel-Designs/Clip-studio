# Sets Streamlabs up so the camera can be recorded on its own.
# Why: a capture device such as Elgato's Cam Link can only be read by one program, and Streamlabs has it.
# So instead of reading the camera, Clip Studio records Streamlabs' own Virtual Webcam, pointed at a scene that
# shows nothing but the camera over plain green.
# This script, run once (and safe to run again):
#   1. finds the camera in your Streamlabs scenes (the one with the green-screen filter),
#   2. adds a scene called "Clip Studio camera": plain green, with the camera filling the picture,
#   3. points the Virtual Webcam at that scene, if the Virtual Webcam is installed,
#   4. says in plain words what is ready and what is left for you to do.
# It never changes your other scenes, and never switches the scene you are on.
# ASCII-only source.
param([string]$ResultFile)

. (Join-Path $PSScriptRoot 'Common.ps1')
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [camera] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$SceneName = 'Clip Studio camera'
function Done([bool]$ready, [string]$message) {
    Write-Log $message
    if ($ResultFile) { Save-TextSafe $ResultFile (@{ ready = $ready; message = $message } | ConvertTo-Json) } else { Write-Output $message }
    exit 0
}
# Streamlabs Desktop's camera scene and its Virtual Webcam are set up through a Windows pipe; the Recordings page hides this button off Windows, and here it says so.
if (-not (Test-ClipIsWindows)) { Done $false 'Not available on this machine: camera recording is set up in Streamlabs Desktop, on Windows.' }

$scenes = Invoke-SlobsCall 'ScenesService' 'getScenes'
if (-not $scenes -or $scenes.error) { Done $false 'Streamlabs Desktop is not running. Open it, then press this again.' }
$status = (Invoke-SlobsCall 'StreamingService' 'getModel').result.status.horizontal
if ($status -and ([string]$status.streaming -ne 'offline' -or [string]$status.recording -ne 'offline')) { Done $false 'You are live or recording. Set this up when you are not, so nothing changes mid-stream.' }

# 1. the camera: the capture source that has a green-screen filter
$camName = $null
try {
    $dir = Join-Path $env:APPDATA 'slobs-client\SceneCollections'
    $file = Get-ChildItem $dir -Filter *.json | Where-Object { $_.Name -ne 'manifest.json' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $j = Get-Content $file.FullName -Raw | ConvertFrom-Json
    $camName = ($j.sources.items | Where-Object { $_.type -eq 'dshow_input' -and (@($_.filters.items) | Where-Object { $_.type -match 'chroma_key|color_key' }) } | Select-Object -First 1).name
} catch { Add-SilentError $_ }
$sources = @((Invoke-SlobsCall 'SourcesService' 'getSources').result)
$cam = $sources | Where-Object { $_.type -eq 'dshow_input' -and $_.name -eq $camName } | Select-Object -First 1
if (-not $cam) { Done $false 'No camera with a green-screen filter was found in your Streamlabs scenes. Add the Chroma Key filter to your camera in Streamlabs first, then press this again.' }

# 2. the camera-only scene
$activeBefore = (Invoke-SlobsCall 'ScenesService' 'activeSceneId').result
$scene = @($scenes.result) | Where-Object { $_.name -eq $SceneName } | Select-Object -First 1
$made = $false
if (-not $scene) {
    $scene = (Invoke-SlobsCall 'ScenesService' 'createScene' @($SceneName)).result
    if (-not $scene -or -not $scene.id) { Done $false 'Streamlabs would not add the camera scene. Nothing was changed.' }
    $made = $true
    $res = [string]$scene.resourceId
    $base = (Invoke-SlobsCall 'VideoSettingsService' 'baseResolutions').result.horizontal
    $bw = if ($base.baseWidth) { [int]$base.baseWidth } else { 1920 }; $bh = if ($base.baseHeight) { [int]$base.baseHeight } else { 1080 }
    # plain green behind (colour is alpha-blue-green-red: FF 00 FF 00), then the camera on top, filling the picture
    [void](Invoke-SlobsCall $res 'createAndAddSource' @('Clip Studio green', 'color_source', @{ color = 4278255360; width = $bw; height = $bh }))
    $item = (Invoke-SlobsCall $res 'addSource' @([string]$cam.sourceId)).result
    if ($item -and $item.resourceId) { [void](Invoke-SlobsCall ([string]$item.resourceId) 'stretchToScreen' @()) }
    # adding a scene must not move you off the one you were on
    $activeNow = (Invoke-SlobsCall 'ScenesService' 'activeSceneId').result
    if ($activeBefore -and $activeNow -ne $activeBefore) { [void](Invoke-SlobsCall 'ScenesService' 'makeSceneActive' @([string]$activeBefore)) }
}

# 3. the Virtual Webcam
$vc = (Invoke-SlobsCall 'VirtualWebcamService' 'state').result
$install = if ($vc) { [string]$vc.installStatus } else { '' }
$sceneLine = if ($made) { "Added a scene called `"$SceneName`" to Streamlabs (your camera, `"$camName`", over plain green). Your other scenes were not touched." } else { "The `"$SceneName`" scene is already in Streamlabs." }
if ($install -ne 'installed') {
    Done $false "$sceneLine One step is left for you: in Streamlabs open Settings, Virtual Webcam, and press Install Virtual Webcam (Windows asks for permission). Then press this button again."
}
[void](Invoke-SlobsCall 'VirtualWebcamService' 'update' @(1, [string]$scene.id))      # 1 = show one scene
$device = (Get-CamDevices).Video | Where-Object { $_ -match 'Streamlabs' } | Select-Object -First 1
if (-not $device -and (Test-Path 'HKLM:\SOFTWARE\Classes\CLSID\{860BB310-5D01-11D0-BD3B-00A0C911CE86}\Instance')) { $device = Get-ChildItem 'HKLM:\SOFTWARE\Classes\CLSID\{860BB310-5D01-11D0-BD3B-00A0C911CE86}\Instance' | ForEach-Object { (Get-ItemProperty $_.PSPath).FriendlyName } | Where-Object { $_ -match 'Streamlabs' } | Select-Object -First 1 }      # it only shows as a camera while it is running
if (-not $device) { Done $false "$sceneLine The Virtual Webcam is installed but does not show up as a camera yet. Restart Streamlabs, then press this button again." }
$o = [ordered]@{}; $raw = $null; try { $raw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }
if ($raw) { foreach ($pr in $raw.PSObject.Properties) { $o[$pr.Name] = $pr.Value } } else { foreach ($pr in (Get-ClipSettings).PSObject.Properties) { $o[$pr.Name] = $pr.Value } }
# The same trim your main scene uses on the camera (to hide the room beside the green screen), in webcam pixels.
$crop = $null
try {
    $ci = $j.scenes.items | ForEach-Object { $_.sceneItems.items } | Where-Object { $_.sourceId -eq $cam.sourceId -and $_.visible -and $_.crop -and ([int]$_.crop.left + [int]$_.crop.right + [int]$_.crop.top + [int]$_.crop.bottom) -gt 0 } | Select-Object -First 1
    if ($ci -and [int]$cam.width -gt 0) { $kx = 1920.0 / [int]$cam.width; $ky = 1080.0 / [int]$cam.height; $crop = [ordered]@{ l = [int]($ci.crop.left * $kx); t = [int]($ci.crop.top * $ky); r = [int]($ci.crop.right * $kx); b = [int]($ci.crop.bottom * $ky) } }
} catch { Add-SilentError $_ }
$o['camDevice'] = $device; $o['camScene'] = [string]$scene.id; $o['camRecord'] = $true; $o['camCrop'] = $crop; Save-ClipSettings $o
Done $true "$sceneLine The Virtual Webcam points at it, and recording your camera on its own is now on. It starts by itself whenever Streamlabs records."
