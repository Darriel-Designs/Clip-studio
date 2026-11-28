# TEST ONLY: loaded by Serve-Core.ps1 only when the server runs with -TestHooks. Routes the tests and the component demo page use; nothing here touches a recording.
#   POST /api/test/echo     { text }  an action that changes nothing: it proves the guards let a correct POST through, and is logged like any action
#   POST /api/test/sleep    { seconds, exit }  a long job (Tests\Web-Test-Job.ps1 as a child PowerShell): start, status, cancel, result file
#   GET  /api/test/slow?ms= answers after waiting (the concurrency test)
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
    $r = Start-ClipChild 'Tests/Web-Test-Job.ps1' @('-Seconds', $sec.ToString([Globalization.CultureInfo]::InvariantCulture), '-ExitCode', [string]$code, '-ResultFile', $res)
    $r.ResultFile = $res; $r.Note = "a test job of $sec s"
    return $r
} -Progress { param($Job) "running for $([Math]::Round(([DateTime]::UtcNow - $Job.Started).TotalSeconds)) s" }
Register-ClipRoute -Method GET -Page test -Path '/api/test/slow' -Handler {
    param($R)
    $ms = 0; [void][int]::TryParse((Get-ClipQuery $R 'ms'), [ref]$ms); Start-Sleep -Milliseconds ([Math]::Max(0, [Math]::Min(10000, $ms)))
    Out-ClipJson @{ Slept = $ms; Thread = [Threading.Thread]::CurrentThread.ManagedThreadId }
}
