# Caption styles and the hook headline for formatted clips.
# Builds an .ass subtitle file (sizes in output pixels) that ffmpeg burns in with the "subtitles" filter.
# Dot-source after Common.ps1. ASCII-only source.

# id -> label shown in Settings. Order is the order shown.
$script:CaptionStyles = [ordered]@{
    classic = 'Classic'      # white, thick black outline (the original look)
    yellow  = 'Yellow'       # yellow, thick black outline
    boxed   = 'Boxed'        # white on a black box
    pop     = 'Pop'          # big capitals that pop in
    word    = 'Word'         # the word being said lights up (timing is estimated)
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

# A short headline from what was said around the big moment, for clips that have no title.
function Get-SpokenHook($cues, [double]$peak) {
    if (-not $cues -or $peak -lt 0) { return $null }
    $near = @($cues | Where-Object { $_.End -ge $peak - 6 -and $_.Start -le $peak + 6 })
    if (-not $near) { return $null }
    $text = (($near | ForEach-Object Text) -join ' ').Trim()
    # Prefer one whole sentence; otherwise the first few words.
    $sentences = @([regex]::Matches($text, '[^.!?]+[.!?]+') | ForEach-Object { $_.Value.Trim() } | Where-Object { ($_ -split '\s+').Count -ge 2 })
    $pick = $sentences | Sort-Object { -([regex]::Matches($_, '!').Count) }, { [Math]::Abs($_.Length - 28) } | Select-Object -First 1
    if (-not $pick) { $pick = $text }
    $words = @($pick -split '\s+'); if ($words.Count -gt 8) { $pick = ($words[0..7] -join ' ') + '...' }
    if (($pick -split '\s+').Count -lt 2 -or $pick.Length -gt 60) { return $null }
    return $pick
}

# Writes the .ass file. $Align / $HookAlign use the number-pad layout: 2 = bottom centre, 8 = top centre.
# $Hook is $null or a text shown for the first $HookSeconds.
function New-AssFile {
    param([string]$OutPath, $Cues, [string]$Style = 'classic', [int]$W, [int]$H, [int]$Align = 2, [int]$MarginV = 100,
          [string]$Hook, [int]$HookAlign = 8, [int]$HookMarginV = 180, [double]$HookSeconds = 3.5,
          [switch]$NoFade,   # for preview stills, which are taken at the first instant
          $Extra)            # more boxed lines: objects with Start, End, Text, Align (number-pad), MarginV and Style ('Hook' = white box, 'ReHook' = yellow box)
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
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('[Script Info]'); [void]$sb.AppendLine('ScriptType: v4.00+')
    [void]$sb.AppendLine("PlayResX: $W"); [void]$sb.AppendLine("PlayResY: $H")
    [void]$sb.AppendLine('WrapStyle: 0'); [void]$sb.AppendLine('ScaledBorderAndShadow: yes'); [void]$sb.AppendLine('')
    [void]$sb.AppendLine('[V4+ Styles]')
    [void]$sb.AppendLine('Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding')
    [void]$sb.AppendLine("Style: Cap,$cap,$Align,70,70,$MarginV,1")
    # Headline: black words on a white box.
    # Sized to be read on a phone in the first second: big, centred, two lines at most for a normal title.
    [void]$sb.AppendLine("Style: Hook,Arial Black,72,&H00101010,&H000000FF,&H00FFFFFF,&H00000000,0,0,0,0,100,100,0,0,3,20,0,$HookAlign,90,90,$HookMarginV,1")
    # Small note (for example "a few seconds earlier"): the old, smaller white box.
    [void]$sb.AppendLine("Style: Note,Arial Black,46,&H00101010,&H000000FF,&H00FFFFFF,&H00000000,0,0,0,0,100,100,0,0,3,14,0,8,110,110,60,1")
    # Re-hook: black words on a yellow box.
    [void]$sb.AppendLine("Style: ReHook,Arial Black,54,&H00101010,&H000000FF,&H0000E6FF,&H00000000,0,0,0,0,100,100,0,0,3,16,0,2,110,110,300,1")
    # Socials tag: small white words with a dark edge.
    [void]$sb.AppendLine("Style: Social,Arial Black,38,&H00FFFFFF,&H000000FF,&H00000000,&H78000000,0,0,0,0,100,100,0,0,1,5,2,2,70,70,44,1")
    [void]$sb.AppendLine(''); [void]$sb.AppendLine('[Events]')
    [void]$sb.AppendLine('Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text')
    foreach ($x in @($Extra)) {
        if (-not $x -or -not ($x.Text -or $x.Raw)) { continue }
        $st = if ($x.Style -eq 'ReHook') { 'ReHook' } elseif ($x.Style -eq 'Social') { 'Social' } elseif ($x.Style -eq 'Note') { 'Note' } else { 'Hook' }
        [void]$sb.AppendLine("Dialogue: 2,$(ConvertTo-AssTime ([double]$x.Start)),$(ConvertTo-AssTime ([double]$x.End)),$st,,0,0,$([int]$x.MarginV),,{\an$([int]$x.Align)$(if ($NoFade) { '' } else { if ($st -eq 'Social') { '\fad(160,0)' } else { '\fad(120,180)' } })}$(if ($x.Raw) { [string]$x.Raw } else { ConvertTo-AssText ([string]$x.Text) })")
    }
    if ($Hook) {
        [void]$sb.AppendLine("Dialogue: 1,$(ConvertTo-AssTime 0),$(ConvertTo-AssTime $HookSeconds),Hook,,0,0,0,,$(if ($NoFade) { '' } else { '{\fad(120,280)}' })$(ConvertTo-AssText $Hook)")
    }
    foreach ($c in @($Cues)) {
        $text = ConvertTo-AssText $c.Text
        if (-not $text) { continue }
        $a = [double]$c.Start; $e = [Math]::Max($a + 0.2, [double]$c.End)
        switch ($Style) {
            'pop' {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,{\fscx78\fscy78\t(0,110,\fscx104\fscy104)\t(110,170,\fscx100\fscy100)}$($text.ToUpper())")
            }
            'glow' {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,{\blur7}$text")
            }
            'word' {
                # Whisper gives phrase timings, not word timings, so each word gets a share of the phrase by its length.
                $words = @($text -split ' ' | Where-Object { $_ })
                $total = ($words | ForEach-Object { $_.Length + 1 } | Measure-Object -Sum).Sum
                $t = $a
                for ($i = 0; $i -lt $words.Count; $i++) {
                    $t2 = if ($i -eq $words.Count - 1) { $e } else { $t + ($e - $a) * ($words[$i].Length + 1) / $total }
                    $parts = for ($k = 0; $k -lt $words.Count; $k++) { if ($k -eq $i) { '{\c&H0000E6FF&}' + $words[$k] + '{\c&H00FFFFFF&}' } else { $words[$k] } }
                    [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $t),$(ConvertTo-AssTime $t2),Cap,,0,0,0,,$($parts -join ' ')")
                    $t = $t2
                }
            }
            default {
                [void]$sb.AppendLine("Dialogue: 0,$(ConvertTo-AssTime $a),$(ConvertTo-AssTime $e),Cap,,0,0,0,,$text")
            }
        }
    }
    [IO.File]::WriteAllText($OutPath, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
}
