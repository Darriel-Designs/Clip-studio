# TEST ONLY: macOS's /usr/bin/security as the Mac branch finds it (Get-ClipMacTool 'security' on the PATH). It hands every call, standard input included, to
# Tests\Stand-In-Security.ps1, which keeps its items in a scratch file (CLIP_KEYCHAIN_STATE) and logs each call (CLIP_KEYCHAIN_LOG). ASCII only.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path (Split-Path -Parent $here) 'Stand-In-Security.ps1') @args
exit $LASTEXITCODE