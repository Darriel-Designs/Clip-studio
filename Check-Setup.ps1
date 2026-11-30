# Setup check: is everything Clip Studio needs on this PC, and is it switched on?
# Changes nothing. Writes a plain report to Feedback\setup-check.txt and, with -ResultFile, a summary as JSON.
# On any machine: what is Windows-only (Streamlabs Desktop, its sound tracks, the background part with the hotkeys) is checked only on Windows; a Mac gets its own
# graphics answer (system_profiler) and the processes come from Platform.ps1 (Get-ClipHostProcess).
#     powershell -NoProfile -ExecutionPolicy Bypass -File Check-Setup.ps1
# ASCII-only source.
param([string]$ResultFile)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
$items = New-Object Collections.ArrayList
# $need: 'must' = clips cannot be made without it; 'should' = a feature is off without it; 'nice' = optional
function Add-Item([string]$name, [bool]$ok, [string]$need, [string]$good, [string]$bad) { [void]$items.Add([pscustomobject]@{ name = $name; ok = $ok; need = $need; text = $(if ($ok) { $good } else { $bad }) }) }
function Try-Get([scriptblock]$b) { try { return (& $b) } catch { return $null } }

$ff = Try-Get { Get-ClipFfmpeg }
Add-Item 'Video tool (ffmpeg)' ([bool]$ff) 'must' 'Found.' 'Missing. Nothing can be cut or made. It belongs in the tools folder.'
$full = Try-Get { Get-FullFfmpeg }
$draw = Try-Get { Get-ClipDrawTextSetup }
if ($ff -and $draw) { Add-Item 'Headline and captions on a clip' ([bool]$draw.Ok) 'should' $draw.Good $draw.Bad }
Add-Item 'Caption tool' ([bool]$full -and [bool](Try-Get { Test-CaptionSupport })) 'should' 'Found, with the speech model.' 'Missing: the video tool here cannot hear speech, or the speech model is missing. Clips are made without captions, and highlights are picked by loudness only.'
$und = Try-Get { . (Join-Path $PSScriptRoot 'Understand-Recording.ps1'); Get-UnderstandingSupportText }
if ($und) { Add-Item 'Understanding a recording before clips are picked (Reactions: which song plays, and when)' ([bool]$und.Ok) 'should' $und.Good $und.Bad }
$nv = $false; if ($ff) { $nv = [bool](Try-Get { (& $ff -hide_banner -encoders 2>$null | Out-String) -match 'h264_nvenc' }) }
if (Test-ClipIsWindows) {
    $gpu = Try-Get { @(Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }) -join ', ' }
    Add-Item 'Graphics card for fast encoding' ($nv -and $gpu -match 'NVIDIA') 'nice' "NVIDIA found ($gpu)." "No NVIDIA card found ($gpu). Clips still get made, more slowly."
} else {
    # a Mac: its graphics by name (system_profiler, part of macOS). Clips are made with the software encoder there (NVIDIA's is the only fast one the app uses).
    $gpu = Try-Get { @(& system_profiler SPDisplaysDataType 2>$null | Where-Object { $_ -match '^\s*Chipset Model:\s*(.+)$' } | ForEach-Object { ($_ -replace '^\s*Chipset Model:\s*', '').Trim() }) -join ', ' }
    if (-not $gpu) { $gpu = 'not known' }
    Add-Item 'Graphics card for fast encoding' $false 'nice' '' "Graphics: $gpu. Clips are made with the software encoder on this machine, more slowly."
}
$browserExe = $(if (Get-Command Get-ClipBrowserExe -ErrorAction SilentlyContinue) { Try-Get { Get-ClipBrowserExe } } else { Try-Get { Get-EdgePath } })
Add-Item $(if (Test-ClipIsWindows) { 'Microsoft Edge (draws the hook cover and colour emoji)' } else { 'Google Chrome or Microsoft Edge (draws the hook cover and colour emoji)' }) ([bool]$browserExe) 'should' $(if ([string]$browserExe -match '(?i)chrome') { 'Found: Google Chrome.' } elseif ([string]$browserExe -match '(?i)edge') { 'Found: Microsoft Edge.' } else { "Found: $([IO.Path]::GetFileName([string]$browserExe))." }) 'Missing. Clips use the plain headline box and emoji stay black and white.'
$cli = Try-Get { Get-ClaudeCliStatus }
$key = $(if (Get-Command Test-AiKeyThere -ErrorAction SilentlyContinue) { [bool](Try-Get { Test-AiKeyThere -Name 'ANTHROPIC_API_KEY' }) } elseif (Test-ClipIsWindows) { [bool]([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User')) } else { [bool]$env:ANTHROPIC_API_KEY })
$seats = Try-Get { Get-AiSeats }
if ($seats) { Add-Item 'AI (judges moments, writes headlines, chats)' $true 'should' "Pilot: $($seats.pilot.name). Co-pilot: $(if ($seats.copilot) { $seats.copilot.name } else { 'nobody' }). Use Test this seat on the AI page to check they answer." '' }
else { Add-Item 'Claude (judges moments, writes headlines, chats)' ([bool]($key -or ($cli -and $cli.LoggedIn))) 'should' $(if ($key) { 'Connected with an API key.' } else { 'Connected with your Claude login.' }) $(if ($cli -and $cli.Installed) { 'Not connected. Connect on the Home tab. Until then clips are picked by loudness and speech.' } else { 'The Claude tool was not found on this PC. Only an API key will work.' }) }
$lgn = Try-Get { Get-ClaudeLoginSetupText }      # by name and folder only: no sign-in file is opened
if ($lgn) { Add-Item 'Claude logins (when one is out of usage, the next one is asked)' $true 'nice' $lgn '' }
if (Test-ClipIsWindows) {      # Streamlabs Desktop, its sound tracks and the background part (hotkeys) are the Windows app's; a Mac is not asked about them
    $slobs = (Test-Path "$env:ProgramFiles\Streamlabs OBS") -or (Test-Path (Join-Path $env:APPDATA 'slobs-client'))
    Add-Item 'Streamlabs Desktop' $slobs 'should' 'Found.' 'Not found. The F7 and F8 hotkeys and the after-stream steps need it. Recordings from other programs can still be processed from Home.'
    $ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'; $tracks = 0; $adv = $false
    if (Test-Path $ini) { $txt = Get-Content $ini -Raw; if ($txt -match '(?m)^RecTracks=(\d+)') { $tracks = [int]$Matches[1] }; $adv = ($txt -match '(?m)^Mode=Advanced') }
    Add-Item 'Separate sound tracks (your mic apart from the game)' ($adv -and $tracks -ge 3) 'should' 'On. New recordings can caption only your voice.' 'Off. Captions cover everyone who talks, including game characters. It is set in Streamlabs: Settings, Output, Advanced, Recording, tracks 1 to 4.'
    $tray = [bool](Try-Get { @(Get-ClipHostProcess) | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -match 'ClipHotkeys\.ps1' } })
    Add-Item 'Background part (hotkeys, after-stream steps)' $tray 'should' 'Running.' 'Not running. Start Clip Studio from its shortcut, or restart the PC.'
}
$videos = Get-RecordingFolder
$free = Try-Get { if (Test-ClipIsWindows) { [Math]::Round((Get-PSDrive ($videos.Substring(0, 1))).Free / 1GB) } else { [Math]::Round((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($videos))).AvailableFreeSpace / 1GB) } }
Add-Item 'Disk space for recordings and clips' ([bool]($free -ge 20)) 'should' "$free GB free." "Only $free GB free. A long stream needs about 5 GB, plus its clips."
$soc = Try-Get { Get-SocialTag (Get-Socials) -EvenIfOff }
Add-Item 'Your socials' ([bool]$soc) 'nice' 'Filled in.' 'Empty. Fill them in on the My socials tab to tag your clips.'
Add-Item 'Your brand look' (Test-Path $script:BrandFile) 'nice' 'Saved.' 'Not chosen yet, so clips use the Clean look. Design yours on the Brand tab.'
# CapCut's drafts folder: Common.ps1's Get-CapCutDraftsDir when this build has it; else the Windows folder, as today. Where CapCut keeps them on a Mac is not known yet,
# so a Mac is not asked about it until that function says.
if (Get-Command Get-CapCutDraftsDir -ErrorAction SilentlyContinue) { Add-Item 'CapCut (for Send to CapCut)' ([bool](Try-Get { Get-CapCutDraftsDir })) 'nice' 'Found.' 'Not installed. Only the Send to CapCut button needs it.' }
elseif (Test-ClipIsWindows) { Add-Item 'CapCut (for Send to CapCut)' (Test-Path (Join-Path $env:LOCALAPPDATA 'CapCut\User Data\Projects\com.lveditor.draft')) 'nice' 'Found.' 'Not installed. Only the Send to CapCut button needs it.' }

$mustBad = @($items | Where-Object { -not $_.ok -and $_.need -eq 'must' }); $shouldBad = @($items | Where-Object { -not $_.ok -and $_.need -eq 'should' }); $okCount = @($items | Where-Object ok).Count
$summary = if ($mustBad) { "Setup check: clips cannot be made yet. Missing: $(($mustBad | ForEach-Object name) -join '; ')." }
           elseif ($shouldBad) { "Setup check: $okCount of $($items.Count) ready. Worth fixing: $(($shouldBad | ForEach-Object name) -join '; ')." }
           else { "Setup check: everything needed is ready ($okCount of $($items.Count))." }
$report = @("Clip Studio setup check, $(Get-Date -Format 'ddd d MMM yyyy, h:mm tt')", '', $summary, '')
foreach ($g in @(@('must', 'Needed to make any clip'), @('should', 'Needed for a feature'), @('nice', 'Optional'))) {
    $report += "$($g[1]):"; foreach ($i in ($items | Where-Object { $_.need -eq $g[0] })) { $report += "  [$(if ($i.ok) { 'ready' } else { ' fix ' })]  $($i.name): $($i.text)" }; $report += ''
}
try { Initialize-Feedback; [IO.File]::WriteAllLines((Join-Path $script:FeedbackDir 'setup-check.txt'), $report) } catch { Add-SilentError $_ }
if ($ResultFile) { Save-TextSafe $ResultFile (@{ summary = $summary; ok = $okCount; total = $items.Count; problems = @($mustBad).Count + @($shouldBad).Count } | ConvertTo-Json) }
else { $report | Write-Output }
