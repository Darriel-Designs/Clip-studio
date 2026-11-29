# Highlight finder for full stream recordings.
#
# How it picks:
#   1. Loudness   - moments where the sound jumps well above what is normal for that part of the stream.
#   2. Words      - (optional) Whisper listens to the loudest candidates and scores reactions and how much is said.
#   3. Your picks - any moment you clipped live with F7 / F8 / F9 during this recording is always included.
#   4. Your taste - clips you delete count against, clips you move into Highlights\Posted count for, and the
#                   weights of loudness / reactions / talking shift towards what you keep.
#   Reactions     - when "What you make" is Reactions, the whole recording is understood FIRST (Understand-Recording.ps1:
#                   when a song plays, which song, who is on camera, what is said). Moments then come from that: the
#                   reaction to each song, each carrying the song that caused it. Loudness is what is used when the
#                   understanding could not be made, and the log says so.
#
#   .\Find-Highlights.ps1 -Path "C:\Users\You\Videos\2026-11-19 00-55-03.mp4"
#   .\Find-Highlights.ps1 -Path <recording> -Count 12 -Seconds 60
#   .\Find-Highlights.ps1 -Path <recording> -AnalyzeOnly      (just list the moments, cut nothing)
#   .\Find-Highlights.ps1 -Path <recording> -StopAfterStory   (pick the moments, write them down, cut nothing: story.json)
#   .\Find-Highlights.ps1 -Path <recording> -FromCut          (carry on from there: cut, make, check)
#   .\Find-Highlights.ps1 -Path <recording> -KeepHeld 93.5    (after a run: cut one moment the rules held back, as you)
#   .\Find-Highlights.ps1 -Path <recording> -StopFile <path>  (stop at the next clean step once that file appears: After-Stream.ps1's Cancel)
#
# Where a run waits for you is a setting ("runWaits": story, post or never; Get-RunWaits in Common.ps1). With "story"
# this script stops once the moments are picked: they are written to story.json beside the recording's clips, with
# everything the cut needs, and nothing is cut. The Stages tab shows them; there you hold a moment back or keep one the
# rules held back, and "Do the rest for me" runs this script again with -FromCut. Clips found earlier are only set
# aside when the cut really happens.
#
# Output: Videos\Highlights\<recording name>\  (clips, highlights.txt, and a Formatted folder)
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [int]$Count = 0,            # how many highlights to keep (0 = use Settings, default 8)
    [int]$Seconds = 0,          # the window of a clip found by loudness (0 = use Settings, default 45). A Reactions moment has NO set length (W-0469): it follows the moment. This number reaches it only when the words of the recording were not heard
    [int]$LeadIn = 30,          # seconds of build-up before the loudest moment
    [int]$MinGap = 120,         # minimum seconds between two highlights
    [switch]$AnalyzeOnly,
    [switch]$CandidatesOnly,    # just list the moments that would be put in front of Claude, and why each was nominated
    [switch]$NoFormat,
    [switch]$StopAfterStory,    # stop once the moments are picked (as the setting "runWaits": "story" does)
    [switch]$FromCut,           # carry on a run that stopped after Story: cut what story.json holds, then make and check
    [string]$KeepHeld = '',     # after a run: the second of the recording (as moments.json has it, "at") of ONE held-back moment to cut all the same, as you
    [string]$SettingsOverride,  # read settings from this file instead of settings.json, and hand it on to the clip maker (the tests use it: no AI, no speech)
    [string]$StopFile           # when this file appears the run stops at its next clean step: before anything is cut, or between two clips being made (never mid-cut)
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Jobs.ps1')      # the progress file (Set-ClipJobFile): <temp>\clipstudio-jobs\highlights-<recording>-<pid>.json, with a percentage at each real step
if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $script:SettingsFile = $SettingsOverride }
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0}  [highlights] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch { Add-SilentError $_ }
}

trap { Write-Log "FAILED finding highlights in $([IO.Path]::GetFileName($Path)): $($_.Exception.Message)"; try { Remove-ClipJobFile } catch { }; break }
# How far this run is, for anything that reads the progress file (Get-ClipJobs): a percentage at each real step, never a guess in between. The recording named in it
# is this recording's own file name (Jobs.ps1 finds it from a path inside the recording's clips folder). Removed whenever the run ends.
function Set-HlProgress([int]$Pct, [string]$Stage, [string]$Said) { Set-ClipJobFile $Stage $Pct $Said 'highlights' (Join-Path (Get-RecordingClipsFolder $rec.FullName) $rec.Name) }
# Stops here when asked (-StopFile; Home-Model.ps1 Test-RecordingStop reads it the same way): what is cut and recorded so far is kept, nothing is half-made.
function Stop-IfAsked([string]$where) {
    if (-not $StopFile -or -not [IO.File]::Exists($StopFile)) { return }
    Write-Log "$([IO.Path]::GetFileName($Path)): stopped $where, as asked"; Remove-ClipJobFile
    "Stopped $where."
    exit 0
}
$rec = Get-Item $Path
$settings = Get-ClipSettings
if ($Count -le 0) { $Count = [int]$settings.highlightCount }
if ($Seconds -le 0) { $Seconds = [int]$settings.highlightSeconds }
$LeadIn = [Math]::Min($LeadIn, [int]($Seconds * 2 / 3))
$ffmpeg = Get-ClipFfmpeg
if (-not $ffmpeg) { throw 'ffmpeg not found' }
Set-HlProgress 2 'starting' 'Starting'
$hlRoot = Get-HighlightsRoot $rec.FullName
$ledgerFile = Join-Path $hlRoot 'ledger.json'
$tasteFile = Join-Path $PSScriptRoot 'taste.json'
$picksFile = Join-Path $PSScriptRoot 'picks.csv'
# Where this run waits, and whether it is carrying on from Story (see the top of this file).
$storyFile = Join-Path (Get-RecordingClipsFolder $rec.FullName) 'story.json'
$runWaits = Get-RunWaits; if ($StopAfterStory) { $runWaits = 'story' }
# The seats (Seats.ps1): a Story writer's seat that is yours, or set to wait for you, stops the run after Story just the same.
$crewStoryWait = $false; try { . (Join-Path $PSScriptRoot 'Seats.ps1'); $crewStoryWait = [bool](Test-CrewWaitAt 'story') } catch { Add-SilentError $_ }
if ($crewStoryWait) { $runWaits = 'story' }
$resume = [bool]($FromCut -or $KeepHeld); $appendOnly = [bool]$KeepHeld
$stopAtStory = ($runWaits -eq 'story' -and -not $resume -and -not $AnalyzeOnly -and -not $CandidatesOnly)
# One highlight as it is written to story.json: everything the cut needs, and the moment as plain fields.
# Once a waiting run has been carried on, its note is set aside in the Earlier folder with everything else that is kept. Nothing is deleted.
function Set-StoryAside { if (-not (Test-Path -LiteralPath $storyFile)) { return }; $ea = Join-Path (Split-Path $storyFile -Parent) 'Earlier'; New-Item -ItemType Directory -Force $ea | Out-Null; Move-Item -LiteralPath $storyFile -Destination (Join-Path $ea ('story ' + (Get-Date -Format 'yyyy-MM-dd HH-mm-ss') + ' ' + [Guid]::NewGuid().ToString('N').Substring(0, 4) + '.json')) -Force -ErrorAction Stop }
function ConvertTo-StoryItem($h) {
    $o = [ordered]@{}; foreach ($pr in $h.PSObject.Properties) { if ($pr.Name -eq 'Moment') { $o['Moment'] = $(if ($pr.Value) { ConvertTo-MomentNote $pr.Value } else { $null }) } else { $o[$pr.Name] = $pr.Value } }
    return [pscustomobject]$o
}
# A moment the rules held back that you keep all the same, as a highlight to cut. One the rules had built whole (it was
# only ranked out) is cut as that moment; anything else is cut the plain way, as a stretch around where it was nominated.
function ConvertTo-KeptHighlight($k) {
    $over = [string]$k.why
    if ($k.PSObject.Properties['moment'] -and $k.moment -and @($k.moment.pieces).Count) {
        $mo = $k.moment; $a = [int][Math]::Floor([double]@($mo.pieces)[0].start); $ln = [int][Math]::Ceiling([double]@($mo.pieces)[-1].end - $a + 0.75)
        return [pscustomobject]@{ PeakSec = [int][Math]::Round([double]$mo.after.start); StartSec = $a; Length = [Math]::Max(3, $ln); Loud = 0.0; Reactions = 0; Talk = 0.0; Text = ''; Source = 'you'; Final = 999.0; Context = $true
                                  SongId = [int]$mo.song.id; ReactionKind = [string]$mo.kind; Moment = $mo; Title = [string]$mo.headline; KeptOver = $over }
    }
    $at = [double]$k.at; $st = [int][Math]::Max(0, $at - $LeadIn)
    return [pscustomobject]@{ PeakSec = [int]$at; StartSec = $st; Length = $Seconds; Loud = 0.0; Reactions = 0; Talk = 0.0; Text = ''; Source = 'you'; Final = 999.0; Context = $false; KeptOver = $over }
}

Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.IO;
public static class HighlightFinder {
    // Per-second loudness (dB) from mono 16-bit PCM.
    public static double[] Loudness(string rawPath, int rate) {
        var list = new List<double>(); byte[] buf = new byte[rate * 2];
        using (var fs = File.OpenRead(rawPath)) {
            int n;
            while ((n = fs.Read(buf, 0, buf.Length)) > 0) {
                int samples = n / 2; if (samples < rate / 2) break; double sum = 0;
                for (int i = 0; i < samples; i++) { short s = (short)(buf[2 * i] | (buf[2 * i + 1] << 8)); sum += (double)s * s; }
                double rms = Math.Sqrt(sum / samples) / 32768.0;
                list.Add(rms < 0.0003 ? -70.0 : 20.0 * Math.Log10(rms));
            }
        }
        return list.ToArray();
    }
    // Score = how far each moment rises above the typical level of the surrounding ten minutes.
    public static double[] Score(double[] db) {
        int n = db.Length; double[] baseline = new double[n]; double[] score = new double[n];
        // Quiet stretches (setup, menus, silence) must not make ordinary sound look like a highlight,
        // so the baseline never drops far below the typical level of the whole recording.
        double[] all = (double[])db.Clone(); Array.Sort(all); double floor = all[n / 2] - 6.0;
        for (int t = 0; t < n; t += 15) {
            int a = Math.Max(0, t - 300), b = Math.Min(n, t + 300); double[] w = new double[b - a]; Array.Copy(db, a, w, 0, b - a); Array.Sort(w);
            double med = Math.Max(w[w.Length / 2], floor); for (int k = t; k < Math.Min(n, t + 15); k++) baseline[k] = med;
        }
        for (int t = 0; t < n; t++) {
            double sum = 0; int c = 0; double peak = -100;
            for (int k = Math.Max(0, t - 6); k <= Math.Min(n - 1, t + 6); k++) { sum += db[k] - baseline[k]; c++; }
            for (int k = Math.Max(0, t - 2); k <= Math.Min(n - 1, t + 2); k++) peak = Math.Max(peak, db[k] - baseline[k]);
            score[t] = sum / c + 0.5 * peak;
        }
        return score;
    }
    public static List<int> Pick(double[] score, int count, int minGap, int edge) {
        var picks = new List<int>(); bool[] blocked = new bool[score.Length];
        while (picks.Count < count) {
            int best = -1; double bv = 1.0;   // must be at least a little above normal
            for (int t = edge; t < score.Length - edge; t++) if (!blocked[t] && score[t] > bv) { bv = score[t]; best = t; }
            if (best < 0) break; picks.Add(best);
            for (int k = Math.Max(0, best - minGap); k <= Math.Min(score.Length - 1, best + minGap); k++) blocked[k] = true;
        }
        return picks;
    }
}
'@

