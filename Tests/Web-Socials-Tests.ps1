# The My socials page as a local web page (Routes\socials.ps1, Web\pages\socials): its data against Common.ps1's own functions, its one action (Save) read back from the file,
# its refusals and guards, and a headless probe of the page itself. Every server here has its own settings.json, seen-clips.json, log AND socials.json in a temp folder
# (the server's -Seam SocialsFile=<file>, which sets the engine's own CLIP_SOCIALS_FILE): the app's socials.json is never read or written.
# The probe drives headless Microsoft Edge through its DevTools port (real key presses: Tab, Enter, Space), with its own temporary profile; no window is shown.
# Runs on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Socials-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Socials-Tests.ps1
# ASCII-only source.
$wsAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wsAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "My socials as a local web page (PowerShell $($PSVersionTable.PSVersion)):"

$soRecs = $(if ($env:CLIPSTUDIO_WEB_TEST_RECS) { $env:CLIPSTUDIO_WEB_TEST_RECS } else { 'D:\Projects\clip-studio-skin-fresh-recs' })
$soServer = Join-Path $root 'Serve-ClipStudio.ps1'
$soTmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-socials-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Force $soTmp)
$soNotes = New-Object Collections.ArrayList

# ---------- the frame (copied from Tests\Web-Shell-Tests.ps1, with this file's own names) ----------
function Invoke-SoRaw([int]$Port, [string]$Path, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$HostHeader = '', [string]$SendBody = $null, [int]$TimeoutMs = 60000) {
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
function Start-SoServer([string[]]$More = @()) {
    $exe = (Get-Process -Id $PID).Path
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $set = Join-Path $soTmp "settings-$tag.json"; [IO.File]::WriteAllText($set, '{}')
    $seen = Join-Path $soTmp "seen-$tag.json"; [IO.File]::WriteAllText($seen, '{}')
    $log = Join-Path $soTmp "log-$tag.log"
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $soServer, '-PrintUrl', '-Recordings', $soRecs, '-Instance', "test-$tag", '-SettingsFile', $set, '-SeenFile', $seen, '-LogFile', $log, '-TestHooks', '-Seam', "SocialsFile=$soFile") + $More
    $psi.Arguments = ($argv | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $t = $p.StandardOutput.ReadLineAsync(); if (-not $t.Wait(90000) -or -not $t.Result) { try { $p.Kill() } catch { }; throw "the server did not start: $($t.Result) $(if ($errTask.Wait(3000)) { $errTask.Result })" }
    $first = $t.Result
    if (-not $first.StartsWith('URL ')) { try { $p.Kill() } catch { }; throw "the server did not start: $first" }
    $u = [Uri]$first.Substring(4); $tok = ($u.Query -replace '^\?t=', '')
    return [pscustomobject]@{ Process = $p; Port = $u.Port; Token = $tok; Url = $first.Substring(4); Settings = $set; Seen = $seen; Log = $log }
}
function Stop-SoServer($s) { if ($s -and $s.Process -and -not $s.Process.HasExited) { try { $s.Process.Kill(); [void]$s.Process.WaitForExit(5000) } catch { } } }
function Test-SoSame($a, $b, [string]$what) { if ("$a" -cne "$b") { throw "$what : got '$a', wanted '$b'" } }
function Get-SoSession($s) {
    $r = Invoke-SoRaw $s.Port ('/?t=' + $s.Token)
    if ($r.Status -ne 200) { throw "the page answered $($r.Status)" }
    $m = [regex]::Match($r.Text, '<meta name="cs-form" content="([0-9a-f]{64})">'); if (-not $m.Success) { throw 'the page carries no anti-forgery token' }
    return [pscustomobject]@{ Cookie = "cs_token=$($s.Token)"; Form = $m.Groups[1].Value; Origin = "http://127.0.0.1:$($s.Port)" }
}
function Invoke-SoPost($s, $sess, [string]$Path, [string]$Json = '{}', [hashtable]$Change = @{}, [string[]]$Drop = @()) {
    $h = [ordered]@{ Cookie = $sess.Cookie; Origin = $sess.Origin; 'X-Clip-Form' = $sess.Form; 'Content-Type' = 'application/json' }
    foreach ($k in $Change.Keys) { $h[$k] = $Change[$k] }
    foreach ($k in $Drop) { $h.Remove($k) }
    $ht = @{}; foreach ($k in $h.Keys) { $ht[$k] = $h[$k] }
    return (Invoke-SoRaw $s.Port $Path $ht 'POST' '' $Json)
}

# ---------- headless Edge: the one shared driver (Tests\Web-Cdp.ps1) ----------
. (Join-Path $PSScriptRoot 'Web-Cdp.ps1')
$SoEdgeExe = $script:WebEdgeExe
function Start-SoEdge([string]$Url) { return (Start-WebEdge $Url -TmpDir $SoTmp) }
function Invoke-SoJs($e, [string]$Js, [int]$TimeoutMs = 30000) { return (Invoke-WebJsBody $e $Js $TimeoutMs) }
function Send-SoKey($e, [string]$Key, [switch]$Shift) { Send-WebKey $e $Key -Shift:$Shift -AfterMs 0 }
function Stop-SoEdge($e) { Stop-WebEdge $e }
function Wait-SoReady($e, [string]$Page) { Wait-WebReady $e $Page }

# ---------- the engine, in this process, for the field-by-field checks ----------
if (-not (Get-Command Get-Socials -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Common.ps1') }
. (Join-Path $root 'Socials-Model.ps1')
$soFile = Join-Path $soTmp 'socials.json'
$soWasVar = $script:SocialsFile
$script:SocialsFile = $soFile      # this process's own engine calls; the server gets the same file through -Seam SocialsFile (it sets the engine's env seam itself)

Check 'the page''s files are there, ASCII only; the page builds no HTML from text; the route file makes no Windows-only call' {
    foreach ($f in 'Routes\socials.ps1', 'Web\pages\socials\page.js', 'Web\pages\socials\page.css') {
        $p = $root; foreach ($seg in $f.Split('\')) { $p = Join-Path $p $seg }; if (-not (Test-Path -LiteralPath $p)) { throw "missing $f" }
        $b = [IO.File]::ReadAllBytes($p); foreach ($x in $b) { if ($x -gt 127) { throw "$f has a byte over 127" } }
    }
    $js = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\socials\page.js')); foreach ($bad in 'innerHTML', 'insertAdjacentHTML', 'outerHTML', 'document.write', 'eval(', 'new Function', 'alert(', 'confirm(') { if ($js.Contains($bad)) { throw "page.js uses $bad" } }
    $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\socials.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Forms', 'user32', 'HKCU:', 'HKLM:', 'Get-CimInstance', 'Get-WmiObject', 'WindowStyle', 'System.Windows', 'ClipXaml', 'Start-Process', 'powershell.exe', 'Threading.Mutex', 'Invoke-Expression', 'Add-Type') { if ($rt.Contains($bad)) { throw "the route uses $bad" } }
    $css = [IO.File]::ReadAllText((Join-Path $root 'Web\pages\socials\page.css')); foreach ($l in ($css -split "`n")) { if ($l -match '^\s*[^/\s].*\{' -and $l -notmatch '^\s*#page-socials') { throw "a rule not scoped under #page-socials: $l" } }; if ($css -match '#[0-9a-fA-F]{3,6}\b') { throw 'page.css types a colour of its own' }
}

# ---------- the model (Socials-Model.ps1): the same answers on every host ----------
# Every value socials.json can hold (Get-Socials keeps it within 2 to 15) and the choice the form shows for it. 5 and 7 are ties; both go to 6, which is what the Windows app's
# own line gave under Windows PowerShell 5.1 (measured 11-28; PowerShell 7 gave 4 for a 5).
$soSecondsWant = @{ 2 = 3; 3 = 3; 4 = 4; 5 = 6; 6 = 6; 7 = 6; 8 = 8; 9 = 8; 10 = 8; 11 = 8; 12 = 8; 13 = 8; 14 = 8; 15 = 8 }
Check 'Get-SocialSeconds gives the same choice for every saved value under this host as the table (a saved 5 is 6, a saved 7 is 6); a value that is no number is the default 4' {
    foreach ($n in $soSecondsWant.Keys) { Test-SoSame (Get-SocialSeconds $n) $soSecondsWant[$n] "saved $n" }
    Test-SoSame (Get-SocialSeconds 'x') 4 'not a number'; Test-SoSame (Get-SocialSeconds $null) 3 'nothing (0)'
    Test-SoSame (Get-SocialSeconds 5).GetType().Name 'Int32' 'a whole number'
}
if ($PSVersionTable.PSEdition -ne 'Core') {
    Check 'under Windows PowerShell 5.1 the Windows app does not change: Get-SocialSeconds equals the line Clip-Socials.ps1 used before it (the nearest by Sort-Object) for every saved value' {
        foreach ($n in 2..15) { $old = 3, 4, 6, 8 | Sort-Object { [Math]::Abs([int]$_ - $n) } | Select-Object -First 1; Test-SoSame (Get-SocialSeconds $n) $old "saved $n" }
    }
}
Check 'the copied blocks have one home: Routes\socials.ps1 has no COPIED FROM block and calls Socials-Model.ps1; Clip-Socials.ps1 calls the same functions (hints, seconds, preview, the line under Save)' {
    $rt = [IO.File]::ReadAllText((Join-Path $root 'Routes\socials.ps1')); if ($rt -match 'COPIED FROM') { throw 'the route still holds a copied block' }
    foreach ($w in 'Socials-Model.ps1', 'Get-SocialsForm', 'Get-SocialsPreview', 'Merge-SocialsTyped', 'Get-SocialsSaveLine') { if (-not $rt.Contains($w)) { throw "the route does not use $w" } }
    if ($rt -match 'function (Get-SocialsForm|Get-SocialsPreview|Test-SocialsText)\b') { throw 'the route defines a model function of its own' }
    $wp = [IO.File]::ReadAllText((Join-Path $root 'Clip-Socials.ps1'))
    foreach ($w in "Socials-Model.ps1'", '$hints = $script:SocialsHints', 'Get-SocialSeconds $o.seconds', 'Get-SocialsPreview $o', 'Get-SocialsSaveLine $o') { if (-not $wp.Contains($w)) { throw "Clip-Socials.ps1 does not use: $w" } }
    if ($wp -match 'Sort-Object \{ \[Math\]::Abs') { throw 'Clip-Socials.ps1 still sorts for the nearest seconds itself' }
    $md = [IO.File]::ReadAllText((Join-Path $root 'Socials-Model.ps1')); foreach ($bad in 'PresentationFramework', 'Windows.Controls', 'ClipXaml', 'Add-Type', '| Sort-Object') { if ($md.Contains($bad)) { throw "the model uses $bad" } }      # no host's sort decides a choice
}
Check 'the line under Save, from the model: the three of today''s Save-Form, each shown at 12 words or fewer, and the log line' {
    $o = Get-Socials; foreach ($p in $script:SocialPlatforms) { $o.handles[$p] = '' }; $o.show = 'end'
    $l = Get-SocialsSaveLine $o; Test-SoSame $l.Said 'Saved. No handles are filled in, so nothing is shown on clips.' 'nothing'; Test-SoSame $l.Log 'socials saved (tag: nothing shown)' 'log nothing'
    $o.handles.X = '@x'; $o.show = 'off'; $l = Get-SocialsSaveLine $o; Test-SoSame $l.Said 'Saved. The tag is off, so clips are made without it.' 'off'; Test-SoSame $l.Log 'socials saved (tag: nothing shown)' 'log off'
    $o.show = 'whole'; $l = Get-SocialsSaveLine $o; Test-SoSame $l.Said 'Saved. Clips made from now on carry this tag.' 'on'; Test-SoSame $l.Log 'socials saved (tag: whole)' 'log on'
    if (-not $l.Full.StartsWith($l.Said) -or $l.Full -eq $l.Said) { throw 'the whole sentence does not go with it' }
    foreach ($t in $l.Said) { if (@($t -split '\s+').Count -gt 12) { throw "over 12 words: $t" } }
}
Check 'Merge-SocialsTyped: what is typed over the saved socials, each box trimmed; a box no form takes is refused with a sentence and nothing is written' {
    [IO.File]::WriteAllText($soFile, '{"show":"end","seconds":4,"position":"bottom","lead":"Follow","handles":{"Twitch":"saved"}}'); $before = [IO.File]::ReadAllText($soFile)
    $o = Merge-SocialsTyped @{ show = 'whole'; lead = ' Watch '; TikTok = ' @t ' }
    Test-SoSame $o.show 'whole' 'show'; Test-SoSame $o.position 'bottom' 'position kept'; Test-SoSame $o.lead 'Watch' 'lead'; Test-SoSame $o.handles.TikTok '@t' 'TikTok'; Test-SoSame $o.handles.Twitch '' 'a platform not typed is empty, as an empty box'
    foreach ($bad in @(@{ show = 'sideways' }, @{ position = 'middle' }, @{ lead = ('a' * 25) }, @{ other = ('a' * 61) }, @{ X = ('a' * 41) }, @{ lead = "a`tb" }, @{ lead = 7 })) { $r = Merge-SocialsTyped $bad; if (-not ($r -is [string])) { throw "$(@($bad.Keys)[0]) was taken" } }
    Test-SoSame ([IO.File]::ReadAllText($soFile)) $before 'socials.json unchanged'
}

if (-not (Test-Path -LiteralPath $soRecs)) { Skip "the socials page's live checks (the test recordings folder $soRecs is not on this machine)" }
else {
    $ss = $null
    try {
        if (Test-Path -LiteralPath $soFile) { Remove-Item -LiteralPath $soFile -Force }
        $ss = Start-SoServer; $tokH = @{ 'X-Clip-Token' = $ss.Token }
        $sess = Get-SoSession $ss
        $get = { param([string]$p) $r = Invoke-SoRaw $ss.Port $p $tokH; if ($r.Status -ne 200) { throw "$p answered $($r.Status): $($r.Text)" }; return ($r.Text | ConvertFrom-Json) }

        # ---------- the data, field by field ----------
        Check 'GET /api/socials with no socials.json: the engine''s defaults (Get-Socials), the platforms in $script:SocialPlatforms'' order, and no tag (Get-SocialTag empty)' {
            $j = & $get '/api/socials'; $o = Get-Socials
            Test-SoSame (@($j.Platforms) -join ',') (@($script:SocialPlatforms) -join ',') 'Platforms'
            foreach ($k in 'show', 'position', 'lead', 'other') { Test-SoSame $j.Form.$k $o[$k] $k }
            Test-SoSame $j.Form.seconds $o.seconds 'seconds'
            foreach ($p in $script:SocialPlatforms) { Test-SoSame $j.Form.handles.$p '' "handle $p" }
            Test-SoSame $j.Preview.Tag (Get-SocialTag $o -EvenIfOff) 'Tag'; Test-SoSame $j.Preview.Dim $true 'Dim'; Test-SoSame @($j.Preview.Parts).Count 0 'Parts'
            Test-SoSame $j.Limits.handle 40 'handle limit'; Test-SoSame $j.Limits.other 60 'other limit'; Test-SoSame $j.Limits.lead 24 'lead limit'
        }
        Check 'GET /api/socials with a saved socials.json equals Get-Socials, Get-SocialTag and Get-SocialParts field by field (every logo''s drawing exactly)' {
            [IO.File]::WriteAllText($soFile, '{"show":"whole","seconds":8,"position":"top","lead":"More on","other":"Discord: example","handles":{"TikTok":"@a","Instagram":"","YouTube":"@c","Twitch":"d","Kick":"e","X":"@f"}}')
            $j = & $get '/api/socials'; $o = Get-Socials
            foreach ($k in 'show', 'position', 'lead', 'other') { Test-SoSame $j.Form.$k $o[$k] $k }; Test-SoSame $j.Form.seconds 8 'seconds'
            foreach ($p in $script:SocialPlatforms) { Test-SoSame $j.Form.handles.$p $o.handles[$p] "handle $p" }
            Test-SoSame $j.Preview.Tag (Get-SocialTag $o -EvenIfOff) 'Tag'; Test-SoSame $j.Preview.Shown (Get-SocialTag $o) 'Shown'
            $parts = @(Get-SocialParts $o); Test-SoSame @($j.Preview.Parts).Count $parts.Count 'Parts count'
            for ($i = 0; $i -lt $parts.Count; $i++) { foreach ($f in 'Platform', 'Handle', 'Logo') { Test-SoSame @($j.Preview.Parts)[$i].$f $parts[$i].$f "part $i $f" } }
            Test-SoSame $j.Preview.Lead 'More on' 'Lead'; Test-SoSame $j.Preview.Other 'Discord: example' 'Other'; Test-SoSame $j.Preview.Dim $false 'Dim'; Test-SoSame $j.Preview.SecondsOn $false 'SecondsOn'
        }
        Check 'the form shows seconds as the nearest of 3, 4, 6, 8 with a tie (5 or 7) going to 6 under both hosts, as the Windows app always showed; a show or position it has no choice for as the first choice' {
            foreach ($c in @(2, 5, 7, 15, 3)) {
                [IO.File]::WriteAllText($soFile, ('{"show":"sideways","seconds":' + $c + ',"position":"middle","handles":{}}'))
                $want = $soSecondsWant[[int](Get-Socials).seconds]
                $j = & $get '/api/socials'; Test-SoSame $j.Form.seconds $want "seconds $c"; [void]$soNotes.Add("seconds $c in socials.json shows as $($j.Form.seconds)"); Test-SoSame $j.Form.show 'end' 'show'; Test-SoSame $j.Form.position 'bottom' 'position'
            }
        }
        Check 'GET /api/socials/tag is the tag for what is typed now (Get-SocialTag over the saved socials with the typed values, trimmed), and writes nothing' {
            [IO.File]::WriteAllText($soFile, '{"show":"end","seconds":4,"position":"bottom","lead":"Follow","handles":{"Twitch":"saved"}}'); $before = [IO.File]::ReadAllText($soFile)
            $j = & $get ('/api/socials/tag?show=off&position=top&lead=' + [Uri]::EscapeDataString(' Watch ') + '&other=&TikTok=' + [Uri]::EscapeDataString(' @typed ') + '&Instagram=&YouTube=&Twitch=&Kick=&X=x')
            $o = Get-Socials; $o.show = 'off'; $o.position = 'top'; $o.lead = 'Watch'; $o.other = ''; foreach ($p in $script:SocialPlatforms) { $o.handles[$p] = '' }; $o.handles.TikTok = '@typed'; $o.handles.X = 'x'
            Test-SoSame $j.Tag (Get-SocialTag $o -EvenIfOff) 'Tag'; Test-SoSame $j.Shown '' 'Shown (off)'; Test-SoSame $j.Dim $true 'Dim (off)'
            Test-SoSame (@($j.Parts | ForEach-Object { "$($_.Platform)=$($_.Handle)" }) -join ',') 'TikTok=@typed,X=x' 'Parts'
            Test-SoSame ([IO.File]::ReadAllText($soFile)) $before 'socials.json unchanged'
        }
        Check 'GET /api/socials/tag refuses what no box takes (400): a handle over 40, a lead over 24, a show or position that is not a choice' {
            foreach ($q in ('TikTok=' + ('a' * 41)), ('lead=' + ('a' * 25)), ('other=' + ('a' * 61)), 'show=sideways', 'position=middle') { $r = Invoke-SoRaw $ss.Port "/api/socials/tag?$q" $tokH; if ($r.Status -ne 400) { throw "$q answered $($r.Status)" } }
        }

        # ---------- the one action: Save ----------
        $good = [ordered]@{ show = 'end'; seconds = 6; position = 'top'; lead = '  Follow  '; other = 'Discord: x'; handles = [ordered]@{ TikTok = ' @tt '; Instagram = ''; YouTube = '@yt'; Twitch = ''; Kick = 'kk'; X = '' } }
        Check 'POST /api/socials/save writes socials.json through Save-Socials, read back with Get-Socials (every box trimmed, as Read-Form does); it answers with today''s line, cut to 12 words with the whole sentence beside it, and logs what changed' {
            $r = Invoke-SoPost $ss $sess '/api/socials/save' (ConvertTo-Json -Compress -Depth 4 $good); if ($r.Status -ne 200) { throw "answered $($r.Status): $($r.Text)" }
            $o = Get-Socials
            Test-SoSame $o.show 'end' 'show'; Test-SoSame $o.seconds 6 'seconds'; Test-SoSame $o.position 'top' 'position'; Test-SoSame $o.lead 'Follow' 'lead'; Test-SoSame $o.other 'Discord: x' 'other'
            Test-SoSame $o.handles.TikTok '@tt' 'TikTok'; Test-SoSame $o.handles.YouTube '@yt' 'YouTube'; Test-SoSame $o.handles.Kick 'kk' 'Kick'; Test-SoSame $o.handles.Instagram '' 'Instagram'
            $d = ($r.Text | ConvertFrom-Json).data
            Test-SoSame $d.Said 'Saved. Clips made from now on carry this tag.' 'Said'
            Test-SoSame $d.SaidFull 'Saved. Clips made from now on carry this tag. To add it to a clip you already made, make that clip again (Make clip, or Ask for changes).' 'SaidFull'
            if (@($d.Said -split '\s+').Count -gt 12) { throw 'the shown line is over 12 words' }
            if ((Get-Content $ss.Log -Raw) -notmatch [regex]::Escape('[web] socials.save : socials saved (tag: end) (socials.json)')) { throw 'the save is not in the log' }
        }
        Check 'the other two lines of today''s Save-Form: nothing filled in, and the tag off' {
            $b = [ordered]@{ show = 'end'; seconds = 4; position = 'bottom'; lead = 'Follow'; other = ''; handles = [ordered]@{ TikTok = ''; Instagram = ''; YouTube = ''; Twitch = ''; Kick = ''; X = '' } }
            $d = ((Invoke-SoPost $ss $sess '/api/socials/save' (ConvertTo-Json -Compress -Depth 4 $b)).Text | ConvertFrom-Json).data; Test-SoSame $d.Said 'Saved. No handles are filled in, so nothing is shown on clips.' 'nothing filled in'
            $b.show = 'off'; $b.handles.X = '@x'
            $d = ((Invoke-SoPost $ss $sess '/api/socials/save' (ConvertTo-Json -Compress -Depth 4 $b)).Text | ConvertFrom-Json).data; Test-SoSame $d.Said 'Saved. The tag is off, so clips are made without it.' 'off'
            if ((Get-Content $ss.Log -Raw) -notmatch [regex]::Escape('socials saved (tag: nothing shown)')) { throw 'the off save is not logged as nothing shown' }
            [void](Invoke-SoPost $ss $sess '/api/socials/save' (ConvertTo-Json -Compress -Depth 4 $good))
        }
        Check 'Save refuses every field no box takes (400) and leaves socials.json as it was: a wrong show, seconds 5 or "4", a long lead, other or handle, a control character, an unknown field or platform, a missing platform, no object' {
            $before = [IO.File]::ReadAllText($soFile)
            $bad = @()
            foreach ($change in @(@{ show = 'sideways' }, @{ show = 3 }, @{ seconds = 5 }, @{ seconds = '4' }, @{ seconds = 4.5 }, @{ position = 'middle' }, @{ lead = ('a' * 25) }, @{ other = ('a' * 61) }, @{ lead = "a`nb" }, @{ lead = 7 }, @{ evil = 1 })) {
                $b = [ordered]@{}; foreach ($k in $good.Keys) { $b[$k] = $good[$k] }; foreach ($k in $change.Keys) { $b[$k] = $change[$k] }; $bad += (ConvertTo-Json -Compress -Depth 4 $b)
            }
            $h = [ordered]@{}; foreach ($k in $good.handles.Keys) { $h[$k] = $good.handles[$k] }; $h.TikTok = 'a' * 41; $b = [ordered]@{}; foreach ($k in $good.Keys) { $b[$k] = $good[$k] }; $b.handles = $h; $bad += (ConvertTo-Json -Compress -Depth 4 $b)
            $h2 = [ordered]@{}; foreach ($k in $good.handles.Keys) { $h2[$k] = $good.handles[$k] }; $h2.Facebook = '@x'; $b.handles = $h2; $bad += (ConvertTo-Json -Compress -Depth 4 $b)
            $h3 = [ordered]@{}; foreach ($k in $good.handles.Keys) { if ($k -ne 'Kick') { $h3[$k] = $good.handles[$k] } }; $b.handles = $h3; $bad += (ConvertTo-Json -Compress -Depth 4 $b)
            $bad += '[1,2]'; $bad += '"socials"'; $bad += '{}'
            foreach ($j in $bad) { $r = Invoke-SoPost $ss $sess '/api/socials/save' $j; if ($r.Status -ne 400) { throw "$j answered $($r.Status)" } }
            Test-SoSame ([IO.File]::ReadAllText($soFile)) $before 'socials.json unchanged'
        }
        Check 'Save is guarded: refused without the anti-forgery token (403), without Origin (403), with another site''s Origin (403), over 4 KB (413); socials.json unchanged' {
            $before = [IO.File]::ReadAllText($soFile); $j = ConvertTo-Json -Compress -Depth 4 $good
            $r = Invoke-SoPost $ss $sess '/api/socials/save' $j -Drop @('X-Clip-Form'); if ($r.Status -ne 403) { throw "no form token answered $($r.Status)" }
            $r = Invoke-SoPost $ss $sess '/api/socials/save' $j -Drop @('Origin'); if ($r.Status -ne 403) { throw "no Origin answered $($r.Status)" }
            $r = Invoke-SoPost $ss $sess '/api/socials/save' $j -Change @{ Origin = 'http://evil.example' }; if ($r.Status -ne 403) { throw "another Origin answered $($r.Status)" }
            $r = Invoke-SoPost $ss $sess '/api/socials/save' ('{"lead":"' + ('a' * 5000) + '"}'); if ($r.Status -ne 413) { throw "a long body answered $($r.Status)" }
            $r = Invoke-SoPost $ss $sess '/api/socials' $j; if ($r.Status -ne 404) { throw "a POST to the GET route answered $($r.Status)" }
            Test-SoSame ([IO.File]::ReadAllText($soFile)) $before 'socials.json unchanged'
        }

        # ---------- the page in headless Edge ----------
        if (-not $soEdgeExe) { Skip 'the socials page probe (Microsoft Edge is not on this machine)' }
        else {
            [IO.File]::WriteAllText($soFile, '{"show":"end","seconds":4,"position":"bottom","lead":"Follow","other":"","handles":{"TikTok":"","Instagram":"","YouTube":"","Twitch":"","Kick":"","X":""}}')
            $ed = $null
            try {
                $ed = Start-SoEdge ($ss.Url + '&page=socials&menu=folded'); Wait-SoReady $ed 'socials'
                Check 'probe: the page loads with every control of today''s page (6 handles, anything else, 3 + 4 + 2 choices, words in front, Save = 18) and nothing else' {
                    $c = Invoke-SoJs $ed "var out = []; document.querySelectorAll('#page-socials button, #page-socials input, #page-socials textarea, #page-socials [role=switch], #page-socials [role=tab], #page-socials [role=radio]').forEach(function (n) { out.push((n.getAttribute('aria-label') || n.textContent || '').trim()); }); return out;"
                    [void]$soNotes.Add("the page's controls: $(@($c) -join ' | ')")
                    Test-SoSame @($c).Count 18 'controls'
                    foreach ($w in 'TikTok', 'Instagram', 'YouTube', 'Twitch', 'Kick', 'X', 'Anything else (a Discord link, a schedule, a tagline)', 'At the end', 'Whole clip', 'Off', '3', '4', '6', '8', 'Bottom', 'Top', 'Words in front (for example Follow, or More on)', 'Save') { if (@($c) -notcontains $w) { throw "no control '$w'" } }
                }
                Check 'probe: the empty tag line is in the page''s face at the top left of the stage (not Arial Black, not centred); every control is at least 44 px tall' {
                    $m = Invoke-SoJs $ed "var e = document.querySelector('#so-stage .so-empty'), s = document.getElementById('so-stage'), cs = getComputedStyle(e); var small = []; document.querySelectorAll('#page-socials button, #page-socials input').forEach(function (n) { var r = n.getBoundingClientRect(); if (r.height < 44) { small.push((n.getAttribute('aria-label') || n.textContent) + ' ' + r.height); } }); return { text: e.textContent, ui: e.classList.contains('ui-empty'), font: cs.fontFamily, align: cs.textAlign, dx: e.getBoundingClientRect().left - s.getBoundingClientRect().left, dy: e.getBoundingClientRect().top - s.getBoundingClientRect().top, small: small };"
                    Test-SoSame $m.text 'Fill in at least one handle to see the tag.' 'empty line'; if (-not $m.ui) { throw 'the empty line is not ui.emptyLine (no ui-empty class)' }; if ($m.font -match 'Arial Black') { throw "the empty line is in $($m.font)" }; if ($m.align -eq 'center') { throw 'centred' }
                    if ($m.dx -gt 20 -or $m.dy -gt 20) { throw "the empty line is $($m.dx), $($m.dy) px in from the stage's top left" }
                    if (@($m.small).Count) { throw "under 44 px: $(@($m.small) -join ', ')" }
                }
                Check 'probe: typing a handle redraws the tag from the engine (its logo and handle), says "Not saved yet.", and writes nothing' {
                    $before = [IO.File]::ReadAllText($soFile)
                    $m = Invoke-SoJs $ed "var i = document.getElementById('so-h-tiktok'); i.focus(); i.value = '@probe'; i.dispatchEvent(new Event('input', { bubbles: true })); await new Promise(function (r) { setTimeout(r, 900); }); var parts = []; document.querySelectorAll('#so-stage .so-part').forEach(function (p) { parts.push(p.textContent + ':' + p.querySelector('svg').getAttribute('data-platform') + ':' + (p.querySelector('path').getAttribute('d') || '').length); }); return { parts: parts, lead: (document.querySelector('#so-stage .so-word') || {}).textContent, status: document.getElementById('so-status').textContent, dim: document.getElementById('so-stage').classList.contains('dim') };"
                    if (@($m.parts).Count -ne 1 -or $m.parts[0] -notmatch '^@probe:TikTok:\d+$' -or $m.parts[0] -match ':0$') { throw "parts: $(@($m.parts) -join ', ')" }
                    Test-SoSame $m.lead 'Follow' 'lead word'; Test-SoSame $m.status 'Not saved yet.' 'status'; Test-SoSame $m.dim $false 'dim'
                    Test-SoSame ([IO.File]::ReadAllText($soFile)) $before 'socials.json unchanged before Save'
                }
                Check 'probe: Whole clip greys the seconds row and takes its choices out of use; At the end gives them back' {
                    $m = Invoke-SoJs $ed "function b(t) { return Array.prototype.filter.call(document.querySelectorAll('#so-show button'), function (x) { return x.textContent === t; })[0]; } b('Whole clip').click(); await new Promise(function (r) { setTimeout(r, 600); }); var off = document.getElementById('so-secrow').classList.contains('off'), dis = Array.prototype.every.call(document.querySelectorAll('#so-secs button'), function (x) { return x.disabled; }); b('At the end').click(); await new Promise(function (r) { setTimeout(r, 600); }); return { off: off, dis: dis, back: !document.getElementById('so-secrow').classList.contains('off') && !document.querySelector('#so-secs button').disabled };"
                    if (-not $m.off -or -not $m.dis) { throw 'Whole clip did not take the seconds out of use' }; if (-not $m.back) { throw 'At the end did not give them back' }
                }
                Check 'probe, keyboard: Tab goes handle by handle, then anything else, the three choice rows (one stop each), words in front, Save; the focus is visible' {
                    [void](Invoke-SoJs $ed "document.getElementById('so-h-tiktok').focus(); return 1;")
                    $seq = @(); $vis = @()
                    for ($i = 0; $i -lt 11; $i++) {
                        Send-SoKey $ed 'Tab'
                        $a = Invoke-SoJs $ed "var a = document.activeElement; var cs = getComputedStyle(a); return { id: a.id || '', label: (a.getAttribute('aria-label') || a.textContent || '').trim(), group: a.parentNode && a.parentNode.id || '', outline: cs.outlineStyle + ' ' + cs.outlineWidth, fv: a.matches(':focus-visible') };"
                        $seq += $(if ($a.id) { $a.id } else { "$($a.group):$($a.label)" }); $vis += [bool]$a.fv
                    }
                    [void]$soNotes.Add("Tab order from TikTok: $($seq -join ' > ')")
                    Test-SoSame ($seq -join ' > ') 'so-h-instagram > so-h-youtube > so-h-twitch > so-h-kick > so-h-x > so-other > so-show:At the end > so-secs:4 > so-pos:Bottom > so-lead > so-save' 'Tab order'
                    if ($vis -contains $false) { throw "a stop without a visible focus: $($vis -join ',')" }
                }
                Check 'probe, keyboard: Space on a choice picks it (Top), Right moves along a choice row (6), and Enter on Save saves what was typed to socials.json, with today''s line under it' {
                    [void](Invoke-SoJs $ed "Array.prototype.filter.call(document.querySelectorAll('#so-pos button'), function (x) { return x.textContent === 'Top'; })[0].focus(); return 1;")
                    Send-SoKey $ed 'Space'
                    [void](Invoke-SoJs $ed "document.querySelector('#so-secs button[aria-checked=true]').focus(); return 1;")
                    Send-SoKey $ed 'ArrowRight'
                    $m = Invoke-SoJs $ed "await new Promise(function (r) { setTimeout(r, 300); }); return window.ClipSocialsPage.collect();"
                    Test-SoSame $m.position 'top' 'position after Space'; Test-SoSame $m.seconds 6 'seconds after Right'
                    [void](Invoke-SoJs $ed "document.getElementById('so-save').focus(); return 1;")
                    Send-SoKey $ed 'Enter'
                    $st = Invoke-SoJs $ed "for (var i = 0; i < 40 && !/^Saved/.test(document.getElementById('so-status').textContent); i++) { await new Promise(function (r) { setTimeout(r, 100); }); } var s = document.getElementById('so-status'); return { text: s.textContent, tip: s.title };"
                    Test-SoSame $st.text 'Saved. Clips made from now on carry this tag.' 'status after Enter'
                    if ($st.tip -notmatch 'make that clip again') { throw "the whole sentence is not the tooltip: $($st.tip)" }
                    $o = Get-Socials; Test-SoSame $o.handles.TikTok '@probe' 'TikTok saved'; Test-SoSame $o.position 'top' 'position saved'; Test-SoSame $o.seconds 6 'seconds saved'
                }
                Check 'probe: leaving the page with something unsaved saves it (today''s Leave-Page); coming back shows what is saved with an empty status line (Enter-Page)' {
                    [void](Invoke-SoJs $ed "var i = document.getElementById('so-h-kick'); i.value = 'leaving'; i.dispatchEvent(new Event('input', { bubbles: true })); document.querySelector('.menu-row[data-page=resolve]').click(); await new Promise(function (r) { setTimeout(r, 1500); }); return 1;")
                    Test-SoSame (Get-Socials).handles.Kick 'leaving' 'Kick saved on leaving'
                    [IO.File]::WriteAllText($soFile, '{"show":"off","seconds":3,"position":"bottom","lead":"Hi","other":"","handles":{"TikTok":"@back"}}')
                    $m = Invoke-SoJs $ed "document.querySelector('.menu-row[data-page=socials]').click(); await new Promise(function (r) { setTimeout(r, 1500); }); return { tt: document.getElementById('so-h-tiktok').value, lead: document.getElementById('so-lead').value, status: document.getElementById('so-status').textContent, show: window.ClipSocialsPage.collect().show, dim: document.getElementById('so-stage').classList.contains('dim') };"
                    Test-SoSame $m.tt '@back' 'TikTok shown'; Test-SoSame $m.lead 'Hi' 'lead shown'; Test-SoSame $m.status '' 'status'; Test-SoSame $m.show 'off' 'show'; Test-SoSame $m.dim $true 'dim when off'
                }
                Check 'probe: the words of the tag preview are drawn in the video''s own white (--on-video), not the page''s off-white text' {
                    $m = Invoke-SoJs $ed "var w = document.querySelector('#so-stage .so-word'), l = document.querySelector('#so-stage .so-logo'), p = document.createElement('span'); p.style.color = 'var(--on-video)'; document.body.appendChild(p); var want = getComputedStyle(p).color; document.body.removeChild(p); return { word: w && getComputedStyle(w).color, logo: l && getComputedStyle(l).color, want: want };"
                    if (-not $m.word) { throw 'no tag words were drawn' }
                    Test-SoSame $m.word $m.want 'the words'; Test-SoSame $m.logo $m.want 'the logo'; Test-SoSame $m.want 'rgb(255, 255, 255)' '--on-video'
                }
                Check 'probe: closing the window with something unsaved saves it through the shell''s close hook (api.sendOnClose); a page with nothing unsaved sends nothing' {
                    $m = Invoke-SoJs $ed "var i = document.getElementById('so-h-instagram'); i.value = 'closing'; i.dispatchEvent(new Event('input', { bubbles: true })); return { hook: typeof ClipStudio.shell.defs.socials.close, dirty: window.ClipSocialsPage.state.dirty };"
                    Test-SoSame $m.hook 'function' 'the page def has a close hook'; Test-SoSame $m.dirty $true 'dirty before closing'
                    [void](Invoke-SoJs $ed "ClipStudio.shell.defs.socials.close(); await new Promise(function (r) { setTimeout(r, 1200); }); return 1;")
                    Test-SoSame (Get-Socials).handles.Instagram 'closing' 'Instagram saved by the close hook'
                    $clean = '{"show":"off","seconds":3,"position":"bottom","lead":"Hi","other":"","handles":{"TikTok":"@back"}}'
                    [IO.File]::WriteAllText($soFile, $clean)
                    [void](Invoke-SoJs $ed "await window.ClipSocialsPage.load(); window.dispatchEvent(new Event('pagehide')); await new Promise(function (r) { setTimeout(r, 1000); }); return 1;")
                    Test-SoSame ([IO.File]::ReadAllText($soFile)) $clean 'nothing unsaved: nothing sent on pagehide'
                }
                Check 'probe: no element on the page carries an inline handler or a script from data' {
                    $bad = Invoke-SoJs $ed "var bad = []; document.querySelectorAll('#page-socials *').forEach(function (n) { if (n.tagName === 'SCRIPT') { bad.push('script'); } for (var i = 0; i < n.attributes.length; i++) { if (/^on/i.test(n.attributes[i].name)) { bad.push(n.tagName + ' ' + n.attributes[i].name); } } }); return bad;"
                    if (@($bad).Count) { throw "found: $(@($bad) -join ', ')" }
                }
            } finally { Stop-SoEdge $ed }
        }
    } finally { Stop-SoServer $ss }
}
$script:SocialsFile = $soWasVar
foreach ($n in $soNotes) { Write-Output "  measured: $n" }
try { Remove-Item -LiteralPath $soTmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }

if ($wsAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
