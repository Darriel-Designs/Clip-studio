# TEST ONLY: macOS's open. It records its arguments in CLIPWALK_LOG and opens nothing. ASCII only.
if ($env:CLIPWALK_LOG) { [IO.File]::AppendAllText($env:CLIPWALK_LOG, ('open ' + ($args -join ' ') + "`n")) }
exit 0