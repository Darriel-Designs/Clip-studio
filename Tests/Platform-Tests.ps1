# What this machine is (Platform.ps1): the one place the app asks which PowerShell runs it, where the temp folder is,
# what a program is called, where the user's data lives, how a hidden child starts, which processes are its own jobs,
# and the two answers that differ between PowerShell 5.1 and 7 (dates in JSON, escaping in an address).
# Every check runs under Windows PowerShell 5.1 AND PowerShell 7, and says the same thing under both.
# Dot-sourced by Run-Tests.ps1 (Check, Equal, $root, $tmp come from there). ASCII-only source.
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
Remove-Item $plT -Recurse -Force -ErrorAction SilentlyContinue
