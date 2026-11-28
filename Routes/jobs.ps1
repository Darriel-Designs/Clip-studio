# Routes for watching and stopping the long jobs the pages start (Register-ClipJob in Serve-Core.ps1). Loaded into every worker. ASCII-only source.
#   GET  /api/jobs                 every job this server started (newest first), each as Get-ClipJobView gives it
#   GET  /api/jobs/status?id=<id>  one job: State running | done | failed | cancelled, ExitCode, Seconds, Progress (the kind's own line), Result (its result file, once ended)
#   POST /api/jobs/cancel          { id }  stops it: the kind's own -Cancel, or the process (and under PowerShell 7 its children)
# Only jobs this server started are known here. Jobs the hotkeys or the app's window started are found today by reading Windows' process list (Clip-Home.ps1 Get-JobInfo,
# a CIM query of Win32_Process); that is Windows-only and is not done here (see the builder's guide).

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
