# R4: the HOUSE FINISH ("beautify"), applied INSIDE DaVinci Resolve with Resolve's own tools - the clip studio's partnership with Resolve is for its cache and
# its effects, so the finish is not an ffmpeg step here (finish.ps1 stays the backup route for a clip with no Resolve timeline). His ruling, quoted (W-0626):
# "we want beautify thats the reason clip studio partners with resolve is for its cache and effects". It builds on W-0567 (a house finish on every post),
# W-0581 (beautify the clips too, one switchable node per step) and W-0583 (the house numbers: finish_settings.env).
#
# The route (what Resolve's scripting notes allow; see data\ops\amber\r4-finish-in-resolve-design.md):
#   once, by hand, in Resolve   build the node tree, one LABELLED node per ingredient (curve, edge fade, grain), grab a still, export it as a .drx (Finish\README.txt)
#   Finish\house-finish.json    the pack: which .drx, which LUT, which node label is which setting, the scope and the grade mode (read here)
#   Finish\house-finish.drx     the exported still (Clip Studio never writes or edits it; its SHA1 goes on the record). Without it the pack is NOT complete:
#                               the plan says so in words and nothing is attempted
#   Finish\house-film-curve.cube the house film curve as a 1D LUT, made by helpers\house_curve.py from the finisher's own formula and numbers
#   per build                   helpers\resolve_finish.py applies the .drx with Graph.ApplyGradeFromDRX to the timeline the build has JUST made, re-reads the
#                               graph, and switches each node on or off. A graph that already has a grade is left alone and said (it would be replaced).
# Nothing here starts Resolve. The scripting notes have no call that adds a node or puts an OFX on a node, so a node that is not in the .drx cannot be made by script.
#
# Whether a clip gets it (W-0626 with W-0567/W-0581: the house finish goes on every clip; W-0535's "options, per clip" stays for looks and grades):
#   settings.json "resolveFinish": "all" (DEFAULT: every clip, unless its own option says off) | "clips" (only a clip turned on) | "off" (master switch: none)
#   record.options.finish = { on: true|false, nodes: { grain: false } }     per clip; no entry = the global default; each node can be switched off
# The record keeps what was applied, per Resolve timeline: record.timelines[i].finish = { state, file, sha1, scope, places, when, nodes: [ { label, setting, on, set } ], problems, notes, said }.
# ASCII-only source. Dot-sourced by Resolve-Build.ps1 (after Common.ps1 and Clip-Record.ps1).

$script:ClipFinishDirOverride = ''      # the tests point this at a made-up Finish folder
function Get-ClipFinishDir { if ($script:ClipFinishDirOverride) { return $script:ClipFinishDirOverride }; return (Join-Path $PSScriptRoot 'Finish') }

# the global switch from settings.json (Get-ClipSettings only knows its own list of keys, so this reads the file itself). A word it does not know is the default, said in errors.log.
function Get-ClipFinishGlobal {
    $v = 'all'
    try { if (Test-Path -LiteralPath $script:SettingsFile) { $j = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-ClipJson; if ($j -and $j.PSObject.Properties['resolveFinish'] -and [string]$j.resolveFinish) { $v = ([string]$j.resolveFinish).Trim().ToLowerInvariant() } } } catch { Add-SilentError $_ }
    if ($v -notin 'clips', 'all', 'off') { try { throw "settings.json resolveFinish is '$v', which is not all, clips or off: the default (all) is used" } catch { Add-SilentError $_ }; $v = 'all' }
    return $v
}

