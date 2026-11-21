# Clip Studio's own checks. Run this after any change:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Run-Tests.ps1
# It makes no clips and changes none of your files. Exit code 0 = everything passed.
# ASCII-only source.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$script:pass = 0; $script:fail = 0
function Check([string]$name, [scriptblock]$test) {
    try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" }
    catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" }
}
function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }

$live = @(Get-ChildItem $root -Filter *.ps1 -File) + @(Get-ChildItem (Join-Path $root 'Tests') -Filter *.ps1 -File)
Write-Output "Every script ($($live.Count)):"
foreach ($f in $live) {
    Check "$($f.Name) has no syntax errors" { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$e); if ($e.Count) { throw "line $($e[0].Extent.StartLineNumber): $($e[0].Message)" } }
    Check "$($f.Name) is plain ASCII (Windows PowerShell misreads anything else)" { $n = 0; foreach ($line in [IO.File]::ReadAllLines($f.FullName)) { $n++; if ($line -match '[^\x00-\x7F]') { throw "line $n" } } }
}

. (Join-Path $root 'Common.ps1'); . (Join-Path $root 'Caption-Styles.ps1'); . (Join-Path $root 'Hook-Cover.ps1')

Write-Output 'Saving files:'
$tmp = Join-Path $env:TEMP ("clipstudio-test-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $tmp | Out-Null
Check 'a new file is written' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":1}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":1}' }
Check 'an existing file is replaced' { Save-TextSafe (Join-Path $tmp 'a.json') '{"n":2}'; Equal ([IO.File]::ReadAllText((Join-Path $tmp 'a.json'))) '{"n":2}' }
Check 'no side files are left behind' { Equal (@(Get-ChildItem $tmp -Filter *.tmp).Count) 0 }
Check 'the file has no byte-order mark' { Equal ([IO.File]::ReadAllBytes((Join-Path $tmp 'a.json'))[0]) 123 }

Write-Output 'Captions:'
Check 'subtitle time is written to the hundredth' { Equal (ConvertTo-AssTime 75.239) '0:01:15.24' }
Check 'subtitle time never goes below zero' { Equal (ConvertTo-AssTime -3) '0:00:00.00' }
Check 'braces cannot break out of a caption' { Equal (ConvertTo-AssText 'a {b} c') 'a (b) c' }
Check 'a subtitle file is read into timed lines' {
    $srt = Join-Path $tmp 't.srt'; [IO.File]::WriteAllText($srt, "1`n00:00:01,000 --> 00:00:02,500`nHello there`n`n2`n00:00:03,000 --> 00:00:04,000`nSecond line`n")
    $c = Read-Srt $srt; Equal $c.Count 2; Equal $c[0].Text 'Hello there'; Equal $c[0].End 2.5 }
Check 'a subtitle file is produced with the headline and a caption' {
    $ass = Join-Path $tmp 't.ass'; New-AssFile -OutPath $ass -Cues @([pscustomobject]@{ Start = 1; End = 2; Text = 'hi' }) -W 1080 -H 1920 -Hook 'Title'
    $t = [IO.File]::ReadAllText($ass); if ($t -notmatch 'Dialogue: 1,.*Title' -or $t -notmatch 'Dialogue: 0,.*hi') { throw 'lines missing' } }

Write-Output 'Hook cover:'
Check 'CAPITALS become the punch words' { if ((ConvertTo-HookHtml 'sold it for SIX BANDS') -notmatch '<b>SIX BANDS</b>') { throw 'not highlighted' } }
Check 'names like GTA are not treated as punch words' { if ((ConvertTo-HookHtml 'scooter in GTA 6') -match '<b>') { throw 'GTA was highlighted' } }
Check '*stars* mark a punch phrase' { if ((ConvertTo-HookHtml 'took *her scooter* away') -notmatch '<b>her scooter</b>') { throw 'not highlighted' } }
Check 'a title cannot inject markup' { if ((ConvertTo-HookHtml 'a <script> b') -match '<script>') { throw 'markup got through' } }
Check 'emoji are wrapped for sticker drawing' { $sk = [char]::ConvertFromUtf32(0x1F480); if ((ConvertTo-HookHtml "dead $sk") -notmatch '<span class="e">') { throw 'emoji not wrapped' } }
Check 'long headlines step down in size' { $b = Get-BrandDefaults; if ((Get-HookFontSize ('x' * 80) $b) -ge (Get-HookFontSize 'short' $b)) { throw 'no step down' } }
Check 'the default position survives the profile-page crop' { $b = Get-BrandDefaults; $m = Get-HookCoverMargin 1920 $b; if ($m -lt 240) { throw "starts at $m, the crop removes the top 240" } }
Check 'brand colours that are not colours fall back to the defaults' {
    $bf = Join-Path $tmp 'brand.json'; [IO.File]::WriteAllText($bf, '{"block":"red; }","size":"ENORMOUS"}'); $old = $script:BrandFile; $script:BrandFile = $bf
    try { $b = Get-Brand; Equal $b.block '#FFFFFF'; Equal $b.size 'L' } finally { $script:BrandFile = $old } }
Check 'the cover is added to a finished graph exactly once' { $g = Add-HookCoverToGraph '[0:v]scale=1080:1920[v]' 'work/x.png' 300 1920 0 3 8 326 -OnFirstFrame; if (([regex]::Matches($g, '\[v\]')).Count -ne 1 -or $g -notmatch 'overlay') { throw $g } }
Check 'a graph with no finished picture is left alone' { Equal (Add-HookCoverToGraph '[0:v]scale=2:2[x]' 'work/x.png' 300 1920 0 3 8 326) '[0:v]scale=2:2[x]' }

Write-Output 'Socials:'
Check 'two platforms with one handle share it on the tag' {
    $o = @{ show = 'end'; seconds = 4; position = 'bottom'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = 'B21'; Twitch = 'B21'; Kick = ''; X = '' } }
    $tag = Get-SocialTagAss $o; if (([regex]::Matches($tag, 'B21')).Count -ne 1) { throw 'handle repeated' } }
Check 'the tag is forced onto one line' { $o = @{ show = 'end'; lead = 'Follow'; other = ''; handles = @{ TikTok = 'A'; Instagram = ''; YouTube = ''; Twitch = ''; Kick = ''; X = '' } }; if ((Get-SocialTagAss $o) -notmatch '\\q2') { throw 'can wrap' } }

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ''
Write-Output "$($script:pass) passed, $($script:fail) failed."
exit $(if ($script:fail) { 1 } else { 0 })
