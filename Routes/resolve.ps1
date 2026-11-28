# Routes for the Resolve page (Web\pages\resolve), as a STATUS page. Today's Resolve tab (Resolve-Tab.ps1, Resolve-Window.ps1) fits DaVinci Resolve's own window over the page;
# a browser cannot place another program's window, so this page shows what the app knows instead: whether Resolve is open (Get-ResolveInfo, Resolve-Timeline.ps1), the Resolve
# timelines Clip Studio built for each clip (record.timelines in each recording's clips.json, written by Resolve-Build.ps1's Add-ClipRecordTimeline), and the notes that came
# back from them (Import-ClipTimelineNotes). Nothing here starts, asks or changes Resolve, and nothing is written. ASCII-only source.
#   GET  /api/resolve            Resolve's state, the one line of guidance, and every recorded timeline with its notes, newest first
#   GET  /api/resolve/running    Resolve's state only (the page asks again while it is shown, as today's tab looked again every 400 ms)
. (Join-Path $script:CoreRoot 'Resolve-Timeline.ps1')
# TEST ONLY: the repo's own stand-in for Resolve (Clip-Library.ps1:390 loads it the same way): a test passes -Seam ResolveStub=<file> (needs -TestHooks) and that file replaces
# Get-ResolveInfo, so the tests can say Resolve is open or not without any program being looked at. Get-ClipSeam answers '' in normal use, so it is never loaded then.
$resolveStub = Get-ClipSeam 'ResolveStub'; if ($resolveStub -and [IO.File]::Exists($resolveStub)) { . $resolveStub }

# COPIED FROM Resolve-Build.ps1:92 (Get-ClipResolveDir): the folder a clip's timeline files are written to. Resolve-Build.ps1 itself is not loaded here: it loads the face
# finder (Reaction-Picture.ps1, which compiles code against System.Drawing at load), which this page has no use for.
function Get-ResolvePageDir([string]$MetaFile) { return (Join-Path (Split-Path $MetaFile -Parent) 'Resolve') }

# Resolve's state in the page's words. Today's tab says only "DaVinci Resolve is not open." (Resolve-Tab.ps1:25); when it is open the tab shows Resolve itself, so the open line
# is new words for the same fact, with what Get-ResolveInfo knows of it in the tooltip.
function Get-ResolvePageState {
    $i = Get-ResolveInfo
    $said = $(if ($i.Running) { 'DaVinci Resolve is open.' } else { 'DaVinci Resolve is not open.' })
    $full = $(if ($i.Running) { "DaVinci Resolve is open ($(if ([string]$i.Edition -and [string]$i.Edition -ne 'not known') { [string]$i.Edition } else { 'which one is not known' })). Clip Studio cannot show its window inside this page." }
              elseif ($i.Installed) { 'DaVinci Resolve is not open. Clip Studio never starts it.' } else { 'DaVinci Resolve is not open, and it was not found on this computer. Clip Studio never starts it.' })
    return [ordered]@{ Running = [bool]$i.Running; Installed = [bool]$i.Installed; Edition = [string]$i.Edition; Said = $said; SaidFull = $full }
}
# The song's name in a clip's record (the moment's song, else the entry's song), '' when it has none: what a list shows when no headline is written (the audit, ruling 7).
function Get-ResolveSongTitle($e) {
    foreach ($s in @($(if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song']) { $e.moment.song }), $(if ($e.PSObject.Properties['song']) { $e.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
# Every Resolve timeline on record, newest first: the recording, the clip, its headline and song, and each timeline as Add-ClipRecordTimeline wrote it, with its notes.
function Get-ResolveTimelineRows {
    $rows = @()
    foreach ($mf in @(Get-ClipMetaFiles (Get-RecordingFolder))) {
        $dir = Get-ResolvePageDir $mf
        foreach ($e in @(Read-ClipRecordEntries $mf)) {
            if (-not (Get-ClipHasRecord $e) -or -not $e.record.PSObject.Properties['timelines']) { continue }
            $base = [string]$e.clip
            # COPIED FROM Resolve-Timeline.ps1:141: where in the recording the clip starts, from its name (" at H-MM-SS")
            $clock = ''; if ($base -match ' at (\d+)-(\d\d)-(\d\d)$') { $clock = $(if ([int]$Matches[1] -gt 0) { "$([int]$Matches[1]):$($Matches[2]):$($Matches[3])" } else { "$([int]$Matches[2]):$($Matches[3])" }) }
            foreach ($t in @($e.record.timelines | ForEach-Object { $_ } | Where-Object { $_ })) {
                $fx = [string]$t.fcpxml
                $rows += [ordered]@{
                    Recording = (Split-Path (Split-Path $mf -Parent) -Leaf); Clip = $base; Headline = ([string]$e.title).Trim(); Song = (Get-ResolveSongTitle $e); Clock = $clock
                    Name = [string]$t.name; Version = $(if ($null -ne $t.version) { [int]$t.version } else { $null }); Layout = [string]$t.layout; Made = [string]$t.made; Project = [string]$t.project
                    Via = [string]$t.via; Imported = [bool]$t.imported; ResolveName = $(if ($t.PSObject.Properties['resolveName']) { [string]$t.resolveName } else { '' })
                    File = $fx; FileThere = [bool]($fx -and [IO.File]::Exists((Join-Path $dir $fx)))
                    Notes = @($t.notes | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [ordered]@{ When = [string]$_.when; By = [string]$_.by; Text = [string]$_.text; Frame = $_.frame; Seconds = $_.seconds } })
                }
            }
        }
    }
    return @($rows | Sort-Object @{ Expression = { $_.Made }; Descending = $true }, @{ Expression = { $_.Name } })
}

Register-ClipRoute -Method GET -Page resolve -Path '/api/resolve' -Handler {
    param($R)
    $rows = @(Get-ResolveTimelineRows)
    Out-ClipJson ([ordered]@{
        State = (Get-ResolvePageState)
        # The one line of guidance: the engine's own way to bring a timeline in by hand (Resolve-Timeline.ps1 $script:ResolveByHand), shown cut to 12 words (ruling 17).
        Guide = 'In Resolve: open a project, then File > Import > Timeline.'; GuideFull = [string]$script:ResolveByHand
        NotAcross = [string]$script:ResolveNotAcross
        Timelines = $rows; Count = $rows.Count
    })
}
Register-ClipRoute -Method GET -Page resolve -Path '/api/resolve/running' -Handler {
    param($R)
    Out-ClipJson (Get-ResolvePageState)
}
