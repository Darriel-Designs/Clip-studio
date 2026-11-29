# TEST ONLY: xcode-select -p, answered as a Mac with the command-line tools does. Records the call. ASCII only.
if ($env:CLIPWALK_LOG) { [IO.File]::AppendAllText($env:CLIPWALK_LOG, ('xcode-select ' + ($args -join ' ') + "`n")) }
Write-Output '/Library/Developer/CommandLineTools'
exit 0