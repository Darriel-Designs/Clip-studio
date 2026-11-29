# Routes for watching and stopping the long jobs the pages start (Register-ClipJob in Serve-Core.ps1). Loaded into every worker. ASCII-only source.
#   GET  /api/jobs                 every job this server started (newest first), each as Get-ClipJobView gives it
#   GET  /api/jobs/status?id=<id>  one job: State running | done | failed | cancelled, ExitCode, Seconds, Progress (the kind's own line), Result (its result file, once ended)
#   POST /api/jobs/cancel          { id }  stops it: the kind's own -Cancel, or the process (and under PowerShell 7 its children)
# Only jobs this server started are known here. Jobs the hotkeys or the app's window started are found today by reading Windows' process list (Clip-Home.ps1 Get-JobInfo,
# a CIM query of Win32_Process); that is Windows-only and is not done here (see the builder's guide).
#
# Cancel through the script's own stop file, for any page's job (J2, 11-29: the library's change / chat, Found clips' make / formats / chat, the settings preview; the
# editor and Recordings keep their own, Routes\editor.ps1 / home.ps1). Start-ClipJobWithStop starts the job's script as Start-ClipJobChild does, and when the script
# that will run (the app's own, or its test stand-in) takes -StopFile it is given one; Stop-ClipJobWithStop (a kind's -Cancel) writes that file and gives the script
# $WaitMs to end by itself (P3's makers end their ffmpeg / Claude at once and answer "cancelled"); a script that takes no stop file, or has not ended by then, has its
# process tree ended as before (Stop-ClipJobProcess). The stop files are kept per process id in $ClipShared.JobStops; nothing else is kept. A job that ends by itself is
# cleared from it, and its stop file deleted if nobody consumed it, by Serve-Core.ps1's Clear-ClipJobStop (the job's end step: Update-ClipJobState).
. (Join-Path $script:CoreRoot 'Editor-Model.ps1')      # Test-EditorScriptTakesStop, Stop-EditorJob (the stop file's write-and-wait, engine list item 9)
function Get-ClipJobStops { Use-ClipLock { if (-not $ClipShared.ContainsKey('JobStops')) { $ClipShared['JobStops'] = [hashtable]::Synchronized(@{}) } }; return $ClipShared['JobStops'] }
function Test-ClipJobTakesStop([string]$Script) {
    $run = Get-ClipStandIn $Script; if (-not $run) { $run = $Script }
    $full = Resolve-InsideRoot $script:CoreRoot $run
    return [bool]($full -and (Test-EditorScriptTakesStop $full))
}
# $Near: the job's result file, when it has one (the stop file is "<it>.stop"); otherwise a new name in the temp folder.
function Start-ClipJobWithStop([string]$Script, [string[]]$Arguments = @(), [string]$Near = '') {
    $stop = ''
    if (Test-ClipJobTakesStop $Script) {
        $stop = $(if ($Near) { "$Near.stop" } else { Join-Path (Get-ClipTempDir) ('clipstudio-web-job-' + [Guid]::NewGuid().ToString('N') + '.stop') })
        $Arguments = @($Arguments) + @('-StopFile', $stop)
        try { if ([IO.File]::Exists($stop)) { [IO.File]::Delete($stop) } } catch { Add-SilentError $_ }      # one left by an earlier job of this name would stop this one at once
    }
    $r = Start-ClipJobChild $Script $Arguments
    if ($stop) { (Get-ClipJobStops)[[string]$r.Process.Id] = $stop }
    return $r
}
function Stop-ClipJobWithStop($Job, [int]$WaitMs = 8000) {
    $stops = Get-ClipJobStops; $k = [string]$Job.Pid; $stop = [string]$stops[$k]
    try {
        if ($stop -and (Stop-EditorJob $Job.Process $stop $WaitMs)) { return }
        Stop-ClipJobProcess $Job.Process
    } finally { $stops.Remove($k) }
}

Register-ClipRoute -Method GET -Page jobs -Path '/api/jobs' -Handler {
    param($R)
    Out-ClipJson @(@($ClipShared.Jobs.Values) | Sort-Object { $_.Started } -Descending | ForEach-Object { Get-ClipJobView $_ })
}
Register-ClipRoute -Method GET -Page jobs -Path '/api/jobs/status' -Handler {
    param($R)
    $id = Get-ClipQuery $R 'id'
    $j = $(if ($id) { $ClipShared.Jobs[$id] } else { $null })
    if (-not $j) { return (Out-ClipError 404 'No such job.') }
    Out-ClipJson (Get-ClipJobView $j)
}
Register-ClipRoute -Method POST -Page jobs -Path '/api/jobs/cancel' -MaxBody 256 -Handler {
    param($R)
    $id = [string]$R.Body.id
    $j = $(if ($id) { $ClipShared.Jobs[$id] } else { $null })
    if (-not $j) { return (Out-ClipError 404 'No such job.') }
    if (-not (Stop-ClipJob $j)) { return (Out-ClipDone '' (Get-ClipJobView $j)) }
    Out-ClipDone "cancelled job $($j.Kind) ($($j.Note), process $($j.Pid))" (Get-ClipJobView $j)
}