# The finish pack on disk: Ok = $false with a plain Why when there is none or it is not complete (the plan then keeps the empty slot "House finish (to come)").
# Manifest Finish\house-finish.json: { "drx": "house-finish.drx", "lut": "house-film-curve.cube" (optional), "scope": "timeline" | "items", "gradeMode": 0,
#   "nodes": [ { "label": "House curve", "setting": "curve", "what": "...", "default": true, "cache": "enabled" (optional), "lutFor": true (optional) }, ... ] }
# Notes: what is not right but does not stop it (a LUT named and not there).
function Get-ClipFinishPack {
    $fpJson = Join-Path 'Finish' 'house-finish.json'; $fpReadme = Join-Path 'Finish' 'README.txt'      # the folder words in the reasons, with this machine's own separator (M17 item 2, M20)
    $dir = Get-ClipFinishDir; $o = [pscustomobject][ordered]@{ Ok = $false; Why = ''; Dir = $dir; Drx = ''; Sha1 = ''; Lut = ''; Scope = 'timeline'; GradeMode = 0; Nodes = @(); Notes = @() }
    $mf = Join-Path $dir 'house-finish.json'
    if (-not (Test-Path -LiteralPath $mf)) { $o.Why = "there is no finish pack yet: $fpJson is not there (the look is built once in Resolve and exported as a .drx; $fpReadme says how)"; return $o }
    $m = $null; try { $m = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-ClipJson } catch { $o.Why = "$fpJson could not be read ($($_.Exception.Message)), so nothing is applied"; return $o }
    if (-not $m -or -not $m.PSObject.Properties['drx'] -or -not [string]$m.drx) { $o.Why = "$fpJson does not name the .drx file, so nothing is applied"; return $o }
    $drx = Join-Path $dir ([string]$m.drx -replace '[\\/]', [string][IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $drx -PathType Leaf)) { $o.Why = "the finish pack is not complete: $(Join-Path 'Finish' ([string]$m.drx)) is not there yet. It is the look, made once by hand in Resolve and exported as a still (the steps are in $fpReadme). Until it is there nothing is applied."; return $o }
    $nodes = @(); $seen = @{}
    foreach ($n in @($m.nodes | ForEach-Object { $_ } | Where-Object { $_ })) {
        if (-not [string]$n.label -or -not [string]$n.setting) { $o.Why = "a node in $fpJson has no label or no setting name, so nothing is applied"; return $o }
        if ($seen.ContainsKey([string]$n.label)) { $o.Why = "$fpJson names the node ""$([string]$n.label)"" twice, so nothing is applied"; return $o }; $seen[[string]$n.label] = $true
        $nodes += [pscustomobject][ordered]@{ Label = [string]$n.label; Setting = [string]$n.setting; What = $(if ($n.PSObject.Properties['what']) { [string]$n.what } else { '' }); Default = $(if ($n.PSObject.Properties['default']) { [bool]$n.default } else { $true })
            Cache = $(if ($n.PSObject.Properties['cache']) { [string]$n.cache } else { '' }); LutFor = [bool]($n.PSObject.Properties['lutFor'] -and $n.lutFor) } }
    if (-not $nodes.Count) { $o.Why = "$fpJson lists no nodes, so nothing is applied"; return $o }
    try { $o.Sha1 = (Get-FileHash -LiteralPath $drx -Algorithm SHA1 -ErrorAction Stop).Hash.ToLowerInvariant() } catch { $o.Why = "the finish file $([string]$m.drx) could not be read ($($_.Exception.Message)), so nothing is applied"; return $o }
    $o.Drx = $drx; $o.Nodes = @($nodes)
    if ($m.PSObject.Properties['lut'] -and [string]$m.lut) {
        $lp = Join-Path $dir ([string]$m.lut -replace '[\\/]', [string][IO.Path]::DirectorySeparatorChar)
        if (Test-Path -LiteralPath $lp -PathType Leaf) { $o.Lut = $lp } else { $o.Notes = @("the LUT $([string]$m.lut) named in $fpJson is not in the Finish folder; the .drx is applied with whatever LUT it carries") }
    }
    if ($m.PSObject.Properties['scope'] -and [string]$m.scope -in 'timeline', 'items') { $o.Scope = [string]$m.scope }
    if ($m.PSObject.Properties['gradeMode'] -and [string]$m.gradeMode -match '^[012]$') { $o.GradeMode = [int]$m.gradeMode }
    $o.Ok = $true; return $o
}

