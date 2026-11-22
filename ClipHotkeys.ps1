# Clip hotkeys for Streamlabs Desktop
#   F7 = save the last 2 minutes
#   F8 = save the last 5 minutes
#   F9 = save the whole replay buffer (handled by Streamlabs itself, not this script)
# Runs in the system tray. Right-click the tray icon to exit.

$ErrorActionPreference = 'Stop'
$Hotkeys = @(
    @{ Id = 1; Vk = 0x76; Minutes = 2 },   # F7
    @{ Id = 2; Vk = 0x77; Minutes = 5 }    # F8
)
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'

function Write-Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding utf8 } catch {}
}

# Only one copy at a time.
$createdNew = $false
$mutex = New-Object Threading.Mutex($true, 'StreamClipHotkeys', [ref]$createdNew)
if (-not $createdNew) { exit }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class HotkeyWindow : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    public event Action<int> Pressed;
    public HotkeyWindow() { CreateHandle(new CreateParams()); }
    public bool Register(int id, uint vk) { return RegisterHotKey(Handle, id, 0x4000 /* no repeat */, vk); }
    public void Unregister(int id) { UnregisterHotKey(Handle, id); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312 && Pressed != null) Pressed(m.WParam.ToInt32());
        base.WndProc(ref m);
    }
    public void Dispose() { DestroyHandle(); }
}
'@

function Find-Ffmpeg {
    $candidates = @(
        'C:\Program Files\Streamlabs OBS\resources\app.asar.unpacked\node_modules\obs-studio-node\ffmpeg.exe'
    )
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    return $null
}

function Get-RecordingFolder {
    $ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'
    if (Test-Path $ini) {
        $line = Get-Content $ini | Where-Object { $_ -match '^FilePath=' } | Select-Object -First 1
        if ($line) {
            $p = ($line -replace '^FilePath=', '') -replace '\\\\', '\' -replace '/', '\'
            if (Test-Path $p) { return $p }
        }
    }
    return [Environment]::GetFolderPath('MyVideos')
}

