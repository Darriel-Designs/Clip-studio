# The web server's framework (the Mac build, 11-28): what every request goes through, and what a page's route file uses. Serve-ClipStudio.ps1 starts the listener and a
# small pool of worker runspaces; each worker dot-sources THIS file once (and the main thread does too, first), so every function below and every route a Routes\*.ps1 file
# registers exist in each worker. Nothing here is shared between workers but $ClipShared, a synchronized hashtable the server gives every runspace:
#   Token, Port, AllowedHosts, AllowedOrigins, TestHooks, Root, Forms (the anti-forgery tokens handed out with the page), Jobs (the long jobs), Lock, LogFile, SettingsFile,
#   SeenFile, Seams (the test seams, -TestHooks only: Get-ClipSeam), Stop (true asks the server to end), HostExe (the PowerShell the server runs under; jobs run under it too),
#   Lan (started with -Lan: other devices may reach it) and RemoteCode (their pass code; '' without -Lan). Remote-View.ps1 marks each request LOCAL or REMOTE and holds a
#   REMOTE one to a live session of the pass code and to its allow-list (fail closed); a handler finds the mark in $R.Remote.
#     Register-ClipUpload -Page brand -Name logo -Types png, jpg -Folder 'uploads/logo' -Handler { param($R, $Stored) Out-ClipDone "stored $($Stored.Name)" }
# A route file (Routes\<page>.ps1) does only this:
#     Register-ClipRoute -Method GET  -Page brand -Path '/api/brand'      -Handler { param($R) Out-ClipJson (Get-Brand) }
#     Register-ClipRoute -Method POST -Page brand -Path '/api/brand/save' -Handler { param($R) Save-Brand $R.Body.brand; Out-ClipDone 'saved the brand' }
#     Register-ClipJob   -Page home  -Name process -Start { param($Body) Start-ClipJobChild 'After-Stream.ps1' @('-Path', $full, '-Do', $what) }
# and the engine files it needs it dot-sources at its own top. Every POST is guarded here, once, before any handler runs (see Test-ClipWriteGuard).
# It runs under Windows PowerShell 5.1 and PowerShell 7 and makes no Windows-only call of its own. ASCII-only source.

if (-not $ClipShared) { throw 'Serve-Core.ps1 is loaded by Serve-ClipStudio.ps1, which sets $ClipShared first' }
if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath() }      # the engine's caches name $env:TEMP, which a Mac does not set
$script:CoreRoot = $PSScriptRoot
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Clip-Record.ps1')
. (Join-Path $PSScriptRoot 'Preview-Model.ps1')
. (Join-Path $PSScriptRoot 'Theme.ps1')
. (Join-Path $PSScriptRoot 'Skin-Picker.ps1')
. (Join-Path $PSScriptRoot 'Remote-View.ps1')
if ($ClipShared.SettingsFile) { $script:SettingsFile = $ClipShared.SettingsFile }      # tests point the engine at a copy; normal use leaves the app's own settings.json
if ($ClipShared.SeenFile) { $script:SeenFile = $ClipShared.SeenFile }

$script:WebRoot = Join-Path $PSScriptRoot 'Web'
$script:FontRoot = Join-Path $PSScriptRoot 'Fonts'
$script:Win = [bool](Test-ClipIsWindows)      # Platform.ps1's answer (one place in the engine says which machine this is)
$script:PathCmp = $(if ($script:Win) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal })
$script:ChunkMax = 4MB          # the most one ranged answer carries; an open range is answered in parts so one video never holds a worker long
$script:BodyMax = 65536         # the largest POST body any action takes unless its route says less
$script:UploadMax = 16MB        # the largest file an upload action (Register-ClipUpload) takes unless its route says less
$script:ClipGets = @{}; $script:ClipPosts = @{}; $script:ClipJobKinds = @{}

# ---------- test seams: one place (Serve-ClipStudio.ps1 -Seam Name=Value, accepted only with -TestHooks) ----------
# A route never reads an environment variable of its own to be tested: it asks Get-ClipSeam for the file or folder a test points it at, and uses the app's own when the
# answer is ''. The names (the allow-list is in Serve-ClipStudio.ps1): FeedbackDir, BrandFile, SeatsFile, SocialsFile, PostQueueFile, PostDraftsFile, PostedLogFile,
# SoundsDir, UploadDir, ChatDir, ResolveStub, FinishDir (Resolve-Finish.ps1's Finish folder), and StandIn (Script.ps1=Tests/Stand-In.ps1: Start-ClipJobChild runs the stand-in in that script's place, with the same arguments).
# The engine's own seams (CLIP_BRAND_FILE, CLIP_SEATS_FILE, CLIP_SOCIALS_FILE) are set by the server from BrandFile, SeatsFile and SocialsFile, before the engine loads.
function Get-ClipSeam([string]$Name) {
    if (-not $ClipShared.TestHooks -or -not $ClipShared.Seams) { return '' }
    $v = $ClipShared.Seams[$Name]; if ($v) { return [string]$v }; return ''
}
function Get-ClipStandIn([string]$Script) { return (Get-ClipSeam ('StandIn:' + ($Script -replace '\\', '/').ToLower())) }

