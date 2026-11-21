# TikTok autopilot: drives Clip Studio's own Edge window (its own profile, signed into TikTok once) through
# TikTok's web uploader: uploads the clip, writes the caption and hashtags, and clicks Post.
# It talks to Edge over the DevTools protocol on a local-only port.
#   .\TikTok-Autopilot.ps1 -Open                      open the window (sign in to TikTok there once)
#   .\TikTok-Autopilot.ps1 -Path <clip> -Caption <text> [-DryRun] [-ResultFile <json>]
#        -DryRun does everything except clicking Post.
# ASCII-only source.
param([string]$Path, [string]$Caption, [switch]$Open, [switch]$DryRun, [string]$ResultFile, [string]$Inspect,
      [switch]$MarkPosted,   # after a real post: move the clip to Highlights\Posted\TikTok and note it in posted-log.csv
      [string]$JobFile,      # a JSON file with path and caption (avoids quoting emoji and apostrophes on a command line)
      [ValidateSet('', 'everyone', 'onlyme')][string]$Privacy = '',   # who can see the post; TikTok's default (Everyone) when not given
      [int]$SoundDb = 999)   # sound volume in dB for this post; the Post tab setting when not given
if ($JobFile) { $job = Get-Content -LiteralPath $JobFile -Raw -Encoding UTF8 | ConvertFrom-Json; $Path = [string]$job.path; $Caption = [string]$job.caption }

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [autopilot] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { } }

$Port = 9333
$UploadUrl = 'https://www.tiktok.com/tiktokstudio/upload'
$ProfileDir = Join-Path $env:LOCALAPPDATA 'ClipStudio\EdgeProfile'
$Edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1

