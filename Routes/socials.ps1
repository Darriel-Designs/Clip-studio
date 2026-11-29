# Routes for the My socials page (Web\pages\socials; today's Clip-Socials.ps1). Every value is the engine's own (Common.ps1: Get-Socials, Save-Socials, Get-SocialTag,
# Get-SocialParts, $script:SocialPlatforms); socials.json is where Common.ps1 keeps it ($script:SocialsFile, which the tests move with the server's -Seam SocialsFile=<file>: the server sets the engine's CLIP_SOCIALS_FILE from it). ASCII-only source.
#   GET  /api/socials           the saved socials as the form shows them (Show-Form), the platforms in order, the choices and the tag as it will read
#   GET  /api/socials/tag       ?show=&lead=&other=&TikTok=&Instagram=... the tag as it will read for what is typed now (Update-Preview), nothing saved
#   POST /api/socials/save      { show, seconds, position, lead, other, handles: { TikTok, Instagram, YouTube, Twitch, Kick, X } }   Save-Socials (Save-Form)

. (Join-Path $script:CoreRoot 'Socials-Model.ps1')      # the form, the tag, the typed boxes and the line under Save (Socials-Model.ps1, shared with Clip-Socials.ps1)

# What is typed now, read from the address (?show=&lead=&TikTok=...): the boxes by name, for Merge-SocialsTyped.
function Get-SocialsTypedQuery($R) {
    $t = @{}; foreach ($k in @('show', 'position', 'lead', 'other') + @($script:SocialPlatforms)) { $t[$k] = Get-ClipQuery $R $k }
    return $t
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
    $o = Merge-SocialsTyped (Get-SocialsTypedQuery $R)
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
    $line = Get-SocialsSaveLine $o      # the line under Save, whole and cut to 12 words (Socials-Model.ps1)
    Out-ClipDone "$($line.Log) (socials.json)" ([ordered]@{ Said = $line.Said; SaidFull = $line.Full; Form = (Get-SocialsForm $o); Preview = (Get-SocialsPreview $o) })
}
