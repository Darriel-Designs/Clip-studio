# Caption styles and the hook headline for formatted clips.
# Builds an .ass subtitle file (sizes in output pixels) that ffmpeg burns in with the "subtitles" filter.
# Dot-source after Common.ps1. ASCII-only source.

# id -> label shown in Settings. Order is the order shown.
$script:CaptionStyles = [ordered]@{
    classic = 'Classic'      # white, thick black outline (the original look)
    yellow  = 'Yellow'       # yellow, thick black outline
    boxed   = 'Boxed'        # white on a black box
    pop     = 'Pop'          # big capitals that pop in
    word    = 'Word'         # the word being said lights up (at its real time when the line carries its words' times, else estimated)
    glow    = 'Glow'         # white with a soft coloured glow
}

function Read-Srt([string]$path) {
    $cues = @()
    if (-not $path -or -not (Test-Path $path)) { return $cues }
    foreach ($b in (([IO.File]::ReadAllText($path) -replace "`r", '') -split "`n\s*`n")) {
        $lines = @($b.Trim() -split "`n")
        $ti = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '-->') { $ti = $i; break } }
        if ($ti -lt 0) { continue }
        if ($lines[$ti] -notmatch '(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)') { continue }
        $a = [int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3] + [int]$Matches[4] / 1000.0
        $e = [int]$Matches[5] * 3600 + [int]$Matches[6] * 60 + [int]$Matches[7] + [int]$Matches[8] / 1000.0
        $text = ((($lines[($ti + 1)..($lines.Count)] | Where-Object { $_ }) -join ' ') -replace '\s+', ' ').Trim()
        if ($text) { $cues += [pscustomobject]@{ Start = $a; End = $e; Text = $text } }
    }
    return $cues
}

function ConvertTo-AssTime([double]$sec) {
    $sec = [Math]::Max(0.0, $sec); $cs = [int][Math]::Round($sec * 100)   # 0.0, not 0: with a whole-number 0 the time gets rounded to whole seconds
    return '{0}:{1:00}:{2:00}.{3:00}' -f [int][Math]::Floor($cs / 360000), ([int][Math]::Floor($cs / 6000) % 60), ([int][Math]::Floor($cs / 100) % 60), ($cs % 100)
}
function ConvertTo-AssText([string]$t) { return (($t -replace '\\', '') -replace '\{', '(' -replace '\}', ')' -replace "`r?`n", ' ').Trim() }

