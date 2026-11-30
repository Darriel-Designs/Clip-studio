# "Post it anyway" (Set-PostedAnyway, Post-Rule.ps1) must never blank the record of which clip a saved file came from when
# that clip's folder cannot be read (the recordings are on another machine, or were moved): it refuses in plain words and
# leaves posted-from.json exactly as it was. Every case that worked before must give the same answer: the normal cases are
# also run against the rule file as it was before (set CLIP_POSTRULE_BASELINE to that file; without it that part says so).
# Runs on its own, or from Tests\Run-Tests.ps1:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Post-Rule-Anyway-Tests.ps1      (or the same with pwsh)
# Everything is made up in a scratch folder (CLIP_A9_SCRATCH if set, else the temp folder). Nothing posts, nothing leaves the PC.
# ASCII-only source.
$paAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($paAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name : $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    . (Join-Path $root 'Common.ps1')
}
. (Join-Path $root 'Stages.ps1')
Write-Output "Post it anyway never blanks where a file came from (PowerShell $($PSVersionTable.PSVersion)):"

$paBase = $(if ($env:CLIP_A9_SCRATCH) { $env:CLIP_A9_SCRATCH } else { [IO.Path]::GetTempPath() })
$paTmp = Join-Path $paBase ('post-rule-anyway-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $paTmp)
$paN = 0
function New-PaWorld {
    $script:paN++; $w = Join-Path $paTmp "w$($script:paN)"; $rec = Join-Path $w 'Highlights\2031-02-03 04-05-06'; $posted = Join-Path $w 'Highlights\Posted'
    [void](New-Item -ItemType Directory -Force $rec, $posted)
    $ck = [pscustomobject]@{ result = 'needs a look'; checked = '2031-01-02T04:00:00'; said = ''; reasons = @('No face was found on the first frame.'); checks = @([pscustomobject]@{ id = 'first-frame'; name = 'First frame'; result = 'fail'; value = 'x'; said = 'x'; frame = '' }) }
    $clip = [pscustomobject]@{ clip = 'P highlight 02 at 0-02-00'; title = 'It failed'; check_hook = $ck }
    [IO.File]::WriteAllText((Join-Path $rec 'clips.json'), (ConvertTo-Json @($clip) -Depth 9))
    return [pscustomobject]@{ Dir = $rec; Meta = (Join-Path $rec 'clips.json'); Posted = $posted; Clip = [string]$clip.clip }
}
function Add-PaEntry($w, [string]$name, $entry) {
    $f = Join-Path $w.Posted $name; [IO.File]::WriteAllText($f, 'the saved file')
    $map = Read-PostedMap $w.Posted; $map[$name] = [pscustomobject][ordered]@{ dir = $entry.dir; clip = $entry.clip; layout = $entry.layout; saved = '2031-01-02T05:00:00'; checked = $entry.checked }
    Save-PostedMap $w.Posted $map; return $f
}
function Get-PaMapText($w) { $f = Join-Path $w.Posted 'posted-from.json'; if ([IO.File]::Exists($f)) { return [IO.File]::ReadAllText($f) } else { return '' } }
# What a case answered, with the clock-made values taken out, so two runs can be compared.
function Get-PaSummary($w, $g, [string]$name) {
    $e = (Read-PostedMap $w.Posted)[$name]; $m = Read-StageMeta $w.Meta $w.Clip
    $hist = @(); if ($m -and $m.PSObject.Properties['history']) { $hist = @(Get-StageList2 $m.history | ForEach-Object { "$($_.stage)|$($_.who)|$($_.what)" }) }
    $anyway = ''; if ($e -and $e.PSObject.Properties['anyway'] -and $e.anyway) { $anyway = "$($e.anyway.by)|$($e.anyway.why)" }
    $pa = ''; if ($m -and $m.PSObject.Properties['postAnyway_hook']) { $pa = "$($m.postAnyway_hook.by)|$($m.postAnyway_hook.kind)|$($m.postAnyway_hook.check)" }
    $ent = ''; if ($e) { $ent = "dir=$(([regex]::Replace(([string]$e.dir).Replace($paTmp, '<T>'), '\\w\d+\\', '\<W>\')))|clip=$($e.clip)|layout=$($e.layout)|checked=$($e.checked)" }
    return ("Ok=$($g.Ok);Anyway=$($g.Anyway);Kind=$($g.Kind);Line=$($g.Line);Why=$($g.Why.Replace($paTmp, '<T>'))`n$ent`nanyway=$anyway`npostAnyway=$pa`nhist=$($hist -join ' // ')")
}
# The cases that worked before. Each runs on a fresh made-up world and returns its summary.
function Invoke-PaNormalCases {
    $out = [ordered]@{}
    # 1. a saved copy of a clip whose folder is here: your yes goes into the clip's history and the record keeps where it came from
    $w = New-PaWorld; $f = Add-PaEntry $w 'It failed (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $g = Set-PostedAnyway $f; $out.known = Get-PaSummary $w $g 'It failed (Hook cut).mp4'
    # 2. a file nothing is on record for: your yes is kept beside the file
    $w = New-PaWorld; $f = Join-Path $w.Posted 'Saved long ago (Hook cut).mp4'; [IO.File]::WriteAllText($f, 'old')
    $g = Set-PostedAnyway $f; $out.none = Get-PaSummary $w $g 'Saved long ago (Hook cut).mp4'
    # 3. an entry that already has no clip (saved before the app kept that)
    $w = New-PaWorld; $f = Add-PaEntry $w 'Old one (Hook cut).mp4' ([pscustomobject]@{ dir = ''; clip = ''; layout = ''; checked = '' })
    $g = Set-PostedAnyway $f; $out.blank = Get-PaSummary $w $g 'Old one (Hook cut).mp4'
    # 4. a clip that already passes: nothing is written
    $w = New-PaWorld; $m = Read-StageMeta $w.Meta $w.Clip; $m.check_hook.result = 'passed'; Update-ClipMeta $w.Meta $w.Clip @{ check_hook = $m.check_hook } -OnlyIfExists
    $f = Add-PaEntry $w 'It passed (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $before = Get-PaMapText $w; $g = Set-PostedAnyway $f; $out.passes = (Get-PaSummary $w $g 'It passed (Hook cut).mp4') + "`nmapChanged=$($before -cne (Get-PaMapText $w))"
    return $out
}

$paNew = Invoke-PaNormalCases
Check 'the normal case: a saved copy of a clip whose folder is here is passed on your say, in the clip history, and the record keeps where it came from' {
    $s = $paNew.known; if ($s -notmatch '^Ok=True;Anyway=True;') { throw $s }
    if ($s -notmatch 'dir=<T>\\<W>\\Highlights\\2031-02-03 04-05-06\|clip=P highlight 02 at 0-02-00\|layout=hook\|checked=2031-01-02T04:00:00') { throw "the record changed: $s" }
    if ($s -notmatch 'anyway=you\|') { throw 'your yes is not on the entry' }
    if ($s -notmatch 'postAnyway=you\|failed\|2031-01-02T04:00:00') { throw 'your yes is not on the clip' }
    if ($s -notmatch 'hist=.*post\|you\|Passed for posting anyway') { throw 'your yes is not in the history' } }
Check 'a file nothing is on record for: your yes is kept beside it, as before' {
    $s = $paNew.none; if ($s -notmatch '^Ok=True;Anyway=True;Kind=not checked;Line=You passed it anyway \(not checked\)') { throw $s }
    if ($s -notmatch 'dir=\|clip=\|layout=\|checked=') { throw $s }; if ($s -notmatch 'anyway=you\|') { throw $s } }
Check 'an entry that already has no clip: your yes is kept beside it, as before' {
    $s = $paNew.blank; if ($s -notmatch '^Ok=True;Anyway=True;') { throw $s }; if ($s -notmatch 'anyway=you\|') { throw $s } }
Check 'a clip that already passes: nothing is changed' {
    $s = $paNew.passes; if ($s -notmatch '^Ok=True;Anyway=False;') { throw $s }; if ($s -notmatch 'mapChanged=False') { throw $s }; if ($s -match 'anyway=you') { throw $s } }

$paBaseFile = $env:CLIP_POSTRULE_BASELINE
if ($paBaseFile -and [IO.File]::Exists($paBaseFile)) {
    Check 'the same four cases give the same answer, line for line, as the rule file before this change' {
        . $paBaseFile; $old = Invoke-PaNormalCases; . (Join-Path $root 'Post-Rule.ps1')
        foreach ($k in $paNew.Keys) { if ($old[$k] -cne $paNew[$k]) { throw "'$k' differs:`nBEFORE: $($old[$k])`nNOW:    $($paNew[$k])" } } }
} else { Write-Output '  NOTE  CLIP_POSTRULE_BASELINE is not set: the before-and-after comparison was not run (the four checks above hold the expected answers).' }

function Test-PaRefused($w, [string]$name, $f) {
    $before = Get-PaMapText $w; $metaBefore = [IO.File]::ReadAllText($w.Meta)
    $g = Set-PostedAnyway $f
    Equal $g.Ok 'False'; Equal $g.Anyway 'False'
    if ($g.Why -notmatch '^Your yes was not recorded\.') { throw "not in plain words: $($g.Why)" }
    if ($g.Why -notmatch [regex]::Escape($w.Clip)) { throw 'it does not name the clip' }
    Equal (Get-PaMapText $w) $before     # posted-from.json is untouched, byte for byte
    Equal ([IO.File]::ReadAllText($w.Meta)) $metaBefore
    $e = (Read-PostedMap $w.Posted)[$name]; Equal $e.clip $w.Clip; Equal $e.layout 'hook'
    $again = Get-PostedGate $f; Equal $again.Ok 'False'    # still refused afterwards
    return $g
}
Check 'the fault: the clip is on record but its folder is gone: your yes is refused in plain words and the record is left as it was' {
    $w = New-PaWorld; $gone = Join-Path $paTmp 'a-folder-that-is-not-here'
    $f = Add-PaEntry $w 'Moved (Hook cut).mp4' ([pscustomobject]@{ dir = $gone; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $g = Test-PaRefused $w 'Moved (Hook cut).mp4' $f
    if ($g.Why -notmatch [regex]::Escape($gone)) { throw 'it does not name the folder' }; if ($g.Line -notmatch '^Not recorded') { throw $g.Line }
    $e = (Read-PostedMap $w.Posted)['Moved (Hook cut).mp4']; Equal $e.dir $gone; if ($e.PSObject.Properties['anyway']) { throw 'a yes was written all the same' } }
Check 'the folder is there but the clip is not in its clips.json: refused the same way, record untouched' {
    $w = New-PaWorld; $f = Add-PaEntry $w 'Other (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = 'Some other clip at 0-09-00'; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $before = Get-PaMapText $w; $g = Set-PostedAnyway $f; Equal $g.Ok 'False'; if ($g.Why -notmatch '^Your yes was not recorded\.') { throw $g.Why }; Equal (Get-PaMapText $w) $before }
Check 'the refusal is not stuck: the folder comes back and the same yes then goes through, with the record intact' {
    $w = New-PaWorld; $away = Join-Path $paTmp 'where-it-was-moved'
    $f = Add-PaEntry $w 'Back (Hook cut).mp4' ([pscustomobject]@{ dir = $away; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $g = Set-PostedAnyway $f; Equal $g.Ok 'False'
    Move-Item -LiteralPath $w.Dir -Destination $away
    $g = Set-PostedAnyway $f; Equal $g.Ok 'True'; Equal $g.Anyway 'True'
    $e = (Read-PostedMap $w.Posted)['Back (Hook cut).mp4']; Equal $e.clip $w.Clip; Equal $e.dir $away; Equal $e.layout 'hook' }
Check 'a file with nothing on record is still refused by the rule with the same wording' {
    $w = New-PaWorld; $f = Join-Path $w.Posted 'x.mp4'; [IO.File]::WriteAllText($f, 'x'); $g = Get-PostedGate $f; if ($g.Why -notmatch 'not on record which clip') { throw $g.Why } }

# M29: what the Post page shows after "Post it anyway" (Set-PostAnyway's Said, shown as it is) and the gate line under the clip.
# The folder-gone sentence is AMBER's ruling (11-30); the clip-not-in-its-list sentence is in the same shape.
. (Join-Path $root 'Post-Queue-Model.ps1')
$paGoneSaid = 'Not recorded. This clip''s folder cannot be found on this computer.'
$paGoneLine = 'Not checked: this clip''s folder cannot be found on this computer'
Check 'M29 the fault: Post it anyway for a clip whose folder is gone says exactly the ruled sentence, and records nothing' {
    $w = New-PaWorld; $gone = Join-Path $paTmp 'a-folder-that-is-gone'
    $f = Add-PaEntry $w 'Gone (Hook cut).mp4' ([pscustomobject]@{ dir = $gone; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $before = Get-PaMapText $w; $a = Set-PostAnyway ([pscustomobject]@{ Path = $f; Name = 'Gone (Hook cut).mp4' })
    Equal $a.Ok 'False'; Equal $a.Said $paGoneSaid; Equal (Get-PaMapText $w) $before }
Check 'M29 the gate line for a clip on record whose folder is gone says so, never "Nothing is on record"; posting it is refused with that line' {
    $w = New-PaWorld; $gone = Join-Path $paTmp 'another-folder-that-is-gone'
    $f = Add-PaEntry $w 'Gone2 (Hook cut).mp4' ([pscustomobject]@{ dir = $gone; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    $g = Get-PostedGate $f; Equal $g.Ok 'False'; Equal $g.Kind 'not checked'; Equal $g.Line $paGoneLine
    if ($g.Why -match 'Nothing is on record') { throw $g.Why }; if ($g.Why -notmatch [regex]::Escape($w.Clip)) { throw "it does not name the clip: $($g.Why)" }
    Equal (Get-PostRefusal ([pscustomobject]@{ Path = $f })) "Not posted. $paGoneLine. Post it anyway is under More." }
Check 'M29 the folder is there but the clip is not in its clips.json: its own sentence, in the same shape (Said and gate line)' {
    $w = New-PaWorld; $f = Add-PaEntry $w 'Other2 (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = 'Some other clip at 0-09-00'; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    Equal (Get-PostedGate $f).Line 'Not checked: this clip is not in its recording''s list on this computer'
    $a = Set-PostAnyway ([pscustomobject]@{ Path = $f; Name = 'Other2 (Hook cut).mp4' }); Equal $a.Ok 'False'; Equal $a.Said 'Not recorded. This clip is not in its recording''s list on this computer.' }
Check 'M29 the other cases'' words did not change: a yes recorded (folder here, nothing on record, a blank entry, already passes) says what it said before; their gate lines are as before' {
    $w = New-PaWorld; $f = Add-PaEntry $w 'K (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    Equal (Get-PostedGate $f).Line 'Failed its check: passed 0 of 1'
    $a = Set-PostAnyway ([pscustomobject]@{ Path = $f }); Equal $a.Ok 'True'; Equal $a.Said 'Recorded as your call. Nothing is posted yet.'
    $w = New-PaWorld; $f = Join-Path $w.Posted 'N (Hook cut).mp4'; [IO.File]::WriteAllText($f, 'n')
    $g = Get-PostedGate $f; Equal $g.Line 'Not checked: where it came from is not on record'; if ($g.Why -notmatch '^It is not on record which clip this file came from') { throw $g.Why }
    $a = Set-PostAnyway ([pscustomobject]@{ Path = $f }); Equal $a.Ok 'True'; Equal $a.Said 'Recorded as your call. Nothing is posted yet.'
    $w = New-PaWorld; $f = Add-PaEntry $w 'B (Hook cut).mp4' ([pscustomobject]@{ dir = ''; clip = ''; layout = ''; checked = '' })
    Equal (Get-PostedGate $f).Line 'Not checked: where it came from is not on record'
    $a = Set-PostAnyway ([pscustomobject]@{ Path = $f }); Equal $a.Ok 'True'; Equal $a.Said 'Recorded as your call. Nothing is posted yet.'
    $w = New-PaWorld; $m = Read-StageMeta $w.Meta $w.Clip; $m.check_hook.result = 'passed'; Update-ClipMeta $w.Meta $w.Clip @{ check_hook = $m.check_hook } -OnlyIfExists
    $f = Add-PaEntry $w 'P (Hook cut).mp4' ([pscustomobject]@{ dir = $w.Dir; clip = $w.Clip; layout = 'hook'; checked = '2031-01-02T04:00:00' })
    Equal (Get-PostedGate $f).Line 'Passed 0 of 1 checks'      # the made-up check says passed while its one item says fail: the line counts the items
    $a = Set-PostAnyway ([pscustomobject]@{ Path = $f }); Equal $a.Ok 'True'; Equal $a.Said 'Recorded as your call. Nothing is posted yet.'
    Equal (Get-ClipPostGate $null 'hook').Why 'Nothing is on record for this clip, so it is not known whether it was checked.' }

# Two different clips given one title must never replace each other's saved video (the title becomes the file name).
function New-PaTwoClips {
    $script:paN++; $w = Join-Path $paTmp "w$($script:paN)"; $rec = Join-Path $w 'Highlights\2031-02-03 04-05-06'; $posted = Join-Path $w 'Highlights\Posted'
    [void](New-Item -ItemType Directory -Force (Join-Path $rec 'Formatted'), $posted)
    $mk = { param($n) [pscustomobject]@{ clip = $n; title = $n; check_hook = [pscustomobject]@{ result = 'passed'; checked = '2031-01-02T04:00:00'; said = ''; reasons = @(); checks = @([pscustomobject]@{ id = 'a'; name = 'A'; result = 'pass'; value = 'x'; said = 'x'; frame = '' }) } } }
    $a = 'A highlight 01 at 0-01-00'; $b = 'B highlight 02 at 0-02-00'
    [IO.File]::WriteAllText((Join-Path $rec 'clips.json'), (ConvertTo-Json @((& $mk $a), (& $mk $b)) -Depth 9))
    foreach ($n in $a, $b) { [IO.File]::WriteAllText((Join-Path $rec "Formatted\$n.mp4"), "video of $n") }
    return [pscustomobject]@{ Rec = $rec; Meta = (Join-Path $rec 'clips.json'); Posted = $posted; A = $a; B = $b; FA = (Join-Path $rec "Formatted\$a.mp4"); FB = (Join-Path $rec "Formatted\$b.mp4") }
}
Check 'two different clips under one title: two files, two correct records, the second clip is not lost and the first is not replaced' {
    $w = New-PaTwoClips; $t = 'Same title (Hook cut).mp4'
    $r1 = Save-ClipToPost $w.FA $w.Posted $t $w.Meta $w.A 'hook'; Equal $r1.Ok 'True'; Equal $r1.Name $t
    $r2 = Save-ClipToPost $w.FB $w.Posted $t $w.Meta $w.B 'hook'; Equal $r2.Ok 'True'; Equal $r2.Name 'Same title (Hook cut) (2).mp4'
    Equal ([IO.File]::ReadAllText((Join-Path $w.Posted $t))) "video of $($w.A)"
    Equal ([IO.File]::ReadAllText((Join-Path $w.Posted $r2.Name))) "video of $($w.B)"
    $map = Read-PostedMap $w.Posted; Equal $map.Count 2; Equal $map[$t].clip $w.A; Equal $map[$r2.Name].clip $w.B
    $r3 = Save-ClipToPost $w.FB $w.Posted $t $w.Meta $w.B 'hook'; Equal $r3.Name 'Same title (Hook cut) (2).mp4'     # a third save of B finds its own (2), not a (3)
    $c = New-Object Collections.ArrayList; Equal @(Get-ChildItem -LiteralPath $w.Posted -Filter *.mp4).Count 2
    $g = Get-PostedGate (Join-Path $w.Posted $r2.Name); Equal $g.Ok 'True'; Equal $g.Source.clip $w.B }
Check 'a third different clip under the same title takes the next free name' {
    $w = New-PaTwoClips; $t = 'T.mp4'; $m = Read-StageJson $w.Meta; $x = ($m | Select-Object -First 1 | ConvertTo-Json -Depth 9 | ConvertFrom-Json); $x.clip = 'C highlight 03 at 0-03-00'
    [IO.File]::WriteAllText($w.Meta, (ConvertTo-Json @($m[0], $m[1], $x) -Depth 9)); $fc = Join-Path $w.Rec 'Formatted\C.mp4'; [IO.File]::WriteAllText($fc, 'video of C')
    [void](Save-ClipToPost $w.FA $w.Posted $t $w.Meta $w.A 'hook'); [void](Save-ClipToPost $w.FB $w.Posted $t $w.Meta $w.B 'hook')
    $r = Save-ClipToPost $fc $w.Posted $t $w.Meta $x.clip 'hook'; Equal $r.Name 'T (3).mp4'; Equal @(Get-ChildItem -LiteralPath $w.Posted -Filter *.mp4).Count 3 }
Check 'the same clip saved twice under its own name: one file, one record, the newer video in it (as before)' {
    $w = New-PaTwoClips; $t = 'Once (Hook cut).mp4'
    $r1 = Save-ClipToPost $w.FA $w.Posted $t $w.Meta $w.A 'hook'; [IO.File]::WriteAllText($w.FA, 'the clip made again')
    $r2 = Save-ClipToPost $w.FA $w.Posted $t $w.Meta $w.A 'hook'; Equal $r2.Name $t; Equal @(Get-ChildItem -LiteralPath $w.Posted -Filter *.mp4).Count 1
    Equal ([IO.File]::ReadAllText((Join-Path $w.Posted $t))) 'the clip made again'; Equal (Read-PostedMap $w.Posted).Count 1 }
Check 'a name nothing is saved under yet is used as it is, and Name says so' {
    $w = New-PaTwoClips; $r = Save-ClipToPost $w.FA $w.Posted 'Fresh.mp4' $w.Meta $w.A 'hook'; Equal $r.Name 'Fresh.mp4'; Equal (Read-PostedMap $w.Posted)['Fresh.mp4'].clip $w.A }

try { [IO.Directory]::Delete($paTmp, $true) } catch { Write-Output "  NOTE  scratch folder not removed: $paTmp" }
if ($paAlone) { Write-Output "$script:pass passed, $script:fail failed"; if ($script:fail) { exit 1 } }
