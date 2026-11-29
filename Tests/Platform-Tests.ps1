# What this machine is (Platform.ps1): the one place the app asks which PowerShell runs it, where the temp folder is,
# what a program is called, where the user's data lives, how a hidden child starts, which processes are its own jobs,
# and the two answers that differ between PowerShell 5.1 and 7 (dates in JSON, escaping in an address).
# Every check runs under Windows PowerShell 5.1 AND PowerShell 7, and says the same thing under both.
# Dot-sourced by Run-Tests.ps1 (Check, Equal, $root, $tmp come from there); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Platform-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$plAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($plAlone -and $PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) { $env:CLIP_TESTS_NO_REAL_TOOLS = '1' }      # JOIN 3: run alone on a real Mac, the real-tools guard is on (Platform.ps1 Test-ClipNoRealTools), as Tests\Run-Tests.ps1 turns it on there
if ($plAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
    . (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Hook-Cover.ps1')
    $tmp = Join-Path (Get-ClipTempDir) ('clipstudio-platform-tests-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $tmp)
}
Write-Output 'What this machine is (Platform.ps1):'
$plT = Join-Path $tmp ('platform-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $plT | Out-Null
$plCore = ($PSVersionTable.PSEdition -eq 'Core')

Check 'Common.ps1 loads the seam, and this PC is Windows, not a Mac' {
    foreach ($fn in 'Test-ClipIsWindows', 'Test-ClipIsMac', 'Get-ClipHostExe', 'Get-ClipTempDir', 'Get-ClipToolName', 'Get-ClipDataDir', 'Get-ClipHiddenStyle', 'Get-ClipChildArgLine', 'Start-ClipChild', 'Get-ClipHostProcess', 'Stop-ClipProcessTree', 'ConvertFrom-ClipJson', 'ConvertTo-ClipUrlPart') {
        if (-not (Get-Command $fn -CommandType Function -ErrorAction SilentlyContinue)) { throw "$fn is not loaded" } }
    Equal (Test-ClipIsWindows) $true; Equal (Test-ClipIsMac) $false }
Check 'the PowerShell running now is named by its own full path: powershell.exe under 5.1, pwsh.exe under 7, and it is this very process' {
    $exe = Get-ClipHostExe; if (-not [IO.Path]::IsPathRooted($exe) -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "not a full path to a file: $exe" }
    Equal ([IO.Path]::GetFileName($exe).ToLowerInvariant()) $(if ($plCore) { 'pwsh.exe' } else { 'powershell.exe' })
    $me = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName; if ($exe -ine $me) { throw "the seam says '$exe', this process is '$me'" } }
Check 'a child started through the seam runs under the same PowerShell as its parent (edition and version)' {
    $f = Join-Path $plT 'host.txt'; $s = Join-Path $plT 'host.ps1'
    [IO.File]::WriteAllText($s, "param([string]`$Out)`r`n[IO.File]::WriteAllText(`$Out, (`$PSVersionTable.PSEdition + ' ' + `$PSVersionTable.PSVersion.Major + '.' + `$PSVersionTable.PSVersion.Minor))`r`n")
    $p = Start-ClipChild -Script $s -More "-Out `"$f`"" -Wait; Equal $p.ExitCode 0
    Equal ([IO.File]::ReadAllText($f)) ($PSVersionTable.PSEdition + ' ' + $PSVersionTable.PSVersion.Major + '.' + $PSVersionTable.PSVersion.Minor)
    $o = & (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -Command '$PSVersionTable.PSEdition'; Equal (@($o) -join '') $PSVersionTable.PSEdition }
Check 'the hidden child line is the one the app always used on Windows, and has no -WindowStyle elsewhere' {
    Equal (Get-ClipChildArgLine 'C:\a b\x.ps1' '-Path "y" -Quiet') '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\a b\x.ps1" -Path "y" -Quiet'
    Equal (Get-ClipChildArgLine 'C:\x.ps1') '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\x.ps1"'
    $h = Get-ClipHiddenStyle; Equal $h.Count 1; Equal $h.WindowStyle 'Hidden'
    & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }
        Equal (Get-ClipChildArgLine '/a b/x.ps1' '-Quiet') '-NoProfile -ExecutionPolicy Bypass -File "/a b/x.ps1" -Quiet'; Equal ((Get-ClipHiddenStyle).Count) 0 } }
Check 'the temp folder is %TEMP% when it is set (read when asked), and the system one without a trailing slash when it is not' {
    Equal (Get-ClipTempDir) $env:TEMP
    $was = $env:TEMP; try { $env:TEMP = $plT; Equal (Get-ClipTempDir) $plT; Remove-Item Env:\TEMP; $t = Get-ClipTempDir
        if (-not $t -or $t.EndsWith('\') -or $t.EndsWith('/') -or -not (Test-Path -LiteralPath $t -PathType Container)) { throw "got '$t'" } } finally { $env:TEMP = $was } }
Check 'a program is ffmpeg.exe on Windows and ffmpeg on a Mac' {
    Equal (Get-ClipToolName 'ffmpeg') 'ffmpeg.exe'; Equal (Get-ClipToolName 'ffprobe') 'ffprobe.exe'
    & { function Test-ClipIsWindows { $false }; Equal (Get-ClipToolName 'ffmpeg') 'ffmpeg' } }
Check 'the user''s data folders are %APPDATA%, %LOCALAPPDATA% and %USERPROFILE% on Windows; on a Mac, Library/Application Support and the home folder' {
    Equal (Get-ClipDataDir 'Roaming') $env:APPDATA; Equal (Get-ClipDataDir 'Local') $env:LOCALAPPDATA; Equal (Get-ClipDataDir 'Home') $env:USERPROFILE; Equal (Get-ClipDataDir) $env:USERPROFILE
    & { function Test-ClipIsWindows { $false }; function Test-ClipIsMac { $true }
        Equal (Get-ClipDataDir 'Home') $HOME; Equal (Get-ClipDataDir 'Local') (Join-Path (Join-Path $HOME 'Library') 'Application Support') } }
Check 'the app''s own jobs are found whichever PowerShell runs them: this process is in the list, and so is a child by its script name, and stopping it stops it' {
    $all = @(Get-ClipHostProcess); if (-not @($all | Where-Object { [int]$_.ProcessId -eq $PID })) { throw "this process ($PID) is not in the list of $($all.Count)" }
    $s = Join-Path $plT 'plat-sleeper.ps1'; [IO.File]::WriteAllText($s, "Start-Sleep -Seconds 60`r`n")
    $p = Start-ClipChild -Script $s; try {
        $seen = $null; for ($i = 0; $i -lt 40 -and -not $seen; $i++) { Start-Sleep -Milliseconds 250; $seen = @(Get-ClipHostProcess | Where-Object { [string]$_.CommandLine -match 'plat-sleeper\.ps1' }) | Select-Object -First 1 }
        if (-not $seen) { throw 'the child running plat-sleeper.ps1 was not found' }; Equal ([int]$seen.ProcessId) $p.Id
        Equal (([string]$seen.Name).ToLowerInvariant()) ([IO.Path]::GetFileName((Get-ClipHostExe)).ToLowerInvariant())
    } finally { Stop-ClipProcessTree $p }
    if (-not $p.WaitForExit(10000)) { throw 'the child was not stopped' } }
Check 'a date-looking string read from the app''s own JSON stays the same string under 5.1 and under 7' {
    $j = ConvertFrom-ClipJson '{"a":"2031-01-02T04:00:00","b":"2031-03-04 05:06:07","c":"2031-01-02T04:00:00Z","n":3}'
    foreach ($k in 'a', 'b', 'c') { if ($j.$k -isnot [string]) { throw "$k came back as $($j.$k.GetType().Name)" } }
    Equal $j.a '2031-01-02T04:00:00'; Equal $j.b '2031-03-04 05:06:07'; Equal $j.c '2031-01-02T04:00:00Z'; Equal $j.n 3
    Equal ([datetime]::ParseExact($j.a, 's', [Globalization.CultureInfo]::InvariantCulture).Hour) 4 }
Check 'the JSON wrapper gives lists, one-item lists, piped lines and bad JSON exactly as this host''s own ConvertFrom-Json does' {
    foreach ($t in '[1,2,3]', '[1]', '[]', '{"x":[1]}', '"s"', '{"x":{"y":"2031-01-02T04:00:00"}}') {
        $a = @($t | ConvertFrom-Json); $b = @($t | ConvertFrom-ClipJson); Equal $b.Count $a.Count
        $na = @($t | ConvertFrom-Json | ForEach-Object { $_ }); $nb = @($t | ConvertFrom-ClipJson | ForEach-Object { $_ }); Equal $nb.Count $na.Count }
    $f = Join-Path $plT 'lines.json'; [IO.File]::WriteAllText($f, "{`r`n  `"a`": 1,`r`n  `"when`": `"2031-01-02T04:00:00`"`r`n}`r`n")
    $l = Get-Content $f | ConvertFrom-ClipJson; Equal $l.a 1; Equal $l.when '2031-01-02T04:00:00'
    $r = Get-Content $f -Raw | ConvertFrom-ClipJson; Equal $r.when '2031-01-02T04:00:00'
    $threw = $false; try { [void]('{"a":' | ConvertFrom-ClipJson) } catch { $threw = $true }; Equal $threw $true }
Check 'one part of an address is escaped the same under 5.1 and 7: ( ) ! '' * are kept, everything else as EscapeDataString' {
    Equal (ConvertTo-ClipUrlPart '2026-01-02 03-04-05 (take 1).mkv') '2026-01-02%2003-04-05%20(take%201).mkv'
    $all = -join (32..126 | ForEach-Object { [char]$_ })
    Equal (ConvertTo-ClipUrlPart $all) "%20!%22%23%24%25%26'()*%2B%2C-.%2F0123456789%3A%3B%3C%3D%3E%3F%40ABCDEFGHIJKLMNOPQRSTUVWXYZ%5B%5C%5D%5E_%60abcdefghijklmnopqrstuvwxyz%7B%7C%7D~"
    Equal ([Uri]::UnescapeDataString((ConvertTo-ClipUrlPart $all))) $all; Equal (ConvertTo-ClipUrlPart '100%28') '100%2528' }
Check 'a recording''s path becomes the same timeline address under 5.1 and 7 (take 1 keeps its brackets), and a Mac path (/Users/...) becomes file:///Users/... and comes back' {
    if (-not (Get-Command ConvertTo-FileUrl -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Resolve-Timeline.ps1') }
    $p = 'D:\My Videos\2026-01-02 03-04-05 (take 1).mkv'; $u = ConvertTo-FileUrl $p; Equal $u 'file:///D:/My%20Videos/2026-01-02%2003-04-05%20(take%201).mkv'; Equal (ConvertFrom-FileUrl $u) $p
    & { function Test-ClipIsWindows { $false }; $m = '/Users/me/Movies/2026-01-02 03-04-05 (take 1).mov'; $mu = ConvertTo-FileUrl $m; Equal $mu 'file:///Users/me/Movies/2026-01-02%2003-04-05%20(take%201).mov'; Equal (ConvertFrom-FileUrl $mu) $m } }
# ----- P1 (11-28): the platform answers the pages ask for -----
# Each Windows answer is compared with the call the screens make today; each Mac branch runs here through the pretend
# seam (CLIP_PLATFORM_TEST=1, CLIP_PLATFORM=mac) with stand-ins for security, osascript, open, xcode-select and python3
# first on the PATH, which record their arguments. Nothing here opens a window, touches the Recycle Bin or the owner's
# keychain: file actions go through CLIP_FILEOPS_STUB, and the Windows key store through its stand-in (CLIP_KEYSTORE_DIR): no check writes the real user environment.
$plSt = Join-Path $plT 'standins'; [void](New-Item -ItemType Directory -Force $plSt)
$plLog = Join-Path $plT 'standins.log'
$plRec = '$l = [string]$env:PL_STANDIN_LOG; if ($l) { [IO.File]::AppendAllText($l, ((ConvertTo-Json -Compress -InputObject ([ordered]@{ tool = $plTool; args = @($args | ForEach-Object { [string]$_ }) })) + "`n")) }'
[IO.File]::WriteAllText((Join-Path $plSt 'osascript.ps1'), "`$plTool = 'osascript'`r`n$plRec`r`n" + @'
if ($env:PL_OSA -eq 'delete' -and $args[1] -match 'POSIX file "(.*)"$') { [IO.File]::Delete(($Matches[1] -replace '\\"', '"' -replace '\\\\', '\')); exit 0 }
Write-Output 'execution error: Not authorised to send Apple events to Finder. (-1743)'; exit 1
'@)
[IO.File]::WriteAllText((Join-Path $plSt 'open.ps1'), "`$plTool = 'open'`r`n$plRec`r`nexit 0`r`n")
[IO.File]::WriteAllText((Join-Path $plSt 'xcode-select.ps1'), "`$plTool = 'xcode-select'`r`n$plRec`r`nexit ([int]`$env:PL_XCS)`r`n")
[IO.File]::WriteAllText((Join-Path $plSt 'python3.ps1'), "`$plTool = 'python3'`r`n$plRec`r`nexit 0`r`n")
[IO.File]::WriteAllText((Join-Path $plSt 'security.ps1'), "`$plTool = 'security'`r`n$plRec`r`n" + @'
# -i: the commands come on standard input, one per line (each logged as tool security-stdin with the -w value written as its length only)
$f = [string]$env:PL_SEC_STORE; $s = @{}; if ([IO.File]::Exists($f)) { foreach ($p in (Get-Content -LiteralPath $f -Raw | ConvertFrom-Json).PSObject.Properties) { $s[$p.Name] = [string]$p.Value } }
function Invoke-PlSec([string[]]$a) {
    $o = @{}; for ($i = 1; $i -lt $a.Count; $i++) { $x = [string]$a[$i]; if ($x -in '-s', '-a', '-w', '-l' -and $i + 1 -lt $a.Count) { $o[$x] = [string]$a[$i + 1]; $i++ } elseif ($x -eq '-w') { $o['print'] = $true } }
    $k = "$($o['-s'])|$($o['-a'])"
    switch ([string]$a[0]) {
        'add-generic-password' { $s[$k] = $o['-w']; [IO.File]::WriteAllText($f, (ConvertTo-Json $s)); return 0 }
        'find-generic-password' { if (-not $s.ContainsKey($k)) { return 44 }; if ($o['print']) { [Console]::Out.WriteLine($s[$k]) } else { [Console]::Out.WriteLine('keychain: "login.keychain-db"') }; return 0 }
        'delete-generic-password' { if (-not $s.ContainsKey($k)) { return 44 }; $s.Remove($k); [IO.File]::WriteAllText($f, (ConvertTo-Json $s)); return 0 }
    }
    return 2
}
if ($args.Count -eq 1 -and [string]$args[0] -eq '-i') {
    $code = 0
    while ($null -ne ($line = [Console]::In.ReadLine())) {
        $t = @([regex]::Matches($line, '"([^"]*)"|(\S+)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
        $shown = @(); for ($i = 0; $i -lt $t.Count; $i++) { if ($i -gt 0 -and $t[$i - 1] -eq '-w') { $shown += "<$($t[$i].Length) letters>" } else { $shown += $t[$i] } }
        $l = [string]$env:PL_STANDIN_LOG; if ($l) { [IO.File]::AppendAllText($l, ((ConvertTo-Json -Compress -InputObject ([ordered]@{ tool = 'security-stdin'; args = @($shown) })) + "`n")) }
        $code = Invoke-PlSec $t
    }
    exit $code
}
exit (Invoke-PlSec @($args | ForEach-Object { [string]$_ }))
'@)
# Runs $Body as a Mac: the pretend seam on, the stand-ins first on the PATH, every seam this file sets put back after.
function Invoke-PlAsMac([scriptblock]$Body) {
    $keep = @{}; foreach ($n in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'PATH', 'PL_STANDIN_LOG', 'PL_SEC_STORE', 'CLIP_TRASH_DIR', 'CLIP_FILEOPS_STUB', 'CLIP_BROWSER_EXE', 'CLIPSTUDIO_PYTHON') { $keep[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:PATH = $plSt + [IO.Path]::PathSeparator + $env:PATH; $env:PL_STANDIN_LOG = $plLog
        if (Test-Path -LiteralPath $plLog) { Remove-Item -LiteralPath $plLog -Force }
        # JOIN 3: the four tools that reach something real on a Mac are THIS file's stand-ins, asserted before anything is done (on a real Mac too)
        foreach ($tn in 'security', 'osascript', 'open', 'xcode-select') { $tf = Get-ClipMacTool $tn; if ($tf -ne (Join-Path $plSt "$tn.ps1")) { throw "the stand-in for $tn is not the one found ('$tf'): nothing was done" } }
        & $Body
    } finally { foreach ($n in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($n, $keep[$n], 'Process') } }
}
function Get-PlCalls { if (-not (Test-Path -LiteralPath $plLog)) { return @() }; return @(Get-Content -LiteralPath $plLog | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }

Check 'P1''s answers are loaded: capabilities, the lock, the bin, show file, the browser, the key store, the typeface file, Python' {
    foreach ($fn in 'Get-ClipCapabilities', 'Use-ClipFileLock', 'Test-ClipFileLockHeld', 'Remove-ClipFileToBin', 'Show-ClipFile', 'Get-ClipShowFileCall', 'Get-ClipBrowserExe', 'Save-AiKey', 'Remove-AiKey', 'Test-AiKeyThere', 'Get-AiKey', 'Get-ClipFontFile', 'Get-ClipFontFileSaid', 'Find-ClipPython', 'Get-ClipMacTool', 'Invoke-ClipToolTimed') {
        if (-not (Get-Command $fn -CommandType Function -ErrorAction SilentlyContinue)) { throw "$fn is not loaded" } } }
Check 'the pretend seam: CLIP_PLATFORM is read only with CLIP_PLATFORM_TEST=1, and then both answers follow it' {
    $a = $env:CLIP_PLATFORM_TEST; $b = $env:CLIP_PLATFORM
    try {
        $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_PLATFORM = 'mac'; Equal (Test-ClipIsWindows) $true; Equal (Test-ClipIsMac) $false
        $env:CLIP_PLATFORM_TEST = '1'; Equal (Test-ClipIsWindows) $false; Equal (Test-ClipIsMac) $true; Equal (Get-ClipToolName 'ffmpeg') 'ffmpeg'
        $env:CLIP_PLATFORM = 'windows'; Equal (Test-ClipIsWindows) $true; Equal (Test-ClipIsMac) $false
        $env:CLIP_PLATFORM = 'beos'; Equal (Test-ClipIsWindows) $true; Equal (Test-ClipIsMac) $false
    } finally { $env:CLIP_PLATFORM_TEST = $a; $env:CLIP_PLATFORM = $b }
    Equal (Test-ClipIsWindows) $true; Equal (Get-ClipToolName 'ffmpeg') 'ffmpeg.exe' }

Check 'what this PC can do: on Windows every answer is what the routes ask today (camera, Streamlabs, CapCut kit, bin, show file and key store: Windows), the browser is Edge where Hook-Cover looks' {
    $c = Get-ClipCapabilities
    Equal (@($c.Keys) -join ',') 'Windows,Mac,Camera,Streamlabs,CapCut,Resolve,Browser,Bin,Keychain,ShowFile,KeyStore'
    Equal $c.Windows $true; Equal $c.Mac $false; Equal $c.Camera $true; Equal $c.Streamlabs $true; Equal $c.CapCut $true; Equal $c.Resolve $true
    Equal $c.Bin $true; Equal $c.Keychain $false; Equal $c.ShowFile $true; Equal $c.KeyStore $true
    Equal $c.Browser ([bool](Get-EdgePath))
    foreach ($k in @($c.Keys)) { if ($c[$k] -isnot [bool]) { throw "$k is a $($c[$k].GetType().Name), not a bool" } } }
Check 'what a Mac can do (pretend): no camera, Streamlabs or CapCut kit, no Resolve until Get-ResolveInfo finds it; the bin, show file and the Keychain through Apple''s own tools; the browser only when there is one' {
    Invoke-PlAsMac {
        $env:CLIP_BROWSER_EXE = Join-Path $plT 'no-such-browser'
        $c = & { function Get-ResolveInfo { [pscustomobject]@{ Installed = $false } }; function Get-CapCutDraftsDir { $null }; Get-ClipCapabilities }
        Equal $c.Windows $false; Equal $c.Mac $true; Equal $c.Camera $false; Equal $c.Streamlabs $false; Equal $c.CapCut $false; Equal $c.Resolve $false
        Equal $c.Bin $true; Equal $c.Keychain $true; Equal $c.ShowFile $true; Equal $c.KeyStore $true; Equal $c.Browser $false
        $fake = Join-Path $plT 'Google Chrome'; [IO.File]::WriteAllText($fake, ''); $env:CLIP_BROWSER_EXE = $fake; Equal (Get-ClipCapabilities).Browser $true
        & { function Get-ResolveInfo { [pscustomobject]@{ Installed = $true } }; function Get-CapCutDraftsDir { '/Users/me/Movies/CapCut' }; $d = Get-ClipCapabilities; Equal $d.Resolve $true; Equal $d.CapCut $true }
        & { function Get-ClipMacTool { $null }; $d = Get-ClipCapabilities; Equal $d.Keychain $false; Equal $d.KeyStore $false; Equal $d.ShowFile $false; Equal $d.Bin $true } } }

Check 'the lock (the one door): the script''s answer comes back (with its arguments), the lock is held while it runs, a second take of the same name in the same runspace goes straight in (re-entrant: only the outermost lets go), -RunAnyway runs it too, and the file is gone after on Windows' {
    $n = 'p1-test-' + [Guid]::NewGuid().ToString('N'); $f = Get-ClipLockFile $n
    Equal (Split-Path $f -Parent) (Join-Path (Get-ClipTempDir) 'clipstudio-locks')
    Equal (Use-ClipFileLock -Name $n -Script { param($a, $b) $a + $b } -ArgumentList 2, 3) 5
    $inner = Use-ClipFileLock -Name $n -Script {
        $held = Test-ClipFileLockHeld $n
        $second = Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 'second' }
        $after = Test-ClipFileLockHeld $n
        $any = Use-ClipFileLock -Name $n -TimeoutMs 100 -RunAnyway -Script { 'ran anyway' }
        @($held, $second, $after, $any) }
    Equal $inner[0] $true; Equal $inner[1] 'second'; Equal $inner[2] $true; Equal $inner[3] 'ran anyway'
    Equal (Test-ClipFileLockHeld $n) $false; Equal ([IO.File]::Exists($f)) $false; Equal ([bool]$script:ClipLocksHeld[$n]) $false
    $threw = $false; try { Use-ClipFileLock -Name $n -Script { throw 'inside' } } catch { $threw = ($_.Exception.Message -eq 'inside') }; Equal $threw $true; Equal (Test-ClipFileLockHeld $n) $false
    Equal (Split-Path (Get-ClipLockFile 'ClipStudioAfterStream-a b/c:d') -Leaf) 'ClipStudioAfterStream-a_b_c_d.lock' }
Check 'the lock without delete-on-close (the Mac way, pretend): held, taken again inside itself, let go; the file stays in the temp folder' {
    Invoke-PlAsMac {
        $n = 'p1-mac-' + [Guid]::NewGuid().ToString('N'); $f = Get-ClipLockFile $n
        $r = Use-ClipFileLock -Name $n -Script { $b = Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 'in again' }; @((Test-ClipFileLockHeld $n), $b) }
        Equal $r[0] $true; Equal $r[1] 'in again'; Equal (Test-ClipFileLockHeld $n) $false; Equal ([IO.File]::Exists($f)) $true
        Equal (Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 'again' }) 'again'; Remove-Item -LiteralPath $f -Force } }
Check 'the lock across processes: while a child of this PowerShell holds it, this process waits for it (or is refused at once); a killed holder leaves it free' {
    $n = 'p1-x-' + [Guid]::NewGuid().ToString('N'); $mark = Join-Path $plT "$n.started"; $s = Join-Path $plT 'plat-locker.ps1'
    [IO.File]::WriteAllText($s, "param([string]`$Name, [string]`$Mark, [int]`$Ms)`r`n. '$((Join-Path $root 'Platform.ps1') -replace "'", "''")'`r`nUse-ClipFileLock -Name `$Name -Script { [IO.File]::WriteAllText(`$Mark, 'held'); Start-Sleep -Milliseconds `$Ms }`r`n")
    $p = Start-ClipChild -Script $s -More "-Name $n -Mark `"$mark`" -Ms 2500"
    try {
        for ($i = 0; $i -lt 200 -and -not [IO.File]::Exists($mark); $i++) { Start-Sleep -Milliseconds 50 }; if (-not [IO.File]::Exists($mark)) { throw 'the child never took the lock' }
        Equal (Test-ClipFileLockHeld $n) $true
        $busy = $false; try { [void](Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 1 }) } catch { $busy = $true }; Equal $busy $true
        $sw = [Diagnostics.Stopwatch]::StartNew(); $got = Use-ClipFileLock -Name $n -TimeoutMs 15000 -Script { 'mine' }; $ms = $sw.ElapsedMilliseconds
        Equal $got 'mine'; if ($ms -lt 300) { throw "it did not wait for the child ($ms ms)" }
        if (-not $p.WaitForExit(15000)) { throw 'the child did not end' }; Equal $p.ExitCode 0
    } finally { if (-not $p.HasExited) { Stop-ClipProcessTree $p } }
    Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue
    $p2 = Start-ClipChild -Script $s -More "-Name $n -Mark `"$mark`" -Ms 60000"
    try { for ($i = 0; $i -lt 200 -and -not [IO.File]::Exists($mark); $i++) { Start-Sleep -Milliseconds 50 }; Equal (Test-ClipFileLockHeld $n) $true } finally { Stop-ClipProcessTree $p2 }
    if (-not $p2.WaitForExit(10000)) { throw 'the holder was not stopped' }
    Equal (Use-ClipFileLock -Name $n -TimeoutMs 3000 -Script { 'free' }) 'free' }

# ---------- THE LOCK, the one door (join of P1..P12): both shapes, the old app's mutex, who holds it, giving up, and no second door ----------
function Start-PlLockChild([string]$Body, [string]$Mark) {
    # a child of this PowerShell that loads Platform.ps1 only and runs $Body; $Mark is written once it holds what $Body takes
    $s = Join-Path $plT ('plat-door-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    [IO.File]::WriteAllText($s, "param([string]`$Mark)`r`n. '$((Join-Path $root 'Platform.ps1') -replace "'", "''")'`r`n$Body`r`n")
    $p = Start-ClipChild -Script $s -More "-Mark `"$Mark`""
    for ($i = 0; $i -lt 300 -and -not [IO.File]::Exists($Mark) -and -not $p.HasExited; $i++) { Start-Sleep -Milliseconds 50 }
    if (-not [IO.File]::Exists($Mark)) { Stop-ClipProcessTree $p; throw 'the child never took it' }
    return $p
}
Check 'the door''s second shape (Enter-ClipFileLock / Exit-ClipFileLock): the body runs in the caller''s own scope (a variable it sets is seen after), the pair nests inside itself and inside Use-ClipFileLock, only the outermost Exit lets go, a token let go twice does nothing' {
    $n = 'door-pair-' + [Guid]::NewGuid().ToString('N')
    $t = Enter-ClipFileLock -Name $n -TimeoutMs 2000
    try {
        $plSetInBody = 'set in the body'
        $t2 = Enter-ClipFileLock -Name $n -TimeoutMs 0; Equal $t2.Held $true
        $deep = Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { $t3 = Enter-ClipFileLock -Name $n -TimeoutMs 0; try { 'three deep' } finally { Exit-ClipFileLock $t3 } }
        Exit-ClipFileLock $t2; Exit-ClipFileLock $t2
        Equal (Test-ClipFileLockHeld $n) $true; Equal $script:ClipLocksHeld[$n].Depth 1
    } finally { Exit-ClipFileLock $t }
    Equal $plSetInBody 'set in the body'; Equal $deep 'three deep'
    Equal (Test-ClipFileLockHeld $n) $false; Equal ([bool]$script:ClipLocksHeld[$n]) $false
    $a = Enter-ClipFileLock -Name $n -TimeoutMs 100 -RunAnyway; Equal $a.Held $true; Exit-ClipFileLock $a }
Check 'an exception inside the locked body lets go at once, in both shapes: the next taker (another process) gets in with no wait' {
    $n = 'door-throw-' + [Guid]::NewGuid().ToString('N'); $probe = Join-Path $plT "$n.ps1"; $out = Join-Path $plT "$n.txt"
    [IO.File]::WriteAllText($probe, "param([string]`$Name, [string]`$Out)`r`n. '$((Join-Path $root 'Platform.ps1') -replace "'", "''")'`r`ntry { [void](Use-ClipFileLock -Name `$Name -TimeoutMs 0 -Script { 1 }); [IO.File]::WriteAllText(`$Out, 'got') } catch { [IO.File]::WriteAllText(`$Out, 'busy') }`r`n")
    foreach ($shape in 'script', 'pair') {
        $threw = ''
        try {
            if ($shape -eq 'script') { Use-ClipFileLock -Name $n -Script { throw 'inside the script' } }
            else { $t = Enter-ClipFileLock -Name $n; try { throw 'inside the pair' } finally { Exit-ClipFileLock $t } }
        } catch { $threw = $_.Exception.Message }
        Equal $threw "inside the $shape"; Equal (Test-ClipFileLockHeld $n) $false
        Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        $p = Start-ClipChild -Script $probe -More "-Name $n -Out `"$out`"" -Wait; Equal ([IO.File]::ReadAllText($out)) 'got' } }
Check 'the busy sentence names the lock and who holds it: a child holding it through the door is named by its process id; -RunAnyway hands back a token that holds nothing' {
    $n = 'door-who-' + [Guid]::NewGuid().ToString('N'); $mark = Join-Path $plT "$n.held"
    $p = Start-PlLockChild "Use-ClipFileLock -Name '$n' -Script { [IO.File]::WriteAllText(`$Mark, 'held'); Start-Sleep -Seconds 30 }" $mark
    try {
        $said = ''; try { [void](Enter-ClipFileLock -Name $n -TimeoutMs 300) } catch [TimeoutException] { $said = $_.Exception.Message }
        if ($said -notlike "Busy: another job holds '$n' (held by process $($p.Id) (*); waited *s).") { throw "it said: $said" }
        $t = Enter-ClipFileLock -Name $n -TimeoutMs 100 -RunAnyway; Equal $t.Held $false; Exit-ClipFileLock $t; Equal (Test-ClipFileLockHeld $n) $true
    } finally { Stop-ClipProcessTree $p } }
Check 'on Windows the door waits for the app before this build too: a child holding ONLY the old named mutex makes it refuse at once (TimeoutMs 0) and wait otherwise, and Test-ClipFileLockHeld sees it; a Mac (pretend) does not take the mutex at all' {
    if (-not (Test-ClipIsWindows)) { Skip 'not Windows: there is no named mutex across processes to wait for'; return }
    $n = 'door-old-' + [Guid]::NewGuid().ToString('N'); $mark = Join-Path $plT "$n.held"
    $p = Start-PlLockChild "`$m = New-Object Threading.Mutex(`$false, '$n'); [void]`$m.WaitOne(); [IO.File]::WriteAllText(`$Mark, 'held'); Start-Sleep -Milliseconds 2500; `$m.ReleaseMutex(); `$m.Dispose()" $mark
    try {
        Equal (Test-ClipFileLockHeld $n) $true
        $said = ''; try { [void](Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 1 }) } catch [TimeoutException] { $said = $_.Exception.Message }
        if ($said -notlike "Busy: another job holds '$n' (held by a process that wrote no id: an older Clip Studio, or one that is ending; waited *s).") { throw "it said: $said" }
        $mac = Invoke-PlAsMac { Use-ClipFileLock -Name $n -TimeoutMs 0 -Script { 'the Mac way: the lock file only' } }; Equal $mac 'the Mac way: the lock file only'
        $sw = [Diagnostics.Stopwatch]::StartNew(); $got = Use-ClipFileLock -Name $n -TimeoutMs 15000 -Script { 'mine' }; $ms = $sw.ElapsedMilliseconds
        Equal $got 'mine'; if ($ms -lt 300) { throw "it did not wait for the old mutex ($ms ms)" }
    } finally { try { if (-not $p.HasExited) { Stop-ClipProcessTree $p } } catch { } } }
Check 'a wait can be given up: -StopCheck answering true ends Enter-ClipFileLock with $null (a make cancelled while it waits), and nothing is left held' {
    $n = 'door-stop-' + [Guid]::NewGuid().ToString('N'); $mark = Join-Path $plT "$n.held"
    $p = Start-PlLockChild "Use-ClipFileLock -Name '$n' -Script { [IO.File]::WriteAllText(`$Mark, 'held'); Start-Sleep -Seconds 30 }" $mark
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew(); $t = Enter-ClipFileLock -Name $n -TimeoutMs -1 -StopCheck { $sw.ElapsedMilliseconds -gt 400 }; $ms = $sw.ElapsedMilliseconds
        if ($null -ne $t) { throw 'it got a token while another held the lock' }; if ($ms -gt 5000) { throw "it gave up only after $ms ms" }
        Equal ([bool]$script:ClipLocksHeld[$n]) $false
    } finally { Stop-ClipProcessTree $p } }
Check 'no second door: outside Platform.ps1 no script takes a named mutex of a lock name, opens a lock file of its own or calls the door''s private parts (the Tests stand in for the old app and are not looked at)' {
    $names = 'ClipStudioClipNotes', 'StreamClipVerticalQueue', 'ClipStudioAfterStream', 'StreamClipPostDrafts', 'StreamClipPostQueue', 'ClipStudioPostPrefs', 'ClipStudioPostedLog'
    $files = @(Get-ChildItem $root -Filter *.ps1 -File) + @(Get-ChildItem (Join-Path $root 'Routes'), (Join-Path $root 'Workers'), (Join-Path $root 'Splitter') -Filter *.ps1 -File -ErrorAction SilentlyContinue)
    $bad = @()
    foreach ($f in $files) {
        if ($f.Name -eq 'Platform.ps1') { continue }
        $i = 0
        foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
            $i++; $code = ($line -replace '^\s*#.*$', '')
            if ($code -match 'Open-ClipLockStream|Get-ClipLockFile|clipstudio-locks') { $bad += "$($f.Name):$i the door's private parts" }
            if ($code -match 'Threading\.Mutex' -and @($names | Where-Object { $code.Contains($_) }).Count) { $bad += "$($f.Name):$i a named mutex of a lock name" }
            if ($code -match 'Threading\.Mutex\(\$false, *\$') { $bad += "$($f.Name):$i a named mutex by a variable name" }
            if ($code -match '\.lock\b' -and $code -match 'FileShare') { $bad += "$($f.Name):$i a lock file of its own" }
        }
    }
    if ($bad.Count) { throw ($bad -join '; ') } }

Check 'a program run with a time limit (the Finder''s first-time question cannot hang a delete): its words and exit code come back, its arguments arrive exactly (spaces, quotes, backslashes, empty), and one that runs too long is ended' {
    $s = Join-Path $plT 'plat-tool.ps1'
    [IO.File]::WriteAllText($s, "`$i = [array]::IndexOf(@(`$args), '-Sleep'); if (`$i -ge 0) { Start-Sleep -Seconds ([int]`$args[`$i + 1]) }`r`n`$Code = 0; `$i = [array]::IndexOf(@(`$args), '-Code'); if (`$i -ge 0) { `$Code = [int]`$args[`$i + 1] }`r`n[IO.File]::WriteAllText('$((Join-Path $plT 'argv.json') -replace "'", "''")', (ConvertTo-Json -Compress -InputObject @([Environment]::GetCommandLineArgs())))`r`nWrite-Output 'said this'`r`nexit `$Code`r`n")
    $me = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName; $base = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $s)
    $r = Invoke-ClipToolTimed $me ($base + @('-Code', '3')) 60000; Equal $r.Code 3; Equal $r.Out 'said this'; Equal $r.TimedOut $false
    $odd = @('a b', 'say "hi"', 'C:\x y\', 'tell application "Finder" to delete POSIX file "/Users/me/a \"b\".mp4"')
    foreach ($a in $odd) { $q = ConvertTo-ClipArgText $a; $r = Invoke-ClipToolTimed $me ($base + @($a)) 60000
        $got = @((Get-Content -LiteralPath (Join-Path $plT 'argv.json') -Raw | ConvertFrom-Json)); Equal $got[$got.Count - 1] $a }
    Equal (ConvertTo-ClipArgText 'plain') 'plain'; Equal (ConvertTo-ClipArgText '') '""'; Equal (ConvertTo-ClipArgText 'a\b c\') '"a\b c\\"'; Equal (ConvertTo-ClipArgText 'x"y') '"x\"y"'
    $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-ClipToolTimed $me ($base + @('-Sleep', '30')) 1500
    Equal $r.TimedOut $true; if ($sw.ElapsedMilliseconds -gt 10000) { throw "it took $($sw.ElapsedMilliseconds) ms to give up" } }
Check 'the bin on Windows (recorded, CLIP_FILEOPS_STUB): the screens'' own DeleteFile call to the Recycle Bin, OnlyErrorDialogs by default, AllDialogs with No keeping the file (Clip-Home); the file is gone from its place' {
    $was = $env:CLIP_FILEOPS_STUB; $log = Join-Path $plT 'fileops-win.log'; $env:CLIP_FILEOPS_STUB = $log
    try {
        $a = Join-Path $plT 'del me.mp4'; [IO.File]::WriteAllText($a, 'x'); $b = Join-Path $plT 'del me too.mkv'; [IO.File]::WriteAllText($b, 'y')
        $r = Remove-ClipFileToBin -Path $a; Equal $r.ok $true; Equal $r.said 'Sent to the Recycle Bin.'; Equal ([IO.File]::Exists($a)) $false
        $r = Remove-ClipFileToBin -Path $b -Dialogs AllDialogs; Equal $r.ok $true
        $l = @(Get-Content -LiteralPath $log | ForEach-Object { $_ | ConvertFrom-Json }); Equal $l.Count 2
        Equal $l[0].op 'bin'; Equal $l[0].exe 'Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile'; Equal (@($l[0].args) -join '|') "$a|OnlyErrorDialogs|SendToRecycleBin|ThrowException"
        Equal (@($l[1].args) -join '|') "$b|AllDialogs|SendToRecycleBin|DoNothing"; Equal $l[1].mac $false
        Equal (@(Get-ChildItem -LiteralPath "$log.bin").Count) 2
        $r = Remove-ClipFileToBin -Path $a; Equal $r.ok $false; Equal $r.said "It is not there any more: $a"
    } finally { $env:CLIP_FILEOPS_STUB = $was } }
Check 'the bin''s real Windows call is there under this PowerShell: Microsoft.VisualBasic DeleteFile with the 3 and 4 argument forms the screens use (not called: it would put a file in the owner''s bin)' {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $m = @([Microsoft.VisualBasic.FileIO.FileSystem].GetMethods() | Where-Object { $_.Name -eq 'DeleteFile' } | ForEach-Object { (@($_.GetParameters() | ForEach-Object { $_.ParameterType.Name }) -join ',') })
    foreach ($want in 'String,UIOption,RecycleOption', 'String,UIOption,RecycleOption,UICancelOption') { if ($m -notcontains $want) { throw "no DeleteFile($want): $($m -join ' / ')" } } }
Check 'the bin on a Mac (pretend): the Finder deletes it through osascript (the path quoted for AppleScript); when the Finder may not, it is moved into the Trash folder, a second one of the same name beside the first' {
    Equal (ConvertTo-ClipAppleScriptText '/Users/me/a "b" \c.mp4') '/Users/me/a \"b\" \\c.mp4'
    Invoke-PlAsMac {
        $tr = Join-Path $plT 'Trash'; $env:CLIP_TRASH_DIR = $tr; $env:CLIP_FILEOPS_STUB = $null
        $a = Join-Path $plT 'mac clip.mp4'; [IO.File]::WriteAllText($a, 'x')
        $env:PL_OSA = 'delete'; try { $r = Remove-ClipFileToBin -Path $a } finally { $env:PL_OSA = $null }
        Equal $r.ok $true; Equal $r.said 'Sent to the Trash.'; Equal ([IO.File]::Exists($a)) $false
        $c = @(Get-PlCalls); Equal $c.Count 1; Equal $c[0].tool 'osascript'; Equal $c[0].args[0] '-e'; Equal $c[0].args[1] ('tell application "Finder" to delete POSIX file "' + ($a -replace '\\', '\\') + '"')
        foreach ($i in 1, 2) { [IO.File]::WriteAllText($a, "v$i"); $r = Remove-ClipFileToBin -Path $a; Equal $r.ok $true; Equal ([IO.File]::Exists($a)) $false }
        $in = @(Get-ChildItem -LiteralPath $tr | Sort-Object Name); Equal $in.Count 2; Equal ([IO.File]::ReadAllText((Join-Path $tr 'mac clip.mp4'))) 'v1'
        if (@($in | Where-Object { $_.Name -match '^mac clip \d\d-\d\d-\d\d-\d\d\d\.mp4$' }).Count -ne 1) { throw "the second is $(@($in | ForEach-Object Name) -join ' / ')" } } }

Check 'the word for where a delete goes (M7, the pages take it from the server): the Recycle Bin on Windows, the Trash on a Mac (pretend), the same word Remove-ClipFileToBin says' {
    Equal (Get-ClipBinWord) $(if (Test-ClipIsWindows) { 'the Recycle Bin' } else { 'the Trash' })
    Invoke-PlAsMac { Equal (Get-ClipBinWord) 'the Trash' }
    $t = [IO.File]::ReadAllText((Join-Path $root 'Platform.ps1')); if ($t -notmatch '\$bin = Get-ClipBinWord') { throw 'Remove-ClipFileToBin has a word of its own' } }
Check 'show a file on Windows (recorded): explorer.exe /select,"<file>" exactly as the screens start it; -Folder opens the folder (a file''s own); a file that is gone is said, not shown' {
    $was = $env:CLIP_FILEOPS_STUB; $log = Join-Path $plT 'fileops-show.log'; $env:CLIP_FILEOPS_STUB = $log
    try {
        $f = Join-Path $plT 'show me (take 1).mp4'; [IO.File]::WriteAllText($f, 'x')
        $c = Get-ClipShowFileCall -Path $f; Equal $c.Exe 'explorer.exe'; Equal $c.Args "/select,`"$f`""
        $c = Get-ClipShowFileCall -Path $plT -Folder; Equal $c.Args "`"$plT`""; Equal (Get-ClipShowFileCall -Path $f -Folder).Args "`"$plT`""
        $r = Show-ClipFile -Path $f; Equal $r.ok $true; $r = Show-ClipFile -Path $f -Folder; Equal $r.ok $true
        $l = @(Get-Content -LiteralPath $log | ForEach-Object { $_ | ConvertFrom-Json }); Equal $l.Count 2; Equal $l[0].op 'show'; Equal $l[0].exe 'explorer.exe'; Equal (@($l[0].args) -join '') "/select,`"$f`""; Equal $l[1].op 'folder'; Equal (@($l[1].args) -join '') "`"$plT`""
        $r = Show-ClipFile -Path (Join-Path $plT 'gone.mp4'); Equal $r.ok $false; if ($r.said -notlike 'It is not there any more:*') { throw $r.said }
    } finally { $env:CLIP_FILEOPS_STUB = $was } }
