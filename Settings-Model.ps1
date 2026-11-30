# The Settings page's model: what the Settings page, Who does what and Your AI show and save, with no window. Dot-sourced by Routes\settings.ps1 (the web page),
# Ai-Check.ps1 (its two checks) and the WPF screens that share a piece of it (Clip-Ai.ps1: the key store, the presets, Test this AI and Check sign-in; Clip-Seats.ps1:
# what leaves this PC; Clip-Settings.glass.ps1: the preview clip). Needs Common.ps1 loaded; the seats view needs Stages.ps1 (and Seats.ps1, which it loads) too.
# Host-neutral: the one Windows-only call (the key in the Windows user environment) is behind Get-SmKeyStore, and a Mac keeps the key in the login keychain
# through the `security` command macOS ships with. A key never goes back to a page: only "saved" or "not saved".
# ASCII-only source.

# ---------- the services offered for "Another AI" (was Clip-Ai.ps1:20) ----------
$script:SmPresets = [ordered]@{ openai = @{ label = 'OpenAI'; base = 'https://api.openai.com/v1' }; gemini = @{ label = 'Gemini'; base = 'https://generativelanguage.googleapis.com/v1beta/openai' }; local = @{ label = 'On this PC'; base = 'http://localhost:11434/v1' }; custom = @{ label = 'Custom'; base = '' } }
$script:SmKeyNames = @('ANTHROPIC_API_KEY', 'CLIPSTUDIO_PILOT_KEY', 'CLIPSTUDIO_COPILOT_KEY')
$script:SmKeychainService = 'ClipStudio'      # the keychain item: service ClipStudio, account = the key's name (the same item Platform.ps1's Save-AiKey uses, P1)

function Get-SmRawSettings { $j = $null; try { if (Test-Path -LiteralPath $script:SettingsFile) { $j = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json } } catch { Add-SilentError $_ }; return $j }

