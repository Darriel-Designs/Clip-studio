# What this machine is: the few answers that differ between Windows and a Mac, or between Windows PowerShell 5.1 and
# PowerShell 7, asked in ONE place so the rest of the app never types them by hand. Loaded by Common.ps1 (and by the few
# scripts that run on their own without it). Plain functions, no window, nothing leaves the PC. On Windows PowerShell 5.1
# every answer is exactly what the app used before this file existed. ASCII-only source.
# The pages' own questions (11-28, P1): Get-ClipCapabilities, Use-ClipFileLock / Test-ClipFileLockHeld,
# Remove-ClipFileToBin, Show-ClipFile, Get-ClipBrowserExe, Save-AiKey / Remove-AiKey / Test-AiKeyThere / Get-AiKey,
# Get-ClipFontFile, Find-ClipPython; each says its Windows and its Mac answer where it is written.

# Windows or a Mac. Windows PowerShell 5.1 only runs on Windows; PowerShell 7 says which with $IsWindows / $IsMacOS.
# The tests' pretend seam: with CLIP_PLATFORM_TEST=1 AND CLIP_PLATFORM=mac (or windows) both answers follow
# CLIP_PLATFORM, so the Mac branches below run in the PC's own suite. Without CLIP_PLATFORM_TEST=1 it is never read.
# It is a PER-TEST seam: a check sets it (with stand-in tools on its own path) and clears it. Set for a whole run it sends every
# engine call down the Mac's branch on a PC (ffmpeg and python3 by their Mac names, the Keychain), so Tests\Run-Tests.ps1 refuses
# to start with it set. The whole-suite pretend Mac is pwsh 7 with CLIP_CAN_NOT=ReadText,FindFaces only (FORGE, J2 11-29).
function Get-ClipPretendPlatform {
    if ([string]$env:CLIP_PLATFORM_TEST -ne '1') { return '' }
    $p = ([string]$env:CLIP_PLATFORM).Trim().ToLowerInvariant(); if ($p -eq 'mac' -or $p -eq 'windows') { return $p }
    return ''
}
function Test-ClipIsWindows { $p = Get-ClipPretendPlatform; if ($p) { return ($p -eq 'windows') }; if ($PSVersionTable.PSEdition -ne 'Core') { return $true }; return [bool]$IsWindows }
function Test-ClipIsMac { $p = Get-ClipPretendPlatform; if ($p) { return ($p -eq 'mac') }; if ($PSVersionTable.PSEdition -ne 'Core') { return $false }; return [bool]$IsMacOS }

# The PowerShell that is running now, by its own full path (never the bare name powershell.exe), so a child started
# from here runs under the same PowerShell as its parent: 5.1 under 5.1, 7 under 7.
function Get-ClipHostExe {
    $name = 'powershell'; if ($PSVersionTable.PSEdition -eq 'Core') { $name = 'pwsh' }
    if (Test-ClipIsWindows) { $name += '.exe' }
    $p = Join-Path $PSHOME $name
    if ([IO.File]::Exists($p)) { return $p }
    return $name
}