Check 'show a file on a Mac (pretend): open -R <file>, and open <folder> with -Folder' {
    Invoke-PlAsMac {
        $env:CLIP_FILEOPS_STUB = $null; $f = Join-Path $plT 'mac show.mp4'; [IO.File]::WriteAllText($f, 'x')
        $r = Show-ClipFile -Path $f; Equal $r.ok $true; $r = Show-ClipFile -Path $f -Folder; Equal $r.ok $true
        $c = @(Get-PlCalls); Equal $c.Count 2; Equal $c[0].tool 'open'; Equal (@($c[0].args) -join '|') "-R|$f"; Equal (@($c[1].args) -join '|') $plT } }

Check 'the browser: on Windows exactly Hook-Cover''s Get-EdgePath; CLIP_BROWSER_EXE when that file is there, nothing when it is not; a Mac looks for Chrome, then Edge, never Safari' {
    $was = $env:CLIP_BROWSER_EXE
    try {
        $env:CLIP_BROWSER_EXE = $null; Equal (Get-ClipBrowserExe) (Get-EdgePath)
        $fake = Join-Path $plT 'chrome.exe'; [IO.File]::WriteAllText($fake, ''); $env:CLIP_BROWSER_EXE = $fake; Equal (Get-ClipBrowserExe) $fake
        $env:CLIP_BROWSER_EXE = Join-Path $plT 'missing.exe'; if ($null -ne (Get-ClipBrowserExe)) { throw 'a missing CLIP_BROWSER_EXE gave a browser' }
    } finally { $env:CLIP_BROWSER_EXE = $was }
    Invoke-PlAsMac { $h = Get-ClipDataDir 'Home'
        $plUt = $env:CLIP_UNDER_TESTS; $env:CLIP_UNDER_TESTS = $null; try { $l = @(Get-ClipBrowserCandidates) } finally { $env:CLIP_UNDER_TESTS = $plUt }      # M20: the list a real Mac outside a test run looks in (a whole run lists none: the JOIN 3 check below)
        Equal $l.Count 4; Equal $l[0] (Join-Path '/Applications' 'Google Chrome.app/Contents/MacOS/Google Chrome'); Equal $l[1] (Join-Path '/Applications' 'Microsoft Edge.app/Contents/MacOS/Microsoft Edge')
        Equal $l[2] (Join-Path (Join-Path $h 'Applications') 'Google Chrome.app/Contents/MacOS/Google Chrome'); if (@($l | Where-Object { $_ -match 'Safari' }).Count) { throw 'Safari is listed' } } }

