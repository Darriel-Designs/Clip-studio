# No test writes the owner's real environment (M16, 11-29): no file under Tests\ writes the User or Machine environment scope or the registry's
# Environment keys, a test that saves or removes a key itself names a stand-in, and Platform.ps1 reaches the real user side through exactly two
# functions (Set-ClipUserKey, Remove-ClipUserKey), which the key store's guard and its stand-in stand in front of.
# Why: Tests\Platform-Tests.ps1 once saved and removed a made-up key in the REAL user environment; under PowerShell 7 each run left one empty
# CLIPSTUDIO_P1TEST_ variable behind (15 were counted on the PC at 6:27 am 11-29). Reading the real environment is allowed; writing it is not.
# Static only: this file reads text and runs nothing it finds. The patterns are built from pieces so this file never matches itself.
# Dot-sourced by Run-Tests.ps1 (Check, Equal, $root come from there); also runs on its own:
#     powershell -NoProfile -ExecutionPolicy Bypass -File Tests\Key-Store-Tests.ps1      (or the same with pwsh)
# ASCII-only source.
$ksAlone = -not (Get-Command Check -ErrorAction SilentlyContinue)
if ($ksAlone) {
    $ErrorActionPreference = 'Stop'
    $root = Split-Path $PSScriptRoot -Parent
    $script:pass = 0; $script:fail = 0
    function Check([string]$name, [scriptblock]$test) { try { $r = & $test; if ($r -eq $false) { throw 'returned false' }; $script:pass++; Write-Output "  ok    $name" } catch { $script:fail++; Write-Output "  FAIL  $name  ->  $($_.Exception.Message)" } }
    function Equal($got, $want) { if ("$got" -cne "$want") { throw "got '$got', wanted '$want'" } }
}
Write-Output 'No test writes the real environment (the key store, M16):'

