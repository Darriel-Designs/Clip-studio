# The words on the Recordings, Found clips and Library pages are true on the machine they run on (M7, 11-29). The name of the place a delete goes ('the Recycle Bin' on
# Windows, 'the Trash' on a Mac, Platform.ps1:315-318) comes from the server ONCE (Machine.Bin on /api/home, Bin on /api/review and /api/library/finished); the page uses it
# when it is sent and today's word when it is not, and the page code has no "if mac" of its own. Read-only: it reads the three page files and the model files as text and
# runs `node --check` on each page (no server, no browser, nothing written). Run on its own under both hosts:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Words-Tests.ps1
#     D:\Tools\pwsh7\7.7.0\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File Tests\Web-Words-Tests.ps1
# ASCII-only source.
$wwAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($wwAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0; $script:skipNotes = @()
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name -- $($_.Exception.Message)" } }
    function Skip([string]$why) { $script:skipNotes += $why; Write-Output "  SKIPPED  $why" }
}
Write-Output "The pages' words are true on the machine (PowerShell $($PSVersionTable.PSVersion)):"

$wwPages = [ordered]@{
    home    = @{ File = (Join-Path $root 'Web\pages\home\page.js');    Read = 'd.Machine.Bin'; Default = "var binWord = 'the Recycle Bin';" }
    review  = @{ File = (Join-Path $root 'Web\pages\review\page.js');  Read = 'd.Bin';         Default = "var binWord = 'the Recycle Bin';" }
    library = @{ File = (Join-Path $root 'Web\pages\library\page.js'); Read = 'd.Bin';         Default = "var binWord = 'the bin';" }
}
foreach ($k in $wwPages.Keys) {
    $p = $wwPages[$k]; $src = [IO.File]::ReadAllText($p.File)
    # a line that is only a comment is not a word the person reads
    $code = (($src -split "`r?`n") | ForEach-Object { $_ -replace '^\s*//.*$', '' }) -join "`n"
    Check "$k page: the delete place's word has ONE default, the one it says today" { ([regex]::Matches($src, [regex]::Escape($p.Default))).Count -eq 1 }
    Check "$k page: it uses the server's word when one is sent ($($p.Read))" { $src.Contains($p.Read) -and $src.Contains('binWord = String(' + $p.Read + ')') }
    Check "$k page: 'Recycle Bin' is written nowhere but in the default" { ([regex]::Matches($code, 'Recycle Bin')).Count -eq $(if ($k -eq 'library') { 0 } else { 1 }) }
    Check "$k page: no other word for the place is written in a message ('the bin' only as the library's default)" { ([regex]::Matches($code, '(?i)\bthe bin\b')).Count -eq $(if ($k -eq 'library') { 1 } else { 0 }) }
    Check "$k page: no second 'if mac' (no platform sniffing in the page)" { $code -notmatch '(?i)navigator\.(platform|userAgent|userAgentData)|\bdarwin\b|\bwin32\b|\bisMac\b|\bisWindows\b|/mac/i|macintosh' }
    Check "$k page: no 'this PC', no Explorer, no Windows path or drive letter in what it says" { $code -notmatch 'this PC|Explorer|[A-Za-z]:\\|%[A-Z]+%' }
}
Check 'the delete tip is rebuilt from the word (the three pages)' {
    foreach ($k in $wwPages.Keys) { $s = [IO.File]::ReadAllText($wwPages[$k].File); if ($s -notmatch 'ui\.tip\([A-Za-z.]*(button|del)[A-Za-z.]*, delTip\(\)\)') { throw "$k does not rebuild its tip" } }
    $true
}
$wwNode = Get-Command node -ErrorAction SilentlyContinue
if (-not $wwNode) { Skip 'node --check of the three pages: node is not on this PC' }
else {
    foreach ($k in $wwPages.Keys) { Check "$k page: node --check finds no syntax error" { $o = & $wwNode.Source --check $wwPages[$k].File 2>&1; if ($LASTEXITCODE -ne 0) { throw ([string]($o -join ' ')) }; $true } }
}
# the server's half: until M3/M4 are joined the models do not send the word, and the pages say today's words. Once they do, it must come from ONE place.
$wwModel = @{ home = 'Home-Model.ps1'; review = 'Review-Model.ps1'; library = 'Library-Model.ps1' }
foreach ($k in $wwModel.Keys) {
    $mf = Join-Path $root $wwModel[$k]; $route = Join-Path $root "Routes\$k.ps1"
    $sends = ((Test-Path -LiteralPath $mf) -and ([IO.File]::ReadAllText($mf) -match '\bBin\s*=')) -or ((Test-Path -LiteralPath $route) -and ([IO.File]::ReadAllText($route) -match '\bBin\s*='))
    if ($sends) {
        Check "${k}: the server's word for the place comes from Platform.ps1, not a second if-Windows" { $t = [IO.File]::ReadAllText($mf) + [IO.File]::ReadAllText($route); $t -match '\bBin\s*=\s*\(?\s*Get-Clip\w*Bin\w*' }
    } else { Skip "${k}: the server does not send the delete place's word yet (FORGE's one line is in the M7 report); the page says today's word" }
}

if ($wwAlone) {
    Write-Output ''
    Write-Output "$($script:pass) passed, $($script:fail) failed.$(if ($script:skipNotes.Count) { " SKIPPED: $($script:skipNotes.Count)" })"
    exit $(if ($script:fail) { 1 } else { 0 })
}