# The Windows way runs on its stand-in only (M16): CLIP_PLATFORM_TEST=1 with CLIP_KEYSTORE_DIR, the user side a file in this test's own folder. The stand-in is
# asserted active BEFORE anything is saved; the real user environment is only ever READ here (that the made-up name is not in it). It used to be written
# directly, and under PowerShell 7 each run left one empty CLIPSTUDIO_P1TEST_ variable in the owner's real user environment.
function Invoke-PlKeyStoreStandIn([scriptblock]$Body) {
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_KEYSTORE_DIR', 'CLIP_KEYCHAIN_EXE') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        $env:CLIP_PLATFORM = $null; $env:CLIP_KEYCHAIN_EXE = $null; $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_KEYSTORE_DIR = Join-Path $plT 'keystore'
        if (-not (Test-ClipKeyStoreStandIn)) { throw 'the key store stand-in is not active: nothing was done' }
        if (-not (Test-ClipKeyEnvWay)) { throw 'not the Windows way: nothing was done' }
        & $Body
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') } }
}
function Test-PlProcessHas([string]$n) { return [Environment]::GetEnvironmentVariables('Process').Contains($n) }
function Test-PlRealUserHas([string]$n) { return [Environment]::GetEnvironmentVariables('User').Contains($n) }      # read only: an empty entry counts too
Check 'the key store on Windows, on its stand-in (CLIP_KEYSTORE_DIR): active before anything is done; the user side and this process, as Clip-Ai saves and removes it; Test-AiKeyThere and Get-AiKey read the user side; a removed key leaves no entry, not an empty one, in either; a bad name or an empty key is refused and nothing is written; the real user environment is never written' {
    $n = 'CLIPSTUDIO_M16TEST_' + [Guid]::NewGuid().ToString('N').Substring(0, 8).ToUpperInvariant()
    try {
        Invoke-PlKeyStoreStandIn {
            $f = Get-ClipKeyStoreFile; Equal $f (Join-Path (Join-Path $plT 'keystore') 'user-env.json')
            $r = Save-AiKey -Name $n -Key '  sk-test-123  '; Equal $r.ok $true; Equal $r.said 'Saved for your Windows account.'
            Equal ((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json).$n) 'sk-test-123'; Equal ([Environment]::GetEnvironmentVariable($n, 'Process')) 'sk-test-123'
            Equal (Test-AiKeyThere -Name $n) $true; Equal (Get-AiKey -Name $n) 'sk-test-123'
            [Environment]::SetEnvironmentVariable($n, [NullString]::Value, 'Process'); Equal (Get-AiKey -Name $n) 'sk-test-123'      # read back from the user side
            [Environment]::SetEnvironmentVariable($n, 'sk-test-123', 'Process')
            $r = Remove-AiKey -Name $n; Equal $r.ok $true; Equal $r.said 'Removed.'
            if (@((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object Name) -contains $n) { throw 'the user side still holds an entry for the removed key' }
            if (Test-PlProcessHas $n) { throw "this process still holds an entry for the removed key (value '$([Environment]::GetEnvironmentVariable($n, 'Process'))')" }
            Equal (Test-AiKeyThere -Name $n) $false; Equal (Test-AiKeyThere -Name $n -OrMachine) $false; if ($null -ne (Get-AiKey -Name $n)) { throw 'a removed key came back' }
            $r = Remove-AiKey -Name $n; Equal $r.ok $true; if (Test-PlProcessHas $n) { throw 'a second remove left an entry' }
            $r = Save-AiKey -Name $n -Key '   '; Equal $r.ok $false; Equal $r.said 'No key was given.'; if ((Get-Content -LiteralPath $f -Raw).Contains($n) -or (Test-PlProcessHas $n)) { throw 'an empty key was written' }
            $r = Save-AiKey -Name 'A B;C' -Key 'x'; Equal $r.ok $false; Equal $r.said 'Not a key name: A B;C'; Equal (Test-AiKeyThere -Name 'A B;C') $false
            $r = Remove-AiKey -Name 'A B;C'; Equal $r.ok $false; Equal $r.said 'Not a key name: A B;C'
            if ((Get-Content -LiteralPath $f -Raw).Contains('A B;C')) { throw 'a bad name was written' }
        }
        if (Test-PlRealUserHas $n) { throw 'the made-up name is in the real user environment' }
    } finally { [Environment]::SetEnvironmentVariable($n, [NullString]::Value, 'Process') } }
Check 'the key store''s guard: with the tests'' seam on (CLIP_PLATFORM_TEST=1), under a test server (-TestHooks) or in a whole test run (CLIP_UNDER_TESTS=1, Run-Tests.ps1) and NO stand-in, Save-AiKey and Remove-AiKey refuse in one plain line and write nothing; no signal, no refusal (asked only, nothing saved); the run''s CLIP_UNDER_TESTS is cleared only inside this check and is as it was afterwards' {
    $n = 'CLIPSTUDIO_M16TEST_' + [Guid]::NewGuid().ToString('N').Substring(0, 8).ToUpperInvariant()
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_KEYSTORE_DIR', 'CLIP_KEYCHAIN_EXE', 'CLIP_UNDER_TESTS') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        & {
            # were the guard to let a call through, these say so and write nothing (the real user side is reached only through these two: Key-Store-Tests.ps1)
            function Set-ClipUserKey { throw 'the guard let a save through to the real user side' }; function Remove-ClipUserKey { throw 'the guard let a remove through to the real user side' }
            $env:CLIP_PLATFORM = $null; $env:CLIP_KEYCHAIN_EXE = $null; $env:CLIP_KEYSTORE_DIR = $null; $env:CLIP_UNDER_TESTS = $null; $env:CLIP_PLATFORM_TEST = '1'      # one signal at a time (M20: the run's own CLIP_UNDER_TESTS off in here)
            Equal (Test-ClipKeyStoreStandIn) $false; Equal (Test-ClipKeyStoreRealForbidden) $true; Equal (Test-ClipKeyEnvWay) $true
            $r = Save-AiKey -Name $n -Key 'sk-test-guard'; Equal $r.ok $false; Equal $r.said 'Not saved: a test may not write the real Windows user settings (no key store stand-in).'
            $r = Remove-AiKey -Name $n; Equal $r.ok $false; Equal $r.said 'Not removed: a test may not change the real Windows user settings (no key store stand-in).'
            if (Test-PlProcessHas $n) { throw 'this process was written' }
            # JOIN 3: and the key is READ from this process only (never the real user side or the machine): the user side's reader says so if it is asked
            & { function Get-ClipUserKey { throw 'the guard let a READ of the real user side through' }
                if ($null -ne (Get-AiKey -Name $n)) { throw 'a key came back' }
                [Environment]::SetEnvironmentVariable($n, 'sk-process-only', 'Process'); try { Equal (Get-AiKey -Name $n) 'sk-process-only' } finally { [Environment]::SetEnvironmentVariable($n, [NullString]::Value, 'Process') } }
            $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_KEYSTORE_DIR = Join-Path $plT 'keystore-unused'      # the folder without the seam is not the stand-in
            $ClipShared = $null; Equal (Test-ClipKeyStoreStandIn) $false; Equal (Test-ClipKeyStoreRealForbidden) $false      # neither signal: the app's own way (asked only)
            $env:CLIP_UNDER_TESTS = '1'; Equal (Test-ClipKeyStoreRealForbidden) $true      # M20, R16 ruling 4: the run-wide signal alone (and a folder without the seam is still not the stand-in)
            $r = Save-AiKey -Name $n -Key 'sk-test-guard'; Equal $r.ok $false; Equal $r.said 'Not saved: a test may not write the real Windows user settings (no key store stand-in).'
            $r = Remove-AiKey -Name $n; Equal $r.ok $false; Equal $r.said 'Not removed: a test may not change the real Windows user settings (no key store stand-in).'
            $env:CLIP_UNDER_TESTS = $null
            $env:CLIP_KEYSTORE_DIR = $null
            & { $ClipShared = @{ TestHooks = $true }
                Equal (Test-ClipKeyStoreRealForbidden) $true
                $r = Save-AiKey -Name $n -Key 'sk-test-guard'; Equal $r.ok $false; if ($r.said -notlike 'Not saved: a test may not write*') { throw $r.said }
                $r = Remove-AiKey -Name $n; Equal $r.ok $false; if ($r.said -notlike 'Not removed: a test may not change*') { throw $r.said } }
            if (Test-PlProcessHas $n) { throw 'this process was written' }
            if (Test-Path -LiteralPath (Join-Path $plT 'keystore-unused')) { throw 'the folder was written without the seam' }
        }
        if (Test-PlRealUserHas $n) { throw 'the made-up name is in the real user environment' }
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') }; [Environment]::SetEnvironmentVariable($n, [NullString]::Value, 'Process') }
    Equal ([Environment]::GetEnvironmentVariable('CLIP_UNDER_TESTS', 'Process')) $keep['CLIP_UNDER_TESTS'] }      # the run's signal is back as it was (M20)
