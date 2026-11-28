# The one place Clip Studio's look is defined: colours, sizes, and the shared controls every page uses.
# A page does:
#     . (Join-Path $PSScriptRoot 'Theme.ps1'); $c = Get-ClipTheme
#     <Window.Resources>$(Get-ClipThemeXaml $c)</Window.Resources>
# and never types a colour of its own. To change how the whole app looks, change this file only.
#
# The rules the look follows (keep to them when adding a page):
#   Spacing   4, 8, 12, 16, 24, 32 only
#   Type      12 small, 14 body, 17 section, 24 page title; typefaces come from $c.Font, $c.FontDisplay, $c.FontBrand
#   Corners   8 fields, 12 panels, full round buttons, 16 the window
#   Buttons   one height (40), or 32 in a toolbar (PillS, BlueS, RedS); ONE accent button per page, the next thing to do; red only for destroying
#   Icons     Segoe Fluent Icons on every action button, set with Tag="&#x....;"
#   Colour    the accent is for the next action and for "on"; green is only for "ready" and "new"
# ASCII-only source.

$script:ClipSkins = @{
    # name = @{ dark = @{...}; light = @{...} }   only the accent family differs between skins
    studio = @{ Accent = '#FF6D4AFF'; AccentHover = '#FF8266FF'; AccentText = '#FFFFFFFF'; Focus = '#FF9D86FF'; SelDark = '#FF2B2744'; SelLight = '#FFE9E4FF' }
    ocean  = @{ Accent = '#FF0A6BEB'; AccentHover = '#FF2F86F5'; AccentText = '#FFFFFFFF'; Focus = '#FF6FB1FF'; SelDark = '#FF1D2C45'; SelLight = '#FFDCEBFF' }
    volt   = @{ Accent = '#FFC8FF2E'; AccentHover = '#FFD8FF66'; AccentText = '#FF10130A'; Focus = '#FFE4FF94'; SelDark = '#FF2B3314'; SelLight = '#FFEFFBC8' }
    # Three looks that carry their own whole DARK palette (Pal), not only an accent (his words 11-27, W-0561 to W-0565). They are always dark:
    # Windows light mode does not change them. Roles beyond the studio set (each equals Accent in studio, ocean and volt, so nothing there moves):
    #   Main = the one main-action button       On = the quiet tone of an "on" thing (switch, tick, done, a chip, the logo tile)
    #   Accent stays "the selected thing"       Thumb = the scrollbar thumb      GradMid = the OKLCH midpoint of a gradient, so its middle does not go grey
    # 60-30-10: the page and panels are the 60 and 30 (greys tinted about 4 percent toward the hue, raised surfaces a little lighter, borders 12 percent white),
    # the 10 is Main and Accent. Lightness (HSL): page 13, cards 15, tab bars 17, menus and buttons 19.
    violet = @{ Look = 'calm'; Accent = '#FF6D4AFF'; AccentHover = '#FF8266FF'; AccentText = '#FFFFFFFF'; Focus = '#FF9D86FF'; SelDark = '#FF2B2743'; SelLight = '#FF2B2743'
        On = '#FF625DAB'; OnText = '#FFFFFFFF'; GradMid = '#FF7759FF'
        Pal = @{ Top = '#FF1E1F24'; Bottom = '#FF1E1F24'; Text = '#FFF1F1F6'; Sub = '#FFAAAAB2'; Faint = '#FF9797A0'
            Group = '#FF242429'; Hair = '#1FFFFFFF'; Track = '#FF28292E'; SegOn = '#FF3A3B40'
            Field = '#FF191A1F'; FieldBorder = '#29FFFFFF'; Rim1 = '#1FFFFFFF'; Rim2 = '#1FFFFFFF'; Sheen = '#00FFFFFF'
            Sec = '#FF2D2E33'; SecBorder = '#1FFFFFFF'; SwitchOff = '#FF424248'; Stage = '#FF08080A'
            Good = '#FF61CB7C'; GoodText = '#FF06250F'; Bad = '#FFFE8B7F'; Warn = '#FFE1A536'; Thumb = '#47FFFFFF' } }
    violetgold = @{ Look = 'calm'; Accent = '#FF7856FD'; AccentHover = '#FF8A6EFF'; AccentText = '#FFFFFFFF'; Focus = '#FFAA99FF'; SelDark = '#FF2F2758'; SelLight = '#FF2F2758'
        Main = '#FFF4B93C'; MainHover = '#FFFFC758'; MainText = '#FF1B1405'; On = '#FF7856FD'; OnText = '#FFFFFFFF'; GradMid = '#FF8162FE'
        Pal = @{ Top = '#FF1A192A'; Bottom = '#FF1A192A'; Text = '#FFF1F1F7'; Sub = '#FFAAA9B7'; Faint = '#FF9797A4'
            Group = '#FF1F1E2F'; Hair = '#1FFFFFFF'; Track = '#FF242234'; SegOn = '#FF353447'
            Field = '#FF151425'; FieldBorder = '#29FFFFFF'; Rim1 = '#1FFFFFFF'; Rim2 = '#1FFFFFFF'; Sheen = '#00FFFFFF'
            Sec = '#FF282739'; SecBorder = '#1FFFFFFF'; SwitchOff = '#FF3C3B4F'; Stage = '#FF08080A'
            Good = '#FF61CB7C'; GoodText = '#FF06250F'; Bad = '#FFFE8B7F'; Warn = '#FFE1A536'; Thumb = '#47FFFFFF' } }
    violetpeach = @{ Look = 'calm'; Accent = '#FF7856FD'; AccentHover = '#FF8A6EFF'; AccentText = '#FFFFFFFF'; Focus = '#FFAA99FF'; SelDark = '#FF2F2758'; SelLight = '#FF2F2758'
        Main = '#FFFEB19D'; MainHover = '#FFFFC4B3'; MainText = '#FF2A1210'; On = '#FF7856FD'; OnText = '#FFFFFFFF'; GradMid = '#FF8162FE'
        Pal = @{ Top = '#FF1A192A'; Bottom = '#FF1A192A'; Text = '#FFF1F1F7'; Sub = '#FFAAA9B7'; Faint = '#FF9797A4'
            Group = '#FF1F1E2F'; Hair = '#1FFFFFFF'; Track = '#FF242234'; SegOn = '#FF353447'
            Field = '#FF151425'; FieldBorder = '#29FFFFFF'; Rim1 = '#1FFFFFFF'; Rim2 = '#1FFFFFFF'; Sheen = '#00FFFFFF'
            Sec = '#FF282739'; SecBorder = '#1FFFFFFF'; SwitchOff = '#FF3C3B4F'; Stage = '#FF08080A'
            Good = '#FF61CB7C'; GoodText = '#FF06250F'; Bad = '#FFFE8B7F'; Warn = '#FFE1A536'; Thumb = '#47FFFFFF' } }
    forest = @{ Look = 'forest'; Accent = '#FF00C987'; AccentHover = '#FF16DF9E'; AccentText = '#FF01281D'; Focus = '#FF77E3B7'; SelDark = '#FF014933'; SelLight = '#FF014933'
        Main = '#FFFFFFFF'; MainHover = '#FFE4F4EC'; MainText = '#FF01281D'; On = '#FF24A479'; OnText = '#FF01281D'; GradMid = '#FF0CD492'
        Pal = @{ Top = '#FF01281D'; Bottom = '#FF01281D'; Text = '#FFEBF7F1'; Sub = '#FFAAC5B8'; Faint = '#FF9AB1A6'
            Group = '#C80A3024'; Hair = '#1FFFFFFF'; Track = '#FF12372B'; SegOn = '#FF2B4F42'
            Field = '#FF002016'; FieldBorder = '#29FFFFFF'; Rim1 = '#1FFFFFFF'; Rim2 = '#1FFFFFFF'; Sheen = '#00FFFFFF'
            Sec = '#FF1A3F33'; SecBorder = '#1FFFFFFF'; SwitchOff = '#FF23483B'; Stage = '#FF08080A'
            Good = '#FF7AC869'; GoodText = '#FF06250F'; Bad = '#FFFE8B7F'; Warn = '#FFE1A536'; Thumb = '#47FFFFFF' } }
    # CONTROL ROOM (his pick W-0593, round G2): near-black, GOLD for the song and the one main action, RED only for a PREVIEW tally (Tally; Bad is the same red and is used
    # only by "needs you" and the destroying buttons), square edges (2 px at most), hairlines instead of cards (Group is the page colour; Hair draws the edge), no gradient,
    # no glow, no drop shadow. Depth is lightness (round G5a): page #0C0C0C (L 4.7), a raised surface #141414 (Group, L 7.8; Track and Sec #1A1A1A, L 10.2, are the hover and the wells), the menu's glass #202020 (L 12.5), all neutral;
    # every border is white at 12 percent (16 percent for a field), one alpha, not a grey per page. Sampled from clip-studio-check\control-room-glass-menu-2026-11-28.png: page #0C0C0C, panel #08090A, gold #FFB000, red #FF3B30, "you" grey #3A3F44,
    # chosen row #251E0D. Glass is the menu's fill. Warn and Focus are light greys on purpose: gold belongs to the song and the main action, so nothing else may look gold.
    controlroom = @{ Look = 'room'; Accent = '#FFFFB000'; AccentHover = '#FFFFC233'; AccentText = '#FF14100A'; Focus = '#FFD9DCDF'; SelDark = '#FF251E0D'; SelLight = '#FF251E0D'
        Main = '#FFFFB000'; MainHover = '#FFFFC233'; MainText = '#FF14100A'; On = '#FFB9BDC2'; OnText = '#FF0C0C0C'; Tally = '#FFFF3B30'; Glass = '#FF202020'
        Pal = @{ Top = '#FF0C0C0C'; Bottom = '#FF0C0C0C'; Text = '#FFF2F1EC'; Sub = '#FFA7ABB0'; Faint = '#FF8B9096'
            Group = '#FF141414'; Hair = '#1FFFFFFF'; Track = '#FF1A1A1A'; SegOn = '#FF3A3F44'; SelPage = '#FF1E2125'; SelEdge = '#FF8B9096'
            Field = '#FF080808'; FieldBorder = '#29FFFFFF'; Rim1 = '#1FFFFFFF'; Rim2 = '#1FFFFFFF'; Sheen = '#00FFFFFF'
            Sec = '#FF1A1A1A'; SecBorder = '#1EFFFFFF'; SwitchOff = '#FF3A3F44'; Stage = '#FF08090A'      # SecBorder (a chip's or a button's edge) is one step off Hair on purpose: Set-RoomPage knows a box by the Hair brush and flattens a box in a box, and a chip is not a box
            Good = '#FF3DD68C'; GoodText = '#FF06250F'; Bad = '#FFFF3B30'; Warn = '#FFC4C8CC'; Thumb = '#59FFFFFF' } }
}
# The look a fresh install wears, and what a missing, empty or unknown skin name falls back to.
$script:ClipDefaultSkin = 'controlroom'