# ---------- the Settings page ----------
# The choices as the page shows them (was Clip-Settings.glass.ps1:8-11 and 330-364, how the window reads them). Needs Get-RunWaits (Stages.ps1) and Get-ClipFinishGlobal
# (Resolve-Finish.ps1) loaded.
function Get-SmChoices {
    $ratios = @('9:16', '16:9', '1:1', '4:5'); $styles = @('classic', 'yellow', 'boxed', 'pop', 'word', 'glow')
    $s = Get-ClipSettings; $raw = Get-SmRawSettings
    $ratio = $(if ($ratios -contains [string]$s.ratio) { [string]$s.ratio } else { '9:16' })
    $fit = switch ([string]$s.fitCrop) { '4:3' { '4:3' } '1:1' { '1:1' } default { 'original' } }
    $style = $(if ($styles -contains [string]$s.captionStyle) { [string]$s.captionStyle } else { 'classic' })
    return [ordered]@{
        ratio = $ratio; runWaits = (Get-RunWaits); resolveFinish = (Get-ClipFinishGlobal)
        layoutHook = [bool]$(if ($raw) { $raw.layoutHook } else { $false }); layoutFill = [bool]$s.layoutFill; layoutFit = [bool]$s.layoutFit; layoutGameplay = [bool]$s.layoutGameplay; layoutStory = [bool]$s.layoutStory
        fitCrop = $fit
        reactionPicture = $(if ($raw -and ([string]$raw.reactionPicture).Trim() -match '^(camera|classic|old)') { 'camera' } else { 'faces' })
        reactionTop = $(if ($raw -and ([string]$raw.reactionTop).Trim() -match '^r') { 'right' } else { 'left' })
        lowChinWords = $(if ($raw -and ([string]$raw.lowChinWords).Trim() -eq 'below') { 'below' } else { 'above' })
        cam = [ordered]@{ x = [int]$s.cam.x; y = [int]$s.cam.y; w = [int]$s.cam.w; h = [int]$s.cam.h }
        captions = [bool]$s.captions; captionStyle = $style
        hook = [bool]$s.hook; hookText = [string]$s.hookText; rehookText = [string]$(if ($raw) { $raw.rehookText } else { '' })
        focus = [string]$s.focus; highlightCount = [Math]::Max(1, [Math]::Min(30, [int]$s.highlightCount)); highlightSeconds = [Math]::Max(15, [Math]::Min(180, [int]$s.highlightSeconds))
        aiPicks = [bool]$s.aiPicks; smartPicks = [bool]$s.smartPicks; editKit = [bool]$s.editKit
    }
}
# The newest found clip the preview is drawn from (was Clip-Settings.glass.ps1:407-413, Find-PreviewClip), the folder names matched by either separator.
function Find-SmPreviewClip {
    $c = Get-ChildItem -LiteralPath (Get-HighlightsRoot) -Recurse -File -Filter *.mp4 -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '[\\/](Formatted|Vertical|CapCut|Posted|AI cuts|Earlier)[\\/]' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $c) { $c = Get-ChildItem -LiteralPath (Get-RecordingFolder) -File -Filter *.mp4 -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
    return $c
}
# What a save writes: everything already in settings.json, with these choices laid over it (was Clip-Settings.glass.ps1:378-402, Get-NewSettings). $v: an ordered table of choices.
function Get-SmSettingsToSave($v) {
    $out = [ordered]@{}
    foreach ($p in (Get-ClipSettings).PSObject.Properties) { $out[$p.Name] = $p.Value }
    $raw = Get-SmRawSettings; if ($raw) { foreach ($p in $raw.PSObject.Properties) { $out[$p.Name] = $p.Value } }
    foreach ($k in $v.Keys) { $out[$k] = $v[$k] }
    $out['blur'] = [bool]$v.layoutFit; $out['crop'] = [bool]$v.layoutFill
    return $out
}
# The Clips view's More fold as he left it: 'open', or 'folded' (also when nothing is saved yet). The key clipsMore in settings.json, kept the way the menu's fold is (Skin-Picker.ps1
# Get-MenuFold, key menu). It is kept here and not in the page's own browser store because that store is per address, and the engine takes a free port at each start
# (Serve-ClipStudio.ps1), so the browser forgot it at every start (AMBER 12:06 pm: the fold remembers whether he left it open).
function Get-SmClipsMore {
    $raw = Get-SmRawSettings
    if ($raw -and ([string]$raw.clipsMore).Trim().ToLower() -eq 'open') { return 'open' }
    return 'folded'
}
# What this computer can do on the Settings page. Platform.ps1's Get-ClipCapabilities (P1) answers when it is there; until then Windows is the one machine with
# Streamlabs' scene and the CapCut kit. SaveKey: whether a key can be kept here at all (KeyWhere says where, in plain words).
function Get-SmCan {
    $detect = [bool](Test-ClipIsWindows); $capcut = [bool](Test-ClipIsWindows)
    if (Get-Command Get-ClipCapabilities -ErrorAction SilentlyContinue) {
        try { $cap = Get-ClipCapabilities; if ($null -ne $cap.Streamlabs) { $detect = [bool]$cap.Streamlabs }; if ($null -ne $cap.CapCut) { $capcut = [bool]$cap.CapCut } } catch { Add-SilentError $_ }
    }
    $ks = Get-SmKeyStore
    return [ordered]@{ Detect = $detect; CapCut = $capcut; SaveKey = ($ks.Kind -ne 'none'); KeyWhere = [string]$ks.Where }
}

