# The Library's model (Library-Model.ps1) and the chat's (Chat-Model.ps1), checked against the WPF screens they were moved from: Clip-Library.ps1's Read-Meta,
# Get-SavedName and Get-Made and Library-Page.ps1's ConvertTo-CleanNumber are taken out of those files by the PowerShell parser and run beside the model on the same
# COPY of the fresh test recordings (their notes and finished clips, in a temp folder; never the recordings themselves). No window is opened, nothing is sent to the
# bin and no file window is shown: the move to the bin and Show file run through stand-ins. No AI is called. Runs alone or inside Tests\Run-Tests.ps1.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Library-Model-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$lmAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($lmAlone -and $PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { $env:CLIP_TESTS_NO_REAL_TOOLS = '1' }      # JOIN 3: run alone on a real Mac, the real-tools guard is on (Platform.ps1 Test-ClipNoRealTools), as Tests\Run-Tests.ps1 turns it on there
if ($lmAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Library's model and the chat's (PowerShell $($PSVersionTable.PSVersion)):"
$script:lmNotes = New-Object Collections.ArrayList
function Test-LmSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }

$lmSrc = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$lmTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-libmodel-tests-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $lmTmp)
$lmRecsWas = $env:CLIPSTUDIO_RECORDINGS; $lmSeenWas = $script:SeenFile; $lmSetWas = $script:SettingsFile

if (-not (Get-Command Update-ClipMeta -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }
. (Join-Path $root 'Library-Model.ps1'); . (Join-Path $root 'Chat-Model.ps1')

Check 'the two model files are ASCII only, load with no window, and make no Windows-only call of their own (no WPF, Recycle Bin, Explorer, Start-Process, registry, mutex)' {
    foreach ($n in 'Library-Model.ps1', 'Chat-Model.ps1', 'Resolve-Worker.ps1') {
        $x = [IO.File]::ReadAllText((Join-Path $root $n)); foreach ($b in [IO.File]::ReadAllBytes((Join-Path $root $n))) { if ($b -gt 127) { throw "$n has a byte over 127" } }
        foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'WindowStyle', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'VisualBasic', 'explorer.exe', '$env:APPDATA', '$env:LOCALAPPDATA', '$env:WINDIR', 'Add-Type') { if ($x.Contains($bad)) { throw "$n uses $bad" } }
    }
}

# ---------- the WPF screens' own functions, taken out of their files ----------
function Get-LmWpfFunctions([string]$File, [string[]]$Names) {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root $File), [ref]$null, [ref]$null)
    $found = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $Names }, $true))
    foreach ($nm in $Names) { if (-not @($found | Where-Object { $_.Name -eq $nm }).Count) { throw "$nm is not in $File" } }
    return (($found | ForEach-Object { $_.Extent.Text }) -join "`n")
}
$lmWpfLib = Get-LmWpfFunctions 'Clip-Library.ps1' @('Read-Meta', 'Get-SavedName', 'Get-Made')
$lmWpfPage = Get-LmWpfFunctions 'Library-Page.ps1' @('ConvertTo-CleanNumber')

Check 'ConvertTo-LibCleanNumber gives what Library-Page.ps1''s ConvertTo-CleanNumber gives, for every kind of number he types' {
    $wpf = New-Module -ScriptBlock ([scriptblock]::Create("`$inv = [Globalization.CultureInfo]::InvariantCulture`n" + $lmWpfPage + "`nExport-ModuleMember -Function *")) -AsCustomObject      # Library-Page.ps1 sets $inv at its top
    foreach ($t in ' 1200 ', '1,200', '12,345,678', '1.2k', '1.5M', '3K', '0.5m', '', '  ', 'lots', '1,2', '12.5', '-4', '7 k') { Test-LmSame (ConvertTo-LibCleanNumber $t) ($wpf.'ConvertTo-CleanNumber'($t)) "'$t'" }
}

