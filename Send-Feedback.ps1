# Sends one piece of feedback to the shared list for everyone who uses Clip Studio.
# The shared list is the Issues page of the project named in project.json ("repo": "owner/name" on GitHub).
# Nothing is sent silently: the report opens in your browser, already filled in, and you press Submit there.
# A copy is always kept in Feedback\sent, so nothing is lost if the browser step is skipped.
# Only what you typed and the app version are included. No file names, paths or account details.
# ASCII-only source.
param([string]$Text, [string]$TextFile, [string]$ResultFile)

. (Join-Path $PSScriptRoot 'Common.ps1')
function Done([bool]$ok, [string]$message) {
    $r = @{ ok = $ok; message = $message }
    if ($ResultFile) { Save-TextSafe $ResultFile ($r | ConvertTo-Json) } else { Write-Output $message }
    exit $(if ($ok) { 0 } else { 1 })
}
if ($TextFile -and (Test-Path $TextFile)) { $Text = [IO.File]::ReadAllText($TextFile, [Text.Encoding]::UTF8) }
$Text = ([string]$Text).Trim()
if (-not $Text) { Done $false 'There was nothing to send.' }

$version = ''; try { $version = ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION'))).Trim() } catch { }
$kind = ''; try { $kind = Get-ContentKind } catch { }
try {
    Initialize-Feedback
    $sent = Join-Path $script:FeedbackDir 'sent'; New-Item -ItemType Directory -Force $sent | Out-Null
    [IO.File]::WriteAllText((Join-Path $sent ((Get-Date -Format 'yyyy-MM-dd HH-mm-ss') + '.txt')), $Text, (New-Object Text.UTF8Encoding($false)))
} catch { Add-SilentError $_ }

$repo = ''; try { $repo = ([string](Get-Content (Join-Path $PSScriptRoot 'project.json') -Raw | ConvertFrom-Json).repo).Trim() } catch { }
if ($repo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { Done $true 'Saved on this PC. This copy of Clip Studio is not connected to a shared project yet, so it was not sent anywhere.' }

$title = ($Text -replace '\s+', ' '); if ($title.Length -gt 70) { $title = $title.Substring(0, 67) + '...' }
$body = $Text; if ($body.Length -gt 3500) { $body = $body.Substring(0, 3500) + ' (cut short)' }
$body += "`n`n---`nClip Studio $version$(if ($kind) { ", makes: $kind" })"
$url = "https://github.com/$repo/issues/new?title=$([Uri]::EscapeDataString($title))&body=$([Uri]::EscapeDataString($body))"
try { Start-Process $url } catch { Done $true 'Saved on this PC, but the browser could not be opened to send it.' }
Done $true 'Your browser opened the report, already filled in. Press Submit there to add it to the shared list. A free GitHub account is needed. A copy is saved on this PC.'