$ksSet = 'Set' + 'Environment' + 'Variable'
$ksScope = '(?i)(["''](Us' + 'er|Mach' + 'ine)["'']|Target\]::(Us' + 'er|Mach' + 'ine)\b)'
$ksReg = '(?i)((HK' + 'CU|HK' + 'LM|HKEY_' + 'CURRENT_USER|HKEY_' + 'LOCAL_MACHINE)[:\\][^''"]*Environ' + 'ment\b|Registry\]::(Current' + 'User|Local' + 'Machine)\.OpenSubKey\(\s*[''"][^''"]*Environ' + 'ment)'      # the key's path, inside one quoted text
$ksSetx = '(?i)(^|[^A-Za-z0-9_-])se' + 'tx(\.exe)?([^A-Za-z0-9_-]|$)'
# Every line of $Text that writes the User or Machine environment scope, or touches the registry's Environment keys at all (a test reads the
# user scope through .NET instead), or runs the command-line tool that sets them: "line N: <text>".
function Find-ClipRealEnvWrite([string]$Text) {
    $out = @(); $i = 0
    foreach ($l in ($Text -split "`r?`n")) {
        $i++
        if (($l.Contains($ksSet) -and $l -match $ksScope) -or $l -match $ksReg -or $l -match $ksSetx) { $out += "line ${i}: $($l.Trim())" }
    }
    return $out
}
$ksFiles = @(Get-ChildItem -LiteralPath (Join-Path $root 'Tests') -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.cmd', '.bat', '.txt', '.js', '.py' })

Check 'the check itself finds each way of writing the real environment (lines built here, never run), and passes reading it, the Process scope and the old 2-argument form' {
    $q = [char]39
    $bad = @(
        ("    } finally { [Environment]::$ksSet(`$n, `$null, ${q}Us" + "er${q}); [Environment]::$ksSet(`$n, `$null, ${q}Process${q}) } }"),      # Platform-Tests.ps1 :360 as it was
        ("[Environment]::$ksSet('X', 'y', " + '"Mach' + 'ine")'),
        ("[Environment]::$ksSet('X', 'y', [EnvironmentVariableTarget]::Us" + 'er)'),
        ('Remove-ItemProperty -Path ' + "'HK" + "CU:\Environ" + "ment' -Name X"),
        ('Set-ItemProperty HK' + 'CU:\Environ' + 'ment X y'),
        ('$k = [Microsoft.Win32.Registry]::Current' + 'User.OpenSubKey(' + "'Environ" + "ment', `$true)"),
        ('& se' + 'tx X y'),
        ('se' + 'tx.exe X y /M'))
    foreach ($b in $bad) { if (@(Find-ClipRealEnvWrite $b).Count -ne 1) { throw "not found: $b" } }
    $good = @(
        ("[Environment]::GetEnvironmentVariable('X', 'Us" + "er')"),
        "[Environment]::$ksSet('X', `$null, 'Process')",
        "[Environment]::$ksSet('X', `$null)",
        ("(Get-Item 'HK" + "CU:\Software\Made-up').GetValueNames()"),
        ("foreach (`$bad in 'HK" + "CU:', '$ksSet') { }"),      # a list of words a source must not hold (Web-Settings-Tests.ps1 :144)
        '$env:X = $null; $offset = 1; $resetx = 2')
    foreach ($g in $good) { if (@(Find-ClipRealEnvWrite $g).Count) { throw "found in a line that writes nothing real: $g" } }
}
Check "no file under Tests\ writes the User or Machine environment scope, touches the registry's Environment keys, or runs the tool that sets them ($($ksFiles.Count) files read)" {
    $hits = @(); foreach ($f in $ksFiles) { foreach ($h in @(Find-ClipRealEnvWrite ([IO.File]::ReadAllText($f.FullName)))) { $hits += "$($f.Name) $h" } }
    if ($hits.Count) { throw "$($hits.Count) write(s) to the real environment: $($hits -join ' | ')" }
}
Check 'a test that saves or removes a key itself (Save-AiKey, Remove-AiKey) names a stand-in for the store in the same file (CLIP_KEYSTORE_DIR or CLIP_KEYCHAIN_EXE)' {
    $bad = @()
    foreach ($f in @($ksFiles | Where-Object { $_.Extension -eq '.ps1' })) {
        $x = [IO.File]::ReadAllText($f.FullName)
        if ($x -match '(?m)(^|[\s;{(&|])(Save|Remove)-AiKey\s+-Name' -and -not ($x.Contains('CLIP_KEY' + 'STORE_DIR') -or $x.Contains('CLIP_KEY' + 'CHAIN_EXE'))) { $bad += $f.Name }
    }
    if ($bad.Count) { throw "no stand-in named in: $($bad -join ', ')" }
}
Check 'Platform.ps1 writes the real user side of the key store in exactly two places, Set-ClipUserKey and Remove-ClipUserKey, each after the stand-in is asked; the removal is [NullString]::Value, never $null' {
    $pf = Join-Path $root 'Platform.ps1'; $e = $null; $ast = [Management.Automation.Language.Parser]::ParseFile($pf, [ref]$null, [ref]$e)
    $calls = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.InvokeMemberExpressionAst] -and [string]$a.Member.Value -eq $ksSet }, $true))
    $user = @($calls | Where-Object { $a = @($_.Arguments); $a.Count -ge 3 -and (-not ($a[2] -is [Management.Automation.Language.StringConstantExpressionAst]) -or [string]$a[2].Value -ne 'Process') })      # 2 arguments: this process only
    $where = @(); foreach ($c in $user) { $p = $c.Parent; while ($p -and -not ($p -is [Management.Automation.Language.FunctionDefinitionAst])) { $p = $p.Parent }; $where += $(if ($p) { $p.Name } else { "line $($c.Extent.StartLineNumber) (outside a function)" }) }
    Equal (($where | Sort-Object) -join ',') 'Remove-ClipUserKey,Set-ClipUserKey'
    foreach ($fn in 'Set-ClipUserKey', 'Remove-ClipUserKey') {
        $d = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $fn }, $true))[0]
        if (-not $d.Body.Extent.Text.Contains('if (Test-ClipKeyStoreStandIn)')) { throw "$fn does not ask the stand-in first" }
    }
    foreach ($c in $calls) { $a = @($c.Arguments); if ($a.Count -ge 2 -and $a[1].Extent.Text -eq '$null') { throw "line $($c.Extent.StartLineNumber): a removal by `$null (under PowerShell 7 it sets an empty variable)" } }
    foreach ($fn in 'Save-AiKey', 'Remove-AiKey') {
        $d = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $fn }, $true))[0]
        if (-not $d.Body.Extent.Text.Contains('if (Test-ClipKeyStoreRealForbidden)')) { throw "$fn has no guard" }
    }
}

if ($ksAlone) {
    Write-Output ''; Write-Output "$($script:pass) passed, $($script:fail) failed."
    exit $(if ($script:fail) { 1 } else { 0 })
}