Check 'M20 (R16 ruling 3): under a test with no stand-in the real user and machine settings are not READ either: Get-ClipUserKey answers none and Test-AiKeyThere no, for names this PC''s real settings hold (read only); with no test signal the same names are found' {
    $u = @([Environment]::GetEnvironmentVariables('User').Keys | Where-Object { (Test-ClipKeyName $_) -and [Environment]::GetEnvironmentVariable($_, 'User') } | Sort-Object)[0]      # a name with a value (the 17 empty leftovers are not)
    $m = @([Environment]::GetEnvironmentVariables('Machine').Keys | Where-Object { (Test-ClipKeyName $_) -and [Environment]::GetEnvironmentVariable($_, 'Machine') -and -not [Environment]::GetEnvironmentVariable($_, 'User') } | Sort-Object)[0]
    if (-not $u -or -not $m) { Skip 'this PC''s real user or machine settings hold no name to ask for'; return }
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_KEYSTORE_DIR', 'CLIP_KEYCHAIN_EXE', 'CLIP_UNDER_TESTS') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        & { $ClipShared = $null; $env:CLIP_PLATFORM = $null; $env:CLIP_KEYCHAIN_EXE = $null; $env:CLIP_KEYSTORE_DIR = $null; $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_UNDER_TESTS = $null
            Equal (Test-ClipKeyStoreRealForbidden) $true; Equal (Test-ClipKeyEnvWay) $true
            if ($null -ne (Get-ClipUserKey $u)) { throw "the guard let a read of the real user setting $u through" }
            Equal (Test-AiKeyThere -Name $u) $false; Equal (Test-AiKeyThere -Name $m -OrMachine) $false
            $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_UNDER_TESTS = '1'; Equal (Test-AiKeyThere -Name $u -OrMachine) $false      # the run-wide signal alone (B)
            $env:CLIP_UNDER_TESTS = $null; Equal (Test-ClipKeyStoreRealForbidden) $false      # no signal: the app's own reading (asked only)
            Equal (Test-AiKeyThere -Name $u) $true; Equal (Test-AiKeyThere -Name $m -OrMachine) $true; Equal (Test-AiKeyThere -Name $m) $false }
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') } } }
Check 'the key store on a Mac (pretend): the login Keychain through security (service ClipStudio, account the key''s name): the key goes on security -i''s STANDARD INPUT and is in no argument, found, read for the engine, removed, a second remove says none was saved; a key the line cannot carry is refused' {
    Invoke-PlAsMac {
        $env:PL_SEC_STORE = Join-Path $plT 'keychain.json'; $n = 'ANTHROPIC_API_KEY_P1TEST'; $keepK = [Environment]::GetEnvironmentVariable($n, 'Process')
        try {
            Equal (Test-AiKeyThere -Name $n) $false
            $r = Save-AiKey -Name $n -Key 'sk-mac-1'; Equal $r.ok $true; Equal $r.said 'Saved in your Keychain.'
            Equal (Test-AiKeyThere -Name $n) $true; [Environment]::SetEnvironmentVariable($n, $null, 'Process'); Equal (Get-AiKey -Name $n) 'sk-mac-1'
            $r = Remove-AiKey -Name $n; Equal $r.ok $true; Equal $r.said 'Removed.'; Equal (Test-AiKeyThere -Name $n) $false; if ($null -ne (Get-AiKey -Name $n)) { throw 'a removed key came back' }
            $r = Remove-AiKey -Name $n; Equal $r.ok $true; Equal $r.said 'No key was saved.'
            $c = @(Get-PlCalls | Where-Object { $_.tool -eq 'security' } | ForEach-Object { @($_.args) -join ' ' })
            Equal $c[0] "find-generic-password -s ClipStudio -a $n"; Equal $c[1] '-i'; Equal $c[2] "find-generic-password -s ClipStudio -a $n"
            if (@($c | Where-Object { $_ -like '*sk-mac-1*' }).Count) { throw "the key travelled in an argument: $($c -join ' | ')" }
            $in = @(Get-PlCalls | Where-Object { $_.tool -eq 'security-stdin' } | ForEach-Object { @($_.args) -join ' ' })
            Equal ($in -join ' | ') "add-generic-password -U -s ClipStudio -a $n -l Clip Studio $n -w <8 letters>"
            if (-not @($c | Where-Object { $_ -eq "find-generic-password -s ClipStudio -a $n -w" }).Count -or -not @($c | Where-Object { $_ -eq "delete-generic-password -s ClipStudio -a $n" }).Count) { throw "the calls: $($c -join ' | ')" }
            $r = Save-AiKey -Name $n -Key 'has "a quote" in it'; Equal $r.ok $false; if ($r.said -notlike 'The key was not saved: it has a character no key has*') { throw $r.said }
            if (@(Get-PlCalls | Where-Object { $_.tool -notin 'security', 'security-stdin' }).Count -ne 0) { throw 'something other than security was asked' }
        } finally { [Environment]::SetEnvironmentVariable($n, $keepK, 'Process') }
        & { function Get-ClipMacTool { $null }; $r = Save-AiKey -Name 'X_KEY' -Key 'k'; Equal $r.ok $false; if ($r.said -notlike 'Not available on this machine:*') { throw $r.said } } } }

