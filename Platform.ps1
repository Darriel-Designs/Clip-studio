# What this machine is: the few answers that differ between Windows and a Mac, or between Windows PowerShell 5.1 and
# PowerShell 7, asked in ONE place so the rest of the app never types them by hand. Loaded by Common.ps1 (and by the few
# scripts that run on their own without it). Plain functions, no window, nothing leaves the PC. On Windows PowerShell 5.1
# every answer is exactly what the app used before this file existed. ASCII-only source.

# Windows or a Mac. Windows PowerShell 5.1 only runs on Windows; PowerShell 7 says which with $IsWindows / $IsMacOS.
function Test-ClipIsWindows { if ($PSVersionTable.PSEdition -ne 'Core') { return $true }; return [bool]$IsWindows }
function Test-ClipIsMac { if ($PSVersionTable.PSEdition -ne 'Core') { return $false }; return [bool]$IsMacOS }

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