# The colours, by job. Every page reads these names; none of them is a colour a page may type itself.
function Get-ClipTheme([string]$Skin) {
    if (-not $Skin) { $Skin = [string]$env:CLIPSTUDIO_SKIN }
    if (-not $Skin) {
        try { $f = Join-Path $PSScriptRoot 'settings.json'; if (Test-Path $f) { $j = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.skin) { $Skin = [string]$j.skin } } } catch { $Skin = '' }
    }
    if (-not $Skin -or -not $script:ClipSkins.ContainsKey($Skin.ToLower())) { $Skin = $script:ClipDefaultSkin }
    $a = $script:ClipSkins[$Skin.ToLower()]
    $light = $false
    try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { $light = $false }
    if ($env:CLIPSTUDIO_LIGHT) { $light = ($env:CLIPSTUDIO_LIGHT -eq '1') }     # lets a page be drawn in either mode without changing Windows
    if ($a.Pal) { $light = $false }                                              # violet, violetgold, violetpeach, forest and controlroom are dark looks, whatever Windows says
    if ($light) {
        $c = @{ Top = '#FFFFFFFF'; Bottom = '#FFF5F5F8'; Text = '#FF17171A'; Sub = '#FF5A5A66'; Faint = '#FF8B8B96'
                Group = '#FFF0F1F4'; Hair = '#FFE0E1E6'; Track = '#FFE6E7EC'; SegOn = '#FFFFFFFF'
                Field = '#FFFFFFFF'; FieldBorder = '#FFD3D4DB'; Rim1 = '#FFD9DAE0'; Rim2 = '#FFE6E7EC'; Sheen = '#00FFFFFF'
                Sec = '#FFE9EAEE'; SecBorder = '#FFD3D4DB'; Sel = $a.SelLight; SwitchOff = '#FFC9CAD2'; Stage = '#FF0B0B0D'
                Good = '#FF1E9E45'; GoodText = '#FFFFFFFF'; Bad = '#FFD92D20'; Warn = '#FFB86E00' }
    } else {
        $c = @{ Top = '#FF17171C'; Bottom = '#FF101014'; Text = '#FFF4F4F6'; Sub = '#FFA3A3AD'; Faint = '#FF74747E'
                Group = '#FF1D1D23'; Hair = '#FF2B2B33'; Track = '#FF26262D'; SegOn = '#FF3C3C47'
                Field = '#FF121216'; FieldBorder = '#FF34343D'; Rim1 = '#FF3A3A44'; Rim2 = '#FF26262D'; Sheen = '#00FFFFFF'
                Sec = '#FF2A2A32'; SecBorder = '#FF3A3A44'; Sel = $a.SelDark; SwitchOff = '#FF3C3C47'; Stage = '#FF08080A'
                Good = '#FF30D158'; GoodText = '#FF06250F'; Bad = '#FFFF6B61'; Warn = '#FFFFB020' }
    }
    if ($a.Pal) { foreach ($k in @($a.Pal.Keys)) { $c[$k] = $a.Pal[$k] } }
    $c.Accent = $a.Accent; $c.AccentHover = $a.AccentHover; $c.AccentText = $a.AccentText; $c.Focus = $a.Focus
    $c.Light = $light; $c.Skin = $Skin.ToLower()
    # The roles. A skin that names none of them gets the accent for all (studio, ocean, volt), which is exactly what the pages drew before the roles existed.
    $c.Main = $(if ($a.Main) { $a.Main } else { $c.Accent }); $c.MainHover = $(if ($a.MainHover) { $a.MainHover } else { $c.AccentHover }); $c.MainText = $(if ($a.MainText) { $a.MainText } else { $c.AccentText })
    $c.On = $(if ($a.On) { $a.On } else { $c.Accent }); $c.OnText = $(if ($a.OnText) { $a.OnText } else { $c.AccentText })
    $c.Thumb = $(if ($c.Thumb) { $c.Thumb } else { $c.SecBorder })
    $c.GradMid = $(if ($a.GradMid) { "<GradientStop Color=`"$($a.GradMid)`" Offset=`"0.5`"/>" } else { '' })
    $c.Calm = [bool]$a.Look; $c.Forest = ([string]$a.Look -eq 'forest')
    # Corners, sizes and the letters of the labels: the studio values, unless the forest look says otherwise (it is squarer, and its labels are small monospace capitals).
    $c.RPill = 20; $c.RFocus = 23; $c.RRound = 16; $c.RSeg = 8; $c.RGroup = 12; $c.RItem = 10; $c.RCard = 12; $c.RField = 8; $c.FsSmall = 12; $c.FsTitle = 24; $c.TitleWeight = 'SemiBold'; $c.RThumb = 8; $c.IcoSize = 15
    $c.FontMono = 'Cascadia Mono, Consolas'; $c.FontLabel = ''; $c.LabelSetter = ''
    if ($c.Calm) { $c.RSeg = 9; $c.RThumb = 6 }          # concentric: a tab inside a track of radius 11 to 13 with 3 px of padding is 8 to 10; a thumbnail inside a card of radius 12 with 6 px of padding is 6
    if ($c.Forest) { $c.RPill = 4; $c.RFocus = 7; $c.RRound = 4; $c.RSeg = 4; $c.RGroup = 6; $c.RItem = 5; $c.RCard = 6; $c.RField = 4; $c.FsSmall = 11; $c.FsTitle = 30; $c.TitleWeight = 'Bold'; $c.IcoSize = 13; $c.FontLabel = $c.FontMono; $c.LabelSetter = "<Setter Property=`"FontFamily`" Value=`"$($c.FontMono)`"/>" }
    if ($a.Look -eq 'room') {      # Control room: every corner 2 px or less, small labels in the monospace face, buttons and names in the condensed face
        $c.Room = $true; $c.Tally = $a.Tally; $c.Glass = $a.Glass
        $c.RPill = 2; $c.RFocus = 3; $c.RRound = 2; $c.RSeg = 2; $c.RGroup = 2; $c.RItem = 2; $c.RCard = 2; $c.RField = 2; $c.RThumb = 2
        $c.FsSmall = 11; $c.FsTitle = 32; $c.TitleWeight = 'Bold'; $c.IcoSize = 14
    }
    # A stage is the dark surface a clip or a cover is shown on. It is dark in both modes, so it has its own text colours.
    $c.StageText = '#FFF4F4F6'; $c.StageSub = '#FFA3A3AD'; $c.StageChip = '#FF1D1D23'
    # Typefaces. Text is the cut made for small sizes; Display is for 20 px and up; Brand is the wordmark.
    # Each falls back to the next name when a PC does not have it.
    $c.Font = 'Segoe UI Variable Text, Segoe UI'; $c.FontDisplay = 'Segoe UI Variable Display, Segoe UI'; $c.FontBrand = 'Archivo Black, Segoe UI Variable Display, Segoe UI'
    # Inter ships with the app in the Fonts folder (open licence, see Fonts\OFL.txt). When it is there it is the app's typeface.
    $fontDir = Join-Path $PSScriptRoot 'Fonts'
    if (Test-Path (Join-Path $fontDir 'Inter-Regular.ttf')) { $u = ([Uri]($fontDir + '\')).AbsoluteUri; $c.Font = "$u#Inter, $($c.Font)"; $c.FontDisplay = "$u#Inter, $($c.FontDisplay)" }
    if ($c.Room) {      # Control room type: Barlow Condensed for names, headings and buttons, JetBrains Mono for the small uppercase labels and the menu. Bundled in Fonts\ (open licence, OFL-*.txt); a PC that lacks the files gets Bahnschrift Condensed and Consolas.
        $cond = 'Bahnschrift Condensed, Bahnschrift, Segoe UI'; $mono = 'Consolas, Cascadia Mono'
        $fu = ([Uri]($fontDir + '\')).AbsoluteUri
        if (Test-Path (Join-Path $fontDir 'BarlowCondensed-Regular.ttf')) { $cond = "$fu#Barlow Condensed, $cond" }
        if (Test-Path -LiteralPath (Join-Path $fontDir 'JetBrainsMono[wght].ttf')) { $mono = "$fu#JetBrains Mono, $mono" }
        # WPF reads each Barlow Condensed weight as its own family from the folder: the regular file is "Barlow Condensed", the others are named by their weight. Body text is the regular,
        # headings and the wordmark the bold, buttons the semibold: each is a real file, so no weight is a regular face thickened by the machine.
        $fall = 'Bahnschrift Condensed, Bahnschrift, Segoe UI'; $bold = $cond; $semi = $cond
        if (Test-Path -LiteralPath (Join-Path $fontDir 'BarlowCondensed-Bold.ttf')) { $bold = "$fu#Barlow Condensed Bold, $fall" }
        if (Test-Path -LiteralPath (Join-Path $fontDir 'BarlowCondensed-SemiBold.ttf')) { $semi = "$fu#Barlow Condensed SemiBold, $fall" }
        $c.Font = $cond; $c.FontDisplay = $bold; $c.FontBrand = $bold; $c.FontButton = $semi
        $c.FontMono = $mono; $c.FontLabel = $mono; $c.LabelSetter = "<Setter Property=`"FontFamily`" Value=`"$mono`"/>"
    }
    # older names some windows still read
    $c.Bg = $c.Bottom; $c.Panel = $c.Group; $c.Border = $c.FieldBorder; $c.Chip = $c.Sec
    return $c
}

# What marks a chosen card, row or step on a page: the look's selected tone and its accent, except Control room, whose pages use a quiet grey fill and a grey edge (gold is for the song, the main action and the menu's page).
function Get-ClipSelFill([hashtable]$c) { if ($c.Room) { return $c.SelPage }; return $c.Sel }
function Get-ClipSelEdge([hashtable]$c) { if ($c.Room) { return $c.SelEdge }; return $c.Accent }
# The shared controls, as XAML to put inside <Window.Resources>. -Without names any a page still defines itself.
function Get-ClipThemeXaml([hashtable]$c, [string[]]$Without) {
    $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'
    $s = [ordered]@{}
    $s.Focus = @"
<Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="$($c.Focus)" BorderThickness="2" CornerRadius="$($c.RFocus)" Margin="-3" SnapsToDevicePixels="True"/></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="FocusBox"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="$($c.Focus)" BorderThickness="2" CornerRadius="$([Math]::Max(5, $c.RItem))" Margin="-2" SnapsToDevicePixels="True"/></ControlTemplate></Setter.Value></Setter></Style>
"@
    $headMargin = $(if ($c.Room) { '0,0,0,8' } else { '4,0,0,8' })      # Control room: a section label starts on the page's own left edge, the same as everything under it
    $labelFont = $(if ($c.FontLabel) { "<Setter Property=`"FontFamily`" Value=`"$($c.FontLabel)`"/>" } else { '' })
    $s.Head = "<Style x:Key=`"Head`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"$($c.FsSmall)`"/><Setter Property=`"FontWeight`" Value=`"SemiBold`"/>$labelFont<Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"Margin`" Value=`"$headMargin`"/></Style>"
    $s.Sub = "<Style x:Key=`"Sub`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"$($c.FsSmall)`"/>$labelFont<Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"TextWrapping`" Value=`"Wrap`"/></Style>"
    $s.Note = "<Style x:Key=`"Note`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"$($c.FsSmall)`"/>$labelFont<Setter Property=`"Foreground`" Value=`"$($c.Sub)`"/><Setter Property=`"TextWrapping`" Value=`"Wrap`"/><Setter Property=`"Margin`" Value=`"4,8,4,0`"/><Setter Property=`"LineHeight`" Value=`"17`"/></Style>"
    $s.Title = "<Style x:Key=`"Title`" TargetType=`"TextBlock`"><Setter Property=`"FontSize`" Value=`"$($c.FsTitle)`"/><Setter Property=`"FontFamily`" Value=`"$($c.FontDisplay)`"/><Setter Property=`"FontWeight`" Value=`"$($c.TitleWeight)`"/><Setter Property=`"Foreground`" Value=`"$($c.Text)`"/></Style>"
    $s.Group = "<Style x:Key=`"Group`" TargetType=`"Border`"><Setter Property=`"CornerRadius`" Value=`"$($c.RGroup)`"/><Setter Property=`"Background`" Value=`"$($c.Group)`"/><Setter Property=`"BorderBrush`" Value=`"$($c.Hair)`"/><Setter Property=`"BorderThickness`" Value=`"1`"/><Setter Property=`"Padding`" Value=`"16,12`"/></Style>"
    $s.Hair = "<Style x:Key=`"Hair`" TargetType=`"Border`"><Setter Property=`"Height`" Value=`"1`"/><Setter Property=`"Background`" Value=`"$($c.Hair)`"/></Style>"
    # Per-look pieces of the buttons. In studio, ocean and volt every one of these is empty, so the XAML is exactly what it was.
    $pillFont = $(if ($c.FontButton) { "<Setter Property=`"FontFamily`" Value=`"$($c.FontButton)`"/>" } elseif ($c.FontLabel) { "<Setter Property=`"FontFamily`" Value=`"$($c.FontLabel)`"/>" } else { '' })
    $pillBg = $c.Sec; $pillHover = '<Setter TargetName="b" Property="Opacity" Value="0.86"/>'
    if ($c.Room) { $pillBg = 'Transparent'; $pillHover = '<Setter TargetName="g" Property="Opacity" Value="0.72"/>' }      # Control room: a secondary button is a hairline on the page, not a filled box; the whole button dims under the pointer
    $pillArrow = ''; $pillMainTrigger = ''; $blueMain = ''
    if ($c.Forest) {      # the main action is a plain solid button with an arrow at its end: its Uid says "main", and the template shows the arrow
        $pillArrow = "`r`n        <TextBlock x:Name=`"arr`" Text=`"&#xE72A;`" FontFamily=`"$icon`" FontSize=`"13`" FontWeight=`"Normal`" VerticalAlignment=`"Center`" Margin=`"12,1,0,0`" Visibility=`"Collapsed`"/>"
        $pillMainTrigger = "`r`n      <Trigger Property=`"Uid`" Value=`"main`"><Setter TargetName=`"arr`" Property=`"Visibility`" Value=`"Visible`"/><Setter TargetName=`"ico`" Property=`"Visibility`" Value=`"Collapsed`"/></Trigger>"
        $blueMain = '<Setter Property="Uid" Value="main"/>'
    }
    $blueFx = $(if ($c.Calm) { '<Setter Property="Effect" Value="{x:Null}"/>' } else { "<Setter Property=`"Effect`"><Setter.Value><DropShadowEffect Color=`"$($c.Main)`" BlurRadius=`"18`" ShadowDepth=`"0`" Opacity=`"0.45`"/></Setter.Value></Setter>" })
    $s.Pill = @"
<Style x:Key="Pill" TargetType="Button">
  <Setter Property="Height" Value="40"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/>$pillFont<Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$pillBg"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Grid x:Name="g" RenderTransformOrigin="0.5,0.5">
      <Grid.RenderTransform><ScaleTransform ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
      <Border x:Name="b" CornerRadius="$($c.RPill)" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="12,0,12,1">
        <TextBlock x:Name="ico" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" FontFamily="$icon" FontSize="$($c.IcoSize)" FontWeight="Normal" VerticalAlignment="Center" Margin="0,1,6,0"/>
        <ContentPresenter VerticalAlignment="Center"/>$pillArrow
      </StackPanel>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="Tag" Value="{x:Null}"><Setter TargetName="ico" Property="Visibility" Value="Collapsed"/></Trigger>$pillMainTrigger
      <Trigger Property="IsMouseOver" Value="True">$pillHover</Trigger>
      <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.7"/><Setter TargetName="g" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.97" ScaleY="0.97"/></Setter.Value></Setter></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.38"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Btn" TargetType="Button" BasedOn="{StaticResource Pill}"/>
<Style x:Key="Blue" TargetType="Button" BasedOn="{StaticResource Pill}">
  <Setter Property="Foreground" Value="$($c.MainText)"/><Setter Property="BorderBrush" Value="$($c.Main)"/><Setter Property="Background" Value="$($c.Main)"/>$blueMain
  $blueFx
  <Style.Triggers><Trigger Property="IsEnabled" Value="False"><Setter Property="Effect" Value="{x:Null}"/></Trigger></Style.Triggers>
</Style>
<Style x:Key="Red" TargetType="Button" BasedOn="{StaticResource Pill}"><Setter Property="Foreground" Value="$($c.Bad)"/></Style>
<Style x:Key="PillS" TargetType="Button" BasedOn="{StaticResource Pill}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
<Style x:Key="BlueS" TargetType="Button" BasedOn="{StaticResource Blue}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
<Style x:Key="RedS" TargetType="Button" BasedOn="{StaticResource Red}"><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="12"/></Style>
"@
    $s.Round = @"
<Style x:Key="Round" TargetType="Button">
  <Setter Property="Width" Value="32"/><Setter Property="Height" Value="32"/><Setter Property="FontSize" Value="16"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Grid><Border x:Name="b" CornerRadius="$($c.RRound)" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,0,0,2"/></Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger>
      <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.6"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Seg = @"
<Style x:Key="Seg" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="9,6"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Border x:Name="b" CornerRadius="$($c.RSeg)" Background="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="$($c.Text)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # SegNav: the tabs of the shell's own bar, in the looks that mark the chosen tab with the accent (a short bar under it). Studio, ocean and volt keep Seg.
    if ($c.Calm) {
        $navOn = $(if ($c.Forest) { "<Setter TargetName=`"b`" Property=`"Background`" Value=`"Transparent`"/><Setter Property=`"Foreground`" Value=`"$($c.Accent)`"/>" } else { "<Setter TargetName=`"b`" Property=`"Background`" Value=`"$($c.SegOn)`"/><Setter Property=`"Foreground`" Value=`"$($c.Text)`"/>" })
        $navSize = $(if ($c.Forest) { 12 } else { 13 })
        $s.SegNav = @"
<Style x:Key="SegNav" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="$navSize"/>$labelFont<Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="9,6"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid>
      <Border x:Name="b" CornerRadius="$($c.RSeg)" Background="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
      <Border x:Name="ul" Height="2" Width="22" CornerRadius="1" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,1" Background="$($c.Accent)" Visibility="Collapsed"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="$($c.Text)"/></Trigger>
      <Trigger Property="IsChecked" Value="True">$navOn<Setter TargetName="ul" Property="Visibility" Value="Visible"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    }
    # MenuNav and MenuBtn: the folding glass side menu in Clip-Home.ps1. The page he is on has an edge in the accent and the look's selected tone (Sel);
    # hover is the quiet Sec tone. Nothing here moves: the only animation of the menu is its own width.
    $menuSize = $(if ($c.Forest) { 12 } else { 13 })
    $s.MenuNav = @"
<Style x:Key="MenuNav" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="$menuSize"/>$labelFont<Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="MinHeight" Value="44"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid Background="Transparent" MinHeight="44">
      <Border x:Name="b" Background="Transparent"/>
      <Border x:Name="edge" Width="3" HorizontalAlignment="Left" Margin="0,6" Background="$($c.Accent)" Visibility="Collapsed"/>
      <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Stretch"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/><Setter Property="Foreground" Value="$($c.Text)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sel)"/><Setter TargetName="edge" Property="Visibility" Value="Visible"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="MenuBtn" TargetType="Button">
  <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="$menuSize"/>$labelFont<Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="MinHeight" Value="44"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Grid Background="Transparent" MinHeight="44">
      <Border x:Name="b" Background="Transparent"/>
      <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Stretch"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/><Setter Property="Foreground" Value="$($c.Text)"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    if ($c.Room) {      # Control room: the page he is on is marked by ONE element that slides (MenuMark in Clip-Home.ps1), so the row itself draws no edge and no fill of its own, only the bolder name
        $s.MenuNav = $s.MenuNav.Replace('<Border x:Name="edge" Width="3" HorizontalAlignment="Left" Margin="0,6" Background="$($c.Accent)" Visibility="Collapsed"/>'.Replace('$($c.Accent)', [string]$c.Accent), '')
        $s.MenuNav = $s.MenuNav.Replace('<Setter TargetName="b" Property="Background" Value="' + $c.Sec + '"/>', '<Setter TargetName="b" Property="Background" Value="#14FFFFFF"/>')      # the menu is the lightest surface, so its hover is a see-through white step, not the darker Sec
        $s.MenuNav = $s.MenuNav.Replace('<Setter TargetName="b" Property="Background" Value="' + $c.Sel + '"/><Setter TargetName="edge" Property="Visibility" Value="Visible"/>', '<Setter TargetName="b" Property="Background" Value="Transparent"/>')
    }
    # What marks a chosen card, row or colour: the accent, except in Control room, where gold belongs to the song, the main action and the page in the menu.
    $selEdge = Get-ClipSelEdge $c
    # What a chosen card, row or step is filled with: Control room, a quiet grey (the chosen segment's tone) because the brown of Sel reads as gold and gold is for the song, the main action and the menu's page; the other looks keep Sel.
    $selFill = Get-ClipSelFill $c
    # Dot: one colour among a few. A disc of the colour (the control's Background) with a ring that lights when chosen.
    $s.Dot = @"
<Style x:Key="Dot" TargetType="RadioButton">
  <Setter Property="Width" Value="24"/><Setter Property="Height" Value="24"/><Setter Property="Margin" Value="0,0,2,0"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid Background="Transparent"><Ellipse x:Name="ring" Stroke="Transparent" StrokeThickness="2"/><Ellipse Margin="4" Fill="{TemplateBinding Background}" Stroke="$($c.SecBorder)" StrokeThickness="1"/></Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ring" Property="Stroke" Value="$($c.SecBorder)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="ring" Property="Stroke" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Pick: one choice among a few that each need a picture (a kit, a cover template, a type pair). A card that lights when chosen.
    $s.Pick = @"
<Style x:Key="Pick" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="8"/><Setter Property="Margin" Value="0,0,8,8"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Border x:Name="b" CornerRadius="$($c.RCard)" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1.5" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$selFill"/><Setter TargetName="b" Property="BorderBrush" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Control room: on and off are told apart without gold. Off is an empty track with a grey knob at the left; on is a light filled track with a dark knob at the right.
    $swTrack = "Background=`"$($c.SwitchOff)`""; $swThumb = 'Background="White"'; $swOn = "<Setter TargetName=`"track`" Property=`"Background`" Value=`"$($c.On)`"/>"
    if ($c.Room) {
        $swTrack = "Background=`"Transparent`" BorderBrush=`"$($c.SecBorder)`" BorderThickness=`"1`""; $swThumb = "Background=`"$($c.Faint)`""
        $swOn = "<Setter TargetName=`"track`" Property=`"Background`" Value=`"$($c.Text)`"/><Setter TargetName=`"track`" Property=`"BorderBrush`" Value=`"$($c.Text)`"/><Setter TargetName=`"thumb`" Property=`"Background`" Value=`"$($c.OnText)`"/>"
    }
    $s.Switch = @"
<Style x:Key="Switch" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <Grid Background="Transparent">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <ContentPresenter VerticalAlignment="Center" Margin="0,4,16,4"/>
      <Grid Grid.Column="1" Width="44" Height="26" VerticalAlignment="Center">
        <Border x:Name="track" CornerRadius="13" $swTrack/>
        <Border x:Name="thumb" Width="20" Height="20" CornerRadius="10" $swThumb HorizontalAlignment="Left" Margin="3,0,3,0"/>
      </Grid>
    </Grid>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True">$swOn<Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Sw" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <StackPanel Orientation="Horizontal" Background="Transparent">
      <Grid Width="36" Height="22" VerticalAlignment="Center" Margin="0,0,8,0">
        <Border x:Name="track" CornerRadius="11" $swTrack/>
        <Border x:Name="thumb" Width="16" Height="16" CornerRadius="8" $swThumb HorizontalAlignment="Left" Margin="3,0,3,0"/>
      </Grid>
      <ContentPresenter VerticalAlignment="Center"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True">$swOn<Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Tick = @"
<Style x:Key="Tick" TargetType="CheckBox">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontSize" Value="12"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
    <StackPanel Orientation="Horizontal" Background="Transparent">
      <Border x:Name="box" Width="18" Height="18" CornerRadius="9" Background="$($c.Track)" BorderBrush="$($c.SecBorder)" BorderThickness="1" VerticalAlignment="Center">
        <TextBlock x:Name="mark" Text="&#xE73E;" FontFamily="$icon" FontSize="10" Foreground="$($c.OnText)" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
      </Border>
      <ContentPresenter VerticalAlignment="Center" Margin="6,0,0,0"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="$($c.On)"/><Setter TargetName="box" Property="BorderBrush" Value="$($c.On)"/><Setter TargetName="mark" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Item = @"
<Style x:Key="Item" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Margin" Value="0,0,0,4"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Border x:Name="b" CornerRadius="$($c.RItem)" Padding="12,8" Background="Transparent" BorderThickness="1" BorderBrush="Transparent"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$selFill"/><Setter TargetName="b" Property="BorderBrush" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.CardItem = @"
<Style x:Key="CardItem" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Margin" Value="0,0,8,8"/><Setter Property="Foreground" Value="$($c.Text)"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Border x:Name="b" CornerRadius="$($c.RCard)" Padding="6" Background="$($c.Group)" BorderThickness="1.5" BorderBrush="$($c.Hair)"><ContentPresenter/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Sec)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$selFill"/><Setter TargetName="b" Property="BorderBrush" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Fold = @"
<Style x:Key="Fold" TargetType="Expander">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Expander">
    <StackPanel>
      <ToggleButton IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}" Cursor="Hand" FocusVisualStyle="{StaticResource FocusBox}" HorizontalAlignment="Stretch">
        <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
          <Border Background="Transparent" Padding="4,8">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="chev" Text="&#xE76C;" FontFamily="$icon" FontSize="10" Foreground="$($c.Sub)" VerticalAlignment="Center" Margin="0,1,8,0" RenderTransformOrigin="0.5,0.5"><TextBlock.RenderTransform><RotateTransform Angle="0"/></TextBlock.RenderTransform></TextBlock>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="chev" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter></Trigger></ControlTemplate.Triggers>
        </ControlTemplate></ToggleButton.Template>
        <TextBlock Text="{Binding Header, RelativeSource={RelativeSource AncestorType=Expander}}" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Sub)"/>
      </ToggleButton>
      <ContentPresenter x:Name="body" Visibility="Collapsed" Margin="0,0,0,8"/>
    </StackPanel>
    <ControlTemplate.Triggers><Trigger Property="IsExpanded" Value="True"><Setter TargetName="body" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Txt = @"
<Style x:Key="Txt" TargetType="TextBox">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="CaretBrush" Value="$($c.Text)"/><Setter Property="FontSize" Value="14"/><Setter Property="MinHeight" Value="36"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
    <Border x:Name="b" CornerRadius="$($c.RField)" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1"><ScrollViewer x:Name="PART_ContentHost" Margin="8,6"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="$($c.Focus)"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.Num = @"
<Style x:Key="Num" TargetType="TextBox">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="CaretBrush" Value="$($c.Text)"/><Setter Property="FontSize" Value="14"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
  <Setter Property="TextAlignment" Value="Center"/><Setter Property="Height" Value="32"/><Setter Property="MaxLength" Value="4"/><Setter Property="VerticalContentAlignment" Value="Center"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
    <Border x:Name="b" CornerRadius="$($c.RField)" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1"><ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center" Margin="4,0"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="$($c.Focus)"/></Trigger></ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    $s.ScrollBar = @"
<Style TargetType="ScrollBar">
  <Setter Property="Background" Value="Transparent"/><Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
    <Grid Background="Transparent"><Track x:Name="PART_Track" IsDirectionReversed="True">
      <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="$($c.Thumb)" Margin="1,2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
    </Track></Grid>
  </ControlTemplate></Setter.Value></Setter>
  <Style.Triggers><Trigger Property="Orientation" Value="Horizontal">
    <Setter Property="Width" Value="Auto"/><Setter Property="MinWidth" Value="0"/><Setter Property="Height" Value="8"/><Setter Property="MinHeight" Value="8"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
      <Grid Background="Transparent"><Track x:Name="PART_Track">
        <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="$($c.Thumb)" Margin="2,1"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
      </Track></Grid>
    </ControlTemplate></Setter.Value></Setter>
  </Trigger></Style.Triggers>
</Style>
"@
    $s.ToolTip = @"
<Style TargetType="ToolTip">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontSize" Value="12"/><Setter Property="MaxWidth" Value="320"/><Setter Property="HasDropShadow" Value="True"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToolTip">
    <Border CornerRadius="8" Background="$($c.Sec)" BorderBrush="$($c.SecBorder)" BorderThickness="1" Padding="12,8"><ContentPresenter><ContentPresenter.Resources><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></ContentPresenter.Resources></ContentPresenter></Border>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    # Stages: RailPick is one step of the stage rail (the node and its lines are its content; it lights when chosen).
    # StageRow is one row of a list that reads as a table: a hairline under it, an accent bar when chosen. Link is a small text link.
    $link = $(if ($c.Light) { $c.Accent } else { $c.Focus })
    $s.Stage = @"
<Style x:Key="RailPick" TargetType="RadioButton">
  <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Padding" Value="8"/>
  <Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="VerticalContentAlignment" Value="Top"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
    <Grid>
      <Border x:Name="b" CornerRadius="$($c.RCard)" Background="Transparent" BorderBrush="Transparent" BorderThickness="1"/>
      <ContentPresenter Margin="{TemplateBinding Padding}"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Track)"/></Trigger>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$selFill"/><Setter TargetName="b" Property="BorderBrush" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="StageRow" TargetType="ListBoxItem">
  <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
    <Grid>
      <Border x:Name="b" Background="Transparent" BorderBrush="$($c.Hair)" BorderThickness="0,1,0,0" Padding="16,12"><ContentPresenter/></Border>
      <Border x:Name="bar" Width="3" HorizontalAlignment="Left" Background="Transparent"/>
    </Grid>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.Track)"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="$selFill"/><Setter TargetName="bar" Property="Background" Value="$selEdge"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="Link" TargetType="Button">
  <Setter Property="Foreground" Value="$link"/><Setter Property="FontSize" Value="12"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource FocusBox}"/>
  <Setter Property="HorizontalAlignment" Value="Left"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Border Background="Transparent" Padding="0,2"><TextBlock x:Name="t" Text="{TemplateBinding Content}" TextWrapping="Wrap"/></Border>
    <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="TextDecorations" Value="Underline"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="t" Property="Opacity" Value="0.4"/></Trigger>
    </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
</Style>
"@
    if ($c.Room) {      # CONTROL ROOM, round G5a: every control a person presses has a hit area of at least 44 x 44 px. The visible size is as it was; a transparent border that reaches past the control (a negative margin, so
                        # the layout does not move) is what makes the area bigger, and a few narrow controls (a tab, an icon button) are given a minimum width of 44.
        $pad = '<Border Background="Transparent" Margin="{0}"/>'
        $s.Pill = $s.Pill.Replace('<Setter Property="Height" Value="40"/>', '<Setter Property="Height" Value="40"/><Setter Property="MinWidth" Value="44"/><Setter Property="Padding" Value="0,-4,0,-4"/>')
        $s.Pill = $s.Pill.Replace('<Setter Property="Height" Value="32"/>', '<Setter Property="Height" Value="32"/><Setter Property="Padding" Value="0,-7,0,-7"/>')
        $s.Pill = $s.Pill.Replace('<Border x:Name="b" CornerRadius="2" Background="{TemplateBinding Background}"', '<Border Background="Transparent" Margin="{TemplateBinding Padding}"/><Border x:Name="b" CornerRadius="2" Background="{TemplateBinding Background}"')
        $s.Round = $s.Round.Replace('<Grid><Border x:Name="b" CornerRadius="2"', '<Grid>' + ($pad -f '-8') + '<Border x:Name="b" CornerRadius="2"')
        $s.Seg = $s.Seg.Replace('<Setter Property="Padding" Value="9,6"/>', '<Setter Property="Padding" Value="9,6"/><Setter Property="MinWidth" Value="44"/><Setter Property="MinHeight" Value="44"/>')
        $s.Seg = $s.Seg.Replace('<Border x:Name="b" CornerRadius="2" Background="Transparent" Padding="{TemplateBinding Padding}">', '<Grid Background="Transparent"><Border x:Name="b" CornerRadius="2" Background="Transparent" VerticalAlignment="Center" Padding="{TemplateBinding Padding}">')
        $s.Seg = $s.Seg.Replace('<ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>', '<ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border></Grid>')
        if ($s.Contains('SegNav')) {
            $s.SegNav = $s.SegNav.Replace('<Setter Property="Padding" Value="9,6"/>', '<Setter Property="Padding" Value="9,6"/><Setter Property="MinWidth" Value="44"/><Setter Property="MinHeight" Value="44"/>')
            $s.SegNav = $s.SegNav.Replace('<Border x:Name="b" CornerRadius="2" Background="Transparent" Padding="{TemplateBinding Padding}">', '<Border x:Name="b" CornerRadius="2" Background="Transparent" VerticalAlignment="Center" Padding="{TemplateBinding Padding}">')
            $s.SegNav = [regex]::Replace($s.SegNav, '(<ControlTemplate TargetType="RadioButton">\s*)<Grid>', '$1<Grid Background="Transparent">')
        }
        $s.Dot = $s.Dot.Replace('<Grid Background="Transparent"><Ellipse x:Name="ring"', '<Grid Background="Transparent">' + ($pad -f '-1,-10') + '<Ellipse x:Name="ring"')      # a colour dot is 24 px with 2 px to the next: its area reaches 10 px up and down but only 1 px sideways, so no dot's area covers its neighbour (26 x 44, the one control left under 44 wide)
        # a text field is 44 px tall at least; a field that asks for its text in the middle (VerticalContentAlignment) gets it there, the others keep it at the top
        $s.Txt = $s.Txt.Replace('<Setter Property="MinHeight" Value="36"/>', '<Setter Property="MinHeight" Value="44"/>').Replace('<ScrollViewer x:Name="PART_ContentHost" Margin="8,6"/>', '<ScrollViewer x:Name="PART_ContentHost" Margin="8,6" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>')
        # a switch, a tick and a fold header are rows: the row is 44 px tall at least and what is in it stays in the middle (the switch track, the tick, the words keep their own size)
        $s.Switch = $s.Switch.Replace('<Setter Property="Cursor" Value="Hand"/>', '<Setter Property="Cursor" Value="Hand"/><Setter Property="MinHeight" Value="44"/>')
        $s.Switch = $s.Switch.Replace('<StackPanel Orientation="Horizontal" Background="Transparent">', '<Grid Background="Transparent"><StackPanel Orientation="Horizontal" VerticalAlignment="Center">')
        $s.Switch = [regex]::Replace($s.Switch, '</StackPanel>(\s*)<ControlTemplate\.Triggers>', '</StackPanel></Grid>$1<ControlTemplate.Triggers>')
        $s.Tick = $s.Tick.Replace('<Setter Property="Cursor" Value="Hand"/>', '<Setter Property="Cursor" Value="Hand"/><Setter Property="MinHeight" Value="44"/>')
        $s.Tick = $s.Tick.Replace('<StackPanel Orientation="Horizontal" Background="Transparent">', '<Grid Background="Transparent"><StackPanel Orientation="Horizontal" VerticalAlignment="Center">')
        $s.Tick = [regex]::Replace($s.Tick, '</StackPanel>(\s*)<ControlTemplate\.Triggers>', '</StackPanel></Grid>$1<ControlTemplate.Triggers>')
        $s.Fold = $s.Fold.Replace('FocusVisualStyle="{StaticResource FocusBox}" HorizontalAlignment="Stretch">', 'FocusVisualStyle="{StaticResource FocusBox}" HorizontalAlignment="Stretch" MinHeight="44" Panel.ZIndex="1">')      # the header is drawn over what opens under it, so a button's area at the top of the body cannot reach over the header (review of G5a: Show file under More on Post)
        $s.Fold = $s.Fold.Replace('<StackPanel Orientation="Horizontal">', '<StackPanel Orientation="Horizontal" VerticalAlignment="Center">')
        $s.Stage = $s.Stage.Replace('<Setter Property="HorizontalAlignment" Value="Left"/>', '<Setter Property="HorizontalAlignment" Value="Left"/><Setter Property="MinWidth" Value="44"/><Setter Property="MinHeight" Value="44"/>')
        $s.Stage = $s.Stage.Replace('<Border Background="Transparent" Padding="0,2"><TextBlock x:Name="t"', '<Border Background="Transparent" Padding="0,2"><TextBlock x:Name="t" VerticalAlignment="Center"')
    }
    $skip = @($Without | Where-Object { $_ })
    $out = (@($s.Keys | Where-Object { $skip -notcontains $_ } | ForEach-Object { $s[$_] }) -join "`r`n")
    if ($c.Room) { $out = ConvertTo-ClipRoomXaml $out }
    return $out
}

# CONTROL ROOM ONLY. A page hard-codes a radius, a dot, a shadow or a gradient in its own XAML; this reads the XAML before it is parsed and, for this look, makes every
# corner 2 px or less, every dot a square, drops the drop shadows (the frost's blur stays), and turns a colour-to-colour gradient into its first colour (a gradient
# that fades to nothing, the sheen and the gloss, becomes nothing). Every other look gets its XAML back unchanged, byte for byte (Read-ClipXaml below).
function ConvertTo-ClipRoomXaml([string]$x) {
    $clamp = [Text.RegularExpressions.MatchEvaluator]{ param($m) $parts = ($m.Groups[3].Value -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [string][Math]::Min(2.0, [double]::Parse($_, [Globalization.CultureInfo]::InvariantCulture)) }); return $m.Groups[1].Value + ($parts -join ',') + $m.Groups[4].Value }
    $x = [regex]::Replace($x, '((?:CornerRadius|RadiusX|RadiusY)=["''])()([0-9.,\s]+)(["''])', $clamp)
    $x = [regex]::Replace($x, '(Property="CornerRadius"\s+Value=")()([0-9.,\s]+)(")', $clamp)
    $x = [regex]::Replace($x, '<(/?)Ellipse(?=[\s>/.])', '<$1Rectangle')
    $x = [regex]::Replace($x, '<([A-Za-z]+\.Effect)>\s*<DropShadowEffect[^>]*/>\s*</\1>', '')
    $x = [regex]::Replace($x, '<Setter Property="Effect">\s*<Setter\.Value>\s*<DropShadowEffect[^>]*/>\s*</Setter\.Value>\s*</Setter>', '')
    $grad = [Text.RegularExpressions.MatchEvaluator]{ param($m)
        $cols = @([regex]::Matches($m.Value, 'GradientStop Color=["'']([^"'']+)["'']') | ForEach-Object { $_.Groups[1].Value })
        if ($cols.Count -lt 2) { return $m.Value }
        $first = $cols[0]; $last = $cols[$cols.Count - 1]
        if ($first -match '^#FF[0-9A-Fa-f]{6}$') { return "<SolidColorBrush Color=`"$first`"/>" }
        if ($last -match '^#00[0-9A-Fa-f]{6}$' -and $first -match '^#[0-9A-Fa-f]{8}$') { return '<SolidColorBrush Color="#00000000"/>' }
        return $m.Value }
    $x = [regex]::Replace($x, '<LinearGradientBrush(?=[\s>])[^>]*>.*?</LinearGradientBrush>', $grad, 'Singleline')
    return $x
}
# The one door every page parses its XAML through: $global:ClipXaml.Parse($xaml) is XamlReader.Parse, after the Control room conversion when that look is on.
$global:ClipXaml = New-Object PSObject
Add-Member -InputObject $global:ClipXaml -MemberType ScriptMethod -Name Parse -Value {
    param([string]$x)
    $r = $false; try { $r = [bool](Get-ClipTheme).Room } catch { $r = $false }
    if ($r) { $x = ConvertTo-ClipRoomXaml $x }
    return [Windows.Markup.XamlReader]::Parse($x)
}
# A radius a page sets in code (a timeline block): the number as it was, except in Control room, where no corner is over 2.
function Get-ClipRadius([hashtable]$c, [double]$n) { if ($c -and $c.Room) { return [Math]::Min(2.0, $n) }; return $n }
# CONTROL ROOM ONLY (round G4): what a page's own XAML cannot say once, said after the page is parsed and laid in the window. Every other look returns at the first line, so its pages are untouched.
#   a tab strip (a row of text choices in a filled strip) stands on the page with a hairline under it, not in a filled box of its own;
#   a box with a hairline inside another box with a hairline loses its own box and keeps a rule above it: structure by hairlines and spacing, not boxes in boxes.
# Only a Background, a BorderBrush and a BorderThickness of a Border change (a Transparent brush stays, so a click on the empty part of a row still lands). No control, name or handler is touched.
# Returns how many borders it changed.
function Get-RoomLogicalList($root) {
    $all = New-Object Collections.Generic.List[object]; $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) { $o = $stack.Pop(); [void]$all.Add($o); if ($o -is [Windows.DependencyObject]) { foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren($o)) { if ($ch -is [Windows.DependencyObject]) { $stack.Push($ch) } } } }
    return $all
}
function Test-RoomBrush($b, [string]$hex) { return (($b -is [Windows.Media.SolidColorBrush]) -and ($b.Color.ToString() -eq $hex)) }
function Test-RoomHairBox($o, [hashtable]$c) {
    if ($o -isnot [Windows.Controls.Border] -or -not (Test-RoomBrush $o.BorderBrush ([string]$c.Hair))) { return $false }
    $t = $o.BorderThickness; return ($t.Left -eq 1 -and $t.Top -eq 1 -and $t.Right -eq 1 -and $t.Bottom -eq 1)
}
# A field box (the darker well with a field-coloured border) that holds a list or a picture, not a text input: inside a hairline box it is a box in a box too (the editor's list of sounds).
function Test-RoomFieldBox($o, [hashtable]$c) {
    if ($o -isnot [Windows.Controls.Border] -or -not (Test-RoomBrush $o.BorderBrush ([string]$c.FieldBorder))) { return $false }
    $t = $o.BorderThickness; if (-not ($t.Left -eq 1 -and $t.Top -eq 1 -and $t.Right -eq 1 -and $t.Bottom -eq 1)) { return $false }
    $holds = $false
    foreach ($d in (Get-RoomLogicalList $o)) {
        if ($d -is [Windows.Controls.TextBox] -or $d -is [Windows.Controls.ComboBox]) { return $false }      # a box that frames an input keeps its frame: it is what says "type here"
        if ($d -is [Windows.Controls.ItemsControl] -or $d -is [Windows.Controls.Image]) { $holds = $true }
    }
    if (-not $holds) { return $false }      # only a well that holds a list or a picture; anything else in the field colours (a chip, a badge) is not this
    $p = [Windows.LogicalTreeHelper]::GetParent($o); while ($p -and -not (Test-RoomHairBox $p $c)) { $p = [Windows.LogicalTreeHelper]::GetParent($p) }
    return [bool]$p
}
# A section label: a styled text of the small semibold kind in the page's secondary grey, standing in a panel (not inside a button or a chip).
function Test-RoomLabel($o, [hashtable]$c) {
    return ($o -is [Windows.Controls.TextBlock] -and $o.Style -and $o.FontWeight -eq [Windows.FontWeights]::SemiBold -and (Test-RoomBrush $o.Foreground ([string]$c.Sub)) -and $o.FontSize -le 13 -and [string]$o.Text -and ([Windows.LogicalTreeHelper]::GetParent($o) -is [Windows.Controls.Panel]))
}
function Test-RoomShown($o, $root) {      # not collapsed or hidden itself, nor in anything collapsed, up to the page's own root
    $p = $o; while ($p) { if ($p -is [Windows.FrameworkElement] -and $p.Visibility -ne 'Visible') { return $false }; if ($p -eq $root) { break }; $p = [Windows.LogicalTreeHelper]::GetParent($p) }
    return $true
}
function Set-RoomPage($root, [hashtable]$c) {
    if (-not $root -or -not $c -or -not $c.Room) { return 0 }
    $n = 0; $all = Get-RoomLogicalList $root; $clear = [Windows.Media.Brushes]::Transparent
    foreach ($o in $all) {      # every section label is the one small size and starts on the page's left edge
        if (Test-RoomLabel $o $c) {
            if ($o.FontSize -ne $c.FsSmall) { $o.FontSize = $c.FsSmall; $n++ }
            if ($o.Margin.Left -ne 0) { $m = $o.Margin; $o.Margin = [Windows.Thickness]::new(0, $m.Top, $m.Right, $m.Bottom); $n++ }
        }
    }
    foreach ($o in $all) { if ($o -is [Windows.Controls.Slider] -and $null -eq $o.Background) { $o.Background = $clear; $n++ } }      # a slider with no background is pressed only on its thin track; with one, anywhere in its own height
    $hair = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString([string]$c.Hair))
    $done = New-Object 'System.Collections.Generic.HashSet[object]'
    foreach ($o in $all) {
        if ($o -is [Windows.Controls.RadioButton] -and $o.Content -is [string]) {      # a text choice: the filled strip it stands in becomes a hairline under the row
            $p = [Windows.LogicalTreeHelper]::GetParent($o); $d = 0
            while ($p -and $d -lt 3 -and $p -isnot [Windows.Controls.Border]) { $p = [Windows.LogicalTreeHelper]::GetParent($p); $d++ }
            if ($p -is [Windows.Controls.Border] -and (Test-RoomBrush $p.Background ([string]$c.Track)) -and $done.Add($p)) { $p.Background = $clear; $p.BorderBrush = $hair; $p.BorderThickness = [Windows.Thickness]::new(0, 0, 0, 1); $n++ }
        }
    }
    foreach ($o in $all) {
        if (Test-RoomHairBox $o $c) {
            $p = [Windows.LogicalTreeHelper]::GetParent($o)
            while ($p -and -not (Test-RoomHairBox $p $c)) { $p = [Windows.LogicalTreeHelper]::GetParent($p) }
            if ($p -and $done.Add($o)) { $o.Background = $clear; $o.BorderThickness = [Windows.Thickness]::new(0, 1, 0, 0); $n++ }
        }
    }
    foreach ($o in $all) { if (Test-RoomFieldBox $o $c) { if ($done.Add($o)) { $o.Background = $clear; $o.BorderThickness = [Windows.Thickness]::new(0); $n++ } } }      # the well loses its frame and its fill and stands in the box it is in (a rule above it would sit just under the box's own top edge, a stray second line)
    return $n
}
# CONTROL ROOM ONLY: a count at the start of a short line ("6 clips, 2 not watched") is a big figure in the condensed face with its words as the small label beside it, like the figures of the Preview inspector.
# The text is the same; only its runs change. Any other look, or a line that does not start with a number, is left alone.
function Set-RoomFigure($tb, [hashtable]$c, [double]$size = 40) {
    if (-not $tb -or -not $c -or -not $c.Room) { return }
    $t = [string]$tb.Text
    if ($t -notmatch '^(\d+)\s+(.+)$') { return }
    $n = $Matches[1]; $label = $Matches[2]      # the text stays exactly as it was: a figure, one space, the rest (the page's own capitals pass lowercases the label like every other)
    $tb.Inlines.Clear()
    $r1 = New-Object Windows.Documents.Run $n; $r1.FontSize = $size; $r1.FontWeight = 'Bold'; $r1.FontFamily = (New-Object Windows.Media.FontFamily $c.FontDisplay); $r1.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($c.Text)
    $r2 = New-Object Windows.Documents.Run (' ' + $label); $r2.FontSize = $c.FsSmall; $r2.FontWeight = 'SemiBold'; $r2.FontFamily = (New-Object Windows.Media.FontFamily $c.FontMono)
    [void]$tb.Inlines.Add($r1); [void]$tb.Inlines.Add($r2)
}
# What a drawn Control room page claims, one fact per line, for the tests and for a look at the numbers: the gold buttons, the boxes in boxes, the section labels and how they are set.
function Get-RoomFacts($root, [hashtable]$c) {
    $out = New-Object Collections.Generic.List[string]; $all = Get-RoomLogicalList $root
    $gold = @(); $nested = 0; $labels = New-Object 'System.Collections.Generic.HashSet[string]'; $tips = New-Object Collections.Generic.List[string]
    foreach ($o in $all) {
        if ($o -is [Windows.Controls.Button] -and (Test-RoomBrush $o.Background ([string]$c.Main)) -and (Test-RoomShown $o $root)) { $gold += $(if ($o.Name) { $o.Name } else { [string]$o.Content }) }
        if (Test-RoomHairBox $o $c) { $p = [Windows.LogicalTreeHelper]::GetParent($o); while ($p -and -not (Test-RoomHairBox $p $c)) { $p = [Windows.LogicalTreeHelper]::GetParent($p) }; if ($p) { $nested++ } }
        elseif (Test-RoomFieldBox $o $c) { $nested++ }
        if ((Test-RoomLabel $o $c) -and (Test-RoomShown $o $root)) {
            [void]$labels.Add(('{0}|{1}|{2}|{3}' -f $o.FontSize, $o.FontWeight, ($o.FontFamily.Source -replace '^.*#', ''), $o.Margin.Left))
        }
    }
    foreach ($o in $all) { if ($o -is [Windows.Controls.TextBlock] -and $o.ToolTip -is [string] -and ([string]$o.ToolTip).Length -gt ([string]$o.Text).Length) { $tips.Add(([string]$o.ToolTip)) } }      # a short label that carries its whole sentence as the tooltip
    foreach ($t in $tips) { $out.Add('tip ' + $t) }
    $out.Add('gold ' + $gold.Count + ' ' + ($gold -join ',')); $out.Add('nested ' + $nested); $out.Add('labelstyles ' + $labels.Count + ' ' + ((@($labels) | Sort-Object) -join ' ; '))
    $seen = @{}; foreach ($o in $all) { if ($o -is [Windows.Controls.TextBlock] -and (Test-RoomShown $o $root)) { $t = ([string]$o.Text).Trim(); if ($t.Length -ge 30) { $seen[$t] = 1 + [int]$seen[$t] } } }
    foreach ($t in $seen.Keys) { if ($seen[$t] -gt 1) { $out.Add('dup ' + $seen[$t] + ' ' + $t) } }      # a sentence shown more than once on the page
    foreach ($l in (Get-RoomHitFacts $root $c)) { $out.Add($l) }
    return $out
}
# The click areas (round G5a). Every shown control a person presses (a button, a tab, a tick, a switch, a list row, a drop-down) is tried with the real hit test: from the middle of the control, how far
# does a click still land on it, up and down and left and right (to 22 px, which is half of 44)? A control whose hit area is under 44 x 44 px is one line, 'small W x H Type name'; the
# count is 'hits N small M'. Only what is on the page and shown is counted (the controls inside a collapsed fold or a hidden panel are not).
# Then (review of G5a): 'cut N', the shown controls that cannot be pressed at their middle because something cuts them off (a box too short for what is in it) or covers them; 'steal N', the controls
# a neighbour's click area reaches over (a click just inside an edge lands on the neighbour); 'fields N under M', the text fields whose drawn box is under 44 px tall.
function Test-RoomPressable($v) { return (($v -is [Windows.Controls.Primitives.ButtonBase] -and $v -isnot [Windows.Controls.Primitives.RepeatButton]) -or $v -is [Windows.Controls.ComboBox] -or $v -is [Windows.Controls.ListBoxItem] -or $v -is [Windows.Controls.Slider] -or $v -is [Windows.Controls.TextBox]) }
function Get-RoomHitLabel($o) {
    if ($o.Name) { return $o.Name }; if ($o -is [Windows.Controls.ContentControl] -and $o.Content -is [string] -and $o.Content) { return [string]$o.Content }
    if ($o.Tag) { return 'tag ' + [string]$o.Tag }; $a = [Windows.Automation.AutomationProperties]::GetName($o); if ($a) { return $a }; return ''
}
function Get-RoomHitFacts($root, [hashtable]$c, [double]$min = 44) {
    $out = New-Object Collections.Generic.List[string]; $top = $root; while ($true) { $p = [Windows.Media.VisualTreeHelper]::GetParent($top); if (-not $p) { break }; $top = $p }
    $stack = New-Object Collections.Stack; $stack.Push($root); $n = 0; $small = 0; $half = $min / 2 - 0.5; $cut = New-Object Collections.Generic.List[string]; $steal = New-Object Collections.Generic.List[string]
    while ($stack.Count) {
        $o = $stack.Pop(); if ($o -isnot [Windows.Media.Visual]) { continue }
        if ($o -is [Windows.FrameworkElement] -and ($o.Visibility -ne 'Visible' -or $o.Opacity -eq 0)) { continue }
        for ($i = [Windows.Media.VisualTreeHelper]::GetChildrenCount($o) - 1; $i -ge 0; $i--) { $stack.Push([Windows.Media.VisualTreeHelper]::GetChild($o, $i)) }
        if (-not ($o -is [Windows.Controls.Primitives.ButtonBase] -or $o -is [Windows.Controls.ComboBox] -or $o -is [Windows.Controls.ListBoxItem] -or $o -is [Windows.Controls.Slider])) { continue }
        if ($o -is [Windows.Controls.Primitives.RepeatButton]) { continue }      # a part of a slider or a scroll bar; the slider itself is the control. Text fields are not counted: a click lands in the text and puts the caret there, and a transparent border outside the text does not.
        if ($o.ActualWidth -lt 1 -or $o.ActualHeight -lt 1) { continue }
        $mid = $o.TranslatePoint([Windows.Point]::new($o.ActualWidth / 2, $o.ActualHeight / 2), $top)
        $reach = {
            param($dx, $dy)
            $pt = [Windows.Point]::new($mid.X + $dx, $mid.Y + $dy); $h = [Windows.Media.VisualTreeHelper]::HitTest($top, $pt)
            if (-not $h) { return $false }; $v = $h.VisualHit; while ($v -and $v -ne $o) { $v = [Windows.Media.VisualTreeHelper]::GetParent($v) }; return [bool]$v
        }
        if (-not (& $reach 0 0)) {      # covered, or clipped out of sight: not a control a person can press as drawn. Said as 'cut', unless it is disabled or scrolled out of a list or a scrolling panel (it is reached by scrolling)
            $inScroll = $false; $v = [Windows.Media.VisualTreeHelper]::GetParent($o); while ($v -and $v -ne $root) { if ($v -is [Windows.Controls.ScrollViewer]) { $inScroll = $true; break }; $v = [Windows.Media.VisualTreeHelper]::GetParent($v) }
            if ($o.IsEnabled -and $o.IsHitTestVisible -and -not $inScroll) { $cut.Add(('cut {0} {1}' -f $o.GetType().Name, (Get-RoomHitLabel $o))) }
            continue
        }
        $n++
        # a neighbour's click area must not reach over this control: a click a little inside each edge and corner still lands on it (or on a control inside it)
        $iw = [Math]::Min(2, $o.ActualWidth / 4); $ih = [Math]::Min(2, $o.ActualHeight / 4); $xm = $o.ActualWidth / 2; $ym = $o.ActualHeight / 2; $xr = $o.ActualWidth - $iw; $yb = $o.ActualHeight - $ih
        foreach ($q in @(@($iw, $ih), @($xm, $ih), @($xr, $ih), @($iw, $ym), @($xr, $ym), @($iw, $yb), @($xm, $yb), @($xr, $yb))) {
            $hq = [Windows.Media.VisualTreeHelper]::HitTest($top, $o.TranslatePoint([Windows.Point]::new($q[0], $q[1]), $top)); if (-not $hq) { continue }
            $v = $hq.VisualHit; $f = $null; while ($v) { if ($v -eq $o) { break }; if (Test-RoomPressable $v) { $f = $v; break }; $v = [Windows.Media.VisualTreeHelper]::GetParent($v) }
            if (-not $f) { continue }
            $up = $f; $isAnc = $false; while ($up) { if ($up -eq $o) { $isAnc = $true; break }; $up = [Windows.Media.VisualTreeHelper]::GetParent($up) }      # a control inside this one (a button in a list row)
            if (-not $isAnc) { $up = [Windows.Media.VisualTreeHelper]::GetParent($o); while ($up) { if ($up -eq $f) { $isAnc = $true; break }; $up = [Windows.Media.VisualTreeHelper]::GetParent($up) } }      # or the one this one is in
            if (-not $isAnc) { $steal.Add(('steal {0} {1} by {2} {3}' -f $o.GetType().Name, (Get-RoomHitLabel $o), $f.GetType().Name, (Get-RoomHitLabel $f))); break }
        }
        $w = $o.ActualWidth; $h = $o.ActualHeight
        # how far it reaches each way, in whole pixels, to at most half of min each side
        $ok = $true; $wr = [Math]::Min($w, $min); $hr = [Math]::Min($h, $min)
        foreach ($d in @(@(0, -$half), @(0, $half), @(-$half, 0), @($half, 0))) { if (-not (& $reach $d[0] $d[1])) { $ok = $false } }
        if ($ok) { continue }
        # measure the real extent (1 px steps) so the line says by how much
        $ext = @(0, 0, 0, 0); $k = 0
        foreach ($d in @(@(0, -1), @(0, 1), @(-1, 0), @(1, 0))) { $s = 0; while ($s -lt $half + 1 -and (& $reach ($d[0] * ($s + 1)) ($d[1] * ($s + 1)))) { $s++ }; $ext[$k] = $s; $k++ }
        $hw = [Math]::Min($ext[2] + $ext[3] + 1, 999); $hh = [Math]::Min($ext[0] + $ext[1] + 1, 999)
        $small++
        $out.Add(('small {0} x {1} {2} {3}' -f $hw, $hh, $o.GetType().Name, (Get-RoomHitLabel $o)))
    }
    $out.Insert(0, ('hits {0} small {1}' -f $n, $small))
    $out.Add('cut ' + $cut.Count); foreach ($l in $cut) { $out.Add($l) }
    $out.Add('steal ' + $steal.Count); foreach ($l in $steal) { $out.Add($l) }
    # the text fields, by the height of the box drawn round them (the field's own, or the page's border that holds only the field): 'field H name' for every one under 44 px
    $fields = 0; $low = New-Object Collections.Generic.List[string]
    foreach ($o in (Get-RoomLogicalList $root)) {
        if ($o -isnot [Windows.Controls.TextBox] -or -not (Test-RoomShown $o $root) -or $o.ActualHeight -lt 1) { continue }
        $fields++; $fr = $o; $p = [Windows.LogicalTreeHelper]::GetParent($o); if ($p -is [Windows.Controls.Border] -and $p.Child -eq $o) { $fr = $p }
        if ($fr.ActualHeight -lt $min - 0.5) { $low.Add(('field {0} {1}' -f [Math]::Round($fr.ActualHeight), $(if ($o.Name) { $o.Name } else { '(no name)' }))) }
    }
    $out.Add(('fields {0} under {1}' -f $fields, $low.Count)); foreach ($l in $low) { $out.Add($l) }
    return $out
}
# The bundled Inter, for the places that show Inter as a CHOICE (Brand's type pairs), whatever look the app wears.
function Get-ClipInterFamily {
    $fd = Join-Path $PSScriptRoot 'Fonts'; $f = 'Segoe UI Variable Text, Segoe UI'
    if (Test-Path (Join-Path $fd 'Inter-Regular.ttf')) { $f = ([Uri]($fd + '\')).AbsoluteUri + "#Inter, $f" }
    return $f
}

# A small blur that clears when a button's icon is swapped (Play and Pause), so the swap reads as one change and not a jump. 180 ms, on the icon only.
# The pages call it only for the calm looks (`if ($c.Calm)`); studio, ocean and volt swap the icon as they always did.
function Start-ClipIconBlur($button) {
    try {
        [void]$button.ApplyTemplate(); $ico = $button.Template.FindName('ico', $button)
        if (-not $ico) { return }
        $fx = New-Object Windows.Media.Effects.BlurEffect; $fx.Radius = 4; $ico.Effect = $fx
        $fx.BeginAnimation([Windows.Media.Effects.BlurEffect]::RadiusProperty, (New-Object Windows.Media.Animation.DoubleAnimation 4, 0, ([TimeSpan]::FromMilliseconds(180))))
    } catch { Add-SilentError $_ }
}

# One icon, as XAML, for places that are not a button (tabs, headings). $code is the four hex digits of the glyph.
function Get-ClipIconXaml([string]$code, [double]$size = 15, [string]$margin = '0,1,8,0') {
    return "<TextBlock Text=`"&#x$code;`" FontFamily=`"Segoe Fluent Icons, Segoe MDL2 Assets`" FontSize=`"$size`" VerticalAlignment=`"Center`" Margin=`"$margin`"/>"
}

# An empty state: one icon, one line, and an optional smaller line under it. For "nothing here yet" in a list or a preview.
function Get-ClipEmptyXaml([hashtable]$c, [string]$code, [string]$line, [string]$sub) {
    $x = "<StackPanel xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='24'>" +
         "<Border Width='56' Height='56' CornerRadius='28' Background='$($c.Sec)' HorizontalAlignment='Center'><TextBlock Text='&#x$code;' FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets' FontSize='22' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<TextBlock Text='$([Security.SecurityElement]::Escape($line))' FontSize='14' FontWeight='SemiBold' Foreground='$($c.Text)' TextAlignment='Center' TextWrapping='Wrap' Margin='0,12,0,0' MaxWidth='320'/>"
    if ($sub) { $x += "<TextBlock Text='$([Security.SecurityElement]::Escape($sub))' FontSize='12' Foreground='$($c.Sub)' TextAlignment='Center' TextWrapping='Wrap' Margin='0,4,0,0' MaxWidth='320'/>" }
    return $x + '</StackPanel>'
}

# What a thumbnail shows before its picture exists: a quiet tile with a film icon, never a black hole.
# $imageXaml is the <Image .../> to lay over it, or '' when there is no picture yet.
function Get-ClipThumbXaml([hashtable]$c, [double]$w, [double]$h, [string]$imageXaml, [double]$radius = 8) {
    if ($c.Calm -and $radius -eq 8) { $radius = $c.RThumb }
    $ph = "<TextBlock Text='&#xE714;' FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets' FontSize='$([Math]::Round([Math]::Min($w, $h) * 0.3))' Foreground='$($c.Faint)' HorizontalAlignment='Center' VerticalAlignment='Center'/>"
    return "<Border Width='$w' Height='$h' CornerRadius='$radius' Background='$($c.Sec)' ClipToBounds='True'><Grid>$ph$imageXaml</Grid></Border>"
}

# ---------- stages: the rail node, the stage dot, the state chip ----------
# A stage is in one of a few states, and each state has ONE look wherever it is drawn (the rail, a clip's row of dots,
# a chip). "ready" is a clip waiting for your yes at Post: green, as "ready" is everywhere else in the app.
#   done            the accent, a tick          needs you    red, an exclamation mark
#   ready           green, the send arrow       held         amber, a pause mark
#   not done yet    grey, the stage's number    not used     grey and dashed
#   to do again     amber, the again arrow (a clip sent back to an earlier stage: this one has to run again)
function Get-ClipStateLook([hashtable]$c, [string]$state) {
    switch ($state) {
        'done'      { return @{ Colour = $c.On; Glyph = 'E73E'; Word = 'Done' } }
        'needs you' { return @{ Colour = $c.Bad; Glyph = ''; Word = 'Needs you' } }
        'ready'     { return @{ Colour = $c.Good; Glyph = 'E724'; Word = 'Ready' } }
        'held'      { return @{ Colour = $c.Warn; Glyph = 'E769'; Word = 'Held' } }
        'to do again' { return @{ Colour = $c.Warn; Glyph = 'E72C'; Word = 'To do again' } }
        'not used'  { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not used' } }
        default     { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not done yet' } }
    }
}
# A colour of the theme made see-through: for the soft fill behind a node, a chip or an icon tile. $alpha: two hex digits.
function Get-ClipTint([string]$colour, [string]$alpha = '24') { if ($colour -match '^#[0-9A-Fa-f]{8}$') { return '#' + $alpha + $colour.Substring(3) }; return $colour }
# The round node of one step on the stage rail. $label is drawn in it when the state has no mark of its own (the stage's number).
function Get-ClipRailNodeXaml([hashtable]$c, [string]$state, [string]$label = '', [double]$size = 40) {
    $k = Get-ClipStateLook $c $state; $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $r = $size / 2; $fs = [Math]::Max(11, [Math]::Round($size * 0.36))
    $ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'"
    if ($state -eq 'done') {
        $glow = $(if ($c.Calm) { '' } else { "<Border.Effect><DropShadowEffect Color='$($k.Colour)' BlurRadius='14' ShadowDepth='0' Opacity='0.5'/></Border.Effect>" })
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$($k.Colour)'>$glow</Border>" +
               "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$fs' Foreground='$($c.OnText)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
    }
    if ($state -eq 'needs you') {
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$(Get-ClipTint $k.Colour)' BorderBrush='$($k.Colour)' BorderThickness='2'/>" +
               "<TextBlock Text='!' FontSize='$([Math]::Round($size * 0.45))' FontWeight='Bold' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='0,0,0,1'/></Grid>"
    }
    if ($state -eq 'ready' -or $state -eq 'held' -or $state -eq 'to do again') {
        return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$(Get-ClipTint $k.Colour)' BorderBrush='$($k.Colour)' BorderThickness='2'/>" +
               "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$fs' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
    }
    $ring = if ($state -eq 'not used') { "<Ellipse Stroke='$($c.SecBorder)' StrokeThickness='1.5' StrokeDashArray='2 2'/>" } else { "<Border CornerRadius='$r' Background='$($c.Track)' BorderBrush='$($c.SecBorder)' BorderThickness='1.5'/>" }
    return "<Grid $ns Width='$size' Height='$size'>$ring<TextBlock Text='$([Security.SecurityElement]::Escape($label))' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.36)))' FontWeight='SemiBold' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Grid>"
}
# The small dot that stands for one stage of one clip, in a row of them.
function Get-ClipStageDotXaml([hashtable]$c, [string]$state, [double]$size = 22) {
    $k = Get-ClipStateLook $c $state; $icon = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $r = $size / 2
    $ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'"
    if ($state -eq 'not done yet' -or $state -eq 'not used' -or -not $state) {
        return "<Grid $ns Width='$size' Height='$size'><Ellipse Stroke='$($c.SecBorder)' StrokeThickness='1.5' StrokeDashArray='2 2.4'/></Grid>"
    }
    $mark = if ($state -eq 'needs you') { "<TextBlock Text='!' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.55)))' FontWeight='Bold' Foreground='$($k.Colour)' HorizontalAlignment='Center' VerticalAlignment='Center' Margin='0,0,0,1'/>" }
            else { "<TextBlock Text='&#x$($k.Glyph);' FontFamily='$icon' FontSize='$([Math]::Max(11, [Math]::Round($size * 0.5)))' Foreground='$(if ($state -eq 'done') { $c.Text } else { $k.Colour })' HorizontalAlignment='Center' VerticalAlignment='Center'/>" }
    $fill = if ($state -eq 'done') { $c.Sel } else { Get-ClipTint $k.Colour }
    return "<Grid $ns Width='$size' Height='$size'><Border CornerRadius='$r' Background='$fill' BorderBrush='$($k.Colour)' BorderThickness='1.5'/>$mark</Grid>"
}
# A small chip of words. $kind: a state (done, needs you, ready, held, not done yet, not used), or who decided
# (measured, the rules, the AI, you), or plain. The words are whatever the page passes: the chip only gives the look.
function Get-ClipStateChipXaml([hashtable]$c, [string]$text, [string]$kind = 'plain', [string]$margin = '0,0,6,0') {
    $bg = $c.Track; $fg = $c.Sub; $bd = $c.SecBorder
    switch ($kind) {
        'done'      { $bg = $c.Sel; $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = $c.On }
        'needs you' { $bg = Get-ClipTint $c.Bad; $fg = $c.Bad; $bd = $c.Bad }
        'ready'     { $bg = Get-ClipTint $c.Good; $fg = $c.Good; $bd = $c.Good }
        'held'      { $bg = Get-ClipTint $c.Warn; $fg = $c.Warn; $bd = $c.Warn }
        'to do again' { $bg = Get-ClipTint $c.Warn; $fg = $c.Warn; $bd = $c.Warn }
        'the AI'    { $bg = $c.Sel; $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = $c.Sel }
        'you'       { $bg = $c.Text; $fg = $c.Bottom; $bd = $c.Text }
        'the rules' { $bg = $c.Sec; $fg = $c.Text; $bd = $c.SecBorder }
        'measured'  { $bg = 'Transparent'; $fg = $c.Sub; $bd = $c.SecBorder }
    }
    return "<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' CornerRadius='9' Padding='8,1,8,2' Margin='$margin' VerticalAlignment='Center' Background='$bg' BorderBrush='$bd' BorderThickness='1'>" +
           "<TextBlock Text='$([Security.SecurityElement]::Escape($text))' FontSize='11' FontWeight='SemiBold' Foreground='$fg'/></Border>"
}
# The calm-down rule (11-27): ONE colour says "this needs YOU to act", the theme's red ($c.Bad), and only where the clip cannot move on until
# he does something. Every other status (stopped by the check, held back, ready, in Post, built, passed, levelled) is the calm grey, $c.Sub.
function Get-CalmStatusColour([hashtable]$c, [bool]$needsYou = $false) { if ($needsYou) { return $c.Bad }; return $c.Sub }
