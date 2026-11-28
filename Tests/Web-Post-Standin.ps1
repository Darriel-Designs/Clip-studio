# TEST ONLY: stands in for TikTok-Autopilot.ps1 whenever the web server runs with -TestHooks (Routes\post.ps1). It posts nothing, uploads nothing and opens nothing:
# it writes one line saying how it was called (and the job file's clip and caption) to the record file, waits a moment, and writes the result file the autopilot would.
#   the record file   $env:CLIPSTUDIO_WEB_POST_RECORD, else <temp>\clipstudio-web-post-standin.log
#   $env:CLIPSTUDIO_WEB_POST_STANDIN_SECONDS   how long it "works" (default 1)
#   $env:CLIPSTUDIO_WEB_POST_STANDIN_FAIL      'signedout' answers as the autopilot does when TikTok is signed out; any other text is the failure's message
# Takes the autopilot's own parameters. ASCII-only source.
param([string]$Path, [string]$Caption, [switch]$Open, [switch]$DryRun, [string]$ResultFile, [string]$Inspect, [switch]$MarkPosted, [string]$JobFile, [string]$Privacy = '', [int]$SoundDb = 999)
$ErrorActionPreference = 'Stop'
$u8 = New-Object Text.UTF8Encoding($false)
$job = $null; if ($JobFile -and (Test-Path -LiteralPath $JobFile)) { $job = Get-Content -LiteralPath $JobFile -Raw -Encoding UTF8 | ConvertFrom-Json }
$rec = $(if ($env:CLIPSTUDIO_WEB_POST_RECORD) { $env:CLIPSTUDIO_WEB_POST_RECORD } else { Join-Path ([IO.Path]::GetTempPath()) 'clipstudio-web-post-standin.log' })
$line = [ordered]@{ at = (Get-Date).ToString('s'); step = $(if ($Open) { 'open-window' } else { 'autopilot' }); open = [bool]$Open; markPosted = [bool]$MarkPosted; dryRun = [bool]$DryRun
    jobFile = $JobFile; resultFile = $ResultFile; path = $(if ($job) { [string]$job.path } else { $Path }); caption = $(if ($job) { [string]$job.caption } else { $Caption }) } | ConvertTo-Json -Compress
[IO.File]::AppendAllText($rec, $line + [Environment]::NewLine, $u8)
$sec = 1.0; [void][double]::TryParse([string]$env:CLIPSTUDIO_WEB_POST_STANDIN_SECONDS, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)
Start-Sleep -Milliseconds ([int]([Math]::Max(0.0, [Math]::Min(60.0, $sec)) * 1000))
$fail = [string]$env:CLIPSTUDIO_WEB_POST_STANDIN_FAIL
$res = $(if (-not $fail) { [ordered]@{ ok = $true; message = 'Stand-in: nothing was posted.'; url = '' } } elseif ($fail -eq 'signedout') { [ordered]@{ ok = $false; message = 'not signed in to TikTok in the Clip Studio window'; url = '' } } else { [ordered]@{ ok = $false; message = $fail; url = '' } })
if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($res | ConvertTo-Json), $u8) }
exit 0
