# Routes for the My socials page (Web\pages\socials; today's Clip-Socials.ps1). Every value is the engine's own (Common.ps1: Get-Socials, Save-Socials, Get-SocialTag,
# Get-SocialParts, $script:SocialPlatforms); socials.json is where Common.ps1 keeps it ($script:SocialsFile, which the tests move with the server's -Seam SocialsFile=<file>: the server sets the engine's CLIP_SOCIALS_FILE from it). ASCII-only source.
#   GET  /api/socials           the saved socials as the form shows them (Show-Form), the platforms in order, the choices and the tag as it will read
#   GET  /api/socials/tag       ?show=&lead=&other=&TikTok=&Instagram=... the tag as it will read for what is typed now (Update-Preview), nothing saved
#   POST /api/socials/save      { show, seconds, position, lead, other, handles: { TikTok, Instagram, YouTube, Twitch, Kick, X } }   Save-Socials (Save-Form)

# The longest each box takes, the choices each row offers: today's XAML (Clip-Socials.ps1:22 MaxLength 40, :48 MaxLength 60, :90 MaxLength 24, :62-85 the choices).
$script:SocialsLimits = [ordered]@{ handle = 40; other = 60; lead = 24 }
$script:SocialsShow = @('end', 'whole', 'off'); $script:SocialsSeconds = @(3, 4, 6, 8); $script:SocialsPositions = @('bottom', 'top')
# COPIED FROM Clip-Socials.ps1:15 (each handle box's example, shown in its tooltip)
$script:SocialsHints = [ordered]@{ TikTok = '@yourname'; Instagram = '@yourname'; YouTube = '@yourchannel'; Twitch = 'yourname'; Kick = 'yourname'; X = '@yourname' }

# The saved socials as today's form shows them. COPIED FROM Clip-Socials.ps1:120-129 (Show-Form): a 'show' or 'position' the form has no choice for falls back to the
# first choice; the seconds become the nearest of 3, 4, 6, 8 (the first of two equally near).
function Get-SocialsForm($o) {
    $show = [string]$o.show; if ($script:SocialsShow -notcontains $show) { $show = 'end' }
    $pos = [string]$o.position; if ($script:SocialsPositions -notcontains $pos) { $pos = 'bottom' }
    $secs = $script:SocialsSeconds | Sort-Object { [Math]::Abs([int]$_ - [int]$o.seconds) } | Select-Object -First 1
    $h = [ordered]@{}; foreach ($p in $script:SocialPlatforms) { $h[$p] = [string]$o.handles[$p] }
    return [ordered]@{ show = $show; seconds = [int]$secs; position = $pos; lead = [string]$o.lead; other = [string]$o.other; handles = $h }
}
# The tag as it will read, for one set of socials. COPIED FROM Clip-Socials.ps1:133-151 (Update-Preview): the lead words when there is a tag, then each filled-in handle with
# its logo (Get-SocialParts, in the platforms' order), then the extra line; dimmed when there is no tag or the tag is off; the seconds row only counts when shown at the end.
function Get-SocialsPreview($o) {
    $tag = Get-SocialTag $o -EvenIfOff
    $parts = @(Get-SocialParts $o | ForEach-Object { [ordered]@{ Platform = [string]$_.Platform; Handle = [string]$_.Handle; Logo = [string]$_.Logo } })
    return [ordered]@{
        Tag = [string]$tag; Shown = [string](Get-SocialTag $o); Lead = ([string]$o.lead).Trim(); Other = ([string]$o.other).Trim(); Parts = $parts
        Dim = [bool](-not $tag -or [string]$o.show -eq 'off'); SecondsOn = ([string]$o.show -eq 'end')
    }
}
# One text field from a request: a string, no longer than its box takes, no control character. $null when it is not.
function Test-SocialsText($v, [int]$Max) {
    if ($null -eq $v) { return '' }
    if (-not ($v -is [string])) { return $null }
    if ($v.Length -gt $Max -or $v -match '[\x00-\x1F\x7F]') { return $null }
    return $v
}
# What is typed now, over the saved socials (COPIED FROM Clip-Socials.ps1:111-119, Read-Form: every box trimmed). Returns the socials, or a sentence saying what is wrong.
function ConvertTo-SocialsFromQuery($R) {
    $o = Get-Socials
    $show = Get-ClipQuery $R 'show'; if ($show) { if ($script:SocialsShow -notcontains $show) { return 'Show it at the end, the whole clip, or off.' }; $o.show = $show }
    $pos = Get-ClipQuery $R 'position'; if ($pos) { if ($script:SocialsPositions -notcontains $pos) { return 'The tag goes at the bottom or the top.' }; $o.position = $pos }
    $lead = Test-SocialsText (Get-ClipQuery $R 'lead') $script:SocialsLimits.lead; if ($null -eq $lead) { return "The words in front take $($script:SocialsLimits.lead) characters at most." }
    $other = Test-SocialsText (Get-ClipQuery $R 'other') $script:SocialsLimits.other; if ($null -eq $other) { return "Anything else takes $($script:SocialsLimits.other) characters at most." }
    $o.lead = $lead.Trim(); $o.other = $other.Trim()
    foreach ($p in $script:SocialPlatforms) {
        $h = Test-SocialsText (Get-ClipQuery $R $p) $script:SocialsLimits.handle; if ($null -eq $h) { return "A $p handle takes $($script:SocialsLimits.handle) characters at most." }
        $o.handles[$p] = $h.Trim()
    }
    return $o
}