# Swears in the words drawn on a clip are starred (his rule of 10-28 for his own pages: "Keep the words, no bleep, captions
# starred"): the first vowel of the swear's root becomes a star (f*cking, sh*t, b*tch, motherf*cker, bullsh*t), so the word keeps
# its length, its timing and its colour. Captions and the headline only; the sound is never touched and no bleep is added.
# On unless settings.json says "starSwears": false (Convert-Clip sets $script:StarSwears from it; unset means on).
# Each pattern matches the one vowel to star, with the rest of the root around it; a slur is not in this list (that is a
# different question from swearing, and is left to the creator).
$script:SwearVowels = @(
    '(?<=f)u(?=ck)',                                                                                   # fuck, fucking, fucked, motherfucker
    '(?<=\b(?:bull|horse|dip|bat|ape)?sh)i(?=t(?:s|ty|tier|ted|ting|ter|ters|head|heads|hole|holes|show)?\b)',   # shit, shitty, bullshit
    '(?<=\bb)i(?=tch(?:es|y|ing|ed|in)?\b)',                                                            # bitch
    '(?<=\bc)u(?=nts?\b)',                                                                              # cunt
    '(?<=\bp)u(?=ss(?:y|ies)\b)',                                                                       # pussy
    '(?<=\bd)i(?=ck(?:s|head|heads)?\b)',                                                               # dick
    '(?<=\bc)o(?=ck(?:s|sucker|suckers)?\b)',                                                           # cock
    '\ba(?=ssholes?\b)',                                                                                # asshole
    '(?<=\bb)a(?=stards?\b)'                                                                            # bastard
)
function Test-StarSwears { return ($script:StarSwears -ne $false) }
# His word of 11-25 (W-0471, "Yes, starred and muted"): a swear HE says is also silent in the sound for that word only. The
# captions are his own words (never the song's), so a swear sung in the song is not touched. The span is the word's own start
# to end when the line has word times (Words: S, E for these very words), else the same share of the line the Word look lights.
# Returns pairs (seconds on the cues' clock), merged where they touch; none when starring is off.
function Get-SwearSpans($Cues) {
    $out = @(); if (-not (Test-StarSwears)) { return @() }
    foreach ($c in @($Cues | Where-Object { $_ })) {
        $text = ConvertTo-AssText ([string]$c.Text); if (-not $text) { continue }
        $words = @($text -split ' ' | Where-Object { $_ }); if (-not $words.Count) { continue }
        $a = [double]$c.Start; $e = [Math]::Max($a + 0.2, [double]$c.End)
        $own = $null; if ($c.PSObject.Properties['Words'] -and $c.Words) { $ow = @($c.Words | ForEach-Object { $_ }); if ($ow.Count -eq $words.Count) { $own = $ow } }
        $total = ($words | ForEach-Object { $_.Length + 1 } | Measure-Object -Sum).Sum; $t = $a
        for ($i = 0; $i -lt $words.Count; $i++) {
            $t2 = if ($i -eq $words.Count - 1) { $e } elseif ($own) { [Math]::Min($e, [Math]::Max($t + 0.04, [double]$own[$i + 1].S)) } else { $t + ($e - $a) * ($words[$i].Length + 1) / $total }
            if ((ConvertTo-StarredSwears $words[$i] -Force) -ne $words[$i]) {
                if ($own -and $own[$i].PSObject.Properties['E'] -and [double]$own[$i].E -gt [double]$own[$i].S) { $out += , @([double]$own[$i].S, [double]$own[$i].E) } else { $out += , @($t, $t2) }
            }
            $t = $t2
        }
    }
    $out = @($out | Sort-Object { $_[0] }); $m = @()
    foreach ($p in $out) { if ($m.Count -and $p[0] -le $m[-1][1] + 0.04) { $m[-1][1] = [Math]::Max($m[-1][1], $p[1]) } else { $m += , @($p[0], $p[1]) } }
    return $m      # callers take it as @(Get-SwearSpans ...): a list of pairs
}
# The audio filter that silences those spans: the gain is 0 from each span's start to its end and rises back over $Fade
# seconds either side (outside the span, so the whole word is silent); no tone, nothing laid over it. The sound is cut into
# 1 ms frames first so the gain is worked out every millisecond. '' when there is nothing to mute.
function Get-SwearMuteFilter($Spans, [double]$Fade = 0.02) {
    $ps = @($Spans | Where-Object { $_ -and [double]$_[1] -gt [double]$_[0] }); if (-not $ps.Count) { return '' }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $f = { param([double]$x) $x.ToString('0.####', $inv) }
    $terms = @($ps | ForEach-Object { $mid = ([double]$_[0] + [double]$_[1]) / 2.0; $half = ([double]$_[1] - [double]$_[0]) / 2.0; "clip((abs(t-$(& $f $mid))-$(& $f $half))/$(& $f $Fade)\,0\,1)" })
    return "asetnsamples=n=48:p=0,volume=volume='$($terms -join '*')':eval=frame"
}
function ConvertTo-StarredSwears([string]$t, [switch]$Force) {
    if (-not $t -or (-not $Force -and -not (Test-StarSwears))) { return $t }
    foreach ($p in $script:SwearVowels) { $t = [regex]::Replace($t, $p, '*', [Text.RegularExpressions.RegexOptions]::IgnoreCase) }
    return $t
}

# A headline is never made from what was heard (it used to be: the first words said at the big moment, cut off with
# dots). A clip gets the title written for it, or the text the creator typed, or no headline: Select-ClipHeadline in
# Reaction-Layers.ps1.

