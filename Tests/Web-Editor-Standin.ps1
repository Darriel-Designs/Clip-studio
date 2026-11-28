# TEST ONLY: stands in for Change-Clip.ps1 when the web server runs with -Seam 'StandIn=Change-Clip.ps1>Tests/Web-Editor-Standin.ps1' (the jobs "make" and "ask" of Routes\editor.ps1).
# It takes the same arguments, writes one
# JSON line saying what it was asked (to CLIPSTUDIO_WEB_EDITOR_RECORD, when set), waits CLIPSTUDIO_WEB_EDITOR_SLEEP seconds, and writes the result file Change-Clip.ps1
# would write. It changes no clip, asks no AI and renders nothing. ASCII-only source.
param([string]$File, [string]$Ask, [string]$ResultFile, [switch]$Undo, [switch]$Remake, [string]$EditsFile,
      [double]$StartSecond = -99999, [double]$EndSecond = -99999)
# Previous version (-Undo) calls no AI and makes nothing new: it runs the real Change-Clip.ps1, beside the app, with the same arguments, and exits with its code.
if ($Undo) { & (Join-Path (Split-Path $PSScriptRoot -Parent) 'Change-Clip.ps1') @PSBoundParameters; exit $LASTEXITCODE }
$utf8 = New-Object Text.UTF8Encoding($false)
$edits = $null; if ($EditsFile -and (Test-Path -LiteralPath $EditsFile)) { $edits = [IO.File]::ReadAllText($EditsFile) | ConvertFrom-Json }
$rec = [ordered]@{ file = $File; ask = $Ask; undo = [bool]$Undo; remake = [bool]$Remake; edits = $edits
    start = $(if ($StartSecond -gt -99998) { $StartSecond } else { $null }); end = $(if ($EndSecond -gt -99998) { $EndSecond } else { $null }) }
if ($env:CLIPSTUDIO_WEB_EDITOR_RECORD) { [IO.File]::AppendAllText($env:CLIPSTUDIO_WEB_EDITOR_RECORD, (ConvertTo-Json $rec -Depth 8 -Compress) + "`n", $utf8) }
$sec = 0.0; [void][double]::TryParse([string]$env:CLIPSTUDIO_WEB_EDITOR_SLEEP, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
if ($sec -gt 0) { Start-Sleep -Milliseconds ([int]([Math]::Min(60, $sec) * 1000)) }
$fail = ($env:CLIPSTUDIO_WEB_EDITOR_FAIL -eq '1')
$r = [ordered]@{ ok = -not $fail; summary = $(if ($fail) { 'The test stand-in was told to fail. Nothing was changed.' } elseif ($Ask) { 'The test stand-in read the markers. Nothing was changed.' } else { 'The test stand-in made nothing. Nothing was changed.' }); cannot = ''; file = $File; how = 'the test stand-in' }
if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json $r), $utf8) }
exit $(if ($fail) { 1 } else { 0 })
