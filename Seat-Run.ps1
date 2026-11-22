# The work a seat's desk starts, run in its own hidden process by the Stages page (making a clip takes minutes, and a
# page must not freeze while it does). Three things, each through the one door in Seats.ps1:
#   -SendBack   you send a clip back to a seat with a note (Send-ClipBack). The AI is never called.
#   -HandOn     you are done at a seat that waited for you, or you changed a clip at a desk: the clips move on down the
#               line, and are made when they pass the Designer (Invoke-CrewHandOn)
#   -Ops        the app's own routing on one recording's clips: a clip the Gate's measured checks refused goes back to
#               the seat whose stage failed, inside the caps (Invoke-CrewOps)
# Nothing here sends anything anywhere.
#
#   .\Seat-Run.ps1 -SendBack -MetaFile <clips.json> -Clip <clip> -Seat editor -NoteFile <txt> [-MakeRule] [-ResultFile <json>]
#   .\Seat-Run.ps1 -HandOn -Dir <the recording's clips folder> [-Clip <clip>] [-ResultFile <json>]
#   .\Seat-Run.ps1 -Ops -Dir <the recording's clips folder> [-ResultFile <json>]
# ASCII-only source.
param([switch]$SendBack, [switch]$HandOn, [switch]$Ops, [string]$MetaFile, [string]$Dir, [string]$Clip, [string]$Seat, [string]$Note, [string]$NoteFile, [switch]$MakeRule,
      [string]$SettingsOverride, [string]$ResultFile, [switch]$NoRemake)

$ErrorActionPreference = 'Stop'
# Send-Back.ps1, loaded below for its functions, has parameters of its own with the same names (MetaFile, Clip, Note ...):
# loading it would empty these. So what this script was asked is kept under names of its own first.
$srMeta = $MetaFile; $srDir = $Dir; $srClip = $Clip; $srSeat = $Seat; $srNote = $Note; $srNoteFile = $NoteFile; $srRule = [bool]$MakeRule; $srSet = $SettingsOverride; $srResult = $ResultFile; $srRemake = (-not $NoRemake)
$srDo = $(if ($SendBack) { 'back' } elseif ($HandOn) { 'handon' } elseif ($Ops) { 'ops' } else { '' })
. (Join-Path $PSScriptRoot 'Common.ps1')
if ($srSet -and (Test-Path -LiteralPath $srSet)) { $script:SettingsFile = $srSet }
. (Join-Path $PSScriptRoot 'Stages.ps1')
. (Join-Path $PSScriptRoot 'Send-Back.ps1')
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [seats] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$out = [pscustomobject]@{ Ok = $false; Said = 'Nothing was asked for.' }
try {
    if ($srDo -eq 'back') {
        if ($srNoteFile -and (Test-Path -LiteralPath $srNoteFile)) { $srNote = [IO.File]::ReadAllText($srNoteFile) }
        $r = Send-ClipBack $srMeta $srClip $srSeat 'you' '' '' '' $srNote $srRule $srSet $srRemake
        $out = [pscustomobject]@{ Ok = [bool]$r.Ok; Said = [string]$r.Said; Rule = [bool]$r.Rule }
        # after your own send-back the app may send the clip back once more by itself, then it waits for you
        if ($r.Ok -and $r.Sent -and $srRemake) { try { foreach ($l in @(Invoke-CrewOps (Split-Path $srMeta -Parent) @($srClip) $srSet)) { Write-Log "ops: $l"; $out.Said += ' Then: ' + ($l -replace '^[^:]+: ', '') } } catch { Write-Log "ops after your send-back failed: $($_.Exception.Message)" } }
        Write-Log "${srClip}: sent back to $(Get-CrewThe $srSeat) by you, with the note `"$srNote`"$(if ($r.Rule) { ' (now a rule for that seat)' }). $($out.Said)"
    } elseif ($srDo -eq 'handon') {
        $r = Invoke-CrewHandOn $srDir $srSet $srRemake $srClip
        $out = [pscustomobject]@{ Ok = [bool]$r.Ok; Said = [string]$r.Said; From = [string]$r.From; To = [string]$r.To }
        Write-Log "$(Split-Path $srDir -Leaf): handed on by you$(if ($r.From) { " from $(Get-CrewThe $r.From)" })$(if ($r.To) { " to $(Get-CrewThe $r.To)" }). $($r.Said)"
    } elseif ($srDo -eq 'ops') {
        $lines = @(Invoke-CrewOps $srDir $(if ($srClip) { @($srClip) } else { @() }) $srSet $srRemake)
        foreach ($l in $lines) { Write-Log "ops: $l" }
        $out = [pscustomobject]@{ Ok = $true; Said = $(if ($lines.Count) { $lines -join ' ' } else { 'Nothing needed sending back.' }) }
    }
} catch {
    $out = [pscustomobject]@{ Ok = $false; Said = "It did not finish: $($_.Exception.Message)" }
    Write-Log "the seat's work did not finish: $($_.Exception.Message)"
}
if ($srResult) { try { [IO.File]::WriteAllText($srResult, ($out | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false))) } catch { Add-SilentError $_ } }
$out.Said
