# The Mac start file and the Mac setup page (piece M1 of the Mac finish plan, 11-29): Start-ClipStudioWeb.command and SETUP-MAC.md.
# What a PC can prove about a file that only a Mac runs: it is LF with the zsh shebang (a CR in line 1 breaks the shebang), it is executable in git's index (mode 100755; a double-click
# needs that), it names no path that exists on one person's machine, and every pwsh argument it hands Serve-ClipStudio.ps1 is a real parameter of that script (found by parsing its
# param block, not by eye). `zsh -n` is run only where zsh exists (a PC usually has none: then that check says SKIPPED). Nothing here starts a server, a browser or a window.
# Run by Tests\Run-Tests.ps1 (dot-sourced: its Check, Equal, Skip and $root); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Mac-Start-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$msAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($msAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) {
        $sk = @($script:skipNotes).Count
        try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; if (@($script:skipNotes).Count -gt $sk) { Write-Output "  SKIPPED  $name" } else { $script:pass++; Write-Output "  ok    $name" } }
        catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
    }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The Mac start file and setup page (Start-ClipStudioWeb.command, SETUP-MAC.md; PowerShell $($PSVersionTable.PSVersion)):"

$msCmdName = 'Start-ClipStudioWeb.command'
$msCmd = Join-Path $root $msCmdName
$msMd = Join-Path $root 'SETUP-MAC.md'
$msServe = Join-Path $root 'Serve-ClipStudio.ps1'

