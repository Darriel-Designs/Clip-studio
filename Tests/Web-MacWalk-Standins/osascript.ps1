# TEST ONLY: osascript, as Remove-ClipFileToBin calls it for the Finder's delete: it records the call and, as the Finder would, moves the named file into the
# Trash folder (CLIP_TRASH_DIR, a scratch folder). It never touches the Finder or a real Trash. ASCII only.
if ($env:CLIPWALK_LOG) { [IO.File]::AppendAllText($env:CLIPWALK_LOG, ('osascript ' + ($args -join ' ') + "`n")) }
$t = [string]$env:CLIP_TRASH_DIR; $s = ($args -join ' ')
if ($t -and $s -match 'delete POSIX file "(.*)"\s*$') {
    $f = $Matches[1] -replace '\\"', '"' -replace '\\\\', '\'
    if ([IO.File]::Exists($f)) { [void][IO.Directory]::CreateDirectory($t); [IO.File]::Move($f, (Join-Path $t ([IO.Path]::GetFileName($f)))) }
}
exit 0