Check 'a typeface file: on Windows <WINDIR>\Fonts\<name>.ttf exactly as Make-FreeCut looks; on a Mac (pretend) Arial Bold and Impact by their Mac names, Segoe UI said to be missing, Arial Bold instead with -Fallback' {
    foreach ($wf in 'arialbd', 'impact', 'seguisb') { $want = Join-Path $env:WINDIR "Fonts\$wf.ttf"; if (Test-Path $want) { Equal (Get-ClipFontFile $wf) $want; Equal (Get-ClipFontFileSaid $wf) '' } elseif ($null -ne (Get-ClipFontFile $wf)) { throw "$wf is not on this PC but was found" } }
    $fd = Join-Path $plT 'macfonts'; $sup = Join-Path $fd 'Supplemental'; [void](New-Item -ItemType Directory -Force $sup)
    foreach ($ff in 'Arial Bold.ttf', 'Impact.ttf') { [IO.File]::WriteAllText((Join-Path $sup $ff), '') }
    Invoke-PlAsMac { & { function Get-ClipFontDirs { @($fd, $sup) }
        Equal (Get-ClipFontFile 'arialbd') (Join-Path $sup 'Arial Bold.ttf'); Equal (Get-ClipFontFile 'impact') (Join-Path $sup 'Impact.ttf')
        if ($null -ne (Get-ClipFontFile 'seguisb')) { throw 'Segoe UI was found on a Mac' }; Equal (Get-ClipFontFile 'seguisb' -Fallback) (Join-Path $sup 'Arial Bold.ttf')
        Equal (Get-ClipFontFileSaid 'seguisb') 'Not available on this machine: the typeface Segoe UI Semibold (Arial Bold is used instead).' } } }

