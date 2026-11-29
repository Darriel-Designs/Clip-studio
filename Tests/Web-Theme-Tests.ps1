# The looks a picker offers and the save it calls (Routes\shell.ps1 GET /api/shell/looks, POST /api/shell/look: Skin-Picker.ps1's list and Save-SkinChoice, Theme.ps1's colours),
# and the Preview's song blocks worded from the model's Part (Preview-Model.ps1, Routes\preview.ps1, Web\pages\preview: "Song: hook", no middle dot, no label taken apart).
# Every server here has its own settings.json, seen-clips.json and log in a temp folder; the app's own files are never read or written. The page check drives headless Microsoft
# Edge through its DevTools port with its own temporary profile; no window is shown. No look is worn by anything here: a look saved is only a key in the temp settings.json.
# Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Theme-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Theme-Tests.ps1
# ASCII-only source.
$thAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($thAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The looks and the Preview's block words (PowerShell $($PSVersionTable.PSVersion)):"

$thRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$thTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-theme-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $thTmp)
$thNotes = New-Object Collections.ArrayList

# ---------- the frame (copied from Tests\Web-Socials-Tests.ps1, with this file's own names) ----------
function Invoke-ThRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
    $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = $TimeoutMs; $c.SendTimeout = 10000
    $c.Connect([Net.IPAddress]::Loopback, $Port)
    try {
        $s = $c.GetStream()
        $h = $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$Port" })
        $lines = @("$Method $Path HTTP/1.1", "Host: $h", 'Connection: close')
        foreach ($k in $Headers.Keys) { $lines += "${k}: $($Headers[$k])" }
        $bb = $(if ($null -ne $SendBody) { [Text.Encoding]::UTF8.GetBytes($SendBody) } else { New-Object byte[] 0 })
        if ($Method -notin 'GET', 'HEAD' -or $bb.Length) { $lines += "Content-Length: $($bb.Length)" }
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
function Start-ThServer([string]$Recs = $thRecs) {
    $exe = (Get-Process -Id $PID).Path; $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $thTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{"menu":"folded","keepMe":"yes"}')
    $seen = Join-Path $thTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $thTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $root 'Serve-ClipStudio.ps1'), '-PrintUrl', '-Recordings', $Recs, '-Instance', "theme-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-TestHooks')
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result -or -not $t.Result.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $u = [Uri]$t.Result.Substring(4)
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = ($u.Query -replace '^\?t=', ''); Url = $t.Result.Substring(4); Settings = $set; Log = $log }
}
function Stop-ThServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-ThSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-ThSession($s) {
    $r = Invoke-ThRaw $s.Port ('/?t=' + $s.Token); if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-ThPost($s, $sess, [string]$Path, [string]$Json = '{}', [string[]]$Drop = @()) {
    $h = @{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Drop) { $h.Remove($k) }
    return (Invoke-ThRaw $s.Port $Path $h 'POST' '' $Json)
}

# ---------- the engine, in this process ----------
if (-not (Get-Command Get-SkinPick -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Theme.ps1'); . (Join-Path $root 'Skin-Picker.ps1') }
if (-not (Get-Command Get-PreviewModel -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Clip-Record.ps1'); . (Join-Path $root 'Preview-Model.ps1') }
if (-not (Get-Command Test-ClipIsWindows -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Platform.ps1') }
# Routes\shell.ps1's own functions, without its routes: a stand-in Register-ClipRoute in a child scope takes the registrations and does nothing with them.
$thShellFns = & {
    function Register-ClipRoute { }
    . (Join-Path $root 'Routes\shell.ps1')
    @{ Colour = ${function:ConvertTo-ShellColour}; Looks = ${function:Get-ShellLooks} }
}
Set-Item function:ConvertTo-ShellColour $thShellFns.Colour; Set-Item function:Get-ShellLooks $thShellFns.Looks

Check 'a colour of the app''s is written as a page writes it: #RRGGBB when solid, rgba() when see-through, nothing for what is not a colour' {
    Test-ThSame (ConvertTo-ShellColour '#FFFFB000') '#FFB000' 'solid'; Test-ThSame (ConvertTo-ShellColour '#ff6d4aff') '#6D4AFF' 'lower case'
    Test-ThSame (ConvertTo-ShellColour '#1FFFFFFF') 'rgba(255, 255, 255, 0.122)' 'see-through'; Test-ThSame (ConvertTo-ShellColour '#00000000') 'rgba(0, 0, 0, 0)' 'clear'
    foreach ($bad in '', 'red', '#FFF', '#FFB000', '<GradientStop/>', '#GG000000') { Test-ThSame (ConvertTo-ShellColour $bad) '' "not a colour: $bad" }
}
Check 'the looks are the app''s own picker''s, in its order, each with its colours from Get-ClipTheme; the saved one is marked; Control room when none is saved' {
    $was = $script:SettingsFile; $script:SettingsFile = Join-Path $thTmp 'inproc-settings.json'; [IO.File]::WriteAllText($script:SettingsFile, '{}')
    try {
        $l = Get-ShellLooks
        Test-ThSame (@($l.Looks | ForEach-Object { $_.Name }) -join ',') (@($script:SkinList | ForEach-Object { $_.Name }) -join ',') 'names'
        Test-ThSame (@($l.Looks | ForEach-Object { $_.Label }) -join ',') (@($script:SkinList | ForEach-Object { $_.Label }) -join ',') 'labels'
        Test-ThSame $l.Saved 'controlroom' 'saved'; Test-ThSame (@($l.Looks | Where-Object { $_.Saved }) | ForEach-Object { $_.Name }) 'controlroom' 'marked'; Test-ThSame $l.Worn 'controlroom' 'worn'
        foreach ($x in $l.Looks) { $t = Get-ClipTheme $x.Name; foreach ($p in @(@('Page', 'Bottom'), @('Panel', 'Group'), @('Text', 'Text'), @('Sub', 'Sub'), @('Accent', 'Accent'), @('Main', 'Main'), @('MainText', 'MainText'), @('On', 'On'))) { Test-ThSame $x.Colours[$p[0]] (ConvertTo-ShellColour $t[$p[1]]) "$($x.Name) $($p[0])"; if (-not $x.Colours[$p[0]]) { throw "$($x.Name) has no $($p[0]) colour" } } }
        Test-ThSame (@($l.Looks | Where-Object { $_.Name -eq 'controlroom' })[0].Colours.Accent) '#FFB000' 'Control room gold'
        Save-SkinChoice 'forest' | Out-Null; Test-ThSame (Get-ShellLooks).Saved 'forest' 'saved after a save'
    } finally { $script:SettingsFile = $was }
}
Check 'on a machine with no Windows app (a pretend Mac: Test-ClipIsWindows answers no) the looks say so in plain words, and Windows says where the look is worn' {
    $l = Get-ShellLooks; if (Test-ClipIsWindows) { Test-ThSame $l.Applies 'windows' 'Applies on Windows'; if ($l.Said -notmatch 'Windows app') { throw $l.Said } }
    $real = ${function:Test-ClipIsWindows}
    try {
        Set-Item function:Test-ClipIsWindows { return $false }
        $m = Get-ShellLooks; Test-ThSame $m.Applies 'none' 'Applies'; if (-not $m.Said.StartsWith('Not available on this machine:')) { throw "said: $($m.Said)" }
        Test-ThSame @($m.Looks).Count @($script:SkinList).Count 'the list is still there to see'
    } finally { Set-Item function:Test-ClipIsWindows $real }
}

if (-not (Test-Path -LiteralPath $thRecs)) { Skip "the looks' and the Preview's live checks (the test recordings folder $thRecs is not on this machine)" }
else {
    $ts = $null
    try {
        $ts = Start-ThServer; $tokH = @{ 'X-Clip-Token' = $ts.Token }; $sess = Get-ThSession $ts
        $get = { param([string]$p) $r = Invoke-ThRaw $ts.Port $p $tokH; if ($r.Status -ne 200) { throw "$p answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }

        Check 'GET /api/shell/looks equals Get-ShellLooks over the server''s own settings: every look, its label and colours, the saved one, the question' {
            $j = & $get '/api/shell/looks'
            $was = $script:SettingsFile; $script:SettingsFile = $ts.Settings; try { $l = Get-ShellLooks } finally { $script:SettingsFile = $was }
            Test-ThSame @($j.Looks).Count @($l.Looks).Count 'count'
            for ($i = 0; $i -lt @($l.Looks).Count; $i++) { $a = @($j.Looks)[$i]; $b = @($l.Looks)[$i]; Test-ThSame $a.Name $b.Name "look $i"; Test-ThSame $a.Label $b.Label "label $i"; Test-ThSame $a.Saved $b.Saved "saved $i"; foreach ($k in $b.Colours.Keys) { Test-ThSame $a.Colours.$k $b.Colours[$k] "look $i $k" } }
            Test-ThSame $j.Saved 'controlroom' 'Saved'; Test-ThSame $j.Ask $true 'Ask'; Test-ThSame $j.Worn 'controlroom' 'Worn'; Test-ThSame $j.Applies $l.Applies 'Applies'; Test-ThSame $j.Said $l.Said 'Said'
        }
        Check 'POST /api/shell/look saves the look with Save-SkinChoice (settings.json ''skin''), keeps every other key, answers the new list and a plain line, and logs what changed' {
            $r = Invoke-ThPost $ts $sess '/api/shell/look' '{"look":"violet"}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $s = [IO.File]::ReadAllText($ts.Settings) | ConvertFrom-Json; Test-ThSame $s.skin 'violet' 'skin'; Test-ThSame $s.keepMe 'yes' 'another key kept'; Test-ThSame $s.menu 'folded' 'the fold kept'
            $d = ($r.Text | ConvertFrom-Json).data; Test-ThSame $d.Looks.Saved 'violet' 'the new list'; [void]$thNotes.Add("saved a look: $($d.Said)")
            if ($d.Said -notmatch '^Saved: Violet\.') { throw "said: $($d.Said)" }
            if ((Get-Content $ts.Log -Raw) -notmatch [regex]::Escape("[web] shell.look : the look: controlroom -> violet (settings.json 'skin')")) { throw 'the save is not in the log' }
            $r2 = Invoke-ThPost $ts $sess '/api/shell/look' '{"look":"violet"}'; Test-ThSame $r2.Status 200 'the same look again'; if ((($r2.Text | ConvertFrom-Json).data.Said) -notmatch 'already') { throw 'the same look again does not say so' }
            Test-ThSame ([regex]::Matches((Get-Content $ts.Log -Raw), 'shell\.look : the look').Count) 1 'the same look again is not logged as a change'
            Test-ThSame (& $get '/api/shell/looks').Saved 'violet' 'read back'
        }
        Check 'POST /api/shell/look refuses what is not an offered look (400) and writes nothing: a name not offered (ocean, which Theme.ps1 still knows), a wrong case, a number, an extra field, no object' {
            $before = [IO.File]::ReadAllText($ts.Settings)
            foreach ($b in '{"look":"ocean"}', '{"look":"Violet"}', '{"look":"nope"}', '{"look":3}', '{"look":"forest","ask":false}', '{}', '[1]', '"forest"', '{"look":""}') { $r = Invoke-ThPost $ts $sess '/api/shell/look' $b; if ($r.Status -ne 400) { throw "$b answered $($r.Status)" } }
            Test-ThSame ([IO.File]::ReadAllText($ts.Settings)) $before 'settings.json unchanged'
        }
        Check 'the font set and the accent (L5): saved by the same route as keys fontSet and accent, any of the three at once, the lists and the footer line answered, a wrong name refuses the whole request and writes nothing' {
            Test-ThSame (& $get '/api/shell/looks').Foot 'Look: Violet' 'with the default type the footer names the look and nothing more'
            $r = Invoke-ThPost $ts $sess '/api/shell/look' '{"fonts":"archivo","accent":"cherry"}'; if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $s = [IO.File]::ReadAllText($ts.Settings) | ConvertFrom-Json; Test-ThSame $s.fontSet 'archivo' 'fontSet'; Test-ThSame $s.accent 'cherry' 'accent'; Test-ThSame $s.skin 'violet' 'the look kept'; Test-ThSame $s.keepMe 'yes' 'another key kept'
            $d = ($r.Text | ConvertFrom-Json).data; Test-ThSame $d.Looks.FontSet 'archivo' 'list FontSet'; Test-ThSame $d.Looks.Accent 'cherry' 'list Accent'; Test-ThSame $d.Looks.Worn 'violet' 'Worn is the saved look'; Test-ThSame $d.Looks.Foot 'Look: Violet, set A' 'Foot'
            Test-ThSame (@($d.Looks.FontSets | ForEach-Object { $_.Name }) -join ',') 'a,archivo,bricolage,schibsted' 'font sets'; Test-ThSame (@($d.Looks.Accents | ForEach-Object { $_.Name }) -join ',') 'own,violet,violetgold,violetpeach,forest,cherry,galactic' 'accents'
            $before = [IO.File]::ReadAllText($ts.Settings)
            foreach ($b in '{"fonts":"d"}', '{"fonts":"b"}', '{"fonts":"B"}', '{"accent":"gold"}', '{"look":"forest","fonts":"z"}', '{"fonts":3}', '{"accent":""}') { $r = Invoke-ThPost $ts $sess '/api/shell/look' $b; if ($r.Status -ne 400) { throw "$b answered $($r.Status)" } }
            Test-ThSame ([IO.File]::ReadAllText($ts.Settings)) $before 'settings.json unchanged'
            $r = Invoke-ThPost $ts $sess '/api/shell/look' '{"fonts":"archivo","accent":"cherry"}'; Test-ThSame $r.Status 200 'the same again'; if ((($r.Text | ConvertFrom-Json).data.Said) -notmatch 'already') { throw 'the same again does not say so' }
        }
        Check 'every font set and accent the server offers has its block in ui.css with the same colours, and every look its own block; only faces in Fonts\ are named' {
            $css = [IO.File]::ReadAllText((Join-Path $root 'Web\ui\ui.css'))
            foreach ($a in $script:AccentList) { if (-not $a.Accent) { continue }; $m = [regex]::Match($css, 'html\[data-accent="' + $a.Name + '"\]\s*\{[^}]*\}'); if (-not $m.Success) { throw "no css block for accent $($a.Name)" }; foreach ($c in $a.Accent, $a.Main) { if ($m.Value -notmatch [regex]::Escape($c)) { throw "accent $($a.Name): $c is not in its block" } } }
            foreach ($f in $script:FontSetList) { if ($f.Name -ne 'a' -and $css -notmatch ('html\[data-fonts="' + $f.Name + '"\]')) { throw "no css block for font set $($f.Name)" } }
            foreach ($k in $script:SkinList) { if ($k.Name -ne 'controlroom' -and $css -notmatch ('html\[data-skin="' + $k.Name + '"\]')) { throw "no css block for look $($k.Name)" } }
            $fonts = @(Get-ChildItem (Join-Path $root 'Fonts') -Filter *.ttf | ForEach-Object { $_.Name })
            foreach ($f in $script:FontSetList) { foreach ($face in $f.Face, $f.Mono) { $n = $face -replace ' ', ''; if (-not @($fonts | Where-Object { $_ -like "$n*" }).Count) { throw "$face is not in Fonts\" } } }
        }
        Check 'POST /api/shell/look is guarded: refused without the anti-forgery token or without Origin (403); settings.json unchanged' {
            $before = [IO.File]::ReadAllText($ts.Settings)
            foreach ($d in 'X-Clip-Form', 'Origin') { $r = Invoke-ThPost $ts $sess '/api/shell/look' '{"look":"forest"}' @($d); if ($r.Status -ne 403) { throw "without $d answered $($r.Status)" } }
            Test-ThSame ([IO.File]::ReadAllText($ts.Settings)) $before 'settings.json unchanged'
        }

        # ---------- the Preview's song blocks ----------
        $pv = & $get '/api/preview'; $songAt = -1; $songPart = ''
        for ($k = 0; $k -lt [int]$pv.Count -and $songAt -lt 0; $k++) { $c = (& $get "/api/preview?clip=$k").Clip; if ($c.Timeline) { foreach ($r in @($c.Timeline.Rects)) { if ($r.Kind -eq 'song' -and $r.Part) { $songAt = $k; $songPart = [string]$r.Part; break } } } }
        Check '/api/preview gives every block and every timeline rect its Part as the model has it, and no label carries a middle dot' {
            if ([int]$pv.Count -lt 1) { throw 'the test recordings have no finished clip' }
            for ($k = 0; $k -lt [int]$pv.Count; $k++) {
                $c = (& $get "/api/preview?clip=$k").Clip
                foreach ($b in @($c.Blocks)) { if (([string]$b.Label).Contains([string][char]0xB7)) { throw "clip $k : a label with a middle dot: $($b.Label)" }; if ($b.Kind -eq 'song' -and $b.Part -and $b.Label -cne ('SONG, ' + ([string]$b.Part).ToUpper())) { throw "clip $k : label $($b.Label) and part $($b.Part)" }; if ($b.Kind -ne 'song' -and $b.Part) { throw "clip $k : a talk block with a part" } }
                if ($c.Timeline) { $i = 0; foreach ($r in @($c.Timeline.Rects)) { Test-ThSame $r.Part @($c.Blocks)[$i].Part "clip $k rect $i Part"; $i++ } }
            }
            [void]$thNotes.Add($(if ($songAt -ge 0) { "clip $songAt has a song block with the part '$songPart'" } else { 'no clip in the test recordings has a song block with a named part' }))
        }
    } finally { Stop-ThServer $ts }
}

# ---------- the Preview page's song blocks, on a made-up recording (one 12 s clip whose record names the song part 'hook'; made with ffmpeg in the temp folder) ----------
if (-not $script:WebEdgeExe) { . (Join-Path $PSScriptRoot 'Web-Cdp.ps1') }
$thFf = $null; try { $thFf = Get-ClipFfmpeg } catch { $thFf = $null }
if (-not $thFf) { Skip "the Preview page's block words (no ffmpeg on this machine to make the made-up clip)" }
elseif (-not $script:WebEdgeExe) { Skip "the Preview page's block words (Microsoft Edge is not on this PC)" }
else {
    $fxRecs = Join-Path $thTmp 'recs'; $fxRec = '2026-11-20 10-00-00'; $fxBase = "$fxRec highlight 01 at 0-09-47"
    $fxFm = Join-Path $fxRecs "Highlights\$fxRec\Formatted"; [void](New-Item -ItemType Directory -Force $fxFm)
    [void](Invoke-ClipFfmpeg $thFf @('-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=270x480:rate=30:duration=12', '-f', 'lavfi', '-i', 'sine=frequency=330:duration=12', '-t', '12', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest', (Join-Path $fxFm "$fxBase mix 9x16.mp4")) 'Normal')
    $fxE = [pscustomobject]@{ clip = $fxBase; title = 'Made up'
        moment = [pscustomobject]@{ songSpan = [pscustomobject]@{ start = 587.0; end = 595.5; seconds = 8.5; by = 'measured'; opens = 'hook line'; line = 'made up'; part = 'hook' }; pieces = @(); songSeconds = 7.5; songShare = 0.63; length = 12 }
        map_mix = [pscustomobject]@{ s0 = 0; e = 13; T0 = 0; cuts = @([pscustomobject]@{ from = 7; to = 8 }) }
        record = [pscustomobject]@{ v = 1; rev = 1; made = '2026-11-20 11:00:00'; how = 'new'; fps = 30; stage = 'built'; stageWhen = '2026-11-20 11:00:00'; stageBy = 'the app'; stageWhy = 'made up'; versions = @(); built = @() } }
    [IO.File]::WriteAllText((Join-Path $fxRecs "Highlights\$fxRec\clips.json"), (ConvertTo-Json -InputObject @($fxE) -Depth 12), (New-Object Text.UTF8Encoding($false)))
    $tp = $null; $ed = $null
    try {
        $tp = Start-ThServer $fxRecs; $tpH = @{ 'X-Clip-Token' = $tp.Token }
        $c = ((Invoke-ThRaw $tp.Port '/api/preview?clip=0' $tpH).Text | ConvertFrom-Json).Clip
        Check 'the made-up clip''s song block comes through /api/preview as the model gives it: label "SONG, HOOK", Part "hook", on the block and its timeline rect' {
            $sb = @($c.Blocks | Where-Object { $_.Kind -eq 'song' }); if (-not $sb.Count) { throw "no song block: $(@($c.Blocks | ForEach-Object { $_.Kind }) -join ',')" }
            Test-ThSame $sb[0].Label 'SONG, HOOK' 'label'; Test-ThSame $sb[0].Part 'hook' 'Part'
            Test-ThSame (@($c.Timeline.Rects | Where-Object { $_.Kind -eq 'song' })[0].Part) 'hook' 'rect Part'
        }
        $ed = Start-WebEdge ($tp.Url + '&page=preview&menu=folded') -TmpDir $thTmp; Wait-WebReady $ed 'preview' 60
        Check 'the Preview page words the song block from its Part ("Song: hook") and the talk block "You": no middle dot, no label taken apart' {
            $w = Invoke-WebJsBody $ed "for (var i = 0; i < 60 && !document.querySelector('#page-preview .block.song span'); i++) { await new Promise(function (r) { setTimeout(r, 100); }); } return Array.prototype.map.call(document.querySelectorAll('#page-preview .block span'), function (s) { return (s.parentNode.classList.contains('song') ? 'song=' : 'you=') + s.textContent; });"
            [void]$thNotes.Add("the page's blocks: $(@($w) -join ' | ')")
            if (-not (@($w) -contains 'song=Song: hook')) { throw "no block reads Song: hook : $(@($w) -join ' | ')" }
            foreach ($x in @($w)) { if ($x -notmatch '^(song=Song(: .+)?|you=You)$') { throw "a block reads: $x" } }
        }
    } finally { Stop-WebEdge $ed; Stop-ThServer $tp }
}

if (Test-Path -LiteralPath $thTmp) { Remove-Item -LiteralPath $thTmp -Recurse -Force -ErrorAction SilentlyContinue }
foreach ($n in $thNotes) { Write-Output "  measured: $n" }
if ($thAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
