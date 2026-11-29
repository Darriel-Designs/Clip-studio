# Routes for the clip editor (Web\pages\editor; today Clip-Editor.ps1). It edits a FINISHED clip: the page keeps every edit (trims, cuts, splits, caption lines, sounds,
# markers, 80 steps of undo) as page state, exactly as today, and only "Make the clip again", "Previous version" and "Send markers to the AI" change a file: each is a job
# running Change-Clip.ps1, the same script with the same arguments the WPF editor passes. Every word and number the page shows comes from here. What the editor knows about a
# clip and what it asks the clip maker for is the engine's Editor-Model.ps1 (moved there from this file, engine piece P11); this file only checks names against the engine's
# own lists, starts the jobs, cancels them and answers. ASCII-only source. No Windows-only call of its own.
#   GET  /api/editor?clip=<rel>        the clip as the editor opens it (Get-EditorModel): lengths, how it lines up with its found clip, payoff, sounds, whether Undo can go back;
#                                       with no clip (or one that is not a finished clip), Clip = null and the empty state's words
#   GET  /api/editor/sounds            your sounds (the files in the sounds folder, Get-EditorSoundList)
#   GET  /api/editor/sound?name=       one of those files, to hear it (Range, through Out-ClipFile); only a name the list holds
#   GET  /api/editor/strip?clip=<rel>  the picture strip of the video track (Get-EditorStrip: one ffmpeg tile, kept in the temp folder by the file's time)
#   POST /api/editor/cues     { clip }                       a job: Get-ClipCues.ps1 (the caption lines saved with the clip, else what Whisper hears), as on every open today
#   POST /api/editor/make     { clip, undo } | { clip, edits: { cuts, captionCues?, sounds? }, start?, end? }   a job: Change-Clip.ps1 -Undo | -Remake -EditsFile [-StartSecond] [-EndSecond]
#   POST /api/editor/ask      { clip, marks: [{ at, atClip, note }] }   a job: Change-Clip.ps1 -Ask <the markers' notes, each at its moment> (the AI editor)
#   POST /api/editor/addsound  (the file's own bytes, one guarded POST: Register-ClipUpload, wav mp3 m4a ogg, up to 15 MB)   "Add a file...": the kind is read from the bytes, the
#                                       file is kept in the sounds folder under a clean new name (never over another), and the answer lists your sounds
# Cancel (POST /api/jobs/cancel) of any of the three: when the script that runs takes -StopFile (Test-EditorScriptTakesStop reads its param block), it was given one, and Cancel
# writes it and gives the script 8 s to end by itself ("cancelled", its ffmpeg with it); otherwise, or when it does not end in time, its process tree is ended as before.
# Test mode only (-TestHooks, Serve-ClipStudio.ps1 -Seam): SoundsDir points the sounds folder at a temp folder (today it is the app's tools\sounds, which no test may write), and
# StandIn=Change-Clip.ps1>Tests/Web-Editor-Standin.ps1 runs the stand-in in Change-Clip.ps1's place (it records what it was asked and changes nothing, except that for -Undo it
# runs the real script: that calls no AI and makes nothing new). The routes below only ever call Start-ClipJobChild 'Change-Clip.ps1'.
. (Join-Path $script:CoreRoot 'Editor-Model.ps1')

# The sounds folder: the engine's (Get-EditorSoundsDir: CLIP_SOUNDS_DIR, else the app's tools\sounds), or, in test mode only, the SoundsDir seam.
function Get-EdSoundDir {
    $seam = Get-ClipSeam 'SoundsDir'; if ($seam) { return $seam }
    return (Get-EditorSoundsDir)
}
# A finished clip named by the page, as the engine lists it (Resolve-ClipFile), with the editor's own name test.
function Resolve-EdClip([string]$rel) {
    $f = Resolve-ClipFile $rel; if (-not $f) { return $null }
    if (-not (Test-EditorClipName $f.BaseName)) { return $null }
    return $f
}
function Get-EdTempFile([string]$what, [string]$ext = '.json') { return (Join-Path ([IO.Path]::GetTempPath()) ("clipstudio-web-editor-$what-" + [Guid]::NewGuid().ToString('N') + $ext)) }
# The editor's one job at a time on a clip (today $script:job): a make, an undo or an ask on the same clip refuse each other.
function Test-EdBusy([string]$key) {
    foreach ($j in @($ClipShared.Jobs.Values)) { if ($j.Kind -in 'editor.make', 'editor.ask' -and $j.Key -eq $key) { Update-ClipJobState $j; if ($j.State -eq 'running') { return $true } } }
    return $false
}
# Does the script Start-ClipJobChild will run for $Script (the app's own, or its test stand-in) take -StopFile?
function Test-EdTakesStop([string]$Script) {
    $run = Get-ClipStandIn $Script; if (-not $run) { $run = $Script }
    $full = Resolve-InsideRoot $script:CoreRoot $run
    return [bool]($full -and (Test-EditorScriptTakesStop $full))
}
# Starts one of the editor's jobs: the request's arguments, plus -StopFile when that script takes it.
function Start-EdChild([string]$Script, $Req, [string]$ResultFile) {
    $a = @($Req.Args); if (Test-EdTakesStop $Script) { $a += @('-StopFile', (Get-EditorStopFile $ResultFile)) }
    $r = Start-ClipJobChild $Script $a
    $r.ResultFile = $ResultFile; $r.Note = $Req.Note; return $r
}
# Cancel: the stop file first when the script was given one; the process tree when it was not, or when it has not ended by itself in time.
function Stop-EdChild($Job, [string]$Script) {
    if ((Test-EdTakesStop $Script) -and (Stop-EditorJob $Job.Process (Get-EditorStopFile $Job.ResultFile) 8000)) { return }
    Stop-ClipJobProcess $Job.Process
}