# ---------- the Edge window ----------
function Test-Browser { try { $null = Invoke-RestMethod "http://127.0.0.1:$Port/json/version" -TimeoutSec 2; return $true } catch { return $false } }
function Start-Browser([string]$url = $UploadUrl) {
    if (Test-Browser) { return }
    if (-not $Edge) { throw 'Microsoft Edge was not found.' }
    New-Item -ItemType Directory -Force $ProfileDir | Out-Null
    Start-Process $Edge -ArgumentList @("--remote-debugging-port=$Port", "--remote-allow-origins=http://127.0.0.1:$Port", "--user-data-dir=`"$ProfileDir`"", '--no-first-run', '--no-default-browser-check', '--window-size=1500,1000', '--new-window', $url)
    for ($i = 0; $i -lt 40 -and -not (Test-Browser); $i++) { Start-Sleep -Milliseconds 500 }
    if (-not (Test-Browser)) { throw 'The Clip Studio Edge window did not start.' }
}
function Get-TikTokTab {
    # The extra ForEach matters: Windows PowerShell hands a JSON list back as one object, not as its items.
    $tabs = @(Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 5 | ForEach-Object { $_ } | Where-Object { $_.type -eq 'page' })
    $t = $tabs | Where-Object { $_.url -match 'tiktok\.com' } | Select-Object -First 1
    if (-not $t) { $t = Invoke-RestMethod -Method Put "http://127.0.0.1:$Port/json/new?$([Uri]::EscapeDataString($UploadUrl))" -TimeoutSec 5 }
    return $t
}
# Connects to the TikTok tab. If it doesn't respond (stuck on a "Leave site?" box, for example), closes it and opens a fresh one.
function Connect-TikTok {
    $t = Get-TikTokTab; Connect-Tab $t
    $ok = $false; try { $ok = (Invoke-Js '1' 6000) -eq 1 } catch { }
    if (-not $ok) {
        Write-Log 'TikTok tab was not responding; opening a fresh one'
        # Open the new tab first: closing the only tab would close the whole window.
        $new = Invoke-RestMethod -Method Put "http://127.0.0.1:$Port/json/new?$([Uri]::EscapeDataString($UploadUrl))" -TimeoutSec 10
        try { [void](Invoke-WebRequest "http://127.0.0.1:$Port/json/close/$($t.id)" -UseBasicParsing -TimeoutSec 5) } catch { }
        Connect-Tab $new; Start-Sleep 4
    }
}

# ---------- DevTools protocol over a websocket ----------
$script:ws = $null; $script:msgId = 0
function Connect-Tab($tab) {
    if ($script:ws) { try { $script:ws.Dispose() } catch { } }
    $script:recvTask = $null; $script:recvPart.SetLength(0)
    $script:ws = New-Object Net.WebSockets.ClientWebSocket
    $script:ws.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20)
    [void]$script:ws.ConnectAsync([Uri]$tab.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    # A "Leave site?" box left open from an earlier run freezes the page: accept it if there is one.
    try { [void](Invoke-Cdp 'Page.handleJavaScriptDialog' @{ accept = $true } 3000) } catch { }
    try { [void](Invoke-Cdp 'Page.enable' @{} 5000) } catch { }
}
function Send-Raw([string]$method, $params) {
    $script:msgId++
    $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = $script:msgId; method = $method; params = $params } | ConvertTo-Json -Depth 20 -Compress))
    [void]$script:ws.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $bytes)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
}
# Waits for the next message without ever cancelling a read (a cancelled read breaks the connection):
# an unfinished read is kept and picked up by the next call. Returns $null on timeout.
$script:recvBuf = New-Object byte[] 65536; $script:recvTask = $null; $script:recvPart = New-Object IO.MemoryStream
function Receive-Message([int]$timeoutMs = 30000) {
    $deadline = (Get-Date).AddMilliseconds([Math]::Max(1, $timeoutMs))
    while ($true) {
        if (-not $script:recvTask) { $script:recvTask = $script:ws.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList @(, $script:recvBuf)), [Threading.CancellationToken]::None) }
        $left = [int][Math]::Max(0, ($deadline - (Get-Date)).TotalMilliseconds)
        if (-not $script:recvTask.Wait($left)) { return $null }
        $r = $script:recvTask.Result; $script:recvTask = $null
        $script:recvPart.Write($script:recvBuf, 0, $r.Count)
        if ($r.EndOfMessage) {
            $text = [Text.Encoding]::UTF8.GetString($script:recvPart.ToArray()); $script:recvPart.SetLength(0)
            return $text | ConvertFrom-Json
        }
    }
}
function Invoke-Cdp([string]$method, $params = @{}, [int]$timeoutMs = 30000) {
    $script:msgId++; $id = $script:msgId
    $json = @{ id = $id; method = $method; params = $params } | ConvertTo-Json -Depth 20 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    [void]$script:ws.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $bytes)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    $deadline = (Get-Date).AddMilliseconds($timeoutMs)
    while ((Get-Date) -lt $deadline) {
        $left = [int]($deadline - (Get-Date)).TotalMilliseconds + 100
        $m = Receive-Message $left
        if (-not $m) { break }
        # "Leave site?" and similar boxes would freeze the page: accept them as they appear.
        if ($m.method -eq 'Page.javascriptDialogOpening') { Send-Raw 'Page.handleJavaScriptDialog' @{ accept = $true }; continue }
        if ($m.id -eq $id) { if ($m.error) { throw "$method failed: $($m.error.message)" }; return $m.result }
    }
    throw "$method timed out"
}
# Runs JavaScript in the page and returns its value.
function Invoke-Js([string]$js, [int]$timeoutMs = 30000) {
    $r = Invoke-Cdp 'Runtime.evaluate' @{ expression = $js; returnByValue = $true; awaitPromise = $true } $timeoutMs
    if ($r.exceptionDetails) { throw "page script failed: $($r.exceptionDetails.exception.description)" }
    return $r.result.value
}
function Wait-Js([string]$js, [int]$seconds, [string]$what) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) { $v = $null; try { $v = Invoke-Js $js } catch { }; if ($v) { return $v }; Start-Sleep -Milliseconds 700 }
    throw "timed out waiting for $what"
}

function Write-Result([bool]$ok, [string]$message, [string]$url = '') {
    Write-Log "$(if ($ok) { 'OK' } else { 'FAILED' }): $message"
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (@{ ok = $ok; message = $message; url = $url } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) }
    $message
}

function Send-VideoFile([string]$file) {
    $doc = Invoke-Cdp 'DOM.getDocument' @{ depth = 0 }
    $node = Invoke-Cdp 'DOM.querySelector' @{ nodeId = $doc.root.nodeId; selector = 'input[type=file][accept^="video"]' }
    if (-not $node.nodeId) { throw 'the upload box was not found on the page' }
    [void](Invoke-Cdp 'DOM.setFileInputFiles' @{ nodeId = $node.nodeId; files = @($file) })
}
$FormDumpJs = @'
(() => {
  const ed = Array.from(document.querySelectorAll('[contenteditable=true]')).map(e => ({cls: String(e.className).slice(0,80), text: (e.innerText||'').slice(0,80), role: e.getAttribute('role'), e2e: e.closest('[data-e2e]') && e.closest('[data-e2e]').getAttribute('data-e2e')}));
  const btns = Array.from(document.querySelectorAll('button')).map(b => ({t: (b.innerText||'').trim().slice(0,40), e2e: b.getAttribute('data-e2e'), dis: b.disabled || b.getAttribute('aria-disabled')})).filter(b => b.t || b.e2e);
  const e2e = Array.from(new Set(Array.from(document.querySelectorAll('[data-e2e]')).map(e => e.getAttribute('data-e2e'))));
  const status = Array.from(document.querySelectorAll('*')).filter(e => e.children.length === 0 && /uploaded|uploading|%|processing|cover|who can/i.test(e.textContent||'')).map(e => e.textContent.trim().slice(0,70)).slice(0,20);
  return {url: location.href, editors: ed, buttons: btns.slice(0,50), e2e: e2e.slice(0,100), status: status};
})()
'@
function Send-Key([string]$key, [string]$code, [int]$vk, [int]$modifiers = 0) {
    [void](Invoke-Cdp 'Input.dispatchKeyEvent' @{ type = 'keyDown'; key = $key; code = $code; windowsVirtualKeyCode = $vk; modifiers = $modifiers })
    [void](Invoke-Cdp 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = $key; code = $code; windowsVirtualKeyCode = $vk; modifiers = $modifiers })
}
# Leaves the uploader empty: discards a video that is still sitting in the form, then loads the upload page.
function Reset-Uploader {
    $hasForm = Invoke-Js "!!document.querySelector('[data-e2e=discard_post_button]')"
    if ($hasForm) {
        [void](Invoke-Js "document.querySelector('[data-e2e=discard_post_button]').click()"); Start-Sleep 1
        [void](Invoke-Js "(() => { const b = Array.from(document.querySelectorAll('button')).filter(b => /^discard$/i.test((b.innerText||'').trim()) && b.getAttribute('data-e2e') !== 'discard_post_button'); if (b.length) { b[b.length-1].click(); return true } return false })()"); Start-Sleep 2
    }
    [void](Invoke-Cdp 'Page.navigate' @{ url = $UploadUrl } 60000); Start-Sleep 3
    # Signed out: TikTok sends the upload page to its login page. Say so straight away instead of waiting.
    $state = Wait-Js "(/\/login/.test(location.href) ? 'login' : (document.querySelector('input[type=file][accept^=""video""]') ? 'ready' : ''))" 40 'the upload page'
    if ($state -eq 'login') { throw 'not signed in to TikTok in the Clip Studio window' }
}
# Writes the caption into TikTok's caption box (a rich-text editor), one line at a time, and reads it back.
# Puts the typing cursor at the end of the caption box if focus has wandered off it (TikTok's page sometimes moves it).
$CaptionFocusJs = "(() => { const e = document.querySelector('[data-e2e=caption_container] [contenteditable=true]'); if (!e) return false; if (!(e === document.activeElement || e.contains(document.activeElement))) { e.focus(); const s = window.getSelection(); s.selectAllChildren(e); s.collapseToEnd(); } return true })()"
function Set-TikTokCaption([string]$text) {
    [void](Invoke-Js "(() => { const e = document.querySelector('[data-e2e=caption_container] [contenteditable=true]'); e.scrollIntoView({block: 'center'}); e.focus(); return true })()")
    Send-Key 'a' 'KeyA' 65 2; Start-Sleep -Milliseconds 200; Send-Key 'Backspace' 'Backspace' 8; Start-Sleep -Milliseconds 300
    $lines = $text -split "`r?`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        # Type hashtags one at a time and close TikTok's suggestion list after each, so it does not swallow the text.
        $parts = [regex]::Split($line, '(#[\w]+)') | Where-Object { $_ -ne '' }
        foreach ($p in $parts) {
            [void](Invoke-Js $CaptionFocusJs)
            if (-not $p.StartsWith('#')) {
                # TikTok adds a space after a picked hashtag itself, so drop the plain spaces between hashtags.
                if ($p.Trim() -or $p -notmatch '^ +$') { [void](Invoke-Cdp 'Input.insertText' @{ text = $p }); Start-Sleep -Milliseconds 300 }
                continue
            }
            # A hashtag only becomes a real (clickable, searchable) hashtag when it is picked from TikTok's
            # suggestion list. Type it, then pick the suggestion that matches it exactly.
            [void](Invoke-Cdp 'Input.insertText' @{ text = $p })
            $tag = $p.ToLower()
            $picked = $false
            for ($w = 0; $w -lt 8 -and -not $picked; $w++) {
                Start-Sleep -Milliseconds 400
                $picked = [bool](Invoke-Js @"
(() => {
  const want = '$tag';
  const items = Array.from(document.querySelectorAll('div,li')).filter(e => { const t = (e.innerText||'').trim().toLowerCase(); return t.split('\n')[0].trim() === want && /posts/.test(t) && t.split('\n').length <= 3; });
  if (!items.length) return false;
  const el = items[items.length - 1];
  for (const type of ['mousedown','mouseup','click']) el.dispatchEvent(new MouseEvent(type, {bubbles: true, cancelable: true, view: window}));
  return true;
})()
"@)
            }
            if (-not $picked) { [void](Invoke-Cdp 'Input.insertText' @{ text = ' ' }); Write-Log "hashtag $p was not in TikTok's suggestions; typed as text" }
            Start-Sleep -Milliseconds 400
        }
        if ($i -lt $lines.Count - 1) { [void](Invoke-Js $CaptionFocusJs); Send-Key 'Enter' 'Enter' 13; Start-Sleep -Milliseconds 250 }
    }
    Start-Sleep 1
    $real = Invoke-Js "document.querySelectorAll('[data-e2e=caption_container] [contenteditable=true] .mention').length"
    Write-Log "caption written with $real real hashtag(s)"
    return [string](Invoke-Js "document.querySelector('[data-e2e=caption_container] [contenteditable=true]').innerText")
}
function Click-At([double]$x, [double]$y) {
    foreach ($t in 'mouseMoved', 'mousePressed', 'mouseReleased') {
        [void](Invoke-Cdp 'Input.dispatchMouseEvent' @{ type = $t; x = $x; y = $y; button = $(if ($t -eq 'mouseMoved') { 'none' } else { 'left' }); buttons = $(if ($t -eq 'mousePressed') { 1 } else { 0 }); clickCount = 1 })
        Start-Sleep -Milliseconds 120
    }
}
# TikTok's sound editor puts its settings panel on the right: make sure the window is wide enough to show it.
function Set-WindowSize {
    try {
        $w = Invoke-Cdp 'Browser.getWindowForTarget' @{} 5000
        if ($w.bounds.windowState -ne 'normal') { [void](Invoke-Cdp 'Browser.setWindowBounds' @{ windowId = $w.windowId; bounds = @{ windowState = 'normal' } } 5000) }
        if ($w.bounds.width -lt 1450) { [void](Invoke-Cdp 'Browser.setWindowBounds' @{ windowId = $w.windowId; bounds = @{ width = 1500; height = 1000 } } 5000); Start-Sleep 1 }
    } catch { Write-Log "could not resize the window: $($_.Exception.Message)" }
}
function Get-SoundPrefs {
    $p = [pscustomobject]@{ sound = $true; soundDb = -40 }
    $f = Join-Path $PSScriptRoot 'postqueue.json'
    if (Test-Path $f) { try { $j = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.sound -ne $null) { $p.sound = [bool]$j.sound }; if ($j.soundDb -ne $null) { $p.soundDb = [int]$j.soundDb } } catch { } }
    return $p
}
# Adds a sound from TikTok's "For You" suggestions (a GTA one when there is one) at a tiny volume:
# -40 dB is 1% loudness, so the post is linked to the sound without it being heard over the clip.
function Add-TikTokSound([int]$db) {
    Set-WindowSize
    [void](Invoke-Js "Array.from(document.querySelectorAll('button')).find(b => /^sounds$/i.test((b.innerText||'').trim())).click()")
    [void](Wait-Js "!!document.querySelector('[role=listitem] .MusicPanelMusicItem__wrap')" 20 'the sound list')
    Start-Sleep 1
    $title = Invoke-Js @'
(() => {
  const rows = Array.from(document.querySelectorAll('[role=listitem]')).filter(r => r.querySelector('.MusicPanelMusicItem__infoBasicTitle'));
  const pick = rows.find(r => /gta|grand theft|vice city|leonida|rockstar/i.test(r.innerText||'')) || rows[0];
  if (!pick) return '';
  const plus = pick.querySelector('[data-icon=PlusBold]'); if (!plus) return '';
  plus.closest('button').click();
  return pick.querySelector('.MusicPanelMusicItem__infoBasicTitle').innerText.trim();
})()
'@
    if (-not $title) { throw 'no sound to add was found in TikTok''s suggestions' }
    [void](Wait-Js "!!document.querySelector('.AudioClip__root')" 20 'the sound to land on the timeline')
    Start-Sleep 1
    # The new sound is usually selected already, which shows its volume. If not, select it on the timeline.
    $sel = '.PropSettingAudioVolume__wrap input.PropSettingInput__input'
    $boxJs = "(() => { const i = document.querySelector('$sel'); if (!i) return null; const r = i.getBoundingClientRect(); return (r.width > 0 && r.right <= window.innerWidth) ? {x: r.left + r.width/2, y: r.top + r.height/2} : null })()"
    $box = $null; try { $box = Wait-Js $boxJs 4 'the sound volume box' } catch { }
    if (-not $box) {
        $r = Invoke-Js "(() => { const r = document.querySelector('.AudioClip__root').getBoundingClientRect(); return {x: r.left + 60, y: r.top + r.height/2} })()"
        Click-At $r.x $r.y
        $box = Wait-Js $boxJs 10 'the sound volume box'
    }
    Click-At $box.x $box.y
    $focused = Invoke-Js "(() => { const i = document.querySelector('$sel'); i.select(); return document.activeElement === i })()"
    if (-not $focused) { throw 'could not reach the sound volume box' }
    [void](Invoke-Cdp 'Input.insertText' @{ text = "$db" }); Start-Sleep -Milliseconds 300
    Send-Key 'Enter' 'Enter' 13; Start-Sleep 1
    $now = Invoke-Js "document.querySelector('.PropSettingAudioVolume__wrap [role=slider]').getAttribute('aria-valuenow')"
    if ([double]$now -gt $db + 1) { throw "the sound volume stayed at $now dB" }
    # Save the edit and go back to the post form.
    [void](Invoke-Js "(() => { const b = Array.from(document.querySelectorAll('button')).find(b => /^save$/i.test((b.innerText||'').trim())); b.click(); return true })()")
    [void](Wait-Js "!document.querySelector('.MusicPanelMusicItem__wrap') && !!document.querySelector('[data-e2e=post_video_button]')" 60 'the sound edit to be saved')
    # TikTok re-processes the video after a sound edit; let the form settle before typing into it.
    Start-Sleep 4
    try { [void](Wait-Js "/uploaded/i.test((document.querySelector('[data-e2e=upload_status_container]')||{}).innerText||'')" 120 'the edited video') } catch { }
    Write-Log "added sound `"$title`" at $now dB"
    return $title
}
function Invoke-Post([string]$file, [string]$text, [switch]$Dry) {
    Start-Browser; Connect-TikTok
    if ((Invoke-Js 'location.href') -match '/login') { throw 'not signed in to TikTok in the Clip Studio window (open it from Clip Studio and sign in once)' }
    Reset-Uploader
    if ((Invoke-Js 'location.href') -match '/login') { throw 'not signed in to TikTok in the Clip Studio window (open it from Clip Studio and sign in once)' }
    Send-VideoFile $file
    [void](Wait-Js "!!document.querySelector('[data-e2e=caption_container] [contenteditable=true]')" 90 'the post form')
    [void](Wait-Js "/uploaded/i.test((document.querySelector('[data-e2e=upload_status_container]')||{}).innerText||'')" 300 'the upload to finish')
    $sound = ''
    $sp = Get-SoundPrefs
    if ($SoundDb -ne 999) { $sp.soundDb = $SoundDb }
    if ($sp.sound) {
        # A sound is a bonus: if adding it fails, carry on and post with the original sound.
        try { $sound = Add-TikTokSound $sp.soundDb } catch {
            Write-Log "sound skipped: $($_.Exception.Message)"
            # Leave the sound editor without the half-made edit: Cancel, then confirm Discard.
            try {
                [void](Invoke-Js "(() => { const b = Array.from(document.querySelectorAll('button')).find(b => /^cancel$/i.test((b.innerText||'').trim())); if (b) b.click(); return true })()"); Start-Sleep 1
                [void](Invoke-Js "(() => { const d = Array.from(document.querySelectorAll('button')).filter(b => /^discard$/i.test((b.innerText||'').trim()) && b.getAttribute('data-e2e') !== 'discard_post_button'); if (d.length) d[d.length-1].click(); return true })()"); Start-Sleep 2
            } catch { }
        }
    }
    # Write the caption and check it came out right; try once more if not, and never post a broken caption.
    $want = ($text -replace '\s+', ' ').Trim()
    for ($try = 1; $try -le 2; $try++) {
        $written = Set-TikTokCaption $text
        $got = ($written -replace '\s+', ' ').Trim()
        if ($got -eq $want) { break }
        Write-Log "caption check (try $try): wanted [$want] got [$got]"
        if ($try -eq 2) { throw 'the caption did not come out right in TikTok''s box, so it was not posted (the clip is still in the TikTok window)' }
        Start-Sleep 2
    }
    if ($Privacy) {
        $label = if ($Privacy -eq 'onlyme') { 'Only you' } else { 'Everyone' }
        [void](Invoke-Js "(() => { const t = document.querySelector('[data-e2e=video_visibility_container] [role=combobox]'); t.scrollIntoView({block: 'center'}); if (t.getAttribute('aria-expanded') !== 'true') t.click(); return true })()"); Start-Sleep 1
        $ok = Invoke-Js "(() => { const o = Array.from(document.querySelectorAll('[role=option]')).find(o => (o.innerText||'').trim() === '$label'); if (!o) return false; o.click(); return true })()"
        Start-Sleep 1
        $now = Invoke-Js "(document.querySelector('[data-e2e=video_visibility_container] [role=combobox]').innerText||'').trim()"
        if (-not $ok -or $now -ne $label) { throw "could not set who can see the post to '$label' (it shows '$now'), so it was not posted" }
    }
    $soundNote = if ($sound) { " Sound: `"$sound`" at 1% volume." } else { '' }
    if ($Dry) { return @{ ok = $true; message = "Dry run: the clip is uploaded and the caption is filled in, waiting in the Clip Studio TikTok window.$soundNote Nothing was posted."; caption = $written } }
    [void](Wait-Js "(() => { const b = document.querySelector('[data-e2e=post_video_button]'); return b && !b.disabled && b.getAttribute('aria-disabled') !== 'true' })()" 120 'the Post button')
    [void](Invoke-Js "document.querySelector('[data-e2e=post_video_button]').click()")
    Start-Sleep 2
    # TikTok sometimes asks to confirm (for example "Post now" on a content check); accept it.
    [void](Invoke-Js "(() => { const b = Array.from(document.querySelectorAll('button')).find(b => /^(post now|post)$/i.test((b.innerText||'').trim()) && b.getAttribute('data-e2e') !== 'post_video_button'); if (b) { b.click(); return true } return false })()")
    $done = Wait-Js "(/tiktokstudio\/content/.test(location.href) || /(your video (has been|is being) (uploaded|posted)|video published|posted)/i.test(document.body.innerText)) ? location.href : ''" 180 'TikTok to confirm the post'
    return @{ ok = $true; message = 'Posted to TikTok.'; url = $done; caption = $written }
}

if ($Path -and -not $Inspect) {
    try {
        if (-not (Test-Path -LiteralPath $Path)) { throw "the clip file was not found: $Path" }
        $r = Invoke-Post (Get-Item -LiteralPath $Path).FullName $Caption -Dry:$DryRun
        if ($MarkPosted -and -not $DryRun) {
            $doneDir = Join-Path (Split-Path -LiteralPath $Path) 'TikTok'; New-Item -ItemType Directory -Force $doneDir | Out-Null
            $name = [IO.Path]::GetFileName($Path); $dest = Join-Path $doneDir $name
            if (Test-Path -LiteralPath $dest) { $dest = Join-Path $doneDir ("{0} {1}{2}" -f [IO.Path]::GetFileNameWithoutExtension($name), (Get-Date -Format 'yyyyMMdd-HHmmss'), [IO.Path]::GetExtension($name)) }
            Move-Item -LiteralPath $Path -Destination $dest
            $hist = Join-Path $PSScriptRoot 'posted-log.csv'; $u8 = New-Object Text.UTF8Encoding($false)
            if (-not (Test-Path $hist)) { [IO.File]::WriteAllText($hist, "posted,file,caption`r`n", $u8) }
            [IO.File]::AppendAllText($hist, ('"{0}","{1}","{2}"' -f (Get-Date -Format 's'), ([IO.Path]::GetFileName($dest) -replace '"', "'"), ($Caption -replace '"', "'" -replace '\r?\n', ' ')) + "`r`n", $u8)
            $r.message = 'Posted to TikTok and moved to Posted\TikTok.'
        }
        Write-Result $true $r.message ([string]$r.url)
    } catch { Write-Result $false "$($_.Exception.Message)" }
    return
}
if ($Open) { Start-Browser; 'Clip Studio TikTok window is open. Sign in to TikTok there once.'; return }
if ($Inspect -like 'screenshot:*') {
    # Developer aid: save a picture of the TikTok tab.
    Start-Browser; Connect-TikTok
    $shot = Invoke-Cdp 'Page.captureScreenshot' @{ format = 'png' } 30000
    [IO.File]::WriteAllBytes($Inspect.Substring(11), [Convert]::FromBase64String($shot.data)); 'saved'; return
}
if ($Inspect -eq 'upload-form') {
    # Developer aid: put the clip into the uploader (nothing is posted) and print the form that appears.
    Start-Browser; Connect-TikTok
    if ((Invoke-Js 'location.href') -notmatch 'tiktokstudio/upload') { [void](Invoke-Js "location.href='$UploadUrl'"); Start-Sleep 8; Connect-Tab (Get-TikTokTab) }
    Send-VideoFile $Path; Start-Sleep 25
    Invoke-Js $FormDumpJs 60000 | ConvertTo-Json -Depth 6; return
}
if ($Inspect) {
    # Developer aid: run a script in the TikTok tab and print what it returns.
    Start-Browser; Connect-TikTok; Invoke-Js $Inspect 60000 | ConvertTo-Json -Depth 8; return
}
