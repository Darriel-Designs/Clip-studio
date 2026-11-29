# TEST ONLY: the stand-in for the Recordings page's long jobs. The server's StandIn seam (Serve-ClipStudio.ps1 -Seam "StandIn=After-Stream.ps1>Tests/Web-Home-Job.ps1;...", one per
# script the page starts: After-Stream.ps1, Cam-Setup.ps1, Review-App.ps1, Check-Setup.ps1, Send-Feedback.ps1, Update-App.ps1, New-Gallery.ps1) runs this in that script's place with
# that script's REAL arguments, and tells it which script it is in CLIPSTUDIO_STANDIN_FOR. It writes back what it was given: to the file named by -ResultFile when the real script
# has one (a result shaped like that script's own), and always as one JSON line to the file named by CLIPSTUDIO_WEB_HOME_STANDIN_LOG (After-Stream.ps1 and New-Gallery.ps1 have no
# result file). It waits as long as the test's control file says ("seconds") and ends with its "exit" (CLIPSTUDIO_WEB_HOME_STANDIN_CTRL names that file; the test changes it while
# the server runs). It reads no recording and changes nothing else. No param block: the arguments are the real script's. ASCII-only source.
$script = [string]$env:CLIPSTUDIO_STANDIN_FOR; $rest = @($args | ForEach-Object { [string]$_ }); $out = ''
$oi = [Array]::IndexOf($rest, '-ResultFile'); if ($oi -ge 0 -and $oi + 1 -lt $rest.Count) { $out = $rest[$oi + 1] }
$ctrl = $null; try { if ($env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL -and (Test-Path -LiteralPath $env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL)) { $ctrl = [IO.File]::ReadAllText($env:CLIPSTUDIO_WEB_HOME_STANDIN_CTRL) | ConvertFrom-Json } } catch { $ctrl = $null }
$sec = 0.0; if ($ctrl -and $null -ne $ctrl.seconds) { $sec = [double]$ctrl.seconds }
# the real script's -StopFile (After-Stream.ps1): while it waits, the stand-in stops as soon as that file appears, as the real run does at its next step
$stop = ''; $si = [Array]::IndexOf($rest, '-StopFile'); if ($si -ge 0 -and $si + 1 -lt $rest.Count) { $stop = $rest[$si + 1] }
$stopped = $false
if ($sec -gt 0) { $until = [DateTime]::UtcNow.AddSeconds([Math]::Min(120.0, $sec)); while ([DateTime]::UtcNow -lt $until) { if ($stop -and [IO.File]::Exists($stop)) { $stopped = $true; break }; Start-Sleep -Milliseconds 100 } }
$text = ''; $ti = [Array]::IndexOf($rest, '-TextFile'); if ($ti -ge 0 -and $ti + 1 -lt $rest.Count -and (Test-Path -LiteralPath $rest[$ti + 1])) { $text = [IO.File]::ReadAllText($rest[$ti + 1]) }
$r = [ordered]@{ standIn = $true; script = $script; args = @($rest); text = $text
    ok = (-not $stopped); stopped = $stopped; said = $(if ($stopped) { 'Stopped.' } else { "stand-in for $script" }); message = "stand-in for $script"; ready = $true; summary = 'stand-in: nothing checked'; problems = 0; available = $false; applied = $false; file = '' }
$json = ($r | ConvertTo-Json -Depth 4 -Compress)
if ($out) { [IO.File]::WriteAllText($out, $json, (New-Object Text.UTF8Encoding($false))) }
if ($env:CLIPSTUDIO_WEB_HOME_STANDIN_LOG) { [IO.File]::AppendAllText($env:CLIPSTUDIO_WEB_HOME_STANDIN_LOG, $json + "`r`n", (New-Object Text.UTF8Encoding($false))) }
$code = 0; if ($ctrl -and $null -ne $ctrl.exit) { $code = [int]$ctrl.exit }
exit $code