# Does THIS clip get the finish, and which nodes are on? Returns Mode (in words), On, Nodes (setting -> bool).
function Get-ClipFinishChoice($Entry, $Pack) {
    $gl = Get-ClipFinishGlobal; $opt = $null
    if ($Entry -and (Get-ClipHasRecord $Entry) -and $Entry.record.PSObject.Properties['options'] -and $Entry.record.options -and $Entry.record.options.PSObject.Properties['finish']) { $opt = $Entry.record.options.finish }
    $c = [pscustomobject][ordered]@{ Global = $gl; Mode = ''; On = $false; Nodes = [ordered]@{} }
    if ($gl -eq 'off') { $c.Mode = 'off by settings (resolveFinish is off)'; return $c }
    $own = $null; if ($opt -and $opt.PSObject.Properties['on'] -and $null -ne $opt.on) { $own = [bool]$opt.on }
    if ($null -ne $own) { $c.On = $own; $c.Mode = $(if ($own) { 'on for this clip' } else { 'off for this clip (its own setting)' }) }
    elseif ($gl -eq 'all') { $c.On = $true; $c.Mode = 'on for every clip (the default)' }
    else { $c.Mode = 'off for this clip (resolveFinish is clips: a clip gets it only when it is turned on)' }
    if ($Pack -and $Pack.Ok) {
        foreach ($n in $Pack.Nodes) { $v = [bool]$n.Default; if ($opt -and $opt.PSObject.Properties['nodes'] -and $opt.nodes -and $opt.nodes.PSObject.Properties[$n.Setting]) { $v = [bool]$opt.nodes.($n.Setting) }; $c.Nodes[$n.Setting] = $v }
    }
    return $c
}

# The empty slot: no pack, a pack that is not complete, or a pack that could not be read
function New-ClipFinishSlot([string]$TrackId, [string]$Why) {
    return [pscustomobject][ordered]@{ Track = $TrackId; Name = 'House finish (to come)'; State = 'to come'; On = $false; Why = $Why; File = ''; Sha1 = ''; Lut = ''; Scope = ''; GradeMode = 0; Nodes = @(); Mode = ''; Notes = @() }
}

# The plan's Finish: a track, a name, and either the file with its nodes or the empty slot with the plain reason.
# State: 'to come' (no complete pack), 'off' (a pack, this clip does not get it), 'on' (it is applied when the timeline is built in an open Resolve).
function Get-ClipFinishPlan($Entry, [string]$TrackId) {
    $pack = Get-ClipFinishPack
    if (-not $pack.Ok) { return (New-ClipFinishSlot $TrackId $pack.Why) }
    $ch = Get-ClipFinishChoice $Entry $pack
    $nodes = @($pack.Nodes | ForEach-Object { [pscustomobject][ordered]@{ Label = $_.Label; Setting = $_.Setting; What = $_.What; On = [bool]$ch.Nodes[$_.Setting]; Cache = $_.Cache; LutFor = $_.LutFor } })
    $nm = $(if ($ch.On) { 'House finish' } else { 'House finish (off)' })
    $why = $(if ($ch.On) { "the house finish ($(Split-Path $pack.Drx -Leaf)) is applied in Resolve with its own nodes: $((@($nodes | ForEach-Object { "$($_.Label) $(if ($_.On) { 'on' } else { 'off' })" })) -join ', '). Switch any node in the Color page." } else { "the house finish is $($ch.Mode); the finish file is ready and nothing is applied" })
    if (@($pack.Notes).Count) { $why += ' Note: ' + (@($pack.Notes) -join '; ') + '.' }
    return [pscustomobject][ordered]@{ Track = $TrackId; Name = $nm; State = $(if ($ch.On) { 'on' } else { 'off' }); On = [bool]$ch.On; Why = $why; File = $pack.Drx; Sha1 = $pack.Sha1; Lut = $pack.Lut; Scope = $pack.Scope; GradeMode = $pack.GradeMode; Nodes = $nodes; Mode = $ch.Mode; Notes = @($pack.Notes) }
}

# The plan's finish as the plain document the Resolve helper reads (every name lower-case, the same shape resolve_finish.py expects)
function ConvertTo-ClipFinishDoc($Finish) {
    if (-not $Finish) { return $null }
    return [pscustomobject][ordered]@{ track = $Finish.Track; name = $Finish.Name; state = $Finish.State; on = [bool]$Finish.On; why = $Finish.Why; drx = $Finish.File; drxSha1 = $Finish.Sha1; lut = $Finish.Lut; scope = $Finish.Scope; gradeMode = [int]$Finish.GradeMode
        nodes = @($Finish.Nodes | ForEach-Object { $n = [ordered]@{ label = $_.Label; setting = $_.Setting; on = [bool]$_.On }; if ($_.Cache) { $n['cache'] = $_.Cache }; if ($_.LutFor) { $n['lutFor'] = $true }; [pscustomobject]$n }) }
}