# ---------- Who does what (was Clip-Seats.ps1) ----------
# What leaves this PC for a seat as it would be set: the bold part and the rest (was Clip-Seats.ps1:192-204, Show-Leaves; the window now calls this).
function Get-SmLeaves([string]$id, $s, $w) {
    $bold = 'Nothing.'; $rest = ''
    if ($w.Sends) { $bold = [string]$s.leaves; $rest = 'No video and no sound.' }
    elseif (-not @($s.may).Count) { $rest = [string]$s.leaves }
    elseif ($s.who -eq 'you') { $rest = $(if ($id -eq 'poster') { 'You write the captions. Nothing is ever posted without your yes.' } else { 'You do this job, at its desk.' }) }
    elseif ($s.who -eq 'rules') { $rest = 'The rules do this job.' }
    elseif ($s.stays) { $rest = 'It stays on this PC: the rules do this job.' }
    elseif ($w.NotBuilt) { $rest = $(if ($id -eq 'poster') { 'Not built yet: captions are drafted on the Post page, as before.' } else { 'Not built yet: the rules do this job. The AI has no call for this job.' }) }
    else { $rest = '"Let the AI pick and trim" is off in Settings, so no AI is asked.' }
    return [ordered]@{ Bold = $bold; Rest = $rest }
}
# The two switches' tooltips (was Clip-Seats.ps1:37-38).
function Get-SmStayTip($s) { if (@($s.may).Count) { return 'On: this job never sends anything. The rules do it, and its desk says so.' }; return 'Always on: this job is done by the app itself and never sends anything.' }
function Get-SmWaitTip([string]$id) { if ($script:CrewWaitable -contains $id) { return 'On: a run stops at this job and waits for you at its desk, until you hand on.' }; if ($id -eq 'poster') { return 'Always on: nothing is ever posted without your yes.' }; return 'Not built yet: a run cannot stop at this job.' }
# What a run costs as the page is set: WORKED OUT, never measured (was Clip-Seats.ps1:210-219, Show-Cost). The page picks With when the Story writer's way says
# 'the AI', and puts the clips limit where {n} is.
function Get-SmCost {
    return [ordered]@{
        With = @([ordered]@{ Label = 'Calls for {n} clips'; Value = '1' }, [ordered]@{ Label = 'If every clip is sent back'; Value = 'still 1: the rules answer a send-back' }, [ordered]@{ Label = 'Paid by'; Value = 'your own AI, as set on the AI page' }, [ordered]@{ Label = 'Still pictures sent'; Value = '5 for each clip the rules find' })
        Without = @([ordered]@{ Label = 'Calls for {n} clips'; Value = 'none' }, [ordered]@{ Label = 'If every clip is sent back'; Value = 'none' }, [ordered]@{ Label = 'Paid by'; Value = 'nothing to pay' }, [ordered]@{ Label = 'Still pictures sent'; Value = 'none' })
        Note = 'Worked out from the choices on this page, not measured. What a run really sent is on the Stages tab, under This run.'
        NotBuiltNote = 'Set to the AI and not built yet, so they add nothing: {list}.'
    }
}
# The eight seats, every way each could be set, the limits, the house rules' count and the cost lines.
function Get-SmSeatsView {
    $file = Read-CrewFile
    $seats = foreach ($id in $script:CrewOrder) {
        $s = Get-CrewSeat $id $file; $stage = Get-CrewStageOfSeat $id
        $ways = [ordered]@{}
        foreach ($who in $(if (@($s.may).Count) { @($s.may) } else { @('') })) {
            foreach ($st in $false, $true) {
                $t = $s.PSObject.Copy(); if ($who) { $t.who = $who }; if (@($s.may).Count) { $t.stays = $st }
                $w = Get-CrewSeatWorker $id $t
                $ways["$who|$(if ($st) { 1 } else { 0 })"] = [ordered]@{ By = [string]$w.By; Sends = [bool]$w.Sends; NotBuilt = [bool]$w.NotBuilt; Leaves = (Get-SmLeaves $id $t $w) }
            }
        }
        [ordered]@{
            Id = $id; Name = [string]$s.name; Stage = $(if ($stage) { Get-StageTitle $stage } else { 'Keeps track' }); Job = [string]$s.job
            May = @($s.may | ForEach-Object { [ordered]@{ Value = [string]$_; Text = [string]$script:CrewWhoWord[$_] } }); Lock = [string]$s.lock
            Who = [string]$s.who; WhoSet = [bool]$s.whoSet; Stays = [bool]$s.stays; Wait = [bool]($s.wait -or $s.who -eq 'you'); CanWait = [bool]$s.canWait
            StayTip = (Get-SmStayTip $s); WaitTip = (Get-SmWaitTip $id)
            Brief = [string]$s.brief; BriefApp = [string]$s.briefApp; BriefIs = [string]$s.briefIs; BriefAppWords = [int]$s.briefAppWords; BriefMax = [int]$s.briefMax
            BriefChanged = $(if ($s.briefIs -eq 'yours' -and [string]$s.briefChanged) { try { ([DateTime]::Parse([string]$s.briefChanged, [Globalization.CultureInfo]::InvariantCulture)).ToString('d MMMM', [Globalization.CultureInfo]::InvariantCulture) } catch { '' } } else { '' })
            BriefUse = [string](Get-CrewBriefUse $id $s)
            Rules = @($s.rules); Holds = @($s.holds); The = [string](Get-CrewThe $id)
            Ways = $ways
        }
    }
    $n = 0; try { $n = @(Get-HouseRules).Count } catch { Add-SilentError $_ }
    return [ordered]@{ Seats = @($seats); Limits = (Get-CrewLimits); HouseRules = $n; Cost = (Get-SmCost) }
}
# Save who, the two switches, the plans changed and the limits (was Clip-Seats.ps1:276-293, Save-All). Only what differs from the file is written. $want: seat id ->
# { who; stays; wait } (already checked), $briefs: seat id -> text, $limits: @(clips, sendBacks, calls) or $null. Returns what changed, in words.
function Save-SmSeatChoices([hashtable]$want, [hashtable]$briefs, $limits) {
    $said = @()
    foreach ($id in $script:CrewOrder) {
        if (-not $want.ContainsKey($id)) { continue }
        $s = Get-CrewSeat $id; $x = $want[$id]; if (-not @($s.may).Count) { continue }
        $k = [string]$x.who
        if ($k -and ($s.who -ne $k -or -not $s.whoSet)) { Set-CrewSeatWho $id $k; if ($s.who -ne $k) { $said += "$($s.name): $($script:CrewWhoWord[$k])" } }
        if ($null -ne $x.stays) { $st = [bool]$x.stays; if ($st -ne [bool]$s.stays) { Set-CrewSeatStays $id $st; $said += "$($s.name) $(if ($st) { 'stays on this PC' } else { 'may send' })" } }
        if ($s.canWait -and $null -ne $x.wait) { $you = ($k -eq 'you'); $wt = [bool]($x.wait -and -not $you); if ($wt -ne [bool]((Get-CrewSeat $id).wait)) { Set-CrewSeatWait $id $wt; $said += "$($s.name) $(if ($wt) { 'waits for you' } else { 'does not wait' })" } }
    }
    foreach ($id in @($briefs.Keys)) { $s = Get-CrewSeat $id; $t = ([string]$briefs[$id]).Trim(); if ($t -cne ([string]$s.brief).Trim()) { if (Set-CrewBrief $id $t) { $said += "$($s.name)'s plan is yours now" } else { $said += "$($s.name)'s plan is the app's again" } } }
    if ($limits) { $l = Get-CrewLimits; if ($limits[0] -ne $l.clips -or $limits[1] -ne $l.sendBacks -or $limits[2] -ne $l.calls) { Set-CrewLimits $limits[0] $limits[1] $limits[2]; $said += 'the limits' } }
    return , @($said)
}