function Format-Time([double]$sec) { [TimeSpan]::FromSeconds([Math]::Max(0, $sec)).ToString('h\:mm\:ss') }
function Get-ZScores([double[]]$v) {
    if ($v.Count -eq 0) { return @() }
    $mean = ($v | Measure-Object -Average).Average
    $sd = [Math]::Sqrt((($v | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Average).Average)
    if ($sd -lt 1e-6) { return @($v | ForEach-Object { 0.0 }) }
    return @($v | ForEach-Object { ($_ - $mean) / $sd })
}

# ---------- Your taste: learn from clips you deleted or posted ----------
function Read-Ledger {
    if (Test-Path $ledgerFile) { try { return @((Get-Content $ledgerFile -Raw | ConvertFrom-ClipJson) | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { if (-not $_.PSObject.Properties['label']) { $_ | Add-Member -NotePropertyName label -NotePropertyValue $null }; $_ }) } catch { return @() } }
    return @()
}
# A ledger entry's clip is stored relative to the Highlights folder with the separator of the machine that wrote it ('\' on the PC: Join-Path). Read with
# either slash, so a find run on a Mac does not take every PC entry for deleted, nor a PC every Mac entry (B1, 11-29; JOIN 2). The stored entry is not rewritten.
function ConvertTo-HlLedgerRel([string]$Clip, [string]$Sep = [string][IO.Path]::DirectorySeparatorChar) { return (([string]$Clip) -replace '[\\/]', $Sep) }
function Write-Ledger($entries) { New-Item -ItemType Directory -Force $hlRoot | Out-Null; [IO.File]::WriteAllText($ledgerFile, (ConvertTo-Json @($entries) -Depth 4)) }

function Update-Taste {
    $taste = [ordered]@{ loud = 1.0; reactions = 0.6; talk = 0.3; kept = 0; deleted = 0; learned = $false }
    $ledger = Read-Ledger
    if ($ledger.Count -eq 0) { return [pscustomobject]$taste }
    $posted = Join-Path $hlRoot 'Posted'
    $postedNames = @(); if (Test-Path $posted) { $postedNames = @(Get-ChildItem $posted -File -Recurse | ForEach-Object BaseName) }
    $changed = $false
    foreach ($e in $ledger) {
        if ($e.label) { continue }
        $rel = ConvertTo-HlLedgerRel $e.clip
        $base = [IO.Path]::GetFileNameWithoutExtension($rel)
        $clipPath = Join-Path $hlRoot $rel
        $folder = Split-Path $clipPath
        if ($postedNames | Where-Object { $_.StartsWith($base) }) { $e.label = 'kept'; $changed = $true; continue }
        $left = @(); if (Test-Path $folder) { $left = @(Get-ChildItem $folder -File -Recurse -Filter '*.mp4' | Where-Object { $_.BaseName.StartsWith($base) -and $_.FullName -notmatch '[\\/]Earlier[\\/]' }) }
        if ($left.Count -eq 0) { $e.label = 'deleted'; $changed = $true }
    }
    if ($changed) { Write-Ledger $ledger }
    $kept = @($ledger | Where-Object { $_.label -eq 'kept' }); $del = @($ledger | Where-Object { $_.label -eq 'deleted' })
    $taste.kept = $kept.Count; $taste.deleted = $del.Count
    # Needs a few of each before it means anything.
    if ($kept.Count -ge 5 -and $del.Count -ge 5) {
        $base = @{ loud = 1.0; reactions = 0.6; talk = 0.3 }
        foreach ($f in 'loud', 'reactions', 'talk') {
            $all = @(($kept + $del) | ForEach-Object { [double]$_.$f })
            $mean = ($all | Measure-Object -Average).Average
            $sd = [Math]::Sqrt((($all | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Average).Average)
            if ($sd -lt 1e-6) { continue }
            $d = ((($kept | ForEach-Object { [double]$_.$f }) | Measure-Object -Average).Average - (($del | ForEach-Object { [double]$_.$f }) | Measure-Object -Average).Average) / $sd
            $taste[$f] = [Math]::Round([Math]::Max(0.2 * $base[$f], [Math]::Min(2.5 * $base[$f], $base[$f] * (1 + 0.5 * $d))), 2)
        }
        $taste.learned = $true
    }
    [IO.File]::WriteAllText($tasteFile, ([pscustomobject]$taste | ConvertTo-Json))
    return [pscustomobject]$taste
}

if (-not $resume) {      # sections 1 to 3 (Understand and Story). A run that carries on from Story reads their answer from story.json instead, further down.
# ---------- 1. Listen to the whole recording (audio only, so this is quick) ----------
Set-HlProgress 5 'listening' 'Listening to the recording'
$raw = Join-Path (Get-ClipTempDir) ("highlights-{0}.raw" -f [Guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-i', $rec.FullName, '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $raw)
    if ($r.ExitCode -ne 0) { throw "could not read the audio: $($r.Error)" }
    $db = [HighlightFinder]::Loudness($raw, 8000)
} finally { if (Test-Path $raw) { Remove-Item $raw -Force } }
if ($db.Length -lt 120) { throw 'Recording is too short to analyse.' }
Stop-IfAsked 'after listening to the recording'
Set-HlProgress 30 'understanding' 'Understanding the recording'
$score = [HighlightFinder]::Score($db)

# ---------- Understand the whole recording first (Reactions) ----------
# For a creator who makes reactions, nothing is nominated until the recording is understood: when a song plays, which
# song, who is on camera, what is said. It is kept in understanding.json beside the recording's clips. Loudness stays
# the way moments are found when that could not be made, and for every other kind of recording.
$und = $null; $reactCands = @(); $isReaction = ((Get-ContentKind) -eq 'reaction')
if ($isReaction) {
    . (Join-Path $PSScriptRoot 'Understand-Recording.ps1')
    try { $und = Get-RecordingUnderstanding $rec.FullName } catch { Write-Log "$($rec.Name): the recording could not be understood first ($($_.Exception.Message))" }
    if ($und) { $reactCands = @(Get-ReactionCandidates $und $db $db.Length) }
    if ($reactCands) { Write-Log "$($rec.Name): understood first: $(@(Get-UnderstoodSongs $und).Count) song(s) found playing, $($reactCands.Count) reaction moment(s) nominated from them" }
    elseif ($und -and @(Get-UnderstoodSongs $und).Count) { Write-Log "$($rec.Name): understood first: $(@(Get-UnderstoodSongs $und).Count) song(s) found playing, but no talk follows any of them, so there is no reaction to nominate from them." }
    elseif ($und) { Write-Log "$($rec.Name): understood first, but no song was found playing, so there is no reaction to a song to nominate. Moments are being found by loudness instead, as before." }
    else { Write-Log "$($rec.Name): NOT understood first. Moments are being found by loudness alone, as before, and no clip will know which song it is about." }
}

# Reactions, when songs were found: every clip is a MOMENT (Reaction-Moments.ps1), a small story with the part of the
# song that causes the reaction, the reaction while it plays and what is said after, made of pieces of the recording
# with the dead talk cut out. A candidate with no song in it is held back with the reason, with the AI on or off.
$built = $null; $momentBy = 'the plain rules'; $momentsOn = [bool]($und -and @(Get-UnderstoodSongs $und).Count)
if ($momentsOn) { . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1'); . (Join-Path $PSScriptRoot 'Reaction-Moments.ps1') }
# The sound of one stretch of the recording, a hundred readings a second (dBFS), for putting cuts on quiet points.
function Get-MomentSound([double]$from, [double]$len) {
    $rawM = Join-Path (Get-ClipTempDir) ("highlights-{0}.raw" -f [Guid]::NewGuid().ToString('N')); $invM = [Globalization.CultureInfo]::InvariantCulture
    try {
        $rM = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $from.ToString('0.###', $invM), '-t', $len.ToString('0.###', $invM), '-i', $rec.FullName, '-vn', '-ac', '1', '-ar', '8000', '-f', 's16le', $rawM)
        if ($rM.ExitCode -ne 0 -or -not (Test-Path $rawM)) { return $null }
        return , ([ClipStudio.Envelope]::Db($rawM, 80))
    } catch { Add-SilentError $_; return $null } finally { if (Test-Path $rawM) { Remove-Item $rawM -Force } }
}

# Round 3: is the song really HEARD in the recording's own sound over the stretch a moment opens on? The recording's clock (the player on screen) can say a
# song plays when it never reached the recording (one real recording: "my desktop audio isn't going to my stream labs"). The same test the check runs on the
# finished clip (music never drops: the quietest tenth of the five seconds round a second is above -45 dB and within 20 dB of its loudest tenth), on the
# song part, from its second to its third-from-last second. $true: heard; $false: not heard (the reason is in $script:SongHeardSaid); $null: too short or unreadable to tell.
$script:SongHeardSaid = ''
function Test-MomentSongHeard($mo) {
    $a = [double]$mo.songSpan.start; $len = [double]$mo.songSpan.end - $a; if ($len -lt 6.0) { return $null }
    $rawS = Join-Path (Get-ClipTempDir) ("highlights-{0}.raw" -f [Guid]::NewGuid().ToString('N')); $invS = [Globalization.CultureInfo]::InvariantCulture
    try {
        $rS = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', $a.ToString('0.###', $invS), '-t', $len.ToString('0.###', $invS), '-i', $rec.FullName, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '8000', '-f', 's16le', $rawS)
        if ($rS.ExitCode -ne 0 -or -not (Test-Path $rawS) -or (Get-Item $rawS).Length -lt 16000) { return $null }
        $lvS = [ClipStudio.SongFinder]::Levels($rawS, 8000); $tot = 0; $hit = 0
        for ($t = 2; $t -le [int][Math]::Floor($len) - 3 -and $t -lt $lvS[0].Length; $t++) { $tot++; if ($lvS[0][$t] -gt -45.0 -and ($lvS[2][$t] - $lvS[0][$t]) -lt 20.0) { $hit++ } }
        if ($tot -lt 1) { return $null }
        if ($hit -ge 0.5 * $tot) { return $true }
        $script:SongHeardSaid = "the recording's clock says the song plays from $(Format-MomentClock $a) to $(Format-MomentClock ($a + $len)), but it cannot be heard as music in the recording's own sound there ($hit of the $tot seconds looked at): the song never reached the recording's sound track, so a clip built on it would have no song to hear"
        return $false
    } catch { Add-SilentError $_; return $null } finally { if (Test-Path $rawS) { Remove-Item $rawS -Force } }
}

$taste = Update-Taste
$useWords = [bool]$settings.smartPicks -and (Test-CaptionSupport)

# ---------- Claude Opus picks and trims, when an API key is set ----------
. (Join-Path $PSScriptRoot 'Claude-Picker.ps1')
$aiPicks = $null
# The Story writer's seat decides whether the AI is asked at all: set to the rules, to you, or to stay on this PC, no request is made.
# What was asked, and what was sent, is written to the run's ledger (seats.json beside the clips) as it happens.
$crewAi = $true; try { $crewAi = [bool](Test-CrewStoryAi) } catch { Add-SilentError $_ }
$crewCall = @{ Outcome = 'not asked'; Why = '"Let the AI pick and trim" is off in Settings, or no AI is connected.'; Route = ''; Lines = 0; Stills = 0 }
if (-not $crewAi) { $crewCall.Why = 'The Story writer''s seat is not given to the AI, or it stays on this PC.'; if ($settings.aiPicks) { Write-Log "$($rec.Name): the Story writer's seat is not given to the AI (or it stays on this PC), so no AI was asked and nothing was sent" } }
if ($crewAi -and $settings.aiPicks -and ((Get-AnthropicKey) -or (Get-ClaudeCliStatus).LoggedIn)) {   # an API key, or the Claude login connected in Clip Studio
    $aiCands = @(foreach ($t in [HighlightFinder]::Pick($score, [Math]::Min(15, [Math]::Max($Count * 2, 10)), 90, 20)) { [pscustomobject]@{ PeakSec = $t; Why = 'loud' } })
    # Reactions: the reactions to the songs that were understood come first; loud moments away from them fill what is left.
    $reactN = @($reactCands).Count
    if ($reactN) { $aiCands = @(@($reactCands) + @($aiCands | Where-Object { $l = $_; -not ($reactCands | Where-Object { [Math]::Abs($_.PeakSec - $l.PeakSec) -lt 45 }) }) | Select-Object -First ([Math]::Max(15, $reactN))) }
    # Loudness alone misses funny quiet moments. Two more ways a moment gets nominated:
    #   talk - the voices pick up (the sound in the range of speech rises above its own normal level), whatever the overall volume
    #   mic  - your own microphone spikes (a shout, a laugh), on recordings that keep the mic on its own audio track
    # Claude still judges every one of them; this only decides what it gets to look at.
    function Get-BandScore([string[]]$pick) {
        $rawB = Join-Path (Get-ClipTempDir) ("highlights-{0}.raw" -f [Guid]::NewGuid().ToString('N'))
        try {
            $rB = Invoke-ClipFfmpeg $ffmpeg (@('-hide_banner', '-loglevel', 'error', '-y', '-i', $rec.FullName, '-vn') + $pick + @('-ac', '1', '-ar', '8000', '-f', 's16le', $rawB))
            if ($rB.ExitCode -ne 0) { return $null }
            $dbB = [HighlightFinder]::Loudness($rawB, 8000); if ($dbB.Length -lt 120) { return $null }
            return , ([HighlightFinder]::Score($dbB))
        } catch { return $null } finally { if (Test-Path $rawB) { Remove-Item $rawB -Force } }
    }
    $extra = @()
    try {
        $sources = @()
        if ((Get-AudioTrackCount $rec.FullName) -ge 3) { $sources += , @('mic', @('-map', '0:a:1')) }
        $sources += , @('talk', @('-map', '0:a:0', '-af', 'highpass=f=300,lowpass=f=3400'))
        foreach ($src in $sources) {
            $sc = Get-BandScore $src[1]; if ($null -eq $sc) { continue }
            foreach ($t in [HighlightFinder]::Pick($sc, 10, 90, 20)) {
                if ($t -ge $db.Length) { continue }
                if (@($aiCands + $extra | Where-Object { [Math]::Abs($_.PeakSec - $t) -lt 75 })) { continue }      # already nominated
                if (@($extra | Where-Object { $_.Why -eq $src[0] }).Count -ge 5) { break }
                $extra += [pscustomobject]@{ PeakSec = $t; Why = $src[0]; Rise = [Math]::Round($sc[$t], 1) }
            }
        }
    } catch { Write-Log "$($rec.Name): the extra ways of nominating moments failed ($($_.Exception.Message)); using loudness only" }
    $loudN = $aiCands.Count; $aiCands = @($aiCands) + @($extra)
    Write-Log "$($rec.Name): $($aiCands.Count) moments nominated for Claude: $(if ($reactN) { "$(@($aiCands | Where-Object Why -eq 'reaction').Count) reactions to the songs that were understood, " })$(@($aiCands | Where-Object Why -eq 'loud').Count) by loudness, $(@($extra | Where-Object Why -eq 'talk').Count) because the talking picked up, $(@($extra | Where-Object Why -eq 'mic').Count) from your mic"
    if ($CandidatesOnly) {
        $aiCands | Sort-Object PeakSec | Select-Object @{ n = 'At'; e = { Format-Time $_.PeakSec } }, @{ n = 'NominatedBy'; e = { switch ($_.Why) { 'talk' { 'talking picked up' } 'mic' { 'your mic spiked' } 'reaction' { 'a reaction to a song' } default { 'loudness' } } } }, @{ n = 'Loudness'; e = { [Math]::Round($score[$_.PeakSec], 1) } }
        return
    }
    if ($momentsOn) {
        # Reactions: the judge is given the whole understanding and the moments the rules found; its answer goes through the same rules
        $built = Get-ReactionMoments $und $db $db.Length $Seconds @($aiCands | Where-Object { [string]$_.Why -ne 'reaction' })
        $judged = $null; try { $judged = Invoke-MomentJudge $rec.FullName $und $built $db.Length $LogFile $Seconds } catch { Write-Log "$($rec.Name): the AI could not judge the moments ($($_.Exception.Message))" }
        try { $js = $script:JudgeSent; if ($js -and [string]$js.Route -and -not $env:CLIP_CLAUDE_DRYRUN) { $crewCall = @{ Outcome = $(if ($judged) { 'answered' } else { 'no answer' }); Why = ''; Route = [string]$js.Route; Lines = [int]$js.Lines; Stills = [int]$js.Stills; Login = [string]$js.Login; Switch = [string]$js.Switch } } elseif ($env:CLIP_CLAUDE_DRYRUN) { $crewCall.Why = 'A dry run: the request was written to a file and not sent.' } elseif ($js) { $crewCall.Why = 'No AI is connected, or the words of the recording were not heard, so there was nothing to ask.' } } catch { Add-SilentError $_ }
        if ($judged) { $built = $judged; $momentBy = 'the AI, held to the plain rules' } else { Write-Log "$($rec.Name): the AI did not judge the moments, so they stay as the plain rules made them (see the lines above)" }
    }
    elseif ($aiCands) { $aiPicks = Invoke-ClaudePicker $rec.FullName $aiCands $db.Length $LogFile $und }
    if ($null -ne $aiPicks) { $useWords = $false }
}
if (-not $AnalyzeOnly -and -not $CandidatesOnly) { try { Add-CrewLedgerCall (Get-RecordingClipsFolder $rec.FullName) 'story' ([string]$crewCall.Outcome) ([string]$crewCall.Route) ([int]$crewCall.Lines) ([int]$crewCall.Stills) ([string]$crewCall.Why) ([string]$crewCall.Login) ([string]$crewCall.Switch) -NewRun } catch { Add-SilentError $_ } }

# ---------- 2. Candidates by loudness, then re-rank by what was said ----------
Set-HlProgress 55 'picking' 'Picking the clips'
$pool = if ($useWords) { $Count + 4 } else { $Count }
$cands = @(foreach ($t in [HighlightFinder]::Pick($score, $pool, $MinGap, 20)) {
    $start = [Math]::Max(0, [Math]::Min($t - $LeadIn, $db.Length - $Seconds))
    [pscustomobject]@{ PeakSec = $t; StartSec = [int]$start; Length = $Seconds; Loud = [Math]::Round($score[$t], 1); Reactions = 0; Talk = 0.0; Text = ''; Source = 'bot'; Final = 0.0; Context = $false }
})
# Reactions: the candidates are the moments. With no AI judge they are the ones the plain rules made; loud moments
# away from a song are put against the same rules (kept as the close of the song's clip they follow, or held back).
# Each clip opens on the part of the song that causes the reaction, so the viewer hears what is being reacted to.
$fromSongs = $false
if ($momentsOn) {
    if (-not $built) { $built = Get-ReactionMoments $und $db $db.Length $Seconds @($cands | ForEach-Object { [pscustomobject]@{ PeakSec = $_.PeakSec; Why = 'loud' } }) }
    $fromSongs = $true; $useWords = $false
    $momentList = @($built.Moments); $heldList = @($built.Held)
    # every cut is moved onto a quiet point, as the sound itself says; a pause with a sound in it is not cut
    foreach ($mo in $momentList) {
        if (-not $mo.wordsKnown) { continue }
        try { $a0 = [Math]::Max(0.0, [double]@($mo.pieces)[0].start - 1.0); $lvM = Get-MomentSound $a0 ([double]@($mo.pieces)[-1].end - $a0 + 2.0); if ($lvM) { [void](Set-MomentCutPoints $mo $lvM $a0) } else { $mo.notes = @($mo.notes) + @('The sound could not be read to put the cuts on pauses, so they are where the word times say.') } }
        catch { Write-Log "$($rec.Name): the cuts of one moment could not be put on pauses in the sound ($($_.Exception.Message))" }
    }
    # a moment whose song cannot be heard in the recording's own sound is not made either (the clock alone is not taken on trust, here as in Check)
    $heardOk = @(); foreach ($mo in $momentList) { if (-not $mo.wordsKnown) { $heardOk += $mo; continue }; $sh = Test-MomentSongHeard $mo; if ($sh -eq $false) { $heldList += (New-HeldMoment ([double]@($mo.pieces)[0].start) ([string]$mo.kind) ([string]$mo.nominatedBy) $script:SongHeardSaid ([int]$mo.song.id)) } else { $heardOk += $mo } }
    $momentList = @($heardOk)
    # a moment whose song share is outside what Check passes (60 to 85 percent) is not made: held back, with the reason (moments.json, the log)
    $inBand = @(); foreach ($mo in $momentList) { $sp = Get-MomentShareProblem $mo; if ($sp) { $hx = New-HeldMoment ([double]@($mo.pieces)[0].start) ([string]$mo.kind) ([string]$mo.nominatedBy) $sp ([int]$mo.song.id); $heldList += $hx } else { $inBand += $mo } }
    $momentList = @($inBand)
    # ranked by what is in them, not by how loud they are: the AI's score, else how much is said after the song
    $ranked = @($momentList | Sort-Object @{ e = { if ($_.PSObject.Properties['score']) { 2000 + 10 * [int]$_.score } else { 1000 + [Math]::Min(200, @(([string]$_.after.words) -split '\s+' | Where-Object { $_ }).Count) } }; Descending = $true }, @{ e = { [double]$_.songSpan.start } })
    for ($k = $Count; $k -lt $ranked.Count; $k++) { $hx = New-HeldMoment ([double]$ranked[$k].songSpan.start) ([string]$ranked[$k].kind) ([string]$ranked[$k].nominatedBy) "It is a whole moment, but Settings asks for $Count clip(s) from a recording and $Count ranked above it. Raise the number in Settings to get it." ([int]$ranked[$k].song.id); $hx | Add-Member -NotePropertyName moment -NotePropertyValue (ConvertTo-MomentNote $ranked[$k]); $heldList += $hx }
    $cands = @(foreach ($mo in @($ranked | Select-Object -First $Count)) {
        $en = Get-MomentEnvelope $mo; $st = [int][Math]::Max(0, [int]$en.start); $ln = [int][Math]::Max(3, [Math]::Min([int]$en.length, $db.Length - $st)); $pk = [int][Math]::Min($db.Length - 1, [Math]::Round([double]$mo.after.start))
        [pscustomobject]@{ PeakSec = $pk; StartSec = $st; Length = $ln; Loud = [Math]::Round($score[$pk], 1); Reactions = 0; Talk = 0.0; Text = ''; Source = $(if ([string]$mo.decidedBy -eq 'the AI') { 'opus' } else { 'bot' })
                           Final = $(if ($mo.PSObject.Properties['score']) { 2000.0 + 10 * [int]$mo.score } else { 1000.0 + [Math]::Min(200, @(([string]$mo.after.words) -split '\s+' | Where-Object { $_ }).Count) }); Context = $true; SongId = [int]$mo.song.id; ReactionKind = [string]$mo.kind; Moment = $mo; Title = [string]$mo.headline }
    })
    foreach ($cm in @($cands | Where-Object { $_.PSObject.Properties['Moment'] -and $_.Moment })) { Write-Log "$($rec.Name): moment at $(Format-MomentClock ([double]@($cm.Moment.pieces)[0].start)): $(Get-MomentOpensText $cm.Moment) $(Get-MomentShareText $cm.Moment)$(if (@(Get-MomentKeptPauses $cm.Moment).Count) { ' ' + ((@(Get-MomentKeptPauses $cm.Moment | ForEach-Object { [string]$_.why })) -join ' ') })" }
    Write-Log "$($rec.Name): $($cands.Count) moment(s) to make into clips ($(@($cands | ForEach-Object { @($_.Moment.pieces).Count } | Measure-Object -Sum).Sum) piece(s) in all), $($heldList.Count) candidate(s) held back. Decided by $momentBy."
    foreach ($hx in $heldList) { Write-Log "$($rec.Name): HELD BACK at $($hx.clock): $($hx.why)" }
    foreach ($nx in @($built.Notes)) { Write-Log "$($rec.Name): $nx" }
}

# Context: a clip should open where a thought starts and close where one ends, with the build-up included,
# instead of being a fixed window around the loudest second.
function Get-ContextBounds($segs, [int]$peak) {
    if (-not $segs -or $segs.Count -lt 2) { return $null }
    $starts = @()
    for ($i = 0; $i -lt $segs.Count; $i++) {
        $sg = $segs[$i]
        if ($sg.Start -lt $peak - 45 -or $sg.Start -gt $peak - 12) { continue }
        $opens = ($i -eq 0) -or ($segs[$i - 1].Text -match '[.!?]["'']?$') -or (($sg.Start - $segs[$i - 1].End) -ge 1.0)
        if ($opens) { $starts += $sg.Start }
    }
    if (-not $starts) { return $null }
    # Of the places a thought starts, take the one nearest to 25 seconds of build-up.
    $start = $starts | Sort-Object { [Math]::Abs($_ - ($peak - 25)) } | Select-Object -First 1
    $end = $peak + 15
    for ($i = 0; $i -lt $segs.Count; $i++) {
        $sg = $segs[$i]
        if ($sg.End -lt $peak + 6) { continue }
        if ($sg.End -gt $peak + 30) { break }
        $closes = ($i -eq $segs.Count - 1) -or ($sg.Text -match '[.!?]["'']?$') -or (($segs[$i + 1].Start - $sg.End) -ge 1.0)
        if ($closes) { $end = $sg.End + 0.6; break }
    }
    $start = [Math]::Max(0, $start - 0.3)
    return [pscustomobject]@{ Start = [int][Math]::Floor($start); Length = [int][Math]::Ceiling([Math]::Max(20, [Math]::Min($Seconds + 25, $end - $start))) }
}

if ($useWords -and $cands.Count) {
    $reactionRx = [regex]"(?i)\b(no way|oh my (god|gosh)|omg|what the|holy|let'?s go+|wtf|bro+|dude|damn|crazy|insane|oh no+|shit|fuck\w*|lmao|ha ?ha+|clip (that|it)|did you see|are you (kidding|serious)|i'?m dead|yo+)\b"
    # "Moments to include" from Settings: its meaningful words count as extra reactions when they are said.
    $focusRx = $null
    $focusWords = @(([string]$settings.focus).ToLower() -split '[^a-z0-9'']+' | Where-Object { $_.Length -ge 4 -and $_ -notin 'moments', 'where', 'when', 'with', 'that', 'this', 'from', 'what', 'have', 'they', 'them', 'into', 'loud', 'loudly', 'clip', 'clips', 'skip', 'include', 'react', 'reacts', 'reaction', 'reactions', 'quiet', 'while', 'about', 'something', 'anything', 'funny', 'best', 'most', 'more', 'like', 'really', 'very', 'there', 'their', 'every', 'everything' } | Select-Object -Unique)
    if ($focusWords) {
        # match the word and simple endings: chase -> chases, chased, chasing
        $focusRx = [regex]("(?i)\b(" + (($focusWords | ForEach-Object { [regex]::Escape(($_ -replace '(es|ed|ing|s)$', '')) }) -join '|') + ")\w*")
        Write-Log "moments to include: listening for $($focusWords -join ', ')"
    }
    foreach ($c in $cands) {
        # Listen to a wider stretch than the clip itself: a minute before the loudest moment and half a minute after.
        $winStart = [int][Math]::Max(0, $c.PeakSec - 60); $winLen = [int][Math]::Min($db.Length - $winStart, 90)
        $segs = @(Get-SpeechSegments $rec.FullName $winStart $winLen)
        $text = (($segs | ForEach-Object Text) -join ' ').Trim()
        $words = @($text -split '\s+' | Where-Object { $_ -match '[A-Za-z]' }).Count
        $c.Text = $text
        $c.Reactions = $reactionRx.Matches($text).Count + ([regex]::Matches($text, '!')).Count
        if ($focusRx) { $c.Reactions += 2 * $focusRx.Matches($text).Count }
        # kept for the "why it was picked" note: what was said right around the loudest moment, and what matched
        $near = (($segs | Where-Object { $_.End -ge $c.PeakSec - 6 -and $_.Start -le $c.PeakSec + 8 } | ForEach-Object Text) -join ' ').Trim()
        $c | Add-Member -NotePropertyName Said -NotePropertyValue $near -Force
        $c | Add-Member -NotePropertyName ReactionWords -NotePropertyValue (@($reactionRx.Matches($text) | ForEach-Object { $_.Value.ToLower() } | Select-Object -Unique) -join ', ') -Force
        $c | Add-Member -NotePropertyName FocusWords -NotePropertyValue $(if ($focusRx) { @($focusRx.Matches($text) | ForEach-Object { $_.Value.ToLower() } | Select-Object -Unique) -join ', ' } else { '' }) -Force
        $c.Talk = [Math]::Round($words / [double][Math]::Max(1, $winLen), 2)
        $b = Get-ContextBounds $segs $c.PeakSec
        if ($b) { $c.StartSec = [int][Math]::Min($b.Start, [Math]::Max(0, $db.Length - $b.Length)); $c.Length = $b.Length; $c.Context = $true }
    }
}
if ($cands.Count) {
    $zl = Get-ZScores ([double[]]@($cands | ForEach-Object Loud)); $zr = Get-ZScores ([double[]]@($cands | ForEach-Object Reactions)); $zt = Get-ZScores ([double[]]@($cands | ForEach-Object Talk))
    for ($i = 0; $i -lt $cands.Count; $i++) {
        if ($cands[$i].PSObject.Properties['SongId']) { continue }      # a reaction to a song keeps the rank it was given above
        $cands[$i].Final = if ($useWords) { [Math]::Round($taste.loud * $zl[$i] + $taste.reactions * $zr[$i] + $taste.talk * $zt[$i], 2) } else { $cands[$i].Loud }
    }
}
$chosen = @($cands | Sort-Object Final -Descending | Select-Object -First $Count)
if ($null -ne $aiPicks) {
    $chosen = @($aiPicks | Select-Object -First $Count | ForEach-Object {
        [pscustomobject]@{ PeakSec = $_.PeakSec; StartSec = $_.StartSec; Length = $_.Length; Loud = [Math]::Round($score[[Math]::Min($score.Length - 1, $_.PeakSec)], 1); Reactions = 0; Talk = 0.0; Text = ''
                           Source = 'opus'; Final = [double]$_.Score; Context = $true; Title = $_.Title; Reason = $_.Reason; Hook = $_.Hook; PayoffWhat = $_.PayoffWhat }
    })
}

# ---------- 3. Moments you clipped live are always in ----------
$yourPicks = @(); $botAlsoFound = 0
$recStart = $null
try { $recStart = [DateTime]::ParseExact($rec.BaseName.Substring(0, 19), 'yyyy-MM-dd HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture) } catch { Add-SilentError $_ }
if ($recStart -and (Test-Path $picksFile)) {
    foreach ($line in Get-Content $picksFile) {
        $parts = $line -split ','
        $when = [DateTime]::MinValue
        if (-not [DateTime]::TryParse($parts[0], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$when)) { continue }
        $offset = ($when - $recStart).TotalSeconds
        if ($offset -lt 10 -or $offset -gt $db.Length + 15) { continue }
        $start = [int][Math]::Max(0, [Math]::Min($offset - $Seconds, $db.Length - $Seconds))
        if ($yourPicks | Where-Object { [Math]::Abs($_.StartSec - $start) -lt 30 }) { continue }
        $peak = [int][Math]::Min($db.Length - 1, [Math]::Max(0, $offset - 10))
        if ($cands | Where-Object { [Math]::Abs($_.PeakSec - $peak) -le 60 }) { $botAlsoFound++ }
        $yourPicks += [pscustomobject]@{ PeakSec = $peak; StartSec = $start; Length = $Seconds; Loud = [Math]::Round($score[$peak], 1); Reactions = 0; Talk = 0.0; Text = ''; Source = 'you'; Final = 999.0; Context = $false }
    }
    # A bot pick that overlaps one of yours is the same moment: keep yours.
    $chosen = @($chosen | Where-Object { $c = $_; -not ($yourPicks | Where-Object { [Math]::Abs($_.StartSec - $c.StartSec) -lt $Seconds }) })
}
$highlights = @($yourPicks) + @($chosen)
$rank = 0; foreach ($h in $highlights) { $rank++; $h | Add-Member -NotePropertyName Rank -NotePropertyValue $rank -Force }
if (-not $highlights) {
    # nothing to make: what was held back, and why, is still written down beside the recording's clips
    if ($momentsOn -and -not $AnalyzeOnly) { try { Save-MomentsFile (Get-RecordingClipsFolder $rec.FullName) $rec.Name @() $heldList @($built.Notes) $momentBy } catch { Add-SilentError $_ } }
    Write-Log "no highlights found in $($rec.Name)"; Remove-ClipJobFile; 'No stand-out moments found.'; return
}

if ($AnalyzeOnly) {
    $highlights | Select-Object Rank, Source, @{ n = 'Start'; e = { Format-Time $_.StartSec } }, Length, @{ n = 'Loudest'; e = { Format-Time $_.PeakSec } }, @{ n = 'FitsSpeech'; e = { $_.Context } }, Loud, Reactions, Talk, Final, @{ n = 'Heard'; e = { if ($_.Text.Length -gt 60) { $_.Text.Substring(0, 60) + '...' } else { $_.Text } } }
    "Weights: loudness $($taste.loud), reactions $($taste.reactions), talking $($taste.talk)$(if ($taste.learned) { ' (learned from your kept and deleted clips)' } else { ' (defaults)' }). Words used: $useWords."
    Remove-ClipJobFile
    return
}

Stop-IfAsked 'before anything was cut'
# ---------- the run waits after Story ----------
# The moments are written down with everything the cut needs, and nothing is cut. Clips found earlier stay where they are.
if ($stopAtStory) {
    $stDir = Get-RecordingClipsFolder $rec.FullName; New-Item -ItemType Directory -Force $stDir | Out-Null
    $story = [pscustomobject][ordered]@{ version = 1; recording = $rec.FullName; recName = $rec.Name; saved = (Get-Date -Format 's'); waits = 'story'
        about = 'A run that stopped after Story: the moments picked, with everything the cut needs. Nothing is cut yet. "Do the rest for me" on the Stages tab carries on from here.'
        momentBy = $momentBy; momentsOn = [bool]$momentsOn; fromSongs = [bool]$fromSongs; useWords = [bool]$useWords; aiCount = $(if ($null -ne $aiPicks) { @($aiPicks).Count } else { $null }); botAlsoFound = $botAlsoFound
        highlights = @($highlights | ForEach-Object { ConvertTo-StoryItem $_ }); held = @($(if ($momentsOn) { $heldList } else { @() }) | Where-Object { $_ }); notes = @($(if ($built) { $built.Notes } else { @() }) | Where-Object { $_ }) }
    Save-TextSafe $storyFile (ConvertTo-Json $story -Depth 12)
    Write-Log "$($rec.Name): the run waits after Story, as Settings asks: $(@($highlights).Count) moment(s) picked and written down, nothing cut. `"Do the rest for me`" on the Stages tab carries on."
    "Stopped after Story: $(@($highlights).Count) moment(s) picked, nothing cut."
    Remove-ClipJobFile
    return
}
}      # end of sections 1 to 3
else {
    # ---------- carrying on from Story (-FromCut), or keeping one held-back moment after a run (-KeepHeld) ----------
    $isReaction = ((Get-ContentKind) -eq 'reaction'); $und = $null; $built = [pscustomobject]@{ Notes = @() }; $heldList = @(); $momentBy = 'the plain rules'
    $momentsOn = $false; $fromSongs = $false; $useWords = $false; $aiPicks = $null; $yourPicks = @(); $botAlsoFound = 0; $taste = Update-Taste; $highlights = @()
    if ($isReaction) {
        . (Join-Path $PSScriptRoot 'Understand-Recording.ps1'); . (Join-Path $PSScriptRoot 'Reaction-Layers.ps1'); . (Join-Path $PSScriptRoot 'Reaction-Moments.ps1')
        try { $und = Get-RecordingUnderstanding $rec.FullName } catch { Write-Log "$($rec.Name): what was understood of the recording could not be read ($($_.Exception.Message))" }
    }
    if ($FromCut) {
        if (-not (Test-Path -LiteralPath $storyFile)) { throw 'No run is waiting after Story for this recording, so there is nothing to carry on.' }
        $story = Get-Content -LiteralPath $storyFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson
        $momentBy = [string]$story.momentBy; $momentsOn = [bool]$story.momentsOn; $fromSongs = [bool]$story.fromSongs; $useWords = [bool]$story.useWords; $botAlsoFound = [int]$story.botAlsoFound
        if ($null -ne $story.aiCount) { $aiPicks = @(1..([Math]::Max(1, [int]$story.aiCount))) }      # only how many there were is said, in the notes
        $built = [pscustomobject]@{ Notes = @($story.notes | ForEach-Object { $_ } | Where-Object { $_ }) }
        $all = @($story.highlights | ForEach-Object { $_ } | Where-Object { $_ }); $heldAll = @($story.held | ForEach-Object { $_ } | Where-Object { $_ })
        # your calls at Story: a moment you held back is not cut (it joins the held-back list, as yours); one you kept is cut
        $highlights = @($all | Where-Object { -not ($_.PSObject.Properties['hold'] -and $_.hold) })
        foreach ($x in @($all | Where-Object { $_.PSObject.Properties['hold'] -and $_.hold })) {
            $hy = [pscustomobject][ordered]@{ at = [double]$x.StartSec; clock = ('{0}:{1:00}' -f [int][Math]::Floor([double]$x.StartSec / 60), [int]([double]$x.StartSec % 60)); kind = $(if ($x.PSObject.Properties['ReactionKind']) { [string]$x.ReactionKind } else { '' }); nominatedBy = 'the rules, which had kept it'; why = 'You held this moment back at Story, before anything was cut.'; about = $(if ($x.PSObject.Properties['SongId']) { [int]$x.SongId } else { $null }); attachedTo = $null; decidedBy = 'you' }
            if ($x.PSObject.Properties['Moment'] -and $x.Moment) { $hy | Add-Member -NotePropertyName moment -NotePropertyValue $x.Moment }
            $heldList += $hy
        }
        foreach ($k in $heldAll) { if ($k.PSObject.Properties['keep'] -and $k.keep) { $highlights += (ConvertTo-KeptHighlight $k) } else { $heldList += $k } }
        $yourPicks = @($highlights | Where-Object { [string]$_.Source -eq 'you' -and -not $_.PSObject.Properties['KeptOver'] })
        $rank = 0; foreach ($h in $highlights) { $rank++; $h | Add-Member -NotePropertyName Rank -NotePropertyValue $rank -Force }
        Write-Log "$($rec.Name): carrying on from Story: $(@($highlights).Count) moment(s) to cut$(if (@($highlights | Where-Object { $_.PSObject.Properties['KeptOver'] }).Count) { ", $(@($highlights | Where-Object { $_.PSObject.Properties['KeptOver'] }).Count) of them kept by you over the rules" })$(if (@($heldList | Where-Object { [string]$_.decidedBy -eq 'you' }).Count) { ", $(@($heldList | Where-Object { [string]$_.decidedBy -eq 'you' }).Count) held back by you" })"
    } else {
        $kdir = Get-RecordingClipsFolder $rec.FullName; $momFile = Join-Path $kdir 'moments.json'
        if (-not (Test-Path -LiteralPath $momFile)) { throw 'No held-back moments are on record for this recording.' }
        $mom = Get-Content -LiteralPath $momFile -Raw -Encoding UTF8 | ConvertFrom-ClipJson
        $want = 0.0; if (-not [double]::TryParse($KeepHeld, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$want)) { throw "'$KeepHeld' is not a second of the recording." }
        $heldAll = @($mom.heldBack | ForEach-Object { $_ } | Where-Object { $_ }); $pick = $heldAll | Where-Object { [Math]::Abs([double]$_.at - $want) -lt 0.26 } | Select-Object -First 1
        if (-not $pick) { throw "No held-back moment is on record at $KeepHeld seconds of this recording." }
        $momentBy = [string]$mom.decidedBy; $momentsOn = $true; $fromSongs = $true; $built = [pscustomobject]@{ Notes = @($mom.notes | ForEach-Object { $_ } | Where-Object { $_ }) }
        $heldList = @($heldAll | Where-Object { -not [object]::ReferenceEquals($_, $pick) }); $script:madeBefore = @($mom.made | ForEach-Object { $_ } | Where-Object { $_ })
        $kh = ConvertTo-KeptHighlight $pick; $top = 0
        foreach ($e0 in @($(if (Test-Path -LiteralPath (Join-Path $kdir 'clips.json')) { Get-Content -LiteralPath (Join-Path $kdir 'clips.json') -Raw -Encoding UTF8 | ConvertFrom-ClipJson }) | ForEach-Object { $_ })) { if ([string]$e0.clip -match ' highlight (\d+) at ') { $top = [Math]::Max($top, [int]$Matches[1]) } }
        $kh | Add-Member -NotePropertyName Rank -NotePropertyValue ($top + 1) -Force; $highlights = @($kh)
        Write-Log "$($rec.Name): keeping the moment at $([string]$pick.clock) that was held back, as you asked. The rule had said: $([string]$pick.why)"
    }
    if (-not $highlights) { Write-Log "$($rec.Name): nothing is left to cut after your calls at Story"; if ($FromCut) { try { if ($momentsOn) { Save-MomentsFile (Get-RecordingClipsFolder $rec.FullName) $rec.Name @() $heldList @($built.Notes) $momentBy }; Set-StoryAside } catch { Add-SilentError $_ } }; Remove-ClipJobFile; 'Nothing to cut: every moment was held back.'; return }
}

# ---------- 4. Cut the clips (no re-encode, so no quality loss) ----------
$outDir = Get-RecordingClipsFolder $rec.FullName
# Running again on the same recording never deletes. What was found and made for it before is set aside, whole,
# in Earlier\<date and time> inside the recording's clips folder (Move-ClipsAside in Common.ps1).
if (-not $appendOnly -and (Test-Path $outDir)) {      # keeping one more moment after a run adds to what is there: nothing is set aside
    $aside = Move-ClipsAside $outDir $rec.BaseName
    if ($aside) { Write-Log "$($rec.Name): the clips found and made before were kept, set aside in its Earlier folder ($(Split-Path $aside -Leaf))" }
    Write-Ledger @(Read-Ledger | Where-Object { -not ($_.recording -eq $rec.Name -and -not $_.label) })
}
New-Item -ItemType Directory -Force $outDir | Out-Null
$lines = @("Highlights from $($rec.Name)", "Found $(Get-Date -Format 'yyyy-MM-dd HH:mm')", '',
           "Picked by: $(if ($null -ne $aiPicks) { "Claude ($($aiPicks.Count) moments worth keeping)" } elseif ($fromSongs) { "what was understood of the recording (the reactions to $(@(Get-UnderstoodSongs $und).Count) song(s)), then loudness" } else { "loudness$(if ($useWords) { ' + what was said' })" })$(if ($yourPicks) { " + $($yourPicks.Count) of your own live clips" })",
           "Weights: loudness $($taste.loud), reactions $($taste.reactions), talking $($taste.talk)$(if ($taste.learned) { " (learned from $($taste.kept) posted and $($taste.deleted) deleted clips)" } else { " (defaults; $($taste.kept) posted and $($taste.deleted) deleted so far, needs 5 of each to start learning)" })")
if ($yourPicks) { $lines += "Of your $($yourPicks.Count) live clips, the bot would have found $botAlsoFound on its own." }
$lines += @('', 'Rank  Who  Starts at  Loud   Reactions  File')
if ($appendOnly) { $lines = @(); $hlTxt = Join-Path $outDir 'highlights.txt'; if (Test-Path -LiteralPath $hlTxt) { $lines = @(Get-Content -LiteralPath $hlTxt -Encoding UTF8) }; $lines += @('', "Kept by you afterwards, $(Get-Date -Format 'yyyy-MM-dd HH:mm'), though the rules had held it back:") }
$cutN = 0; $clips = @(); $ledger = @(Read-Ledger); $script:titles = @(); $script:madeMoments = @(); $script:crewDesk = @()
foreach ($h in ($highlights | Sort-Object StartSec)) {
    $cutN++; Set-HlProgress (65 + [int](15 * $cutN / [Math]::Max(1, @($highlights).Count))) 'cutting' "Cutting clip $cutN of $(@($highlights).Count)"
    $name = "{0} highlight {1:00} at {2}.mp4" -f $rec.BaseName, $h.Rank, ((Format-Time $h.StartSec) -replace ':', '-')
    $out = Join-Path $outDir $name
    $r = Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', "$($h.StartSec)", '-i', $rec.FullName, '-t', "$($h.Length)", '-map', '0', '-c', 'copy', '-movflags', '+faststart', $out)
    if ($r.ExitCode -ne 0) { Write-Log "cut failed for $name : $($r.Error)"; continue }
    $clips += [pscustomobject]@{ Path = $out; Peak = [Math]::Max(0, $h.PeakSec - $h.StartSec) }
    $lines += "{0,-5} {1,-4} {2,-10} {3,-6} {4,-10} {5}" -f $h.Rank, $h.Source, (Format-Time $h.StartSec), $h.Loud, $h.Reactions, $name
    # Why it was picked, and what the tool thinks the hook and the payoff are. Shown in Clip Review and kept in clips.json.
    $peakIn = [Math]::Max(0, $h.PeakSec - $h.StartSec); $peakAt = [TimeSpan]::FromSeconds($peakIn).ToString('m\:ss')
    $said = if ($h.PSObject.Properties['Said'] -and $h.Said) { ([string]$h.Said) } else { '' }
    if ($said.Length -gt 110) { $said = $said.Substring(0, 110).TrimEnd() + '...' }
    $title = if ($h.PSObject.Properties['Title']) { [string]$h.Title } else { '' }
    # a headline or an order you gave at the Story writer's desk while the run waited: said in the clip's history as yours, further down
    if ($h.PSObject.Properties['TitleBy'] -and [string]$h.TitleBy -eq 'you') { $script:crewDesk += [pscustomobject]@{ clip = [IO.Path]::GetFileNameWithoutExtension($name); what = "Headline changed to `"$title`"."; why = $(if ($h.PSObject.Properties['TitleWas'] -and [string]$h.TitleWas) { "The Story writer had written: `"$([string]$h.TitleWas)`"." } else { 'No headline had been written.' }) + ' You wrote it while the run waited at the Story writer''s desk.'; key = 'desk:story:headline'; title = $true } }
    if ($h.PSObject.Properties['RankBy'] -and [string]$h.RankBy -eq 'you') { $script:crewDesk += [pscustomobject]@{ clip = [IO.Path]::GetFileNameWithoutExtension($name); what = "Moved to number $([int]$h.Rank)."; why = "It was number $([int]$h.RankWas). You changed the order while the run waited at the Story writer's desk, and the clips were cut in your order."; key = 'desk:story:rank'; title = $false } }
    # Reactions: which song this clip belongs to (the one playing in it, else the one that stopped just before it), for the
    # song card, the lyrics and the headline later on. $null when the recording was not understood or no song is near.
    $songNote = $null
    if ($und) { $sid = 0; if ($h.PSObject.Properties['SongId']) { $sid = [int]$h.SongId }; $songNote = Get-SongForMoment $und $h.StartSec $h.Length $sid }
    $mo = $null; if ($h.PSObject.Properties['Moment']) { $mo = $h.Moment }
    if ($mo) {
        $songObj = Get-UnderstoodSongs $und | Where-Object { [int]$_.id -eq [int]$h.SongId } | Select-Object -First 1
        $why = "The recording was understood first. This is the reaction to $(Get-SongLabel $songObj): $([int][Math]::Round([double]$mo.songSeconds)) s of the song, then what is said after it$(if (@($mo.cuts).Count) { ", with $(@($mo.cuts).Count) stretch(es) cut out" }). Decided by $(if ([string]$mo.decidedBy -eq 'the AI') { 'the AI, held to the plain rules' } else { 'the plain rules (the AI was not used)' })."
        if ([string]$mo.standsAloneBy -eq 'the AI') { $why += " Why it stands alone: $([string]$mo.standsAlone)" }
        $hookNote = if ([string]$mo.headline) { "First three seconds: $([string]$mo.firstThreeSeconds.sees)" } else { 'No headline: the finder knows the song and what is said after it, not the point. Write one on the Edit tab.' }
        $endsOn = [string]$mo.after.endsOn; if ($endsOn -match '^a sentence end \(a full stop heard after .* at (\d+:\d\d(?::\d\d)?)\)$') { $endsOn = "a full stop at $($Matches[1])" }
        $payNote = "$(if ([string]$mo.reaction.what -ne $script:MomentNotWritten) { [string]$mo.reaction.what + ' ' })Song ends at $peakAt, then their words. Ends on $endsOn."
    } elseif ($h.Source -eq 'bot' -and $h.PSObject.Properties['SongId']) {
        $songObj = Get-UnderstoodSongs $und | Where-Object { [int]$_.id -eq [int]$h.SongId } | Select-Object -First 1
        $kindText = switch ([string]$h.ReactionKind) { 'pause' { 'where it was stopped part-way' } 'during' { 'while it played: the loudest moment over the music' } default { 'right after it stopped' } }
        $why = "The recording was understood first. This is the reaction to $(Get-SongLabel $songObj), $kindText."
        $hookNote = 'No headline: the finder knows the song, not yet what is said about it. Write one on the Edit tab.'
        $payNote = "$(if ([string]$h.ReactionKind -eq 'during') { 'The loudest moment over the song' } else { 'The song stops and the reaction starts' }), $peakAt into the clip."
    } elseif ($h.Source -eq 'opus') {
        $why = [string]$h.Reason; $hookNote = [string]$h.Hook; $payNote = "$([string]$h.PayoffWhat) ($peakAt into the clip)"
    } elseif ($h.Source -eq 'you') {
        $why = 'You clipped this moment live with a hotkey, so it is always included.'
        $hookNote = 'Not worked out. You saw this one happen: write its headline on the Edit tab.'
        $payNote = "About $peakAt into the clip, shortly before you pressed the hotkey."
    } else {
        $why = "The sound jumped well above normal for that part of the stream (loudness score $($h.Loud))."
        if ($h.PSObject.Properties['ReactionWords'] -and $h.ReactionWords) { $why += " Reaction words heard around it: $($h.ReactionWords)." }
        if ($h.PSObject.Properties['FocusWords'] -and $h.FocusWords) { $why += " It matched your `"moments to include`": $($h.FocusWords)." }
        if (-not $useWords) { $why += ' What was said was not checked.' }
        $hookNote = if ($said) { "Guess, from what was said at the big moment: `"$said`"" } else { 'None found: nothing was said at the big moment. Write one on the Edit tab.' }
        $payNote = "The loudest moment, $peakAt into the clip. The tool heard it but has not seen what happens on screen."
    }
    if ($h.PSObject.Properties['KeptOver']) { $why = "You kept this moment yourself, though the rules had held it back. The rule said: $([string]$h.KeptOver)$(if ($mo) { ' It is cut as the rules had built it.' } else { ' It is cut the plain way: a stretch around where it was nominated.' })"; if (-not $mo) { $hookNote = 'Not written. You chose this one: write its headline on the Edit tab.'; $payNote = "Where it was nominated, $peakAt into the clip." } }
    $lines += "      Why:    $why"; $lines += '      Hook:   ' + $(if ($title) { '"' + $title + '" - ' } else { '' }) + $hookNote; $lines += "      Payoff: $payNote"
    if ($und) { $lines += '      Song:   ' + $(if ($songNote) { "$(Get-SongLabel $songNote), which $($songNote.relation)" } else { 'no song was found playing in or just before this clip' }) }
    if ($mo) {
        $lines += '      Pieces: ' + ((@($mo.pieces | ForEach-Object { "$(Format-MomentClock ([double]$_.start)) to $(Format-MomentClock ([double]$_.end)) ($($_.what))" })) -join ', ') + ". $([Math]::Round([double]$mo.length, 1)) s in all, $([int](100 * [double]$mo.songShare)) percent of it the song."
        foreach ($cx in @($mo.cuts)) { $lines += "      Cut:    $(Format-MomentClock ([double]$cx.start)) to $(Format-MomentClock ([double]$cx.end)): $($cx.why)" }
        $lines += "      Opens:  $(Get-MomentOpensText $mo)"
        $lines += "      Share:  $(Get-MomentShareText $mo)"
        foreach ($kp in @(Get-MomentKeptPauses $mo)) { $lines += "      Kept:   $([string]$kp.why)" }
        $lines += "      Ends:   on $([string]$mo.after.endsOn)"
    }
    $entry = [pscustomobject]@{ clip = [IO.Path]::GetFileNameWithoutExtension($name); title = $title; reason = $(if ($h.PSObject.Properties['Reason']) { [string]$h.Reason } else { '' }); score = $h.Final
                                why = $why; hookNote = $hookNote; payoffNote = $payNote; payoff = $peakIn; source = $h.Source; loud = $h.Loud }
    if ($h.Source -eq 'opus' -and $script:PickerLogin) { $entry | Add-Member -NotePropertyName aiLogin -NotePropertyValue ([string]$script:PickerLogin.Name); $entry | Add-Member -NotePropertyName aiSwitch -NotePropertyValue ([string]$script:PickerLogin.Switch) }      # which Claude login picked it
    if ($und) { $entry | Add-Member -NotePropertyName song -NotePropertyValue $songNote }      # only on a recording that was understood first (Reactions)
    # where the clip sits in the recording (the clip maker lines the understood words, the song's clock and the lyric lines up with it),
    # and whether it still needs a headline: one is only ever written (by the AI, or typed in Found clips), never taken from what was heard
    $entry | Add-Member -NotePropertyName recStart -NotePropertyValue ([double]$h.StartSec); $entry | Add-Member -NotePropertyName recLength -NotePropertyValue ([double]$h.Length)
    $entry | Add-Member -NotePropertyName needsHeadline -NotePropertyValue (-not ([string]$title).Trim())
    # a Reactions clip: the moment it is (its three parts, the pieces kept and what was cut with the reason for each, who
    # decided), and the candidates about the same song that were held back. The clip maker cuts the found clip to the pieces.
    if ($mo) {
        $entry | Add-Member -NotePropertyName moment -NotePropertyValue (ConvertTo-MomentNote $mo)
        $entry | Add-Member -NotePropertyName heldBack -NotePropertyValue @($heldList | Where-Object { $null -ne $_.about -and [int]$_.about -eq [int]$mo.song.id } | Select-Object -Property * -ExcludeProperty moment)
        $script:madeMoments += [pscustomobject][ordered]@{ clip = $entry.clip; song = $mo.song; songSpan = $mo.songSpan; after = $mo.after; length = $mo.length; pieces = @($mo.pieces).Count; cuts = @($mo.cuts).Count; decidedBy = $mo.decidedBy }
    }
    # a moment you kept over the rules: the record says it was you, and what the rule had said
    if ($h.PSObject.Properties['KeptOver']) { $entry | Add-Member -NotePropertyName keptOver -NotePropertyValue ([pscustomobject][ordered]@{ by = 'you'; at = (Get-Date -Format 's'); rule = [string]$h.KeptOver }) }
    $script:titles += $entry
    $ledger += [pscustomobject]@{ clip = (Join-Path $rec.BaseName $name); recording = $rec.Name; startSec = $h.StartSec; loud = $h.Loud; reactions = $h.Reactions; talk = $h.Talk; source = $h.Source; created = (Get-Date -Format 's'); label = $null }
}
if ($momentsOn) {
    if (-not $appendOnly) {
    $lines += @('', "Held back (not made into clips): $(if ($heldList) { $heldList.Count } else { 'none' })")
    foreach ($hx in $heldList) { $lines += "  at $($hx.clock)  $($hx.why)" }
    $lines += @('', 'Measured only: these clips were chosen from word times, the song''s clock and sound levels.')
    }
    if ($appendOnly) { $script:madeMoments = @($script:madeBefore) + @($script:madeMoments | Where-Object { $_ }) + @($script:titles | Where-Object { -not $_.PSObject.Properties['moment'] } | ForEach-Object { [pscustomobject][ordered]@{ clip = $_.clip; keptBy = 'you' } }) }
    try { Save-MomentsFile $outDir $rec.Name $script:madeMoments $heldList @($built.Notes) $momentBy } catch { Write-Log "$($rec.Name): the list of moments could not be saved ($($_.Exception.Message))" }
}
Set-HlProgress 82 'recording' 'Writing down what was found'
$lines | Set-Content -Path (Join-Path $outDir 'highlights.txt') -Encoding utf8
if ($script:titles -and -not $appendOnly) { [IO.File]::WriteAllText((Join-Path $outDir 'clips.json'), (ConvertTo-Json @($script:titles) -Depth 8), (New-Object Text.UTF8Encoding($false))) } elseif ($script:titles) { foreach ($t0 in $script:titles) { $v0 = @{}; foreach ($pr in $t0.PSObject.Properties) { if ($pr.Name -ne 'clip' -and $null -ne $pr.Value) { $v0[$pr.Name] = $pr.Value } }; Update-ClipMeta (Join-Path $outDir 'clips.json') ([string]$t0.clip) $v0 } }
# the record of stages (Stages.ps1): each found clip says where it is (Understand, Story and Cut are done) and who decided what
try { . (Join-Path $PSScriptRoot 'Stages.ps1'); [void](Save-RecordingStages $outDir) } catch { Write-Log "$($rec.Name): the record of stages could not be written ($($_.Exception.Message))" }
# the clip record (Clip-Record.ps1): every clip found here gets its record now, before anything is made from it, because a make reads its record and a clip with none is not made.
# Stage found, or designed when the moment has its pieces and a written headline. A failure is said and the clips are left without one (the clip maker then says so, and makes nothing).
try { . (Join-Path $PSScriptRoot 'Clip-Record.ps1'); foreach ($t0 in @($script:titles | Where-Object { $_ })) { [void](New-ClipRecord (Join-Path $outDir 'clips.json') ([string]$t0.clip) 'new' $rec.FullName) } } catch { Add-SilentError $_; Write-Log "$($rec.Name): the clips' records could not be written ($($_.Exception.Message)), so they will not be made until each has one" }
# your calls at Story go into each clip's history as yours; a run that waited after Story has now been carried on
try { foreach ($t0 in @($script:titles | Where-Object { $_.PSObject.Properties['keptOver'] })) { Add-ClipHistory (Join-Path $outDir 'clips.json') ([string]$t0.clip) 'story' 'you' 'Kept this moment, though the rules had held it back.' "The rule had said: $([string]$t0.keptOver.rule) Your call: it was cut and made like any other." } } catch { Write-Log "$($rec.Name): your call at Story could not be written into the history ($($_.Exception.Message))" }
try { foreach ($cd in @($script:crewDesk)) { if ($cd.title) { Update-ClipMeta (Join-Path $outDir 'clips.json') ([string]$cd.clip) @{ titleBy = 'you' } -OnlyIfExists }; Add-ClipHistory (Join-Path $outDir 'clips.json') ([string]$cd.clip) 'story' 'you' ([string]$cd.what) ([string]$cd.why) '' ([string]$cd.key) } } catch { Write-Log "$($rec.Name): what you changed at the Story writer's desk could not be written in the history ($($_.Exception.Message))" }
if ($FromCut) { try { Set-StoryAside } catch { Add-SilentError $_ } }
Write-Ledger $ledger
Write-Log "$($rec.Name): cut $($clips.Count) highlight clips ($($yourPicks.Count) from your live clips, words used: $useWords)"

# ---------- the seats: a run stops at a seat that is yours, or set to wait for you ----------
# The Editor's and the Designer's desks come before a clip is made: the found clips are cut, nothing is made, and the
# Stages tab says where they wait. "Hand on" there makes them (Invoke-CrewHandOn in Seats.ps1).
$crewHold = ''; try { $crewHold = [string](Get-CrewNextWait 'editor') } catch { Add-SilentError $_ }
$crewClips = @($clips | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Path) })
if ($crewHold -in 'editor', 'designer' -and -not $NoFormat) {
    try { foreach ($cb in $crewClips) { Set-CrewClipWait (Join-Path $outDir 'clips.json') $cb $crewHold; Save-ClipStages (Join-Path $outDir 'clips.json') $cb } } catch { Write-Log "$($rec.Name): the wait at $(Get-CrewThe $crewHold)'s desk could not be written down ($($_.Exception.Message))" }
    Write-Log "$($rec.Name): the run waits at $(Get-CrewThe $crewHold)'s desk, as Seats asks: $($crewClips.Count) clip(s) cut, nothing made yet. `"Hand on`" on the Stages tab carries on."
    $NoFormat = $true
}

# ---------- 5. Formatted versions and the gallery page ----------
if (-not $NoFormat) {
    $converter = Join-Path $PSScriptRoot 'Convert-Clip.ps1'; $storyMaker = Join-Path $PSScriptRoot 'Make-Story.ps1'
    # With two or more formats turned on in Settings, each moment gets ONE finished clip that uses them together
    # (a Story mix), not one clip per format. The found clip itself is always kept as the original.
    $rawSet = $null; try { $rawSet = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }
    $on = @(); foreach ($pair in @(@('hook', 'layoutHook'), @('gameplay', 'layoutGameplay'), @('story', 'layoutStory'), @('fill', 'layoutFill'), @('fit', 'layoutFit'))) { if ($rawSet -and $rawSet.($pair[1]) -eq $true) { $on += $pair[0] } }
    $invF = [Globalization.CultureInfo]::InvariantCulture; $mkN = 0
    foreach ($c in $clips) {
        Stop-IfAsked 'between two clips being made (the found clips are all cut and recorded)'
        $mkN++; Set-HlProgress (84 + [int](14 * ($mkN - 1) / [Math]::Max(1, @($clips).Count))) 'making' "Making clip $mkN of $(@($clips).Count)"
        if ($on.Count -ge 2 -and (Test-Path $storyMaker)) {
            # A Reactions clip that is a moment is the faces from start to end (Convert-Clip.ps1), so there is no switching of
            # layouts for the AI to plan: the mixed clip is made without the planner, and nothing is sent anywhere for it.
            # The settings handed to this run are handed on (the Story maker read the saved settings whatever was asked).
            $moreS = ''; if (@($script:titles | Where-Object { $_.clip -eq [IO.Path]::GetFileNameWithoutExtension($c.Path) -and $_.PSObject.Properties['moment'] }).Count) { $moreS += ' -NoPlan' }
            if ($SettingsOverride -and (Test-Path $SettingsOverride)) { $moreS += " -SettingsOverride `"$SettingsOverride`"" }
            $p = Start-ClipChild -Wait -Script $storyMaker -More "-Path `"$($c.Path)`" -Formats `"$($on -join ',')`" -PeakOffset $(([double]$c.Peak).ToString('0.0', $invF)) -Quiet$moreS"
            if ($p.ExitCode -ne 0) { Write-Log "$([IO.Path]::GetFileName($c.Path)): the mixed clip could not be made (see the lines above)" }
        } else { & $converter -Path $c.Path -PeakOffset $c.Peak -Quiet -SettingsOverride $SettingsOverride }
    }
    if ($on.Count -ge 2) { Write-Log "$($rec.Name): made one mixed clip per moment from $($on -join ', ')" }
    # Ops (Seats.ps1): a clip the Gate's measured checks refused goes back to the seat whose stage failed, inside the caps. No AI is asked.
    try { foreach ($ol in @(Invoke-CrewOps $outDir $crewClips $SettingsOverride)) { Write-Log "ops: $ol" } } catch { Write-Log "$($rec.Name): Ops could not send the refused clips back ($($_.Exception.Message))" }
    if ($crewHold -eq 'gate') { try { foreach ($cb in $crewClips) { Set-CrewClipWait (Join-Path $outDir 'clips.json') $cb 'gate'; Save-ClipStages (Join-Path $outDir 'clips.json') $cb }; Write-Log "$($rec.Name): the clips wait at the Gate's desk, as Seats asks. Nothing goes on to Post until you hand on." } catch { Write-Log "$($rec.Name): the wait at the Gate's desk could not be written down ($($_.Exception.Message))" } }
    # "runWaits": "never": every finished version that passed its check goes into the post queue by itself. Nothing is posted.
    if ($runWaits -eq 'never') { try { $nq = Save-RecordingToPost $outDir @($clips | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Path) }); Write-Log "$($rec.Name): runs are set to wait never, so $nq finished clip(s) that passed their check were put in the post queue. Nothing is posted without your yes." } catch { Write-Log "$($rec.Name): the checked clips could not be put in the post queue ($($_.Exception.Message))" } }
}
Set-HlProgress 99 'finishing' 'Finishing'
& (Join-Path $PSScriptRoot 'New-Gallery.ps1') | Out-Null
Write-Log "$($rec.Name): highlights done"; Remove-ClipJobFile
"Done: $($clips.Count) highlights in $outDir"
