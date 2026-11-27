# What happens when a stream recording finishes, as one step:
#   1. highlights are searched for in the background (cut, captioned and formatted as set in Settings)
#   2. the full recording is split into parts under 1 GB (asked first, always, or never - see Settings key "splitAfterStream")
#   3. when both are done, one window says what was made and offers to open Clip Review
# Started by the tray app for each new recording, or from the Clip Studio home window.
#   -Do highlights,split   only do the named parts, without asking (used by the home window buttons)
param([Parameter(Mandatory = $true)][string]$Path, [string[]]$Do)

$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Splitter\ClipSplitter.UI.ps1')
$Icon = Join-Path $PSScriptRoot 'Splitter\ClipSplitter.png'
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [stream] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
function Run-Hidden([string]$script, [string]$more) {
    return Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" $more"
}

if (-not (Test-Path $Path)) { Write-Log "recording not found: $Path"; return }
$rec = Get-Item $Path
if ($Do) { $Do = @($Do -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }) }

# One of these per recording at a time.
$mutex = New-Object Threading.Mutex($false, ('ClipStudioAfterStream-' + ($rec.BaseName -replace '[^\w]', '_')))
if (-not $mutex.WaitOne(0)) { return }
try {
    $s = Get-ClipSettings
    $raw = $null; try { $raw = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }
    $splitMode = if ($raw -and $raw.splitAfterStream) { [string]$raw.splitAfterStream } else { 'ask' }       # ask | always | never
    $autoHighlights = -not ($raw -and $raw.PSObject.Properties['autoHighlights'] -and $raw.autoHighlights -eq $false)
    $gb = [Math]::Round($rec.Length / 1e9, 1)
    $hlDir = Get-RecordingClipsFolder $rec.FullName
    $partsDir = Join-Path $rec.DirectoryName "$($rec.BaseName) clips"
    Write-Log "$($rec.Name): finished ($gb GB)"

    # 1) highlights, in the background
    $hl = $null
    $wantHl = if ($Do) { $Do -contains 'highlights' } else { $autoHighlights -and -not (Test-Path $hlDir) }
    if ($wantHl) { $hl = Run-Hidden (Join-Path $PSScriptRoot 'Find-Highlights.ps1') "-Path `"$($rec.FullName)`""; Write-Log "$($rec.Name): finding highlights" }

    # 2) parts under 1 GB
    $didSplit = $false
    $needSplit = $rec.Length -gt 1e9 -and -not (Test-Path $partsDir)
    $wantSplit = $false
    if ($Do) { $wantSplit = ($Do -contains 'split') -and $needSplit }
    elseif ($needSplit -and $splitMode -eq 'always') { $wantSplit = $true }
    elseif ($needSplit -and $splitMode -eq 'ask') {
        $body = "$($rec.Name) is $gb GB." + $(if ($hl) { ' Highlights are being found in the background.' } else { '' }) + ' Split the full recording into parts under 1 GB as well?'
        $ans = Show-GlassDialog -Title 'Stream recording finished' -Body $body -Detail 'Your original is kept. The parts go in a folder next to it.' -Glyph $script:Glyph.Cut -Primary 'Split' -Secondary 'Not Now' -IconPath $Icon
        $wantSplit = ($ans -eq 'Primary')
        Write-Log "$($rec.Name): split into parts? $(if ($wantSplit) { 'yes' } else { 'not now' })"
    }
    if ($wantSplit) {
        $p = Run-Hidden (Join-Path $PSScriptRoot 'Splitter\ClipSplitter.ps1') "-SplitFile `"$($rec.FullName)`" -ShowProgress -NoDoneDialog"
        $p.WaitForExit(); $didSplit = (Test-Path $partsDir)
    }

    # 3) wait for the highlights (finding plus formatting can take a while), then say what was made
    if ($hl) { $hl.WaitForExit() }
    $clips = @(Get-ChildItem $hlDir -File -Filter '* highlight ?? at *.mp4' -ErrorAction SilentlyContinue)
    $formatted = @(Get-ChildItem (Join-Path $hlDir 'Formatted') -File -Filter '*.mp4' -ErrorAction SilentlyContinue)
    $parts = @(Get-ChildItem $partsDir -File -Filter '*.mp4' -ErrorAction SilentlyContinue)
    $lines = @()
    if ($hl) { $lines += "$($clips.Count) clip$(if ($clips.Count -ne 1) { 's' }) found, $($formatted.Count) edited version$(if ($formatted.Count -ne 1) { 's' }) made." }
    if ($didSplit) { $lines += "Full recording split into $($parts.Count) part$(if ($parts.Count -ne 1) { 's' }) under 1 GB." }
    Write-Log "$($rec.Name): done - $($lines -join ' ')"
    if (-not $lines) { return }
    if ($hl -and $clips.Count -gt 0) {
        $ans = Show-GlassDialog -Title 'Your stream is ready' -Body ($lines -join ' ') -Detail 'On Found clips you can give them a headline, pick formats, then make them and mark them Ready to post.' -Glyph $script:Glyph.Check -Tone success -Primary 'Open Found clips' -Secondary 'Later' -IconPath $Icon
        if ($ans -eq 'Primary') { [void](Run-Hidden (Join-Path $PSScriptRoot 'Clip-Home.ps1') '-Page review') }
    } elseif ($didSplit) {
        $ans = Show-GlassDialog -Title "$($parts.Count) parts ready" -Body ($lines -join ' ') -Detail 'They are in a folder next to your original.' -Glyph $script:Glyph.Check -Tone success -Primary 'Show in Folder' -Secondary 'Done' -IconPath $Icon
        if ($ans -eq 'Primary') { Start-Process explorer.exe "`"$partsDir`"" }
    } else {
        [void](Show-GlassDialog -Title 'No clips found' -Body 'Nothing in this stream stood out enough to cut a clip from.' -Detail $rec.Name -Glyph $script:Glyph.Info -Primary 'OK' -IconPath $Icon)
    }
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
