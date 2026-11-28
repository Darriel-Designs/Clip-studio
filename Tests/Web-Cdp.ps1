# TEST ONLY: the one way the web pages' tests drive a headless Microsoft Edge over its DevTools port (the integration of 11-28 kept the Resolve builder's driver,
# which can hold several browsers at once, and every page's test file uses it). No window is ever shown: --headless=new, its own temporary profile, no GPU, no sound.
# Dot-source it:  . (Join-Path $PSScriptRoot 'Web-Cdp.ps1')
#   $e = Start-WebEdge '<url>' [-Width 1448] [-Height 889] [-TmpDir <folder for its profile>]
#   Invoke-WebCdp $e 'Page.navigate' @{ url = ... }         any DevTools method; returns its result
#   Invoke-WebJs $e '<expression>'                          an expression (a promise is awaited); returns its value
#   Invoke-WebJsBody $e 'return ...;'                      an async function body; returns its value through JSON
#   Wait-WebJs $e '<condition>' [-Ms 10000]                  true once the condition holds (polled in the page), false after Ms
#   Wait-WebReady $e '<page>'                                the shell is ready and that page is shown
#   Send-WebKey $e Tab|Enter|Space|Escape|ArrowUp|ArrowDown|ArrowLeft|ArrowRight|Home|End|Delete|Backspace|<a letter> [-Shift] [-Ctrl]
#   Save-WebShot $e '<file.png>'                             a picture of the page as it is now
#   Stop-WebEdge $e                                          closes it, ends every Edge process of its profile, removes the profile
# Windows PowerShell 5.1 and PowerShell 7. ASCII-only source.

