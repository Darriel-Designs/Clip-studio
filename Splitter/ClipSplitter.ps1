# Clip Splitter bot
# Watches your Videos folder. When a new recording over 1 GB has finished being written,
# it asks whether to split it into clips under 1 GB, then does a lossless split (no re-encode)
# into "<recording name> clips" next to the original. Originals are never touched.

param(
  [string]$VideosDir   = [Environment]::GetFolderPath('MyVideos'),
  [double]$LimitBytes  = 0.97e9,   # target clip size, a little under 1 GB to leave room for the file index
  [int]   $PollSeconds = 30,
  [switch]$Once,                   # check once and exit (for testing)
  [switch]$DryRun,                 # list what it would ask about, without asking or splitting
  [string]$SplitFile,              # split this one file right away, no question first (for testing)
  [string]$OutDir,                 # override output folder (for testing with -SplitFile)
  [switch]$ShowProgress,           # with -SplitFile: show the progress window
  [switch]$Manual,                 # started from the shortcut: say what's happening
  [switch]$NoDoneDialog,           # with -SplitFile -ShowProgress: no "clips ready" window at the end (the caller reports instead)
  [string]$StopFile,               # with -SplitFile: stop (and remove the part-made clips) when this file appears (After-Stream.ps1's -StopFile)
  [string]$Preview                 # render every window to PNGs in this folder and exit (design check)
)

$ErrorActionPreference = 'Stop'
$Home_     = Split-Path -Parent $PSCommandPath
$StateFile = Join-Path $Home_ 'state.json'
$LogFile   = Join-Path $Home_ 'ClipSplitter.log'
$IconPng   = Join-Path $Home_ 'ClipSplitter.png'
# The windows (WPF) only when one can be shown: -SplitFile without -ShowProgress shows none, and runs where there is no WPF (a Mac).
$script:HasUI = -not ($SplitFile -and -not $ShowProgress)
if ($script:HasUI) { . (Join-Path $Home_ 'ClipSplitter.UI.ps1') } else { function Stop-GlassProgress($w) { } }
. (Join-Path (Split-Path $Home_ -Parent) 'Platform.ps1')      # what this machine is (the temp folder)
$Dots = [string][char]0x2026
$script:Prog = $null

function Log($msg) {
  $line = "{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
  Add-Content -Path $LogFile -Value $line -Encoding UTF8
  if ($Once -or $DryRun -or $SplitFile) { Write-Output $line }
}

function Find-FFmpeg {
  $cands = @()
  if (Test-ClipIsWindows) { $cands = @(
    "$env:ProgramFiles\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe",
    "$env:ProgramFiles\obs-studio\bin\64bit\ffmpeg.exe"
  ) }
  foreach ($c in $cands) { if (Test-Path $c) { return $c } }
  $g = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($g) { return $g.Source }
  if (-not (Test-ClipIsWindows)) { foreach ($c in '/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg') { if (Test-Path $c) { return $c } } }      # Homebrew, when pwsh was started without it on the PATH
  throw "ffmpeg not found (looked in Streamlabs, OBS and PATH)"
}

function Dialog {
  param([string]$Title, [string]$Body, [string]$Detail, [string]$Glyph = 'Cut', [string]$Tone = 'accent', [string]$Primary = 'OK', [string]$Secondary)
  $r = Show-GlassDialog -Title $Title -Body $Body -Detail $Detail -Glyph $script:Glyph[$Glyph] -Tone $Tone -Primary $Primary -Secondary $Secondary -IconPath $IconPng
  Log "Window '$Title' answered: $(if ($r -eq 'Primary') { $Primary } else { if ($Secondary) { $Secondary } else { 'closed' } })"
  return $r
}

function Load-State {
  if (Test-Path $StateFile) {
    try { $s = Get-Content $StateFile -Raw | ConvertFrom-ClipJson; return @{ handled = @($s.handled) } } catch { }
  }
  return @{ handled = @() }
}
function Save-State($s) { (@{ handled = $s.handled } | ConvertTo-Json) | Set-Content -Path $StateFile -Encoding UTF8 }