# ---------- Your AI (was Clip-Ai.ps1) ----------
# The pilot and co-pilot as saved, or what the app does today when nothing is chosen (was Clip-Ai.ps1:161-177, Show-Form); whether each key is saved (never the key);
# the Claude logins and the sign-ins found.
function Get-SmSeatsLine($seats) {
    if (-not $seats) { return '' }
    return "Main AI: $($seats.pilot.name). $(if ($seats.copilot) { "Second AI: $($seats.copilot.name), which $(if ($seats.role -eq 'check') { 'checks the main AI''s work' } else { 'takes over if the main AI fails' })" } else { 'No second AI' })."
}
function Get-SmAiView {
    $ai = $null; $raw = Get-SmRawSettings; if ($raw) { $ai = $raw.ai }
    $pk = $(if ($ai -and $ai.pilot.kind) { [string]$ai.pilot.kind } elseif (Test-SmAiKeySaved 'ANTHROPIC_API_KEY') { 'anthropic' } else { 'claude-login' })
    $ck = $(if ($ai -and $ai.copilot.kind) { [string]$ai.copilot.kind } else { 'none' })
    $one = { param($kind, $s)
        $base = [string]$s.base; $m = $null; foreach ($k in $script:SmPresets.Keys) { if ($script:SmPresets[$k].base -and $script:SmPresets[$k].base -eq $base.TrimEnd('/')) { $m = $k; break } }
        [ordered]@{ Kind = $kind; Base = $base; Model = [string]$s.model; Service = $(if ($m) { $m } elseif ($base) { 'custom' } else { '' }) } }
    $logins = @(Get-ClaudeLoginStates | ForEach-Object { [ordered]@{ Name = [string]$_.Name; Folder = [string]$_.Folder; On = [bool]$_.On; Key = [string]$_.Key; State = [string]$_.State; Said = [string]$_.Said; UsedSaid = [string]$_.UsedSaid; Where = [string]$_.Where; OutSaid = [string]$_.OutSaid } })
    $have = @(Get-ClaudeLogins | ForEach-Object { $_.key })
    $found = @(Find-ClaudeSignInFolders | Where-Object { $have -notcontains (Get-ClaudeLoginKey $(if ($_.Usual) { '' } else { $_.Folder })) } | ForEach-Object { [ordered]@{ Name = [string]$_.Name; Folder = $(if ($_.Usual) { '' } else { [string]$_.Folder }); Usual = [bool]$_.Usual } })
    $saved = [ordered]@{}; foreach ($k in $script:SmKeyNames) { $saved[$k] = [bool](Test-SmAiKeySaved $k) }
    $ks = Get-SmKeyStore
    return [ordered]@{
        Pilot = (& $one $pk $(if ($ai) { $ai.pilot } else { $null })); Copilot = (& $one $ck $(if ($ai) { $ai.copilot } else { $null })); Role = $(if ($ai -and [string]$ai.copilotRole -eq 'check') { 'check' } else { 'backup' })
        Presets = @($script:SmPresets.Keys | ForEach-Object { [ordered]@{ Value = $_; Text = $script:SmPresets[$_].label; Base = $script:SmPresets[$_].base } })
        KeySaved = $saved; KeyStore = [ordered]@{ Can = ($ks.Kind -ne 'none'); Where = [string]$ks.Where; Said = [string]$ks.Said }
        Said = (Get-SmSeatsLine (Get-AiSeats))
        Logins = $logins; Found = $found
    }
}
# Write settings.json "ai" (was Clip-Ai.ps1:179-191, Save-Seats): the two checks the window makes, then every other key kept. $pilot / $copilot: { kind; base; model }
# (base without its last slash), $copilot.kind 'none' for nobody, $role 'backup' or 'check'. Returns @{ Error } or @{ Said; Log }.
function Save-SmAiSeats($pilot, $copilot, [string]$role) {
    foreach ($pair in @(@('Main AI', $pilot), @('Second AI', $copilot))) { if ($pair[1].kind -eq 'other' -and (-not $pair[1].base -or -not $pair[1].model)) { return @{ Error = "$($pair[0]): another AI needs both an address and a model name." } } }
    if ($copilot.kind -ne 'none' -and $copilot.kind -eq $pilot.kind -and $copilot.base -eq $pilot.base -and $copilot.model -eq $pilot.model) { return @{ Error = 'The co-pilot is the same AI as the pilot. Pick a different one, or set the co-pilot to Nobody.' } }
    $o = [ordered]@{}; $j = Get-SmRawSettings
    if ($j) { foreach ($pr in $j.PSObject.Properties) { $o[$pr.Name] = $pr.Value } } else { foreach ($pr in (Get-ClipSettings).PSObject.Properties) { $o[$pr.Name] = $pr.Value } }
    $o['ai'] = [ordered]@{ pilot = $pilot; copilot = $(if ($copilot.kind -eq 'none') { $null } else { $copilot }); copilotRole = $role }
    Save-ClipSettings $o
    $seats = Get-AiSeats
    return @{ Said = "Saved. $(Get-SmSeatsLine $seats)"; Log = "pilot $($seats.pilot.name)$(if ($seats.copilot) { ", co-pilot $($seats.copilot.name) ($($seats.role))" } else { ', no co-pilot' })" }
}
# The logins list as the page edits it (was Clip-Ai.ps1:217-235: Get-LoginEdit, Get-LoginIndex, Get-LoginNewName, Add-Login's name).
function Get-SmLoginEdit { return @(Get-ClaudeLogins | ForEach-Object { [pscustomobject]@{ name = $_.name; folder = $_.folder; on = [bool]$_.on } }) }
function Get-SmLoginIndex([string]$key) { $l = @(Get-ClaudeLogins); for ($i = 0; $i -lt $l.Count; $i++) { if ($l[$i].key -eq $key) { return $i } }; return -1 }
function Get-SmNth([int]$i) { return @('first', 'second', 'third', 'fourth', 'fifth', 'sixth')[[Math]::Min($i, 5)] }
function Get-SmLoginNewName([string]$folder) {
    $taken = @(Get-ClaudeLogins | ForEach-Object { $_.name.ToLowerInvariant() })
    $base = $(if (-not $folder) { $script:ClaudeUsualName } else { $leaf = (Split-Path $folder -Leaf) -replace '^\.claude[-_. ]*', ''; if ($leaf) { 'Login ' + $leaf.ToUpperInvariant() } else { 'Login' } })
    $n = $base; $k = 2; while ($taken -contains $n.ToLowerInvariant()) { $n = "$base $k"; $k++ }; return $n
}