# The temp folder. On Windows it is %TEMP%, read when asked (the tests and the render queue point it elsewhere); on a
# Mac, where there is no TEMP, the system's own (TMPDIR), without its trailing slash.
function Get-ClipTempDir {
    $t = [string]$env:TEMP
    if ($t) { return $t }
    $t = [IO.Path]::GetTempPath()
    if ($t.Length -gt 1) { $t = $t.TrimEnd([char[]]@([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)) }
    return $t
}

# A program's file name on this machine: 'ffmpeg' is ffmpeg.exe on Windows and ffmpeg on a Mac.
function Get-ClipToolName([string]$Name) { if (Test-ClipIsWindows) { return "$Name.exe" }; return $Name }

# The folders the user's own data lives in: Roaming (%APPDATA%), Local (%LOCALAPPDATA%) and Home (%USERPROFILE%).
# On Windows exactly those variables; on a Mac the home folder, and Library/Application Support for both data folders.
function Get-ClipDataDir([ValidateSet('Roaming', 'Local', 'Home')][string]$Kind = 'Home') {
    if (Test-ClipIsWindows) {
        if ($Kind -eq 'Roaming') { return [string]$env:APPDATA }
        if ($Kind -eq 'Local') { return [string]$env:LOCALAPPDATA }
        return [string]$env:USERPROFILE
    }
    $h = [string]$HOME; if (-not $h) { $h = [Environment]::GetFolderPath('UserProfile') }
    if ($Kind -eq 'Home') { return $h }
    if (Test-ClipIsMac) { return (Join-Path (Join-Path $h 'Library') 'Application Support') }
    if ($Kind -eq 'Roaming') { return [Environment]::GetFolderPath('ApplicationData') }
    return [Environment]::GetFolderPath('LocalApplicationData')
}

# The folders this machine keeps typefaces in (the app's own Fonts folder is added by Text.ps1). Windows: the Fonts
# folder and the one a font installed for this user alone goes to. A Mac: the system's, its Supplemental set (where
# Arial, Arial Black and the other classic faces are), the machine's and the user's own.
function Get-ClipFontDirs {
    if (Test-ClipIsWindows) {
        $w = [string]$env:WINDIR; if (-not $w) { $w = 'C:\Windows' }; $o = @(Join-Path $w 'Fonts')
        $l = [string]$env:LOCALAPPDATA; if ($l) { $o += (Join-Path (Join-Path (Join-Path $l 'Microsoft') 'Windows') 'Fonts') }
        return $o
    }
    $h = Get-ClipDataDir 'Home'
    if (Test-ClipIsMac) { return @('/System/Library/Fonts', '/System/Library/Fonts/Supplemental', '/Library/Fonts', (Join-Path (Join-Path $h 'Library') 'Fonts')) }
    return @('/usr/share/fonts', '/usr/local/share/fonts', (Join-Path (Join-Path (Join-Path $h '.local') 'share') 'fonts'))
}

# ----- what this machine can do -----
# Test-ClipCan 'ReadText'    a text reader for a picture: the lines of text on it with their boxes
# Test-ClipCan 'FindFaces'   a face finder for a picture: the faces on it with their boxes
# Windows has both built in (WinRT OCR and FaceDetector): Windows PowerShell 5.1 asks them itself, PowerShell 7 through a
# Windows PowerShell 5.1 child (Vision.ps1). A Mac has neither without a helper: a program at helpers/clip-vision (or the
# one CLIP_VISION_HELPER names) that keeps the contract written in Vision.ps1. CLIP_CAN_NOT (a comma list, e.g.
# "ReadText,FindFaces") takes abilities away, so a check can see what a machine without them gets.
function Test-ClipCan([ValidateSet('ReadText', 'FindFaces')][string]$What) {
    foreach ($n in @(([string]$env:CLIP_CAN_NOT) -split ',')) { if ($n.Trim() -eq $What) { return $false } }
    if (Get-Command Test-ClipVisionReady -ErrorAction SilentlyContinue) { return [bool](Test-ClipVisionReady $What) }
    return $false
}

# ----- starting a child script with no window -----
# Start-Process -WindowStyle and the -WindowStyle switch of PowerShell itself exist only on Windows; elsewhere a child
# started without a terminal has no window anyway. Splat this into Start-Process: @{ WindowStyle = 'Hidden' } on
# Windows, nothing elsewhere.
function Get-ClipHiddenStyle { if (Test-ClipIsWindows) { return @{ WindowStyle = 'Hidden' } }; return @{} }
# The command line for a hidden child PowerShell running one script: on Windows exactly the line the app always used
# ("-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "<script>" <more>").
function Get-ClipChildArgLine([string]$Script, [string]$More = '') {
    $hide = ''; if (Test-ClipIsWindows) { $hide = ' -WindowStyle Hidden' }
    $line = "-NoProfile -ExecutionPolicy Bypass$hide -File `"$Script`""
    if ($More) { $line += ' ' + $More }
    return $line
}
# Starts one script in a hidden child of the PowerShell running now and returns its process (with -Wait, once it ended).
function Start-ClipChild([Parameter(Mandatory = $true)][string]$Script, [string]$More = '', [switch]$Wait) {
    $hide = Get-ClipHiddenStyle; $exe = Get-ClipHostExe; $line = Get-ClipChildArgLine $Script $More
    if ($Wait) { return (Start-Process $exe @hide -PassThru -Wait -ArgumentList $line) }
    return (Start-Process $exe @hide -PassThru -ArgumentList $line)
}

# ----- the app's own running jobs -----
# Every PowerShell process on this machine with its command line (ProcessId, Name, CommandLine), whichever PowerShell
# runs it: powershell.exe AND pwsh.exe on Windows (the Win32_Process records themselves), pwsh on a Mac (from ps).
# The pages find their own jobs by a script name on the command line; this is where those processes come from.
function Get-ClipHostProcess {
    if (Test-ClipIsWindows) { return @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue) }
    $out = New-Object Collections.ArrayList
    foreach ($l in @(& ps -Ao 'pid=,args=' 2>$null)) {
        if ([string]$l -notmatch '^\s*(\d+)\s+(\S+)(.*)$') { continue }
        $leaf = Split-Path $Matches[2] -Leaf
        if ($leaf -notmatch '^-?pwsh(-preview)?$') { continue }
        [void]$out.Add([pscustomobject]@{ ProcessId = [int]$Matches[1]; Name = $leaf.TrimStart('-'); CommandLine = ($Matches[2] + $Matches[3]) })
    }
    return @($out)
}
# The command line of one running process, or '' when it is gone or cannot be read (M20, after the freeze: the server's stale one-copy file). Windows:
# Win32_Process. Elsewhere /bin/ps -o command= -ww -p <pid> by its full path (never the PATH). TEST ONLY: with CLIP_PLATFORM_TEST=1 and CLIP_PS_EXE naming a
# stand-in (a .ps1), that stand-in is asked instead, so the Mac way can be proven on a PC.
function Get-ClipProcessCommandLine([int]$ProcessId) {
    if ($ProcessId -le 0) { return '' }
    try { if (-not (Get-Process -Id $ProcessId -ErrorAction Stop)) { return '' } } catch { return '' }
    if (Test-ClipIsWindows) { try { return [string](Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction Stop).CommandLine } catch { return '' } }
    $ps = $(if ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and $env:CLIP_PS_EXE) { [string]$env:CLIP_PS_EXE } else { '/bin/ps' })
    if (-not [IO.File]::Exists($ps)) { return '' }
    try { $r = Invoke-ClipToolTimed $ps @('-o', 'command=', '-ww', '-p', [string]$ProcessId) 5000; if ($r.Code -ne 0 -or $r.TimedOut) { return '' }; return ([string]$r.Out).Trim() } catch { return '' }
}
# Stops a process and everything it started. Windows: taskkill /F /T (what the app always did); elsewhere .NET's own.
function Stop-ClipProcessTree([Diagnostics.Process]$Process) {
    if (-not $Process) { return }
    if (Test-ClipIsWindows) { & taskkill.exe /F /T /PID $Process.Id 2>$null | Out-Null; return }
    $Process.Kill($true)
}

# ----- answers that differ between PowerShell 5.1 and 7 -----
# ConvertFrom-Json that keeps a date-looking string a string. PowerShell 7 turns "2031-01-02T04:00:00" into a [datetime]
# (5.1 never does), and the app reads its own stamps back as text. PowerShell 7.5 and later say so with
# -DateKind String; 5.1 gets the plain call. Arrays come out exactly as each host's own ConvertFrom-Json gives them.
# Use it where the app reads its own files (stamps, records, history); a reply from the AI or a tool can stay plain.
function ConvertFrom-ClipJson {
    param([Parameter(ValueFromPipeline = $true, Position = 0)][AllowNull()][AllowEmptyString()]$InputObject)
    begin { $items = New-Object Collections.ArrayList }
    process { [void]$items.Add($InputObject) }
    end {
        $v = $PSVersionTable.PSVersion
        if ($PSVersionTable.PSEdition -eq 'Core' -and ($v.Major -gt 7 -or ($v.Major -eq 7 -and $v.Minor -ge 5))) { $items.ToArray() | ConvertFrom-Json -DateKind String }
        else { $items.ToArray() | ConvertFrom-Json }
    }
}
# One part of a path written into an address (file:///...): [Uri]::EscapeDataString, with ! ' ( ) * left as they are
# on both hosts. Windows PowerShell 5.1 (.NET Framework) leaves those five alone; PowerShell 7 (.NET) escapes them.
function ConvertTo-ClipUrlPart([string]$Text) {
    return ([Uri]::EscapeDataString($Text) -replace '%21', '!' -replace '%27', "'" -replace '%28', '(' -replace '%29', ')' -replace '%2A', '*')
}

# ----- THE LOCK: the one door for the locks the app's processes share -----
# Every lock between the app's processes (the clip notes ClipStudioClipNotes, the make queue StreamClipVerticalQueue,
# a recording's run ClipStudioAfterStream-<recording>, the post drafts StreamClipPostDrafts, the Post window
# StreamClipPostQueue, and any new one) is taken here and nowhere else; Tests\Platform-Tests.ps1 fails on a second door.
# On Windows it takes BOTH, always the named mutex of that name first, then the lock file, and lets go in reverse: the
# app before this build (and any older copy still running) takes exactly that named mutex, so the two keep excluding
# each other, and one fixed order inside one function cannot deadlock. Elsewhere the lock file only (a named mutex does
# not reach across processes there). The lock file is <temp>/clipstudio-locks/<n>.lock opened with FileShare None (Windows:
# an open handle nobody else can open, deleted as its holder closes it; .NET on a Mac or Linux: flock, which every .NET
# process honours; the file is left there, because deleting it would let a second holder lock a new file while a waiter
# still locks the old one). The OS lets go of both when the holder ends, even when it is killed (an abandoned mutex is
# taken over, not an error).
# Re-entrant per runspace per name: a second take of a name this runspace already holds goes straight in and raises a
# count; only the outermost release lets go. (Another runspace of the same process is excluded like another process:
# the mutex belongs to a thread and the lock file to a handle.)
# Two shapes, one mechanism:
#   $t = Enter-ClipFileLock -Name <n> [-TimeoutMs 10000] [-RunAnyway] [-StopCheck { <true to give up> }]
#   try { <the body, in the caller's own scope> } finally { Exit-ClipFileLock $t }
#   Use-ClipFileLock -Name <n> [-TimeoutMs 10000] [-RunAnyway] -Script { ... } [-ArgumentList ...]   (built on the pair;
#   the script runs in its own scope, so a variable it sets is not seen after: return it instead)
# -TimeoutMs: -1 waits for ever, 0 tries once. When the wait runs out it throws a TimeoutException "Busy: another job
# holds '<n>' (<who>; waited N s).", or with -RunAnyway hands back a token that holds nothing, so the body runs without the
# lock (Update-ClipMeta's 15 s rule). -StopCheck is asked between tries; when it answers true Enter gives up and returns
# $null (a make cancelled while it waits). Who holds it: the holder writes its process id into <lock file>.who (the lock
# file itself cannot be read while it is held); an older app holding only the mutex leaves none.
# Not the server's in-process Use-ClipLock (Serve-Core.ps1), which is a different thing.
if ($null -eq $script:ClipLocksHeld) { $script:ClipLocksHeld = @{} }      # loaded again (Common.ps1 dot-sourced twice) it keeps what is held
function Get-ClipLockFile([Parameter(Mandatory = $true)][string]$Name) {
    $safe = ($Name -replace '[^A-Za-z0-9_.-]', '_'); if (-not $safe) { $safe = '_' }
    return (Join-Path (Join-Path (Get-ClipTempDir) 'clipstudio-locks') ($safe + '.lock'))
}
function Open-ClipLockStream([string]$File) {
    $opt = [IO.FileOptions]::None; if (Test-ClipIsWindows) { $opt = [IO.FileOptions]::DeleteOnClose }
    try { return (New-Object IO.FileStream($File, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, $opt)) }
    catch [UnauthorizedAccessException] { return $null }      # Windows: the file is being deleted by the last holder
    catch [IO.IOException] { return $null }                   # held by another process (a sharing violation, or flock refused)
}
# Who holds the lock <n>, in words for the busy sentence.
function Get-ClipLockWho([string]$Name) {
    $w = ''; try { $wf = (Get-ClipLockFile $Name) + '.who'; if ([IO.File]::Exists($wf)) { $w = ([IO.File]::ReadAllText($wf)).Trim() } } catch { $w = '' }
    if ($w -match '^\d+$') { $gp = $null; try { $gp = Get-Process -Id ([int]$w) -ErrorAction Stop } catch { $gp = $null }; if ($gp) { return "held by process $w ($($gp.ProcessName))" } }
    return 'held by a process that wrote no id: an older Clip Studio, or one that is ending'
}
function Enter-ClipFileLock {
    param([Parameter(Mandatory = $true)][string]$Name, [int]$TimeoutMs = 10000, [switch]$RunAnyway, [scriptblock]$StopCheck)
    $had = $script:ClipLocksHeld[$Name]
    if ($had) { $had.Depth++; return [pscustomobject]@{ Name = $Name; Held = $true } }
    $clk = [Diagnostics.Stopwatch]::StartNew()
    $over = { $TimeoutMs -ge 0 -and $clk.ElapsedMilliseconds -ge $TimeoutMs }
    $mx = $null; $gotMx = $false; $fs = $null
    try {
        if (Test-ClipIsWindows) {
            $mx = New-Object Threading.Mutex($false, $Name)
            while ($true) {
                $step = 100; if ($TimeoutMs -ge 0) { $step = [int][Math]::Max(0, [Math]::Min(100, $TimeoutMs - $clk.ElapsedMilliseconds)) }
                try { $gotMx = $mx.WaitOne($step) } catch [Threading.AbandonedMutexException] { $gotMx = $true }      # its last holder was killed: it is ours
                if ($gotMx) { break }
                if ($StopCheck -and (& $StopCheck)) { return $null }
                if (& $over) { break }
            }
        }
        if (-not $mx -or $gotMx) {
            $file = Get-ClipLockFile $Name; $dir = Split-Path $file -Parent
            if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
            while ($true) {
                $fs = Open-ClipLockStream $file; if ($fs) { break }
                if ($StopCheck -and (& $StopCheck)) { return $null }
                if (& $over) { break }
                Start-Sleep -Milliseconds 50
            }
        }
        if (-not $fs) {
            if ($RunAnyway) { return [pscustomobject]@{ Name = $Name; Held = $false } }
            throw (New-Object TimeoutException("Busy: another job holds '$Name' ($(Get-ClipLockWho $Name); waited $([Math]::Round($clk.ElapsedMilliseconds / 1000.0, 1)) s)."))
        }
        $who = (Get-ClipLockFile $Name) + '.who'
        try { $b = [Text.Encoding]::ASCII.GetBytes([string]$PID); $fs.SetLength(0); $fs.Write($b, 0, $b.Length); $fs.Flush(); [IO.File]::WriteAllText($who, [string]$PID) } catch { }
        $script:ClipLocksHeld[$Name] = @{ Depth = 1; Fs = $fs; Mutex = $mx; Who = $who }
        $fs = $null; $mx = $null      # the table owns them now
        return [pscustomobject]@{ Name = $Name; Held = $true }
    } finally {
        if ($fs) { $fs.Dispose() }
        if ($mx) { if ($gotMx) { try { $mx.ReleaseMutex() } catch { } }; $mx.Dispose() }
    }
}
function Exit-ClipFileLock($Token) {
    if (-not $Token -or -not $Token.Held) { return }
    $Token.Held = $false
    $st = $script:ClipLocksHeld[[string]$Token.Name]; if (-not $st) { return }
    $st.Depth--; if ($st.Depth -gt 0) { return }
    $script:ClipLocksHeld.Remove([string]$Token.Name)
    try { if ([IO.File]::Exists($st.Who)) { [IO.File]::Delete($st.Who) } } catch { }
    try { $st.Fs.Dispose() } catch { }
    if ($st.Mutex) { try { $st.Mutex.ReleaseMutex() } catch { }; $st.Mutex.Dispose() }
}
function Use-ClipFileLock {
    param([Parameter(Mandatory = $true)][string]$Name, [int]$TimeoutMs = 10000, [Parameter(Mandatory = $true)][scriptblock]$Script, [object[]]$ArgumentList = @(), [switch]$RunAnyway)
    $clipLockToken = Enter-ClipFileLock -Name $Name -TimeoutMs $TimeoutMs -RunAnyway:$RunAnyway
    try { return (& $Script @ArgumentList) } finally { Exit-ClipFileLock $clipLockToken }
}
# Is the lock <n> held by some process right now? (Clip-Home's "is After-Stream running for this recording".) Never
# creates the lock file or the mutex; a held lock file is told by trying to open it for a moment. On Windows the named
# mutex of that name counts too, so a run of the app before this build (mutex only) is seen as well.
function Test-ClipFileLockHeld([Parameter(Mandatory = $true)][string]$Name) {
    if ($script:ClipLocksHeld[$Name]) { return $true }
    if (Test-ClipIsWindows) { $m = $null; try { if ([Threading.Mutex]::TryOpenExisting($Name, [ref]$m)) { return $true } } catch { } finally { if ($m) { $m.Dispose() } } }
    $file = Get-ClipLockFile $Name; if (-not [IO.File]::Exists($file)) { return $false }
    try { $tf = New-Object IO.FileStream($file, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $tf.Dispose(); return $false }
    catch [IO.FileNotFoundException] { return $false }
    catch [UnauthorizedAccessException] { return $true }
    catch [IO.IOException] { return $true }
}

# ----- a program of the Mac's own (security, osascript, open), by its full path -----
# The first one on the PATH (so a test can put a stand-in that records its arguments first on the PATH), else
# /usr/bin/<name>, where macOS keeps all three. $null when there is none.
# TEST ONLY, THE REAL-TOOLS GUARD (JOIN 3, for a run on a real Mac): under a test (a -TestHooks server, the tests' seam CLIP_PLATFORM_TEST=1, or
# CLIP_TESTS_NO_REAL_TOOLS=1, which Tests\Run-Tests.ps1 sets for a whole run on a real Mac) the four tools that reach something real on a Mac
# (security: the login Keychain; osascript: the Finder and its Trash; open: a Finder window; xcode-select: the developer tools' install window)
# are answered ONLY by a test's stand-in script, <name>.ps1 in a folder on the PATH (looked for by name, folder by folder, the same on every
# system); the machine's own program is never returned then, so a test cannot reach it.
function Test-ClipNoRealTools { return ([bool]$ClipShared.TestHooks -or [string]$env:CLIP_PLATFORM_TEST -eq '1' -or [string]$env:CLIP_TESTS_NO_REAL_TOOLS -eq '1' -or [string]$env:CLIP_UNDER_TESTS -eq '1') }      # CLIP_UNDER_TESTS: set by Tests\Run-Tests.ps1 for every run (M20, R16 ruling 4)
function Get-ClipMacTool([Parameter(Mandatory = $true)][string]$Name) {
    if ($Name -in 'security', 'osascript', 'open', 'xcode-select' -and (Test-ClipNoRealTools)) {
        foreach ($d in @(([string]$env:PATH) -split [regex]::Escape([string][IO.Path]::PathSeparator))) { if ($d) { try { $s = Join-Path $d.Trim('"') "$Name.ps1"; if ([IO.File]::Exists($s)) { return $s } } catch { } } }
        return $null
    }
    $c = Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return [string]$c.Source }
    $p = '/usr/bin/' + $Name; if ([IO.File]::Exists($p)) { return $p }
    return $null
}
# Runs a program with its arguments and no window, waits at most TimeoutMs, and gives @{ Code; Out (stdout and stderr);
# TimedOut } (a program still running then is ended). The arguments are quoted by the rules both .NET hosts parse
# back on every system. A .ps1 (a test's stand-in) runs in this process instead, without the time limit.
function ConvertTo-ClipArgText([string]$Arg) {
    if ($Arg.Length -gt 0 -and $Arg -notmatch '[\s"]') { return $Arg }
    $sb = New-Object Text.StringBuilder; [void]$sb.Append('"'); $bs = 0
    foreach ($ch in $Arg.ToCharArray()) {
        if ($ch -eq '\') { $bs++; continue }
        if ($ch -eq '"') { [void]$sb.Append('\', 2 * $bs + 1); [void]$sb.Append('"'); $bs = 0; continue }
        if ($bs) { [void]$sb.Append('\', $bs); $bs = 0 }; [void]$sb.Append($ch)
    }
    if ($bs) { [void]$sb.Append('\', 2 * $bs) }; [void]$sb.Append('"')
    return $sb.ToString()
}
function Invoke-ClipToolTimed([Parameter(Mandatory = $true)][string]$Exe, [string[]]$Arguments = @(), [int]$TimeoutMs = 15000) {
    if ($Exe -like '*.ps1') { $o = & $Exe @Arguments 2>&1; return @{ Code = [int]$LASTEXITCODE; Out = ((@($o) | ForEach-Object { [string]$_ }) -join "`n"); TimedOut = $false } }
    $si = New-Object Diagnostics.ProcessStartInfo; $si.FileName = $Exe; $si.Arguments = ((@($Arguments) | ForEach-Object { ConvertTo-ClipArgText ([string]$_) }) -join ' ')
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($si)
    try {
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutMs)) { try { $p.Kill() } catch { }; [void]$p.WaitForExit(2000); return @{ Code = -1; Out = ''; TimedOut = $true } }
        $p.WaitForExit()
        return @{ Code = $p.ExitCode; Out = (($out.Result + $err.Result).Trim()); TimedOut = $false }
    } finally { $p.Dispose() }
}
# The test seam for file actions: CLIP_FILEOPS_STUB=<log file> records each action as one JSON line instead of doing it
# (a file "sent to the bin" is moved into <log file>.bin, so it is gone from its place as after a real delete).
function Write-ClipFileOpStub([string]$Op, [string]$Path, [string]$Exe, $CallArgs) {
    $log = [string]$env:CLIP_FILEOPS_STUB
    $line = (ConvertTo-Json -Compress -InputObject ([ordered]@{ op = $Op; path = $Path; exe = $Exe; args = @($CallArgs | ForEach-Object { [string]$_ }); mac = [bool](Test-ClipIsMac) }))
    [IO.File]::AppendAllText($log, $line + "`n")
}