# ---------- reading ----------
Register-ClipRoute -Method GET -Page editor -Path '/api/editor' -Handler {
    param($R)
    $rel = Get-ClipQuery $R 'clip'
    $f = $(if ($rel) { Resolve-EdClip $rel } else { $null })
    $clip = $null; if ($f) { $clip = Get-EditorModel $f (Get-RelPath $f.FullName) }
    Out-ClipJson ([ordered]@{ Clip = $clip; Asked = [string]$rel; Found = [bool]$clip; Sounds = @(Get-EditorSoundList (Get-EdSoundDir)); SoundDir = (Split-Path (Get-EdSoundDir) -Leaf) })
}
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/sounds' -Handler { param($R) Out-ClipJson @(Get-EditorSoundList (Get-EdSoundDir)) }
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/sound' -Handler {
    param($R)
    $n = [string](Get-ClipQuery $R 'name')
    $f = @(Get-EditorSounds (Get-EdSoundDir) | Where-Object { [string]::Equals($_.Name, $n, $script:PathCmp) }) | Select-Object -First 1
    if (-not $f) { return (Out-ClipError 404 'Not one of your sounds.') }
    Out-ClipFile $f.FullName
}
Register-ClipRoute -Method GET -Page editor -Path '/api/editor/strip' -Handler {
    param($R)
    $f = Resolve-EdClip ([string](Get-ClipQuery $R 'clip')); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    $strip = Get-EditorStrip $f
    if (-not $strip) { return (Out-ClipError 404 'No picture strip could be made of this clip.') }
    Out-ClipFile $strip
}

# ---------- jobs ----------
# M22: Background: the editor starts it by itself when a clip is opened (page.js startListening); the quit asks nothing about it
Register-ClipJob -Page editor -Name cues -Background -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    $res = Get-EdTempFile 'cues'
    $q = Get-EditorCuesRequest $f $res; if ($q.Status) { return (Out-ClipError $q.Status $q.Said) }
    return (Start-EdChild 'Get-ClipCues.ps1' $q $res)
} -Progress { param($Job) 'Listening to the clip for what is said.' } -Cancel { param($Job) Stop-EdChild $Job 'Get-ClipCues.ps1' }

Register-ClipJob -Page editor -Name make -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-EdBusy ([string]$Body.clip)) { return (Out-ClipError 409 'Already working on this.') }
    $res = Get-EdTempFile 'make'
    $q = Get-EditorMakeRequest $f $Body $res (Get-EdSoundDir); if ($q.Status) { return (Out-ClipError $q.Status $q.Said) }
    return (Start-EdChild 'Change-Clip.ps1' $q $res)
} -Progress { param($Job) $(if ($Job.Note -like 'previous version*') { 'Going back to the earlier version.' } else { 'Making the clip again with your edits.' }) } -Cancel { param($Job) Stop-EdChild $Job 'Change-Clip.ps1' }

Register-ClipJob -Page editor -Name ask -Key { param($Body) [string]$Body.clip } -Start {
    param($Body)
    $f = Resolve-EdClip ([string]$Body.clip); if (-not $f) { return (Out-ClipError 404 'Not a finished clip.') }
    if (Test-EdBusy ([string]$Body.clip)) { return (Out-ClipError 409 'Already working on this.') }
    $res = Get-EdTempFile 'ask'
    $q = Get-EditorAskRequest $f $Body.marks $res; if ($q.Status) { return (Out-ClipError $q.Status $q.Said) }
    return (Start-EdChild 'Change-Clip.ps1' $q $res)
} -Progress { param($Job) 'The AI editor is reading your markers and changing the clip.' } -Cancel { param($Job) Stop-EdChild $Job 'Change-Clip.ps1' }

# ---------- adding a sound file: one guarded upload of the file's own bytes (today a file dialog's copy, Clip-Editor.ps1:630-633) ----------
Register-ClipUpload -Page editor -Name addsound -Types wav, mp3, m4a, ogg -Folder 'tools/sounds' -Seam SoundsDir -MaxBytes 15MB -Handler {
    param($R, $Stored)
    Out-ClipDone "added the sound $($Stored.Name) to your sounds ($($Stored.Bytes) bytes)" @{ Name = $Stored.Name; Sounds = @(Get-EditorSoundList (Get-EdSoundDir)) }
}