# The one line the server prints when it starts if a tool every clip, still and length needs is not on this machine: '' when ffmpeg and ffprobe are both there. It asks the
# engine's own lookup (Common.ps1 Get-ClipFfmpeg; ffprobe is looked for BESIDE it, as Common.ps1 does at every use), and says where that lookup looks, so nobody has to guess.
# M32: when ffmpeg and ffprobe are both there but no ffmpeg found can draw text (Common.ps1 Get-FullFfmpeg is $null), the line says that instead. Only one line ever
# shows: a missing ffmpeg or ffprobe wins, and the no-text line is not added to it. The page shows the first sentence and the whole line as its tip (Web\app.js).
function Get-ClipToolsMissingLine {
    $ff = Get-ClipFfmpeg
    $name = Get-ClipToolName 'ffprobe'
    if ($ff) {
        $dir = Split-Path $ff
        if (Test-Path -LiteralPath (Join-Path $dir $name)) {
            if (Get-FullFfmpeg) { return '' }
            return 'No headline or captions on this computer yet. The video tool (ffmpeg) found here cannot draw text. Check setup says what to do.'
        }
        return "Missing tool: $name was not found. ffmpeg is at $ff, and $name is looked for beside it, so lengths and sound waves cannot be read. Put $name in $dir and start again."
    }
    $where = @("the app's own tools folder ($(Join-Path $script:ToolsDir 'ffmpeg'))")
    if (Test-ClipIsWindows) { $where += "Streamlabs OBS's own copy" }
    $where += 'the PATH'
    if (-not (Test-ClipIsWindows)) { $where += '/opt/homebrew/bin'; $where += '/usr/local/bin' }
    return "Missing tool: $(Get-ClipToolName 'ffmpeg') and $name were not found on this machine, so no still, length or clip can be made. It looked in $($where -join ', '). Put both in one of those folders (together) and start again."
}
# The same line for the pages (M22, the fresh review's finding 6): Serve-ClipStudio.ps1 works it out once at the start into $ClipShared.ToolsMissing and /api/shell sends it
# as Missing ('' when nothing is missing). A worker that has none (a probe) works it out here.
function Get-ClipToolsMissingSaid {
    if ($ClipShared -and $ClipShared.ContainsKey('ToolsMissing')) { return [string]$ClipShared.ToolsMissing }
    try { return [string](Get-ClipToolsMissingLine) } catch { Add-SilentError $_; return '' }
}
# The code's version (M22, the fresh review's finding 7b): VERSION's text (every space taken out) and, when this folder is a git checkout, " (<the first 7 of HEAD's
# commit>)", e.g. "2026.11.21.6 (cbaacd2)". The commit is READ from the .git files (HEAD, the branch's ref file or packed-refs; a worktree's "gitdir:" file and its
# commondir), never asked of git: on a Mac without the Command Line Tools /usr/bin/git opens an install dialog. Start-ClipStudioWeb.command code_version reads the same
# files the same way, so a start can tell an engine left from older code. Serve-ClipStudio.ps1 reads it once, at the start.
function Get-ClipCodeVersion([string]$Root = $script:CoreRoot) {
    $v = ''; try { $vf = Join-Path $Root 'VERSION'; if ([IO.File]::Exists($vf)) { $v = ([IO.File]::ReadAllText($vf)) -replace '\s', '' } } catch { Add-SilentError $_ }
    $sha = ''
    try {
        $g = Join-Path $Root '.git'
        if ([IO.File]::Exists($g)) { $m = [regex]::Match([IO.File]::ReadAllText($g), '(?m)^gitdir: (.+?)\s*$'); $g = $(if ($m.Success) { $p = $m.Groups[1].Value; if ([IO.Path]::IsPathRooted($p)) { $p } else { Join-Path $Root $p } } else { '' }) }
        if ($g -and [IO.File]::Exists((Join-Path $g 'HEAD'))) {
            $head = ([IO.File]::ReadAllText((Join-Path $g 'HEAD'))).Trim()
            $common = $g; $cf = Join-Path $g 'commondir'
            if ([IO.File]::Exists($cf)) { $c = ([IO.File]::ReadAllText($cf)).Trim(); $common = $(if ([IO.Path]::IsPathRooted($c)) { $c } else { Join-Path $g $c }) }
            if ($head.StartsWith('ref: ')) {
                $ref = $head.Substring(5).Trim()
                foreach ($d in $g, $common) { $rf = Join-Path $d $ref; if (-not $sha -and [IO.File]::Exists($rf)) { $sha = ([IO.File]::ReadAllText($rf)).Trim() } }
                $pr = Join-Path $common 'packed-refs'
                if (-not $sha -and [IO.File]::Exists($pr)) { foreach ($l in [IO.File]::ReadAllLines($pr)) { $parts = $l.Split(' '); if ($parts.Count -eq 2 -and $parts[1] -ceq $ref) { $sha = $parts[0]; break } } }
            } else { $sha = $head }
        }
    } catch { Add-SilentError $_; $sha = '' }
    if ($sha.Length -ge 7 -and $sha.Substring(0, 7) -cmatch '^[0-9a-f]{7}$') { $v = "$v ($($sha.Substring(0, 7)))" }
    return $v
}
# A still or thumbnail that cannot be made because ffmpeg is missing is answered with a small plain dark picture (16 x 9, the page's own dark #0C0C0C, a PNG held here),
# so a page shows a dark tile and never the browser's broken-picture icon. It carries X-Clip-Still: no-ffmpeg, and the server's own Cache-Control: no-store (Set-SafeHeaders),
# so once ffmpeg is there the real picture is asked again. A still that is missing for any other reason keeps its plain 404.
$script:ClipNoToolStillPng = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAABAAAAAJCAIAAAC0SDtlAAAAEUlEQVR42mPgIREwjGoYFBoAc9gUQWBGa44AAAAASUVORK5CYII=')
function Test-ClipNoFfmpeg { try { return (-not (Get-ClipFfmpeg)) } catch { Add-SilentError $_; return $false } }
function Out-ClipNoToolStill { return @{ ClipReply = 'blank'; Status = 200 } }
# $Text: the answer when ffmpeg IS there (the route's own 404 words).
function Out-ClipStillMissing([string]$Text) { if (Test-ClipNoFfmpeg) { return (Out-ClipNoToolStill) }; return (Out-ClipError 404 $Text) }
function Send-ClipNoToolStill($req, $res) {
    $b = $script:ClipNoToolStillPng
    $res.StatusCode = 200; $res.ContentType = 'image/png'; $res.Headers['X-Clip-Still'] = 'no-ffmpeg'; $res.ContentLength64 = $b.Length
    if ($req.HttpMethod -ne 'HEAD') { $res.OutputStream.Write($b, 0, $b.Length) }
}

