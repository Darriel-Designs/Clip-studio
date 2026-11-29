# TEST ONLY: python3 under its Mac name, as Find-ClipPython finds it on the PATH. It records the call and runs nothing. ASCII only.
if ($env:CLIPWALK_LOG) { [IO.File]::AppendAllText($env:CLIPWALK_LOG, ('python3 ' + ($args -join ' ') + "`n")) }
exit 0