if (-not (Test-Path -LiteralPath $lmSrc) -or -not (Test-Path -LiteralPath (Join-Path $lmSrc 'Highlights'))) { Skip "the model checks on the test recordings (the folder $lmSrc is not on this machine)" }
else {
    # a copy of what the Library reads: each recording's clips folder, its notes and finished clips (not the found clips, not the recording)
    $lmRecs = Join-Path $lmTmp 'recs'
    foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $lmSrc 'Highlights') -Directory)) {
        $to = Join-Path (Join-Path $lmRecs 'Highlights') $d.Name; [void](New-Item -ItemType Directory -Force (Join-Path $to 'Formatted'))
        foreach ($f in @(Get-ChildItem -LiteralPath $d.FullName -File | Where-Object { $_.Extension -ne '.mp4' })) { Copy-Item -LiteralPath $f.FullName -Destination $to; (Get-Item -LiteralPath (Join-Path $to $f.Name)).LastWriteTime = $f.LastWriteTime }
        $fm = Join-Path $d.FullName 'Formatted'; if (Test-Path -LiteralPath $fm) { foreach ($f in @(Get-ChildItem -LiteralPath $fm -File)) { $dst = Join-Path (Join-Path $to 'Formatted') $f.Name; Copy-Item -LiteralPath $f.FullName -Destination $dst; (Get-Item -LiteralPath $dst).LastWriteTime = $f.LastWriteTime } }
    }
    try {
        $env:CLIPSTUDIO_RECORDINGS = $lmRecs
        $script:SeenFile = Join-Path $lmTmp 'seen.json'; [IO.File]::WriteAllText($script:SeenFile, '{}')
        $script:SettingsFile = Join-Path $lmTmp 'settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
        $made = @(Get-LibMade)
        # the WPF Get-Made, with the three values Clip-Library.ps1 sets at its top ($hlRoot, $posted, $LayoutName: its line 14 and 17)
        $hlRoot = Get-HighlightsRoot; $posted = Get-PostedFolder
        $LayoutName = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
        $wpfMade = @(& { . ([scriptblock]::Create($lmWpfLib)); Get-Made })

        Check "Get-LibMade lists exactly what Clip-Library.ps1's Get-Made lists, in its order, field by field ($($made.Count) finished clips)" {
            if ($made.Count -lt 1) { throw 'the test recordings have no finished clip' }
            Test-LmSame $made.Count $wpfMade.Count 'how many'
            for ($i = 0; $i -lt $made.Count; $i++) {
                $a = $made[$i]; $b = $wpfMade[$i]
                Test-LmSame $a.File.FullName $b.File.FullName "clip $i file"
                foreach ($k in 'Ai', 'Kind', 'Base', 'Dir', 'Layout', 'Tag', 'Title', 'Rec', 'Rank', 'At', 'Saved', 'Seen') { Test-LmSame $a.$k $b.$k "clip $i $k" }
                Test-LmSame $a.Check.Mark $b.Check.Mark "clip $i Check.Mark"
                Test-LmSame (Get-LibSavedName $a) (& { . ([scriptblock]::Create($lmWpfLib)); Get-SavedName $b }) "clip $i the saved name"
            }
        }
        Check 'Read-LibMeta reads clips.json as Clip-Library.ps1''s Read-Meta does: the same entries, the same order' {
            foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $lmRecs 'Highlights') -Directory)) {
                $a = @(Read-LibMeta $d.FullName); $b = @(& { . ([scriptblock]::Create($lmWpfLib)); Read-Meta $d.FullName })
                Test-LmSame $a.Count $b.Count "$($d.Name) entries"; Test-LmSame (@($a | ForEach-Object { $_.clip }) -join '|') (@($b | ForEach-Object { $_.clip }) -join '|') "$($d.Name) clips"
            }
        }
        Check 'Get-LibShown: All, To review and In Post leave what Clip-Library.ps1:265 leaves' {
            foreach ($flt in 'all', 'new', 'saved') { Test-LmSame @(Get-LibShown $made $flt).Count @($wpfMade | Where-Object { $flt -eq 'all' -or ($flt -eq 'saved' -and $_.Saved) -or ($flt -eq 'new' -and -not $_.Saved) }).Count $flt }
        }
        Check 'Get-LibDetail and Get-LibCard: the record''s lines for the chosen clip (why, story, check, timelines) and the path the caller names' {
            $m = $made[0]; $d = Get-LibDetail $m 'Highlights/x.mp4'; $c = Get-LibCard $m 'Highlights/x.mp4'
            Test-LmSame $d.Rel 'Highlights/x.mp4' 'Rel'; Test-LmSame $c.Rel 'Highlights/x.mp4' 'card Rel'; Test-LmSame $d.Path $m.File.FullName 'Path'
            Test-LmSame $d.Why $(if ($m.Meta -and $m.Meta.why) { [string]$m.Meta.why } elseif ($m.Meta -and $m.Meta.reason) { [string]$m.Meta.reason } else { 'No note on record.' }) 'Why'
            Test-LmSame $d.Story $(if ($m.Meta -and $m.Meta.story) { [string]$m.Meta.story } else { 'None written. Add one on Found clips.' }) 'Story'
            Test-LmSame $d.SaveWord $(if ($m.Saved) { 'In Post (add again)' } else { 'Ready to post' }) 'SaveWord'; Test-LmSame $c.Kind $m.Kind 'card Kind'
        }
        Check 'Select-LibRows: the stage and recording filters leave what Library-Page.ps1:189 leaves; an unknown stage or recording is All' {
            $rows = @(Get-LibraryRows $lmRecs); if (-not $rows.Count) { throw 'no rows' }
            foreach ($st in 'all', 'found', 'built', 'approved', 'posted') {
                $rec = 'all'; $s = Select-LibRows $rows $st $rec
                Test-LmSame @($s.Rows).Count @($rows | Where-Object { ($st -eq 'all' -or [string]$_.Stage -eq $st) -and ($rec -eq 'all' -or [string]$_.Recording -eq $rec) }).Count $st
            }
            $r0 = [string]$rows[0].Recording; $s = Select-LibRows $rows 'all' $r0; Test-LmSame @($s.Rows).Count @($rows | Where-Object { [string]$_.Recording -eq $r0 }).Count 'one recording'
            $s = Select-LibRows $rows 'nope' 'nope'; Test-LmSame $s.Stage 'all' 'stage'; Test-LmSame $s.Rec 'all' 'rec'; Test-LmSame @($s.Rows).Count $rows.Count 'all rows'
            Test-LmSame ($s.Recordings -join '|') ((@($rows | ForEach-Object { [string]$_.Recording } | Where-Object { $_ } | Sort-Object -Unique)) -join '|') 'Recordings'
        }
        Check 'Save-LibRowNumbers: "1.2k" and "1,500" saved as whole numbers through the record; a wrong one is refused with a plain sentence and nothing changes' {
            $row = @(Get-LibraryRows $lmRecs)[0]
            $n = Save-LibRowNumbers $row.MetaFile $row.Clip ([pscustomobject]@{ likes = '1.2k'; saves = '1,500'; shares = 7; views = '' })
            Test-LmSame $n.likes '1200' 'likes'; Test-LmSame $n.saves '1500' 'saves'
            $e = Get-ClipEntry $row.MetaFile $row.Clip; $was = ConvertTo-Json $e.record -Depth 12 -Compress
            $bad = $false; try { [void](Save-LibRowNumbers $row.MetaFile $row.Clip ([pscustomobject]@{ likes = @(1, 2) })) } catch { $bad = ($_.Exception.Message -eq 'likes is a number or empty.') }; if (-not $bad) { throw 'a list was not refused in plain words' }
            Test-LmSame (ConvertTo-Json (Get-ClipEntry $row.MetaFile $row.Clip).record -Depth 12 -Compress) $was 'the record after a refusal'
        }
        Check 'Get-LibChangeArgs: Undo, the editor''s settings as a plan file beside the result, or the words; nothing to do and too long are refused in plain words' {
            $m = $made[0]; $res = Join-Path $lmTmp 'change.json'
            Test-LmSame ((Get-LibChangeArgs $m $true '' $res).Args -join '|') "-File|$($m.File.FullName)|-ResultFile|$res|-Undo" 'undo'
            Test-LmSame ((Get-LibChangeArgs $m $false 'start earlier' $res).Args -join '|') "-File|$($m.File.FullName)|-ResultFile|$res|-Ask|start earlier" 'words'
            $p = Get-LibChangeArgs $m $false '{"summary":"x"}' $res; Test-LmSame ($p.Args -join '|') "-File|$($m.File.FullName)|-ResultFile|$res|-PlanFile|$res.plan.json" 'plan'; Test-LmSame ([IO.File]::ReadAllText("$res.plan.json")) '{"summary":"x"}' 'the plan file'
            Test-LmSame (Get-LibChangeArgs $m $false '   ' $res).Error 'Type what you want changed first.' 'empty'; Test-LmSame (Get-LibChangeArgs $m $false ('x' * 8001) $res).Error 'That request is too long.' 'too long'
        }
        Check 'Send-LibToCapCut with no CapCut on the machine: Send-ClipToCapCut''s own sentence, not sent, and the clip''s status is not changed' {
            $m = $made[0]; $mf = Join-Path $m.Dir 'clips.json'; $was = [string](Get-ClipEntry $mf $m.Base).status
            $locWas = $env:LOCALAPPDATA
            try { $env:LOCALAPPDATA = Join-Path $lmTmp 'localappdata'; [void](New-Item -ItemType Directory -Force $env:LOCALAPPDATA); $s = Send-LibToCapCut $m } finally { $env:LOCALAPPDATA = $locWas }
            Test-LmSame $s.Sent $false 'Sent'; Test-LmSame $s.Said 'CapCut is not installed on this PC, so nothing was sent.' 'Said'; Test-LmSame ([string](Get-ClipEntry $mf $m.Base).status) $was 'status'
            $s2 = & { function Test-ClipIsWindows { $false }; Send-LibToCapCut $m }; if ($s2.Sent -or $s2.Said -cne 'CapCut is not installed on this computer, so nothing was sent.') { throw "off Windows it said: $($s2.Said)" }
            Test-LmSame ([string](Get-ClipEntry $mf $m.Base).status) $was 'status off Windows'
        }
        Check 'Remove-MadeClip: with no move to the bin on this machine it says so ("Not available yet") and deletes nothing; with one (a stand-in bin) the clip goes to it and its .fcpxml is removed, the found clip kept' {
            $m = $made[-1]; $f = $m.File.FullName; $fx = [IO.Path]::ChangeExtension($f, '.fcpxml'); [IO.File]::WriteAllText($fx, '<fcpxml/>')
            if ((Get-Command Remove-ClipFileToBin -ErrorAction SilentlyContinue)) { [void]$script:lmNotes.Add('Platform.ps1 has Remove-ClipFileToBin: the "not available" answer was not checked (the real bin is never used here)') }
            else { $r = Remove-MadeClip $f; Test-LmSame $r.ok $false 'ok'; Test-LmSame $r.said 'Not available yet: deleting needs the engine''s move to the bin.' 'said'; if (-not (Test-Path -LiteralPath $f) -or -not (Test-Path -LiteralPath $fx)) { throw 'something was deleted' } }
            $bin = Join-Path $lmTmp 'bin'; [void](New-Item -ItemType Directory -Force $bin)
            $r = & { function Remove-ClipFileToBin([string]$Path) { Move-Item -LiteralPath $Path -Destination $bin; return [pscustomobject]@{ ok = $true; said = 'Sent to the stand-in bin.' } }; Remove-MadeClip $f }
            Test-LmSame $r.ok $true 'ok'; Test-LmSame $r.said 'Sent to the stand-in bin.' 'said'
            if (Test-Path -LiteralPath $f) { throw 'the clip is still there' }; if (-not (Test-Path -LiteralPath (Join-Path $bin (Split-Path $f -Leaf)))) { throw 'the clip is not in the bin' }; if (Test-Path -LiteralPath $fx) { throw 'the .fcpxml is still there' }
            $r = & { function Remove-ClipFileToBin([string]$Path) { return [pscustomobject]@{ ok = $false; said = 'The bin said no.' } }; Remove-MadeClip $f }; Test-LmSame $r.said 'That clip is not there any more.' 'gone'
        }
        Check 'Show-MadeClip: with no Show file on this machine it says so and names the file; with one (a stand-in) it is asked for exactly that file' {
            $m = $made[0]; $f = $m.File.FullName
            if (-not (Get-Command Show-ClipFile -ErrorAction SilentlyContinue)) { $r = Show-MadeClip $f; Test-LmSame $r.ok $false 'ok'; if ($r.said -notmatch '^Not available yet: showing the file' -or -not $r.said.Contains($f)) { throw "it said: $($r.said)" } }
            $script:lmShown = ''; $r = & { function Show-ClipFile([string]$Path, [switch]$Folder) { $script:lmShown = $Path; return [pscustomobject]@{ ok = $true; said = '' } }; Show-MadeClip $f }
            Test-LmSame $r.ok $true 'ok'; Test-LmSame $script:lmShown $f 'the file asked for'; Test-LmSame $r.said 'Shown in its folder.' 'said'
        }
        Check 'Show-MadeClip: a machine that cannot show a file ("Not available on this machine", as a Mac with no open) is marked missing, so the route answers 501; a real failure is not (500) (JOIN 2)' {
            $f = $made[0].File.FullName
            $r = & { function Show-ClipFile([string]$Path, [switch]$Folder) { return @{ ok = $false; said = 'Not available on this machine: showing a file in its folder (no "open").' } }; Show-MadeClip $f }
            Test-LmSame $r.ok $false 'ok'; Test-LmSame $r.missing $true 'missing'; Test-LmSame $r.said 'Not available on this machine: showing a file in its folder (no "open").' 'said'
            $r = & { function Show-ClipFile([string]$Path, [switch]$Folder) { return @{ ok = $false; said = 'Could not show it: the file window said no' } }; Show-MadeClip $f }
            Test-LmSame $r.ok $false 'ok'; Test-LmSame $r.missing $false 'a failure is not missing'; Test-LmSame $r.said 'Could not show it: the file window said no' 'said'
        }

        # ---------- the chat ----------
        Check 'Get-ClipChatFile: Chat-Clip.ps1''s own rule (<temp>\clip-chat\<name with odd characters as _>.json) when no folder is named; a named folder is used' {
            if (-not (Get-Command Get-ClipChatDir -ErrorAction SilentlyContinue)) { Test-LmSame (Get-ClipChatFile 'a b:c?d') (Join-Path (Join-Path (Get-ClipTempDir) 'clip-chat') 'a b_c_d.json') 'the engine''s folder' }
            Test-LmSame (Get-ClipChatFile 'x (1)' $lmTmp) (Join-Path $lmTmp 'x _1_.json') 'a named folder'
        }
        Check 'the chat: a note from Clip Studio is added and read back; the lines say who said each (user, bot, note), drop the hidden tail, and only the newest suggestion keeps its button' {
            $f = Get-ClipChatFile 'chat test' $lmTmp
            Save-TextSafe $f (ConvertTo-Json -Depth 4 @([pscustomobject]@{ role = 'user'; text = 'make it shorter'; apply = '' }, [pscustomobject]@{ role = 'bot'; text = 'Sure. (You told Clip Studio to do this: x)'; apply = '{"summary":"Shorter by 5 s"}' }))
            Add-ClipChatNote $f (Get-ClipChangeNote ([pscustomobject]@{ ok = $true; summary = 'It is 5 s shorter.'; cannot = $false }))
            $l = @(Get-ClipChatLines @(Read-ClipChat $f)); Test-LmSame $l.Count 3 'lines'
            Test-LmSame (($l | ForEach-Object { $_.Who }) -join ',') 'user,bot,note' 'who'; Test-LmSame $l[1].Text 'Sure.' 'the tail dropped'; Test-LmSame $l[1].Apply '' 'an older suggestion has no button'
            Test-LmSame $l[2].Text 'Done. It is 5 s shorter. Undo is under Ask for changes.' 'the note'
            Save-TextSafe $f (ConvertTo-Json -Depth 4 @([pscustomobject]@{ role = 'bot'; text = 'Try this.'; apply = '{"summary":"Shorter by 5 s"}' })); $l = @(Get-ClipChatLines @(Read-ClipChat $f)); Test-LmSame $l[0].ApplyTip 'Shorter by 5 s' 'the button''s tip'
        }
        Check 'Get-ClipChangeNote: the three notes Clip-Library.ps1:573 writes (did not finish, done with a part not possible, not changed)' {
            Test-LmSame (Get-ClipChangeNote $null) '[Clip Studio] The change did not finish, so the clip is as it was.' 'none'
            Test-LmSame (Get-ClipChangeNote ([pscustomobject]@{ ok = $true; summary = 'Done it.'; cannot = $true })) '[Clip Studio] Done. Done it. Part of it is not possible yet and has been sent to the builder. Undo is under Ask for changes.' 'done'
            Test-LmSame (Get-ClipChangeNote ([pscustomobject]@{ ok = $false; summary = 'No.' })) '[Clip Studio] Not changed. No.' 'not changed'
        }
        Check 'Get-ClipChatArgs: the words go in a file beside the result for Chat-Clip.ps1; none, and over 600 characters, are refused in plain words' {
            $res = Join-Path $lmTmp 'chat.json'; $a = Get-ClipChatArgs 'C:\x.mp4' ' hello "there" ' $res
            Test-LmSame ($a.Args -join '|') "-File|C:\x.mp4|-MessageFile|$res.msg.txt|-ResultFile|$res" 'args'; Test-LmSame ([IO.File]::ReadAllText("$res.msg.txt")) 'hello "there"' 'the words'
            Test-LmSame (Get-ClipChatArgs 'C:\x.mp4' '  ' $res).Error 'Type a message first.' 'none'; Test-LmSame (Get-ClipChatArgs 'C:\x.mp4' ('x' * 601) $res).Error 'A message is 600 characters at most.' 'too long'
        }
        Check 'Test-ClipAskConnected answers what Clip-Library.ps1''s Set-AskHint works out (a key, else the Claude command line signed in)' {
            $ok = [bool](Get-AnthropicKey); if (-not $ok) { try { $ok = [bool](Get-ClaudeCliStatus).LoggedIn } catch { } }
            Test-LmSame (Test-ClipAskConnected) $ok 'connected'
        }
    } finally {
        $env:CLIPSTUDIO_RECORDINGS = $lmRecsWas; $script:SeenFile = $lmSeenWas; $script:SettingsFile = $lmSetWas
    }
}
foreach ($n in @($script:lmNotes)) { if ($n) { Write-Output "  measured: $n" } }
try { Remove-Item -LiteralPath $lmTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($lmAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
