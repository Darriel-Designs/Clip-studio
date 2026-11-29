# Caption lines for one found clip, for the clip editor: the lines saved with the clip if it has been edited before,
# otherwise what Whisper hears in it now (with any word fixes applied). Writes a JSON list of start, end, text.
# ASCII-only source.
param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][string]$Out, [switch]$Fresh,
      [string]$StopFile = '')      # Cancel: when this file appears, Whisper is ended and the result says cancelled (exit 3; Jobs.ps1)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Caption-Styles.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # Get-ClipWorkFull: where the caption file is, wherever the work folder is; the stop file
Start-ClipStopWatch $StopFile
$utf8 = New-Object Text.UTF8Encoding($false)
try {
    $clip = Get-Item -LiteralPath $Path; $meta = $null; $mf = Join-Path $clip.DirectoryName 'clips.json'
    if (Test-Path $mf) { try { $meta = @((Get-Content $mf -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) | Where-Object { $_.clip -eq $clip.BaseName } | Select-Object -First 1 } catch { Add-SilentError $_ } }
    $cues = @(); $edited = $false
    if (-not $Fresh -and $meta -and $meta.PSObject.Properties['captionCues'] -and $null -ne $meta.captionCues) {
        $cues = @($meta.captionCues | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ start = [double]$_.start; end = [double]$_.end; text = [string]$_.text } }); $edited = $true
    } else {
        $who = if ($meta -and $meta.captionFrom) { [string]$meta.captionFrom } else { 'both' }
        $rel = New-ClipCaptions $clip.FullName $who
        if (Test-ClipStop) { if ($rel) { Remove-Item (Get-ClipWorkFull $rel) -Force -ErrorAction SilentlyContinue }; [IO.File]::WriteAllText($Out, (ConvertTo-Json @{ ok = $false; cancelled = $true; error = (Get-ClipCancelledSaid 'reading the captions'); cues = @() }), $utf8); exit $script:ClipCancelledCode }
        if ($rel) {
            $file = Get-ClipWorkFull $rel
            try { $cues = @(Read-Srt $file | ForEach-Object { [pscustomobject]@{ start = [Math]::Round([double]$_.Start, 2); end = [Math]::Round([double]$_.End, 2); text = [string]$_.Text } }) } finally { Remove-Item $file -Force -ErrorAction SilentlyContinue }
            foreach ($fx in @($meta.captionFixes | ForEach-Object { $_ })) {
                if (-not $fx -or -not [string]$fx.from) { continue }
                $pat = [regex]::Escape([string]$fx.from); if ([string]$fx.from -match '^\w') { $pat = '\b' + $pat }; if ([string]$fx.from -match '\w$') { $pat = $pat + '\b' }
                foreach ($cu in $cues) { $cu.text = [regex]::Replace([string]$cu.text, $pat, (([string]$fx.to) -replace '\$', '$$$$'), 'IgnoreCase') }
            }
        }
    }
    [IO.File]::WriteAllText($Out, (ConvertTo-Json @{ ok = $true; edited = $edited; cues = @($cues) } -Depth 4), $utf8)
} catch { [IO.File]::WriteAllText($Out, (ConvertTo-Json @{ ok = $false; error = $_.Exception.Message; cues = @() }), $utf8) }