function Invoke-Slobs([string]$method) {
    $pipe = New-Object IO.Pipes.NamedPipeClientStream('.', 'slobs', [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
    try {
        $pipe.Connect(2000)
        $w = New-Object IO.StreamWriter($pipe)
        $r = New-Object IO.StreamReader($pipe)
        $w.WriteLine('{"jsonrpc":"2.0","id":1,"method":"' + $method + '","params":{"resource":"StreamingService","args":[]}}')
        $w.Flush()
        $task = $r.ReadLineAsync()
        if (-not $task.Wait(8000)) { throw 'Streamlabs did not answer' }
        return ($task.Result | ConvertFrom-Json)
    } finally { $pipe.Dispose() }
}

function Show-Tip([string]$text, [bool]$isError = $false) {
    $icon = if ($isError) { [Windows.Forms.ToolTipIcon]::Error } else { [Windows.Forms.ToolTipIcon]::Info }
    $script:tray.ShowBalloonTip(4000, 'Clip Studio', $text, $icon)
    Write-Log $text
}

# Every clip you save live is remembered, so the highlight finder can learn what you think is worth clipping.
function Add-Pick([DateTime]$when, [int]$minutes) {
    try { Add-Content -Path (Join-Path $PSScriptRoot 'picks.csv') -Value ("{0},{1}" -f $when.ToString('s'), $minutes) -Encoding ascii } catch {}
}

$script:verticalStarted = @{}
function Start-Vertical([string]$clipPath) {
    if ($script:verticalStarted.ContainsKey($clipPath)) { return }
    $script:verticalStarted[$clipPath] = $true
    $converter = Join-Path $PSScriptRoot 'Convert-Clip.ps1'
    if (-not (Test-Path $converter)) { return }
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$converter`" -Path `"$clipPath`""
    Write-Log "queued vertical conversion: $(Split-Path $clipPath -Leaf)"
}

function Save-Clip([int]$minutes) {
    try {
        $ffmpeg = Find-Ffmpeg
        if (-not $ffmpeg) { Show-Tip 'ffmpeg not found, cannot trim clips.' $true; return }

        try { $model = Invoke-Slobs 'getModel' } catch { Show-Tip 'Streamlabs is not running.' $true; return }
        $state = $model.result.status.horizontal.replayBuffer
        if ($state -ne 'running') { Show-Tip "Replay buffer is not running (state: $state). Start it in Streamlabs." $true; return }

        $folder = Get-RecordingFolder
        $started = (Get-Date).AddSeconds(-2)
        [void](Invoke-Slobs 'saveReplay')
        Add-Pick (Get-Date) $minutes

        # Wait for the new replay file to appear and finish writing.
        $file = $null; $lastSize = -1; $stable = 0
        for ($i = 0; $i -lt 120; $i++) {
            Start-Sleep -Milliseconds 750
            $file = Get-ChildItem $folder -File -Filter 'Replay*' | Where-Object { $_.LastWriteTime -ge $started } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $file) { continue }
            if ($file.Length -gt 0 -and $file.Length -eq $lastSize) { $stable++ } else { $stable = 0 }
            $lastSize = $file.Length
            if ($stable -ge 2) {
                try { $fs = [IO.File]::Open($file.FullName, 'Open', 'Read', 'None'); $fs.Close(); break } catch { $stable = 0 }
            }
        }
        if (-not $file -or $stable -lt 2) { Show-Tip 'Replay file did not appear. Nothing was trimmed.' $true; return }

        $out = Join-Path $folder ("Clip {0}min {1}{2}" -f $minutes, (Get-Date -Format 'yyyy-MM-dd HH-mm-ss'), $file.Extension)
        $ffArgs = @('-hide_banner', '-loglevel', 'error', '-y', '-sseof', "-$($minutes * 60)", '-i', $file.FullName, '-c', 'copy', '-movflags', '+faststart', $out)
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $ffmpeg
        $psi.Arguments = ($ffArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
        $proc = [Diagnostics.Process]::Start($psi)
        $err = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()

        if ($proc.ExitCode -eq 0 -and (Test-Path $out) -and (Get-Item $out).Length -gt 0) {
            Remove-Item $file.FullName -Force
            Show-Tip ("Saved last {0} minutes: {1}" -f $minutes, (Split-Path $out -Leaf))
            Start-Vertical $out
        } else {
            if (Test-Path $out) { Remove-Item $out -Force }
            Show-Tip ("Trim failed, kept the full replay: {0}" -f $file.Name) $true
            Write-Log "ffmpeg exit $($proc.ExitCode): $err"
        }
    } catch {
        Show-Tip ("Clip hotkey error: {0}" -f $_.Exception.Message) $true
    }
}

$script:tray = New-Object Windows.Forms.NotifyIcon
$script:tray.Icon = [Drawing.SystemIcons]::Application
$script:tray.Text = 'Clip Studio: F7 = 2 min, F8 = 5 min'
try { $script:tray.Icon = New-Object Drawing.Icon (Join-Path $PSScriptRoot 'Splitter\ClipSplitter.ico') } catch {}
$menu = New-Object Windows.Forms.ContextMenuStrip
# Clip Studio home: recordings, review, settings, API key - everything in one window.
$openHome = {
    $h = Join-Path $PSScriptRoot 'Clip-Home.ps1'
    if (Test-Path $h) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$h`"" }
}
$homeItem = $menu.Items.Add('Open Clip Studio')
$homeItem.add_Click($openHome)
$openSettings = {
    # Settings is a page inside the Clip Studio window.
    $h = Join-Path $PSScriptRoot 'Clip-Home.ps1'
    if (Test-Path $h) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$h`" -Page settings" }
}
$settingsItem = $menu.Items.Add('Settings...')
$settingsItem.add_Click($openSettings)
$script:tray.add_DoubleClick($openHome)
$reviewItem = $menu.Items.Add('Review clips...')
$reviewItem.add_Click({
    # Manual mode: go through the found clips, describe them, choose formats, then Make / Save / Send to CapCut.
    $r = Join-Path $PSScriptRoot 'Clip-Home.ps1'
    if (Test-Path $r) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$r`" -Page review" }
})
$postItem = $menu.Items.Add('Post to TikTok...')
$postItem.add_Click({
    # Clips saved in Highlights\Posted, one at a time: copy caption, open TikTok's upload page, mark posted.
    # The Post queue is the Post tab in the Clip Studio window.
    $h = Join-Path $PSScriptRoot 'Clip-Home.ps1'
    if (Test-Path $h) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$h`" -Page post" }
})
$galleryItem = $menu.Items.Add('Open highlights gallery')
$galleryItem.add_Click({
    $g = Join-Path $PSScriptRoot 'New-Gallery.ps1'
    if (Test-Path $g) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$g`" -Open" }
})
$exitItem = $menu.Items.Add('Exit Clip Studio')
$exitItem.add_Click({ [Windows.Forms.Application]::Exit() })
$script:tray.ContextMenuStrip = $menu
$script:tray.Visible = $true

$window = New-Object HotkeyWindow
$failed = @()
foreach ($h in $Hotkeys) { if (-not $window.Register($h.Id, $h.Vk)) { $failed += $h.Minutes } }
$window.add_Pressed({
    param($id)
    $h = $Hotkeys | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if ($h) { Save-Clip $h.Minutes }
})

# F9 clips are saved by Streamlabs itself, so watch for new full replay files and convert those too.
# (F7/F8 remove their temporary replay file before this timer can see it.)
$script:startTime = Get-Date
$script:replaySizes = @{}
$script:stableTicks = @{}
$script:highlightsStarted = @{}
# Clips already in Highlights\Posted when this starts are not "new": only later arrivals open the Post queue.
$script:postedSeen = @{}; $script:postedSizes = @{}; $script:postPending = $false
try { Get-ChildItem (Join-Path (Join-Path (Get-RecordingFolder) 'Highlights') 'Posted') -File -Filter *.mp4 -ErrorAction Stop | ForEach-Object { $script:postedSeen[$_.FullName] = $true } } catch { }
function Test-PostQueueAutoOpen {
    $f = Join-Path $PSScriptRoot 'postqueue.json'
    if (Test-Path $f) { try { $p = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($p.autoOpen -eq $false) { return $false } } catch { } }
    return $true
}
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 4000
$script:camProc = $null
$timer.add_Tick({
    # The camera on its own: when Streamlabs starts recording, start recording the camera beside it (Cam-Record.ps1
    # stops by itself when the recording ends). Only when it is switched on in Clip Studio.
    try {
        $cj = Get-Content (Join-Path $PSScriptRoot 'settings.json') -Raw | ConvertFrom-Json
        if ($cj.camRecord -eq $true -and [string]$cj.camDevice -and (-not $script:camProc -or $script:camProc.HasExited) -and (Get-Process 'Streamlabs OBS' -ErrorAction SilentlyContinue)) {
            if ([string](Invoke-Slobs 'getModel').result.status.horizontal.recording -eq 'recording') {
                $script:camProc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Cam-Record.ps1')`""
            }
        }
    } catch { $script:camProc = $null }      # Streamlabs not answering: try again on the next tick
    try {
        $folder = Get-RecordingFolder
        Get-ChildItem $folder -File -Filter 'Replay*' | Where-Object { $_.LastWriteTime -ge $script:startTime } | ForEach-Object {
            if ($script:verticalStarted.ContainsKey($_.FullName)) { return }
            if ($_.Length -gt 0 -and $script:replaySizes[$_.FullName] -eq $_.Length) { Add-Pick $_.LastWriteTime 10; Start-Vertical $_.FullName }
            else { $script:replaySizes[$_.FullName] = $_.Length }
        }
        # Full recordings: once one has finished writing, find its highlights automatically.
        Get-ChildItem $folder -File | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}\.(mp4|mkv|mov)$' -and $_.LastWriteTime -ge $script:startTime -and $_.Length -gt 300MB } | ForEach-Object {
            if ($script:highlightsStarted.ContainsKey($_.FullName)) { return }
            if (Test-Path (Join-Path (Join-Path $folder 'Highlights') $_.BaseName)) { return }
            if ($script:replaySizes[$_.FullName] -eq $_.Length) {
                $script:stableTicks[$_.FullName] = 1 + [int]$script:stableTicks[$_.FullName]
                if ($script:stableTicks[$_.FullName] -ge 5) {
                    $script:highlightsStarted[$_.FullName] = $true
                    # One step for everything after a stream: highlights, splitting into parts under 1 GB, and a single "ready" window.
                    $after = Join-Path $PSScriptRoot 'After-Stream.ps1'
                    $finder = Join-Path $PSScriptRoot 'Find-Highlights.ps1'
                    if (Test-Path $after) {
                        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$after`" -Path `"$($_.FullName)`""
                        Show-Tip "Stream finished: working on $($_.Name)"
                    } elseif (Test-Path $finder) {
                        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$finder`" -Path `"$($_.FullName)`""
                        Show-Tip "Finding highlights in $($_.Name)"
                    }
                }
            } else { $script:replaySizes[$_.FullName] = $_.Length; $script:stableTicks[$_.FullName] = 0 }
        }
        # Post queue: open it by itself when a new clip lands in Highlights\Posted (after the stream if you're live).
        $postedDir = Join-Path (Join-Path $folder 'Highlights') 'Posted'
        if (Test-Path $postedDir) {
            foreach ($f in Get-ChildItem $postedDir -File -Filter *.mp4) {
                if ($script:postedSeen.ContainsKey($f.FullName)) { continue }
                if ($f.Length -gt 0 -and $script:postedSizes[$f.FullName] -eq $f.Length) {
                    $script:postedSeen[$f.FullName] = $true; $script:postPending = $true
                    # Have Claude draft its TikTok caption right away, so it's ready when you open the Post tab.
                    $dp = Join-Path $PSScriptRoot 'Draft-Post.ps1'
                    if (Test-Path $dp) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dp`" -Path `"$($f.FullName)`"" }
                }
                else { $script:postedSizes[$f.FullName] = $f.Length }
            }
        }
        if ($script:postPending -and (Test-PostQueueAutoOpen)) {
            $live = $false
            try { $st = (Invoke-Slobs 'getModel').result.status.horizontal; $live = ($st.streaming -ne 'offline') } catch { }
            if (-not $live) {
                $script:postPending = $false
                $h = Join-Path $PSScriptRoot 'Clip-Home.ps1'
                if (Test-Path $h) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$h`" -Page post"; Write-Log 'new clip in Highlights\Posted: opened the Post tab in Clip Studio' }
            }
        }
    } catch { Write-Log "watch error: $($_.Exception.Message)" }
})
$timer.Start()

Write-Log "started (pid $PID)"
if ($failed.Count) { Show-Tip ("Could not register the hotkey for: {0} min. Another app is using that key." -f ($failed -join ', ')) $true }

try { [Windows.Forms.Application]::Run() }
finally {
    foreach ($h in $Hotkeys) { $window.Unregister($h.Id) }
    $window.Dispose(); $script:tray.Visible = $false; $script:tray.Dispose(); $mutex.ReleaseMutex()
    Write-Log 'stopped'
}
