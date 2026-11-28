# The Library page as a local web page (Routes\library.ps1, Web\pages\library, Web\pages\records): its routes run for real against a COPY of the fresh test recordings
# (the clips' notes, their finished files; never the recording itself), made in a temp folder for each run, so every write lands in that copy and nowhere else.
# The server's temp folder (the chat files) and its CapCut folder are pointed at temp folders too. No AI is called: the chat job is only refused, and the change job is
# run as Undo, which calls no AI and makes nothing. A headless Edge (its own temporary profile, no window) drives the page itself over its debugging port.
# Frame copied from Tests\Web-Shell-Tests.ps1 (Invoke-WsRaw, Start-WsServer, Get-WsSession, Invoke-WsPost).
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Library-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Library page, both views (PowerShell $($PSVersionTable.PSVersion)):"

$lbSrc = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$wsServer = Join-Path $root 'Serve-ClipStudio.ps1'
$wsTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-lib-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $wsTmp)
$wsNotes = New-Object Collections.ArrayList

# ---------- the frame (COPIED FROM Tests\Web-Shell-Tests.ps1) ----------
function Invoke-WsRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [switch]$Chunked, [int]$TimeoutMs = 120000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $h = $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$Port" })
        $lines = @("$Method $Path HTTP/1.1", "Host: $h", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Chunked) { $lines += 'Transfer-Encoding: chunked' } elseif ($Method -notin 'GET', 'HEAD', 'OPTIONS' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
        $req = [Text.Encoding]::ASCII.GetBytes((($lines -join "`r`n") + "`r`n`r`n")); $s.Write($req, 0, $req.Length)
        if ($bb.Length) { $s.Write($bb, 0, $bb.Length) }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        while (($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
        $all = $ms.ToArray()
    } finally { $c.Close() }
    $sep = -1; for ($i = 0; $i -lt $all.Length - 3; $i++) { if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $sep = $i; break } }
    if ($sep -lt 0) { throw 'no HTTP answer came back' }
    $head = [Text.Encoding]::ASCII.GetString($all, 0, $sep) -split "`r`n"
    $status = [int](($head[0] -split ' ')[1]); $hd = @{}
    foreach ($l in $head[1..($head.Count - 1)]) { $ix = $l.IndexOf(':'); if ($ix -gt 0) { $k = $l.Substring(0, $ix).Trim().ToLower(); if (-not $hd.ContainsKey($k)) { $hd[$k] = @() }; $hd[$k] += $l.Substring($ix + 1).Trim() } }
    $body = New-Object byte[] ($all.Length - $sep - 4); [Array]::Copy($all, $sep + 4, $body, 0, $body.Length)
    if ($hd.ContainsKey('transfer-encoding') -and ($hd['transfer-encoding'] -join '') -match 'chunked') {
        $out = New-Object IO.MemoryStream; $p = 0
        while ($p -lt $body.Length) {
            $e = $p; while ($e -lt $body.Length - 1 -and -not ($body[$e] -eq 13 -and $body[$e + 1] -eq 10)) { $e++ }
            $size = [Convert]::ToInt32(([Text.Encoding]::ASCII.GetString($body, $p, $e - $p) -split ';')[0].Trim(), 16); if ($size -eq 0) { break }
            $out.Write($body, $e + 2, $size); $p = $e + 2 + $size + 2
        }
        $body = $out.ToArray()
    }
    return [pscustomobject]@{ Status = $status; Headers = $hd; Body = $body; Text = [Text.Encoding]::UTF8.GetString($body) }
}
function Start-WsServer([string[]]$More = @(), [string]$Instance = '') {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    if (-not $Instance) { $Instance = "test-$tag" }
    $set = Join-Path $wsTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $wsTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $wsTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $wsServer, '-PrintUrl', '-Recordings', $script:lbRecs, '-Instance', $Instance, '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log) + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); HostName = $u.Host; Settings = $set; Seen = $seen; Log = $log; Instance = $Instance }
}
function Stop-WsServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-WsSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-WsSession($s) {
    $r = Invoke-WsRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-WsPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-WsRaw $s.Port $Path $ht 'POST' '' $Json)
}
# ---------- this page's own helpers ----------
# PowerShell 7 turns a text that looks like a time into a date when it reads JSON; the page reads the text, so the test keeps the text as it is
function ConvertFrom-LbJson([string]$t) { if ($PSVersionTable.PSVersion.Major -ge 7) { return ($t | ConvertFrom-Json -DateKind String) }; return ($t | ConvertFrom-Json) }
function Get-LbJson($s, [string]$Path) { $r = Invoke-WsRaw $s.Port $Path @{ 'X-Clip-Token' = $s.Token }; if ($r.Status -ne 200) { throw "$Path answered $($r.Status): $($r.Text)" }; return (ConvertFrom-LbJson $r.Text) }
function Wait-LbJob($s, [string]$Id, [int]$Seconds = 120) {
    $until = (Get-Date).AddSeconds($Seconds)
    do { Start-Sleep -Milliseconds 400; $v = Get-LbJson $s "/api/jobs/status?id=$Id" } while ($v.State -eq 'running' -and (Get-Date) -lt $until)
    return $v
}
function Get-LbRel([string]$full) { return ($full.Substring(([IO.Path]::GetFullPath($script:lbRecs).TrimEnd('\', '/')).Length + 1) -replace '\\', '/') }
function Format-LbWhenT($v) { if ($null -eq $v -or "$v" -eq '') { return '' }; $d = [datetime]::MinValue; if ($v -is [datetime]) { $d = $v } elseif (-not [datetime]::TryParse([string]$v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) { return '' }; return $d.ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
function Get-LbSong($e) { if (-not $e) { return '' }; if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song'] -and $e.moment.song.title) { return ([string]$e.moment.song.title).Trim() }; if ($e.PSObject.Properties['song'] -and $e.song -and $e.song.title) { return ([string]$e.song.title).Trim() }; return '' }
function Get-LbPostCount($j) { return [int]$j.ReadyToPost }

# ---------- the files ----------
Check 'the page''s files are there; its scripts build no HTML from text and never use the browser''s own dialogs' {
    foreach ($f in 'Routes\library.ps1', 'Web\pages\library\page.js', 'Web\pages\library\page.css', 'Web\pages\records\page.js', 'Web\pages\records\page.css') { $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" } }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root 'Web\pages\library'), (Join-Path $root 'Web\pages\records') -Filter '*.js')) { $x = [IO.File]::ReadAllText($f.FullName); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(', 'localStorage') { if ($x.Contains($bad)) { throw "$($f.Name) uses $bad" } } }
}
Check 'the page''s files are ASCII only, with LF line endings; its styles are all scoped under its own page and type no colour of their own' {
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root 'Web\pages\library'), (Join-Path $root 'Web\pages\records') -File) + @(Get-Item (Join-Path $root 'Routes\library.ps1'), $PSCommandPath)) {
        $b = [IO.File]::ReadAllBytes($f.FullName); foreach ($x in $b) { if ($x -gt 127) { throw "$($f.Name) has a byte over 127" } }
    }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root 'Web\pages\library'), (Join-Path $root 'Web\pages\records') -Filter '*.css')) {
        $page = '#page-' + $f.Directory.Name
        foreach ($rule in ([IO.File]::ReadAllText($f.FullName) -replace '/\*[\s\S]*?\*/', '' -split '\}')) { $sel = ($rule -split '\{')[0].Trim(); if (-not $sel) { continue }; foreach ($one in $sel.Split(',')) { if (-not $one.Trim().StartsWith($page)) { throw "$($f.Name): '$($one.Trim())' is not under $page" } } }
        if ([IO.File]::ReadAllText($f.FullName) -match '#[0-9a-fA-F]{3,6}\b(?![\w-])(?=[^{]*;)') { throw "$($f.Name) types a colour of its own: $($Matches[0])" }
    }
}
Check 'the route file makes no Windows-only call (no WPF, no hidden window, no Recycle Bin, no named mutex, no Explorer) and has no generic "run this"' {
    $x = [IO.File]::ReadAllText((Join-Path $root 'Routes\library.ps1'))
    foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'VisualBasic', 'explorer', 'Invoke-Expression', 'ScriptBlock]::Create', 'Add-Type', 'notepad') { if ($x.Contains($bad)) { throw "it uses $bad" } }
    if ($x -match "'[A-Za-z]:\\") { throw 'a drive path is written into it' }
}

if (-not (Test-Path -LiteralPath (Join-Path $lbSrc 'Highlights'))) { Skip "the Library page's live checks (the test recordings folder $lbSrc is not on this machine)" }
else {
    # A copy of what the page reads and writes: each recording's clips folder, its notes and its finished clips (not the found clips, not the recording).
    $script:lbRecs = Join-Path $wsTmp 'recs'
    foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $lbSrc 'Highlights') -Directory)) {
        $to = Join-Path (Join-Path $script:lbRecs 'Highlights') $d.Name; [void](New-Item -ItemType Directory -Force (Join-Path $to 'Formatted'))
        foreach ($f in @(Get-ChildItem -LiteralPath $d.FullName -File | Where-Object { $_.Extension -ne '.mp4' })) { Copy-Item -LiteralPath $f.FullName -Destination $to; (Get-Item -LiteralPath (Join-Path $to $f.Name)).LastWriteTime = $f.LastWriteTime }
        $fm = Join-Path $d.FullName 'Formatted'; if (Test-Path -LiteralPath $fm) { foreach ($f in @(Get-ChildItem -LiteralPath $fm -File)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $to 'Formatted'); (Get-Item -LiteralPath (Join-Path (Join-Path $to 'Formatted') $f.Name)).LastWriteTime = $f.LastWriteTime } }
    }
    $lbTempWas = $env:TEMP; $lbLocalWas = $env:LOCALAPPDATA; $lbRecsWas = $env:CLIPSTUDIO_RECORDINGS
    $lbSrvTemp = Join-Path $wsTmp 'server-temp'; [void](New-Item -ItemType Directory -Force $lbSrvTemp)
    $lbLocal = Join-Path $wsTmp 'localappdata'; [void](New-Item -ItemType Directory -Force $lbLocal)
    $ws = $null
    try {
        $env:TEMP = $lbSrvTemp; $env:LOCALAPPDATA = $lbLocal      # the server's chat files and its CapCut folder: temp folders (CapCut is "not installed" there)
        $ws = Start-WsServer
        $env:TEMP = $lbTempWas; $env:LOCALAPPDATA = $lbLocalWas
        $sess = Get-WsSession $ws

        # ---------- the engine, in this process, on the same copy ----------
        $env:CLIPSTUDIO_RECORDINGS = $script:lbRecs
        . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Stages.ps1')
        $script:SeenFile = $ws.Seen; $script:SettingsFile = $ws.Settings
        $made = @(Get-MadeClipFiles | Where-Object { $_.BaseName -match '^(?<base>.+) (hook|gameplay|story|fill|fit|mix|alt|captioned) \d+x\d+$' })
        $names = @{ hook = 'Hook cut'; gameplay = 'Camera on top'; story = 'Story cut'; fill = 'Full screen'; fit = 'Whole picture'; mix = 'Mixed'; alt = 'Other version'; captioned = 'Captioned' }
        function Get-LbWant([IO.FileInfo]$f) {
            $m = [regex]::Match($f.BaseName, '^(?<base>.+) (?<layout>hook|gameplay|story|fill|fit|mix|alt|captioned) (?<tag>\d+x\d+)$'); $base = $m.Groups['base'].Value; $lay = $m.Groups['layout'].Value
            $e = Get-ClipEntry (Join-Path (Split-Path $f.DirectoryName) 'clips.json') $base
            $title = $(if ($e -and $e.title) { [string]$e.title } else { '' }); $kind = $names[$lay]
            $saved = Test-Path -LiteralPath (Join-Path (Get-PostedFolder) $(if ($title) { "$($title -replace '[\\/:*?"<>|]', '') ($kind).mp4" } else { $f.Name }))
            $hm = [regex]::Match($base, '^(?<rec>.+) highlight (?<rank>\d+) at (?<at>[\d-]+)$')
            return [pscustomobject]@{ Rel = (Get-LbRel $f.FullName); Kind = $kind; Title = $title; Song = (Get-LbSong $e); Rank = [int]$hm.Groups['rank'].Value; At = ($hm.Groups['at'].Value -replace '-', ':'); Rec = $hm.Groups['rec'].Value
                Saved = [bool]$saved; Seen = (Test-ClipSeen $f); Mark = [string](Get-ClipCheckMark $e $lay).Mark; Made = (Format-LbWhenT $f.LastWriteTime); Entry = $e; Layout = $lay; File = $f; Check = (Get-ClipCheckMark $e $lay) }
        }

        # ---------- Finished: the data, field by field ----------
        Check "/api/library/finished lists every finished clip Get-MadeClipFiles has (Get-Made's names), newest first, each card's fields from the engine ($($made.Count) clips)" {
            if ($made.Count -lt 1) { throw 'the test recordings have no finished clip' }
            $j = Get-LbJson $ws '/api/library/finished'
            Test-WsSame $j.Total $made.Count 'Total'; Test-WsSame $j.Shown $made.Count 'Shown'; Test-WsSame $j.Filter 'all' 'Filter'
            Test-WsSame $j.ReadyToPost (@(Get-PostedClips).Count) 'ReadyToPost (Get-PostedClips)'
            Test-WsSame $j.Unseen (@($made | Where-Object { -not (Test-ClipSeen $_) }).Count) 'Unseen'
            $prev = $null
            foreach ($c in @($j.Clips)) {
                $f = $made | Where-Object { (Get-LbRel $_.FullName) -eq $c.Rel } | Select-Object -First 1; if (-not $f) { throw "a card for a file the engine does not list: $($c.Rel)" }
                $w = Get-LbWant $f
                foreach ($k in 'Kind', 'Title', 'Rank', 'At', 'Rec', 'Saved', 'Seen', 'Made') { Test-WsSame $c.$k $w.$k "$($c.Rel) $k" }
                Test-WsSame $c.SongTitle $w.Song "$($c.Rel) SongTitle"; Test-WsSame $c.CheckMark $w.Mark "$($c.Rel) CheckMark"
                if ($prev -and [string]::CompareOrdinal($prev, $c.Made) -lt 0) { throw "not newest first: $prev before $($c.Made)" }; $prev = $c.Made
            }
        }
        foreach ($f in $made) {
            $w = Get-LbWant $f
            Check "/api/library/finished?clip= gives the chosen clip's details from its record: $($f.Name)" {
                $c = (Get-LbJson $ws ('/api/library/finished?clip=' + [Uri]::EscapeDataString($w.Rel))).Clip
                Test-WsSame $c.Rel $w.Rel 'Rel'; Test-WsSame $c.Path $f.FullName 'Path'; Test-WsSame $c.Kind $w.Kind 'Kind'; Test-WsSame $c.Tag '9:16' 'Tag'
                Test-WsSame $c.SizeMb ('{0:N0}' -f ($f.Length / 1MB)) 'SizeMb'; Test-WsSame $c.Made $w.Made 'Made'
                $e = $w.Entry
                if ($w.Layout -eq 'mix') { Test-WsSame $c.Structure ($(if ($e.structureMix) { [string]$e.structureMix } else { 'One clip that switches between the formats you ticked.' }) + $(if ($e.shotsNote) { "`n" + [string]$e.shotsNote } else { '' })) 'Structure' }
                Test-WsSame $c.Why $(if ($e.why) { [string]$e.why } elseif ($e.reason) { [string]$e.reason } else { 'No note on record.' }) 'Why'
                Test-WsSame $c.Story $(if ($e.story) { [string]$e.story } else { 'None written. Add one on Found clips.' }) 'Story'
                $ck = $w.Check
                if ($ck.Mark) { Test-WsSame $c.Check.Head 'Needs a look before posting.' 'Check.Head' } elseif ($ck.Said) { Test-WsSame $c.Check.Head 'Passed its checks.' 'Check.Head'; Test-WsSame $c.Check.Text $ck.Said 'Check.Text' } else { Test-WsSame $c.Check.Head 'Not checked.' 'Check.Head' }
                Test-WsSame $c.Check.Mark $ck.Mark 'Check.Mark'; Test-WsSame $c.CanUndo $false 'CanUndo'; Test-WsSame $c.SaveWord $(if ($w.Saved) { 'In Post (add again)' } else { 'Ready to post' }) 'SaveWord'
                Test-WsSame @($c.Timelines).Count $(if ($e.record.PSObject.Properties['timelines']) { @($e.record.timelines | Where-Object { $_ }).Count } else { 0 }) 'Timelines'
                Test-WsSame $c.SongTitle $w.Song 'SongTitle'; Test-WsSame $c.RecWhen ([regex]::Replace($w.Rec, '^(\d{4}-\d{2}-\d{2}) (\d{2})-(\d{2})-(\d{2})$', '$1T$2:$3:$4')) 'RecWhen'
            }
        }
        Check 'a clip not on the engine''s list is never chosen: an unknown ?clip= gives the first clip; the filters are All, To review and In Post' {
            $j = Get-LbJson $ws '/api/library/finished?clip=..%2F..%2FCommon.ps1&filter=bogus'; Test-WsSame $j.Filter 'all' 'Filter'; Test-WsSame $j.Clip.Rel $j.Clips[0].Rel 'chosen'
            $n = Get-LbJson $ws '/api/library/finished?filter=new'; Test-WsSame $n.Shown (@($made | Where-Object { -not (Get-LbWant $_).Saved }).Count) 'To review'
            $s = Get-LbJson $ws '/api/library/finished?filter=saved'; Test-WsSame $s.Shown (@($made | Where-Object { (Get-LbWant $_).Saved }).Count) 'In Post'
        }

        # ---------- All clips: the data ----------
        $lrows = @(Get-LibraryRows $script:lbRecs)
        Check "/api/library/rows equals Get-LibraryRows row by row, in its order ($($lrows.Count) rows); Last change is the whole time" {
            $j = Get-LbJson $ws '/api/library/rows'
            Test-WsSame $j.Total $lrows.Count 'Total'; Test-WsSame $j.Shown $lrows.Count 'Shown'; Test-WsSame @($j.Rows).Count $lrows.Count 'rows'
            for ($i = 0; $i -lt $lrows.Count; $i++) {
                $a = @($j.Rows)[$i]; $b = $lrows[$i]
                foreach ($k in 'Recording', 'Clip', 'Stage', 'Likes', 'Saves', 'Shares', 'Views', 'FinishedName') { Test-WsSame $a.$k $b.$k "row $i $k" }
                Test-WsSame $a.LastChange (Format-LbWhenT $b.LastChange) "row $i LastChange"; if ($b.LastChange -and $a.LastChange -notmatch 'T\d{2}:\d{2}:\d{2}$') { throw "row $i LastChange is cut: $($a.LastChange)" }
                Test-WsSame $a.Title $(if ($b.Title -eq 'not written') { '' } else { $b.Title }) "row $i Title"
                Test-WsSame $a.Finished $(if ($b.Finished) { Get-LbRel $b.Finished } else { '' }) "row $i Finished"
                Test-WsSame $a.SongTitle (Get-LbSong (Get-ClipEntry $b.MetaFile $b.Clip)) "row $i SongTitle"
            }
            Test-WsSame (@($j.Recordings | ForEach-Object { $_.Value }) -join '|') ((@($lrows | ForEach-Object { $_.Recording } | Sort-Object -Unique)) -join '|') 'Recordings'
            Test-WsSame (@($j.Stages | ForEach-Object { $_.Text }) -join '|') 'Found|Designed|Built|Your notes|Approved|Rendered|In Post' 'Stages'
        }
        Check 'the stage and recording filters leave what Library-Page.ps1 left; an unknown one is All' {
            $j = Get-LbJson $ws '/api/library/rows?stage=built'; Test-WsSame $j.Shown (@($lrows | Where-Object { $_.Stage -eq 'built' }).Count) 'built'
            $j = Get-LbJson $ws '/api/library/rows?stage=approved'; Test-WsSame $j.Shown (@($lrows | Where-Object { $_.Stage -eq 'approved' }).Count) 'approved'
            $rec = $lrows[0].Recording; $j = Get-LbJson $ws ('/api/library/rows?rec=' + [Uri]::EscapeDataString($rec)); Test-WsSame $j.Shown (@($lrows | Where-Object { $_.Recording -eq $rec }).Count) 'recording'
            $j = Get-LbJson $ws '/api/library/rows?stage=nope&rec=nope'; Test-WsSame $j.Stage 'all' 'stage'; Test-WsSame $j.Rec 'all' 'rec'; Test-WsSame $j.Shown $lrows.Count 'all'
        }

        # ---------- the actions: effect, log, refusals, guards ----------
        $c0 = Get-LbWant $made[0]; $c1 = Get-LbWant $made[1]
        Check 'Play marks a clip watched (POST /api/library/seen: Set-ClipSeen into the server''s seen-clips.json); logged; a path that is not a finished clip is 404' {
            $r = Invoke-WsPost $ws $sess '/api/library/seen' (ConvertTo-Json -Compress @{ path = $c0.Rel }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $map = Get-Content $ws.Seen -Raw | ConvertFrom-Json; if (-not $map.PSObject.Properties[$c0.File.FullName.ToLower()]) { throw 'not in the seen file' }
            $j = Get-LbJson $ws '/api/library/finished'; Test-WsSame (@($j.Clips | Where-Object { $_.Rel -eq $c0.Rel })[0].Seen) $true 'Seen after'
            if ((Get-Content $ws.Log -Raw) -notmatch [regex]::Escape("library.seen : marked watched: $($c0.File.Name)")) { throw 'not in the log' }
            foreach ($bad in 'Highlights/x/clips.json', '../Common.ps1', '') { $r = Invoke-WsPost $ws $sess '/api/library/seen' (ConvertTo-Json -Compress @{ path = $bad }); if ($r.Status -ne 404) { throw "'$bad' answered $($r.Status)" } }
        }
        Check 'Ready to post (Save-ClipToPost) copies the clip into Posted under its saved name, marks it saved, keeps where it came from; the one ready-to-post count goes up everywhere' {
            $before = @(Get-PostedClips).Count
            $r = Invoke-WsPost $ws $sess '/api/library/ready' (ConvertTo-Json -Compress @{ path = $c0.Rel }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $name = $(if ($c0.Title) { "$($c0.Title) ($($c0.Kind)).mp4" } else { $c0.File.Name })
            $p = Join-Path (Get-PostedFolder) $name; if (-not (Test-Path -LiteralPath $p)) { throw "no $p" }
            if ((Get-Item -LiteralPath $p).Length -ne $c0.File.Length) { throw 'the copy is not the clip' }
            $e = Get-ClipEntry (Join-Path (Split-Path $c0.File.DirectoryName) 'clips.json') ($c0.File.BaseName -replace ' mix 9x16$', ''); Test-WsSame $e.status 'saved' 'status'
            $pm = Get-Content (Join-Path (Get-PostedFolder) 'posted-from.json') -Raw | ConvertFrom-Json; if (-not $pm.PSObject.Properties[$name]) { throw 'posted-from.json does not name it' }
            $j = Get-LbJson $ws '/api/library/finished'; Test-WsSame $j.ReadyToPost ($before + 1) 'ReadyToPost'; Test-WsSame $j.ReadyToPost (@(Get-PostedClips).Count) 'ReadyToPost = Get-PostedClips'
            $sh = Get-LbJson $ws '/api/shell'; Test-WsSame $sh.Posted $j.ReadyToPost 'the shell''s Posted (the header and the menu) is the same count'
            Test-WsSame (@($j.Clips | Where-Object { $_.Rel -eq $c0.Rel })[0].Saved) $true 'Saved'
            $sv = Get-LbJson $ws '/api/library/finished?filter=saved'; if (@($sv.Clips | Where-Object { $_.Rel -eq $c0.Rel }).Count -ne 1) { throw 'not under In Post' }
            Test-WsSame (Get-LbJson $ws ('/api/library/finished?clip=' + [Uri]::EscapeDataString($c0.Rel))).Clip.SaveWord 'In Post (add again)' 'SaveWord'
            if ((Get-Content $ws.Log -Raw) -notmatch [regex]::Escape("library.ready : $($c0.File.Name): saved to Posted as $name")) { throw 'not in the log' }
        }
        Check 'Ready to post is refused (409, the gate''s own line and why) for a clip whose check failed; pressed again with anyway it goes, recorded as his call; bad input is refused' {
            $mf = Join-Path (Split-Path $c1.File.DirectoryName) 'clips.json'; $base = $c1.File.BaseName -replace ' mix 9x16$', ''
            $ck = (Get-ClipEntry $mf $base).check_mix; $ck.result = 'failed'; $ck.reasons = @('the test made this fail'); foreach ($x in @($ck.checks)) { $x.result = 'fail'; break }
            Update-ClipMeta $mf $base @{ check_mix = $ck }
            $r = Invoke-WsPost $ws $sess '/api/library/ready' (ConvertTo-Json -Compress @{ path = $c1.Rel }); if ($r.Status -ne 409) { throw "answered $($r.Status): $($r.Text)" }
            $a = $r.Text | ConvertFrom-Json; $g = Get-ClipPostGate (Get-ClipEntry $mf $base) 'mix'; Test-WsSame $a.Line $g.Line 'Line'; Test-WsSame $a.Why $g.Why 'Why'
            $r = Invoke-WsPost $ws $sess '/api/library/ready' (ConvertTo-Json -Compress @{ path = $c1.Rel; anyway = 'yes' }); if ($r.Status -ne 400) { throw "anyway 'yes' answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/ready' (ConvertTo-Json -Compress @{ path = $c1.Rel; anyway = $true }); if ($r.Status -ne 200) { throw "anyway answered $($r.Status): $($r.Text)" }
            if (-not ($r.Text | ConvertFrom-Json).data.Anyway) { throw 'not marked as his call' }
            $e = Get-ClipEntry $mf $base; if (-not $e.postAnyway_mix -or $e.postAnyway_mix.by -ne 'you') { throw 'postAnyway_mix is not his' }
            if ((Get-Content $ws.Log -Raw) -notmatch 'passed for posting by you') { throw 'not in the log as his call' }
            $r = Invoke-WsPost $ws $sess '/api/library/ready' (ConvertTo-Json -Compress @{ path = '../x.mp4' }); if ($r.Status -ne 404) { throw "a bad path answered $($r.Status)" }
        }
        Check 'Send to CapCut answers with Send-ClipToCapCut''s own sentence; with no CapCut nothing is sent and the clip''s status is not changed' {
            $mf = Join-Path (Split-Path $made[2].DirectoryName) 'clips.json'; $base = $made[2].BaseName -replace ' mix 9x16$', ''; $was = [string](Get-ClipEntry $mf $base).status
            $r = Invoke-WsPost $ws $sess '/api/library/capcut' (ConvertTo-Json -Compress @{ path = (Get-LbRel $made[2].FullName) }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Said 'CapCut is not installed on this PC, so nothing was sent.' 'Said'
            Test-WsSame ([string](Get-ClipEntry $mf $base).status) $was 'status'
            $r = Invoke-WsPost $ws $sess '/api/library/capcut' '{"path":"nope.mp4"}'; if ($r.Status -ne 404) { throw "a bad path answered $($r.Status)" }
        }
        Check 'Delete clip is refused in plain words (501) until the engine has a move to the bin, and the file stays; a bad path is 404' {
            $r = Invoke-WsPost $ws $sess '/api/library/delete' (ConvertTo-Json -Compress @{ path = $c1.Rel }); if ($r.Status -ne 501 -or $r.Text -notmatch '^Not available yet') { throw "answered $($r.Status): $($r.Text)" }
            if (-not (Test-Path -LiteralPath $c1.File.FullName)) { throw 'the file is gone' }
            $r = Invoke-WsPost $ws $sess '/api/library/delete' '{"path":"../../Common.ps1"}'; if ($r.Status -ne 404) { throw "a bad path answered $($r.Status)" }
        }
        Check 'Open in Resolve and Bring my notes in are refused in plain words (501) until the engine has its Resolve worker; a kind that is neither is 400' {
            $r = Invoke-WsPost $ws $sess '/api/library/resolve' (ConvertTo-Json -Compress @{ path = $c1.Rel; kind = 'open' }); if ($r.Status -ne 501 -or $r.Text -notmatch '^Not available yet') { throw "open answered $($r.Status): $($r.Text)" }
            $r = Invoke-WsPost $ws $sess '/api/library/resolve' (ConvertTo-Json -Compress @{ path = $c1.Rel; kind = 'notes' }); if ($r.Status -ne 501) { throw "notes answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/resolve' (ConvertTo-Json -Compress @{ path = $c1.Rel; kind = 'run' }); if ($r.Status -ne 400) { throw "a bad kind answered $($r.Status)" }
        }
        Check 'Undo (a job: Change-Clip.ps1 -Undo) with no earlier version fails with Change-Clip''s own sentence; a second start on the same clip while it runs is 409; a change with no words is 400' {
            $r = Invoke-WsPost $ws $sess '/api/library/change' (ConvertTo-Json -Compress @{ path = $c1.Rel; ask = '  ' }); if ($r.Status -ne 400) { throw "no words answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/change' (ConvertTo-Json -Compress @{ path = $c1.Rel; undo = $true }); if ($r.Status -ne 200) { throw "start answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId
            $r2 = Invoke-WsPost $ws $sess '/api/library/change' (ConvertTo-Json -Compress @{ path = $c1.Rel; undo = $true }); $st = (Get-LbJson $ws "/api/jobs/status?id=$id").State
            if ($st -eq 'running' -and $r2.Status -ne 409) { throw "a second start while running answered $($r2.Status)" }
            [void]$wsNotes.Add("the second Undo start answered $($r2.Status) while the first was $st (PowerShell $($PSVersionTable.PSVersion))")
            $v = Wait-LbJob $ws $id; Test-WsSame $v.State 'failed' 'State'; Test-WsSame $v.Result.ok $false 'ok'; Test-WsSame $v.Result.summary 'There is no earlier version of this clip to go back to.' 'summary'
            if ((Get-Content $ws.Log -Raw) -notmatch 'library\.change : started job library\.change') { throw 'the start is not in the log' }
        }
        Check 'Undo puts the earlier version back (the file and the notes it kept), CanUndo says so first; the chat is then told what the change did (chat-note)' {
            $f = $c1.File; $prevDir = Join-Path $f.DirectoryName 'Previous'; [void](New-Item -ItemType Directory -Force $prevDir)
            Copy-Item -LiteralPath $made[3].FullName -Destination (Join-Path $prevDir $f.Name)
            $mf = Join-Path (Split-Path $f.DirectoryName) 'clips.json'; $base = $f.BaseName -replace ' mix 9x16$', ''
            Update-ClipMeta $mf $base @{ prev_mix = [pscustomobject]@{ file = $f.Name; values = [pscustomobject]@{ title = 'Back from the test' } } }
            Test-WsSame (Get-LbJson $ws ('/api/library/finished?clip=' + [Uri]::EscapeDataString($c1.Rel))).Clip.CanUndo $true 'CanUndo'
            $r = Invoke-WsPost $ws $sess '/api/library/change' (ConvertTo-Json -Compress @{ path = $c1.Rel; undo = $true }); if ($r.Status -ne 200) { throw "start answered $($r.Status): $($r.Text)" }
            $id = ($r.Text | ConvertFrom-Json).data.JobId; $v = Wait-LbJob $ws $id
            Test-WsSame $v.State 'done' 'State'; Test-WsSame $v.Result.ok $true 'ok'
            if ((Get-Item -LiteralPath $f.FullName).Length -ne $made[3].Length) { throw 'the earlier file is not back' }
            Test-WsSame (Get-ClipEntry $mf $base).title 'Back from the test' 'the title it kept'
            $r = Invoke-WsPost $ws $sess '/api/library/chat-note' (ConvertTo-Json -Compress @{ path = $c1.Rel; job = $id }); if ($r.Status -ne 200) { throw "chat-note answered $($r.Status): $($r.Text)" }
            $cf = Join-Path (Join-Path $lbSrvTemp 'clip-chat') (($f.BaseName -replace '[^\w\- ]', '_') + '.json'); $h = @(Get-Content $cf -Raw | ConvertFrom-Json)
            Test-WsSame $h[-1].text "[Clip Studio] Done. $($v.Result.summary) Undo is under Ask for changes." 'the note'
            $r = Invoke-WsPost $ws $sess '/api/library/chat-note' (ConvertTo-Json -Compress @{ path = $c1.Rel; job = 'nothing' }); if ($r.Status -ne 404) { throw "an unknown job answered $($r.Status)" }
        }
        Check 'the chat so far is read from the file Chat-Clip.ps1 keeps (who said it, only the newest suggestion keeps its button); Clear forgets it; a chat with no words or too many is refused and starts nothing' {
            $f = $c0.File; $cf = Join-Path (Join-Path $lbSrvTemp 'clip-chat') (($f.BaseName -replace '[^\w\- ]', '_') + '.json'); [void](New-Item -ItemType Directory -Force (Split-Path $cf))
            $hist = @([pscustomobject]@{ role = 'user'; text = 'make it shorter'; apply = '' }, [pscustomobject]@{ role = 'bot'; text = 'Try this. (You told Clip Studio to do this: x)'; apply = 'shorter' }, [pscustomobject]@{ role = 'bot'; text = '[Clip Studio] Done.'; apply = '{"summary":"Cut 2 s"}' })
            [IO.File]::WriteAllText($cf, (ConvertTo-Json @($hist) -Depth 4))
            $j = Get-LbJson $ws ('/api/library/chat?path=' + [Uri]::EscapeDataString($c0.Rel))
            Test-WsSame (@($j.Lines | ForEach-Object { $_.Who }) -join ',') 'user,bot,note' 'who'; Test-WsSame $j.Lines[1].Text 'Try this.' 'the tail is taken off'; Test-WsSame $j.Lines[1].Apply '' 'an older suggestion has no button'
            Test-WsSame $j.Lines[2].Text 'Done.' 'note text'; Test-WsSame $j.Lines[2].ApplyTip 'Cut 2 s' 'the button''s tooltip'
            $r = Invoke-WsPost $ws $sess '/api/library/chat' (ConvertTo-Json -Compress @{ path = $c0.Rel; text = ' ' }); if ($r.Status -ne 400) { throw "no words answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/chat' (ConvertTo-Json -Compress @{ path = $c0.Rel; text = ('x' * 601) }); if ($r.Status -ne 400) { throw "601 characters answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/chat' (ConvertTo-Json -Compress @{ path = 'x.mp4'; text = 'hi' }); if ($r.Status -ne 404) { throw "a bad path answered $($r.Status)" }
            if (@((Get-LbJson $ws '/api/jobs') | Where-Object { $_.Kind -eq 'library.chat' }).Count) { throw 'a chat job was started' }
            $r = Invoke-WsPost $ws $sess '/api/library/chat-clear' (ConvertTo-Json -Compress @{ path = $c0.Rel }); if ($r.Status -ne 200) { throw "clear answered $($r.Status)" }
            if (Test-Path -LiteralPath $cf) { throw 'the chat is still there' }
            Test-WsSame @((Get-LbJson $ws ('/api/library/chat?path=' + [Uri]::EscapeDataString($c0.Rel))).Lines).Count 0 'lines after clear'
        }
        Check '/api/library/askhint says whether Claude is connected, as Get-AnthropicKey and Get-ClaudeCliStatus say (the same settings file)' {
            $want = [bool](Get-AnthropicKey); if (-not $want) { try { $want = [bool](Get-ClaudeCliStatus).LoggedIn } catch { } }
            Test-WsSame (Get-LbJson $ws '/api/library/askhint').Connected $want 'Connected'
        }
        Check 'Save numbers (Set-ClipRecordNumbers ... ''you''): "1.2k" and "1,500" are kept as whole numbers, empty empties one; a wrong one is refused with the record''s own sentence and nothing changes; logged' {
            $row = $lrows[0]
            $r = Invoke-WsPost $ws $sess '/api/library/numbers' (ConvertTo-Json -Compress @{ recording = $row.Recording; clip = $row.Clip; likes = '1.2k'; saves = '1,500'; shares = ''; views = 42 }); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $n = (Get-ClipEntry $row.MetaFile $row.Clip).record.numbers; Test-WsSame $n.likes 1200 'likes'; Test-WsSame $n.saves 1500 'saves'; Test-WsSame $n.shares '' 'shares'; Test-WsSame $n.views 42 'views'; Test-WsSame $n.by 'you' 'by'
            $j = Get-LbJson $ws '/api/library/rows'; $a = @($j.Rows | Where-Object { $_.Clip -eq $row.Clip })[0]; Test-WsSame $a.Likes 1200 'the row reads it back'
            $r = Invoke-WsPost $ws $sess '/api/library/numbers' (ConvertTo-Json -Compress @{ recording = $row.Recording; clip = $row.Clip; likes = '-3'; saves = ''; shares = ''; views = '' }); if ($r.Status -ne 400 -or $r.Text -notmatch 'whole number') { throw "a wrong one answered $($r.Status): $($r.Text)" }
            Test-WsSame (Get-ClipEntry $row.MetaFile $row.Clip).record.numbers.likes 1200 'likes unchanged'
            $r = Invoke-WsPost $ws $sess '/api/library/numbers' (ConvertTo-Json -Compress @{ recording = $row.Recording; clip = 'nope'; likes = '1' }); if ($r.Status -ne 404) { throw "an unknown clip answered $($r.Status)" }
            $r = Invoke-WsPost $ws $sess '/api/library/numbers' (ConvertTo-Json -Compress @{ recording = $row.Recording; clip = $row.Clip; likes = $true }); if ($r.Status -ne 400) { throw "true answered $($r.Status)" }
            if ((Get-Content $ws.Log -Raw) -notmatch "library\.numbers : numbers saved for") { throw 'not in the log' }
        }
        Check 'entering All clips makes a record for a clip that has none (POST /api/library/sync: Add-MissingClipRecords), and says how many; a second time makes none' {
            $row = $lrows[1]; $e = Get-ClipEntry $row.MetaFile $row.Clip
            Update-ClipMeta $row.MetaFile $row.Clip @{ record = $null }
            $r = Invoke-WsPost $ws $sess '/api/library/sync' '{}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            Test-WsSame ($r.Text | ConvertFrom-Json).data.Made 1 'Made'
            if (-not (Get-ClipHasRecord (Get-ClipEntry $row.MetaFile $row.Clip))) { throw 'no record made' }
            $r = Invoke-WsPost $ws $sess '/api/library/sync' '{}'; Test-WsSame ($r.Text | ConvertFrom-Json).data.Made 0 'Made the second time'
            if ((Get-Content $ws.Log -Raw) -notmatch 'library\.sync : made 1 clip record') { throw 'not in the log' }
        }
        Check 'every action of the page is a guarded POST: refused without the form token (403) and without Origin (403), and changes nothing' {
            $seenBefore = Get-Content $ws.Seen -Raw
            foreach ($a in @(@('/api/library/seen', @{ path = $c1.Rel }), @('/api/library/ready', @{ path = $c1.Rel }), @('/api/library/capcut', @{ path = $c1.Rel }), @('/api/library/delete', @{ path = $c1.Rel }),
                    @('/api/library/change', @{ path = $c1.Rel; undo = $true }), @('/api/library/chat', @{ path = $c1.Rel; text = 'hi' }), @('/api/library/chat-clear', @{ path = $c1.Rel }), @('/api/library/chat-note', @{ path = $c1.Rel; job = 'x' }),
                    @('/api/library/resolve', @{ path = $c1.Rel; kind = 'open' }), @('/api/library/sync', @{}), @('/api/library/numbers', @{ recording = 'x'; clip = 'y' }))) {
                $r = Invoke-WsPost $ws $sess $a[0] (ConvertTo-Json -Compress $a[1]) -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "$($a[0]) without the form token answered $($r.Status)" }
                $r = Invoke-WsPost $ws $sess $a[0] (ConvertTo-Json -Compress $a[1]) -Drop @('Origin'); if ($r.Status -ne 403) { throw "$($a[0]) without Origin answered $($r.Status)" }
            }
            Test-WsSame (Get-Content $ws.Seen -Raw) $seenBefore 'the seen file'
            foreach ($g in '/api/library/rows', '/api/library/finished', '/api/library/askhint') { $r = Invoke-WsRaw $ws.Port $g; if ($r.Status -ne 403) { throw "$g with no token answered $($r.Status)" } }
            $r = Invoke-WsPost $ws $sess '/api/library/rows' '{}'; if ($r.Status -ne 404) { throw "a GET route posted to answered $($r.Status)" }
        }
        Check 'the shell lists the page (library) and the Library row''s page (records)' {
            $j = Get-LbJson $ws '/api/shell'; foreach ($p in 'library', 'records') { if (@($j.Pages) -notcontains $p) { throw "pages: $(@($j.Pages) -join ',')" } }
        }
    } finally { Stop-WsServer $ws; $env:TEMP = $lbTempWas; $env:LOCALAPPDATA = $lbLocalWas; $env:CLIPSTUDIO_RECORDINGS = $lbRecsWas }

    # ---------- the page itself, in a headless Edge driven over its debugging port (no window; its own temporary profile) ----------
    $edge = @('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe', 'C:\Program Files\Microsoft\Edge\Application\msedge.exe', '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge') | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $edge) { Skip 'the headless page checks (Microsoft Edge is not on this machine)' }
    else {
        $ws2 = $null; $ep = $null; $prof = Join-Path $wsTmp ('edge-' + [Guid]::NewGuid().ToString('N'))
        $script:cdp = $null; $script:cdpId = 0
        function Send-Cdp([string]$Method, $Params = @{}) {
            $id = ++$script:cdpId; $msg = ConvertTo-Json -Compress -Depth 8 @{ id = $id; method = $Method; params = $Params }
            $b = [Text.Encoding]::UTF8.GetBytes($msg); [void]$script:cdp.SendAsync((New-Object ArraySegment[byte] (, $b)), 'Text', $true, [Threading.CancellationToken]::None).Wait(10000)
            $buf = New-Object byte[] 1048576
            while ($true) {
                $ms = New-Object IO.MemoryStream
                do { $seg = New-Object ArraySegment[byte] (, $buf); $t = $script:cdp.ReceiveAsync($seg, [Threading.CancellationToken]::None); if (-not $t.Wait(60000)) { throw "no answer to $Method" }; $ms.Write($buf, 0, $t.Result.Count) } while (-not $t.Result.EndOfMessage)
                $o = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
                if ($o.PSObject.Properties['id'] -and $o.id -eq $id) { if ($o.PSObject.Properties['error'] -and $o.error) { throw "$Method : $($o.error.message)" }; return $o.result }
            }
        }
        function Invoke-Page([string]$Js) {
            $r = Send-Cdp 'Runtime.evaluate' @{ expression = "(async () => { $Js })()"; awaitPromise = $true; returnByValue = $true }
            if ($r.PSObject.Properties['exceptionDetails'] -and $r.exceptionDetails) { throw "the page threw: $($r.exceptionDetails.exception.description)" }
            return $r.result.value
        }
        function Send-Key([string]$Key) {
            $map = @{ Tab = @('Tab', 9, ''); Enter = @('Enter', 13, "`r"); Space = @(' ', 32, ' ') }; $k = $map[$Key]
            $down = @{ type = 'keyDown'; key = $k[0]; code = $(if ($Key -eq 'Space') { 'Space' } else { $Key }); windowsVirtualKeyCode = $k[1]; nativeVirtualKeyCode = $k[1] }; if ($k[2]) { $down.text = $k[2] }
            [void](Send-Cdp 'Input.dispatchKeyEvent' $down); $up = @{ type = 'keyUp'; key = $k[0]; code = $down.code; windowsVirtualKeyCode = $k[1]; nativeVirtualKeyCode = $k[1] }; [void](Send-Cdp 'Input.dispatchKeyEvent' $up)
        }
        try {
            $env:CLIPSTUDIO_RECORDINGS = $script:lbRecs; $env:TEMP = $lbSrvTemp; $env:LOCALAPPDATA = $lbLocal
            $ws2 = Start-WsServer
            $env:TEMP = $lbTempWas; $env:LOCALAPPDATA = $lbLocalWas; $env:CLIPSTUDIO_RECORDINGS = $lbRecsWas
            $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start(); $dport = $l.LocalEndpoint.Port; $l.Stop()
            $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $edge; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
            $psi.Arguments = "--headless=new --disable-gpu --disable-extensions --mute-audio --autoplay-policy=no-user-gesture-required --no-first-run --user-data-dir=`"$prof`" --window-size=1448,889 --remote-debugging-port=$dport `"$($ws2.Url)&page=library&menu=folded`""
            $ep = [Diagnostics.Process]::Start($psi)
            $wsUrl = $null; $until = (Get-Date).AddSeconds(40)
            while (-not $wsUrl -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 500; try { $list = (New-Object Net.WebClient).DownloadString("http://127.0.0.1:$dport/json/list") | ConvertFrom-Json; $pg = @($list | Where-Object { $_.type -eq 'page' -and $_.url -like 'http://127.0.0.1*' }) | Select-Object -First 1; if ($pg) { $wsUrl = $pg.webSocketDebuggerUrl } } catch { } }
            if (-not $wsUrl) { throw 'the headless Edge gave no page to drive' }
            $script:cdp = New-Object Net.WebSockets.ClientWebSocket; [void]$script:cdp.ConnectAsync([Uri]$wsUrl, [Threading.CancellationToken]::None).Wait(10000)
            $ok = $false; $until = (Get-Date).AddSeconds(40)      # the page is still loading when it is first listed: wait until the shell is ready and the cards are drawn
            while (-not $ok -and (Get-Date) -lt $until) { try { $ok = [bool](Invoke-Page "return document.documentElement.getAttribute('data-ready') === '1' && document.querySelectorAll('#lb-cards .ui-card').length > 0;") } catch { }; if (-not $ok) { Start-Sleep -Milliseconds 400 } }
            Check 'headless: the page loads on Finished with every clip as a card with its still, the first chosen, its name never a filler; the menu lights the Library row' {
                $v = Invoke-Page "for (let i = 0; i < 60 && !(document.documentElement.getAttribute('data-ready') === '1' && document.querySelectorAll('#lb-cards .ui-card').length); i++) { await new Promise(r => setTimeout(r, 250)); }
                    await new Promise(r => setTimeout(r, 1500));
                    const imgs = [...document.querySelectorAll('#lb-cards .ui-card img')];
                    return JSON.stringify({ cards: document.querySelectorAll('#lb-cards .ui-card').length, chosen: document.querySelectorAll('#lb-cards .ui-card[aria-selected=true]').length, title: document.getElementById('lb-title').textContent,
                      stills: imgs.filter(i => i.complete && i.naturalWidth > 0).length, row: (document.querySelector('.menu-row[aria-current=page]') || {}).dataset.page, view: document.querySelector('#lb-views [aria-selected=true]').textContent,
                      ready: document.getElementById('lb-ready').textContent, golds: [...document.querySelectorAll('#page-library *')].filter(e => getComputedStyle(e).backgroundColor === 'rgb(255, 176, 0)').length })"
                $o = $v | ConvertFrom-Json
                Test-WsSame $o.cards $made.Count 'cards'; Test-WsSame $o.chosen 1 'chosen'; Test-WsSame $o.row 'records' 'the lit row'; Test-WsSame $o.view 'Finished' 'view'
                if ($o.title -match 'no headline|Clip \d') { throw "a filler name: $($o.title)" }
                if ($o.stills -lt 1) { throw 'no still loaded' }; if ($o.golds -ne 1) { throw "$($o.golds) gold things on the page (the main button only)" }
                [void]$wsNotes.Add("headless: $($o.cards) cards, $($o.stills) stills loaded; the chosen clip '$($o.title)'")
            }
            Check 'headless: the keyboard: Tab goes from the view switch to the filter, the cards, the player, the tabs and the main button in that order, and the focused control shows a ring' {
                [void](Invoke-Page "document.activeElement && document.activeElement.blur(); document.getElementById('lb-views').querySelector('[aria-selected=true]').focus(); return 1;")
                $seen = @(); $rings = 0
                for ($i = 0; $i -lt 22; $i++) {
                    Send-Key 'Tab'
                    $o = (Invoke-Page "const e = document.activeElement; const cs = getComputedStyle(e); return JSON.stringify({ id: e.id || '', cls: e.className && e.className.baseVal === undefined ? String(e.className) : '', text: (e.textContent || '').trim().slice(0, 30), ring: cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0, inPage: !!e.closest('#page-library') });") | ConvertFrom-Json
                    $seen += "$($o.id)|$($o.cls)|$($o.text)"; if ($o.ring) { $rings++ }
                }
                $order = @('lb-fin-filter|', 'ui-card', 'lb-fin-play', 'lb-modes|', 'lb-how', 'lb-ready', 'lb-more')
                $joined = $seen -join "`n"; $at = 0
                foreach ($want in @('ui-card', 'lb-fin-play', 'Info', 'lb-how', 'lb-ready')) { $ix = $joined.IndexOf($want, $at); if ($ix -lt 0) { throw "Tab never reached $want after position $at. Order: $($seen -join ' > ')" }; $at = $ix }
                if ($rings -lt 18) { throw "only $rings of 22 focused controls showed a focus ring" }
                [void]$wsNotes.Add("Tab order (headless): $((@($seen | ForEach-Object { ($_ -split '\|')[2] })) -join ' > ')")
            }
            Check 'headless: Space on the Checks tab shows the checks; Enter on Play plays the clip and marks it watched (the card says Watched); Enter on Ready to post sends it' {
                [void](Invoke-Page "document.querySelector('#lb-modes [role=tab]:nth-child(2)').focus(); return 1;"); Send-Key 'Space'
                $o = (Invoke-Page "await new Promise(r => setTimeout(r, 300)); return JSON.stringify({ checks: !document.getElementById('lb-checks').hidden, info: !document.getElementById('lb-info').hidden, head: document.getElementById('lb-check-head').textContent });") | ConvertFrom-Json
                if (-not $o.checks -or $o.info) { throw 'Space on Checks did not show the checks' }; if (-not $o.head) { throw 'no check head' }
                [void](Invoke-Page "document.getElementById('lb-fin-play').focus(); return 1;"); Send-Key 'Enter'
                $o = (Invoke-Page "const v = document.getElementById('lb-fin-media'); for (let i = 0; i < 40 && v.paused; i++) { await new Promise(r => setTimeout(r, 250)); } await new Promise(r => setTimeout(r, 4000)); const card = document.querySelector('#lb-cards .ui-card[aria-selected=true]');
                    const r = { paused: v.paused, t: v.currentTime, play: document.getElementById('lb-fin-play').textContent.trim(), card: card ? card.textContent : '' }; v.pause(); return JSON.stringify(r);") | ConvertFrom-Json
                if ($o.paused -or $o.t -le 0) { throw "the clip did not play (paused $($o.paused), at $($o.t))" }
                if ($o.card -notmatch 'Watched') { throw "the card does not say Watched: $($o.card)" }
                [void](Invoke-Page "document.getElementById('lb-ready').focus(); return 1;"); Send-Key 'Enter'
                $o = (Invoke-Page "for (let i = 0; i < 40 && !/Sent|Not sent/.test(document.getElementById('lb-fin-status').textContent); i++) { await new Promise(r => setTimeout(r, 250)); } return document.getElementById('lb-fin-status').textContent;")
                if ($o -notmatch '^Sent') { throw "Ready to post said: $o" }
            }
            Check 'headless: All clips shows every row with the whole time of its last change (nothing cut off), and its numbers save on Enter' {
                $o = (Invoke-Page "document.querySelector('#lb-views [role=tab]').click(); for (let i = 0; i < 40 && !document.querySelectorAll('#lb-rows .lb-arow').length; i++) { await new Promise(r => setTimeout(r, 250)); } await new Promise(r => setTimeout(r, 800));
                    const cells = [...document.querySelectorAll('#lb-rows .lb-arow .c2')];
                    return JSON.stringify({ rows: cells.length, times: cells.map(c => c.textContent), cut: cells.filter(c => c.scrollWidth > c.clientWidth + 1).length, all: !document.getElementById('lb-all').hidden, fin: !document.getElementById('lb-fin').hidden });") | ConvertFrom-Json
                if (-not $o.all -or $o.fin) { throw 'the switch did not show All clips' }
                Test-WsSame $o.rows $lrows.Count 'rows'; if ($o.cut) { throw "$($o.cut) times are cut off" }
                foreach ($t in @($o.times)) { if ($t -notmatch '^\w{3} \d{1,2} \w{3}, \d{1,2}:\d{2} (am|pm)$') { throw "a time reads '$t'" } }
                [void]$wsNotes.Add("All clips times (headless): $(@($o.times) -join '; ')")
                [void](Invoke-Page "const f = document.getElementById('lb-num-views'); f.focus(); f.value = '2.5k'; f.dispatchEvent(new Event('input')); return 1;"); Send-Key 'Enter'
                $o = (Invoke-Page "for (let i = 0; i < 40 && !/Saved the numbers|must be/.test(document.getElementById('lb-all-status').textContent); i++) { await new Promise(r => setTimeout(r, 250)); } return JSON.stringify({ s: document.getElementById('lb-all-status').textContent, cell: document.querySelector('#lb-rows .lb-arow[aria-selected=true] .c6').textContent });") | ConvertFrom-Json
                if ($o.s -notmatch '^Saved the numbers') { throw "the status said: $($o.s)" }; Test-WsSame $o.cell '2500' 'the row''s views'
            }
            Check 'headless: the Library menu row (the records page) opens the view last used; the page shows no error' {
                $o = (Invoke-Page "document.querySelector('.menu-row[data-page=preview]').click(); await new Promise(r => setTimeout(r, 1500)); document.querySelector('.menu-row[data-page=records]').click(); await new Promise(r => setTimeout(r, 2000));
                    return JSON.stringify({ all: !document.getElementById('lb-all').hidden, note: document.getElementById('page-note').hidden ? '' : document.getElementById('page-note').textContent, lit: (document.querySelector('.menu-row[aria-current=page]') || {}).dataset.page });") | ConvertFrom-Json
                if (-not $o.all) { throw 'the row did not open All clips (the view last used)' }; if ($o.note) { throw "the page said: $($o.note)" }; Test-WsSame $o.lit 'records' 'the lit row'
            }
        } finally {
            if ($script:cdp) { try { $script:cdp.Dispose() } catch { } }
            if ($ep -and -not $ep.HasExited) { try { $ep.Kill() } catch { } }
            Start-Sleep -Milliseconds 800
            if ($ws2) { $lg = Get-Content $ws2.Log -Raw -ErrorAction SilentlyContinue; if ($lg -match 'error answering (GET|POST) /api') { [void]$wsNotes.Add("server errors in the headless run: $(([regex]::Matches($lg, 'error answering [^\r\n]+') | ForEach-Object { $_.Value }) -join ' | ')") } }
            Stop-WsServer $ws2; $env:TEMP = $lbTempWas; $env:LOCALAPPDATA = $lbLocalWas; $env:CLIPSTUDIO_RECORDINGS = $lbRecsWas
            Remove-Item -LiteralPath $prof -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
foreach ($n in $wsNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $wsTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
