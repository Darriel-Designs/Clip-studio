# TEST ONLY: a stand-in for macOS's /usr/bin/security, as Settings-Model.ps1's key store calls it (Get-SmKeyStore's test mode: CLIP_PLATFORM_TEST=1 and
# CLIP_KEYCHAIN_EXE naming this file). It keeps its items in a scratch JSON file (CLIP_KEYCHAIN_STATE) and writes one line per call to CLIP_KEYCHAIN_LOG:
# the command line exactly as given (so a check can see a key never travels on it) and, for `-i`, the lines read from standard input with the -w value
# written as its length only. A saved key is kept as its SHA-256, never as text. What it answers, as security does:
#   add-generic-password [-U] -s <service> -a <account> [-l <label>] -w <password>   (only inside -i here: the app never puts a key on a command line)
#   find-generic-password -s <service> -a <account>     exit 0 when the item is there, 44 when it is not; prints no password
#   delete-generic-password -s <service> -a <account>   exit 0 when it was there, 44 when it was not
#   -i                                                  reads commands, one per line, from standard input
# ASCII-only source.
$ErrorActionPreference = 'Stop'
$state = [string]$env:CLIP_KEYCHAIN_STATE; $log = [string]$env:CLIP_KEYCHAIN_LOG
if (-not $state) { [Console]::Error.WriteLine('stand-in security: CLIP_KEYCHAIN_STATE is not set'); exit 1 }
function Write-SiLog([string]$t) { if ($log) { [IO.File]::AppendAllText($log, $t + "`n", (New-Object Text.UTF8Encoding($false))) } }
function Read-SiItems { $o = @{}; if (Test-Path -LiteralPath $state) { $j = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $o[$p.Name] = $p.Value } }; return $o }
function Save-SiItems($o) { [IO.File]::WriteAllText($state, ($o | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false))) }
function Split-SiLine([string]$l) {
    $out = New-Object Collections.ArrayList; $cur = New-Object Text.StringBuilder; $inq = $false; $has = $false
    foreach ($ch in $l.ToCharArray()) {
        if ($ch -eq '"') { $inq = -not $inq; $has = $true; continue }
        if (-not $inq -and [char]::IsWhiteSpace($ch)) { if ($has) { [void]$out.Add($cur.ToString()); [void]$cur.Clear(); $has = $false }; continue }
        [void]$cur.Append($ch); $has = $true
    }
    if ($has) { [void]$out.Add($cur.ToString()) }
    return , @($out)
}
function Get-SiOpt($a, [string]$flag) { for ($i = 0; $i -lt $a.Count - 1; $i++) { if ($a[$i] -ceq $flag) { return [string]$a[$i + 1] } }; return $null }
function Get-SiHash([string]$t) { $sh = [Security.Cryptography.SHA256]::Create(); try { return (($sh.ComputeHash([Text.Encoding]::UTF8.GetBytes($t)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sh.Dispose() } }
function Invoke-SiCommand($a) {
    if (-not $a.Count) { return 0 }
    $items = Read-SiItems; $key = "$(Get-SiOpt $a '-s')|$(Get-SiOpt $a '-a')"
    switch -CaseSensitive ($a[0]) {
        'add-generic-password' {
            $w = Get-SiOpt $a '-w'; if ($null -eq $w) { return 1 }
            if ($items.ContainsKey($key) -and $a -notcontains '-U') { return 45 }
            $items[$key] = [ordered]@{ length = $w.Length; sha256 = (Get-SiHash $w); label = [string](Get-SiOpt $a '-l') }; Save-SiItems $items; return 0
        }
        'find-generic-password' { if ($items.ContainsKey($key)) { return 0 }; [Console]::Error.WriteLine('security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain.'); return 44 }
        'delete-generic-password' { if ($items.ContainsKey($key)) { $items.Remove($key); Save-SiItems $items; return 0 }; return 44 }
    }
    return 2
}
Write-SiLog ('ARGV ' + ($args -join ' '))
if ($args.Count -eq 1 -and $args[0] -ceq '-i') {
    $code = 0
    while ($null -ne ($l = [Console]::In.ReadLine())) {
        $a = Split-SiLine $l; $shown = @(); for ($i = 0; $i -lt $a.Count; $i++) { if ($i -gt 0 -and $a[$i - 1] -ceq '-w') { $shown += "<$($a[$i].Length) letters>" } else { $shown += $a[$i] } }
        Write-SiLog ('STDIN ' + ($shown -join ' '))
        $code = Invoke-SiCommand $a
    }
    exit $code
}
exit (Invoke-SiCommand @($args))