# Writes the .ass file. $Align / $HookAlign use the number-pad layout: 2 = bottom centre, 8 = top centre.
# $Hook is $null or a text shown for the first $HookSeconds.
function New-AssFile {
    param([string]$OutPath, $Cues, [string]$Style = 'classic', [int]$W, [int]$H, [int]$Align = 2, [int]$MarginV = 100,
          [string]$Hook, [int]$HookAlign = 8, [int]$HookMarginV = 180, [double]$HookSeconds = 3.5,
          [switch]$NoFade,   # for preview stills, which are taken at the first instant
          $Extra,            # more boxed lines: objects with Start, End, Text, Align (number-pad), MarginV and Style ('Hook' = white box, 'ReHook' = yellow box)
          [int]$CapSize = 0,                        # the caption font size for the Classic look (0 = the size each look always had); the other looks keep their proportion to it
          [int]$MarginL = 70, [int]$MarginR = 70,   # how far captions stay from the left and right edges
          $RawStyles, $RawEvents)                   # ready-made style and event lines put in as they are (the music player bar of a Reactions clip)
    # A caption line may carry its words with their own times (Words: S, E, W in the same clock as Start and End).
    # The Word look then lights each word when it is really said, not by a share of the line.
    if (-not $script:CaptionStyles.Contains($Style)) { $Style = 'classic' }
    # Colours are &HAABBGGRR.
    $cap = switch ($Style) {
        'yellow' { 'Arial Black,66,&H0000E6FF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,8,0' }
        'boxed'  { 'Arial Black,54,&H00FFFFFF,&H000000FF,&H18000000,&H00000000,0,0,0,0,100,100,0,0,3,14,0' }
        'pop'    { 'Impact,84,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,1,0,1,9,0' }
        'word'   { 'Arial Black,64,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,8,0' }
        'glow'   { 'Arial Black,62,&H00FFFFFF,&H000000FF,&H00FF6A3D,&H00000000,0,0,0,0,100,100,0,0,1,5,0' }
        default  { 'Arial Black,64,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,8,0' }
    }
    # Captions and boxes use the lettering chosen on the Brand page, so the whole clip is in one voice.
    $bf = 'Arial Black'; try { if (Get-Command Get-Brand -ErrorAction SilentlyContinue) { $bn = ([string](Get-Brand).font -replace '[,{}\\]', '').Trim(); if ($bn) { $bf = $bn } } } catch { Add-SilentError $_ }
    if ($bf -ne 'Arial Black') { $cap = $cap -replace '^(Arial Black|Impact)', $bf }
    if ($CapSize -gt 0) { $cf = $cap -split ','; $k = $CapSize / 64.0; $cf[1] = [string][int][Math]::Round([double]$cf[1] * $k); $cf[15] = [string][int][Math]::Round([double]$cf[15] * $k); $cap = $cf -join ',' }      # bigger letters, and their edge with them
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('[Script Info]'); [void]$sb.AppendLine('ScriptType: v4.00+')
    [void]$sb.AppendLine("PlayResX: $W"); [void]$sb.AppendLine("PlayResY: $H")
    [void]$sb.AppendLine('WrapStyle: 0'); [void]$sb.AppendLine('ScaledBorderAndShadow: yes'); [void]$sb.AppendLine('')
    [void]$sb.AppendLine('[V4+ Styles]')
    [void]$sb.AppendLine('Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding')
    [void]$sb.AppendLine("Style: Cap,$cap,$Align,$MarginL,$MarginR,$MarginV,1")
    # Headline: black words on a white box.
    # Sized to be read on a phone in the first second: big, centred, two lines at most for a normal title.
    [void]$sb.AppendLine("Style: Hook,Arial Black,72,&H00101010,&H000000FF,&H00FFFFFF,&H00000000,0,0,0,0,100,100,0,0,3,20,0,$HookAlign,90,90,$HookMarginV,1")
    # Re-hook: black words on a yellow box.
    [void]$sb.AppendLine("Style: ReHook,Arial Black,54,&H00101010,&H000000FF,&H0000E6FF,&H00000000,0,0,0,0,100,100,0,0,3,16,0,2,110,110,300,1")
    # Socials tag: small white words with a dark edge.
    [void]$sb.AppendLine("Style: Social,Arial Black,38,&H00FFFFFF,&H000000FF,&H00000000,&H78000000,0,0,0,0,100,100,0,0,1,5,2,2,70,70,44,1")
    foreach ($rs in @($RawStyles)) { if ($rs) { [void]$sb.AppendLine([string]$rs) } }
    [void]$sb.AppendLine(''); [void]$sb.AppendLine('[Events]')
    [void]$sb.AppendLine('Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text')
    foreach ($x in @($Extra)) {
        if (-not $x -or -not ($x.Text -or $x.Raw)) { continue }
        $st = if ($x.Style -eq 'ReHook') { 'ReHook' } elseif ($x.Style -eq 'Social') { 'Social' } else { 'Hook' }
        [void]$sb.AppendLine("Dialogue: 2,$(ConvertTo-AssTime ([double]$x.Start)),$(ConvertTo-AssTime ([double]$x.End)),$st,,0,0,$([int]$x.MarginV),,{\an$([int]$x.Align)$(if ($NoFade) { '' } else { if ($st -eq 'Social') { '\fad(160,0)' } else { '\fad(120,180)' } })}$(if ($x.Raw) { [string]$x.Raw } else { ConvertTo-StarredSwears (ConvertTo-AssText ([string]$x.Text)) })")
    }
    if ($Hook) {
        [void]$sb.AppendLine("Dialogue: 1,$(ConvertTo-AssTime 0),$(ConvertTo-AssTime $HookSeconds),Hook,,0,0,0,,$(if ($NoFade) { '' } else { '{\fad(120,280)}' })$(ConvertTo-StarredSwears (ConvertTo-AssText $Hook))")
    }
    foreach ($re in @($RawEvents)) { if ($re) { [void]$sb.AppendLine([string]$re) } }
    foreach ($c in @($Cues)) {
        $text = ConvertTo-StarredSwears (ConvertTo-AssText $c.Text)      # a swear keeps its length, so word shares and lit words are unchanged
        if (-not $text) { continue }
        $a = [double]$c.Start; $e = [Math]::Max($a + 0.2, [double]$c.End)
        # a line of an OVER clip (one person, every word in the slot at the top: Place 'over', BottomY the one bottom edge B) is written bottom-anchored at B,
        # so a second row grows upward; FsOver is a smaller size when its rows would otherwise rise above the slot. Every other line keeps the style's own place
        $ap = ''; if ($c.PSObject.Properties['Place'] -and [string]$c.Place -eq 'over' -and $c.PSObject.Properties['BottomY'] -and $null -ne $c.BottomY) { $ap = "{\an2\pos($([int]($W / 2)),$([int]$c.BottomY))$(if ($c.PSObject.Properties['FsOver'] -and $null -ne $c.FsOver -and [int]$c.FsOver -gt 0) { '\fs' + [int]$c.FsOver })}" }
        # a line may carry its own colours (Lit: the word being said; Tint: the whole line, in a look that lights no word),
        # as a Reactions clip gives the lines whose speaker is known; any other line keeps the look's own white and yellow
        $baseC = '&H00FFFFFF&'; $litC = '&H0000E6FF&'; $tint = ''
        if ($c.PSObject.Properties['Lit'] -and [string]$c.Lit -match '^&H[0-9A-Fa-f]{8}&$') { $litC = [string]$c.Lit }
        if ($Style -ne 'word' -and $c.PSObject.Properties['Tint'] -and [string]$c.Tint -match '^&H[0-9A-Fa-f]{8}&$') { $tint = "{\c$([string]$c.Tint)}" }
        switch ($Style) {
            'pop' {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,$ap{\fscx78\fscy78\t(0,110,\fscx104\fscy104)\t(110,170,\fscx100\fscy100)}$tint$($text.ToUpper())")
            }
            'glow' {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,$ap{\blur7}$tint$text")
            }
            'word' {
                # Whisper gives phrase timings, not word timings, so each word gets a share of the phrase by its length.
                $words = @($text -split ' ' | Where-Object { $_ })
                $total = ($words | ForEach-Object { $_.Length + 1 } | Measure-Object -Sum).Sum
                # the line's own word times, when it has them and they are for these very words
                $own = $null; if ($c.PSObject.Properties['Words'] -and $c.Words) { $ow = @($c.Words | ForEach-Object { $_ }); if ($ow.Count -eq $words.Count) { $own = $ow } }
                $t = $a
                for ($i = 0; $i -lt $words.Count; $i++) {
                    $t2 = if ($i -eq $words.Count - 1) { $e } elseif ($own) { [Math]::Min($e, [Math]::Max($t + 0.04, [double]$own[$i + 1].S)) } else { $t + ($e - $a) * ($words[$i].Length + 1) / $total }
                    $parts = for ($k = 0; $k -lt $words.Count; $k++) { if ($k -eq $i) { "{\c$litC}" + $words[$k] + "{\c$baseC}" } else { $words[$k] } }
                    [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $t),$(ConvertTo-AssTime $t2),Cap,,0,0,0,,$ap$tint$($parts -join ' ')")
                    $t = $t2
                }
            }
            default {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,$ap$tint$text")
            }
        }
    }
    [IO.File]::WriteAllText($OutPath, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
}
