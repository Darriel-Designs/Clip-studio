# TEST ONLY: the stand-in for the Recordings page's long jobs (Routes\home.ps1, only with -TestHooks and CLIPSTUDIO_WEB_HOME_STANDIN). The server starts this in place of the
# app's own script (After-Stream.ps1, Cam-Setup.ps1, Review-App.ps1, Check-Setup.ps1, Send-Feedback.ps1, Update-App.ps1, New-Gallery.ps1) with the same arguments plus
# -StandInScript <that script> -StandInOut <a result file>. It writes back what it was given (and a result shaped like that script's own), waits as long as the test's
# control file says ("seconds"), and ends with its "exit" (CLIPSTUDIO_WEB_HOME_STANDIN_CTRL names that file; the test changes it while the server runs). It reads no recording
# and changes nothing else. ASCII-only source.
$script = ''; $out = ''; $rest = New-Object Collections.ArrayList
for ($i = 0; $i -lt $args.Count; $i++) {
    if ($args[$i] -eq '-StandInScript') { $script = [string]$args[++$i]; continue }
    if ($args[$i] -eq '-StandInOut') { $out = [string]$args[++$i]; continue }
    [void]$rest.Add([string]$args[$i])
}
$ctrl = $null; try { if ($env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL -and (Test-Path -LiteralPath $env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL)) { $ctrl = [IO.File]::ReadAllText($env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL) | ConvertFrom-Json } } catch { $ctrl = $null }
$sec = 0.0; if ($ctrl -and $null -ne $ctrl.seconds) { $sec = [double]$ctrl.seconds }
if ($sec -gt 0) { Start-Sleep -Milliseconds ([int]([Math]::Min(120.0, $sec) * 1000)) }
$text = ''; $ti = $rest.IndexOf('-TextFile'); if ($ti -ge 0 -and $ti + 1 -lt $rest.Count -and (Test-Path -LiteralPath $rest[$ti + 1])) { $text = [IO.File]::ReadAllText($rest[$ti + 1]) }
$r = [ordered]@{ standIn = $true; script = $script; args = @($rest); text = $text
    ok = $true; message = "stand-in for $script"; ready = $true; summary = 'stand-in: nothing checked'; problems = 0; available = $false; applied = $false; file = '' }
if ($out) { [IO.File]::WriteAllText($out, ($r | ConvertTo-Json -Depth 4 -Compress), (New-Object Text.UTF8Encoding($false))) }
$code = 0; if ($ctrl -and $null -ne $ctrl.exit) { $code = [int]$ctrl.exit }
exit $code