# ----- delete a file to the Recycle Bin (Windows) or the Trash (a Mac) -----
# Remove-ClipFileToBin -Path <full> [-Dialogs OnlyErrorDialogs|AllDialogs] -> @{ ok; said }
# Windows: Microsoft.VisualBasic's DeleteFile to the Recycle Bin, exactly as the screens do it (Clip-Library,
# Clip-Review: OnlyErrorDialogs; Clip-Home: AllDialogs with No keeping the file, i.e. 'DoNothing'). A Mac: the Finder
# deletes it (osascript; the Finder's own Trash, so Put Back works), else it is moved into ~/.Trash (CLIP_TRASH_DIR in a
# test). Anything else: not available. ok is true only when the file is gone from its place.
# The word for that place, for the pages (M7): 'the Recycle Bin' on Windows, 'the Trash' elsewhere (the word Remove-ClipFileToBin says).
function Get-ClipBinWord { if (Test-ClipIsWindows) { return 'the Recycle Bin' }; return 'the Trash' }
function Get-ClipTrashDir { if ($env:CLIP_TRASH_DIR) { return [string]$env:CLIP_TRASH_DIR }; return (Join-Path (Get-ClipDataDir 'Home') '.Trash') }
function ConvertTo-ClipAppleScriptText([string]$Text) { return ($Text -replace '\\', '\\' -replace '"', '\"') }
function Remove-ClipFileToBin {
    param([Parameter(Mandatory = $true)][string]$Path, [ValidateSet('OnlyErrorDialogs', 'AllDialogs')][string]$Dialogs = 'OnlyErrorDialogs')
    $win = Test-ClipIsWindows; $mac = Test-ClipIsMac
    $bin = Get-ClipBinWord
    if (-not $win -and -not $mac) { return @{ ok = $false; said = 'Not available on this machine: moving a file to the bin.' } }
    if (-not [IO.File]::Exists($Path)) { return @{ ok = $false; said = "It is not there any more: $Path" } }
    if ($env:CLIP_FILEOPS_STUB) {
        $a = $(if ($win) { @($Path, $Dialogs, 'SendToRecycleBin', $(if ($Dialogs -eq 'AllDialogs') { 'DoNothing' } else { 'ThrowException' })) } else { @('-e', ('tell application "Finder" to delete POSIX file "' + (ConvertTo-ClipAppleScriptText $Path) + '"')) })
        Write-ClipFileOpStub 'bin' $Path $(if ($win) { 'Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile' } else { 'osascript' }) $a
        $sb = [string]$env:CLIP_FILEOPS_STUB + '.bin'; [void][IO.Directory]::CreateDirectory($sb)
        [IO.File]::Move($Path, (Join-Path $sb ([Guid]::NewGuid().ToString('N') + '-' + [IO.Path]::GetFileName($Path))))
        return @{ ok = $true; said = "Sent to $bin." }
    }
    if ($win) {
        try {
            Add-Type -AssemblyName Microsoft.VisualBasic
            if ($Dialogs -eq 'AllDialogs') { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Path, 'AllDialogs', 'SendToRecycleBin', 'DoNothing') }
            else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        } catch { return @{ ok = $false; said = "Could not delete it: $($_.Exception.Message)" } }
        if ([IO.File]::Exists($Path)) { return @{ ok = $false; said = 'Not deleted: it is still there.' } }
        return @{ ok = $true; said = 'Sent to the Recycle Bin.' }
    }
    $why = ''
    $osa = Get-ClipMacTool 'osascript'
    if ($osa) {
        # the first time, macOS asks the person whether this may control the Finder, and osascript waits for the answer:
        # 15 s, then the file is moved into the Trash folder instead, so a delete from the page never hangs
        try { $r = Invoke-ClipToolTimed $osa @('-e', ('tell application "Finder" to delete POSIX file "' + (ConvertTo-ClipAppleScriptText $Path) + '"')) 15000
              if ($r.TimedOut) { $why = 'the Finder did not answer in 15 s' } elseif ($r.Code -ne 0) { $why = ([string]$r.Out).Trim() } } catch { $why = $_.Exception.Message }
    }
    if (-not [IO.File]::Exists($Path)) { return @{ ok = $true; said = 'Sent to the Trash.' } }
    if (-not $env:CLIP_TRASH_DIR -and (Test-ClipNoRealTools)) { return @{ ok = $false; said = 'Not deleted: a test may not use this Mac''s real Trash (no CLIP_TRASH_DIR).' } }      # the guard above (JOIN 3)
    try {      # the Finder would not (no permission to script it, or no Finder): move it into the Trash folder ourselves
        $t = Get-ClipTrashDir; if (-not [IO.Directory]::Exists($t)) { [void][IO.Directory]::CreateDirectory($t) }
        $dest = Join-Path $t ([IO.Path]::GetFileName($Path))
        if ([IO.File]::Exists($dest) -or [IO.Directory]::Exists($dest)) { $dest = Join-Path $t ([IO.Path]::GetFileNameWithoutExtension($Path) + ' ' + (Get-Date).ToString('HH-mm-ss-fff') + [IO.Path]::GetExtension($Path)) }
        [IO.File]::Move($Path, $dest)
    } catch { $m = $_.Exception.Message; if ($why) { $m = "$why; $m" }; return @{ ok = $false; said = "Could not delete it: $m" } }
    if ([IO.File]::Exists($Path)) { return @{ ok = $false; said = 'Not deleted: it is still there.' } }
    return @{ ok = $true; said = 'Sent to the Trash.' }
}

