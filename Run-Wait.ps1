# A run that waits after Story.
#
# When Settings says a run waits after Story ("runWaits": "story"), the finder stops once the moments are picked and
# writes them to story.json beside the recording's clips, with everything the cut needs (Find-Highlights.ps1). Nothing
# is cut. This file is how a page reads that list and records your calls on it before the rest is done:
#   hold a picked moment back        it is not cut, and is listed as held back by you
#   keep a moment the rules held     it is cut all the same, and its clip's history says it was you
# "Do the rest for me" then runs the finder again with -FromCut, which reads the file, cuts, makes and checks.
# Stages.ps1 loads this file. No window, no ffmpeg, nothing leaves the PC. ASCII-only source.

function Get-StoryWaitFile([string]$Dir) { return (Join-Path $Dir 'story.json') }
# The run that is waiting after Story for one recording's clips folder, as it was written, or $null when none is.
function Read-StoryWaiting([string]$Dir) { return (Read-StageJson (Get-StoryWaitFile $Dir)) }
# The moments of a waiting run as a page shows them: Rank, At (seconds into the recording), Clock, Length, Song,
# Moment (its parts, when it is one), Source, and HeldByYou.
function Get-StoryWaitingMoments($story) {
    $out = @(); if (-not $story) { return $out }; $n = 0
    foreach ($h in (Get-StageList2 $story.highlights)) {
        $n++; $mo = $null; if ($h.PSObject.Properties['Moment']) { $mo = $h.Moment }
        $len = [double]$h.Length; if ($mo -and $null -ne $mo.length) { $len = [double]$mo.length }
        $at = [double]$h.StartSec; if ($mo -and @(Get-StageList2 $mo.pieces).Count) { $at = [double]@(Get-StageList2 $mo.pieces)[0].start }
        $out += [pscustomobject]@{ Rank = $n; At = $at; Clock = (Get-StageClock $at); Length = $len; Song = $(if ($mo) { $mo.song } else { $null }); Moment = $mo; Source = [string]$h.Source
                                   Title = $(if ($h.PSObject.Properties['Title']) { ([string]$h.Title).Trim() } else { '' }); HeldByYou = [bool]($h.PSObject.Properties['hold'] -and $h.hold) }
    }
    return @($out)
}
function Save-StoryWaiting([string]$Dir, $story) { Save-TextSafe (Get-StoryWaitFile $Dir) (ConvertTo-Json $story -Depth 12) }
# Your call on one picked moment of a waiting run (by its number in the list): 'held' holds it back, 'kept' keeps it
# again. Returns $true when something changed.
function Set-StoryWaitingChoice([string]$Dir, [int]$Rank, [string]$Choice) {
    if ($Choice -notin 'held', 'kept') { throw "the choice is 'held' or 'kept', not '$Choice'" }
    $script:storyChanged = $false
    Invoke-StageLocked {
        $story = Read-StoryWaiting $Dir; if (-not $story) { return }
        $all = @(Get-StageList2 $story.highlights); if ($Rank -lt 1 -or $Rank -gt $all.Count) { return }
        $h = $all[$Rank - 1]; $isHeld = [bool]($h.PSObject.Properties['hold'] -and $h.hold)
        if ($Choice -eq 'held' -and -not $isHeld) { $h | Add-Member -NotePropertyName hold -NotePropertyValue ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s') }) -Force; $script:storyChanged = $true }
        elseif ($Choice -eq 'kept' -and $isHeld) { $h.PSObject.Properties.Remove('hold'); $script:storyChanged = $true }
        if ($script:storyChanged) { $story.highlights = @($all); Save-StoryWaiting $Dir $story }
    }
    return [bool]$script:storyChanged
}
# Your call on one moment the rules held back, in a waiting run (by where it is in the recording, "at"): keep it, so
# that it is cut with the rest, or take that back. Returns $true when something changed.
function Set-StoryHeldKeep([string]$Dir, [double]$At, [bool]$Keep) {
    $script:storyChanged = $false
    Invoke-StageLocked {
        $story = Read-StoryWaiting $Dir; if (-not $story) { return }
        $all = @(Get-StageList2 $story.held); $k = $all | Where-Object { [Math]::Abs([double]$_.at - $At) -lt 0.26 } | Select-Object -First 1; if (-not $k) { return }
        $isKept = [bool]($k.PSObject.Properties['keep'] -and $k.keep)
        if ($Keep -and -not $isKept) { $k | Add-Member -NotePropertyName keep -NotePropertyValue ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date).ToString('s') }) -Force; $script:storyChanged = $true }
        elseif (-not $Keep -and $isKept) { $k.PSObject.Properties.Remove('keep'); $script:storyChanged = $true }
        if ($script:storyChanged) { $story.held = @($all); Save-StoryWaiting $Dir $story }
    }
    return [bool]$script:storyChanged
}
