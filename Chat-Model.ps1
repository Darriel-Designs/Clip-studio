# The chat about one clip (Chat-Clip.ps1 keeps it; the Library's Changes tab and Found clips' Edit tab show it): its file, what it says, a note from Clip Studio,
# and the start of a question. Moved here from Routes\library.ps1's "COPIED FROM" blocks (build plan P6); Found clips (P7) calls the same functions.
# From Clip-Library.ps1:500 (Get-ChatFile), 516-525 (Add-ChatNote), 526-542 (Load-Chat), 551-560 (Start-Chat), 573 (the note after a change), 466-472 (Set-AskHint);
# Clip-Review.ps1:596 has the same file rule. Host-neutral; nothing here calls Claude. Dot-source after Common.ps1. ASCII-only source.

if (-not (Get-Command Save-TextSafe -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Common.ps1') }

# The folder Chat-Clip.ps1 keeps the chats in: $Dir when the caller names one (a test's), else the engine's own (Get-ClipChatDir, the CLIP_CHAT_DIR seam, when the engine
# has it), else <temp>\clip-chat as Chat-Clip.ps1:34 has it today.
function Get-ClipChatFolder([string]$Dir = '') {
    if ($Dir) { return $Dir }
    if (Get-Command Get-ClipChatDir -ErrorAction SilentlyContinue) { $d = [string](Get-ClipChatDir); if ($d) { return $d } }
    return (Join-Path (Get-ClipTempDir) 'clip-chat')
}
# The chat file of one clip, by its name (a finished clip's file name without .mp4, or a found clip's base): Chat-Clip.ps1:36's rule.
function Get-ClipChatFile([string]$Name, [string]$Dir = '') { return (Join-Path (Get-ClipChatFolder $Dir) (($Name -replace '[^\w\- ]', '_') + '.json')) }
# What the chat file holds, line by line ({ role, text, apply }), or none.
function Read-ClipChat([string]$File) {
    $h = @()
    if ($File -and (Test-Path -LiteralPath $File)) { try { $h = @((Get-Content -LiteralPath $File -Raw -Encoding UTF8 | ConvertFrom-ClipJson) | ForEach-Object { $_ }) } catch { Add-SilentError $_ } }
    return @($h)
}
# The chat as a screen shows it (Load-Chat, and the button's tooltip at :509): Who (user, bot or note: a line Clip Studio wrote), Text (without the hidden "You told
# Clip Studio" tail and the "[Clip Studio]" mark), Apply (only the newest suggestion keeps its "Make this change") and ApplyTip.
function Get-ClipChatLines($Hist) {
    $hist = @($Hist); $last = $hist.Count - 1; $k = 0; $out = @()
    foreach ($h in $hist) {
        $txt = ([string]$h.text) -replace '\s*\(You told Clip Studio to do this: .*\)\s*$', ''
        $who = $(if ($h.role -eq 'user') { 'user' } elseif ($txt -like '[[]Clip Studio]*') { 'note' } else { 'bot' })
        $apply = $(if ($k -eq $last) { [string]$h.apply } else { '' }); $applyTip = ''
        if ($apply) { $applyTip = $(try { if ($apply.StartsWith('{')) { $pj = $apply | ConvertFrom-Json; if ($pj.summary) { [string]$pj.summary } else { 'Makes the change described above.' } } else { $apply } } catch { 'Makes the change described above.' }) }
        $out += [ordered]@{ Who = $who; Text = ($txt -replace '^\[Clip Studio\]\s*', ''); Apply = $apply; ApplyTip = $applyTip }; $k++
    }
    return @($out)
}
# A line from Clip Studio itself put into the chat (Add-ChatNote), so Claude reads next time what happened. The caller holds its own lock round it.
function Add-ClipChatNote([string]$File, [string]$Text) {
    $hist = @(Read-ClipChat $File)
    $hist += [pscustomobject]@{ role = 'bot'; text = $Text; apply = '' }
    New-Item -ItemType Directory -Force (Split-Path $File) | Out-Null
    Save-TextSafe $File (ConvertTo-Json @($hist) -Depth 4)
}
# The note a change started from the chat leaves when it ends (Clip-Library.ps1:573), from Change-Clip.ps1's result ($null when it did not finish).
function Get-ClipChangeNote($Result) {
    $r = $Result
    if (-not $r) { return '[Clip Studio] The change did not finish, so the clip is as it was.' }
    if ($r.ok) { return "[Clip Studio] Done. $([string]$r.summary)$(if ($r.cannot) { " Part of it is not possible yet and has been sent to the builder." }) Undo is under Ask for changes." }
    return "[Clip Studio] Not changed. $([string]$r.summary)"
}
# A question for Chat-Clip.ps1 (Start-Chat): the words checked (600 characters at most) and put in a file beside the result file, so quotes and line breaks cannot break
# the command. Returns Args for Chat-Clip.ps1, or Error (a plain sentence).
function Get-ClipChatArgs([string]$ClipFile, [string]$Text, [string]$ResultFile) {
    $t = ([string]$Text).Trim()
    if (-not $t) { return [pscustomobject]@{ Args = @(); Error = 'Type a message first.' } }
    if ($t.Length -gt 600) { return [pscustomobject]@{ Args = @(); Error = 'A message is 600 characters at most.' } }
    $msg = "$ResultFile.msg.txt"
    [IO.File]::WriteAllText($msg, $t, (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Args = @('-File', $ClipFile, '-MessageFile', $msg, '-ResultFile', $ResultFile); Error = '' }
}
# Whether Claude is connected (Set-AskHint): a key on file, else the Claude command line signed in. Which hint the Changes tab shows.
function Test-ClipAskConnected {
    $ok = [bool](Get-AnthropicKey)
    if (-not $ok) { try { $ok = [bool](Get-ClaudeCliStatus).LoggedIn } catch { Add-SilentError $_ } }
    return $ok
}
