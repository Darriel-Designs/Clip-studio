# TEST ONLY: the child process of the web server's test job (Routes\test.ps1). Waits, writes a small result file, ends with the asked exit code. Touches nothing else.
# ASCII-only source.
param([double]$Seconds = 1, [int]$ExitCode = 0, [string]$ResultFile = '')
Start-Sleep -Milliseconds ([int]($Seconds * 1000))
if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ('{"ok":' + $(if ($ExitCode -eq 0) { 'true' } else { 'false' }) + ',"summary":"slept ' + $Seconds + ' s","settings":' + (ConvertTo-Json ([string]$env:CLIPSTUDIO_SETTINGS_FILE)) + ',"standinFor":' + (ConvertTo-Json ([string]$env:CLIPSTUDIO_STANDIN_FOR)) + '}')) }
exit $ExitCode
