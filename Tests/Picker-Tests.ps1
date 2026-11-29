# The look picker (11-27, his word W-0578): a small window when Clip Studio opens, the same cards in Settings, one key for the pick ("skin") and one for the question ("askSkin").
# Run by Tests\Run-Tests.ps1, which dot-sources this file: it uses that file's Check, Equal and $root. Not meant to be run by itself.
# Everything here is made up: the settings are temp files, a window is built and never shown, nothing waits for a click. ASCII-only source.
Write-Output 'Look picker:'
if ($PSVersionTable.PSVersion.Major -ge 6 -and -not $IsWindows) { $p14Why = "$([IO.Path]::GetFileName($PSCommandPath)): the old Windows screens (WPF) are the Windows app; this machine has no WPF"; if (Get-Command Skip -ErrorAction SilentlyContinue) { Skip $p14Why } else { Write-Output "  SKIPPED  $p14Why" }; return }      # P14 (J2, 11-29): off Windows this file is skipped, never failed
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
if (-not (Get-Command Get-ClipTheme -ErrorAction SilentlyContinue)) { . (Join-Path $root 'Theme.ps1') }
. (Join-Path $root 'Skin-Picker.ps1')

$pkDir = Join-Path (Get-ClipTempDir) ('clipstudio-picker-' + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $pkDir | Out-Null
$pkOldFile = $script:SettingsFile; $pkOldLight = $env:CLIPSTUDIO_LIGHT
function Use-PickerSettings([string]$json) { $f = Join-Path $pkDir ([Guid]::NewGuid().ToString('N') + '.json'); if ($null -ne $json) { [IO.File]::WriteAllText($f, $json) }; $script:SettingsFile = $f; return $f }

Check 'the picker offers Control room, studio, violet, violet and gold, violet and peach and forest, and every one is a look the theme knows' {
    Equal ((Get-SkinNames) -join ',') 'controlroom,studio,violet,violetgold,violetpeach,forest'
    foreach ($n in (Get-SkinNames)) { if (-not $script:ClipSkins.ContainsKey($n)) { throw "$n is offered but Theme.ps1 has no such look" } }
}
Check 'the saved pick is read; a missing file, a missing key, an empty one or a name that is no look gives the default look, Control room (round G2)' {
    try {
        Equal (Get-SkinPick (Use-PickerSettings '{"skin":"forest"}')) 'forest'
        Equal (Get-SkinPick (Use-PickerSettings '{"skin":"VIOLETGOLD"}')) 'violetgold'
        Equal (Get-SkinPick (Use-PickerSettings '{"skin":"nonsense"}')) 'controlroom'
        Equal (Get-SkinPick (Use-PickerSettings '{"skin":""}')) 'controlroom'
        Equal (Get-SkinPick (Use-PickerSettings '{"captions":true}')) 'controlroom'
        Equal (Get-SkinPick (Join-Path $pkDir 'there-is-no-such-file.json')) 'controlroom'
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'a bad "skin" value draws the app in the default look (the theme falls back too, so the picker and the app agree)' {
    $old = $env:CLIPSTUDIO_SKIN
    try { $env:CLIPSTUDIO_SKIN = ''; Equal (Get-ClipTheme 'nonsense').Skin 'controlroom'; Equal (Get-ClipTheme '').Skin (Get-ClipTheme).Skin } finally { if ($null -eq $old) { Remove-Item Env:\CLIPSTUDIO_SKIN -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_SKIN = $old } }
}
Check 'the question is asked unless askSkin is false' {
    try {
        Equal (Get-SkinAsk (Use-PickerSettings '{}')) 'True'
        Equal (Get-SkinAsk (Use-PickerSettings '{"askSkin":true}')) 'True'
        Equal (Get-SkinAsk (Use-PickerSettings '{"askSkin":false}')) 'False'
        Equal (Get-SkinAsk (Join-Path $pkDir 'there-is-no-such-file.json')) 'True'
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'the pick lives under one key and the question under one more, and every other setting is kept' {
    try {
        $f = Use-PickerSettings '{"captions":false,"hookText":"Hi","cam":{"x":1,"y":2,"w":3,"h":4}}'
        if (-not (Save-SkinChoice 'forest' $false)) { throw 'a real look was refused' }
        $j = Get-Content $f -Raw | ConvertFrom-Json
        Equal $j.skin 'forest'; Equal $j.askSkin 'False'; Equal $j.captions 'False'; Equal $j.hookText 'Hi'; Equal $j.cam.w 3
        Equal (($j.PSObject.Properties.Name | Sort-Object) -join ',') 'askSkin,cam,captions,hookText,skin'
        [void](Save-SkinChoice '' $true); $j = Get-Content $f -Raw | ConvertFrom-Json; Equal $j.skin 'forest'; Equal $j.askSkin 'True'
        [void](Save-SkinChoice 'violet' $null); $j = Get-Content $f -Raw | ConvertFrom-Json; Equal $j.skin 'violet'; Equal $j.askSkin 'True'
        Equal (@(Get-ChildItem $pkDir -Filter *.tmp).Count) 0
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'a name that is no look is refused and nothing is written' {
    try {
        $f = Use-PickerSettings '{"skin":"violet"}'; $before = [IO.File]::ReadAllText($f)
        Equal (Save-SkinChoice 'nonsense' $false) 'False'; Equal ([IO.File]::ReadAllText($f)) $before
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'nothing asks under -Preview, under a picture''s CLIPSTUDIO_SKIN, right after a restart that was the choice, or when ticked off' {
    Equal (Test-SkinPickerWanted $false $false '' $true) 'True'
    Equal (Test-SkinPickerWanted $true $false '' $true) 'False'
    Equal (Test-SkinPickerWanted $false $true '' $true) 'False'
    Equal (Test-SkinPickerWanted $false $false 'forest' $true) 'False'
    Equal (Test-SkinPickerWanted $false $false '' $false) 'False'
}
Check '"Don''t ask me" is remembered: ticked in the picker it saves askSkin false and the next opening does not ask' {
    try {
        $f = Use-PickerSettings '{}'
        Equal (Test-SkinPickerWanted $false $false '' (Get-SkinAsk)) 'True'
        $r = Get-SkinKeyResult 'Return' 'violetpeach' $true; Equal (Save-SkinPickerResult $r) 'violetpeach'
        Equal (Get-SkinAsk) 'False'; Equal (Test-SkinPickerWanted $false $false '' (Get-SkinAsk)) 'False'
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'Enter opens in the look that is selected, Esc keeps the last pick and saves nothing, any other key does nothing' {
    try {
        $f = Use-PickerSettings '{"skin":"violet","askSkin":true}'; $before = [IO.File]::ReadAllText($f)
        $e = Get-SkinKeyResult 'Escape' 'forest' $true
        Equal $e.Action 'keep'; Equal (Save-SkinPickerResult $e) 'violet'; Equal ([IO.File]::ReadAllText($f)) $before
        Equal (Save-SkinPickerResult $null) 'violet'; Equal ([IO.File]::ReadAllText($f)) $before
        if (Get-SkinKeyResult 'Tab' 'forest' $false) { throw 'Tab did something' }
        if (Get-SkinKeyResult 'Space' 'forest' $false) { throw 'Space did something' }
        $o = Get-SkinKeyResult 'Return' 'forest' $false; Equal $o.Action 'open'; Equal $o.Skin 'forest'; Equal $o.Ask 'True'
        Equal (Save-SkinPickerResult $o) 'forest'; Equal (Get-SkinAsk) 'True'
        $o = Get-SkinKeyResult 'Enter' 'violetgold' $true; Equal $o.Ask 'False'
    } finally { $script:SettingsFile = $pkOldFile }
}
Check 'the opening window is built with six cards, the last pick selected and the tick as saved, and building it shows nothing' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $w = New-SkinPickerWindow (Get-ClipTheme 'violet') 'violetgold' $true
        if ($w.IsVisible) { throw 'the window was shown' }
        Equal $script:SkinPickCards.Count 6
        Equal ((@($script:SkinPickCards | ForEach-Object { [string]$_.Tag })) -join ',') 'controlroom,studio,violet,violetgold,violetpeach,forest'
        Equal (@($script:SkinPickCards | Where-Object { $_.IsChecked }).Count) 1
        Equal (Get-SkinPickerSelected) 'violetgold'
        Equal ([bool]$w.FindName('DontAsk').IsChecked) 'True'
        $w2 = New-SkinPickerWindow (Get-ClipTheme 'forest') 'forest' $false; Equal (Get-SkinPickerSelected) 'forest'; Equal ([bool]$w2.FindName('DontAsk').IsChecked) 'False'
    } finally { if ($null -eq $pkOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $pkOldLight } }
}
Check 'closing the window carries the answer out (a click or Enter opens the look, Esc keeps the last one)' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $f = Use-PickerSettings '{"skin":"violet"}'
        $w = New-SkinPickerWindow (Get-ClipTheme 'violet') 'violet' $false
        Close-SkinPicker (Get-SkinKeyResult 'Escape' 'forest' $false); Equal $w.Tag.Action 'keep'; Equal (Save-SkinPickerResult $w.Tag) 'violet'
        $w = New-SkinPickerWindow (Get-ClipTheme 'violet') 'violet' $false
        Close-SkinPicker (Get-SkinKeyResult 'Enter' 'forest' $false); Equal $w.Tag.Skin 'forest'; Equal (Save-SkinPickerResult $w.Tag) 'forest'
        Equal (Get-SkinPick) 'forest'
    } finally { $script:SettingsFile = $pkOldFile; if ($null -eq $pkOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $pkOldLight } }
}
Check 'each mini is drawn from its own look''s values, so no two look the same' {
    $env:CLIPSTUDIO_LIGHT = '0'
    try {
        $seen = @{}
        foreach ($n in (Get-SkinNames)) {
            $t = Get-ClipTheme $n; $x = Get-SkinMiniXaml $t
            foreach ($k in 'Top', 'Group', 'Main', 'MainText', 'On', 'Accent', 'Text') { if ($x -notlike "*$($t[$k])*") { throw "$n : the mini does not use $k ($($t[$k]))" } }
            if ($seen.ContainsKey($x)) { throw "$n looks the same as $($seen[$x])" }; $seen[$x] = $n
            [void][Windows.Markup.XamlReader]::Parse("<Canvas xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' Width='200' Height='124'>$x</Canvas>")
        }
    } finally { if ($null -eq $pkOldLight) { Remove-Item Env:\CLIPSTUDIO_LIGHT -ErrorAction SilentlyContinue } else { $env:CLIPSTUDIO_LIGHT = $pkOldLight } }
}
Check 'Home asks only after the one-window lock, never under -Preview, and a restart waits for the old window so there are never two' {
    $h = [IO.File]::ReadAllText((Join-Path $root 'Clip-Home.ps1'))
    $lock = $h.IndexOf("New-Object Threading.Mutex(`$true, 'ClipStudioHomeWindow'"); $ask = $h.IndexOf('Test-SkinPickerWanted ([bool]$Preview)'); $theme = $h.IndexOf('$c = Get-ClipTheme; $light')
    if ($lock -lt 0 -or $ask -lt $lock) { throw 'the picker is asked before the one-window lock' }
    if ($theme -lt $ask) { throw 'the theme is read before the picker has answered (a flash of the wrong look)' }
    $wait = $h.IndexOf('if ($AfterPid -gt 0)'); if ($wait -lt 0 -or $wait -gt $lock) { throw 'a restart does not wait for the old window before taking the lock' }
    if ($h -notmatch '-SkipSkinPick -AfterPid \$PID') { throw 'a restart does not pass -SkipSkinPick and -AfterPid' }
    if ($h -notmatch "if \(\`$want -eq 'restart-look'\)") { throw 'Home does not answer the restart note' }
}
Check 'Settings has the same picker: the cards, the tick, and the button that says it restarts Clip Studio' {
    $s = [IO.File]::ReadAllText((Join-Path $root 'Clip-Settings.glass.ps1'))
    foreach ($n in 'LookCards', 'LookDontAsk', 'LookUse', 'LookNote') { if ($s -notmatch "x:Name=`"$n`"") { throw "Settings has no $n" } }
    if ($s -notmatch 'Content="Use this look \(restarts Clip Studio\)"') { throw 'the button does not say it restarts Clip Studio' }
    if ($s -notmatch "'restart-look'") { throw 'the button does not ask Home to restart' }
    if ($s -notmatch 'New-SkinCards') { throw 'Settings does not draw the shared cards' }
}

$script:SettingsFile = $pkOldFile
Remove-Item $pkDir -Recurse -Force -ErrorAction SilentlyContinue
