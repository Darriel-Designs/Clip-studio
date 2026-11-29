# R4: the house finish applied INSIDE Resolve (Resolve-Finish.ps1, helpers\resolve_finish.py, helpers\house_curve.py, Finish\, the plan in Resolve-Build.ps1).
# Run by Tests\Run-Tests.ps1, which dot-sources this file AFTER Resolve-Build-Tests.ps1: it uses that file's Check, Equal, Skip, $root, New-RbClip and $script:rbPy.
# Resolve is never started or asked anything: the Resolve side is a STAND-IN (a fake graph in helpers\resolve_finish.py that behaves as the scripting notes say:
# the Graph that took a .drx is dead afterwards). Everything is made up in $env:TEMP\clipstudio-r4-tests (removed at the end). ASCII-only source.
Write-Output 'R4: the house finish in Resolve (a stand-in Resolve):'
. (Join-Path $root 'Resolve-Build.ps1')
$script:rfBase = Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-r4-tests') ([Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $script:rfBase | Out-Null
$script:rbBase = $script:rfBase      # New-RbClip (Resolve-Build-Tests.ps1) makes its clips under this
$script:rfFinishScript = Join-Path (Join-Path $root 'helpers') 'resolve_finish.py'
function Invoke-RfHelper([string[]]$a) {
    $o = & $script:rbPy $script:rfFinishScript @a 2>&1; $line = @($o | Where-Object { "$_" -match '^\s*\{' }) | Select-Object -Last 1; if (-not $line) { throw "the helper said: $($o -join ' ')" }; return ("$line" | ConvertFrom-Json)
}
# a made-up Finish folder: a .drx (any bytes: the stand-in never reads it), a LUT, and the manifest with three labelled nodes
function New-RfPack([string]$name, [switch]$NoDrx, [switch]$NoLut, $Nodes = $null) {
    $d = Join-Path $script:rfBase $name; New-Item -ItemType Directory -Force $d | Out-Null
    if (-not $NoDrx) { [IO.File]::WriteAllBytes((Join-Path $d 'house-finish.drx'), [Text.Encoding]::ASCII.GetBytes('made-up still ' + $name)) }
    if (-not $NoLut) { [IO.File]::WriteAllText((Join-Path $d 'house-film-curve.cube'), "LUT_1D_SIZE 2`n0 0 0`n1 1 1`n") }
    if (-not $Nodes) { $Nodes = @([ordered]@{ label = 'House curve'; setting = 'curve'; what = 'film curve LUT'; lutFor = $true }, [ordered]@{ label = 'House edge fade'; setting = 'edge'; what = 'edge fade' }, [ordered]@{ label = 'House grain'; setting = 'grain'; what = 'Resolve film grain'; cache = 'enabled' }) }
    $m = [ordered]@{ drx = 'house-finish.drx'; lut = 'house-film-curve.cube'; scope = 'timeline'; gradeMode = 0; nodes = @($Nodes) }
    [IO.File]::WriteAllText((Join-Path $d 'house-finish.json'), (ConvertTo-Json -InputObject $m -Depth 6)); return $d
}
function New-RfEntry($On = $null, [hashtable]$Off = @{}) {
    $o = [pscustomobject]@{}; if ($null -ne $On) { $o = [pscustomobject]@{ finish = [pscustomobject]@{ on = [bool]$On; nodes = [pscustomobject]$Off } } }
    return [pscustomobject]@{ record = [pscustomobject]@{ stage = 'found'; options = $o } }
}
function New-RfFinish($Pack, $On = $true, [hashtable]$Off = @{}) { $script:ClipFinishDirOverride = $Pack; return (Get-ClipFinishPlan (New-RfEntry $On $Off) 'V4') }
function Save-RfSettings([string]$json) { $f = Join-Path $script:rfBase ('settings-' + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($f, $json); return $f }
$script:rfSettingsKeep = $script:SettingsFile
$script:SettingsFile = (Join-Path $script:rfBase 'no-such-settings.json')      # the default, whatever his own settings.json says
$script:rfPack = New-RfPack 'pack'

# ----- the pack and the plan -----
Check 'no finish pack: the plan keeps the empty slot "House finish (to come)" and says in words why' {
    $script:ClipFinishDirOverride = (Join-Path $script:rfBase 'none'); $f = Get-ClipFinishPlan $null 'V4'
    Equal $f.Name 'House finish (to come)'; Equal $f.State 'to come'; Equal $f.On $false; if ($f.Why -notmatch 'no finish pack yet') { throw $f.Why }; Equal @($f.Nodes).Count 0 }
Check 'a manifest whose .drx is missing: the pack is NOT complete, said in plain words naming the file, the slot stays (to come) and nothing is planned' {
    $d = New-RfPack 'nodrx' -NoDrx; $f = New-RfFinish $d $true; Equal $f.State 'to come'; Equal $f.On $false; Equal $f.File ''; Equal @($f.Nodes).Count 0
    if ($f.Why -notmatch 'not complete' -or $f.Why -notmatch 'house-finish\.drx' -or $f.Why -notmatch 'nothing is applied') { throw $f.Why }
    $doc = ConvertTo-ClipFinishDoc $f; Equal $doc.on $false; Equal $doc.drx '' }
Check 'the reasons name the Finish folder''s files with this machine''s own separator (Join-Path: Finish/house-finish.drx on a Mac; M17 item 2, M20): no backslash path is written into Get-ClipFinishPack' {
    $d = New-RfPack 'nodrx-sep' -NoDrx; $script:ClipFinishDirOverride = $d; $p = Get-ClipFinishPack
    if (-not ([string]$p.Why).Contains("$(Join-Path 'Finish' 'house-finish.drx') is not there yet") -or -not ([string]$p.Why).Contains((Join-Path 'Finish' 'README.txt'))) { throw $p.Why }
    $script:ClipFinishDirOverride = (Join-Path $script:rfBase 'none-sep'); $p = Get-ClipFinishPack; if (-not ([string]$p.Why).Contains((Join-Path 'Finish' 'house-finish.json'))) { throw $p.Why }
    $e = $null; $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Resolve-Finish.ps1'), [ref]$null, [ref]$e)
    $fn = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Get-ClipFinishPack' }, $true))[0]
    $lits = @($fn.FindAll({ param($a) $a -is [Management.Automation.Language.StringConstantExpressionAst] -or $a -is [Management.Automation.Language.ExpandableStringExpressionAst] }, $true) | Where-Object { $_.Value -match ('Finish' + [regex]::Escape([string][char]92)) })
    if ($lits.Count) { throw "a backslash Finish path is written into the code: $(@($lits | ForEach-Object { $_.Extent.StartLineNumber }) -join ', ')" } }
Check 'the DEFAULT (W-0626, W-0567, W-0581): with a pack, a clip that never said anything gets the house finish, every node on' {
    $script:ClipFinishDirOverride = $script:rfPack; Equal (Get-ClipFinishGlobal) 'all'
    $f = Get-ClipFinishPlan (New-RfEntry) 'V4'; Equal $f.State 'on'; Equal $f.Name 'House finish'; Equal @($f.Nodes).Count 3; Equal $f.Nodes[0].Label 'House curve'
    Equal (($f.Nodes | ForEach-Object { "$($_.Setting)=$($_.On)" }) -join ' ') 'curve=True edge=True grain=True'; if ($f.Mode -notmatch 'every clip') { throw $f.Mode }
    Equal (Get-ClipFinishPlan $null 'V4').State 'on' }
Check 'one clip switched off, and one node switched off: the file, its SHA1, the nodes with their on and off, and the LUT' {
    Equal (New-RfFinish $script:rfPack $false).State 'off'; Equal (New-RfFinish $script:rfPack $false).Name 'House finish (off)'
    $f = New-RfFinish $script:rfPack $true @{ grain = $false }; Equal $f.State 'on'; Equal $f.Sha1 ((Get-FileHash (Join-Path $script:rfPack 'house-finish.drx') -Algorithm SHA1).Hash.ToLowerInvariant())
    Equal (($f.Nodes | ForEach-Object { "$($_.Label)=$($_.On)" }) -join ' | ') 'House curve=True | House edge fade=True | House grain=False'; Equal (Split-Path $f.Lut -Leaf) 'house-film-curve.cube'; Equal $f.Scope 'timeline'; Equal $f.Nodes[2].Cache 'enabled' }
Check 'the settings switch: off beats a clip that asked; clips leaves a silent clip off; a clip that said off beats all; a word it does not know is the default (all)' {
    try {
        $script:SettingsFile = Save-RfSettings '{"resolveFinish":"off"}'; Equal (New-RfFinish $script:rfPack $true).State 'off'; Equal (New-RfFinish $script:rfPack $null).State 'off'
        $script:SettingsFile = Save-RfSettings '{"resolveFinish":"clips"}'; Equal (New-RfFinish $script:rfPack $null).State 'off'; Equal (New-RfFinish $script:rfPack $true).State 'on'
        $script:SettingsFile = Save-RfSettings '{"resolveFinish":"all"}'; Equal (New-RfFinish $script:rfPack $null).State 'on'; Equal (New-RfFinish $script:rfPack $false).State 'off'
        $script:SettingsFile = Save-RfSettings '{"resolveFinish":"nonsense"}'; Equal (Get-ClipFinishGlobal) 'all'
        $script:SettingsFile = Save-RfSettings '{"other":1}'; Equal (Get-ClipFinishGlobal) 'all'
    } finally { $script:SettingsFile = (Join-Path $script:rfBase 'no-such-settings.json') } }
Check 'a LUT named in the manifest but not in the folder is said on the plan, never dropped without a word' {
    $d = New-RfPack 'nolut' -NoLut; $f = New-RfFinish $d $true; Equal $f.State 'on'; Equal $f.Lut ''; if ($f.Why -notmatch 'house-film-curve\.cube named in Finish\\house-finish\.json is not in the Finish folder') { throw $f.Why } }
Check 'a manifest that names the same node twice is refused in words, and nothing is planned' {
    $d = New-RfPack 'twice' -Nodes @([ordered]@{ label = 'House grain'; setting = 'grain' }, [ordered]@{ label = 'House grain'; setting = 'grain2' }); $f = New-RfFinish $d $true
    Equal $f.State 'to come'; if ($f.Why -notmatch 'twice') { throw $f.Why } }
Check 'a finish pack that cannot be read does not fail the timeline plan: the slot is (to come) with the reason' {
    $t = [IO.File]::ReadAllText((Join-Path $root 'Resolve-Build.ps1')); if ($t -notmatch 'try \{ \$fin = Get-ClipFinishPlan \$en \$fid \} catch') { throw 'the plan does not guard the finish' }
    $s = New-ClipFinishSlot 'V4' 'because'; Equal $s.State 'to come'; Equal $s.Name 'House finish (to come)'; Equal $s.Why 'because' }

# ----- the committed Finish folder: the LUT, the manifest template, the steps -----
$script:rfAppFinish = Join-Path $root 'Finish'
Check 'Finish\house-film-curve.cube is the finisher''s film curve: y = 0.02 + 0.95 * (x - 0.20 * sin(2 pi x) / (2 pi)) at every sampled point, the same on R, G and B' {
    $lines = [IO.File]::ReadAllLines((Join-Path $script:rfAppFinish 'house-film-curve.cube')); $inv = [Globalization.CultureInfo]::InvariantCulture
    $sz = @($lines | Where-Object { $_ -match '^LUT_1D_SIZE (\d+)$' } | ForEach-Object { [int]$Matches[1] }); Equal $sz.Count 1; Equal $sz[0] 1024
    if (-not ($lines -contains 'DOMAIN_MIN 0.0 0.0 0.0') -or -not ($lines -contains 'DOMAIN_MAX 1.0 1.0 1.0')) { throw 'no 0..1 domain' }
    $rows = @($lines | Where-Object { $_ -match '^-?[0-9]' }); Equal $rows.Count 1024
    foreach ($i in 0, 1, 2, 100, 255, 256, 341, 511, 512, 700, 767, 900, 1022, 1023) {
        $x = $i / 1023.0; $want = 0.02 + (0.97 - 0.02) * ($x - 0.20 * [Math]::Sin(2 * [Math]::PI * $x) / (2 * [Math]::PI))
        $v = @($rows[$i] -split ' ' | ForEach-Object { [double]::Parse($_, $inv) }); Equal $v.Count 3
        foreach ($c in $v) { if ([Math]::Abs($c - $want) -gt 1e-8) { throw "point $i ($x): $c, the formula gives $want" } }
    }
    $prev = -1.0; foreach ($r in $rows) { $c = [double]::Parse(($r -split ' ')[0], $inv); if ($c -le $prev) { throw "the curve does not rise at $r" }; $prev = $c }
    if ([IO.File]::ReadAllText((Join-Path $script:rfAppFinish 'house-film-curve.cube')) -match '[^\x00-\x7F]') { throw 'not ASCII' } }
if (-not $script:rbPy) { Skip 'helpers\house_curve.py was not run: no Python on this PC' }
else {
    Check 'helpers\house_curve.py makes the committed cube again line for line, and takes its numbers from a finish_settings.env' {
        $o = Join-Path $script:rfBase 'again.cube'; $a = & $script:rbPy (Join-Path (Join-Path $root 'helpers') 'house_curve.py') --out $o 2>&1 | Where-Object { "$_" -match '^\s*\{' } | Select-Object -Last 1 | ConvertFrom-Json; if (-not $a.ok) { throw 'it said no' }
        $x = [IO.File]::ReadAllText($o) -replace "`r`n", "`n"; $y = [IO.File]::ReadAllText((Join-Path $script:rfAppFinish 'house-film-curve.cube')) -replace "`r`n", "`n"; if ($x -cne $y) { throw 'the cube made now is not the committed one' }      # line for line: git may check it out with either line ending
        $env1 = Join-Path $script:rfBase 'flat.env'; [IO.File]::WriteAllText($env1, "# test`r`nCURVE_S=0`r`nCURVE_LIFT=0.1   # lifted`r`nCURVE_TOP=0.9`r`n"); $o2 = Join-Path $script:rfBase 'flat.cube'
        $b = & $script:rbPy (Join-Path (Join-Path $root 'helpers') 'house_curve.py') --settings $env1 --out $o2 --size 3 2>&1 | Where-Object { "$_" -match '^\s*\{' } | Select-Object -Last 1 | ConvertFrom-Json; if (-not $b.ok) { throw 'it said no' }
        Equal ((@([IO.File]::ReadAllLines($o2) | Where-Object { $_ -match '^[0-9]' })) -join '|') '0.10000000 0.10000000 0.10000000|0.50000000 0.50000000 0.50000000|0.90000000 0.90000000 0.90000000' }
}
Check 'Finish\house-finish.json is a complete manifest waiting only for the .drx: the three labels in house order, the curve node takes the LUT, grain last' {
    $mf = Join-Path $script:rfAppFinish 'house-finish.json'; $m = [IO.File]::ReadAllText($mf) | ConvertFrom-Json; Equal $m.drx 'house-finish.drx'; Equal $m.lut 'house-film-curve.cube'; Equal $m.scope 'timeline'
    $d = Join-Path $script:rfBase 'template'; New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item $mf $d; Copy-Item (Join-Path $script:rfAppFinish 'house-film-curve.cube') $d; [IO.File]::WriteAllText((Join-Path $d 'house-finish.drx'), 'made-up')
    $script:ClipFinishDirOverride = $d; $p = Get-ClipFinishPack; if (-not $p.Ok) { throw $p.Why }
    Equal (($p.Nodes | ForEach-Object { "$($_.Label)/$($_.Setting)" }) -join ' | ') 'House curve/curve | House edge fade/edge | House grain/grain'; Equal $p.Nodes[0].LutFor $true; Equal (Split-Path $p.Lut -Leaf) 'house-film-curve.cube'
    if (-not (Test-Path -LiteralPath (Join-Path $script:rfAppFinish 'house-finish.drx'))) {
        $script:ClipFinishDirOverride = $script:rfAppFinish; $f = Get-ClipFinishPlan $null 'V4'; Equal $f.State 'to come'; if ($f.Why -notmatch 'not complete') { throw $f.Why } } }
Check 'Finish\README.txt lists the owner''s one-time steps in Resolve: the three labels in order, the still, the .drx name, where the files go, and luma-only against per-channel' {
    $t = [IO.File]::ReadAllText((Join-Path $script:rfAppFinish 'README.txt')); if ($t -match '[^\x00-\x7F]') { throw 'not ASCII' }
    $i1 = $t.IndexOf('node 1  House curve'); $i2 = $t.IndexOf('node 2  House edge fade'); $i3 = $t.IndexOf('node 3  House grain'); if (-not ($i1 -ge 0 -and $i2 -gt $i1 -and $i3 -gt $i2)) { throw 'the labels are not there in order' }
    foreach ($w in 'Grab Still', 'house-finish.drx', 'Support\LUT', 'Update Lists', 'luma', 'red, green and blue') { if ($t.IndexOf($w) -lt 0) { throw "no '$w'" } } }

# ----- the apply side, against the stand-in -----
if (-not $script:rbPy) { Skip 'the finish apply was not run against the stand-in: no Python on this PC' }
else {
    function Save-RfPlan([string]$name, $fin) { $p = Join-Path $script:rfBase "$name.plan.json"; [IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject ([pscustomobject]@{ finish = (ConvertTo-ClipFinishDoc $fin) }) -Depth 8)); return $p }
    function Save-RfSpec([string]$name, $spec) { $p = Join-Path $script:rfBase "$name.spec.json"; [IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject $spec -Depth 6)); return $p }
    function Invoke-RfFake([string]$name, $fin, $spec) {
        $out = Join-Path $script:rfBase "$name.calls.json"; $rep = Invoke-RfHelper @('--fake-apply', (Save-RfPlan $name $fin), (Save-RfSpec $name $spec), $out)
        return [pscustomobject]@{ Report = $rep; Calls = @((Get-Content -LiteralPath $out -Raw | ConvertFrom-Json).calls) }
    }
    $script:rfNodes = @(@('House curve', ''), @('House edge fade', ''), @('House grain', ''))
    $script:rfFin = New-RfFinish $script:rfPack $true @{ grain = $false }
    Check 'the call sequence: refresh LUTs, graph, read it is plain, apply the .drx, graph AGAIN, count, read labels, switch each labelled node, read each back' {
        $r = Invoke-RfFake 'seq' $script:rfFin @{ drxNodes = $script:rfNodes }; if (-not $r.Report.ok) { throw $r.Report.said }; Equal $r.Report.state 'applied'; Equal $r.Report.scope 'timeline'
        $seq = @($r.Calls | ForEach-Object { "$($_[0]).$($_[1])" })
        $want = 'project.RefreshLUTList timeline.GetNodeGraph timeline.GetNumNodes timeline.GetNodeLabel timeline.GetToolsInNode timeline.GetLUT timeline.ApplyGradeFromDRX timeline.GetNodeGraph timeline.GetNumNodes timeline.GetNodeLabel timeline.GetNodeLabel timeline.GetNodeLabel timeline.SetNodeEnabled timeline.GetNodeEnabled timeline.GetLUT timeline.SetLUT timeline.SetNodeEnabled timeline.GetNodeEnabled timeline.SetNodeEnabled timeline.GetNodeEnabled'
        Equal ($seq -join ' ') $want
        $ap = @($r.Calls | Where-Object { $_[1] -eq 'ApplyGradeFromDRX' }); Equal $ap.Count 1; Equal $ap[0][2][0] 'house-finish.drx'; Equal $ap[0][2][1] 0
        $en = @($r.Calls | Where-Object { $_[1] -eq 'SetNodeEnabled' } | ForEach-Object { "$($_[2][0]):$($_[2][1])" }); Equal ($en -join ' ') '1:True 2:True 3:False'
        Equal (@($r.Report.targets[0].nodes | Where-Object { $_.set }).Count) 3; Equal (Split-Path $r.Report.targets[0].lut -Leaf) 'house-film-curve.cube' }
    Check 'nothing is asked of the Graph that took the grade: after ApplyGradeFromDRX the next call is GetNodeGraph (the stand-in''s dead graph answers None, so a slip shows as a node not set)' {
        $r = Invoke-RfFake 'dead' $script:rfFin @{ drxNodes = $script:rfNodes }; $i = [array]::IndexOf(@($r.Calls | ForEach-Object { $_[1] }), 'ApplyGradeFromDRX'); Equal $r.Calls[$i + 1][1] 'GetNodeGraph'
        Equal @($r.Report.problems).Count 0 }
    Check 'SAFETY: a timeline graph that already has a grade is left alone (no .drx applied anywhere, no fall back to the clips), and the report says why' {
        $r = Invoke-RfFake 'graded' $script:rfFin @{ drxNodes = $script:rfNodes; graded = @('timeline') }; Equal $r.Report.ok $false; Equal $r.Report.state 'failed'
        Equal @($r.Calls | Where-Object { $_[1] -eq 'ApplyGradeFromDRX' -or $_[1] -eq 'SetNodeEnabled' -or $_[1] -eq 'SetLUT' }).Count 0; Equal @($r.Calls | Where-Object { $_[1] -eq 'GetItemListInTrack' }).Count 0
        if ($r.Report.said -notmatch 'the timeline was left alone: its node already has Primary Balance, and the house finish would replace that grade') { throw $r.Report.said } }
    Check 'SAFETY: on the clip-by-clip way, a picture clip that already carries a grade (a remote grade of his) is left alone and the others get the finish' {
        $r = Invoke-RfFake 'graded2' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:ApplyGradeFromDRX'); graded = @('item1'); pictureItems = 2 }
        Equal $r.Report.scope 'items'; Equal $r.Report.state 'partly'; Equal @($r.Calls | Where-Object { $_[0] -eq 'item1' -and $_[1] -eq 'ApplyGradeFromDRX' }).Count 0; Equal @($r.Calls | Where-Object { $_[0] -eq 'item2' -and $_[1] -eq 'ApplyGradeFromDRX' }).Count 1
        if (($r.Report.problems -join ' ') -notmatch 'picture clip 1 on V1 was left alone') { throw ($r.Report.problems -join ' | ') } }
    Check 'SAFETY: a graph that cannot be read is left alone, never applied over blind' {
        $r = Invoke-RfFake 'blind' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:GetNumNodes') }; Equal $r.Report.state 'failed'; Equal @($r.Calls | Where-Object { $_[1] -eq 'ApplyGradeFromDRX' }).Count 0
        if ($r.Report.said -notmatch 'could not be counted') { throw $r.Report.said } }
    Check 'the cache mode of a node is set from the pack, with the name Resolve gives it' {
        $r = Invoke-RfFake 'cache' $script:rfFin @{ drxNodes = $script:rfNodes }; $c = @($r.Calls | Where-Object { $_[1] -eq 'SetNodeCacheMode' }); Equal $c.Count 0       # the grain node is OFF here, so its cache is left alone
        $on = New-RfFinish $script:rfPack $true @{}; $r2 = Invoke-RfFake 'cache2' $on @{ drxNodes = $script:rfNodes }; $c2 = @($r2.Calls | Where-Object { $_[1] -eq 'SetNodeCacheMode' }); Equal $c2.Count 1; Equal $c2[0][2][0] 3; Equal $c2[0][2][1] 2 }
    Check 'a finish that is off applies nothing and calls nothing in Resolve' {
        $r = Invoke-RfFake 'off' (New-RfFinish $script:rfPack $false) @{ drxNodes = $script:rfNodes }; Equal $r.Report.ok $true; Equal $r.Report.state 'off'; Equal $r.Calls.Count 0 }
    Check 'an incomplete pack (no .drx) asks nothing of Resolve' {
        $r = Invoke-RfFake 'incomplete' (New-RfFinish (New-RfPack 'nodrx2' -NoDrx) $true) @{ drxNodes = $script:rfNodes }; Equal $r.Report.state 'off'; Equal $r.Calls.Count 0; if ($r.Report.said -notmatch 'not complete') { throw $r.Report.said } }
    Check 'a missing .drx is refused in words and Resolve is not asked to apply anything' {
        $f = New-RfFinish $script:rfPack $true; $f.File = (Join-Path $script:rfBase 'gone.drx'); $r = Invoke-RfFake 'nodrx' $f @{ drxNodes = $script:rfNodes }
        Equal $r.Report.ok $false; Equal $r.Report.state 'failed'; if ($r.Report.said -notmatch 'NOT applied: the finish file is not there') { throw $r.Report.said }; Equal $r.Calls.Count 0 }
    Check 'a .drx that changed since the plan was made is not applied' {
        $f = New-RfFinish $script:rfPack $true; $f.Sha1 = ('0' * 40); $r = Invoke-RfFake 'sha' $f @{ drxNodes = $script:rfNodes }; Equal $r.Report.state 'failed'; if ($r.Report.said -notmatch 'changed after the plan') { throw $r.Report.said }; Equal $r.Calls.Count 0 }
    Check 'a node label that is not in the grade is reported by name with the labels that are there; the other nodes are still set' {
        $r = Invoke-RfFake 'nolabel' $script:rfFin @{ drxNodes = @(@('House curve', ''), @('Node 2', ''), @('House grain', '')) }
        Equal $r.Report.ok $false; Equal $r.Report.state 'partly'; $pr = ($r.Report.problems -join ' | '); if ($pr -notmatch 'labelled "House edge fade"' -or $pr -notmatch '"House curve", "Node 2", "House grain"') { throw $pr }
        $n = @($r.Report.targets[0].nodes); Equal $n[1].found $false; Equal $n[0].set $true; Equal $n[2].set $true }
    Check 'a refused SetNodeEnabled is reported, not skipped, and the node is not claimed as set' {
        $r = Invoke-RfFake 'refnode' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:SetNodeEnabled') }; Equal $r.Report.ok $false; if (($r.Report.problems -join ' ') -notmatch 'refused to switch node 1 "House curve" on') { throw ($r.Report.problems -join ' | ') }
        Equal (@($r.Report.targets[0].nodes | Where-Object { $_.set }).Count) 0 }
    Check 'a switch Resolve took but will not read back is said, and not counted as set' {
        $r = Invoke-RfFake 'noread' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:GetNodeEnabled') }; Equal $r.Report.state 'partly'
        Equal (@($r.Report.targets[0].nodes | Where-Object { $_.set }).Count) 0; if (($r.Report.problems -join ' ') -notmatch 'would not say whether it is on') { throw ($r.Report.problems -join ' | ') } }
    Check 'a LUT Resolve will not take by its full path is tried by name (how Resolve names a LUT in its own folder), and a refusal of both is said' {
        $r = Invoke-RfFake 'lutno' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:SetLUT') }; Equal @($r.Calls | Where-Object { $_[1] -eq 'SetLUT' }).Count 2
        if (($r.Report.problems -join ' ') -notmatch 'has no LUT and Resolve would not take house-film-curve\.cube') { throw ($r.Report.problems -join ' | ') } }
    Check 'a timeline that refuses the .drx falls back to a grade on each picture clip, and says so' {
        $r = Invoke-RfFake 'fallback' $script:rfFin @{ drxNodes = $script:rfNodes; refuse = @('timeline:ApplyGradeFromDRX'); pictureItems = 2 }
        Equal $r.Report.scope 'items'; Equal @($r.Report.targets).Count 2; Equal $r.Report.state 'applied'; if (($r.Report.notes -join ' ') -notmatch 'refused the \.drx on the timeline' -or ($r.Report.notes -join ' ') -notmatch 'falling back') { throw ($r.Report.notes -join ' | ') }
        if ($r.Report.said -notmatch 'falling back') { throw $r.Report.said }; Equal (@($r.Calls | Where-Object { $_[0] -like 'item*' -and $_[1] -eq 'ApplyGradeFromDRX' }).Count) 2 }
    Check 'every refusal at once is a plain failure: nothing applied anywhere, in words' {
        $r = Invoke-RfFake 'allno' $script:rfFin @{ drxNodes = $script:rfNodes; refuseAll = @('ApplyGradeFromDRX') }; Equal $r.Report.ok $false; Equal $r.Report.state 'failed'; if ($r.Report.said -notmatch 'NOT applied') { throw $r.Report.said } }
    Check 'a build against the stand-in Resolve (resolve_import.py) applies the finish to the timeline it has just made, and the answer carries the report' {
        $b = $script:rfBase; if (-not $script:rbHave) { return $true }
        $c = New-RbClip 'buildfin' 1920 1080; [void](Set-ClipFinishOption $c.MetaFile $c.Clip $true @{ grain = $false }); $script:ClipFinishDirOverride = $script:rfPack
        $p = Get-ClipTimelinePlan $c.MetaFile $c.Clip; if (-not $p.Ok) { throw $p.Why }; Equal $p.Finish.State 'on'; Equal $p.Finish.Name 'House finish'; Equal (@($p.Tracks | Where-Object { $_.Role -eq 'finish' })[0].Name) 'House finish'
        $d = Join-Path $b 'buildfin.plan.json'; [IO.File]::WriteAllText($d, (ConvertTo-Json -InputObject (ConvertTo-ClipPlanDoc $p '' '') -Depth 10)); $o = Join-Path $b 'buildfin.calls.json'
        $st = Join-Path $b 'buildfin.state.json'; [IO.File]::WriteAllText($st, (ConvertTo-Json -InputObject ([ordered]@{ current = $null; projects = @(); timelines = @(); finishSpec = @{ drxNodes = $script:rfNodes } }) -Depth 6))
        $a = & $script:rbPy (Join-Path (Join-Path $root 'helpers') 'resolve_import.py') --fake-build $d $o $st 2>&1 | Where-Object { "$_" -match '^\s*\{' } | Select-Object -Last 1 | ConvertFrom-Json
        if (-not $a.ok) { throw "the build was refused: $($a.why)" }; if (-not $a.finish) { throw 'no finish report in the answer' }; Equal $a.finish.state 'applied'; Equal $a.finish.scope 'timeline'
        $calls = @((Get-Content -LiteralPath $o -Raw | ConvertFrom-Json).calls); $i = [array]::IndexOf(@($calls | ForEach-Object { $_[1] }), 'CreateEmptyTimeline'); $j = [array]::IndexOf(@($calls | ForEach-Object { $_[1] }), 'ApplyGradeFromDRX')
        if (-not ($i -ge 0 -and $j -gt $i)) { throw "the grade was not applied after the timeline was made ($i, $j)" }
        $mk = @($calls | Where-Object { $_[1] -eq 'AddMarker' -and $_[2][1] -eq 'Purple' }); Equal $mk.Count 1; if ($mk[0][2][3] -notmatch '^the house finish \(applied, from house-finish\.drx\)') { throw $mk[0][2][3] } }
    Check 'a build whose finish goes wrong in Resolve is still a built timeline: the finish says failed, the build says ok' {
        $b = $script:rfBase; if (-not $script:rbHave) { return $true }
        $c = New-RbClip 'buildbad' 1920 1080; $script:ClipFinishDirOverride = $script:rfPack; $p = Get-ClipTimelinePlan $c.MetaFile $c.Clip; if (-not $p.Ok) { throw $p.Why }; Equal $p.Finish.State 'on'
        $d = Join-Path $b 'buildbad.plan.json'; [IO.File]::WriteAllText($d, (ConvertTo-Json -InputObject (ConvertTo-ClipPlanDoc $p '' '') -Depth 10)); $o = Join-Path $b 'buildbad.calls.json'
        $st = Join-Path $b 'buildbad.state.json'; [IO.File]::WriteAllText($st, (ConvertTo-Json -InputObject ([ordered]@{ current = $null; projects = @(); timelines = @(); finishSpec = @{ drxNodes = $script:rfNodes; refuseAll = @('ApplyGradeFromDRX') } }) -Depth 6))
        $a = & $script:rbPy (Join-Path (Join-Path $root 'helpers') 'resolve_import.py') --fake-build $d $o $st 2>&1 | Where-Object { "$_" -match '^\s*\{' } | Select-Object -Last 1 | ConvertFrom-Json
        Equal $a.ok $true; Equal $a.finish.state 'failed'; if ($a.finish.said -notmatch 'NOT applied') { throw $a.finish.said } }
}

