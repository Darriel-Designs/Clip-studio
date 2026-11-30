# Routes for the Settings page (Web\pages\settings), with the two parts that open as windows of their own today and are views of this page here:
# Who does what (Clip-Seats.ps1) and Your AI (Clip-Ai.ps1). Loaded by Serve-Core.ps1 into every worker: it only defines functions and registers routes. ASCII-only source.
#   GET  /api/settings                     the choices as Clip-Settings.glass.ps1 loads them (Get-ClipSettings, the keys only the file has, Get-RunWaits), what this
#                                          computer can do (Detect from Streamlabs and the CapCut kit are Windows only), the look, Test-CaptionSupport, the preview clip
#   POST /api/settings/save                { settings }   every choice checked, then Save-ClipSettings with every other key of settings.json kept (Get-NewSettings)
#   POST /api/settings/detect              {}             Get-FacecamFromStreamlabs: the area found, or why not. Saves nothing (the page puts it in the four fields)
#   POST /api/settings/ask-look            { ask }        Save-SkinChoice '' <ask>: whether the Windows app asks which look when it opens
#   POST /api/settings/clips-more          { state: 'open' | 'folded' }   the Clips view's More fold as he left it, key 'clipsMore' in settings.json (written the way the shell writes 'webPage');
#                                          GET /api/settings gives it back as ClipsMore (Settings-Model.ps1 Get-SmClipsMore)
#   POST /api/settings/preview             job            Convert-Clip.ps1 -PreviewDir: a still of every layout from the newest clip, drawn with the choices on screen
#   GET  /api/settings/preview-image?name= one of those stills (a fixed list of names, from this server's own preview folder)
#   GET  /api/settings/seats               Who does what: the eight seats (Get-CrewSeat, Get-CrewSeatWorker for every choice), the limits, the house rules' count
#   POST /api/settings/seats-save          { seats, briefs, limits }   Set-CrewSeatWho / Stays / Wait, Set-CrewBrief, Set-CrewLimits (Clip-Seats.ps1 Save-All)
#   POST /api/settings/seats-rule-add      { seat, rule }  Add-CrewSeatRule;  POST /api/settings/seats-rule-remove { seat, rule }  Remove-CrewSeatRule
#   GET  /api/settings/ai                  Your AI: the pilot and co-pilot as saved, whether a key is saved (never the key), the Claude logins and the sign-ins found
#   POST /api/settings/ai-save             { pilot, copilot, role }    settings.json "ai" (Clip-Ai.ps1 Save-Seats)
#   POST /api/settings/logins-change       { key, op, on, name, by }   one login switched, renamed, moved or taken off the list (Save-ClaudeLogins)
#   POST /api/settings/logins-add          { folder }                  a sign-in added to the list ('' is the usual one)
#   POST /api/settings/ai-test             job   one short question to the AI as set on the page (Invoke-AiSeat, up to 90 s)
#   POST /api/settings/logins-check        job   "Check sign-in" for one login (Test-ClaudeLoginSignIn)
#   POST /api/settings/key-save            { name, key }   one key saved where this machine keeps keys (Settings-Model.ps1 Save-SmAiKey); never sent back, never logged
#   POST /api/settings/key-remove          { name }        that key removed (Remove-SmAiKey)
# Both jobs run Ai-Check.ps1, the engine's script for them. What the page shows and saves is worked out in Settings-Model.ps1 (the model the windows share);
# this file checks what the page sent and answers. The key store's Windows-only call (the user environment) is in Settings-Model.ps1, behind Get-SmKeyStore.
. (Join-Path $script:CoreRoot 'Stages.ps1')      # Get-StageTitle, and Seats.ps1 (Get-CrewSeat and the rest), which Stages.ps1 loads
if (-not (Get-Command Get-SmChoices -ErrorAction SilentlyContinue)) { . (Join-Path $script:CoreRoot 'Settings-Model.ps1') }      # the Settings model: choices, seats view, Your AI, the key store
if (-not (Get-Command Get-ClipFinishPack -ErrorAction SilentlyContinue)) { . (Join-Path $script:CoreRoot 'Resolve-Finish.ps1') }      # R4: House finish in Resolve (Get-ClipFinishGlobal, Get-ClipFinishPack)