function Test-Finished($path) {
  # Streamlabs keeps the file open while recording; exclusive open only succeeds once it's done.
  try { $fs = [IO.File]::Open($path, 'Open', 'Read', 'None'); $fs.Close(); return $true } catch { return $false }
}

function Get-Duration($ff, $path) {
  $ErrorActionPreference = 'Continue'   # ffmpeg prints info on stderr; don't treat it as an error
  $o = & $ff -hide_banner -i $path 2>&1 | Out-String
  $m = [regex]::Match($o, 'Duration: (\d+):(\d+):([\d.]+)')
  if (-not $m.Success) { return $null }
  return [int]$m.Groups[1].Value * 3600 + [int]$m.Groups[2].Value * 60 + [double]::Parse($m.Groups[3].Value, [Globalization.CultureInfo]::InvariantCulture)
}

function Step([double]$fraction, [string]$status) {
  # update the progress window (if any) and honour its Cancel button
  if ($StopFile -and [IO.File]::Exists($StopFile)) { throw 'Cancelled' }      # asked to stop (After-Stream.ps1 -StopFile)
  if ($script:Prog) {
    Set-GlassProgress $script:Prog $fraction $status
    if (Test-GlassCancelled $script:Prog) { throw 'Cancelled' }
  }
}

function Invoke-FF($ff, [string[]]$a, [scriptblock]$tick) {
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = $ff
  $psi.Arguments = ($a | ForEach-Object { if ($_ -match '[\s"]') { '"' + $_ + '"' } else { $_ } }) -join ' '
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $p = [Diagnostics.Process]::Start($psi)
  try {
    while (-not $p.WaitForExit(120)) {
      try { if ($tick) { & $tick } } catch { try { $p.Kill(); $p.WaitForExit(5000) | Out-Null } catch { }; throw }
    }
    return $p.ExitCode
  } finally { $p.Dispose() }
}

function Read-Shared($path) {
  try {
    $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
    try { $sr = New-Object IO.StreamReader $fs; return $sr.ReadToEnd() } finally { $fs.Close() }
  } catch { return '' }
}