# Turns the finish on or off for ONE clip, and any node: -Nodes @{ grain = $false }. Written into record.options.finish (nothing else of the record is touched).
# -Default takes the clip's own setting away again, so the global switch decides.
function Set-ClipFinishOption([string]$MetaFile, [string]$ClipBase, [bool]$On, [hashtable]$Nodes = @{}, [switch]$Default) {
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        if (-not $rc.PSObject.Properties['options'] -or -not $rc.options) { Set-ClipRecProp $rc 'options' ([pscustomobject]@{}) }
        if ($Default) { if ($rc.options.PSObject.Properties['finish']) { $rc.options.PSObject.Properties.Remove('finish') }; return }
        $nd = [ordered]@{}; foreach ($k in @($Nodes.Keys)) { $nd[[string]$k] = [bool]$Nodes[$k] }
        Set-ClipRecProp $rc.options 'finish' ([pscustomobject][ordered]@{ on = $On; nodes = [pscustomobject]$nd })
    })
}

# What was applied, on the record, against the timeline it was applied to ($Report is the helper's answer; $Finish is the plan's). Returns the record.
# A node is "set" only when EVERY place that took the grade confirmed it (Resolve read it back as asked). No report is a failure, never an "applied".
# Throws when the record has no timeline of that name (nothing is written then).
function Set-ClipRecordTimelineFinish([string]$MetaFile, [string]$ClipBase, [string]$TimelineName, $Finish, $Report) {
    return (Edit-ClipRecord $MetaFile $ClipBase {
        param($rc, $en)
        $tls = @($rc.timelines | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.name -eq $TimelineName })
        if (-not $tls.Count) { throw "No Resolve timeline called ""$TimelineName"" is on record for this clip, so the finish was not recorded." }
        $done = @(); if ($Report -and $Report.PSObject.Properties['targets']) { $done = @($Report.targets | ForEach-Object { $_ } | Where-Object { $_ -and $_.PSObject.Properties['applied'] -and $_.applied }) }
        $nodes = @(); foreach ($n in @($Finish.Nodes)) {
            $ok = [bool]$done.Count; foreach ($t in $done) { $r = @($t.nodes | ForEach-Object { $_ } | Where-Object { $_ -and [string]$_.label -eq $n.Label }) | Select-Object -First 1; if (-not ($r -and $r.set)) { $ok = $false } }
            $nodes += [pscustomobject][ordered]@{ label = $n.Label; setting = $n.Setting; on = [bool]$n.On; set = $ok } }
        $probs = @(); if ($Report -and $Report.PSObject.Properties['problems']) { $probs = @($Report.problems | ForEach-Object { [string]$_ }) }
        $nts = @(); if ($Report -and $Report.PSObject.Properties['notes']) { $nts = @($Report.notes | ForEach-Object { [string]$_ }) }
        $state = 'failed'; if ($Report -and $Report.PSObject.Properties['state'] -and [string]$Report.state -in 'applied', 'partly', 'failed') { $state = [string]$Report.state }
        if ($state -eq 'applied' -and -not $done.Count) { $state = 'failed' }
        if (-not $Report) { $probs = @('Resolve gave no word on the house finish, so it is recorded as not applied') }
        $row = [pscustomobject][ordered]@{ state = $state; file = (Split-Path ([string]$Finish.File) -Leaf); sha1 = [string]$Finish.Sha1
            scope = $(if ($Report -and $Report.PSObject.Properties['scope']) { [string]$Report.scope } else { '' }); places = $done.Count; when = (Get-ClipRecordNow); nodes = @($nodes); problems = @($probs); notes = @($nts)
            said = $(if ($Report -and $Report.PSObject.Properties['said']) { [string]$Report.said } else { '' }) }
        foreach ($t in $tls) { Set-ClipRecProp $t 'finish' $row }
    })
}
