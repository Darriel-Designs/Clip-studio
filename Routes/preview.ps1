# Routes for the Preview page (Web\pages\preview). The numbers are exactly what Preview-Model.ps1 gives (Serve-Core.ps1 has already dot-sourced it). ASCII-only source.
#   GET  /api/preview?clip=n   the finished clips in order (Get-PreviewClipFiles) and, for clip n (0-based), Get-PreviewModel with its timeline laid out at today's width
#   POST /api/preview/heard    { path: '<the clip, relative to the recordings folder>' }  playing a clip marks it heard, as today (Preview-Monitor.ps1: Set-ClipSeen)

$script:TimelineW = 1292.0      # the timeline's width on today's page (Preview-Monitor.ps1 $TlW), so the blocks, ruler and bars are the same pixels
$script:WaveH = 100.0

# The song's name as the clip's record holds it (clips.json, read with Clip-Record.ps1's Get-ClipEntry): the moment's song, else the entry's song. Empty when the record has none.
# The page shows it as the big title when no headline is written (the audit, ruling 7: never a filler such as "NO HEADLINE YET").
function Get-ClipSongTitle([IO.FileInfo]$File, [string]$Base) {
    if (-not $Base) { return '' }
    $mf = Join-Path (Split-Path $File.DirectoryName -Parent) 'clips.json'
    $e = $null; try { $e = Get-ClipEntry $mf $Base } catch { Add-SilentError $_ }
    if (-not $e) { return '' }
    foreach ($s in @($(if ($e.PSObject.Properties['moment'] -and $e.moment -and $e.moment.PSObject.Properties['song']) { $e.moment.song }), $(if ($e.PSObject.Properties['song']) { $e.song }))) {
        if ($s -and $s.PSObject.Properties['title'] -and ([string]$s.title).Trim()) { return ([string]$s.title).Trim() }
    }
    return ''
}
# One clip, as Get-PreviewModel gives it, plus what the timeline is drawn with (Get-PreviewRulerTicks, Get-PreviewBlockRects, Get-PreviewWaveBars at today's width) and its sound's peaks.
function Get-ClipJson($Row, [int]$Index) {
    $f = $Row.File; $facts = Get-PreviewFacts $f; $m = Get-PreviewModel $f $facts ([bool]$Row.Seen)
    $o = [ordered]@{
        Index = $Index; Rel = (Get-RelPath $f.FullName); Base = $m.Base; Layout = $m.Layout; Seen = [bool]$m.Seen; Missing = @($m.Missing | ForEach-Object { [string]$_ })
        Length = $m.Length; Fps = $m.Fps; Width = $m.Width; Height = $m.Height; HasRecord = [bool]$m.HasRecord
        Title = [string]$m.Title; RecClock = [string]$m.RecClock; Opening = [string]$m.Opening; SongPct = $m.SongPct
        Checks = @($m.Checks | ForEach-Object { [ordered]@{ Name = $_.Name; Result = $_.Result; Value = $_.Value; Said = $_.Said } })
        ChecksPassed = [int]$m.ChecksPassed; ChecksTotal = [int]$m.ChecksTotal
        Blocks = @($m.Blocks | ForEach-Object { [ordered]@{ Kind = [string]$_.Kind; A = [double]$_.A; B = [double]$_.B; Label = [string]$_.Label; Part = [string]$_.Part } })
        Markers = @($m.Markers | ForEach-Object { [ordered]@{ T = [double]$_.T; Text = [string]$_.Text } })
        LengthText = $(if ($null -ne $m.Length) { Format-PreviewLength ([double]$m.Length) } else { '' })
        Peaks = $null; Timeline = $null; SongTitle = (Get-ClipSongTitle $f $m.Base); Shown = [string]$m.Shown
    }
    if ($null -ne $m.Length -and [double]$m.Length -gt 0) {
        $len = [double]$m.Length; $peaks = Get-PreviewPeaks $f
        $o.Peaks = $(if ($null -eq $peaks) { $null } else { @($peaks | ForEach-Object { [double]$_ }) })
        $o.Timeline = [ordered]@{
            Width = $script:TimelineW
            Ticks = @(Get-PreviewRulerTicks $len $script:TimelineW | ForEach-Object { [ordered]@{ T = [double]$_.T; X = [int]$_.X; Label = [string]$_.Label } })
            Rects = @(Get-PreviewBlockRects $m.Blocks $len $script:TimelineW | ForEach-Object { [ordered]@{ Kind = $_.Kind; Label = $_.Label; Part = [string]$_.Part; X = [int]$_.X; Width = [int]$_.Width } })
            Bars = @(Get-PreviewWaveBars $peaks $len $script:TimelineW $script:WaveH $m.Blocks 4.0 | ForEach-Object { [ordered]@{ X = [int]$_.X; H = [double]$_.H; Kind = [string]$_.Kind } })
            Markers = @($m.Markers | ForEach-Object { [ordered]@{ X = [double](ConvertTo-PreviewX ([double]$_.T) $script:TimelineW $len); Text = [string]$_.Text } })
        }
    }
    return $o
}

Register-ClipRoute -Method GET -Page preview -Path '/api/preview' -Handler {
    param($R)
    $s = Get-ShellFacts; $n = @($s.Rows).Count
    $i = 0; $d = 0; $arg = Get-ClipQuery $R 'clip'; if ($arg -and [int]::TryParse($arg, [ref]$d)) { $i = $d }
    $clip = $null; if ($n -gt 0 -and $i -ge 0 -and $i -lt $n) { $clip = Get-ClipJson $s.Rows[$i] $i }
    Out-ClipJson ([ordered]@{
        Count = $n; Unseen = $s.Unseen; Found = $s.Found; Posted = $s.Posted; Status = $s.Status
        Clips = @(for ($k = 0; $k -lt $n; $k++) { [ordered]@{ Index = $k; Seen = [bool]$s.Rows[$k].Seen } })
        Clip = $clip
    })
}
Register-ClipRoute -Method POST -Page preview -Path '/api/preview/heard' -MaxBody 2048 -Handler {
    param($R)
    $f = Resolve-ClipFile ([string]$R.Body.path)
    if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-ClipSeen $f) { return (Out-ClipDone '' @{ Seen = $true }) }
    Use-ClipLock { Set-ClipSeen $f }
    Out-ClipDone "marked heard: $($f.Name) (seen-clips.json)" @{ Seen = $true }
}
