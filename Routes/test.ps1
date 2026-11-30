# TEST ONLY: loaded by Serve-Core.ps1 only when the server runs with -TestHooks. Routes the tests and the component demo page use; nothing here touches a recording.
#   POST /api/test/echo     { text }  an action that changes nothing: it proves the guards let a correct POST through, and is logged like any action
#   POST /api/test/sleep    { seconds, exit }  a long job (Tests\Web-Test-Job.ps1 as a child PowerShell): start, status, cancel, result file
#   POST /api/test/sleep-bg { seconds }  the same, registered -Background (M22)
#   GET  /api/test/slow?ms= answers after waiting (the concurrency test)
#   POST /api/test/upload   the bytes of a png, jpg or wav (Register-ClipUpload), stored only in the UploadDir seam
#   GET  /api/test/fileops  { Stub } the file-ops stand-in this server runs with (Platform.ps1 CLIP_FILEOPS_STUB), '' when none: a test asserts it BEFORE any
#                           Delete or Show file, so nothing can reach this PC's Recycle Bin or open a window (J2, 11-29)
#   GET  /api/test/break-worker  (M27 (c)) THIS worker's later turns fail OUTSIDE the handler (its Invoke-ClipServe is replaced by one that throws), so the server's
#                           main loop is what must answer them; a test asks it of a server with -Workers 1 that it uses for nothing else
# ASCII-only source.

Register-ClipRoute -Method POST -Page test -Path '/api/test/echo' -MaxBody 4096 -Handler {
    param($R)
    $t = [string]$R.Body.text; if ($t.Length -gt 200) { return (Out-ClipError 400 'Too long a text.') }
    Out-ClipDone "echo '$t' (nothing changed)" @{ Text = $t }
}
Register-ClipJob -Page test -Name sleep -Key { param($Body) [string]$Body.key } -Start {
    param($Body)
    $sec = 0.0; [void][double]::TryParse([string]$Body.seconds, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
    $sec = [Math]::Max(0.0, [Math]::Min(120.0, $sec)); $code = 0; [void][int]::TryParse([string]$Body.exit, [ref]$code)
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-testjob-' + [Guid]::NewGuid().ToString('N') + '.json')
    $r = Start-ClipJobChild 'Tests/Web-Test-Job.ps1' @('-Seconds', $sec.ToString([Globalization.CultureInfo]::InvariantCulture), '-ExitCode', [string]$code, '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "a test job of $sec s"
    return $r
} -Progress { param($Job) "running for $([Math]::Round(([DateTime]::UtcNow - $Job.Started).TotalSeconds)) s" } -OnEnd {
    param($Job, $Result)
    # the end step, once: a file beside the result file saying how it ended (the test reads it)
    if ($Job.ResultFile) { [IO.File]::WriteAllText($Job.ResultFile + '.ended', ('{0} {1}' -f $Job.State, $(if ($Result) { [string]$Result.summary } else { '' }))) }
    "wrote $($Job.ResultFile).ended"
}
# The same job registered as a Background one (M22): what the pages start by themselves; GET /api/jobs marks it Background
Register-ClipJob -Page test -Name sleep-bg -Background -Key { param($Body) [string]$Body.key } -Start {
    param($Body)
    $sec = 0.0; [void][double]::TryParse([string]$Body.seconds, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
    $sec = [Math]::Max(0.0, [Math]::Min(120.0, $sec))
    $res = Join-Path ([IO.Path]::GetTempPath()) ('clipstudio-web-testjob-' + [Guid]::NewGuid().ToString('N') + '.json')
    $r = Start-ClipJobChild 'Tests/Web-Test-Job.ps1' @('-Seconds', $sec.ToString([Globalization.CultureInfo]::InvariantCulture), '-ExitCode', '0', '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "a background test job of $sec s"
    return $r
}
# An upload (Register-ClipUpload): a png, jpg or wav of at most 64 KB, stored in the UploadDir seam only (refused without it, so a test never writes into the app's folder)
Register-ClipUpload -Page test -Name upload -Types png, jpg, wav -Folder 'uploads/test' -MaxBytes 65536 -Handler {
    param($R, $Stored)
    if (-not (Get-ClipSeam 'UploadDir')) { return (Out-ClipError 409 'Test mode: an upload test needs the UploadDir seam.') }
    if ($Stored.Name -like 'refuse*') { return (Out-ClipError 400 'Refused by the handler.') }
    Out-ClipDone "stored $($Stored.Name) ($($Stored.Kind), $($Stored.Bytes) bytes)" @{ Name = $Stored.Name; Kind = $Stored.Kind; Bytes = $Stored.Bytes; Full = $Stored.Full }
}
Register-ClipRoute -Method GET -Page test -Path '/api/test/fileops' -Handler { param($R) Out-ClipJson @{ Stub = [string]$env:CLIP_FILEOPS_STUB } }
Register-ClipRoute -Method GET -Page test -Path '/api/test/slow' -Handler {
    param($R)
    $ms = 0; [void][int]::TryParse((Get-ClipQuery $R 'ms'), [ref]$ms); Start-Sleep -Milliseconds ([Math]::Max(0, [Math]::Min(10000, $ms)))
    Out-ClipJson @{ Slept = $ms; Thread = [Threading.Thread]::CurrentThread.ManagedThreadId }
}
Register-ClipRoute -Method GET -Page test -Path '/api/test/break-worker' -Handler {
    param($R)
    function global:Invoke-ClipServe($ctx) { throw 'M27 (c) test: this worker fails outside the handler' }
    Out-ClipJson @{ Broken = $true }
}
