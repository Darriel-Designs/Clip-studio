# TEST ONLY: stands in for Find-Highlights.ps1 and Seat-Run.ps1 when the web server runs with -TestHooks and -Seam "StandIn=Find-Highlights.ps1>Tests/Web-Stages-Standin.ps1;..."
# (Routes\stages.ps1 always calls Start-ClipJobChild with the real script and its real arguments). It cuts nothing, makes nothing and changes nothing: it appends one JSON
# line (the script it stands for, from CLIPSTUDIO_STANDIN_FOR, and the arguments it was given, exactly) to the record file, waits a moment, and writes the result file
# the real script would have been given (-ResultFile), if there is one.
#   the record file   $env:CLIPSTUDIO_WEB_STAGES_RECORD, else <temp>\clipstudio-web-stages-standin.log
#   $env:CLIPSTUDIO_WEB_STAGES_STANDIN_SECONDS   how long it "works" (default 2)
# Takes the real scripts' arguments as they come (no param block). ASCII-only source.
$ErrorActionPreference = 'Stop'
$u8 = New-Object Text.UTF8Encoding($false)
$rec = $(if ($env:CLIPSTUDIO_WEB_STAGES_RECORD) { $env:CLIPSTUDIO_WEB_STAGES_RECORD } else { Join-Path ([IO.Path]::GetTempPath()) 'clipstudio-web-stages-standin.log' })
$all = @($args | ForEach-Object { [string]$_ })
$line = ConvertTo-Json -Compress -InputObject ([ordered]@{ for = [string]$env:CLIPSTUDIO_STANDIN_FOR; args = @($all) })
[IO.File]::AppendAllText($rec, $line + [Environment]::NewLine, $u8)
$sec = 2.0; [void][double]::TryParse([string]$env:CLIPSTUDIO_WEB_STAGES_STANDIN_SECONDS, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
Start-Sleep -Milliseconds ([int]([Math]::Max(0.0, [Math]::Min(60.0, $sec)) * 1000))
$res = ''; $ix = [array]::IndexOf($all, '-ResultFile'); if ($ix -ge 0 -and $ix + 1 -lt $all.Count) { $res = $all[$ix + 1] }
if ($res) { [IO.File]::WriteAllText($res, '{"ok":true,"summary":"stand-in: nothing was made","standinFor":' + (ConvertTo-Json ([string]$env:CLIPSTUDIO_STANDIN_FOR)) + '}', $u8) }
exit 0