# One git call, its output as bytes (a file's content must not be touched by a text encoding). $null when git is missing or this folder is not a work tree.
function Invoke-MsGit([string[]]$GitArgs) {
    $git = Get-Command git -ErrorAction SilentlyContinue; if (-not $git) { return $null }
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $git.Source; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.WorkingDirectory = $root
    $psi.Arguments = (@('-C', ('"' + $root + '"')) + @($GitArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } })) -join ' '
    $p = [Diagnostics.Process]::Start($psi); $ms = New-Object IO.MemoryStream
    $errTask = $p.StandardError.ReadToEndAsync(); $p.StandardOutput.BaseStream.CopyTo($ms); [void]$p.WaitForExit(30000); [void]$errTask.Result
    if ($p.ExitCode -ne 0) { return $null }
    return ,($ms.ToArray())
}
# The file as git's index holds it (the ending that counts: a Windows checkout may rewrite the one on disk); the disk copy where git has no entry for it.
function Get-MsBytes([string]$Name) {
    $b = Invoke-MsGit @('cat-file', 'blob', (':' + $Name))
    if ($null -ne $b) { return ,$b }
    return ,([IO.File]::ReadAllBytes((Join-Path $root $Name)))
}
function Get-MsText([string]$Name) { return [Text.Encoding]::UTF8.GetString((Get-MsBytes $Name)) }
# The lines of the .command that run something (not comments), so a word in a comment is never mistaken for a call.
function Get-MsCodeLines { return @((Get-MsText $msCmdName) -split "`n" | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') }) }
# The words that would name the person or the machine running this, read from the machine at test time (never written in this public file): the
# user name, the machine name, the home folder's last part, git's user.name when it is set, and the clone folder's own name. A word shorter than
# 4 letters is left out (it would match inside ordinary words).
function Get-MsMachineWords {
    $w = @([Environment]::UserName, [Environment]::MachineName, (Split-Path $root -Leaf))
    foreach ($h in @([string]$HOME, [string]$env:USERPROFILE)) { if ($h.Trim()) { $w += (Split-Path $h.TrimEnd('\', '/') -Leaf) } }
    $g = Invoke-MsGit @('config', 'user.name'); if ($null -ne $g -and $g.Length) { $w += [Text.Encoding]::UTF8.GetString($g) }
    return @($w | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_.Length -ge 4 } | Sort-Object -Unique)
}

Check 'the start file and the setup page exist beside the server' {
    if (-not (Test-Path -LiteralPath $msCmd -PathType Leaf)) { throw "$msCmdName is missing" }
    if (-not (Test-Path -LiteralPath $msMd -PathType Leaf)) { throw 'SETUP-MAC.md is missing' }
    if (-not (Test-Path -LiteralPath $msServe -PathType Leaf)) { throw 'Serve-ClipStudio.ps1 is missing' } }

Check 'the start file is LF only (no carriage return anywhere) and ASCII only' {
    $b = Get-MsBytes $msCmdName
    if ($b.Length -lt 200) { throw "only $($b.Length) bytes" }
    $cr = @($b | Where-Object { $_ -eq 13 }).Count; if ($cr) { throw "$cr carriage returns" }
    $hi = @($b | Where-Object { $_ -gt 126 -or ($_ -lt 32 -and $_ -ne 10 -and $_ -ne 9) }).Count; if ($hi) { throw "$hi bytes that are not plain ASCII" }
    if ($b[$b.Length - 1] -ne 10) { throw 'the last line has no line ending' } }

Check 'the first line is exactly the zsh shebang' {
    $b = Get-MsBytes $msCmdName
    $first = [Text.Encoding]::ASCII.GetString($b, 0, [Array]::IndexOf($b, [byte]10))
    Equal $first '#!/bin/zsh' }

Check 'git holds the start file executable (mode 100755) and as LF' {
    $o = Invoke-MsGit @('ls-files', '-s', '--', $msCmdName)
    if ($null -eq $o -or -not $o.Length) { Skip 'not a git work tree here, or the file is not in the index yet: the mode is not checked'; return }
    $line = [Text.Encoding]::ASCII.GetString($o).Trim()
    if ($line -notmatch '^100755 ') { throw "the index says: $line" }
    $e = Invoke-MsGit @('ls-files', '--eol', '--', $msCmdName)
    if ($null -ne $e -and ([Text.Encoding]::ASCII.GetString($e) -notmatch 'i/lf')) { throw "the index copy is not LF: $([Text.Encoding]::ASCII.GetString($e).Trim())" } }

Check 'the start file names no path that exists only on one person''s machine' {
    $text = Get-MsText $msCmdName
    foreach ($bad in @('/Users/', '/Volumes/', '/home/', '/private/var', 'C:\', 'D:\', 'E:\', '\Users\') + @(Get-MsMachineWords)) {
        if ($text.IndexOf($bad, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "it contains '$bad'" } }
    # the only absolute folders it may name are the ones every Mac has, or Homebrew's two
    # (M18: and the Mac's own tools by full path, Microsoft's pwsh folder, and the browsers' place in /Applications)
    $ok = '/bin/zsh', '/tmp', '/usr/local/bin', '/opt/homebrew/bin', '/usr/local/bin/pwsh', '/opt/homebrew/bin/pwsh', '/dev/null', '/usr/bin', '/bin', '/usr/local/microsoft/powershell/7', '/Applications'
    foreach ($m in [regex]::Matches(((((Get-MsCodeLines) -join "`n") -replace '\$\{[^}]*\}', 'VAR') -replace '\$[A-Za-z_]+', 'VAR'), '(?<![\w$.}*])/[A-Za-z][\w./-]*')) {
        $p = $m.Value.TrimEnd('/', '.')
        if ($p -notin $ok -and -not ($ok | Where-Object { $p.StartsWith($_ + '/') -or $p -eq $_ })) { throw "it names the path '$p'" } } }

Check 'pwsh is looked for in this order: CLIP_PWSH, the PATH, /opt/homebrew/bin, /usr/local/bin, /usr/local/microsoft/powershell/7, a tools/powershell-* folder in, beside and above the clone (newest first); and a missing pwsh is said in plain words with the setup page named' {
    $text = (Get-MsCodeLines) -join "`n"
    $places = 'CLIP_PWSH', 'command -v pwsh', '/opt/homebrew/bin/pwsh', '/usr/local/bin/pwsh', '/usr/local/microsoft/powershell/7/pwsh', '/tools/powershell-*/pwsh(N*nOn)'
    $at = @($places | ForEach-Object { $text.IndexOf($_) })
    for ($k = 0; $k -lt $places.Count; $k++) { if ($at[$k] -lt 0) { throw "'$($places[$k])' is missing" }; if ($k -and $at[$k] -le $at[$k - 1]) { throw "'$($places[$k])' comes before '$($places[$k - 1])'" } }
    # in, beside and one level above the clone: $HERE, its parent and its parent's parent, in that order
    if ($text -notmatch [regex]::Escape('for TOOLS_UNDER in "$HERE" "${HERE:h}" "${HERE:h:h}"; do')) { throw 'the three tools folders are not $HERE, ${HERE:h}, ${HERE:h:h} in that order' }
    if ($text -notmatch 'PowerShell 7' -or $text -notmatch 'SETUP-MAC\.md') { throw 'the message does not name PowerShell 7 and SETUP-MAC.md' }
    if ($text -notmatch 'read -k 1') { throw 'it does not wait for a key, so the window would vanish' } }

Check 'every pwsh argument the start file passes is a real parameter of Serve-ClipStudio.ps1 (its param block parsed), nothing test-only, and the instance is main' {
    $errs = $null; $tok = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($msServe, [ref]$tok, [ref]$errs)
    if (@($errs).Count) { throw "Serve-ClipStudio.ps1 does not parse: $($errs[0].Message)" }
    if (-not $ast.ParamBlock) { throw 'Serve-ClipStudio.ps1 has no param block' }
    $real = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
    if ($real.Count -lt 8) { throw "only $($real.Count) parameters found in the param block" }
    $calls = @(Get-MsCodeLines | Where-Object { $_ -match 'Serve-ClipStudio\.ps1' -and $_ -match '-File' })
    if ($calls.Count -ne 1) { throw "expected one line that starts the server, found $($calls.Count)" }
    $line = $calls[0]
    $m = [regex]::Match($line, 'Serve-ClipStudio\.ps1"?\s+(?<args>[^>&|]*)')
    if (-not $m.Success) { throw "cannot read the script's arguments from: $line" }
    $names = @([regex]::Matches($m.Groups['args'].Value, '(?<![\w-])-([A-Za-z]+)') | ForEach-Object { $_.Groups[1].Value })
    if (-not $names.Count) { throw 'it passes no arguments' }
    foreach ($n in $names) { if (@($real | Where-Object { $_ -eq $n }).Count -ne 1) { throw "-$n is not a parameter of Serve-ClipStudio.ps1 (they are: $($real -join ', '))" } }
    foreach ($need in 'Instance', 'PrintUrl') { if ($names -notcontains $need) { throw "-$need is not passed" } }
    foreach ($never in 'TestHooks', 'Seam', 'Once', 'SettingsFile', 'SeenFile', 'LogFile', 'Port', 'Recordings') { if ($names -contains $never) { throw "-$never must not be passed by the start file" } }
    if ($m.Groups['args'].Value -notmatch '-Instance\s+main(\s|$)') { throw 'the instance is not main, the name the Windows start file and the one-copy check use' }
    # the arguments pwsh itself reads, before the script: only these
    $before = $line.Substring(0, $m.Index)
    foreach ($a in [regex]::Matches($before, '(?<![\w-])-([A-Za-z]+)')) { if ($a.Groups[1].Value -notin 'NoProfile', 'File', 'NoLogo') { throw "-$($a.Groups[1].Value) before the script is not an argument this file may give pwsh" } } }

Check 'it keeps the one-copy file where the server writes it (clipstudio-web-main.json in the temp folder), reads it as the Windows start file does, and opens the address with open' {
    $text = (Get-MsCodeLines) -join "`n"
    $serve = [IO.File]::ReadAllText($msServe); $win = [IO.File]::ReadAllText((Join-Path $root 'Start-ClipStudioWeb.ps1'))
    if ($serve -notmatch 'clipstudio-web-\$Instance\.json') { throw 'the server no longer names its address file clipstudio-web-<instance>.json' }
    if ($win -notmatch '\$instance = ''main''') { throw 'the Windows start file no longer uses the instance main' }
    if ($text -notmatch 'clipstudio-web-main\.json') { throw 'the start file does not read clipstudio-web-main.json' }
    if ($text -notmatch '\$\{TMPDIR:-/tmp\}') { throw 'the temp folder is not $TMPDIR (what .NET''s GetTempPath returns on a Mac)' }
    if ($text -notmatch '"Pid"' -or $text -notmatch '"Url"') { throw 'it does not read Url and Pid from the file' }
    if ($text -notmatch 'kill -0') { throw 'it does not check that the first copy is still alive' }
    if ($text -notmatch '(?m)^\s*(/usr/bin/)?open "\$URL"') { throw 'it does not open the address with open' }
    # the server writes exactly the keys it reads
    if ($serve -notmatch 'Url = \$url; Pid = \$PID') { throw 'the server no longer writes Url and Pid into its address file' }
    # the page name is held to the same rule as the Windows start file
    if ($win -notmatch [regex]::Escape('^[a-z][a-z0-9-]{0,30}$') -or $text -notmatch [regex]::Escape('^[a-z][a-z0-9-]{0,30}$')) { throw 'the page-name rule differs from the Windows start file''s' } }

Check 'the server is started so it outlives the Terminal window (nohup, in the background, disowned), as the Windows start file''s server outlives its window, and the way to stop it is printed' {
    $text = (Get-MsCodeLines) -join "`n"
    foreach ($w in 'nohup ', ' &', 'disown', 'pkill -f Serve-ClipStudio.ps1', 'does not stop it') { if ($text.IndexOf($w) -lt 0) { throw "'$w' is missing" } } }

Check 'zsh -n finds no syntax error (only where zsh exists; the PC has none)' {
    $z = Get-Command zsh -ErrorAction SilentlyContinue
    if (-not $z) { Skip 'there is no zsh on this machine: zsh -n is not run (a real Mac must do it)'; return }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-macstart-' + [Guid]::NewGuid().ToString('N') + '.zsh')
    try { [IO.File]::WriteAllBytes($tmp, (Get-MsBytes $msCmdName)); $out = & $z.Source -n $tmp 2>&1; if ($LASTEXITCODE -ne 0) { throw "zsh -n said: $out" } }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }

Check 'the setup page is plain text, names what to install (PowerShell 7, ffmpeg, ffprobe), the start file, how to stop it, and what is withdrawn on a Mac' {
    $t = Get-MsText 'SETUP-MAC.md'
    foreach ($w in 'PowerShell 7', 'pwsh', 'ffmpeg', 'ffprobe', 'brew install', $msCmdName, 'pkill -f Serve-ClipStudio.ps1', 'CLIP_PWSH', 'CLIPSTUDIO_RECORDINGS', 'DaVinci Resolve', 'Not available on this machine') {
        if ($t.IndexOf($w) -lt 0) { throw "the page does not say '$w'" } }
    foreach ($bad in @('/Users/', 'C:\', 'D:\') + @(Get-MsMachineWords)) { if ($t.IndexOf($bad, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "it contains '$bad'" } }
    # it describes where the app looks for ffmpeg: that must still be true in the code
    $c = [IO.File]::ReadAllText((Join-Path $root 'Common.ps1'))
    if ($c -notmatch [regex]::Escape("'/opt/homebrew/bin', '/usr/local/bin'")) { throw 'Common.ps1 no longer looks in the two Homebrew folders for ffmpeg: the page says it does' }
    if ($c -notmatch [regex]::Escape("Join-Path `$script:ToolsDir 'ffmpeg'")) { throw 'Common.ps1 no longer looks in tools/ffmpeg first: the page says it does' } }
Check 'the setup page says the Resolve page and the timeline file are written for a Mac but never tried on one (the F3 read, M20), not that they are not written for a Mac yet' {
    $t = Get-MsText 'SETUP-MAC.md'
    if ($t.IndexOf('- **DaVinci Resolve steps.** The Resolve page and the timeline file are written for a Mac but have never been tried on one.') -lt 0) { throw 'the Resolve line is not the new one' }
    if ($t.IndexOf('not written for a Mac yet') -ge 0) { throw 'it still says the Resolve steps are not written for a Mac yet' } }
Check 'the code''s version (M22): code_version reads VERSION and the commit from the .git files as the server does (Get-ClipCodeVersion), and never runs git (on a Mac without the Command Line Tools /usr/bin/git opens a dialog)' {
    $code = (Get-MsCodeLines) -join "`n"
    foreach ($w in 'code_version() {', '/usr/bin/tr -d '' \t\r\n'' < "$HERE/VERSION"', '/usr/bin/sed -n ''s|^gitdir: ||p'' "$g"', '"$g/commondir"', '"$common/packed-refs"', 'sha="${sha[1,7]}"', '''^[0-9a-f]{7}$''', 'v="$v ($sha)"',
                   'info_version() {', '/usr/bin/sed -n ''s/.*"Version":"\([^"]*\)".*/\1/p'' "$INFO"') { if ($code.IndexOf($w) -lt 0) { throw "the start file is missing: $w" } }
    foreach ($l in Get-MsCodeLines) { if ($l -match '(^|[\s;|&(])(/usr/bin/)?git\s') { throw "the start file runs git: $($l.Trim())" } }
    $core = [IO.File]::ReadAllText((Join-Path $root 'Serve-Core.ps1'))
    foreach ($w in 'function Get-ClipCodeVersion', "-replace '\s', ''", "Join-Path `$g 'commondir'", "Join-Path `$common 'packed-refs'", "`$v = `"`$v (`$(`$sha.Substring(0, 7)))`"") { if ($core.IndexOf($w) -lt 0) { throw "Serve-Core.ps1 is missing: $w" } }
    $srv = [IO.File]::ReadAllText($msServe)
    if ($srv.IndexOf("Version = [string]`$ClipShared.Version }") -lt 0) { throw 'the server does not write its Version into the one-copy file' } }
Check 'a start that finds an engine from older code (M22): replaced only when its version differs, it is Clip Studio''s own server, and the jobs answer came back with no job of his; otherwise kept, and the app is told (OLD)' {
    $t = Get-MsText $msCmdName
    $i = $t.IndexOf('OLD_SAID=""'); $j = $t.IndexOf('if [[ -z "$URL" ]]; then', [Math]::Max(0, $i)); if ($i -lt 0 -or $j -lt 0) { throw 'the older-engine block is not before the start' }
    $b = $t.Substring($i, $j - $i)
    foreach ($w in 'RUN_VER="$(info_version)"; CODE_VER="$(code_version)"', 'if [[ -n "$CODE_VER" && "$RUN_VER" != "$CODE_VER" ]] && is_our_server "$RUN_PID"; then', 'OLD_OUT="$(list_running_jobs "$RUN_PID")"; OLD_RC=$?',
                   'OLD_HIS=( ${(M)${(f)OLD_OUT}:#JOB *} )', 'if [[ $OLD_RC -eq 0 ]] && (( ${#OLD_HIS} == 0 )); then', 'stop_server "$RUN_PID"', 'if ! kill -0 "$RUN_PID" 2>/dev/null; then URL=""; OURS=""') { if ($b.IndexOf($w) -lt 0) { throw "the block is missing: $w" } }
    if (([regex]::Matches($b, 'stop_server ')).Count -ne 1) { throw 'the block stops more than once' }
    if ($b.IndexOf('stop_server') -lt $b.IndexOf('(( ${#OLD_HIS} == 0 ))')) { throw 'it stops before asking about jobs' }
    if ($t.IndexOf('[[ -n "$OLD_SAID" ]] && print -r -- "OLD $OLD_SAID"') -lt 0) { throw '--serve-only does not say OLD' }
    # the rule that an app stops at quit only the engine it started: a kept older engine is never OURS (OURS is set only by the take-back or the new start)
    if ([regex]::Matches($t, '(?m)^\s*(OURS="[^"]+"|.*; then OURS=)').Count -ne 2) { throw 'OURS is set somewhere new' } }
Check 'the quit asks only about his jobs (M22): list_running_jobs tells BACKGROUND jobs from his (JOB; an engine with no Background mark counts all as his), and --jobs WORDS, the watcher, road c''s quit and the older-engine start count only JOB lines' {
    $t = Get-MsText $msCmdName
    foreach ($w in 're=''"Id":"([^"]*)","Kind":"([^"]*)","Page":"[^"]*","State":"running"(,"Background":(true|false))?''',
                   'if [[ "${match[4]}" == true ]]; then print -r -- "BACKGROUND ${match[2]} ${match[1]}"; else print -r -- "JOB ${match[2]} ${match[1]}"; fi',
                   'his_jobs() {', 'for l in ${(f)1}; do [[ "$l" == "JOB "* ]] && print -r -- "$l"; done',
                   'JOBS=( ${(M)ALL:#JOB *} )', '(( ${#JOBS} )) && print -r -- "WORDS $(jobs_words $JOBS)"',
                   'LINES="$(his_jobs "$LINES")"', 'running=( ${(M)${(f)out}:#JOB *} )', 'if [[ -n "$(his_jobs "$(list_running_jobs "$OURS")")" ]]; then', 'OLD_HIS=( ${(M)${(f)OLD_OUT}:#JOB *} )') {
        if ($t.IndexOf($w) -lt 0) { throw "the start file is missing: $w" } }
    # the pattern, as .NET reads it (the same extended regular expression), on the server's own key order: his, a background one, an old engine's job with no mark
    $re = [regex]::Match($t, "(?m)^\s*re='([^']+)'").Groups[1].Value
    $json = '[{"Id":"a1","Kind":"home.process","Page":"home","State":"running","Background":false,"Pid":1},{"Id":"b2","Kind":"review.formats","Page":"review","State":"running","Background":true,"Pid":2},' +
            '{"Id":"c3","Kind":"editor.make","Page":"editor","State":"running","Pid":3},{"Id":"d4","Kind":"review.make","Page":"review","State":"done","Background":false,"Pid":4}]'
    $got = @([regex]::Matches($json, $re) | ForEach-Object { $(if ($_.Groups[4].Value -eq 'true') { 'BACKGROUND' } else { 'JOB' }) + ' ' + $_.Groups[2].Value + ' ' + $_.Groups[1].Value })
    Equal ($got -join '|') 'JOB home.process a1|BACKGROUND review.formats b2|JOB editor.make c3' }