Check 'Python: on Windows the first python.exe on the PATH unless it is the Store''s stand-in (Resolve-Build''s lookup); CLIPSTUDIO_PYTHON first; a Mac takes python3, and /usr/bin/python3 only with the command-line tools there' {
    $was = $env:CLIPSTUDIO_PYTHON
    try {
        $env:CLIPSTUDIO_PYTHON = $null
        $want = $null; $c = Get-Command 'python.exe' -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c -and $c.Source -notmatch '\\WindowsApps\\') { $want = [string]$c.Source }
        Equal (Find-ClipPython) $want
        $fp = Join-Path $plT 'python-here.exe'; [IO.File]::WriteAllText($fp, ''); $env:CLIPSTUDIO_PYTHON = $fp; Equal (Find-ClipPython) $fp
    } finally { $env:CLIPSTUDIO_PYTHON = $was }
    Invoke-PlAsMac { $env:CLIPSTUDIO_PYTHON = $null
        Equal (Find-ClipPython) (Join-Path $plSt 'python3.ps1')
        $env:PL_XCS = '0'; try { Equal (Test-ClipMacPythonReal '/usr/bin/python3') $true; $env:PL_XCS = '2'; Equal (Test-ClipMacPythonReal '/usr/bin/python3') $false } finally { $env:PL_XCS = $null }
        Equal (Test-ClipMacPythonReal '/opt/homebrew/bin/python3') $true } }