# ---------- registering ----------
# A page's GET and POST handlers. The path is /api/<page> or /api/<page>/<name> (lower case, letters, digits and dashes): a builder's page owns its own corner of the address
# space, and two route files that ask for the same path stop the server at its start (never one quietly replacing the other). A POST path is an ACTION: the allow-list of
# everything that can change anything is exactly the set of POST paths the route files register. There is no generic "run this".
function Register-ClipRoute {
    param([Parameter(Mandatory)][ValidateSet('GET', 'POST')][string]$Method, [Parameter(Mandatory)][string]$Page, [Parameter(Mandatory)][string]$Path,
          [Parameter(Mandatory)][scriptblock]$Handler, [int]$MaxBody = 0)
    if ($Page -cnotmatch '^[a-z][a-z0-9-]{0,30}$') { throw "Register-ClipRoute: '$Page' is not a page name (lower case letters, digits, dashes)" }
    $pat = '^/api/' + [regex]::Escape($Page) + $(if ($Method -eq 'POST') { '/[a-z0-9][a-z0-9-]{0,40}(/[a-z0-9][a-z0-9-]{0,40})?$' } else { '(/[a-z0-9][a-z0-9-]{0,40}){0,3}$' })
    if ($Path -cnotmatch $pat) { throw "Register-ClipRoute: $Method $Path is not under /api/$Page/ (a POST names one action: /api/$Page/<action>)" }
    $table = $(if ($Method -eq 'POST') { $script:ClipPosts } else { $script:ClipGets })
    if ($table.ContainsKey($Path)) { throw "Register-ClipRoute: $Method $Path is registered twice (by $($table[$Path].Page) and $Page)" }
    $table[$Path] = @{ Page = $Page; Handler = $Handler; MaxBody = $(if ($MaxBody -gt 0) { [Math]::Min($MaxBody, $script:BodyMax) } else { $script:BodyMax }) }
}
# A long job: POST /api/<page>/<name> starts it (guarded like every POST) and answers { JobId }; GET /api/jobs/status?id= watches it; POST /api/jobs/cancel stops it.
#   -Start    { param($Body) ... }  starts ONE child process and returns it: Start-ClipJobChild's answer, or @{ Process = <Diagnostics.Process>; ResultFile = <path>; Note = <text> }.
#             It may also return Out-ClipError (a refusal: 400, 404, 409) and start nothing.
#   -Key      { param($Body) <text> } two jobs of this kind with the same key never run at once (one recording processed once): the second start is refused, 409.
#   -Progress { param($Job) <text> } a line for the status poll (read a progress file the job writes). Optional.
#   -Cancel   { param($Job) }        how to stop it the engine's own way. Optional: without it the process and (under PowerShell 7) its children are ended.
#   -OnEnd    { param($Job, $Result) } runs ONCE when the job has ended (done, failed or cancelled), on whichever request first sees it end (a status poll, /api/jobs, or the
#             shell's /api/shell, which the page polls every 15 s even when the page that started the job is no longer shown). $Result is the result file's JSON or $null.
#             Return a short line (it is logged). For what the server must do after a job, not the page: the Library's chat note, for example.
#   -Background  (M22) a job the pages start BY THEMSELVES on a visit (a still, a preview, a draft), never on his press: GET /api/jobs marks it Background, the quit asks
#             nothing about it (Start-ClipStudioWeb.command and the Mac host count only the others) and it is stopped quietly with the engine.
#   -Before   { param($Body) }       (M27) runs on every start BEFORE the server's lock is taken (and before the -Key check, which stays under the lock): for slow work
#             that must not hold every other request up, such as stopping the job this one replaces. What it returns is ignored. Optional: without it nothing runs.
function Register-ClipJob {
    param([Parameter(Mandatory)][string]$Page, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Start,
          [scriptblock]$Key, [scriptblock]$Progress, [scriptblock]$Cancel, [scriptblock]$OnEnd, [switch]$Background, [scriptblock]$Before)
    $kind = "$Page.$Name"
    if ($script:ClipJobKinds.ContainsKey($kind)) { throw "Register-ClipJob: $kind is registered twice" }
    $script:ClipJobKinds[$kind] = @{ Page = $Page; Name = $Name; Start = $Start; Key = $Key; Progress = $Progress; Cancel = $Cancel; OnEnd = $OnEnd; Background = [bool]$Background; Before = $Before }
    $k = $kind
    Register-ClipRoute -Method POST -Page $Page -Path "/api/$Page/$Name" -Handler ([scriptblock]::Create("param(`$R) Start-ClipJob '$k' `$R.Body"))
}
# A guarded file upload (a logo, a sound): POST /api/<page>/<name> with the file's bytes as the body (Content-Type application/octet-stream, its length stated) and
# its name in the X-Clip-Name header (URL-encoded; used only for a readable stored name). Every write guard applies, the same as a JSON action, and then:
#   -MaxBytes  the cap (at most 16 MB): a longer body is refused (413) before a byte is read
#   -Types     the allow-list, by what the bytes ARE (Get-ClipFileKind reads the first bytes), never by the name: png jpg gif webp bmp wav mp3 m4a ogg flac
#   -Folder    where it is stored: a folder under the app's own folder ('uploads/logo', 'tools/sounds'); nothing else can be named. -Seam names the test seam that moves
#              it (SoundsDir, UploadDir) under -TestHooks only. The file is written to a temporary name in that folder and then renamed, never over an existing file.
#   -Handler   { param($R, $Stored) ... }  $Stored = @{ Full; Name; Kind; Bytes }: what to do with it (Out-ClipDone '<what changed>' $data). If the handler refuses
#              (returns Out-ClipError), the stored file is removed again.
function Register-ClipUpload {
    param([Parameter(Mandatory)][string]$Page, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$Types, [Parameter(Mandatory)][string]$Folder,
          [Parameter(Mandatory)][scriptblock]$Handler, [long]$MaxBytes = 4MB, [string]$Seam = '')
    foreach ($t in $Types) { if ($t -notin $script:ClipFileKinds.Keys) { throw "Register-ClipUpload: '$t' is not a kind Get-ClipFileKind knows ($(@($script:ClipFileKinds.Keys) -join ', '))" } }
    if ($Folder -match '(^|[\\/])\.\.([\\/]|$)' -or $Folder -match '^[\\/]' -or $Folder.Contains(':')) { throw "Register-ClipUpload: the folder '$Folder' must be a folder under the app's own folder" }
    $path = "/api/$Page/$Name"
    Register-ClipRoute -Method POST -Page $Page -Path $path -Handler $Handler -MaxBody 1
    $r = $script:ClipPosts[$path]
    $r.Upload = $true; $r.MaxBody = [Math]::Min([Math]::Max(1, $MaxBytes), $script:UploadMax); $r.Types = @($Types); $r.Folder = $Folder; $r.Seam = $Seam
}
# What a file IS, from its first bytes (never its name): 'png' | 'jpg' | 'gif' | 'webp' | 'bmp' | 'wav' | 'mp3' | 'm4a' | 'ogg' | 'flac', or '' (none of these).
$script:ClipFileKinds = [ordered]@{ png = '.png'; jpg = '.jpg'; gif = '.gif'; webp = '.webp'; bmp = '.bmp'; wav = '.wav'; mp3 = '.mp3'; m4a = '.m4a'; ogg = '.ogg'; flac = '.flac' }
function Get-ClipFileKind([byte[]]$B) {
    if (-not $B -or $B.Length -lt 12) { return '' }
    $a = [Text.Encoding]::ASCII
    if ($B[0] -eq 0x89 -and $a.GetString($B, 1, 3) -eq 'PNG' -and $B[4] -eq 0x0D -and $B[5] -eq 0x0A) { return 'png' }
    if ($B[0] -eq 0xFF -and $B[1] -eq 0xD8 -and $B[2] -eq 0xFF) { return 'jpg' }
    if ($a.GetString($B, 0, 6) -in 'GIF87a', 'GIF89a') { return 'gif' }
    if ($a.GetString($B, 0, 4) -eq 'RIFF' -and $a.GetString($B, 8, 4) -eq 'WEBP') { return 'webp' }
    if ($a.GetString($B, 0, 4) -eq 'RIFF' -and $a.GetString($B, 8, 4) -eq 'WAVE') { return 'wav' }
    if ($B[0] -eq 0x42 -and $B[1] -eq 0x4D -and $B.Length -ge 26 -and [BitConverter]::ToUInt32($B, 2) -eq [uint32]$B.Length) { return 'bmp' }      # BM and the file's own length
    if ($a.GetString($B, 0, 3) -eq 'ID3' -or ($B[0] -eq 0xFF -and ($B[1] -band 0xE0) -eq 0xE0 -and ($B[1] -band 0x06) -ne 0)) { return 'mp3' }
    if ($a.GetString($B, 4, 4) -eq 'ftyp' -and $a.GetString($B, 8, 3) -in 'M4A', 'M4B', 'mp4', 'iso', 'isom') { return 'm4a' }
    if ($a.GetString($B, 0, 4) -eq 'OggS') { return 'ogg' }
    if ($a.GetString($B, 0, 4) -eq 'fLaC') { return 'flac' }
    return ''
}
# The engine's own folder variable for a route's seam (engine list item 14): the sounds upload stores where every reader of the sounds looks, CLIP_SOUNDS_DIR when it is set
# (Editor-Model.ps1 Get-EditorSoundsDir, Jobs.ps1), and the app's tools/sounds when it is not. It is the user's own named folder, so it is not held to "under the app's folder".
$script:ClipUploadEnv = @{ SoundsDir = 'CLIP_SOUNDS_DIR' }
# The folder an upload action stores into: the seam's (tests only), else the engine's own folder variable for it (above), else the app's own folder joined with -Folder,
# made if missing; the last must lie under the app's folder.
function Get-ClipUploadDir($Route) {
    $seam = $(if ($Route.Seam) { Get-ClipSeam $Route.Seam } else { '' }); if (-not $seam) { $seam = Get-ClipSeam 'UploadDir'; if ($seam) { $seam = Join-Path $seam ($Route.Folder -replace '[\\/]', '-') } }
    if (-not $seam -and $Route.Seam -and $script:ClipUploadEnv.ContainsKey([string]$Route.Seam)) { $seam = [string][Environment]::GetEnvironmentVariable($script:ClipUploadEnv[[string]$Route.Seam]) }
    if ($seam) { $dir = [IO.Path]::GetFullPath($seam) }
    else {
        $rootFull = [IO.Path]::GetFullPath($script:CoreRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $p = $rootFull; foreach ($seg in ($Route.Folder -split '[\\/]')) { if ($seg) { $p = Join-Path $p $seg } }
        $dir = [IO.Path]::GetFullPath($p); if (-not $dir.StartsWith($rootFull, $script:PathCmp)) { throw "the upload folder $($Route.Folder) is not under the app's folder" }
    }
    if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    return $dir
}
# A stored name from the name the browser sent: its base only, letters, digits, space, dash, underscore, dot and comma (60 at most), and the extension of what the
# bytes are. A name already there gets " (2)", " (3)" ... : nothing is ever written over.
function Get-ClipUploadName([string]$Dir, [string]$Sent, [string]$Ext) {
    $base = [IO.Path]::GetFileNameWithoutExtension(@($Sent.Split([char[]]'\/'))[-1])
    $base = ($base -replace '[^A-Za-z0-9 ._,-]', '').Trim(' ', '.'); if ($base.Length -gt 60) { $base = $base.Substring(0, 60).Trim(' ', '.') }; if (-not $base) { $base = 'upload' }
    $n = $base + $Ext; $i = 2
    while ([IO.File]::Exists((Join-Path $Dir $n))) { $n = "$base ($i)$Ext"; $i++ }
    return $n
}

# ---------- answers a handler returns ----------
function Out-ClipJson($Data, [int]$Status = 200) { return @{ ClipReply = 'json'; Status = $Status; Data = $Data } }
function Out-ClipError([int]$Status, [string]$Text) { return @{ ClipReply = 'text'; Status = $Status; Text = $Text } }
function Out-ClipFile([string]$Path) { return @{ ClipReply = 'file'; Status = 200; Path = $Path } }
# A POST that did what it was asked: $Changed says in plain words what changed (it is written to the app's log); $Data goes back to the page.
function Out-ClipDone([string]$Changed, $Data = $null) { return @{ ClipReply = 'done'; Status = 200; Changed = $Changed; Data = $Data } }
function Get-ClipQuery($R, [string]$Name) { $q = $R.Request.QueryString; if ($q) { return [string]$q[$Name] }; return $null }

# ---------- the app's own log, and one lock for read-change-write ----------
# The same file and line shape Clip-Home.ps1's Write-Log uses (ClipHotkeys.log, "date  [home] text"), with [web] as the part's name.
function Write-ClipLog([string]$Text) {
    $line = '{0}  [web] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), ($Text -replace '[\r\n]+', ' ')
    [Threading.Monitor]::Enter($ClipShared.Lock)
    try { [IO.File]::AppendAllText($ClipShared.LogFile, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) } catch { Add-SilentError $_ } finally { [Threading.Monitor]::Exit($ClipShared.Lock) }
}
# Runs a script block holding the server's one lock: two workers that read settings.json, change a key and write it back never lose each other's change.
function Use-ClipLock([scriptblock]$Do) { [Threading.Monitor]::Enter($ClipShared.Lock); try { return (& $Do) } finally { [Threading.Monitor]::Exit($ClipShared.Lock) } }
# One key of settings.json, the way Skin-Picker.ps1's Save-MenuFold writes 'menu': every other key kept as it is, through Save-ClipSettings.
function Set-ClipSettingKey([string]$Key, $Value) {
    Use-ClipLock {
        $o = [ordered]@{}
        $j = $null; try { if (Test-Path $script:SettingsFile) { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } } catch { Add-SilentError $_ }
        if ($j) { foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } } else { foreach ($p in (Get-ClipSettings).PSObject.Properties) { $o[$p.Name] = $p.Value } }
        $o[$Key] = $Value
        Save-ClipSettings $o
    }
}