# ----- show a file in its folder, or open a folder -----
# Show-ClipFile -Path <full> [-Folder] -> @{ ok; said }
# Without -Folder the file (or folder) is shown selected in its folder: Windows explorer.exe /select,"<p>" (the
# screens' own call); a Mac open -R <p>. With -Folder the folder is opened (a file's own folder when Path is a file):
# Windows explorer.exe "<dir>"; a Mac open <dir>. Get-ClipShowFileCall gives the call without making it.
function Get-ClipShowFileCall([Parameter(Mandatory = $true)][string]$Path, [switch]$Folder) {
    $target = $Path; if ($Folder -and [IO.File]::Exists($Path)) { $target = Split-Path $Path -Parent }
    if (Test-ClipIsWindows) {
        if ($Folder) { return [pscustomobject]@{ Exe = 'explorer.exe'; Args = "`"$target`""; Target = $target } }
        return [pscustomobject]@{ Exe = 'explorer.exe'; Args = "/select,`"$target`""; Target = $target }
    }
    if (Test-ClipIsMac) {
        if ($Folder) { return [pscustomobject]@{ Exe = 'open'; Args = @($target); Target = $target } }
        return [pscustomobject]@{ Exe = 'open'; Args = @('-R', $target); Target = $target }
    }
    return $null
}
function Show-ClipFile([Parameter(Mandatory = $true)][string]$Path, [switch]$Folder) {
    $c = Get-ClipShowFileCall -Path $Path -Folder:$Folder
    if (-not $c) { return @{ ok = $false; said = 'Not available on this machine: showing a file in its folder.' } }
    if (-not [IO.File]::Exists($c.Target) -and -not [IO.Directory]::Exists($c.Target)) { return @{ ok = $false; said = "It is not there any more: $($c.Target)" } }
    if ($env:CLIP_FILEOPS_STUB) { Write-ClipFileOpStub $(if ($Folder) { 'folder' } else { 'show' }) $Path $c.Exe $c.Args; return @{ ok = $true; said = 'Shown.' } }
    try {
        if (Test-ClipIsWindows) { Start-Process $c.Exe $c.Args }
        else {
            $open = Get-ClipMacTool 'open'; if (-not $open) { return @{ ok = $false; said = 'Not available on this machine: showing a file in its folder (no "open").' } }
            $a = @($c.Args); $o = & $open @a 2>&1; if ($LASTEXITCODE -ne 0) { return @{ ok = $false; said = "Could not show it: $((@($o) -join ' ').Trim())" } }
        }
    } catch { return @{ ok = $false; said = "Could not show it: $($_.Exception.Message)" } }
    return @{ ok = $true; said = 'Shown.' }
}

# ----- the browser that draws the covers and opens the TikTok window -----
# Get-ClipBrowserExe -> full path or $null. CLIP_BROWSER_EXE first (when it is set, only that file: a test points it
# at nothing to see "no browser"). Windows: Microsoft Edge where Hook-Cover's Get-EdgePath looks, in its order (Program
# Files (x86), Program Files, the user's own). A Mac: Google Chrome, then Microsoft Edge, in /Applications then
# ~/Applications. Safari has no headless mode, so it is never the answer. Chrome's headless switches are Edge's.
function Get-ClipBrowserCandidates {
    if (Test-ClipIsWindows) { return @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe") }
    if (Test-ClipIsMac) {
        $h = Get-ClipDataDir 'Home'; $o = @(); $roots = @('/Applications', (Join-Path $h 'Applications'))
        # TEST ONLY (JOIN 3): with CLIP_PLATFORM_TEST=1 and CLIP_BROWSER_APPS_DIR a test's folder, the two places are <that>/Applications and
        # <that>/home/Applications, never the machine's own; a whole run on a real Mac (CLIP_TESTS_NO_REAL_TOOLS=1) without it lists none.
        if ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and $env:CLIP_BROWSER_APPS_DIR) { $roots = @((Join-Path ([string]$env:CLIP_BROWSER_APPS_DIR) 'Applications'), (Join-Path (Join-Path ([string]$env:CLIP_BROWSER_APPS_DIR) 'home') 'Applications')) }
        elseif ([string]$env:CLIP_TESTS_NO_REAL_TOOLS -eq '1' -or [string]$env:CLIP_UNDER_TESTS -eq '1') { return @() }      # or any whole test run (CLIP_UNDER_TESTS, M20)
        foreach ($apps in $roots) {
            $o += (Join-Path $apps 'Google Chrome.app/Contents/MacOS/Google Chrome'); $o += (Join-Path $apps 'Microsoft Edge.app/Contents/MacOS/Microsoft Edge') }
        return $o
    }
    return @('/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/microsoft-edge')
}
function Get-ClipBrowserExe {
    if ($env:CLIP_BROWSER_EXE) { if ([IO.File]::Exists([string]$env:CLIP_BROWSER_EXE)) { return [string]$env:CLIP_BROWSER_EXE }; return $null }
    foreach ($p in @(Get-ClipBrowserCandidates)) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}

# ----- the AI key store -----
# Save-AiKey -Name <env name> -Key <text> -> @{ ok; said }; Remove-AiKey -Name -> @{ ok; said };
# Test-AiKeyThere -Name [-OrMachine] -> bool; Get-AiKey -Name -> the key or $null (for the engine's own call to the AI;
# a page never gets it back).
# Windows: the User environment variable, as the screens do it (Clip-Ai.ps1:306/310: User AND this process).
# Test-AiKeyThere: the User variable (Clip-Ai's Test-KeyThere), -OrMachine also the machine-wide one (Clip-Home's
# Test-KeySaved); Get-AiKey: this process, then User, then Machine (Common.ps1's order).
# A Mac: the login Keychain through /usr/bin/security, service "ClipStudio", account <name>. The key goes to `security -i` on its STANDARD
# INPUT (one add-generic-password line), never on a command line, which any process on the machine could read while it runs; whether it
# was kept is then asked with find-generic-password (no -w: the key is never printed for that). The one key store: Settings-Model.ps1,
# Home-Model.ps1 and Clip-Ai.ps1 all come here. Elsewhere: not available.
# TEST ONLY: with CLIP_PLATFORM_TEST=1 and CLIP_KEYCHAIN_EXE naming a stand-in .ps1 the Keychain way is taken on any machine through that
# stand-in (Tests\Stand-In-Security.ps1), so no test ever writes the real user environment or a real keychain.
# TEST ONLY, the Windows way's stand-in (M16): with CLIP_PLATFORM_TEST=1 and CLIP_KEYSTORE_DIR naming a folder, the USER side of the Windows way
# (Save-AiKey, Remove-AiKey, Test-AiKeyThere, Get-AiKey) is a small file in that folder (user-env.json, name -> key) and never the real user
# environment; this process's copy (the Process scope) is kept and cleared as today. Tests assert Test-ClipKeyStoreStandIn before they act.
# The same idea as Remote-View.ps1's CLIP_REMOTE_STORE_DIR (M15).
# THE GUARD: a test server (-TestHooks: $ClipShared.TestHooks, as Remote-View.ps1 asks it), any process with the tests' seam on
# (CLIP_PLATFORM_TEST=1, which only a test sets) or any process of a whole test run (CLIP_UNDER_TESTS=1: Tests\Run-Tests.ps1 sets it once at its start and
# every child inherits it; R16 ruling 4, M20) may not write the real user environment: without the stand-in Save-AiKey and Remove-AiKey
# refuse in one plain line and write nothing.
# A removal is [NullString]::Value, never $null: PowerShell hands a .NET string parameter '' for $null, and under PowerShell 7 (.NET 11)
# '' SETS an empty variable instead of deleting it (measured at Process scope, M16 11-29); Windows PowerShell 5.1 deleted on '' as well.
function Test-ClipKeyStoreStandIn { return ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and [bool]$env:CLIP_KEYSTORE_DIR) }
function Test-ClipKeyStoreRealForbidden { return (([bool]$ClipShared.TestHooks -or [string]$env:CLIP_PLATFORM_TEST -eq '1' -or [string]$env:CLIP_UNDER_TESTS -eq '1') -and -not (Test-ClipKeyStoreStandIn)) }
function Get-ClipKeyStoreFile { return (Join-Path ([string]$env:CLIP_KEYSTORE_DIR) 'user-env.json') }
function Read-ClipKeyStoreFile {
    $o = [ordered]@{}; $f = Get-ClipKeyStoreFile; if (-not (Test-Path -LiteralPath $f)) { return $o }
    $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json; foreach ($p in @($j.PSObject.Properties)) { $o[$p.Name] = [string]$p.Value }
    return $o
}
function Write-ClipKeyStoreFile($Map) {
    $f = Get-ClipKeyStoreFile; [void](New-Item -ItemType Directory -Force (Split-Path -Parent $f))
    $t = $(if ($Map.Count) { ([pscustomobject]$Map) | ConvertTo-Json } else { '{}' })
    [IO.File]::WriteAllText($f, $t, (New-Object Text.UTF8Encoding($false)))
}
# The user side of the Windows way: the stand-in's file when it is active, else the real User variable; under a test with no stand-in (the guard
# above) none: a test never reads the real user settings either (R16 ruling 3, M20), so no answer depends on what this machine has saved.
function Get-ClipUserKey([string]$Name) {
    if (Test-ClipKeyStoreStandIn) { $m = Read-ClipKeyStoreFile; if ($m.Contains($Name)) { return [string]$m[$Name] }; return $null }
    if (Test-ClipKeyStoreRealForbidden) { return $null }
    return [Environment]::GetEnvironmentVariable($Name, 'User')
}
function Set-ClipUserKey([string]$Name, [string]$Key) {
    if (Test-ClipKeyStoreStandIn) { $m = Read-ClipKeyStoreFile; $m[$Name] = $Key; Write-ClipKeyStoreFile $m; return }
    [Environment]::SetEnvironmentVariable($Name, $Key, 'User')
}
function Remove-ClipUserKey([string]$Name) {
    if (Test-ClipKeyStoreStandIn) { $m = Read-ClipKeyStoreFile; if ($m.Contains($Name)) { $m.Remove($Name) }; Write-ClipKeyStoreFile $m; return }
    [Environment]::SetEnvironmentVariable($Name, [NullString]::Value, 'User')
}
function Test-ClipKeyName([string]$Name) { return ($Name -match '^[A-Za-z_][A-Za-z0-9_]*$') }
function Test-ClipKeychainTestMode { return ([string]$env:CLIP_PLATFORM_TEST -eq '1' -and [bool]$env:CLIP_KEYCHAIN_EXE) }
function Test-ClipKeyEnvWay { return ((Test-ClipIsWindows) -and -not (Test-ClipKeychainTestMode)) }
function Get-ClipKeychainTool { if (Test-ClipKeychainTestMode) { return [string]$env:CLIP_KEYCHAIN_EXE }; if (Test-ClipIsMac) { return (Get-ClipMacTool 'security') }; return $null }
# What the Keychain line can carry without quoting: letters, digits and . _ ~ + / = - (every service's keys are made of these).
function Test-ClipKeyText([string]$Key) { return ($Key -cmatch '^[A-Za-z0-9._~+/=-]+$') }
# security with these arguments and, when given, this text on its standard input. A stand-in .ps1 runs as a child of this same PowerShell.
# -> @{ Code; Out } (Out: its standard output only); 20 s at most; never throws for a non-zero exit.
function Invoke-ClipKeychain([string]$Exe, [string[]]$Arguments = @(), [string]$Stdin = $null) {
    $si = New-Object Diagnostics.ProcessStartInfo; $all = @($Arguments)
    if ($Exe -like '*.ps1') { $si.FileName = (Get-ClipHostExe); $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Exe) + $all } else { $si.FileName = $Exe }
    $si.Arguments = ((@($all) | ForEach-Object { ConvertTo-ClipArgText ([string]$_) }) -join ' ')
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardInput = $true; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true
    # the input side without a byte-order mark: Process.Start writes the encoding's preamble into the pipe at once when this process's input
    # encoding is UTF-8 with one (measured inside the render queue: security -i then read '<BOM>add-generic-password' and refused it)
    $noBom = New-Object Text.UTF8Encoding($false); $inWas = $null
    if ($si.PSObject.Properties['StandardInputEncoding']) { $si.StandardInputEncoding = $noBom }
    else { try { $inWas = [Console]::InputEncoding; [Console]::InputEncoding = $noBom } catch { $inWas = $null } }
    try { $p = [Diagnostics.Process]::Start($si) } finally { if ($inWas) { try { [Console]::InputEncoding = $inWas } catch { } } }
    try {
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        # bytes, not the writer: the writer puts a byte-order mark first when this process's input encoding is UTF-8 (measured inside the render queue:
        # security -i then read '<BOM>add-generic-password' and refused it)
        $sin = $p.StandardInput.BaseStream
        try { if ($null -ne $Stdin) { $ib = [Text.Encoding]::ASCII.GetBytes($Stdin); $sin.Write($ib, 0, $ib.Length); $sin.Flush() } } finally { $sin.Close() }
        if (-not $p.WaitForExit(20000)) { try { $p.Kill() } catch { }; return @{ Code = -1; Out = '' } }
        $p.WaitForExit(); [void]$err.Wait(3000)
        return @{ Code = $p.ExitCode; Out = $(if ($out.Wait(3000)) { [string]$out.Result } else { '' }) }
    } finally { $p.Dispose() }
}
function Save-AiKey([Parameter(Mandatory = $true)][string]$Name, [string]$Key) {
    if (-not (Test-ClipKeyName $Name)) { return @{ ok = $false; said = "Not a key name: $Name" } }
    $Key = ([string]$Key).Trim(); if (-not $Key) { return @{ ok = $false; said = 'No key was given.' } }
    if (Test-ClipKeyEnvWay) {
        if (Test-ClipKeyStoreRealForbidden) { return @{ ok = $false; said = 'Not saved: a test may not write the real Windows user settings (no key store stand-in).' } }
        try { Set-ClipUserKey $Name $Key; [Environment]::SetEnvironmentVariable($Name, $Key, 'Process') }
        catch { return @{ ok = $false; said = "The key was not saved: $($_.Exception.Message)" } }
        return @{ ok = $true; said = 'Saved for your Windows account.' }
    }
    if (-not (Test-ClipIsMac) -and -not (Test-ClipKeychainTestMode)) { return @{ ok = $false; said = 'Not available on this machine: a store for the key.' } }
    $sec = Get-ClipKeychainTool; if (-not $sec) { return @{ ok = $false; said = 'Not available on this machine: the Keychain (no "security").' } }
    if (-not (Test-ClipKeyText $Key)) { return @{ ok = $false; said = 'The key was not saved: it has a character no key has (a key is letters, digits and . _ ~ + / = - only).' } }
    [void](Invoke-ClipKeychain $sec @('-i') "add-generic-password -U -s ClipStudio -a $Name -l `"Clip Studio $Name`" -w `"$Key`"`n")
    if ((Invoke-ClipKeychain $sec @('find-generic-password', '-s', 'ClipStudio', '-a', $Name)).Code -ne 0) { return @{ ok = $false; said = 'The key was not saved in the Keychain: it is not there afterwards. Is the login keychain unlocked?' } }
    if (-not (Test-ClipKeychainTestMode)) { [Environment]::SetEnvironmentVariable($Name, $Key, 'Process') }
    return @{ ok = $true; said = 'Saved in your Keychain.' }
}
function Remove-AiKey([Parameter(Mandatory = $true)][string]$Name) {
    if (-not (Test-ClipKeyName $Name)) { return @{ ok = $false; said = "Not a key name: $Name" } }
    if (Test-ClipKeyEnvWay) {
        if (Test-ClipKeyStoreRealForbidden) { return @{ ok = $false; said = 'Not removed: a test may not change the real Windows user settings (no key store stand-in).' } }
        try { Remove-ClipUserKey $Name; [Environment]::SetEnvironmentVariable($Name, [NullString]::Value, 'Process') }
        catch { return @{ ok = $false; said = "The key was not removed: $($_.Exception.Message)" } }
        return @{ ok = $true; said = 'Removed.' }
    }
    if (-not (Test-ClipIsMac) -and -not (Test-ClipKeychainTestMode)) { return @{ ok = $false; said = 'Not available on this machine: a store for the key.' } }
    $sec = Get-ClipKeychainTool; if (-not $sec) { return @{ ok = $false; said = 'Not available on this machine: the Keychain (no "security").' } }
    $r = Invoke-ClipKeychain $sec @('delete-generic-password', '-s', 'ClipStudio', '-a', $Name)
    if (-not (Test-ClipKeychainTestMode)) { [Environment]::SetEnvironmentVariable($Name, [NullString]::Value, 'Process') }
    if ($r.Code -eq 44) { return @{ ok = $true; said = 'No key was saved.' } }      # security: "The specified item could not be found in the keychain."
    if ($r.Code -ne 0) { return @{ ok = $false; said = "The key was not removed from the Keychain (security answered $($r.Code))." } }
    return @{ ok = $true; said = 'Removed.' }
}
function Test-AiKeyThere([Parameter(Mandatory = $true)][string]$Name, [switch]$OrMachine) {
    if (-not (Test-ClipKeyName $Name)) { return $false }
    if (Test-ClipKeyEnvWay) {
        if (Get-ClipUserKey $Name) { return $true }
        return ($OrMachine -and -not (Test-ClipKeyStoreRealForbidden) -and [bool]([Environment]::GetEnvironmentVariable($Name, 'Machine')))      # the machine's too, never under a test (M20)
    }
    $sec = Get-ClipKeychainTool; if (-not $sec) { return $false }
    return ((Invoke-ClipKeychain $sec @('find-generic-password', '-s', 'ClipStudio', '-a', $Name)).Code -eq 0)
}
function Get-AiKey([Parameter(Mandatory = $true)][string]$Name) {
    if (-not (Test-ClipKeyName $Name)) { return $null }
    # JOIN 3: under a test with no stand-in (the guard above) the key is read from this process only, never from the real user or machine settings, so a
    # test can never hand the owner's real key to an AI call. Test-AiKeyThere does not read them either then (Get-ClipUserKey, M20).
    if ((Test-ClipKeyEnvWay) -and (Test-ClipKeyStoreRealForbidden)) { $k = [Environment]::GetEnvironmentVariable($Name, 'Process'); if ($k) { return $k.Trim() }; return $null }
    if (Test-ClipKeyEnvWay) { foreach ($scope in 'Process', 'User', 'Machine') { $k = $(if ($scope -eq 'User') { Get-ClipUserKey $Name } else { [Environment]::GetEnvironmentVariable($Name, $scope) }); if ($k) { return $k.Trim() } }; return $null }
    if (-not (Test-ClipKeychainTestMode)) { $k = [Environment]::GetEnvironmentVariable($Name, 'Process'); if ($k) { return $k.Trim() } }
    $sec = Get-ClipKeychainTool; if (-not $sec) { return $null }
    $r = Invoke-ClipKeychain $sec @('find-generic-password', '-s', 'ClipStudio', '-a', $Name, '-w')
    if ($r.Code -ne 0) { return $null }
    $k = ([string]$r.Out).Trim(); if ($k) { return $k }
    return $null
}

# ----- a typeface file the clip maker names -----
# Get-ClipFontFile -Name arialbd|impact|seguisb [-Fallback] -> full path or $null
# Windows: <WINDIR>\Fonts\<name>.ttf when it is there (Make-FreeCut's own lookup). A Mac: the same face by its Mac file
# name in Get-ClipFontDirs (Arial Bold.ttf and Impact.ttf are in /System/Library/Fonts/Supplemental). Segoe UI is a
# Windows face and is not on a Mac: $null, or with -Fallback the nearest face that is there (Arial Bold), and
# Get-ClipFontFileSaid says so in a sentence.
$script:ClipFontFaces = [ordered]@{
    arialbd = @{ Shown = 'Arial Bold'; Mac = @('Arial Bold.ttf'); Instead = '' }
    impact  = @{ Shown = 'Impact'; Mac = @('Impact.ttf'); Instead = '' }
    seguisb = @{ Shown = 'Segoe UI Semibold'; Mac = @(); Instead = 'arialbd' }
}
function Find-ClipFontFileOnly([string]$Name) {
    if (Test-ClipIsWindows) { $p = Join-Path $env:WINDIR "Fonts\$Name.ttf"; if (Test-Path $p) { return $p }; return $null }
    $face = $script:ClipFontFaces[$Name]; $files = @("$Name.ttf"); if ($face) { $files = @($face.Mac) + $files }
    foreach ($d in @(Get-ClipFontDirs)) { foreach ($f in $files) { if (-not $f) { continue }; $p = Join-Path $d $f; if ([IO.File]::Exists($p)) { return $p } } }
    return $null
}
function Get-ClipFontFile([Parameter(Mandatory = $true)][ValidateSet('arialbd', 'impact', 'seguisb')][string]$Name, [switch]$Fallback) {
    $p = Find-ClipFontFileOnly $Name; if ($p) { return $p }
    if ($Fallback) { $alt = [string]$script:ClipFontFaces[$Name].Instead; if ($alt) { return (Find-ClipFontFileOnly $alt) } }
    return $null
}
function Get-ClipFontFileSaid([Parameter(Mandatory = $true)][ValidateSet('arialbd', 'impact', 'seguisb')][string]$Name) {
    if (Find-ClipFontFileOnly $Name) { return '' }
    $face = $script:ClipFontFaces[$Name]; $alt = [string]$face.Instead
    if ($alt -and (Find-ClipFontFileOnly $alt)) { return "Not available on this machine: the typeface $($face.Shown) ($($script:ClipFontFaces[$alt].Shown) is used instead)." }
    return "Not available on this machine: the typeface $($face.Shown)."
}

# ----- Python, for the Resolve helpers -----
# Find-ClipPython -> full path or $null. CLIPSTUDIO_PYTHON first when that file is there. Windows: the first python.exe
# on the PATH unless it is the Store's stand-in under WindowsApps (Resolve-Build's Get-ClipBuildPython, which asks
# Resolve's own Python before this). A Mac: python3 on the PATH, then /opt/homebrew/bin, /usr/local/bin, /usr/bin.
# /usr/bin/python3 on a Mac is only real when Apple's command-line tools are there (otherwise running it asks to
# install them in a window), so it counts only when xcode-select -p answers.
function Test-ClipMacPythonReal([string]$Path) {
    if ($Path -ne '/usr/bin/python3') { return $true }
    $xs = Get-ClipMacTool 'xcode-select'; if (-not $xs) { return $false }
    $null = & $xs -p 2>&1; return ($LASTEXITCODE -eq 0)
}
function Find-ClipPython {
    if ($env:CLIPSTUDIO_PYTHON -and (Test-Path -LiteralPath $env:CLIPSTUDIO_PYTHON)) { return [string]$env:CLIPSTUDIO_PYTHON }
    if (Test-ClipIsWindows) {
        try { $c = Get-Command (Get-ClipToolName 'python') -ErrorAction SilentlyContinue | Select-Object -First 1; if ($c -and $c.Source -notmatch '\\WindowsApps\\') { return [string]$c.Source } } catch { }
        return $null
    }
    $c = Get-Command python3 -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c -and (Test-ClipMacPythonReal ([string]$c.Source))) { return [string]$c.Source }
    foreach ($p in '/opt/homebrew/bin/python3', '/usr/local/bin/python3', '/usr/bin/python3') { if ([IO.File]::Exists($p) -and (Test-ClipMacPythonReal $p)) { return $p } }
    return $null
}

# ----- what this machine can do, for the pages -----
# Get-ClipCapabilities -> [ordered]@{ Windows; Mac; Camera; Streamlabs; CapCut; Resolve; Browser; Bin; Keychain; ShowFile;
# KeyStore }, each a bool. A route hides a control whose answer is false (never fakes it). On Windows every answer is
# what the routes test today: camera recording and the Streamlabs scene are Windows-only (Test-ClipIsWindows), so is
# the CapCut kit (installed or not is said by Send-ClipToCapCut itself), Resolve's link, the bin and showing a file.
# Off Windows: Camera and Streamlabs false (owner decision for a Mac), CapCut only when Get-CapCutDraftsDir (Common.ps1,
# when it has one) finds CapCut's folder, Resolve only when Get-ResolveInfo (Resolve-Timeline.ps1, when loaded) says it
# is installed, Bin / ShowFile on a Mac, Keychain when /usr/bin/security is there. KeyStore: a key can be saved here.
function Get-ClipCapabilities {
    $win = [bool](Test-ClipIsWindows); $mac = [bool](Test-ClipIsMac)
    $capcut = $win
    if (-not $win -and (Get-Command Get-CapCutDraftsDir -ErrorAction SilentlyContinue)) { try { $capcut = [bool](Get-CapCutDraftsDir) } catch { $capcut = $false } }
    $resolve = $win
    if (-not $win -and (Get-Command Get-ResolveInfo -ErrorAction SilentlyContinue)) { try { $resolve = [bool](Get-ResolveInfo).Installed } catch { $resolve = $false } }
    $keychain = ($mac -and [bool](Get-ClipMacTool 'security'))
    return [ordered]@{
        Windows = $win; Mac = $mac; Camera = $win; Streamlabs = $win; CapCut = $capcut; Resolve = $resolve
        Browser = [bool](Get-ClipBrowserExe); Bin = ($win -or $mac); Keychain = $keychain; ShowFile = ($win -or ($mac -and [bool](Get-ClipMacTool 'open')))
        KeyStore = ($win -or $keychain)
    }
}
