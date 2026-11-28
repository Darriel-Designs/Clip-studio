# The text reader and face finder built into Windows, for a PowerShell that cannot reach them itself (PowerShell 7 on
# Windows: WinRT is not there). Started by Vision.ps1 under Windows PowerShell 5.1, with no window; it keeps the contract
# written at the head of Vision.ps1 (one JSON line in, one JSON line out, ASCII) and ends when its standard input closes.
# It runs the app's own reader and finder (Vision.ps1's Read-ImageText and Find-FacesInImage) on each picture asked about.
# Not meant to be run by hand. ASCII-only source.
$ErrorActionPreference = 'Stop'
function Add-SilentError { param($e) }      # Common.ps1 is not loaded here; the reader's own failures are answered as errors
. (Join-Path $PSScriptRoot 'Platform.ps1'); . (Join-Path $PSScriptRoot 'Image.ps1'); . (Join-Path $PSScriptRoot 'Vision.ps1')
function Send-Line($o) { [Console]::Out.WriteLine((ConvertTo-ClipAsciiJson $o)); [Console]::Out.Flush() }
$can = @()
try { if (Get-ScreenReader) { $can += 'ReadText' } } catch { }
try { Add-Type -AssemblyName System.Runtime.WindowsRuntime; if ([Windows.Media.FaceAnalysis.FaceDetector, Windows.Media.FaceAnalysis, ContentType = WindowsRuntime]::IsSupported) { $can += 'FindFaces' } } catch { }
Initialize-ClipPixels
Send-Line ([ordered]@{ ready = $true; can = @($can); name = "the reader and finder built into Windows, through Windows PowerShell $($PSVersionTable.PSVersion)" })
while ($true) {
    $line = [Console]::In.ReadLine(); if ($null -eq $line) { break }
    if (-not $line.Trim()) { continue }
    $id = 0
    try {
        $q = $line | ConvertFrom-Json; $id = [int]$q.id; $path = [string]$q.path
        if (-not (Test-Path -LiteralPath $path)) { throw "no picture at $path" }
        $s = [ClipStudio.Pixels]::SizeOf($path); if (-not $s) { throw "not a PNG or JPEG: $path" }
        $iw = [double]$s[0]; $ih = [double]$s[1]
        if ([string]$q.op -eq 'text') {
            if ($can -notcontains 'ReadText') { throw 'the text reader built into Windows is not available on this PC' }
            $ls = @(Read-ImageText $path | ForEach-Object { [ordered]@{ text = [string]$_.Text; x = [double]$_.X * $iw; y = [double]$_.Y * $ih; w = [double]$_.W * $iw; h = [double]$_.H * $ih } })
            Send-Line ([ordered]@{ id = $id; ok = $true; width = [int]$iw; height = [int]$ih; lines = @($ls) })
        } elseif ([string]$q.op -eq 'faces') {
            if ($can -notcontains 'FindFaces') { throw 'the face finder built into Windows is not available on this PC' }
            $fs = @(Find-FacesInImage $path | ForEach-Object { [ordered]@{ x = [double]$_.X; y = [double]$_.Y; w = [double]$_.Width; h = [double]$_.Height } })
            Send-Line ([ordered]@{ id = $id; ok = $true; width = [int]$iw; height = [int]$ih; faces = @($fs) })
        } else { throw "no such question: $($q.op)" }
    } catch { Send-Line ([ordered]@{ id = $id; ok = $false; error = [string]$_.Exception.Message }) }
}