function Split-Recording($ff, $in, $out) {
  $name = [IO.Path]::GetFileNameWithoutExtension($in)
  $inLen = (Get-Item $in).Length
  $dur = Get-Duration $ff $in
  $id = [guid]::NewGuid().ToString('N')
  $crc = Join-Path (Get-ClipTempDir) "clipsplitter-$id.txt"
  $prg = Join-Path (Get-ClipTempDir) "clipsplitter-$id.progress"
  $madeDir = -not (Test-Path $out)
  $done = $false
  try {
    # 1) list every packet's time, size and keyframe flag
    Step 0 "Reading recording$Dots"
    $code = Invoke-FF $ff @('-hide_banner', '-loglevel', 'error', '-y', '-progress', $prg, '-i', $in, '-map', '0', '-c', 'copy', '-f', 'framecrc', $crc) {
      $m = [regex]::Matches((Read-Shared $prg), 'out_time_us=(\d+)')
      $f = if ($m.Count -gt 0 -and $dur) { [double]$m[$m.Count - 1].Groups[1].Value / 1e6 / $dur } else { 0 }
      Step (0.30 * [Math]::Min(1, $f)) "Reading recording$Dots"
    }
    if ($code -ne 0) { throw "ffmpeg could not read the recording" }

    # 2) cut at the last video keyframe before each clip would pass the size limit
    $tb = @{}; $cuts = New-Object System.Collections.Generic.List[double]
    $acc = 0L; $lastKeyT = $null; $accAtKey = 0L; $n = 0
    $r = [IO.StreamReader]::new($crc); $crcLen = [Math]::Max(1, (Get-Item $crc).Length)
    try {
      while ($null -ne ($l = $r.ReadLine())) {
        if ($l[0] -eq '#') {
          if ($l.StartsWith('#tb')) { $m = [regex]::Match($l, '#tb (\d+): (\d+)/(\d+)'); $tb[[int]$m.Groups[1].Value] = [double]$m.Groups[2].Value / [double]$m.Groups[3].Value }
          continue
        }
        $p = $l.Split(','); $s = [int]$p[0]
        if (($s -eq 0) -and ($p.Count -lt 7)) {            # video packet with no F= flags field: a keyframe
          $t = [double]$p[2] * $tb[0]
          if ($t -gt 0) { $lastKeyT = $t; $accAtKey = $acc }
        }
        $acc += [long]$p[4]
        if ($acc -gt $LimitBytes) {
          if ($null -eq $lastKeyT) { throw "no keyframe close enough to cut at" }
          $cuts.Add($lastKeyT); $acc -= $accAtKey; $lastKeyT = $null
        }
        if ((++$n % 20000) -eq 0) { Step (0.30 + 0.10 * $r.BaseStream.Position / $crcLen) "Finding the best places to cut$Dots" }
      }
    } finally { $r.Close() }

    # 3) lossless split
    New-Item -ItemType Directory -Force $out | Out-Null
    $pattern = Join-Path $out "$name part %02d.mp4"
    $total = $cuts.Count + 1
    $tick = {
      $files = @(Get-ChildItem $out -Filter "$name part *.mp4" -ErrorAction SilentlyContinue)
      $bytes = ($files | Measure-Object Length -Sum).Sum
      Step (0.40 + 0.60 * [Math]::Min(1, $bytes / $inLen)) ("Writing clip {0} of {1}$Dots" -f [Math]::Max(1, [Math]::Min($total, $files.Count)), $total)
    }
    if ($cuts.Count -eq 0) {
      $code = Invoke-FF $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $in, '-map', '0', '-c', 'copy', '-movflags', '+faststart', ($pattern -replace '%02d', '00')) $tick
    } else {
      $times = ($cuts | ForEach-Object { $_.ToString('0.######', [Globalization.CultureInfo]::InvariantCulture) }) -join ','
      $code = Invoke-FF $ff @('-hide_banner', '-loglevel', 'error', '-y', '-i', $in, '-map', '0', '-c', 'copy', '-f', 'segment', '-segment_times', $times, '-reset_timestamps', '1', '-segment_format_options', 'movflags=+faststart', $pattern) $tick
    }
    if ($code -ne 0) { throw "ffmpeg failed while writing the clips" }

    # 4) check the result
    Step 1 "Checking the clips$Dots"
    $clips = Get-ChildItem $out -Filter "$name part *.mp4" | Sort-Object Name
    $over = $clips | Where-Object { $_.Length -gt 1e9 }
    $sum = 0.0; foreach ($c in $clips) { $d = Get-Duration $ff $c.FullName; if ($null -ne $d) { $sum += $d }; Step 1 "Checking the clips$Dots" }
    $done = $true
    return [pscustomobject]@{ Count = $clips.Count; Over = @($over).Count; ClipSeconds = $sum; OrigSeconds = $dur }
  } finally {
    Remove-Item $crc, $prg -ErrorAction SilentlyContinue
    if (-not $done -and (Test-Path $out)) {
      # failed or cancelled: remove the partial clips so the recording gets offered again cleanly
      Get-ChildItem $out -Filter "$name part *.mp4" -ErrorAction SilentlyContinue | Remove-Item -Confirm:$false -ErrorAction SilentlyContinue
      if ($madeDir -and -not (Get-ChildItem $out -Force)) { Remove-Item $out -Confirm:$false -ErrorAction SilentlyContinue }
    }
  }
}

