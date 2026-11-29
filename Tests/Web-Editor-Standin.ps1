# TEST ONLY: stands in for Change-Clip.ps1 when the web server runs with -Seam 'StandIn=Change-Clip.ps1>Tests/Web-Editor-Standin.ps1' (the jobs "make" and "ask" of Routes\editor.ps1).
# It takes the same arguments, writes one
# JSON line saying what it was asked (to CLIPSTUDIO_WEB_EDITOR_RECORD, when set), waits CLIPSTUDIO_WEB_EDITOR_SLEEP seconds, and writes the result file Change-Clip.ps1
# would write. It changes no clip, asks no AI and renders nothing. It takes -StopFile as the clip maker's scripts are to (engine piece P3): while it waits it looks for that
# file every 100 ms, and when it is there it ends at once, writes "Stopped." as its result and notes it in "<CLIPSTUDIO_WEB_EDITOR_RECORD>.stopped". ASCII-only source.
param([string]$File, [string]$Ask, [string]$ResultFile, [switch]$Undo, [switch]$Remake, [string]$EditsFile,
      [double]$StartSecond = -99999, [double]$EndSecond = -99999, [string]$StopFile)
# Previous version (-Undo) calls no AI and makes nothing new: it runs the real Change-Clip.ps1, beside the app, with the same arguments, and exits with its code.
# (The real script takes no -StopFile yet, so that one is not passed on.)
if ($Undo) { [void]$PSBoundParameters.Remove('StopFile'); & (Join-Path (Split-Path $PSScriptRoot -Parent) 'Change-Clip.ps1') @PSBoundParameters; exit $LASTEXITCODE }
$utf8 = New-Object Text.UTF8Encoding($false)
$edits = $null; if ($EditsFile -and (Test-Path -LiteralPath $EditsFile)) { $edits = [IO.File]::ReadAllText($EditsFile) | ConvertFrom-Json }
$rec = [ordered]@{ file = $File; ask = $Ask; undo = [bool]$Undo; remake = [bool]$Remake; edits = $edits
    start = $(if ($StartSecond -gt -99998) { $StartSecond } else { $null }); end = $(if ($EndSecond -gt -99998) { $EndSecond } else { $null }); stopFile = $StopFile }
if ($env:CLIPSTUDIO_WEB_EDITOR_RECORD) { [IO.File]::AppendAllText($env:CLIPSTUDIO_WEB_EDITOR_RECORD, (ConvertTo-Json $rec -Depth 8 -Compress) + "`n", $utf8) }
$sec = 0.0; [void][double]::TryParse([string]$env:CLIPSTUDIO_WEB_EDITOR_SLEEP, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
$until = [DateTime]::UtcNow.AddSeconds([Math]::Min(60, [Math]::Max(0, $sec)))
while ([DateTime]::UtcNow -lt $until) {
    if ($StopFile -and [IO.File]::Exists($StopFile)) {
        if ($env:CLIPSTUDIO_WEB_EDITOR_RECORD) { [IO.File]::AppendAllText("$($env:CLIPSTUDIO_WEB_EDITOR_RECORD).stopped", $StopFile + "`n", $utf8) }
        if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json ([ordered]@{ ok = $false; summary = 'Stopped. Nothing more was changed.'; cannot = ''; file = $File; how = 'the test stand-in' })), $utf8) }
        exit 1
    }
    Start-Sleep -Milliseconds 100
}
$fail = ($env:CLIPSTUDIO_WEB_EDITOR_FAIL -eq '1')
$r = [ordered]@{ ok = -not $fail; summary = $(if ($fail) { 'The test stand-in was told to fail. Nothing was changed.' } elseif ($Ask) { 'The test stand-in read the markers. Nothing was changed.' } else { 'The test stand-in made nothing. Nothing was changed.' }); cannot = ''; file = $File; how = 'the test stand-in' }
if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json $r), $utf8) }
exit $(if ($fail) { 1 } else { 0 })
