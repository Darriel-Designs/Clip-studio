# +15 s start / +15 s end for one found clip (Clip-Review.ps1:716-768, the window's EarlierButton and LaterButton; item 36 of the engine work list): more footage is
# pulled from the full recording onto the start or the end, copied without re-encoding, and the found clip is replaced. The clip's record keeps how much was added
# (leadAdded / tailAdded), and on the start the payoff moves with it. Run as a job by the web server (Routes\review.ps1), so a long recording does not hold a request.
#   -Path        the found clip (a file Get-FoundClipFiles lists)
#   -Side        start | end
#   -Seconds     how much to add (default 15; at the start never more than the recording has before the clip)
#   -Payoff      the payoff the form shows, in seconds into the clip (the start moves it by what was added); -1 = the record's own
#   -ResultFile  the answer, as JSON: { ok, cancelled, side, said, tip, gained, at, error }
#   -StopFile    when this file appears the work stops: ffmpeg is ended, its part-made file removed, the clip left as it was, and the answer says "cancelled"
# Exit codes: 0 footage added; 2 nothing to add (the recording ends there, or starts there); 3 cancelled; 1 anything else (the clip is unchanged).
# Host-neutral: no window, no Windows-only call; ffmpeg is found by the engine (Get-ClipFfmpeg). ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][ValidateSet('start', 'end')][string]$Side, [ValidateRange(1, 120)][double]$Seconds = 15,
      [double]$Payoff = -1, [string]$ResultFile, [string]$StopFile)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Review-Model.ps1')
