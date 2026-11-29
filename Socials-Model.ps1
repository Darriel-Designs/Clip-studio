# My socials, as a model: what the form shows, the tag as it will read, what is typed checked box by box, and the line under Save. Nothing here draws a window.
# Used by the web page's route (Routes\socials.ps1) and by today's window (Clip-Socials.ps1), so both show the same answer on every machine.
# The socials themselves are Common.ps1's (Get-Socials, Save-Socials, Get-SocialTag, Get-SocialParts, $script:SocialPlatforms, socials.json in $script:SocialsFile).
#   Get-SocialSeconds        a saved number of seconds as one of the form's choices 3, 4, 6, 8 (a tie broken on purpose, the same under 5.1 and 7)
#   Get-SocialsForm          the saved socials as the form shows them
#   Get-SocialsPreview       the tag as it will read, and whether it is dimmed and the seconds row counts
#   Test-SocialsText         one typed box: a string no longer than its box takes, no control character
#   Merge-SocialsTyped       what is typed now over the saved socials (every box trimmed), or a sentence saying what is wrong
#   Get-SocialsSaveLine      the line under Save (whole, and cut to 12 words or fewer) and the log line
# Dot-source after Common.ps1 (it loads it itself when that is not done). ASCII-only source.

if (-not (Get-Command Get-Socials -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }

# The longest each box takes, the choices each row offers: today's XAML (Clip-Socials.ps1: MaxLength 40 on a handle, 60 on anything else, 24 on the words in front; the choices).
$script:SocialsLimits = [ordered]@{ handle = 40; other = 60; lead = 24 }
$script:SocialsShow = @('end', 'whole', 'off'); $script:SocialsSeconds = @(3, 4, 6, 8); $script:SocialsPositions = @('bottom', 'top')
# Each handle box's example, shown in its tooltip (was Clip-Socials.ps1:15).
$script:SocialsHints = [ordered]@{ TikTok = '@yourname'; Instagram = '@yourname'; YouTube = '@yourchannel'; Twitch = 'yourname'; Kick = 'yourname'; X = '@yourname' }

# A saved number of seconds (socials.json holds 2 to 15) as the nearest of the form's choices 3, 4, 6, 8.
# Two are equally near only for 5 (4 or 6) and 7 (6 or 8); both ties go to 6. That is what the Windows app showed (Windows PowerShell 5.1's Sort-Object put 6 first for
# both, measured 11-28), so Windows does not change; PowerShell 7's stable sort gave 4 for a saved 5, which a Mac would have shown. Now no host's sort decides it.
function Get-SocialSeconds($Saved) {
    $n = 4; try { $n = [int]$Saved } catch { $n = 4 }
    $best = $null; $bestD = [int]::MaxValue
    foreach ($c in $script:SocialsSeconds) {
        $d = [Math]::Abs($c - $n)
        if ($d -lt $bestD -or ($d -eq $bestD -and $c -eq 6)) { $best = $c; $bestD = $d }
    }
    return [int]$best
}

# The saved socials as today's form shows them (was Clip-Socials.ps1:120-129, Show-Form): a 'show' or 'position' the form has no choice for falls back to the first choice;
# the seconds become Get-SocialSeconds.
function Get-SocialsForm($o) {
    if (-not $o) { $o = Get-Socials }
    $show = [string]$o.show; if ($script:SocialsShow -notcontains $show) { $show = 'end' }
    $pos = [string]$o.position; if ($script:SocialsPositions -notcontains $pos) { $pos = 'bottom' }
    $h = [ordered]@{}; foreach ($p in $script:SocialPlatforms) { $h[$p] = [string]$o.handles[$p] }
    return [ordered]@{ show = $show; seconds = (Get-SocialSeconds $o.seconds); position = $pos; lead = [string]$o.lead; other = [string]$o.other; handles = $h }
}

# The tag as it will read, for one set of socials (was Clip-Socials.ps1:133-151, Update-Preview): the lead words when there is a tag, then each filled-in handle with its logo
# (Get-SocialParts, in the platforms' order), then the extra line; dimmed when there is no tag or the tag is off; the seconds row only counts when shown at the end.
function Get-SocialsPreview($o) {
    if (-not $o) { $o = Get-Socials }
    $tag = Get-SocialTag $o -EvenIfOff
    $parts = @(Get-SocialParts $o | ForEach-Object { [ordered]@{ Platform = [string]$_.Platform; Handle = [string]$_.Handle; Logo = [string]$_.Logo } })
    return [ordered]@{
        Tag = [string]$tag; Shown = [string](Get-SocialTag $o); Lead = ([string]$o.lead).Trim(); Other = ([string]$o.other).Trim(); Parts = $parts
        Dim = [bool](-not $tag -or [string]$o.show -eq 'off'); SecondsOn = ([string]$o.show -eq 'end')
    }
}

# One typed box: a string, no longer than its box takes, no control character. '' for nothing sent; $null when it is not acceptable.
function Test-SocialsText($v, [int]$Max) {
    if ($null -eq $v) { return '' }
    if (-not ($v -is [string])) { return $null }
    if ($v.Length -gt $Max -or $v -match '[\x00-\x1F\x7F]') { return $null }
    return $v
}

# What is typed now, over the saved socials (was Clip-Socials.ps1:111-119, Read-Form: every box trimmed). $Typed holds the boxes by name (show, position, lead, other and one per
# platform); a missing or empty show or position keeps the saved one. Returns the socials, or a sentence saying what is wrong.
function Merge-SocialsTyped($Typed) {
    $o = Get-Socials
    $show = [string]$Typed['show']; if ($show) { if ($script:SocialsShow -notcontains $show) { return 'Show it at the end, the whole clip, or off.' }; $o.show = $show }
    $pos = [string]$Typed['position']; if ($pos) { if ($script:SocialsPositions -notcontains $pos) { return 'The tag goes at the bottom or the top.' }; $o.position = $pos }
    $lead = Test-SocialsText $Typed['lead'] $script:SocialsLimits.lead; if ($null -eq $lead) { return "The words in front take $($script:SocialsLimits.lead) characters at most." }
    $other = Test-SocialsText $Typed['other'] $script:SocialsLimits.other; if ($null -eq $other) { return "Anything else takes $($script:SocialsLimits.other) characters at most." }
    $o.lead = $lead.Trim(); $o.other = $other.Trim()
    foreach ($p in $script:SocialPlatforms) {
        $h = Test-SocialsText $Typed[$p] $script:SocialsLimits.handle; if ($null -eq $h) { return "A $p handle takes $($script:SocialsLimits.handle) characters at most." }
        $o.handles[$p] = $h.Trim()
    }
    return $o
}

# The line under Save, and the log line, for socials just saved (was Clip-Socials.ps1:156-160, Save-Form). Full is today's sentence; Said is the same cut to 12 words or fewer
# (the audit, ruling 17): only the third sentence is longer (24 words), and its first clause is what is shown, with the whole sentence as its tooltip.
function Get-SocialsSaveLine($o) {
    $tag = Get-SocialTag $o
    $full = $(if (-not (Get-SocialTag $o -EvenIfOff)) { 'Saved. No handles are filled in, so nothing is shown on clips.' }
              elseif ([string]$o.show -eq 'off') { 'Saved. The tag is off, so clips are made without it.' }
              else { 'Saved. Clips made from now on carry this tag. To add it to a clip you already made, make that clip again (Make clip, or Ask for changes).' })
    $short = $(if ($full.StartsWith('Saved. Clips made from now on')) { 'Saved. Clips made from now on carry this tag.' } else { $full })
    return [ordered]@{ Said = $short; Full = $full; Log = "socials saved (tag: $(if ($tag) { [string]$o.show } else { 'nothing shown' }))" }
}
