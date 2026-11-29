# What happens when a stream recording finishes, as one step:
#   1. highlights are searched for in the background (cut, captioned and formatted as set in Settings)
#   2. the full recording is split into parts under 1 GB (asked first, always, or never - see Settings key "splitAfterStream")
#   3. when both are done, one window says what was made and offers to open Clip Review
# Started by the tray app for each new recording, or from the Clip Studio home window.
#   -Do highlights,split   only do the named parts, without asking (used by the home window buttons)
#   -NoDialog              no window at all (the web page's jobs, and any machine without Windows' windows): the dialog library is never loaded; with "ask" the split is
#                          not asked, it is left for the Split button; what was made goes to -ResultFile
#   -ResultFile <path>     what was made, as JSON: { ok; said; clips; formatted; parts; stopped; story; recording }
#   -StopFile <path>       when this file appears the run stops at its next step and ends what it started (the web job's Cancel writes it); handed on to the finder
#                          and the splitter, which stop between their own steps
# One run per recording at a time, on any machine: a run file (Home-Model.ps1 Enter-RecordingRun: <temp>/clipstudio-jobs/after-stream-<recording>.json, with a lock file
# only this run can open) says which process works on it and what it is doing; on Windows the named lock the home window asks (ClipStudioAfterStream-<recording>) is held too.
param([Parameter(Mandatory = $true)][string]$Path, [string[]]$Do, [switch]$NoDialog, [string]$ResultFile, [string]$StopFile)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Home-Model.ps1')
$UseDialog = -not $NoDialog
if ($UseDialog) { . (Join-Path (Join-Path $PSScriptRoot 'Splitter') 'ClipSplitter.UI.ps1') }      # WPF (PresentationFramework): only when a window is wanted
$Icon = Join-Path (Join-Path $PSScriptRoot 'Splitter') 'ClipSplitter.png'
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [stream] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Run-Hidden([string]$script, [string]$more) {
    $p = Start-ClipChild -Script $script -More $more
    try { [void]$p.Handle } catch { Add-SilentError $_ }      # keeps the exit code readable after it ends (Windows PowerShell 5.1)
    return $p
}
function Write-AfterResult([bool]$ok, [string]$said, [int]$clips = 0, [int]$formatted = 0, [int]$parts = 0, [bool]$stopped = $false, [string]$story = '') {
    if (-not $ResultFile) { return }
    $o = [ordered]@{ ok = $ok; said = $said; clips = $clips; formatted = $formatted; parts = $parts; stopped = $stopped; story = $story; recording = [IO.Path]::GetFileName($Path) }
    try { Save-TextSafe $ResultFile (ConvertTo-Json $o -Compress) } catch { Add-SilentError $_ }
}
# Waits for a child the run started; $false when the run was asked to stop meanwhile (the child is given 8 s to stop by itself at its next step, then it and everything
# it started are ended).
function Wait-AfterChild($p) {
    if (-not $p) { return $true }
    while (-not $p.WaitForExit(500)) {
        if (Test-RecordingStop $StopFile) {
            if (-not $p.WaitForExit(8000)) { try { Stop-ClipProcessTree $p } catch { Add-SilentError $_ } }
            return $false
        }
    }
    return $true
}
$stopMore = $(if ($StopFile) { " -StopFile `"$StopFile`"" } else { '' })
$failCode = $(if ($NoDialog) { 1 } else { 0 })

if (-not (Test-Path $Path)) { Write-Log "recording not found: $Path"; Write-AfterResult $false 'The recording is not there any more.'; exit $failCode }
$rec = Get-Item $Path
if ($Do) { $Do = @($Do -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }) }

# One of these per recording at a time.
$mutex = $null
if (Test-ClipIsWindows) {      # the home window (Clip-Home.ps1 Test-RecordingWorking) asks this named lock; Windows only
    $mutex = New-Object Threading.Mutex($false, ('ClipStudioAfterStream-' + ($rec.BaseName -replace '[^\w]', '_')))
    if (-not $mutex.WaitOne(0)) { $mutex.Dispose(); Write-AfterResult $false 'Already working on this recording.'; exit $failCode }
}
$run = Enter-RecordingRun $rec.FullName
if (-not $run) { if ($mutex) { $mutex.ReleaseMutex(); $mutex.Dispose() }; Write-AfterResult $false 'Already working on this recording.'; exit $failCode }
$exitCode = 0
try {
    $started = Get-Date
    $s = Get-ClipSettings
    $raw = $null; try { $raw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }
    $splitMode = if ($raw -and $raw.splitAfterStream) { [string]$raw.splitAfterStream } else { 'ask' }       # ask | always | never
    $autoHighlights = -not ($raw -and $raw.PSObject.Properties['autoHighlights'] -and $raw.autoHighlights -eq $false)
    $gb = [Math]::Round($rec.Length / 1e9, 1)
    $hlDir = Get-RecordingClipsFolder $rec.FullName
    $partsDir = Join-Path $rec.DirectoryName "$($rec.BaseName) clips"
    Write-Log "$($rec.Name): finished ($gb GB)"
    $stopped = $false

    # 1) highlights, in the background
    $hl = $null
    $wantHl = if ($Do) { $Do -contains 'highlights' } else { $autoHighlights -and -not (Test-Path $hlDir) }
    if ($wantHl -and -not (Test-RecordingStop $StopFile)) { $hl = Run-Hidden (Join-Path $PSScriptRoot 'Find-Highlights.ps1') "-Path `"$($rec.FullName)`"$stopMore"; Write-Log "$($rec.Name): finding highlights"; Set-RecordingRunStage $run 'highlights' 'Finding clips' }

    # 2) parts under 1 GB
    $didSplit = $false
    $needSplit = $rec.Length -gt 1e9 -and -not (Test-Path $partsDir)
    $wantSplit = $false
    if ($Do) { $wantSplit = ($Do -contains 'split') -and $needSplit }
    elseif ($needSplit -and $splitMode -eq 'always') { $wantSplit = $true }
    elseif ($needSplit -and $splitMode -eq 'ask' -and $UseDialog) {
        $body = "$($rec.Name) is $gb GB." + $(if ($hl) { ' Clips are being found in the background.' } else { '' }) + ' Split the full recording into parts under 1 GB as well?'
        $ans = Show-GlassDialog -Title 'Stream recording finished' -Body $body -Detail 'Your original is kept. The parts go in a folder next to it.' -Glyph $script:Glyph.Cut -Primary 'Split' -Secondary 'Not Now' -IconPath $Icon
        $wantSplit = ($ans -eq 'Primary')
        Write-Log "$($rec.Name): split into parts? $(if ($wantSplit) { 'yes' } else { 'not now' })"
    }
    elseif ($needSplit -and $splitMode -eq 'ask') { Write-Log "$($rec.Name): not split: Settings says ask, and this run has no window to ask in (the Split button does it)" }
    if ($wantSplit -and -not (Test-RecordingStop $StopFile)) {
        Set-RecordingRunStage $run 'split' $(if ($hl) { 'Finding clips and splitting' } else { 'Splitting' })
        $more = "-SplitFile `"$($rec.FullName)`" -NoDoneDialog$stopMore"; if ($UseDialog) { $more += ' -ShowProgress' }
        $p = Run-Hidden (Join-Path (Join-Path $PSScriptRoot 'Splitter') 'ClipSplitter.ps1') $more
        if (-not (Wait-AfterChild $p)) { $stopped = $true }
        $didSplit = (Test-Path $partsDir)
    }

    # 3) wait for the highlights (finding plus formatting can take a while), then say what was made
    if ($hl) {
        if ($stopped) { if (-not $hl.WaitForExit(8000)) { try { Stop-ClipProcessTree $hl } catch { Add-SilentError $_ } } }
        elseif (-not (Wait-AfterChild $hl)) { $stopped = $true }
    }
    if (Test-RecordingStop $StopFile) { $stopped = $true }
    $clips = @(Get-ChildItem $hlDir -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue)
    $formatted = @(Get-ChildItem (Join-Path $hlDir 'Formatted') -File -Filter '*.mp4' -ErrorAction SilentlyContinue)
    $parts = @(Get-ChildItem $partsDir -File -Filter '*.mp4' -ErrorAction SilentlyContinue)
    $lines = @()
    if ($hl) { $lines += "$($clips.Count) clip$(if ($clips.Count -ne 1) { 's' }) found, $($formatted.Count) edited version$(if ($formatted.Count -ne 1) { 's' }) made." }
    if ($didSplit) { $lines += "Full recording split into $($parts.Count) part$(if ($parts.Count -ne 1) { 's' }) under 1 GB." }
    # a run that waits after Story (Settings, "runWaits") picks the moments and cuts nothing: say so, not "0 clips found"
    $story = ''; $storyFile = Join-Path $hlDir 'story.json'
    if ($hl -and $clips.Count -eq 0 -and (Test-Path -LiteralPath $storyFile) -and (Get-Item -LiteralPath $storyFile).LastWriteTime -ge $started.AddSeconds(-2)) {
        $k = 0; try { $k = @((Get-Content -LiteralPath $storyFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson).highlights).Count } catch { Add-SilentError $_ }
        $story = "$k moment$(if ($k -ne 1) { 's' }) picked, nothing cut yet. They wait for you on Stages."
        $lines = @($story) + @($lines | Select-Object -Skip 1)
    }
    if ($stopped) { Write-Log "$($rec.Name): stopped, as asked$(if ($lines) { ' - ' + ($lines -join ' ') })" } else { Write-Log "$($rec.Name): done - $($lines -join ' ')" }

    if ($NoDialog -or $ResultFile) {
        $hlCode = 0; if ($hl -and $hl.HasExited) { try { $hlCode = [int]$hl.ExitCode } catch { $hlCode = 0 } }
        $hlFailed = [bool]($hl -and -not $stopped -and $hlCode -ne 0)
        $said = $(if ($stopped) { 'Stopped. ' + ($lines -join ' ') } elseif ($hlFailed) { 'Finding clips failed. Activity says why.' + $(if ($didSplit) { ' ' + $lines[-1] } else { '' }) } elseif ($lines) { $lines -join ' ' } else { 'Nothing to do: no clips were asked for, and it needs no split.' })
        Write-AfterResult (-not $stopped -and -not $hlFailed) $said.Trim() $clips.Count $formatted.Count $parts.Count $stopped $story
        if ($NoDialog -and $hlFailed) { $exitCode = 1 }
    }
    if ($UseDialog -and -not $stopped -and $lines) {
        if ($hl -and $clips.Count -gt 0) {
            $ans = Show-GlassDialog -Title 'Your stream is ready' -Body ($lines -join ' ') -Detail 'On Found clips you can give them a headline, pick formats, then make them and mark them Ready to post.' -Glyph $script:Glyph.Check -Tone success -Primary 'Open Found clips' -Secondary 'Later' -IconPath $Icon
            if ($ans -eq 'Primary') { [void](Run-Hidden (Join-Path $PSScriptRoot 'Clip-Home.ps1') '-Page review') }
        } elseif ($didSplit) {
            $ans = Show-GlassDialog -Title "$($parts.Count) parts ready" -Body ($lines -join ' ') -Detail 'They are in a folder next to your original.' -Glyph $script:Glyph.Check -Tone success -Primary 'Show in Folder' -Secondary 'Done' -IconPath $Icon
            if ($ans -eq 'Primary') {
                if (Get-Command Show-ClipFile -ErrorAction SilentlyContinue) { [void](Show-ClipFile -Path $partsDir -Folder) }
                elseif (Test-ClipIsWindows) { Start-Process explorer.exe "`"$partsDir`"" }
            }
        } else {
            [void](Show-GlassDialog -Title 'No clips found' -Body 'Nothing in this stream stood out enough to cut a clip from.' -Detail $rec.Name -Glyph $script:Glyph.Info -Primary 'OK' -IconPath $Icon)
        }
    }
} finally {
    Exit-RecordingRun $run
    if ($mutex) { try { $mutex.ReleaseMutex() } catch { Add-SilentError $_ }; $mutex.Dispose() }
}
exit $exitCode