$script:WebEdgeExe = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
# DevTools' own HTTP answers keep the connection open, so they are read with a plain web client (no proxy), not a raw socket
function Get-WebDevTools([int]$Port, [string]$Path) { $wc = New-Object Net.WebClient; $wc.Proxy = $null; try { return ($wc.DownloadString("http://127.0.0.1:$Port$Path") | ConvertFrom-Json) } finally { $wc.Dispose() } }
function Start-WebEdge([string]$Url, [int]$Width = 1448, [int]$Height = 889, [string]$TmpDir = '') {
    if (-not $script:WebEdgeExe) { throw 'Microsoft Edge is not on this PC' }
    if (-not $TmpDir) { $TmpDir = [IO.Path]::GetTempPath() }
    $prof = Join-Path $TmpDir ('edge-' + [Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Force $prof)
    $psi = New-Object Diagnostics.ProcessStartInfo; $psi.FileName = $script:WebEdgeExe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.Arguments = "--headless=new --disable-gpu --mute-audio --no-first-run --no-default-browser-check --autoplay-policy=no-user-gesture-required --user-data-dir=`"$prof`" --window-size=$Width,$Height --remote-debugging-port=0 about:blank"
    $p = [Diagnostics.Process]::Start($psi); [void]$p.StandardOutput.ReadToEndAsync(); [void]$p.StandardError.ReadToEndAsync()      # Edge's own chatter is not the test's output
    $e = [pscustomobject]@{ Proc = $p; Process = $p; Ws = $null; Prof = $prof; Profile = $prof; Port = 0; Id = 0 }
    try {
        $portFile = Join-Path $prof 'DevToolsActivePort'; $until = (Get-Date).AddSeconds(30)
        while (-not (Test-Path -LiteralPath $portFile) -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 100 }
        $port = 0; while ((Get-Date) -lt $until) { try { $port = [int]((Get-Content -LiteralPath $portFile -ErrorAction Stop)[0]); if ($port) { break } } catch { }; Start-Sleep -Milliseconds 100 }
        if (-not $port) { throw 'headless Edge did not open its DevTools port' }
        $list = $null; while ((Get-Date) -lt $until) { try { $list = @(Get-WebDevTools $port '/json/list' | ForEach-Object { $_ }); if (@($list | Where-Object { $_.type -eq 'page' -and $_.url -eq 'about:blank' }).Count) { break } } catch { }; Start-Sleep -Milliseconds 100 }
        $pg = @($list | Where-Object { $_.type -eq 'page' -and $_.url -eq 'about:blank' })[0]; if (-not $pg) { throw 'headless Edge has no blank page to drive' }
        $ws = New-Object Net.WebSockets.ClientWebSocket; $ws.ConnectAsync([Uri]$pg.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
        $e.Ws = $ws; $e.Port = $port
        [void](Invoke-WebCdp $e 'Page.enable' @{})
        if ($Url) { [void](Invoke-WebCdp $e 'Page.navigate' @{ url = $Url }) }
    } catch { Stop-WebEdge $e; throw }      # an Edge that did not come up is not left running
    return $e
}
function Invoke-WebCdp($e, [string]$Method, $Params = @{}, [int]$TimeoutMs = 30000) {
    $e.Id++; $id = $e.Id
    $msg = ConvertTo-Json -Compress -Depth 20 -InputObject ([ordered]@{ id = $id; method = $Method; params = $Params })
    $b = [Text.Encoding]::UTF8.GetBytes($msg)
    $e.Ws.SendAsync((New-Object 'ArraySegment[byte]' (, $b)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait()
    $until = (Get-Date).AddMilliseconds($TimeoutMs); $buf = New-Object byte[] 262144
    while ((Get-Date) -lt $until) {
        $ms = New-Object IO.MemoryStream
        do {
            $t = $e.Ws.ReceiveAsync((New-Object 'ArraySegment[byte]' (, $buf)), [Threading.CancellationToken]::None)
            if (-not $t.Wait([int][Math]::Max(1, ($until - (Get-Date)).TotalMilliseconds))) { throw "DevTools did not answer $Method" }
            $ms.Write($buf, 0, $t.Result.Count)
        } while (-not $t.Result.EndOfMessage)
        $o = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($o.PSObject.Properties['id'] -and [int]$o.id -eq $id) { if ($o.PSObject.Properties['error'] -and $o.error) { throw "$Method : $($o.error.message)" }; return $o.result }
    }
    throw "DevTools did not answer $Method"
}
function Invoke-WebJs($e, [string]$Js, [int]$TimeoutMs = 60000) {
    $r = Invoke-WebCdp $e 'Runtime.evaluate' @{ expression = $Js; returnByValue = $true; awaitPromise = $true } $TimeoutMs
    if ($r.PSObject.Properties['exceptionDetails'] -and $r.exceptionDetails) { throw "the page threw: $($r.exceptionDetails.exception.description)" }
    return $r.result.value
}
function Invoke-WebJsBody($e, [string]$Js, [int]$TimeoutMs = 60000) {
    $v = Invoke-WebJs $e "(async function () { $Js })().then(function (v) { return JSON.stringify(v === undefined ? null : v); })" $TimeoutMs
    return ([string]$v | ConvertFrom-Json)
}
function Wait-WebJs($e, [string]$Cond, [int]$Ms = 10000) {
    return [bool](Invoke-WebJs $e "new Promise(function (r) { var t0 = Date.now(); (function w() { var ok = false; try { ok = !!($Cond); } catch (x) { } if (ok || Date.now() - t0 > $Ms) { r(ok); } else { setTimeout(w, 80); } })(); })" ($Ms + 15000))
}
function Wait-WebReady($e, [string]$Page, [int]$Seconds = 30) {
    if (-not (Wait-WebJs $e "document.documentElement.getAttribute('data-ready') === '1' && !!document.getElementById('page-$Page') && !document.getElementById('page-$Page').hidden" ($Seconds * 1000))) { throw "the $Page page did not get ready" }
}
# A real key press, as the keyboard sends it: one keyDown (with its text, so the browser makes the press itself) and its keyUp. -Shift / -Ctrl, or -Mod (CDP's bits).
function Send-WebKey($e, [string]$Key, [switch]$Shift, [switch]$Ctrl, [int]$Mod = 0, [int]$AfterMs = 120) {
    $map = @{ Tab = @('Tab', 'Tab', 9, ''); Enter = @('Enter', 'Enter', 13, "`r"); Space = @(' ', 'Space', 32, ' '); Escape = @('Escape', 'Escape', 27, ''); Home = @('Home', 'Home', 36, ''); End = @('End', 'End', 35, '')
        ArrowUp = @('ArrowUp', 'ArrowUp', 38, ''); ArrowDown = @('ArrowDown', 'ArrowDown', 40, ''); ArrowLeft = @('ArrowLeft', 'ArrowLeft', 37, ''); ArrowRight = @('ArrowRight', 'ArrowRight', 39, '')
        Up = @('ArrowUp', 'ArrowUp', 38, ''); Down = @('ArrowDown', 'ArrowDown', 40, ''); Left = @('ArrowLeft', 'ArrowLeft', 37, ''); Right = @('ArrowRight', 'ArrowRight', 39, '')
        Delete = @('Delete', 'Delete', 46, ''); Backspace = @('Backspace', 'Backspace', 8, '') }
    $k = $map[$Key]
    if (-not $k) { if ($Key.Length -eq 1) { $u = $Key.ToUpper(); $k = @($Key, $(if ($u -match '[A-Z]') { 'Key' + $u } else { 'Digit' + $u }), [int][char]$u, $Key) } else { throw "Send-WebKey: no key '$Key'" } }
    $m = $Mod; if ($Shift) { $m = $m -bor 8 }; if ($Ctrl) { $m = $m -bor 2 }
    $txt = $(if ($m -band 2) { '' } else { $k[3] })      # with Ctrl a letter types nothing: it is a shortcut
    $down = @{ type = $(if ($txt) { 'keyDown' } else { 'rawKeyDown' }); key = $k[0]; code = $k[1]; windowsVirtualKeyCode = $k[2]; nativeVirtualKeyCode = $k[2]; modifiers = $m }; if ($txt) { $down.text = $txt }
    [void](Invoke-WebCdp $e 'Input.dispatchKeyEvent' $down)
    [void](Invoke-WebCdp $e 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = $k[0]; code = $k[1]; windowsVirtualKeyCode = $k[2]; nativeVirtualKeyCode = $k[2]; modifiers = $m })
    if ($AfterMs -gt 0) { Start-Sleep -Milliseconds $AfterMs }
}
function Save-WebShot($e, [string]$File) {
    $r = Invoke-WebCdp $e 'Page.captureScreenshot' @{ format = 'png' } 60000
    [IO.File]::WriteAllBytes($File, [Convert]::FromBase64String([string]$r.data))
}
function Stop-WebEdge($e) {
    if (-not $e) { return }
    if ($e.Port) { try { $v = Get-WebDevTools $e.Port '/json/version'; $bw = New-Object Net.WebSockets.ClientWebSocket; $bw.ConnectAsync([Uri]$v.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait(); $b = [Text.Encoding]::UTF8.GetBytes('{"id":1,"method":"Browser.close"}'); $bw.SendAsync((New-Object 'ArraySegment[byte]' (, $b)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait(); Start-Sleep -Milliseconds 500 } catch { } }
    try { if ($e.Port) { [void]$e.Proc.WaitForExit(5000) } } catch { }
    try { if (-not $e.Proc.HasExited) { $e.Proc.Kill() } } catch { }
    if (Get-Command Get-CimInstance -ErrorAction SilentlyContinue) { try { Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($e.Prof) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } } catch { } }
    try { if ($e.Ws) { $e.Ws.Dispose() } } catch { }
    for ($i = 0; $i -lt 20; $i++) { try { Remove-Item -LiteralPath $e.Prof -Recurse -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 250 } }
}