# ---------- tokens, paths ----------
function New-ClipToken { $b = New-Object byte[] 32; $r = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $r.GetBytes($b) } finally { $r.Dispose() }; return (($b | ForEach-Object { $_.ToString('x2') }) -join '') }
function Test-SameText([string]$a, [string]$b) {      # the same length and the same characters, compared in time that does not depend on where they differ
    if ([string]::IsNullOrEmpty($a) -or [string]::IsNullOrEmpty($b) -or $a.Length -ne $b.Length) { return $false }
    $d = 0; for ($i = 0; $i -lt $a.Length; $i++) { $d = $d -bor ([int]$a[$i] -bxor [int]$b[$i]) }
    return ($d -eq 0)
}
# A relative path from a request, made safe: no empty, no "..", no drive or stream colon, no backslash, no leading slash, no NUL. Then the full path must still lie under the root.
function Resolve-InsideRoot([string]$RootDir, [string]$Rel) {
    if (-not $Rel -or -not $RootDir) { return $null }
    if ($Rel.IndexOf([char]0) -ge 0 -or $Rel.Contains(':') -or $Rel.Contains('\') -or $Rel.StartsWith('/')) { return $null }
    foreach ($seg in $Rel.Split('/')) { if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return $null } }
    $rootFull = [IO.Path]::GetFullPath($RootDir).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $p = $rootFull; foreach ($seg in $Rel.Split('/')) { $p = Join-Path $p $seg }
    $full = [IO.Path]::GetFullPath($p)
    if (-not $full.StartsWith($rootFull, $script:PathCmp)) { return $null }
    if (-not [IO.File]::Exists($full)) { return $null }
    return $full
}
# A finished clip named by its path under the recordings folder: only an .mp4 that Get-MadeClipFiles lists (the same files the pages show).
function Resolve-ClipFile([string]$Rel) {
    $full = Resolve-InsideRoot (Get-RecordingFolder) $Rel
    if (-not $full -or [IO.Path]::GetExtension($full).ToLower() -ne '.mp4') { return $null }
    foreach ($f in @(Get-MadeClipFiles)) { if ([string]::Equals($f.FullName, $full, $script:PathCmp)) { return $f } }
    return $null
}
function Get-RelPath([string]$Full) {
    $rootFull = [IO.Path]::GetFullPath((Get-RecordingFolder)).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $Full.StartsWith($rootFull, $script:PathCmp)) { return $null }
    return ($Full.Substring($rootFull.Length) -replace '\\', '/')
}
function Get-ContentType([string]$Path) {
    switch ([IO.Path]::GetExtension($Path).ToLower()) {
        '.html' { 'text/html; charset=utf-8' } '.css' { 'text/css; charset=utf-8' } '.js' { 'text/javascript; charset=utf-8' } '.ttf' { 'font/ttf' }
        '.mp4' { 'video/mp4' } '.jpg' { 'image/jpeg' } '.jpeg' { 'image/jpeg' } '.png' { 'image/png' } '.gif' { 'image/gif' } '.webp' { 'image/webp' } '.bmp' { 'image/bmp' }
        '.wav' { 'audio/wav' } '.mp3' { 'audio/mpeg' } '.m4a' { 'audio/mp4' } '.ogg' { 'audio/ogg' } '.flac' { 'audio/flac' }
        '.json' { 'application/json; charset=utf-8' } default { 'application/octet-stream' }
    }
}
# The pages that exist: a folder under Web\pages with a page.js. The demo page only with -TestHooks.
function Get-ClipPageNames {
    $d = Join-Path $script:WebRoot 'pages'
    return @(Get-ChildItem -LiteralPath $d -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -cmatch '^[a-z][a-z0-9-]{0,30}$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'page.js')) -and ($_.Name -ne 'demo' -or $ClipShared.TestHooks) } | ForEach-Object { $_.Name } | Sort-Object)
}

# ---------- long jobs ----------
# Quotes one argument the way a Windows command line is split (CommandLineToArgvW), which is also how .NET splits ProcessStartInfo.Arguments on macOS and Linux.
function ConvertTo-ClipArg([string]$a) {
    if ($a -eq '') { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    $sb = New-Object Text.StringBuilder; [void]$sb.Append('"'); $bs = 0
    foreach ($ch in $a.ToCharArray()) {
        if ($ch -eq [char]'\') { $bs++; continue }
        if ($ch -eq [char]'"') { [void]$sb.Append([char]'\', 2 * $bs + 1); [void]$sb.Append([char]'"'); $bs = 0; continue }
        if ($bs) { [void]$sb.Append([char]'\', $bs); $bs = 0 }; [void]$sb.Append($ch)
    }
    if ($bs) { [void]$sb.Append([char]'\', 2 * $bs) }
    [void]$sb.Append('"'); return $sb.ToString()
}
# Starts one of the app's own scripts as a child PowerShell with no window, the way Clip-Home.ps1's Run-Hidden does (-NoProfile -ExecutionPolicy Bypass -File <script> <args>),
# but through ProcessStartInfo (CreateNoWindow) instead of Run-Hidden's hidden window style, which only Windows has, and under the PowerShell the server itself runs under
# (Run-Hidden names Windows PowerShell by its file name). $Script is a path under the app's folder ('After-Stream.ps1', 'Splitter/ClipSplitter.ps1'); nothing outside it can be started.
# Under -TestHooks a stand-in named by the StandIn seam runs in the script's place, with the same arguments, and is told which script it stands in for in the
# CLIPSTUDIO_STANDIN_FOR environment variable. Every child is given CLIPSTUDIO_SETTINGS_FILE when the server was pointed at its own settings.json (-SettingsFile): the
# engine's Common.ps1 still fixes $script:SettingsFile to the app's folder, so honouring that variable is the engine's one-line part (the engine work list).
function Start-ClipJobChild([string]$Script, [string[]]$Arguments = @()) {
    $run = $Script; $sub = Get-ClipStandIn $Script; if ($sub) { $run = $sub }
    $full = Resolve-InsideRoot $script:CoreRoot $run
    if (-not $full -or [IO.Path]::GetExtension($full).ToLower() -ne '.ps1') { throw "Start-ClipJobChild: $run is not one of the app's scripts" }
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-ClipHostExe); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $script:CoreRoot
    $psi.Arguments = ((@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $full) + @($Arguments)) | ForEach-Object { ConvertTo-ClipArg ([string]$_) }) -join ' '
    if ($ClipShared.SettingsFile) { $psi.EnvironmentVariables['CLIPSTUDIO_SETTINGS_FILE'] = [string]$ClipShared.SettingsFile }
    if ($sub) { $psi.EnvironmentVariables['CLIPSTUDIO_STANDIN_FOR'] = $Script }
    $p = [Diagnostics.Process]::Start($psi)
    return @{ Process = $p; ResultFile = $null; Note = $(if ($sub) { "$Script (test stand-in $sub)" } else { $Script }) }
}
# Ends a job's process and every process it started: Platform.ps1's Stop-ClipProcessTree (Windows: taskkill /F /T, so under 5.1 too an ffmpeg it started ends with it;
# elsewhere .NET's Process.Kill(true)). A process that has already ended is left alone.
function Stop-ClipJobProcess($p) {
    if (-not $p -or $p.HasExited) { return }
    # taskkill's own complaint (a child that had already ended) is an error record under the server's ErrorActionPreference Stop in 5.1: it must not fail the request
    try { Stop-ClipProcessTree $p } catch { Add-SilentError $_ }
    try { if (-not $p.HasExited) { $p.Kill() } } catch { Add-SilentError $_ }
}
# M27 (d): a copy of a shared table's values (or -Keys), safe while another worker adds or removes an entry. $ClipShared.Jobs and .Forms are synchronized Hashtables:
# each write locks the table's SyncRoot, but walking .Values or .Keys does not, so a reader that walks one while a job starts (or a page load adds a form token) could
# throw 'Collection was modified'. The copy is made holding that SyncRoot, for the copy only (nothing else is locked or run while it is held), then handed out.
function Get-ClipTableCopy($Table, [switch]$Keys) {
    if ($null -eq $Table) { return }
    $copy = @(); [Threading.Monitor]::Enter($Table.SyncRoot)
    try { if ($Keys) { $copy = @($Table.Keys) } else { $copy = @($Table.Values) } } finally { [Threading.Monitor]::Exit($Table.SyncRoot) }
    return $copy      # each entry, after the lock is let go (an empty table gives nothing); callers wrap it in @()
}
function Get-ClipJobList { Get-ClipTableCopy $ClipShared.Jobs }
function Start-ClipJob([string]$Kind, $Body) {
    $k = $script:ClipJobKinds[$Kind]; if (-not $k) { return (Out-ClipError 404 'Not a job.') }
    $key = ''; if ($k.Key) { $key = [string](& $k.Key $Body) }
    if ($k.Before) { [void](& $k.Before $Body) }      # M27 (a): outside the lock
    $started = Use-ClipLock {
        if ($key) {
            foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -eq $Kind -and $j.Key -eq $key) { Update-ClipJobState $j; if ($j.State -eq 'running') { return (Out-ClipError 409 'Already working on this.') } } }
        }
        $r = & $k.Start $Body
        if ($r -is [hashtable] -and $r.ClipReply) { return $r }
        if (-not ($r -is [hashtable]) -or -not ($r.Process -is [Diagnostics.Process])) { throw "the $Kind job did not start a process" }
        $id = (New-ClipToken).Substring(0, 20)
        $rec = [hashtable]::Synchronized(@{ Id = $id; Kind = $Kind; Key = $key; Page = $k.Page; Process = $r.Process; Pid = $r.Process.Id; ResultFile = [string]$r.ResultFile; Note = [string]$r.Note
            Started = [DateTime]::UtcNow; Ended = $null; State = 'running'; ExitCode = $null; Cancelled = $false })
        $ClipShared.Jobs[$id] = $rec
        return $rec
    }
    if ($started -is [hashtable] -and $started.ClipReply) { return $started }
    return (Out-ClipDone "started job $Kind ($($started.Note); key '$key'; process $($started.Pid))" @{ JobId = $started.Id })
}
function Update-ClipJobState($j) {
    if ($j.State -ne 'running') { return }
    $p = $j.Process
    if ($p.HasExited) {
        $code = $null; try { $code = $p.ExitCode } catch { }
        $j.ExitCode = $code; $j.Ended = [DateTime]::UtcNow
        $j.State = $(if ($j.Cancelled) { 'cancelled' } elseif ($code -eq 0) { 'done' } else { 'failed' })
    }
    if ($j.State -ne 'running') { Clear-ClipJobStop $j; Invoke-ClipJobEnd $j }
}
# The job's end step for its stop file (Routes\jobs.ps1 keeps a stop file's name per process id in $ClipShared.JobStops while a job that takes one runs): the name is dropped
# when the job has ended, and a stop file nobody consumed (the job ended by itself, or before it looked) is deleted, so neither is left behind. Safe to run twice.
function Clear-ClipJobStop($j) {
    try {
        if (-not $ClipShared.ContainsKey('JobStops')) { return }
        $stops = $ClipShared['JobStops']; $k = [string]$j.Pid; $f = [string]$stops[$k]
        $stops.Remove($k)
        if ($f -and [IO.File]::Exists($f)) { [IO.File]::Delete($f) }
    } catch { Add-SilentError $_ }
}
# The kind's -OnEnd, once per job: whichever worker first sees the job ended takes it (under the lock), then runs it outside the lock. What it says is logged.
function Invoke-ClipJobEnd($j) {
    $k = $script:ClipJobKinds[$j.Kind]; if (-not $k -or -not $k.OnEnd) { return }
    $mine = Use-ClipLock { if ($j.EndRan) { return $false }; $j.EndRan = $true; return $true }
    if (-not $mine) { return }
    $result = $null
    try { if ($j.ResultFile -and [IO.File]::Exists($j.ResultFile) -and (Get-Item -LiteralPath $j.ResultFile).Length -le 1MB) { $result = [IO.File]::ReadAllText($j.ResultFile) | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
    try { $said = [string](& $k.OnEnd $j $result); Write-ClipLog "$($j.Kind) ended ($($j.State)): $(if ($said) { $said } else { 'nothing more to do' })" }
    catch { Add-SilentError $_; Write-ClipLog "$($j.Kind) ended ($($j.State)): its end step failed: $($_.Exception.Message)" }
}
function Get-ClipJobView($j) {
    Update-ClipJobState $j
    $prog = ''; $k = $script:ClipJobKinds[$j.Kind]; if ($k -and $k.Progress) { try { $prog = [string](& $k.Progress $j) } catch { Add-SilentError $_ } }
    $result = $null
    if ($j.State -ne 'running' -and $j.ResultFile -and [IO.File]::Exists($j.ResultFile)) {
        try { if ((Get-Item -LiteralPath $j.ResultFile).Length -le 1MB) { $result = [IO.File]::ReadAllText($j.ResultFile) | ConvertFrom-ClipJson } } catch { Add-SilentError $_ }
    }
    $end = $(if ($j.Ended) { $j.Ended } else { [DateTime]::UtcNow })
    # Background (M22) comes right after State: Start-ClipStudioWeb.command reads the four before it and it in this order (its re='...' line)
    return [ordered]@{ Id = $j.Id; Kind = $j.Kind; Page = $j.Page; State = $j.State; Background = [bool]($k -and $k.Background); Pid = $j.Pid; ExitCode = $j.ExitCode; Started = $j.Started.ToString('o'); Seconds = [Math]::Round(($end - $j.Started).TotalSeconds, 1)
        Progress = $prog; Result = $result; Note = $j.Note }
}
function Stop-ClipJob($j) {
    Update-ClipJobState $j; if ($j.State -ne 'running') { return $false }
    $j.Cancelled = $true
    $k = $script:ClipJobKinds[$j.Kind]
    if ($k -and $k.Cancel) { & $k.Cancel $j } else { Stop-ClipJobProcess $j.Process }
    try { [void]$j.Process.WaitForExit(5000) } catch { }
    Update-ClipJobState $j
    return $true
}

# ---------- answering ----------
function Set-SafeHeaders($res) {
    $res.Headers['X-Content-Type-Options'] = 'nosniff'
    $res.Headers['Referrer-Policy'] = 'no-referrer'
    $res.Headers['X-Frame-Options'] = 'DENY'
    $res.Headers['Cache-Control'] = 'no-store'
    $res.Headers['Content-Security-Policy'] = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
}
function Send-Text($res, [int]$Code, [string]$Text, [string]$Type = 'text/plain; charset=utf-8') {
    $b = [Text.Encoding]::UTF8.GetBytes($Text); $res.StatusCode = $Code; $res.ContentType = $Type; $res.ContentLength64 = $b.Length
    $res.OutputStream.Write($b, 0, $b.Length)
}
function Send-Json($res, [int]$Code, $Data) { Send-Text $res $Code ($(if ($null -eq $Data) { 'null' } else { ConvertTo-Json -InputObject $Data -Depth 10 -Compress })) 'application/json; charset=utf-8' }
# A file, whole (200) or the asked part (206). One range only; an open or very long range is answered with its first $ChunkMax bytes, which a <video> simply asks past.
function Send-File($req, $res, [string]$Path) {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')      # Delete too: Make again / Undo / +15 s can replace a clip while the page plays it (P3's Test-ClipFileFree)
    try {
        $total = $fs.Length; $res.ContentType = Get-ContentType $Path; $res.Headers['Accept-Ranges'] = 'bytes'
        $range = [string]$req.Headers['Range']; $a = 0L; $b = $total - 1
        if ($range) {
            $mm = [regex]::Match($range, '^\s*bytes\s*=\s*(\d*)\s*-\s*(\d*)\s*(,.*)?$')
            $ok = $mm.Success -and ($mm.Groups[1].Value -ne '' -or $mm.Groups[2].Value -ne '')
            if ($ok) {
                if ($mm.Groups[1].Value -eq '') { $sfx = [long]$mm.Groups[2].Value; $a = [Math]::Max(0L, $total - $sfx); $b = $total - 1 }
                else { $a = [long]$mm.Groups[1].Value; $b = $(if ($mm.Groups[2].Value -ne '') { [Math]::Min([long]$mm.Groups[2].Value, $total - 1) } else { $total - 1 }) }
                if ($a -ge $total -or $a -gt $b) { $ok = $false }
            }
            if (-not $ok) { $res.StatusCode = 416; $res.Headers['Content-Range'] = "bytes */$total"; $res.ContentLength64 = 0; return }
            if ($b - $a + 1 -gt $script:ChunkMax) { $b = $a + $script:ChunkMax - 1 }
            $res.StatusCode = 206; $res.Headers['Content-Range'] = "bytes $a-$b/$total"
        } else { $res.StatusCode = 200 }
        $len = $b - $a + 1; $res.ContentLength64 = $len
        if ($req.HttpMethod -eq 'HEAD') { return }
        [void]$fs.Seek($a, [IO.SeekOrigin]::Begin); $buf = New-Object byte[] 65536; $left = $len
        while ($left -gt 0) { $n = $fs.Read($buf, 0, [int][Math]::Min([long]$buf.Length, $left)); if ($n -le 0) { break }; $res.OutputStream.Write($buf, 0, $n); $left -= $n }
    } finally { $fs.Dispose() }
}
function Get-CookieToken($req) {
    $h = [string]$req.Headers['Cookie']; if (-not $h) { return $null }
    foreach ($part in $h.Split(';')) { $kv = $part.Trim(); if ($kv.StartsWith('cs_token=')) { return $kv.Substring(9) } }
    return $null
}
function Get-QueryValue($req, [string]$Name) { $q = $req.QueryString; if ($q) { return [string]$q[$Name] }; return $null }
# A new anti-forgery token for one load of the page. The last 64 are kept; an older page must be reloaded to change anything.
function New-ClipFormToken {
    $t = New-ClipToken
    Use-ClipLock {
        $ClipShared.Forms[$t] = [DateTime]::UtcNow.Ticks
        if ($ClipShared.Forms.Count -gt 64) { $old = @($ClipShared.Forms.GetEnumerator() | Sort-Object Value | Select-Object -First ($ClipShared.Forms.Count - 64)); foreach ($o in $old) { $ClipShared.Forms.Remove($o.Key) } }
    }
    return $t
}
function Test-ClipFormToken([string]$t) {
    if (-not $t) { return $false }
    foreach ($k in @(Get-ClipTableCopy $ClipShared.Forms -Keys)) { if (Test-SameText $t $k) { return $true } }
    return $false
}

# Every guard a request that CHANGES something must pass, in this order; the first that fails answers and nothing runs. Returns $null (passed) or @(status, why).
#   1 the session cookie (the header token alone, which a script could carry, is not enough to change anything)
#   2 an Origin header, and it is this server (127.0.0.1 or localhost on this port); Sec-Fetch-Site, when the browser sends it, is same-origin
#   3 the anti-forgery token of one load of the page, in the X-Clip-Form header
#   4 the action is on the allow-list (a POST path a route file registered)
#   5 the body is JSON (Content-Type application/json), its length is stated (no chunked body) and is no more than the action's cap (64 KB at most)
#   (a request from another device, $Remote, is held to a live session of the pass code instead of the start token: Remote-View.ps1)
function Test-ClipWriteGuard($req, [string]$Path, [bool]$Remote = $false) {
    $tokOk = $(if ($Remote) { Test-ClipRemoteSession (Get-CookieToken $req) } else { Test-SameText (Get-CookieToken $req) $ClipShared.Token })      # another device: a live SESSION (the pass code itself is never a cookie); this PC: the start token
    if (-not $tokOk) { return @(403, 'Changing anything needs the page Clip Studio opened.') }
    $origin = [string]$req.Headers['Origin']
    if (-not $origin -or -not ($ClipShared.AllowedOrigins -contains $origin.ToLower())) { return @(403, 'Only Clip Studio''s own page can change anything.') }
    $site = [string]$req.Headers['Sec-Fetch-Site']; if ($site -and $site -ne 'same-origin') { return @(403, 'Only Clip Studio''s own page can change anything.') }
    if (-not (Test-ClipFormToken ([string]$req.Headers['X-Clip-Form']))) { return @(403, 'This page is out of date: reload it, then try again.') }
    $route = $script:ClipPosts[$Path]; if (-not $route) { return @(404, 'Not an action.') }
    $ct = [string]$req.ContentType
    if ($route.Upload) { if (-not $ct -or -not $ct.ToLower().StartsWith('application/octet-stream')) { return @(415, 'An upload takes the file''s bytes.') } }
    elseif (-not $ct -or -not $ct.ToLower().StartsWith('application/json')) { return @(415, 'An action takes JSON.') }
    if ($req.ContentLength64 -lt 0 -or ([string]$req.Headers['Transfer-Encoding']) -match 'chunked') { return @(411, 'An action states its length.') }
    if ($req.ContentLength64 -gt $route.MaxBody) { return @(413, 'Too long.') }
    return $null
}
function Read-ClipBody($req) {
    $n = [int]$req.ContentLength64; if ($n -le 0) { return $null }
    $buf = New-Object byte[] $n; $got = 0
    while ($got -lt $n) { $r = $req.InputStream.Read($buf, $got, $n - $got); if ($r -le 0) { break }; $got += $r }
    if ($got -ne $n) { throw 'the body was shorter than its stated length' }
    $text = [Text.Encoding]::UTF8.GetString($buf)
    return ($text | ConvertFrom-Json)
}
# An upload action, after every write guard: the bytes are read (their stated length, at most the action's cap), their kind is read from the bytes against the
# action's allow-list, the file is stored under its folder by a new name, and the action's handler is told. Anything refused leaves no file behind.
function Invoke-ClipUpload($req, $res, [string]$Path, $Route) {
    $what = $Path.Substring(5).Replace('/', '.')
    $n = [int]$req.ContentLength64
    if ($n -le 0) { Write-ClipLog "$what refused (400): an empty upload"; Send-Text $res 400 'No file was sent.'; return }
    $buf = New-Object byte[] $n; $got = 0
    while ($got -lt $n) { $r = $req.InputStream.Read($buf, $got, $n - $got); if ($r -le 0) { break }; $got += $r }
    if ($got -ne $n) { Write-ClipLog "$what refused (400): the body was shorter than its length"; Send-Text $res 400 'The file did not arrive whole.'; return }
    $kind = Get-ClipFileKind $buf
    if (-not $kind -or $kind -notin $Route.Types) { $t = "Not a $(@($Route.Types) -join ', ') file."; Write-ClipLog "$what refused (415): $t (the bytes are $(if ($kind) { $kind } else { 'none of the known kinds' }))"; Send-Text $res 415 $t; return }
    $sent = ''; try { $sent = [Uri]::UnescapeDataString([string]$req.Headers['X-Clip-Name']) } catch { $sent = '' }
    $stored = $null
    $dir = Get-ClipUploadDir $Route
    $name = Use-ClipLock {
        $nm = Get-ClipUploadName $dir $sent $script:ClipFileKinds[$kind]
        $tmp = Join-Path $dir ('.upload-' + [Guid]::NewGuid().ToString('N') + '.part')
        [IO.File]::WriteAllBytes($tmp, $buf); [IO.File]::Move($tmp, (Join-Path $dir $nm)); $nm
    }
    $full = Join-Path $dir $name
    $stored = @{ Full = $full; Name = $name; Kind = $kind; Bytes = $n }
    $reply = $null
    try { $R = [pscustomobject]@{ Path = $Path; Request = $req; Body = $null; Page = $Route.Page }; $reply = & $Route.Handler $R $stored }
    catch { try { [IO.File]::Delete($full) } catch { }; throw }
    if ($reply -is [hashtable] -and $reply.ClipReply -eq 'text' -and $reply.Status -ge 400) { try { [IO.File]::Delete($full) } catch { Add-SilentError $_ } }
    Send-ClipReply $req $res $reply $what
}
function Send-ClipReply($req, $res, $reply, [string]$What = '') {
    if ($reply -is [hashtable] -and $reply.ClipReply) {
        switch ($reply.ClipReply) {
            'json' { Send-Json $res $reply.Status $reply.Data; return }
            'text' { if ($What -and $reply.Status -ge 400) { Write-ClipLog "$What refused ($($reply.Status)): $($reply.Text)" }; Send-Text $res $reply.Status $reply.Text; return }
            'file' { Send-File $req $res $reply.Path; return }
            'blank' { Send-ClipNoToolStill $req $res; return }      # M22: no ffmpeg here, a plain dark still (Out-ClipNoToolStill)
            'done' { if ($What) { Write-ClipLog "$What : $(if ($reply.Changed) { $reply.Changed } else { 'nothing changed' })" }; Send-Json $res 200 ([ordered]@{ ok = $true; changed = [string]$reply.Changed; data = $reply.Data }); return }
        }
    }
    if ($What) { Write-ClipLog "$What : done" }
    Send-Json $res 200 $reply
}

# One request, start to end. Every way out sets a status.
function Invoke-ClipRequest($ctx) {
    $req = $ctx.Request; $res = $ctx.Response
    Set-SafeHeaders $res
    # 1. the Host must be this server (a page on another name that resolves here, DNS rebinding, is refused)
    $hostH = [string]$req.Headers['Host']
    if (-not ($ClipShared.AllowedHosts -contains $hostH.ToLower())) { Send-Text $res 421 'This server answers only on its own address.'; return }
    $m = $req.HttpMethod
    if ($m -ne 'GET' -and $m -ne 'HEAD' -and $m -ne 'POST') { Send-Text $res 405 'Not allowed.'; return }
    $path = [Uri]::UnescapeDataString($req.Url.AbsolutePath)
    # LOCAL or REMOTE, by the connection's own address (Remote-View.ps1); a REMOTE request is held to the pass code and, once it has it, to the allow-list
    $remote = [bool](Test-ClipRequestRemote $req)
    # 2. a change: every guard, then the action
    if ($m -eq 'POST') {
        if ($ClipShared.TestHooks -and $path -eq '/api/probe-report') { Invoke-ClipProbeReport $req $res; return }
        if ($remote) { $gate = Get-ClipRemoteGate $req 'POST' $path (Get-CookieToken $req); if ($gate) { Send-ClipRemoteGate $res $gate; return } }      # no live session: counted, never logged by its path (M15)
        $g = Test-ClipWriteGuard $req $path $remote
        if ($g) { if ($remote) { Write-ClipLog "POST refused ($($g[0])): from another device" } elseif ($g[0] -ne 404) { Write-ClipLog "POST $path refused ($($g[0])): $($g[1])" }; Send-Text $res $g[0] $g[1]; return }
        $route = $script:ClipPosts[$path]
        if ($remote -and $route.Upload) { Write-ClipLog "POST refused (501): from another device"; Send-Text $res 501 (Get-ClipRemoteRefusal 'POST' $path $true $null); return }
        if ($route.Upload) { Invoke-ClipUpload $req $res $path $route; return }
        $body = $null; try { $body = Read-ClipBody $req } catch { Write-ClipLog "POST $path refused (400): the body is not JSON"; Send-Text $res 400 'The body is not JSON.'; return }
        if ($remote) { $no = Get-ClipRemoteRefusal 'POST' $path $true $body; if ($no) { Write-ClipLog "POST refused (501): from another device"; Send-Text $res 501 $no; return } }
        $R = [pscustomobject]@{ Path = $path; Request = $req; Body = $body; Page = $route.Page; Remote = $remote }
        $reply = & $route.Handler $R
        Send-ClipReply $req $res $reply ($path.Substring(5).Replace('/', '.'))
        return
    }
    # 3. reading: the token in the header, the cookie, or (for the page itself) the query. Another device: a live session (Remote-View.ps1: the pass code is exchanged once, in ?t=, for one)
    if ($remote) {
        $rt = [string]$req.Headers['X-Clip-Token']; if (-not $rt) { $rt = Get-CookieToken $req }
        $gate = Get-ClipRemoteGate $req $m $path $rt; if ($gate) { Send-ClipRemoteGate $res $gate; return }
    } else {
        $tok = [string]$req.Headers['X-Clip-Token']; if (-not $tok) { $tok = Get-CookieToken $req }
        $viaQuery = $false; if (-not (Test-SameText $tok $ClipShared.Token) -and $path -eq '/') { $tok = Get-QueryValue $req 't'; $viaQuery = Test-SameText $tok $ClipShared.Token }      # M26: a right link wins over a stale cookie (an older start's) and replaces it
        $want = $ClipShared.Token      # this PC: the start token only
        if (-not (Test-SameText $tok $want)) { Send-Text $res 403 'This address needs the link Clip Studio printed when it started.'; return }
        if ($viaQuery) { $res.Headers.Add('Set-Cookie', "cs_token=$want; Path=/; HttpOnly; SameSite=Strict") }
    }
    if ($remote) { $no = Get-ClipRemoteRefusal $m $path $true; if ($no) { Write-ClipLog "$m refused (501): from another device"; Send-Text $res 501 $no; return } }
    if ($path -eq '/') {
        $html = [IO.File]::ReadAllText((Join-Path $script:WebRoot 'index.html'))
        $html = $html.Replace('<!--form-->', '<meta name="cs-form" content="' + (New-ClipFormToken) + '">')
        # TEST ONLY: ?probe=1 puts Web\test\probe.js (the Preview's) on the page; ?probe=<page> puts Web\test\<page>-probe.js, when that file exists
        $pr = [string](Get-QueryValue $req 'probe')
        if ($ClipShared.TestHooks -and $pr) {
            $pf = $(if ($pr -eq '1') { 'probe.js' } elseif ($pr -cmatch '^[a-z][a-z0-9-]{0,30}$') { "$pr-probe.js" } else { '' })
            if ($pf -and [IO.File]::Exists((Join-Path (Join-Path $script:WebRoot 'test') $pf))) { $html = $html.Replace('<!--probe-->', '<script src="/static/test/' + $pf + '"></script>') }
        }
        Send-Text $res 200 $html 'text/html; charset=utf-8'; return
    }
    if ($path.StartsWith('/static/')) {
        $rel = $path.Substring(8); $full = $null
        if ($rel.StartsWith('fonts/')) { $full = Resolve-InsideRoot $script:FontRoot $rel.Substring(6); if ($full -and [IO.Path]::GetExtension($full).ToLower() -ne '.ttf') { $full = $null } }
        elseif ($rel.StartsWith('img/')) { $full = Resolve-InsideRoot (Join-Path $script:WebRoot 'img') $rel.Substring(4); if ($full -and [IO.Path]::GetExtension($full).ToLower() -ne '.jpg') { $full = $null } }      # the studio's pictures: a .jpg in Web\img, nothing else
        elseif (($rel.StartsWith('test/') -or $rel.StartsWith('pages/demo/')) -and -not $ClipShared.TestHooks) { $full = $null }
        else { $full = Resolve-InsideRoot $script:WebRoot $rel; if ($full -and [IO.Path]::GetExtension($full).ToLower() -notin '.css', '.js') { $full = $null } }
        if (-not $full) { Send-Text $res 404 'Not here.'; return }
        # E1b: a picture found in Web\img may be kept by the window (its address carries its own ?v=, page.js); every other answer, a refusal under img/ too, stays no-store
        if ($rel.StartsWith('img/')) { $res.Headers['Cache-Control'] = 'private, max-age=31536000, immutable' }
        Send-File $req $res $full; return
    }
    if ($path -eq '/media/clip' -or $path -eq '/media/still') {
        $f = Resolve-ClipFile (Get-QueryValue $req 'path')
        if (-not $f) { Send-Text $res 404 'Not a finished clip.'; return }
        if ($path -eq '/media/clip') { Send-File $req $res $f.FullName; return }
        $at = 0.5; $d = 0.0; if ([double]::TryParse([string](Get-QueryValue $req 'at'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -and $d -ge 0) { $at = $d }
        $facts = Get-PreviewFacts $f
        if ($remote) { $at = Get-ClipRemoteStillAt $at $facts.Length }      # another device: a whole second, one ffmpeg at a time, a capped cache of its own (M15)
        elseif ($null -ne $facts.Length -and $at -gt [double]$facts.Length - 0.1) { $at = [Math]::Max(0.0, [double]$facts.Length / 2) }
        $still = $(if ($remote) { Get-ClipRemoteStill $f $at } else { Get-PreviewPoster $f $at })
        if (-not $still) { if (Test-ClipNoFfmpeg) { Send-ClipNoToolStill $req $res } else { Send-Text $res 404 'No still could be made of this clip.' }; return }      # M22: no ffmpeg, a dark tile
        Send-File $req $res $still; return
    }
    $route = $script:ClipGets[$path]
    if ($route) {
        $R = [pscustomobject]@{ Path = $path; Request = $req; Body = $null; Page = $route.Page; Remote = $remote }
        if (-not $remote) { Send-ClipReply $req $res (& $route.Handler $R); return }
        # another device: the picture-making routes one ffmpeg at a time, and the answer without what it may not see (Remote-View.ps1)
        $reply = $(if ($script:ClipRemoteFfmpegGets -ccontains $path) { Invoke-ClipRemoteFfmpeg { & $route.Handler $R } } else { & $route.Handler $R })
        if ($null -eq $reply) { Send-Text $res 503 'Busy making pictures: try again in a moment.'; return }
        Send-ClipReply $req $res (Select-ClipRemoteReply $path $reply); return
    }
    Send-Text $res 404 'Not here.'
}
# TEST ONLY (-TestHooks): the headless probe posts what it measured. Token by cookie; no form token (the probe is part of the test, not the page).
function Invoke-ClipProbeReport($req, $res) {
    if (-not (Test-SameText (Get-CookieToken $req) $ClipShared.Token)) { Send-Text $res 403 'no'; return }
    $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8); $body = $sr.ReadToEnd(); $sr.Dispose()
    if ($body.Length -gt 200000) { Send-Text $res 413 'Too long.'; return }
    [Console]::Out.WriteLine('PROBE ' + ($body -replace '[\r\n]+', ' ')); [Console]::Out.Flush()
    Send-Text $res 200 'ok'
}
# A worker's whole turn with one request: never leaves the connection open.
# M27 (b): a failed request is closed FIRST and logged after, so the browser is never kept waiting for the log's lock (the line is made before the close, as before).
function Invoke-ClipServe($ctx) {
    $failed = $null
    try { Invoke-ClipRequest $ctx } catch {
        Add-SilentError $_
        try { $failed = "error answering $($ctx.Request.HttpMethod) $($ctx.Request.Url.AbsolutePath): $($_.Exception.Message)" } catch { }
        try { $ctx.Response.StatusCode = 500 } catch { }
    } finally {
        try { $ctx.Response.Close() } catch { }
        if ($null -ne $failed) { try { Write-ClipLog $failed } catch { } }
    }
}

# ---------- the pages' route files ----------
foreach ($rf in @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'Routes') -Filter '*.ps1' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
    if ($rf.BaseName -eq 'test' -and -not $ClipShared.TestHooks) { continue }
    . $rf.FullName
}