$script:SxRatios = @('9:16', '16:9', '1:1', '4:5')
$script:SxStyles = @('classic', 'yellow', 'boxed', 'pop', 'word', 'glow')
$script:SxPreviewNames = @('hook', 'gameplay', 'story', 'fill', 'fit', 'source', 'captioned')
$script:SxWorker = 'Ai-Check.ps1'

# ---------- small checks of a POST body's fields ----------
function Get-SxInt($v, [int]$Min, [int]$Max) {
    if ($null -eq $v -or $v -is [bool] -or $v -is [string]) { return $null }
    if ($v -is [int] -or $v -is [long] -or $v -is [decimal] -or $v -is [double]) { $d = [double]$v; if ([Math]::Floor($d) -eq $d -and $d -ge $Min -and $d -le $Max) { return [int]$d } }
    return $null
}
function Test-SxText($v, [int]$Max) { return ($v -is [string] -and $v.Length -le $Max -and $v -notmatch '[\x00-\x08\x0B\x0C\x0E-\x1F]') }

# ---------- the Settings page ----------
function Get-SxPreviewDir { return (Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-web-settings-preview-$($ClipShared.Port)")) }

# Every choice of a save (or of a preview) checked against what the page offers. Returns @{ Error = '<why>' } or @{ Values = [ordered]@{...} }.
function ConvertFrom-SxBody($b) {
    if (-not $b) { return @{ Error = 'No settings were sent.' } }
    $v = [ordered]@{}
    $pick = @{ ratio = $script:SxRatios; fitCrop = @('original', '4:3', '1:1'); reactionPicture = @('faces', 'camera'); reactionTop = @('left', 'right'); lowChinWords = @('above', 'below'); runWaits = @('story', 'post', 'never'); captionStyle = $script:SxStyles }
    foreach ($k in $pick.Keys) { $x = $b.$k; if (-not ($x -is [string]) -or $pick[$k] -cnotcontains $x) { return @{ Error = "$k is one of: $($pick[$k] -join ', ')." } }; $v[$k] = $x }
    foreach ($k in 'layoutHook', 'layoutFill', 'layoutFit', 'layoutGameplay', 'layoutStory', 'captions', 'hook', 'smartPicks') { if (-not ($b.$k -is [bool])) { return @{ Error = "$k is on or off." } }; $v[$k] = [bool]$b.$k }
    if ($null -ne $b.resolveFinish) { if (-not ($b.resolveFinish -is [string]) -or @('all', 'clips', 'off') -cnotcontains $b.resolveFinish) { return @{ Error = 'resolveFinish is one of: all, clips, off.' } }; $v.resolveFinish = [string]$b.resolveFinish }      # R4; left out: kept as saved
    foreach ($k in 'aiPicks', 'editKit') { if ($null -ne $b.$k) { if (-not ($b.$k -is [bool])) { return @{ Error = "$k is on or off." } }; $v[$k] = [bool]$b.$k } }      # left out: kept as saved
    foreach ($k in @(@('highlightCount', 1, 30), @('highlightSeconds', 15, 180))) { $n = Get-SxInt $b.($k[0]) $k[1] $k[2]; if ($null -eq $n) { return @{ Error = "$($k[0]) is a whole number from $($k[1]) to $($k[2])." } }; $v[$k[0]] = $n }
    if (-not $b.cam) { return @{ Error = 'The facecam area was not sent.' } }
    $cam = [ordered]@{}
    foreach ($k in @(@('x', 3840), @('y', 2160), @('w', 3840), @('h', 2160))) { $n = Get-SxInt $b.cam.($k[0]) 0 $k[1]; if ($null -eq $n) { return @{ Error = "The facecam $($k[0]) is a whole number from 0 to $($k[1])." } }; $cam[$k[0]] = $n }
    $v.cam = $cam
    foreach ($k in @(@('hookText', 60), @('rehookText', 40), @('focus', 300))) { if (-not (Test-SxText $b.($k[0]) $k[1])) { return @{ Error = "$($k[0]) is text of at most $($k[1]) letters." } } }
    $v.hookText = ([string]$b.hookText).Trim(); $v.rehookText = ([string]$b.rehookText).Trim(); $v.focus = (([string]$b.focus) -replace '\s+', ' ').Trim()
    return @{ Values = $v }
}
function Format-SxValue($x) { if ($x -is [bool]) { if ($x) { return 'on' } else { return 'off' } }; if ($null -eq $x) { return "''" }; if ($x -is [string]) { return "'$x'" }; return (ConvertTo-Json -InputObject $x -Compress -Depth 4) }

# R4 (W-0626): one plain line on the finish pack under the House finish choice, as Clip-Settings.glass.ps1 says it (skin 7e16d06): why it is still to come
# (its first sentence; the whole reason is the tooltip), or that it is ready. TEST ONLY: the FinishDir seam points Resolve-Finish.ps1 at a made-up Finish folder.
function Get-SxFinishLine {
    $d = Get-ClipSeam 'FinishDir'; if ($d) { $script:ClipFinishDirOverride = $d }
    try {
        $fp = Get-ClipFinishPack
        if ($fp.Ok) { return [ordered]@{ Ok = $true; Line = "Ready: $(Split-Path $fp.Drx -Leaf) ($($fp.Sha1.Substring(0, [Math]::Min(10, $fp.Sha1.Length)))), nodes: $((@($fp.Nodes | ForEach-Object { $_.Label })) -join ', ')"; Tip = $(if (@($fp.Notes).Count) { 'Note: ' + (@($fp.Notes) -join '; ') } else { '' }) } }
        $w0 = [string]$fp.Why; $first = ($w0 -split '(?<=\.)\s', 2)[0]
        return [ordered]@{ Ok = $false; Line = ('To come: ' + $first.Substring(0, 1).ToUpper() + $first.Substring(1)); Tip = ($w0.Substring(0, 1).ToUpper() + $w0.Substring(1)) }
    } catch { Add-SilentError $_; return [ordered]@{ Ok = $false; Line = "The finish pack could not be read: $($_.Exception.Message)"; Tip = '' } }
}
Register-ClipRoute -Method GET -Page settings -Path '/api/settings' -Handler {
    param($R)
    $s = Get-ClipSettings; $clip = Find-SmPreviewClip
    $look = 'Control room'; $winLook = ''; $pick = Get-SkinPick; foreach ($k in $script:SkinList) { if ($k.Name -eq $pick) { $winLook = [string]$k.Label; $look = $winLook } }      # the web pages wear the saved look too (L5, 11-29)
    Out-ClipJson ([ordered]@{
        Choices = (Get-SmChoices)
        HasAi = [bool]($s.PSObject.Properties.Name -contains 'aiPicks')      # Clip-Settings.glass.ps1:11
        CaptionSupport = [bool](Test-CaptionSupport)
        HasKey = [bool](Test-SmAiKeySaved 'ANTHROPIC_API_KEY')      # whether a Claude API key is saved; the key itself never leaves the key store
        Can = (Get-SmCan)      # Detect (Streamlabs' scene), CapCut (the kit), SaveKey / KeyWhere (a place to keep a key): hidden where false, never faked
        Look = $look; WindowsLook = $winLook; AskLook = [bool](Get-SkinAsk)
        PreviewClip = $(if ($clip) { $clip.Name } else { '' }); FinishPack = (Get-SxFinishLine)
        ClipsMore = (Get-SmClipsMore)      # the Clips view's More fold as he left it: open or folded
    })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/save' -MaxBody 8192 -Handler {
    param($R)
    $c = ConvertFrom-SxBody $R.Body.settings
    if ($c.Error) { return (Out-ClipError 400 $c.Error) }
    $said = Use-ClipLock {
        $before = Get-SmRawSettings; $out = Get-SmSettingsToSave $c.Values; $ch = @()
        foreach ($k in $c.Values.Keys) { $was = $(if ($before) { $before.$k } else { $null }); $a = Format-SxValue $was; $b = Format-SxValue $c.Values[$k]; if ($a -cne $b) { $ch += "$k $a -> $b" } }
        Save-ClipSettings $out
        $ch
    }
    Out-ClipDone "saved the settings (settings.json): $(if (@($said).Count) { @($said) -join '; ' } else { 'nothing was changed' })" ([ordered]@{ Saved = (Get-Date -Format 'h:mm:ss tt'); Changed = @($said) })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/detect' -MaxBody 256 -Handler {
    param($R)
    if (-not (Get-SmCan).Detect) { return (Out-ClipError 501 'Not available on this computer: reading the Streamlabs scene.') }
    $cam = Get-FacecamFromStreamlabs
    if ($cam) { return (Out-ClipDone "read the facecam area from Streamlabs: $($cam.w) x $($cam.h) at $($cam.x), $($cam.y) (nothing saved)" ([ordered]@{ Found = $true; x = [int]$cam.x; y = [int]$cam.y; w = [int]$cam.w; h = [int]$cam.h; Said = "Found it: $($cam.w) x $($cam.h) at $($cam.x), $($cam.y)." })) }
    Out-ClipDone '' ([ordered]@{ Found = $false; Said = 'Could not find a camera. Is Streamlabs open with your camera visible?' })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/ask-look' -MaxBody 256 -Handler {
    param($R)
    if (-not ($R.Body.ask -is [bool])) { return (Out-ClipError 400 'ask is on or off.') }
    $ask = [bool]$R.Body.ask
    $ok = Use-ClipLock { Save-SkinChoice '' $ask }
    if (-not $ok) { return (Out-ClipError 500 'That could not be saved.') }
    Out-ClipDone "the look question when Clip Studio opens: $(if ($ask) { 'asked' } else { 'not asked' }) (settings.json 'askSkin')" ([ordered]@{ Said = $(if ($ask) { 'Clip Studio will ask which look when it opens.' } else { 'Clip Studio will open without asking.' }) })
}
# The Clips view's More fold, on each press of it: kept in settings.json beside the menu's fold, every other key as it is (Serve-Core.ps1 Set-ClipSettingKey, under the one lock).
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/clips-more' -MaxBody 256 -Handler {
    param($R)
    $st = $R.Body.state
    if (-not ($st -is [string]) -or $st -cnotin 'open', 'folded') { return (Out-ClipError 400 'More is open or folded.') }
    $was = Get-SmClipsMore
    Set-ClipSettingKey 'clipsMore' $st
    Out-ClipDone "the Clips view's More fold: $was -> $st (settings.json 'clipsMore')"
}
# The preview: Convert-Clip.ps1's own -PreviewDir mode, as the window runs it (Clip-Settings.glass.ps1:450-462), as a job. One at a time (the key); its result is preview.json.
# M22: Background: Settings starts it by itself on a visit and on each change (page.js startPreview); the quit asks nothing about it
Register-ClipJob -Page settings -Name preview -Background -Key { param($Body) 'preview' } -Start {
    param($Body)
    $c = ConvertFrom-SxBody $Body.settings
    if ($c.Error) { return (Out-ClipError 400 $c.Error) }
    $at = -1.0
    if ($null -ne $Body.at) { $n = $null; if (-not ($Body.at -is [string]) -and -not ($Body.at -is [bool])) { try { $n = [double]$Body.at } catch { $n = $null } }; if ($null -eq $n -or $n -lt 0 -or $n -gt 86400) { return (Out-ClipError 400 'at is a second of the clip.') }; $at = $n }
    $clip = Find-SmPreviewClip
    if (-not $clip) { return (Out-ClipError 404 'No clip to preview yet. Record or clip something first.') }
    $dir = Get-SxPreviewDir; $out = Join-Path $dir 'out'; New-Item -ItemType Directory -Force $out | Out-Null
    Remove-Item -LiteralPath (Join-Path $out 'preview.json') -ErrorAction SilentlyContinue      # an old answer must never pass for this one
    $sf = Join-Path $dir 'settings.json'
    [IO.File]::WriteAllText($sf, ((Get-SmSettingsToSave $c.Values) | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    $r = Start-ClipJobWithStop 'Convert-Clip.ps1' @('-Path', $clip.FullName, '-PreviewDir', $out, '-PreviewAt', $at.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), '-SettingsOverride', $sf, '-Quiet')      # Routes\jobs.ps1: with -StopFile, which Cancel writes
    $r.ResultFile = Join-Path $out 'preview.json'; $r.Note = "settings preview of $($clip.Name)"
    return $r
} -Cancel { param($Job) Stop-ClipJobWithStop $Job }
Register-ClipRoute -Method GET -Page settings -Path '/api/settings/preview-image' -Handler {
    param($R)
    $n = [string](Get-ClipQuery $R 'name')
    if ($script:SxPreviewNames -cnotcontains $n) { return (Out-ClipError 404 'Not a preview.') }
    $f = Join-Path (Join-Path (Get-SxPreviewDir) 'out') "$n.png"
    if (-not [IO.File]::Exists($f)) { return (Out-ClipError 404 'Not made.') }
    Out-ClipFile $f
}

# ---------- Who does what (Clip-Seats.ps1) ----------
Register-ClipRoute -Method GET -Page settings -Path '/api/settings/seats' -Handler { param($R) Out-ClipJson (Get-SmSeatsView) }
# Who, the two switches, the plans changed on the page, the limits: checked here, written by Settings-Model.ps1 Save-SmSeatChoices (only what differs from the file).
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/seats-save' -MaxBody 65536 -Handler {
    param($R)
    $b = $R.Body; if (-not $b) { return (Out-ClipError 400 'Nothing was sent.') }
    $want = @{}
    if ($b.seats) {
        foreach ($p in $b.seats.PSObject.Properties) {
            $id = $p.Name; if ($script:CrewOrder -cnotcontains $id) { return (Out-ClipError 400 "There is no seat called '$id'.") }
            $x = $p.Value; $s = Get-CrewSeat $id
            if ($null -ne $x.who -and -not ([string]$x.who -eq '' -and -not @($s.may).Count)) { if (-not ($x.who -is [string]) -or @($s.may) -cnotcontains $x.who) { return (Out-ClipError 400 "$($s.name) can be worked by: $((@($s.may | ForEach-Object { $script:CrewWhoWord[$_] })) -join ', ').") } }
            foreach ($k in 'stays', 'wait') { if ($null -ne $x.$k -and -not ($x.$k -is [bool])) { return (Out-ClipError 400 "$k is on or off.") } }
            $want[$id] = $x
        }
    }
    $briefs = @{}
    if ($b.briefs) { foreach ($p in $b.briefs.PSObject.Properties) { if ($script:CrewOrder -cnotcontains $p.Name) { return (Out-ClipError 400 "There is no seat called '$($p.Name)'.") }; if (-not (Test-SxText $p.Value 12000)) { return (Out-ClipError 400 'A plan is text of at most 12,000 letters.') }; $briefs[$p.Name] = [string]$p.Value } }
    $lim = $null
    if ($b.limits) {
        $a = Get-SxInt $b.limits.clips 1 30; $sb = Get-SxInt $b.limits.sendBacks 0 5; $cl = Get-SxInt $b.limits.calls 1 400
        if ($null -eq $a -or $null -eq $sb -or $null -eq $cl) { return (Out-ClipError 400 'The limits: clips 1 to 30, send-backs 0 to 5, calls 1 to 400.') }
        $lim = @($a, $sb, $cl)
    }
    $said = Use-ClipLock { Save-SmSeatChoices $want $briefs $lim }
    $said = @($said)
    Out-ClipDone "seats saved by you (seats.json): $(if ($said.Count) { $said -join '; ' } else { 'nothing was changed' })" ([ordered]@{ Saved = (Get-Date -Format 'h:mm tt'); Changed = $said })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/seats-rule-add' -MaxBody 2048 -Handler {
    param($R)
    $id = [string]$R.Body.seat; $t = $R.Body.rule
    if ($script:CrewOrder -cnotcontains $id -or $id -eq 'ops') { return (Out-ClipError 400 'Not a seat that takes rules.') }
    if (-not (Test-SxText $t 300) -or -not $t.Trim()) { return (Out-ClipError 400 'A rule is text of at most 300 letters.') }
    $ok = Use-ClipLock { Add-CrewSeatRule $id $t }
    if (-not $ok) { return (Out-ClipError 409 'That rule is already there, or it is longer than 300 letters.') }
    Out-ClipDone "a rule for $(Get-CrewThe $id) added by you: $($t.Trim())" ([ordered]@{ Said = "That is now a rule for $(Get-CrewThe $id), and for no other seat." })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/seats-rule-remove' -MaxBody 2048 -Handler {
    param($R)
    $id = [string]$R.Body.seat; $t = $R.Body.rule
    if ($script:CrewOrder -cnotcontains $id) { return (Out-ClipError 400 'Not a seat.') }
    if (-not (Test-SxText $t 400)) { return (Out-ClipError 400 'Not a rule.') }
    $ok = Use-ClipLock { Remove-CrewSeatRule $id $t }
    if (-not $ok) { return (Out-ClipError 404 'That rule is not there.') }
    Out-ClipDone "a rule of $(Get-CrewThe $id) deleted by you: $t" ([ordered]@{ Said = 'The rule was deleted.' })
}

# ---------- Your AI (Clip-Ai.ps1) ----------
Register-ClipRoute -Method GET -Page settings -Path '/api/settings/ai' -Handler { param($R) Out-ClipJson (Get-SmAiView) }
# One seat from the page, checked: kind, address, model. Returns @{ Error } or @{ Seat }.
function ConvertFrom-SxSeat($x, [bool]$allowNone, [string]$who) {
    if (-not $x) { return @{ Error = "$who was not sent." } }
    $kinds = @('claude-login', 'anthropic', 'other'); if ($allowNone) { $kinds = @('none') + $kinds }
    if (-not ($x.kind -is [string]) -or $kinds -cnotcontains $x.kind) { return @{ Error = "$who is one of: $($kinds -join ', ')." } }
    if (-not (Test-SxText $x.base 200) -or -not (Test-SxText $x.model 80)) { return @{ Error = "${who}: the address is at most 200 letters and the model name at most 80." } }
    $base = ([string]$x.base).Trim().TrimEnd('/'); $model = ([string]$x.model).Trim()
    if ($base -and $base -notmatch '^https?://[^\s]+$') { return @{ Error = "${who}: the address starts with http:// or https://." } }
    return @{ Seat = [ordered]@{ kind = [string]$x.kind; base = $base; model = $model } }
}
# The two seats checked here (the shapes), saved by Settings-Model.ps1 Save-SmAiSeats (its own two checks: another AI needs an address and a model; not the same AI twice).
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/ai-save' -MaxBody 4096 -Handler {
    param($R)
    $p = ConvertFrom-SxSeat $R.Body.pilot $false 'Main AI'; if ($p.Error) { return (Out-ClipError 400 $p.Error) }
    $co = ConvertFrom-SxSeat $R.Body.copilot $true 'Second AI'; if ($co.Error) { return (Out-ClipError 400 $co.Error) }
    $role = $R.Body.role; if (-not ($role -is [string]) -or @('backup', 'check') -cnotcontains $role) { return (Out-ClipError 400 'The co-pilot steps in (backup) or checks (check).') }
    $a = Use-ClipLock { Save-SmAiSeats $p.Seat $co.Seat $role }
    if ($a.Error) { return (Out-ClipError 400 $a.Error) }
    Out-ClipDone "your AI saved (settings.json 'ai'): $($a.Log)" ([ordered]@{ Said = $a.Said })
}
function Save-SxLogins($list, [string]$said) {
    try { Use-ClipLock { Save-ClaudeLogins $list } } catch { return (Out-ClipError 400 ([string]$_.Exception.Message)) }
    Out-ClipDone "Claude logins: $said" ([ordered]@{ Said = $said })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/logins-change' -MaxBody 1024 -Handler {
    param($R)
    $b = $R.Body; $key = [string]$b.key; $op = [string]$b.op
    if (@('on', 'name', 'move', 'remove') -cnotcontains $op) { return (Out-ClipError 400 'op is on, name, move or remove.') }
    $list = @(Get-SmLoginEdit); $ix = Get-SmLoginIndex $key
    if ($ix -lt 0) { return (Out-ClipError 404 'That login is not on the list.') }
    switch ($op) {
        'on' { if (-not ($b.on -is [bool])) { return (Out-ClipError 400 'on is on or off.') }; $list[$ix].on = [bool]$b.on; return (Save-SxLogins $list "$($list[$ix].name) is $(if ($list[$ix].on) { 'on' } else { 'off' }).") }
        'name' {
            if (-not (Test-SxText $b.name 40)) { return (Out-ClipError 400 'A name is at most 40 letters.') }
            $new = ([string]$b.name).Trim(); if (-not $new -or $new -ceq $list[$ix].name) { return (Out-ClipDone '' ([ordered]@{ Said = '' })) }
            $was = $list[$ix].name; $list[$ix].name = $new; return (Save-SxLogins $list "$was is now called $new.")
        }
        'move' {
            $by = Get-SxInt $b.by -1 1; if ($null -eq $by -or $by -eq 0) { return (Out-ClipError 400 'by is -1 (sooner) or 1 (later).') }
            $to = $ix + $by; if ($to -lt 0 -or $to -ge $list.Count) { return (Out-ClipError 400 'It cannot move that way.') }
            $t = $list[$ix]; $list[$ix] = $list[$to]; $list[$to] = $t; return (Save-SxLogins $list "$($t.name) is now asked $(Get-SmNth $to).")
        }
        'remove' { $gone = $list[$ix].name; $list = @(for ($q = 0; $q -lt $list.Count; $q++) { if ($q -ne $ix) { $list[$q] } }); return (Save-SxLogins $list "$gone is off the list. Its sign-in on this PC is untouched.") }
    }
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/logins-add' -MaxBody 1024 -Handler {
    param($R)
    $f = $R.Body.folder
    if (-not (Test-SxText $f 400)) { return (Out-ClipError 400 'folder is the whole path of a folder, or empty for the usual sign-in.') }
    $f = ([string]$f).Trim().Trim('"').TrimEnd('\', '/')
    if ($f -and (-not [IO.Path]::IsPathRooted($f) -or -not (Test-Path -LiteralPath $f -PathType Container))) { return (Out-ClipError 404 'There is no folder there. Type the whole path of the folder that holds the sign-in.') }
    $key = Get-ClaudeLoginKey $f
    if (@(Get-ClaudeLogins | Where-Object { $_.key -eq $key }).Count) { return (Out-ClipError 409 'That sign-in is in the list already.') }
    $list = @(Get-SmLoginEdit); $name = Get-SmLoginNewName $f
    $list += [pscustomobject]@{ name = $name; folder = $f; on = $true }
    Save-SxLogins $list "$name added, last in the order. Type its own name over it if you like."
}
# The two checks that ask something outside this PC run as jobs (they can take 30 to 90 s). Under -TestHooks only the app's own dry ways are let through: the Claude login
# with the tests' stand-in Claude (CLIP_CLAUDE_EXE), or another AI at an address on this computer. No AI service is ever asked by a test.
function Test-SxDryEnough($seat) {
    if (-not $ClipShared.TestHooks) { return $true }
    if ($seat.kind -eq 'claude-login') { return [bool]$env:CLIP_CLAUDE_EXE }
    if ($seat.kind -eq 'other') { return ([string]$seat.base -match '^https?://(127\.0\.0\.1|localhost)(:\d+)?(/|$)') }
    return $false
}
Register-ClipJob -Page settings -Name ai-test -Key { param($Body) 'ai-test-' + [string]$Body.which } -Start {
    param($Body)
    if (@('P', 'C') -cnotcontains [string]$Body.which) { return (Out-ClipError 400 'which is P (the pilot) or C (the co-pilot).') }
    $c = ConvertFrom-SxSeat $Body.seat $false 'This AI'; if ($c.Error) { return (Out-ClipError 400 $c.Error) }
    $s = $c.Seat
    if ($s.kind -eq 'other' -and (-not $s.base -or -not $s.model)) { return (Out-ClipError 400 'Fill in the address and the model name first.') }
    if (-not (Test-SxDryEnough $s)) { return (Out-ClipError 403 'Not asked: test mode only asks the dry stand-ins.') }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-aitest-' + [Guid]::NewGuid().ToString('N'))
    $seatFile = "$tmp-seat.json"; $res = "$tmp.json"
    $seat = [ordered]@{ kind = $s.kind; base = $s.base; model = $s.model; keyEnv = $(if ($Body.which -eq 'P') { 'CLIPSTUDIO_PILOT_KEY' } else { 'CLIPSTUDIO_COPILOT_KEY' }); name = $(if ($s.model) { $s.model } else { 'Claude' }) }
    [IO.File]::WriteAllText($seatFile, ($seat | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    $r = Start-ClipJobChild $script:SxWorker @('-Do', 'test', '-SeatFile', $seatFile, '-ResultFile', $res, '-SettingsFile', $script:SettingsFile)
    $r.ResultFile = $res; $r.Note = "test of the $(if ($Body.which -eq 'P') { 'pilot' } else { 'co-pilot' }) ($($s.kind))"; return $r
}
Register-ClipJob -Page settings -Name logins-check -Key { param($Body) 'logins-check-' + [string]$Body.key } -Start {
    param($Body)
    $lg = @(Get-ClaudeLogins | Where-Object { $_.key -eq [string]$Body.key }) | Select-Object -First 1
    if (-not $lg) { return (Out-ClipError 404 'That login is not on the list.') }
    if ($ClipShared.TestHooks -and -not $env:CLIP_CLAUDE_EXE) { return (Out-ClipError 403 'Not asked: test mode only asks the dry stand-ins.') }
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-signin-' + [Guid]::NewGuid().ToString('N') + '.json')
    $r = Start-ClipJobChild $script:SxWorker @('-Do', 'signin', '-Folder', [string]$lg.folder, '-Name', [string]$lg.name, '-ResultFile', $res, '-SettingsFile', $script:SettingsFile, '-LogFile', [string]$ClipShared.LogFile)
    $r.ResultFile = $res; $r.Note = "Check sign-in for $($lg.name)"; return $r
}

# ---------- the keys (engine list item 20): saved and removed through Settings-Model.ps1's key store, never sent back to the page, never written to the log ----------
# Under -TestHooks only the store's test stand-in is written (CLIP_PLATFORM_TEST=1 with CLIP_KEYCHAIN_EXE): a test never writes the real user environment or keychain.
function Test-SxKeyRefused {
    $ks = Get-SmKeyStore
    if ($ks.Kind -eq 'none') { return (Out-ClipError 501 $ks.Said) }
    if ($ClipShared.TestHooks -and -not (Test-SmKeyTestMode)) { return (Out-ClipError 403 'Not saved: test mode never writes the real key store.') }
    return $null
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/key-save' -MaxBody 2048 -Handler {
    param($R)
    $name = $R.Body.name; if (-not ($name -is [string]) -or -not (Test-SmKeyName $name)) { return (Out-ClipError 400 "name is one of: $($script:SmKeyNames -join ', ').") }
    if (-not (Test-SmKeyText $R.Body.key)) { return (Out-ClipError 400 'That does not look like a key: paste it again, the whole of it.') }
    $no = Test-SxKeyRefused; if ($no) { return $no }
    $a = Use-ClipLock { Save-SmAiKey $name ([string]$R.Body.key) }
    if (-not $a.Ok) { return (Out-ClipError 500 $a.Said) }
    Out-ClipDone "a key saved for $name ($((Get-SmKeyStore).Where))" ([ordered]@{ Said = $a.Said; Saved = $true })
}
Register-ClipRoute -Method POST -Page settings -Path '/api/settings/key-remove' -MaxBody 256 -Handler {
    param($R)
    $name = $R.Body.name; if (-not ($name -is [string]) -or -not (Test-SmKeyName $name)) { return (Out-ClipError 400 "name is one of: $($script:SmKeyNames -join ', ').") }
    $no = Test-SxKeyRefused; if ($no) { return $no }
    if (-not (Test-SmAiKeySaved $name)) { return (Out-ClipError 404 'No key was saved.') }
    $a = Use-ClipLock { Remove-SmAiKey $name }
    if (-not $a.Ok) { return (Out-ClipError 500 $a.Said) }
    Out-ClipDone "the key for $name removed ($((Get-SmKeyStore).Where))" ([ordered]@{ Said = $a.Said; Saved = $false })
}