$utf8 = New-Object Text.UTF8Encoding($false)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-ExtendLog([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [found clips] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$script:part = $null
function Stop-Extend([int]$Code, [hashtable]$Answer) {
    if ($script:part -and (Test-Path -LiteralPath $script:part)) { Remove-Item -LiteralPath $script:part -Force -ErrorAction SilentlyContinue }
    $a = [ordered]@{ ok = ($Code -eq 0); cancelled = ($Code -eq 3); side = $Side; said = ''; tip = ''; gained = 0; at = 0; error = '' }
    foreach ($k in $Answer.Keys) { $a[$k] = $Answer[$k] }
    if ($ResultFile) { try { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json -InputObject $a), $utf8) } catch { Add-SilentError $_ } }
    exit $Code
}
# The stop file, asked between steps and while ffmpeg runs. (Piece P3's Test-ClipStop is to be the engine's one way of asking; this is the same test, a file that exists.)
function Test-ExtendStop { return [bool]($StopFile -and (Test-Path -LiteralPath $StopFile)) }
function Stop-IfAsked { if (Test-ExtendStop) { Write-ExtendLog "$($clip.Base): +15 s $Side stopped; the clip is unchanged"; Stop-Extend 3 @{ said = 'Stopped. The clip is unchanged.' } } }
# ffmpeg as Invoke-ClipFfmpeg runs it (the same quoting, no window), but watched: the stop file ends it.
function Invoke-ExtendFfmpeg([string]$Exe, [string[]]$FfArgs) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = ($FfArgs | ForEach-Object { if ($_ -match '[\s;\[\]&]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $err = $p.StandardError.ReadToEndAsync()
    while (-not $p.WaitForExit(200)) {
        if (Test-ExtendStop) { try { $p.Kill() } catch { Add-SilentError $_ }; [void]$p.WaitForExit(5000); Stop-IfAsked }
    }
    $p.WaitForExit()
    return [pscustomobject]@{ ExitCode = $p.ExitCode; Error = $(if ($err.Wait(5000)) { $err.Result } else { '' }) }
}

$clip = Find-RvClip $Path
if (-not $clip) { Stop-Extend 1 @{ said = 'Not a found clip. Nothing was changed.'; error = "not a found clip: $Path" } }
Stop-IfAsked
$refused = Test-RvExtend $clip $Side
if ($refused) { Stop-Extend 2 @{ said = $refused.Error } }
$rec = Find-RvRecording $clip
$ff = Get-ClipFfmpeg
$meta = Get-RvMeta $clip
$lead = $(if (Get-RvProp $meta 'leadAdded') { [double]$meta.leadAdded } else { 0.0 }); $tail = $(if (Get-RvProp $meta 'tailAdded') { [double]$meta.tailAdded } else { 0.0 })
if ($Payoff -lt 0) { $Payoff = $(if ($null -ne (Get-RvProp $meta 'payoff')) { [double]$meta.payoff } else { 0.0 }) }
$curStart = Get-RvClipStart $clip
$oldDur = Get-RvSeconds $clip.Path; if ($oldDur -le 0) { Stop-Extend 1 @{ said = 'The clip could not be measured. It is unchanged.' } }
Stop-IfAsked
$script:part = Join-Path (Get-RvTemp) ("{0}-{1}.mp4" -f $Side, [Guid]::NewGuid().ToString('N'))
$num = { param([double]$v) $v.ToString('0.###', $script:RvInv) }
if ($Side -eq 'start') {
    $add = [Math]::Min($Seconds, $curStart); $newStart = $curStart - $add
    $r = Invoke-ExtendFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', (& $num $newStart), '-i', $rec.FullName, '-t', (& $num ($oldDur + $add)), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $script:part)
    $newDur = $(if ($r.ExitCode -eq 0) { Get-RvSeconds $script:part } else { 0.0 })
    if ($newDur -le $oldDur) { Write-ExtendLog "$($clip.Base): start earlier failed: $($r.Error)"; Stop-Extend 1 @{ said = 'Could not add earlier footage. The clip is unchanged.'; error = [string]$r.Error } }
} else {
    $r = Invoke-ExtendFfmpeg $ff @('-hide_banner', '-loglevel', 'error', '-y', '-ss', (& $num $curStart), '-i', $rec.FullName, '-t', (& $num ($oldDur + $Seconds)), '-map', '0', '-c', 'copy', '-movflags', '+faststart', $script:part)
    $newDur = $(if ($r.ExitCode -eq 0) { Get-RvSeconds $script:part } else { 0.0 })
    if ($newDur -le $oldDur + 0.5) {
        if ($r.ExitCode -eq 0) { Stop-Extend 2 @{ said = 'The recording ends here: no later footage to add.' } }
        Write-ExtendLog "$($clip.Base): end later failed: $($r.Error)"; Stop-Extend 1 @{ said = 'Could not add later footage. The clip is unchanged.'; error = [string]$r.Error }
    }
}
Stop-IfAsked      # the last moment a stop is taken: after this the found clip is replaced
try { Move-Item -LiteralPath $script:part -Destination $clip.Path -Force -ErrorAction Stop } catch { Stop-Extend 1 @{ said = "Could not replace the clip: $($_.Exception.Message)"; error = $_.Exception.Message } }
$script:part = $null
$gained = $newDur - $oldDur
if ($Side -eq 'start') { Set-RvMeta $clip @{ leadAdded = [Math]::Round($lead + $gained, 1); payoff = [Math]::Round($Payoff + $gained, 1) } }
else { Set-RvMeta $clip @{ tailAdded = [Math]::Round($tail + $gained, 1) } }
$n = [int][Math]::Round($gained)
Write-ExtendLog "$($clip.Base): $Side moved $([Math]::Round($gained, 1)) s $(if ($Side -eq 'start') { 'earlier' } else { 'later' })"
if ($Side -eq 'start') {
    Stop-Extend 0 @{ gained = [Math]::Round($gained, 2); at = 0; said = "Added $n seconds to the start. Press again for more."
        tip = "Added $n seconds to the start. Press again for more. Versions and CapCut projects made before still have the old start: press Send to CapCut (or Make clip) to get one with the new start." }
}
Stop-Extend 0 @{ gained = [Math]::Round($gained, 2); at = [Math]::Max(0.0, $oldDur - 3); said = "Added $n seconds to the end. Press again for more."
    tip = "Added $n seconds to the end. Press again for more. If the big moment is now later, mark it with Payoff is here. Versions made before still have the old ending: press Make clip to get one with the new one." }