function Process-File($ff, $file, $state, [switch]$NoPrompt) {
  $name = $file.BaseName
  $out = if ($OutDir) { $OutDir } else { Join-Path $file.DirectoryName "$name clips" }
  $gb = [math]::Round($file.Length / 1e9, 1)
  $quiet = $NoPrompt -and -not $ShowProgress

  if (-not $NoPrompt) {
    $ans = Dialog -Title 'Recording finished' -Body "$($file.Name) is $gb GB. Split it into clips under 1 GB?" -Detail "Your original is kept. Clips go to:`n$out" -Primary 'Split' -Secondary 'Not Now'
    if ($ans -ne 'Primary') { Log "Skipped by user: $($file.Name)"; $state.handled += $file.FullName; Save-State $state; return }
  }

  $free = $(if (Test-ClipIsWindows) { (Get-PSDrive ($file.FullName.Substring(0, 1))).Free } else { (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($file.FullName))).AvailableFreeSpace })
  if ($free -lt $file.Length * 1.1) {
    Log "Not enough disk space for $($file.Name)"
    if (-not $quiet) { [void](Dialog -Title 'Not enough space' -Body "Splitting $($file.Name) needs about $gb GB free on this drive." -Detail "You'll be asked again the next time Clip Splitter starts." -Glyph Warning -Tone warning -Primary 'OK') }
    return
  }

  Log "Splitting $($file.FullName) -> $out"
  if (-not $quiet) { $script:Prog = Start-GlassProgress -Title 'Splitting recording' -Body $file.Name -IconPath $IconPng }
  try {
    $res = Split-Recording $ff $file.FullName $out
    Stop-GlassProgress $script:Prog; $script:Prog = $null
    $ok = ($res.Over -eq 0) -and ($null -ne $res.OrigSeconds) -and ([math]::Abs($res.ClipSeconds - $res.OrigSeconds) -lt 2)
    Log ("Done: {0} clips, {1} over 1 GB, clips {2:N1}s vs original {3:N1}s, ok={4}" -f $res.Count, $res.Over, $res.ClipSeconds, $res.OrigSeconds, $ok)
    $state.handled += $file.FullName; Save-State $state
    if (-not $quiet -and -not $NoDoneDialog) {
      $word = if ($res.Count -eq 1) { 'clip' } else { 'clips' }
      if ($ok) { $ans = Dialog -Title "$($res.Count) $word ready" -Body "$($file.Name) was split into $($res.Count) $word, each under 1 GB." -Detail $out -Glyph Check -Tone success -Primary 'Show in Folder' -Secondary 'Done' }
      else     { $ans = Dialog -Title 'Check these clips' -Body "$($file.Name) was split into $($res.Count) $word, but the check found a problem: $($res.Over) over 1 GB, or the total length doesn't match." -Detail "Look through the clips before deleting the original.`n$out" -Glyph Warning -Tone warning -Primary 'Show in Folder' -Secondary 'Done' }
      if ($ans -eq 'Primary') { if (Test-ClipIsWindows) { Start-Process explorer.exe "`"$out`"" } }
    }
  } catch {
    Stop-GlassProgress $script:Prog; $script:Prog = $null
    if ($_.Exception.Message -eq 'Cancelled') {
      Log "Cancelled by user: $($file.Name)"
      $state.handled += $file.FullName; Save-State $state
      return
    }
    Log "FAILED on $($file.Name): $($_.Exception.Message)"
    $state.handled += $file.FullName; Save-State $state
    if (-not $quiet) { [void](Dialog -Title "Couldn't split recording" -Body $_.Exception.Message -Detail "$($file.Name) is unchanged." -Glyph Error -Tone error -Primary 'OK') }
  }
}

# ---------- main ----------
if ($Preview) {
  New-Item -ItemType Directory -Force $Preview | Out-Null
  $w = New-GlassWindow -Title 'Recording finished' -Body '2026-11-19 00-55-03.mp4 is 10.1 GB. Split it into clips under 1 GB?' -Detail "Your original is kept. Clips go to:`nC:\Users\You\Videos\2026-11-19 00-55-03 clips" -Glyph $script:Glyph.Cut -Primary 'Split' -Secondary 'Not Now'
  Save-GlassPreview $w (Join-Path $Preview '1-ask.png')
  $w = New-GlassWindow -Title 'Splitting recording' -Body '2026-11-19 00-55-03.mp4' -Glyph $script:Glyph.Cut -Secondary 'Cancel' -Progress
  $w.FindName('Fill').Width = 360 * 0.62; $w.FindName('PercentText').Text = '62%'; $w.FindName('StatusText').Text = "Writing clip 5 of 11$Dots"
  Save-GlassPreview $w (Join-Path $Preview '2-progress.png')
  $w = New-GlassWindow -Title '11 clips ready' -Body '2026-11-19 00-55-03.mp4 was split into 11 clips, each under 1 GB.' -Detail 'C:\Users\You\Videos\2026-11-19 00-55-03 clips' -Glyph $script:Glyph.Check -Tone success -Primary 'Show in Folder' -Secondary 'Done'
  Save-GlassPreview $w (Join-Path $Preview '3-done.png')
  $w = New-GlassWindow -Title "Couldn't split recording" -Body 'ffmpeg could not read the recording' -Detail '2026-11-19 00-55-03.mp4 is unchanged.' -Glyph $script:Glyph.Error -Tone error -Primary 'OK'
  Save-GlassPreview $w (Join-Path $Preview '4-error.png')
  $w = New-GlassWindow -Title 'Clip Splitter is running' -Body "You'll be asked when a new recording is ready to split." -Detail 'Watching C:\Users\You\Videos' -Glyph $script:Glyph.Video -Primary 'Open Videos' -Secondary 'Done'
  Save-GlassPreview $w (Join-Path $Preview '5-status.png')
  return
}

$ff = Find-FFmpeg

if ($SplitFile) {
  $f = Get-Item $SplitFile
  Process-File $ff $f (Load-State) -NoPrompt
  return
}

$mutex = New-Object System.Threading.Mutex($false, 'Local\ClipSplitterBot')
if (-not $mutex.WaitOne(0)) {
  if ($Manual) {
    Log "Shortcut clicked; bot already running"
    $ans = Dialog -Title 'Clip Splitter is running' -Body "You'll be asked when a new recording is ready to split." -Detail "Watching $VideosDir" -Glyph Video -Primary 'Open Videos' -Secondary 'Done'
    if ($ans -eq 'Primary') { Start-Process explorer.exe "`"$VideosDir`"" }
  } else { Log "Another copy is already running; exiting." }
  return
}

try {
  $state = Load-State
  if (-not $Once -and -not $DryRun) { Log "Started, watching $VideosDir" }
  if ($Manual) { [void](Dialog -Title 'Clip Splitter is now running' -Body "You'll be asked when a new recording is ready to split." -Detail "Watching $VideosDir" -Glyph Video -Primary 'OK') }
  while ($true) {
    $cands = Get-ChildItem $VideosDir -File -Filter *.mp4 -ErrorAction SilentlyContinue |
      Where-Object { $_.Length -gt 1e9 -and $_.Name -notlike 'Replay *' } |
      Where-Object { $state.handled -notcontains $_.FullName } |
      Where-Object { -not (Test-Path (Join-Path $_.DirectoryName "$($_.BaseName) clips")) } |
      Sort-Object LastWriteTime

    foreach ($f in $cands) {
      if (-not (Test-Finished $f.FullName)) { continue }        # still recording
      $s1 = $f.Length; Start-Sleep -Seconds 5; $f.Refresh()
      if ($f.Length -ne $s1) { continue }                        # still growing
      if ($DryRun) { Log "Would ask about: $($f.Name) ($([math]::Round($f.Length/1e9,1)) GB)"; continue }
      Process-File $ff $f $state
    }
    if ($Once -or $DryRun) { if (-not $cands) { Log "Nothing new to split." }; break }
    Start-Sleep -Seconds $PollSeconds
  }
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