# ----- the build's own answer and the record -----
if (-not $script:rbHave) { Skip 'the finish was not written to a made-up clip''s record: ffmpeg is not on this PC' }
else {
    Check 'the Resolve script way: a build that worked says so, with or without a finish (the finish never turns it into "not built")' {
        function Get-ResolveInfo { return [pscustomobject]@{ Running = $true; Python = '' } }
        function Invoke-ClipResolveHelper { return [pscustomobject]@{ ok = $true; project = 'p'; timeline = 'made v1'; finish = $null } }
        $script:ClipFinishDirOverride = (Join-Path $script:rfBase 'none'); $c = New-RbClip 'via1' 1920 1080; $res = New-ClipTimelineBuild $c.MetaFile $c.Clip -Via script
        Equal $res.Imported $true; if ($res.Said -notmatch '^It is in Resolve' -or $res.Said -match 'not built') { throw $res.Said }
        $script:ClipFinishDirOverride = $script:rfPack; $c2 = New-RbClip 'via2' 1920 1080; [void](Set-ClipFinishOption $c2.MetaFile $c2.Clip $false); $res2 = New-ClipTimelineBuild $c2.MetaFile $c2.Clip -Via script
        if ($res2.Said -notmatch '^It is in Resolve' -or $res2.Said -match 'not built') { throw $res2.Said }; if (@((Get-ClipEntry $c2.MetaFile $c2.Clip).record.timelines)[0].PSObject.Properties['finish']) { throw 'a finish was recorded for a clip that has it off' }
        $c3 = New-RbClip 'via3' 1920 1080; $res3 = New-ClipTimelineBuild $c3.MetaFile $c3.Clip -Via script; if ($res3.Said -notmatch '^It is in Resolve' -or $res3.Said -notmatch 'House finish: Resolve gave no word on it') { throw $res3.Said }
        $x = @((Get-ClipEntry $c3.MetaFile $c3.Clip).record.timelines)[0].finish; Equal $x.state 'failed'; Equal $x.places 0; if (($x.problems -join ' ') -notmatch 'gave no word') { throw ($x.problems -join ' | ') } }
    Check 'the record keeps what was applied: file, its hash, the nodes with on and off, the scope, the places and when' {
        $c = New-RbClip 'rec' 1920 1080; $script:ClipFinishDirOverride = $script:rfPack; [void](Set-ClipFinishOption $c.MetaFile $c.Clip $true @{ grain = $false })
        $en = Get-ClipEntry $c.MetaFile $c.Clip; Equal $en.record.options.finish.on $true; Equal $en.record.options.finish.nodes.grain $false
        $res = New-ClipTimelineBuild $c.MetaFile $c.Clip; if (-not $res.Ok) { throw $res.Why }; $f = $res.Plan.Finish
        $rep = [pscustomobject]@{ ok = $true; state = 'applied'; scope = 'timeline'; said = 'the house finish was applied'; problems = @(); notes = @(); targets = @([pscustomobject]@{ applied = $true; nodes = @([pscustomobject]@{ label = 'House curve'; set = $true }, [pscustomobject]@{ label = 'House edge fade'; set = $true }, [pscustomobject]@{ label = 'House grain'; set = $true }) }) }
        [void](Set-ClipRecordTimelineFinish $c.MetaFile $c.Clip $res.Plan.Timeline $f $rep)
        $t = @((Get-ClipEntry $c.MetaFile $c.Clip).record.timelines)[0]; $x = $t.finish; Equal $x.state 'applied'; Equal $x.file 'house-finish.drx'; Equal $x.sha1 $f.Sha1; Equal $x.scope 'timeline'; Equal $x.places 1; if ($x.when -notmatch '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$') { throw "when: $($x.when)" }
        Equal (($x.nodes | ForEach-Object { "$($_.label)=$($_.on)/$($_.set)" }) -join ' | ') 'House curve=True/True | House edge fade=True/True | House grain=False/True'; Equal @($x.problems).Count 0 }
    Check 'on the clip-by-clip way a node is "set" on the record only when every clip that took the grade confirmed it' {
        $c = New-RbClip 'rec3' 1920 1080; $script:ClipFinishDirOverride = $script:rfPack; $res = New-ClipTimelineBuild $c.MetaFile $c.Clip; if (-not $res.Ok) { throw $res.Why }
        $t1 = [pscustomobject]@{ applied = $true; nodes = @([pscustomobject]@{ label = 'House curve'; set = $true }, [pscustomobject]@{ label = 'House edge fade'; set = $true }, [pscustomobject]@{ label = 'House grain'; set = $true }) }
        $t2 = [pscustomobject]@{ applied = $true; nodes = @([pscustomobject]@{ label = 'House curve'; set = $true }, [pscustomobject]@{ label = 'House edge fade'; set = $false }, [pscustomobject]@{ label = 'House grain'; set = $true }) }
        $t3 = [pscustomobject]@{ applied = $false; nodes = @() }
        [void](Set-ClipRecordTimelineFinish $c.MetaFile $c.Clip $res.Plan.Timeline $res.Plan.Finish ([pscustomobject]@{ ok = $false; state = 'partly'; scope = 'items'; said = 'x'; problems = @('p'); notes = @(); targets = @($t1, $t2, $t3) }))
        $x = @((Get-ClipEntry $c.MetaFile $c.Clip).record.timelines)[0].finish; Equal $x.state 'partly'; Equal $x.places 2; Equal (($x.nodes | ForEach-Object { "$($_.label)=$($_.set)" }) -join ' | ') 'House curve=True | House edge fade=False | House grain=True' }
    Check 'a refused finish is recorded as failed with its words, never as applied; a timeline not on record is refused in words' {
        $c = New-RbClip 'rec2' 1920 1080; $script:ClipFinishDirOverride = $script:rfPack; [void](Set-ClipFinishOption $c.MetaFile $c.Clip $true @{})
        $res = New-ClipTimelineBuild $c.MetaFile $c.Clip; if (-not $res.Ok) { throw $res.Why }
        [void](Set-ClipRecordTimelineFinish $c.MetaFile $c.Clip $res.Plan.Timeline $res.Plan.Finish ([pscustomobject]@{ ok = $false; state = 'failed'; scope = ''; said = 'the house finish was NOT applied: Resolve refused'; problems = @('Resolve refused the .drx on the timeline'); notes = @(); targets = @() }))
        $x = @((Get-ClipEntry $c.MetaFile $c.Clip).record.timelines)[0].finish; Equal $x.state 'failed'; Equal @($x.problems).Count 1; Equal (@($x.nodes | Where-Object { $_.set }).Count) 0
        [void](Set-ClipRecordTimelineFinish $c.MetaFile $c.Clip $res.Plan.Timeline $res.Plan.Finish ([pscustomobject]@{ state = 'applied'; targets = @() })); Equal (@((Get-ClipEntry $c.MetaFile $c.Clip).record.timelines)[0].finish.state) 'failed'
        $threw = $false; try { [void](Set-ClipRecordTimelineFinish $c.MetaFile $c.Clip 'no such timeline' $res.Plan.Finish $null) } catch { $threw = ($_.Exception.Message -match 'is on record') }; if (-not $threw) { throw 'a finish was written against a timeline that is not on record' } }
    Check 'a clip''s own setting can be taken away again (-Default), so the global switch decides' {
        $c = New-RbClip 'opt' 1920 1080; [void](Set-ClipFinishOption $c.MetaFile $c.Clip $false); Equal (Get-ClipEntry $c.MetaFile $c.Clip).record.options.finish.on $false
        [void](Set-ClipFinishOption $c.MetaFile $c.Clip $false -Default); if ((Get-ClipEntry $c.MetaFile $c.Clip).record.options.PSObject.Properties['finish']) { throw 'still there' }
        $script:ClipFinishDirOverride = $script:rfPack; Equal (Get-ClipFinishPlan (Get-ClipEntry $c.MetaFile $c.Clip) 'V4').State 'on' }
    Check 'the plan document carries the finish for the Resolve helper: file, hash, scope, and each node''s label and on/off' {
        $c = New-RbClip 'doc' 1920 1080; $script:ClipFinishDirOverride = $script:rfPack; [void](Set-ClipFinishOption $c.MetaFile $c.Clip $true @{ edge = $false })
        $p = Get-ClipTimelinePlan $c.MetaFile $c.Clip; $d = ConvertTo-ClipPlanDoc $p '' ''; Equal $d.finish.on $true; Equal $d.finish.drxSha1 $p.Finish.Sha1; Equal (($d.finish.nodes | ForEach-Object { "$($_.label)=$($_.on)" }) -join ' | ') 'House curve=True | House edge fade=False | House grain=True' }
}
Check 'nothing here starts, opens or drives Resolve, nothing resets a grade, and there is no way to apply the finish to a timeline that was already there' {
    foreach ($f in 'Resolve-Finish.ps1', 'helpers/resolve_finish.py', 'helpers/house_curve.py') { $t = [IO.File]::ReadAllText((Join-Path $root $f)); if ($t -match 'Start-Process|launch_resolve|Resolve\.exe|subprocess|os\.system') { throw "$f starts a program" } }
    $t = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'helpers') 'resolve_finish.py')); if ($t -match 'scriptapp|open_resolve|import resolve_import') { throw 'resolve_finish.py asks for Resolve itself' }
    if ($t -match '"--apply"') { throw 'resolve_finish.py can still be pointed at any timeline by name' }
    foreach ($bad in 'ResetAllGrades', 'DeleteEffects', 'DeleteStills', 'DeleteTrack', 'SaveProject', 'CloseProject', 'SetCurrentTimeline') { if ($t -match $bad) { throw "the finish helper calls $bad" } } }
$script:ClipFinishDirOverride = ''; $script:SettingsFile = $script:rfSettingsKeep
Remove-Item (Join-Path (Get-ClipTempDir) 'clipstudio-r4-tests') -Recurse -Force -ErrorAction SilentlyContinue