Register-ClipRoute -Method GET -Page socials -Path '/api/socials' -Handler {
    param($R)
    $o = Get-Socials
    Out-ClipJson ([ordered]@{
        Platforms = @($script:SocialPlatforms); Hints = $script:SocialsHints; Limits = $script:SocialsLimits
        Choices = [ordered]@{ Show = $script:SocialsShow; Seconds = $script:SocialsSeconds; Position = $script:SocialsPositions }
        Form = (Get-SocialsForm $o); Preview = (Get-SocialsPreview $o)
    })
}
Register-ClipRoute -Method GET -Page socials -Path '/api/socials/tag' -Handler {
    param($R)
    $o = ConvertTo-SocialsFromQuery $R
    if ($o -is [string]) { return (Out-ClipError 400 $o) }
    Out-ClipJson (Get-SocialsPreview $o)
}
Register-ClipRoute -Method POST -Page socials -Path '/api/socials/save' -MaxBody 4096 -Handler {
    param($R)
    $b = $R.Body
    if (-not ($b -is [Management.Automation.PSCustomObject])) { return (Out-ClipError 400 'No socials were sent.') }
    foreach ($k in $b.PSObject.Properties.Name) { if ($k -cnotin 'show', 'seconds', 'position', 'lead', 'other', 'handles') { return (Out-ClipError 400 "'$k' is not part of your socials.") } }
    $show = $b.show; if (-not ($show -is [string]) -or $script:SocialsShow -cnotcontains $show) { return (Out-ClipError 400 'Show it at the end, the whole clip, or off.') }
    $pos = $b.position; if (-not ($pos -is [string]) -or $script:SocialsPositions -cnotcontains $pos) { return (Out-ClipError 400 'The tag goes at the bottom or the top.') }
    $secs = $b.seconds; if (-not ($secs -is [int] -or $secs -is [long]) -or $script:SocialsSeconds -notcontains [int]$secs) { return (Out-ClipError 400 'The seconds at the end are 3, 4, 6 or 8.') }
    $lead = Test-SocialsText $b.lead $script:SocialsLimits.lead; if ($null -eq $lead -or $null -eq $b.lead) { return (Out-ClipError 400 "The words in front take $($script:SocialsLimits.lead) characters at most.") }
    $other = Test-SocialsText $b.other $script:SocialsLimits.other; if ($null -eq $other -or $null -eq $b.other) { return (Out-ClipError 400 "Anything else takes $($script:SocialsLimits.other) characters at most.") }
    $hs = $b.handles; if (-not ($hs -is [Management.Automation.PSCustomObject])) { return (Out-ClipError 400 'No handles were sent.') }
    foreach ($k in $hs.PSObject.Properties.Name) { if ($script:SocialPlatforms -cnotcontains $k) { return (Out-ClipError 400 "'$k' is not one of the platforms.") } }
    $o = Get-Socials
    foreach ($p in $script:SocialPlatforms) {
        if (-not $hs.PSObject.Properties[$p]) { return (Out-ClipError 400 "No $p handle was sent (send it empty to leave it out).") }
        $h = Test-SocialsText $hs.$p $script:SocialsLimits.handle; if ($null -eq $h -or $null -eq $hs.$p) { return (Out-ClipError 400 "A $p handle takes $($script:SocialsLimits.handle) characters at most.") }
        $o.handles[$p] = $h.Trim()
    }
    $o.show = $show; $o.seconds = [int]$secs; $o.position = $pos; $o.lead = $lead.Trim(); $o.other = $other.Trim()
    Use-ClipLock { Save-Socials $o }
    # COPIED FROM Clip-Socials.ps1:156-160 (Save-Form): the log line, and the line under Save. The third is 24 words: it is shown cut to 12 or fewer (the audit, ruling 17),
    # the whole sentence goes with it as its tooltip.
    $tag = Get-SocialTag $o
    $full = $(if (-not (Get-SocialTag $o -EvenIfOff)) { 'Saved. No handles are filled in, so nothing is shown on clips.' }
              elseif ([string]$o.show -eq 'off') { 'Saved. The tag is off, so clips are made without it.' }
              else { 'Saved. Clips made from now on carry this tag. To add it to a clip you already made, make that clip again (Make clip, or Ask for changes).' })
    $short = $(if ($full.StartsWith('Saved. Clips made from now on')) { 'Saved. Clips made from now on carry this tag.' } else { $full })
    Out-ClipDone "socials saved (tag: $(if ($tag) { [string]$o.show } else { 'nothing shown' })) (socials.json)" ([ordered]@{ Said = $short; SaidFull = $full; Form = (Get-SocialsForm $o); Preview = (Get-SocialsPreview $o) })
}
