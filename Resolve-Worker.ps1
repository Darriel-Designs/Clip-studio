# Open in Resolve and Bring my notes in, for one finished clip: the slow part, run as its own hidden process so no screen waits for it. It answers in a result file:
#   { ok: true|false, said: "<one plain line>", show: "<the timeline file to show in its folder, or ''>" }
#   -Kind open    builds the clip's timeline from its record (Resolve-Build.ps1 New-ClipTimelineBuild): the script way when Resolve is ALREADY open (it is asked to build
#                 it; a project of his that is open is never switched: "Resolve is busy with ..."), else the file way (a timeline file to import by hand)
#   -Kind notes   reads the markers on the clip's newest Resolve timeline and brings the new ones in as notes in its record; only when Resolve is open
# Resolve is never started, closed or focused here. This is the worker Clip-Library.ps1:402-434 writes to a temp file and runs, as a fixed engine script (engine list
# item 37); the web Library's job runs it. ASCII-only source.
# TESTS ONLY: CLIP_RESOLVE_STUB (Get-ResolveInfo's stand-in answer, Resolve-Timeline.ps1) and CLIP_RESOLVE_FAKE (the helper's stand-in Resolve, helpers\resolve_import.py)
# come from the environment; CLIPSTUDIO_RESOLVE_STUB (a .ps1 stand-in of the build and notes functions, as the WPF screen's tests use it) is loaded after the engine.
param([ValidateSet('open', 'notes')][string]$Kind = 'open', [string]$MetaFile, [string]$Base, [string]$Layout = '', [string]$ResultFile)
$ErrorActionPreference = 'Stop'
function Save-Answer([bool]$ok, [string]$said, [string]$show = '') { if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json -InputObject ([pscustomobject]@{ ok = $ok; said = $said; show = $show }) -Compress), (New-Object Text.UTF8Encoding($false))) } }
try {
    if (-not $MetaFile -or -not $Base) { Save-Answer $false 'No clip was named.'; return }
    . (Join-Path $PSScriptRoot 'Common.ps1'); . (Join-Path $PSScriptRoot 'Resolve-Timeline.ps1'); . (Join-Path $PSScriptRoot 'Resolve-Build.ps1')
    if ($env:CLIPSTUDIO_RESOLVE_STUB) { . $env:CLIPSTUDIO_RESOLVE_STUB }
    $info = Get-ResolveInfo
    if ($Kind -eq 'open') {
        $via = 'fcpxml'; if ($info.Running) { $via = 'script' }
        $b = New-ClipTimelineBuild $MetaFile $Base $Layout $via
        if (-not $b.Ok) { Save-Answer $false ([string]$b.Said); return }
        if ($b.Imported) { Save-Answer $true "It is in Resolve as ""$($b.Plan.Timeline)""."; return }
        if ($via -eq 'script') { $s = [string]$b.Said; if ($s -notmatch 'File > Import > Timeline') { $s += ' In Resolve: File > Import > Timeline.' }; Save-Answer $true $s $b.Fcpxml; return }
        Save-Answer $true "DaVinci Resolve is not open. The timeline file is written: in Resolve, File > Import > Timeline." $b.Fcpxml
        return
    }
    if (-not $info.Running) { Save-Answer $false 'DaVinci Resolve is not open.'; return }
    $en = Get-ClipEntry $MetaFile $Base
    $tls = @(); if ($en -and (Get-ClipHasRecord $en) -and $en.record.PSObject.Properties['timelines']) { $tls = @($en.record.timelines | ForEach-Object { $_ } | Where-Object { $_ }) }
    if (-not $tls.Count) { Save-Answer $false 'No Resolve timeline for this clip yet: press Open in Resolve first.'; return }
    $t = $tls | Sort-Object { [int]$_.version } | Select-Object -Last 1; $name = [string]$t.name
    $r = Read-ClipTimelineNotes $name
    if (-not $r.Ok) { Save-Answer $false "Resolve did not give the notes: $($r.Why)"; return }
    $rows = @($r.Rows | ForEach-Object { $_ } | Where-Object { $_ })
    if (-not $rows.Count) { Save-Answer $true 'There are no notes on that timeline yet.'; return }
    $have = @($t.notes | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { "$([long]$_.frame)|$(([string]$_.text) -replace '^\[[^\]]*\]\s*', '')" })
    $fresh = @($rows | Where-Object { $k = "$([long]$_.Frame)|$((@([string]$_.Name, [string]$_.Note) | Where-Object { $_ -and $_.Trim() }) -join ': ')"; $have -notcontains $k })
    if (-not $fresh.Count) { Save-Answer $true 'Those notes are already in. None are new.'; return }
    $n = [int](Import-ClipTimelineNotes $MetaFile $Base $name $fresh)
    Save-Answer $true "$n $(if ($n -eq 1) { 'note came' } else { 'notes came' }) in from Resolve."
} catch { Save-Answer $false "It did not work: $($_.Exception.Message)" }