Check 'CLIP_PLATFORM is a per-test seam: the whole suite started with it set refuses at once, in one plain line, and runs nothing (exit 2), so no run can count the seam as the app' {
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path (Join-Path $root 'Tests') 'Run-Tests.ps1') + '"'; $psi.EnvironmentVariables['CLIP_PLATFORM'] = 'mac'
    $p = [Diagnostics.Process]::Start($psi); $err = $p.StandardError.ReadToEndAsync(); $out = $p.StandardOutput.ReadToEnd()
    if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch { }; throw 'the suite did not stop at once' }
    Equal $p.ExitCode 2; $lines = @($out -split "`r?`n" | Where-Object { $_ }); Equal $lines.Count 1
    if ($lines[0] -notmatch '^REFUSED: CLIP_PLATFORM=mac is set for the whole run; it is a per-test seam\.') { throw "it said: $($lines[0])" }
}
Check 'after the freeze (M20): Get-ClipProcessCommandLine: on Windows this process''s own command line through Win32_Process; on a Mac (pretend) /bin/ps by full path, here its stand-in (CLIP_PS_EXE), asked -o command= -ww -p <pid>; '''' for a process that is gone or a ps that fails' {
    if (Test-ClipIsWindows) { $c = Get-ClipProcessCommandLine $PID; if ($c -notmatch '(?i)(powershell|pwsh)') { throw "this process's command line: $c" } }
    Equal (Get-ClipProcessCommandLine 0) ''
    $st = Join-Path $plT 'ps-standin.ps1'; $lg = Join-Path $plT 'ps-standin.log'
    [IO.File]::WriteAllText($st, "[IO.File]::AppendAllText('$($lg -replace "'", "''")', (`$args -join ' ') + [Environment]::NewLine); if (`$args[-1] -eq '1') { exit 1 }; Write-Output '  /usr/local/bin/pwsh -File Serve-ClipStudio.ps1 -Instance x  '; exit 0`r`n")
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_PS_EXE') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:CLIP_PS_EXE = $st
        Equal (Get-ClipProcessCommandLine $PID) '/usr/local/bin/pwsh -File Serve-ClipStudio.ps1 -Instance x'
        Equal ((Get-Content -LiteralPath $lg | Select-Object -First 1)) "-o command= -ww -p $PID"
        $gone = 0; for ($n = 999989; $n -gt 900000; $n -= 7) { if (-not (Get-Process -Id $n -ErrorAction SilentlyContinue)) { $gone = $n; break } }; Equal (Get-ClipProcessCommandLine $gone) ''
        $env:CLIP_PS_EXE = Join-Path $plT 'no-ps-here.ps1'; Equal (Get-ClipProcessCommandLine $PID) ''
        $env:CLIP_PLATFORM_TEST = $null; $t = [IO.File]::ReadAllText((Join-Path $root 'Platform.ps1')); if ($t -notmatch [regex]::Escape("else { '/bin/ps' }")) { throw 'the Mac way is not /bin/ps by its full path' }
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') } } }
# JOIN 3, the real-tools guard (Platform.ps1 Test-ClipNoRealTools / Get-ClipMacTool, Common.ps1 Get-ClaudeCli) and Run-Tests.ps1's own two safety lines, under the per-test seam.
Check 'JOIN 3, the real-tools guard: under a test (CLIP_PLATFORM_TEST=1, CLIP_TESTS_NO_REAL_TOOLS=1, a -TestHooks server) security, osascript, open and xcode-select are only a <name>.ps1 stand-in on the PATH, never a program of the machine''s own; without a test signal the first program on the PATH, as before; the Keychain way then has no tool' {
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_TESTS_NO_REAL_TOOLS', 'CLIP_UNDER_TESTS', 'PATH') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        $real = Join-Path $plT 'guard-real'; $st = Join-Path $plT 'guard-standin'; [void](New-Item -ItemType Directory -Force $real); [void](New-Item -ItemType Directory -Force $st)
        foreach ($n in 'security', 'osascript', 'open', 'xcode-select') { [IO.File]::WriteAllText((Join-Path $real "$n.cmd"), "@exit 0`r`n") }      # programs as a machine has them (not stand-in scripts)
        [IO.File]::WriteAllText((Join-Path $st 'open.ps1'), "exit 0`r`n")
        $env:PATH = $real + [IO.Path]::PathSeparator + $st + [IO.Path]::PathSeparator + $keep['PATH']
        $env:CLIP_PLATFORM = $null; $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_TESTS_NO_REAL_TOOLS = $null; $env:CLIP_UNDER_TESTS = $null
        Equal (Test-ClipNoRealTools) $false; Equal (Get-ClipMacTool 'osascript') (Join-Path $real 'osascript.cmd')      # no test signal: the first program on the PATH
        $env:CLIP_UNDER_TESTS = '1'; Equal (Test-ClipNoRealTools) $true; if ($null -ne (Get-ClipMacTool 'osascript')) { throw 'a whole test run (CLIP_UNDER_TESTS) let the real osascript through' }; $env:CLIP_UNDER_TESTS = $null      # M20
        $env:CLIP_TESTS_NO_REAL_TOOLS = '1'; Equal (Test-ClipNoRealTools) $true
        foreach ($n in 'security', 'osascript', 'xcode-select') { $g = Get-ClipMacTool $n; if ($null -ne $g) { throw "${n}: the guard gave '$g'" } }
        Equal (Get-ClipMacTool 'open') (Join-Path $st 'open.ps1')
        $env:CLIP_TESTS_NO_REAL_TOOLS = $null; $env:CLIP_PLATFORM_TEST = '1'; if ($null -ne (Get-ClipMacTool 'security')) { throw 'the seam let the real security through' }
        $env:CLIP_PLATFORM_TEST = $null; & { $ClipShared = @{ TestHooks = $true }; if ($null -ne (Get-ClipMacTool 'osascript')) { throw 'a test server let the real osascript through' } }
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'
        Equal (Get-ClipKeychainTool) $null; $r = Save-AiKey -Name 'PL_GUARD_KEY' -Key 'k'; Equal $r.ok $false; Equal $r.said 'Not available on this machine: the Keychain (no "security").'
        if ($null -ne (Get-AiKey -Name 'PL_GUARD_KEY')) { throw 'a key came back' }; Equal (Test-AiKeyThere -Name 'PL_GUARD_KEY') $false
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') } } }
Check 'JOIN 3: under a test, a Mac''s delete with no Finder and no CLIP_TRASH_DIR refuses (never the real Trash); the browser list is a test''s stand-in folder (CLIP_BROWSER_APPS_DIR), or none in a whole run on a real Mac; no Claude tool of the machine''s own, and Clip Studio''s own recordings folder is never made in the real home (CLIP_TESTS_NO_REAL_TOOLS)' {
    $keep = @{}; foreach ($v in 'CLIP_PLATFORM_TEST', 'CLIP_PLATFORM', 'CLIP_TESTS_NO_REAL_TOOLS', 'CLIP_UNDER_TESTS', 'CLIP_FILEOPS_STUB', 'CLIP_TRASH_DIR', 'CLIP_BROWSER_EXE', 'CLIP_BROWSER_APPS_DIR', 'CLIP_CLAUDE_EXE', 'PATH') { $keep[$v] = [Environment]::GetEnvironmentVariable($v, 'Process') }
    try {
        $env:CLIP_PLATFORM_TEST = '1'; $env:CLIP_PLATFORM = 'mac'; $env:CLIP_FILEOPS_STUB = $null; $env:CLIP_TRASH_DIR = $null; $env:CLIP_TESTS_NO_REAL_TOOLS = $null; $env:CLIP_UNDER_TESTS = $null
        $f = Join-Path $plT 'guard bin.mp4'; [IO.File]::WriteAllText($f, 'x'); $r = Remove-ClipFileToBin -Path $f
        Equal $r.ok $false; Equal $r.said 'Not deleted: a test may not use this Mac''s real Trash (no CLIP_TRASH_DIR).'; Equal ([IO.File]::Exists($f)) $true
        $env:CLIP_BROWSER_EXE = $null; $apps = Join-Path $plT 'guard-apps'; $env:CLIP_BROWSER_APPS_DIR = $apps
        $l = @(Get-ClipBrowserCandidates); Equal $l.Count 4; Equal $l[0] (Join-Path (Join-Path $apps 'Applications') 'Google Chrome.app/Contents/MacOS/Google Chrome'); Equal $l[3] (Join-Path (Join-Path (Join-Path $apps 'home') 'Applications') 'Microsoft Edge.app/Contents/MacOS/Microsoft Edge')
        Equal (Get-ClipBrowserExe) $null
        $ch = Join-Path (Join-Path $apps 'Applications') 'Google Chrome.app/Contents/MacOS'; [void](New-Item -ItemType Directory -Force $ch); [IO.File]::WriteAllText((Join-Path $ch 'Google Chrome'), ''); Equal (Get-ClipBrowserExe) $l[0]
        $env:CLIP_BROWSER_APPS_DIR = $null; $env:CLIP_UNDER_TESTS = '1'; Equal @(Get-ClipBrowserCandidates).Count 0; $env:CLIP_UNDER_TESTS = $null      # M20: any whole test run lists none too
        $env:CLIP_TESTS_NO_REAL_TOOLS = '1'; Equal @(Get-ClipBrowserCandidates).Count 0; Equal (Get-ClipBrowserExe) $null
        $env:CLIP_CLAUDE_EXE = $null; Equal (Get-ClaudeCli) $null
        $env:CLIP_PLATFORM_TEST = $null; $env:CLIP_PLATFORM = $null; Equal (Test-ClipMayMakeOwnFolder) $false      # the real home (here the PC's own profile): M19's own folder is never made by a whole test run on a real Mac
        $env:CLIP_TESTS_NO_REAL_TOOLS = $null; Equal (Test-ClipMayMakeOwnFolder) $true; $env:CLIP_UNDER_TESTS = '1'; Equal (Test-ClipMayMakeOwnFolder) $false; $env:CLIP_UNDER_TESTS = $null; $env:CLIP_TESTS_NO_REAL_TOOLS = '1'      # M20: CLIP_UNDER_TESTS holds it too
        $fc = Join-Path $plT 'claude-standin.exe'; [IO.File]::WriteAllText($fc, ''); $env:CLIP_CLAUDE_EXE = $fc; Equal (Get-ClaudeCli) $fc
    } finally { foreach ($v in @($keep.Keys)) { [Environment]::SetEnvironmentVariable($v, $keep[$v], 'Process') } } }
Check 'JOIN 3: on a machine that is not Windows the suite refuses to start unless CLIP_TESTS_REAL_MAC=1 (one line, exit 2), and with it says its stand-ins in one line and sets them (CLIP_TESTS_GUARD_TEST=1 takes this host as not Windows and stops after the guard, exit 3)' {
    foreach ($optIn in $false, $true) {
        $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = (Get-Process -Id $PID).Path; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path (Join-Path $root 'Tests') 'Run-Tests.ps1') + '"'; $psi.EnvironmentVariables['CLIP_TESTS_GUARD_TEST'] = '1'
        foreach ($k in 'CLIP_PLATFORM', 'CLIP_TESTS_REAL_MAC') { if ($psi.EnvironmentVariables.ContainsKey($k)) { $psi.EnvironmentVariables.Remove($k) } }
        if ($optIn) { $psi.EnvironmentVariables['CLIP_TESTS_REAL_MAC'] = '1' }
        $p = [Diagnostics.Process]::Start($psi); $err = $p.StandardError.ReadToEndAsync(); $out = $p.StandardOutput.ReadToEnd()
        if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch { }; throw 'the suite did not stop at once' }
        $lines = @($out -split "`r?`n" | Where-Object { $_ })
        if (-not $optIn) { Equal $p.ExitCode 2; Equal $lines.Count 1; if ($lines[0] -notmatch '^REFUSED: this is not Windows\. Here the suite runs only with CLIP_TESTS_REAL_MAC=1') { throw "it said: $($lines[0])" } }
        else { Equal $p.ExitCode 3; Equal $lines.Count 2; if ($lines[0] -notmatch '^STAND-INS \(CLIP_TESTS_REAL_MAC=1\): security, osascript, open and xcode-select only as a test''s <name>\.ps1 stand-in') { throw "it said: $($lines[0])" }; Equal $lines[1] 'GUARD TEST: stopped after the guard. Nothing was run.' }
    } }
Check 'JOIN 3: a test file that throws outside its checks is ONE failure, said with its file and line, and the next file still runs (Run-Tests.ps1''s own trap line, in a child)' {
    $tl = @([IO.File]::ReadAllLines((Join-Path (Join-Path $root 'Tests') 'Run-Tests.ps1')) | Where-Object { $_ -match '^trap \{' }); Equal $tl.Count 1
    $d = Join-Path $plT 'trapcheck'; [void](New-Item -ItemType Directory -Force $d)
    [IO.File]::WriteAllText((Join-Path $d 'a-throws.ps1'), "`$x = 1`r`nJoin-Path `$null 'y' | Out-Null`r`nWrite-Output 'A WENT ON'`r`n")
    [IO.File]::WriteAllText((Join-Path $d 'b-runs.ps1'), "Write-Output 'B RAN'`r`n")
    [IO.File]::WriteAllText((Join-Path $d 'mini.ps1'), "`$ErrorActionPreference = 'Stop'`r`n`$script:fail = 0`r`n" + $tl[0] + "`r`n. (Join-Path `$PSScriptRoot 'a-throws.ps1')`r`n. (Join-Path `$PSScriptRoot 'b-runs.ps1')`r`nWrite-Output ('FAILS ' + `$script:fail)`r`n")
    $o = @(& (Get-ClipHostExe) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $d 'mini.ps1') 2>&1 | ForEach-Object { [string]$_ })
    if (-not @($o | Where-Object { $_ -match '^  FAIL  a test file stopped outside its checks: .+\(a-throws\.ps1:\d+\)$' }).Count) { throw "said: $($o -join ' | ')" }
    if ($o -notcontains 'B RAN') { throw "the next file did not run: $($o -join ' | ')" }
    if ($o -notcontains 'FAILS 1') { throw "counted: $($o -join ' | ')" } }
Remove-Item $plT -Recurse -Force -ErrorAction SilentlyContinue
if ($plAlone) {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output ''; Write-Output "$($script:pass) passed, $($script:fail) failed."
    exit $(if ($script:fail) { 1 } else { 0 })
}