# ---------- the two checks (was Clip-Ai.ps1:192-202 Test-Seat and :278-283 Check sign-in; run by Ai-Check.ps1 for the web, called by the window itself) ----------
# One short question to that AI (Invoke-AiSeat, up to 90 s). $seat: { kind; base; model; keyEnv; name }. Returns { Ok; Said }.
function Invoke-SmAiTest($seat) {
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $a = Invoke-AiSeat $seat 'You are a connection test. Reply with the single word READY.' @(@{ role = 'user'; content = 'Are you there?' }) 90
        $t = (([string]$a) -replace '\s+', ' ').Trim()
        return [ordered]@{ Ok = $true; Said = "It answered in $([Math]::Round($sw.Elapsed.TotalSeconds, 1)) s: `"$($t.Substring(0, [Math]::Min(40, $t.Length)))`"" }
    } catch { return [ordered]@{ Ok = $false; Said = "No answer: $((([string]$_.Exception.Message) -replace '\s+', ' '))" } }
}
# Whether one Claude login is signed in (Test-ClaudeLoginSignIn; $folder '' = the usual one). Returns { Ok; LoggedIn; Said }.
function Invoke-SmSignInCheck([string]$folder) {
    $res = Test-ClaudeLoginSignIn $folder
    return [ordered]@{ Ok = [bool]$res.LoggedIn; LoggedIn = [bool]$res.LoggedIn; Said = [string]$res.Said }
}

# ---------- the key store ----------
# Where a key is kept on this machine:
#   env       Windows: the user environment variable of that name, as the app always kept it (and this process's copy, so it is used at once)
#   keychain  a Mac: the login keychain, item service ClipStudio, account = the key's name, through /usr/bin/security (macOS ships it). The key goes to `security -i`
#             on its standard input, never on a command line another process could read. This process gets a copy too (as on Windows), so the server and
#             the jobs it starts use the key at once; Common.ps1's Get-AiSeatKey does not read the keychain yet (P2), so after a restart a Mac needs that.
#   none      anything else: not available, said in plain words.
# TEST ONLY: with CLIP_PLATFORM_TEST=1 and CLIP_KEYCHAIN_EXE naming a stand-in .ps1, the keychain way is taken on any machine through that stand-in, so the Mac
# branch runs on the PC and no test ever writes the real user environment or a real keychain. Platform.ps1's Save-AiKey / Remove-AiKey / Test-AiKeyThere (P1)
# are THE key store (the join, AMBER's ruling: one store): this file only checks the name and the paste and words the answer.
$script:SmKeyReadScopes = @('Process', 'User', 'Machine')      # what Get-AiSeatKey (Common.ps1) reads: a key is "saved" if the app would use one
$script:SmKeyWriteScopes = @('User', 'Process')                # what the window always wrote (Clip-Ai.ps1 Save key / Remove)
function Test-SmKeyTestMode { return (Test-ClipKeychainTestMode) }      # Platform.ps1's test mode (CLIP_PLATFORM_TEST=1 and CLIP_KEYCHAIN_EXE)
function Get-SmKeyStore {
    if (Test-SmKeyTestMode) { return @{ Kind = 'keychain'; Exe = [string]$env:CLIP_KEYCHAIN_EXE; Where = 'the login keychain (test stand-in)'; Said = 'Kept in the login keychain.' } }
    if (Test-ClipIsWindows) { return @{ Kind = 'env'; Exe = ''; Where = 'your Windows user settings'; Said = 'Kept in your Windows user settings, not in a file.' } }
    if ((Test-ClipIsMac) -and (Get-ClipKeychainTool)) { return @{ Kind = 'keychain'; Exe = [string](Get-ClipKeychainTool); Where = 'the login keychain'; Said = 'Kept in your login keychain, not in a file.' } }
    return @{ Kind = 'none'; Exe = ''; Where = ''; Said = 'Not available on this computer: a safe place to keep the key.' }
}
function Test-SmKeyName([string]$name) { return ($script:SmKeyNames -ccontains $name) }
# A key as pasted: trimmed, letters, digits and . _ ~ + / = - only (every service's keys are), 8 to 400 of them. Never says the key back.
function Test-SmKeyText($key) { return ($key -is [string] -and $key.Trim() -cmatch '^[A-Za-z0-9._~+/=-]{8,400}$') }
# Whether a variable is set in any of the given scopes (asking only: keys are kept and removed by Platform.ps1's one key store).
function Test-SmEnvKey([string]$name, [string[]]$scopes) { foreach ($sc in $scopes) { if ([Environment]::GetEnvironmentVariable($name, $sc)) { return $true } }; return $false }
function ConvertFrom-SmPlatformAnswer($r, [string]$okSaid) {
    if ($r -is [bool]) { return @{ Ok = $r; Said = $(if ($r) { $okSaid } else { 'That could not be done.' }) } }
    $ok = [bool]$(if ($null -ne $r.ok) { $r.ok } else { $r.Ok }); $said = [string]$(if ($r.said) { $r.said } else { $r.Said })
    return @{ Ok = $ok; Said = $(if ($ok) { $okSaid } elseif ($said) { $said } else { 'That could not be done.' }) }      # done: the window's own words; not done: Platform's reason
}
# Whether a key of that name is saved where the app would read it. Windows: exactly what Get-AiSeatKey reads (this process, the user, the machine).
function Test-SmAiKeySaved([string]$name) {
    if (-not (Test-SmKeyName $name)) { return $false }
    if (-not (Test-SmKeyTestMode) -and (Test-SmEnvKey $name @('Process'))) { return $true }      # this process's copy (a Mac's after Save, as Windows')
    return [bool](Test-AiKeyThere -Name $name -OrMachine)      # Platform.ps1, the one key store: Windows the user (or machine) variable, a Mac the Keychain
}
# Save or remove a key. Returns @{ Ok; Said } in plain words; never the key, never a reason that holds it.
function Save-SmAiKey([string]$name, [string]$key) {
    if (-not (Test-SmKeyName $name)) { return @{ Ok = $false; Said = 'Not a key this app keeps.' } }
    if (-not (Test-SmKeyText $key)) { return @{ Ok = $false; Said = 'That does not look like a key: paste it again, the whole of it.' } }
    $key = $key.Trim(); $ok = 'Key saved. Press Test this AI to check it.'
    if ((Get-SmKeyStore).Kind -eq 'none') { return @{ Ok = $false; Said = (Get-SmKeyStore).Said } }
    return (ConvertFrom-SmPlatformAnswer (Save-AiKey -Name $name -Key $key) $ok)      # Platform.ps1: a Mac gets it on security -i standard input
}
function Remove-SmAiKey([string]$name) {
    if (-not (Test-SmKeyName $name)) { return @{ Ok = $false; Said = 'Not a key this app keeps.' } }
    if ((Get-SmKeyStore).Kind -eq 'none') { return @{ Ok = $false; Said = (Get-SmKeyStore).Said } }
    $r = Remove-AiKey -Name $name
    if ($r.ok -and [string]$r.said -eq 'No key was saved.') { return @{ Ok = $false; Said = 'No key was saved.' } }
    return (ConvertFrom-SmPlatformAnswer $r 'Key removed.')
}
