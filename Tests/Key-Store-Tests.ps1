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
# R16 fault 1 (M20): a call of the key store or of its two wrappers (Home's Save-HomeKey / Remove-HomeKey, Settings' Save-SmAiKey / Remove-SmAiKey) in ANY argument order,
# positional too; "Get-Command <name>" and "function <name>" (asking whether it is there, or a stand-in for it) are not calls.
$ksCall = '(?i)\b(Sa' + 've|Remo' + 've)-(Ai' + 'Key|Home' + 'Key|SmAi' + 'Key)\b'
function Test-ClipKeyCallText([string]$Text) { return ([regex]::Replace($Text, '(?i)\b(Get-Command|function)\s+' + $ksCall.Substring(4), '') -match $ksCall) }
Check 'a test that saves or removes a key itself (the key store or a wrapper of it, any argument order) names a stand-in for the store in the same file (CLIP_KEYSTORE_DIR or CLIP_KEYCHAIN_EXE); the finder finds each way of calling (lines built here, never run)' {
    $q = [char]39
    foreach ($b in @(("Sa" + "ve-AiKey -Key k -Name n"), ("`$r = Sa" + "ve-AiKey ${q}N${q} ${q}k${q}"), ("Sa" + "ve-SmAiKey ${q}X${q} ${q}sk-x${q}"), ("{ Remo" + "ve-HomeKey }"), ("Remo" + "ve-SmAiKey ${q}X${q}"), ("Sa" + "ve-HomeKey `$k"), ("Remo" + "ve-AiKey -Name n"))) { if (-not (Test-ClipKeyCallText $b)) { throw "not found: $b" } }
    foreach ($g in @(("if (Get-Command Sa" + "ve-AiKey -ErrorAction SilentlyContinue) { }"), ("function Sa" + "ve-AiKey { throw 'x' }"), ("Sa" + "ve-AiKeyText"), ("Get-AiKey -Name n"))) { if (Test-ClipKeyCallText $g) { throw "found in a line that calls no store: $g" } }
    $bad = @()
    foreach ($f in @($ksFiles | Where-Object { $_.Extension -eq '.ps1' })) {
        $x = [IO.File]::ReadAllText($f.FullName)
        if ((Test-ClipKeyCallText $x) -and -not ($x.Contains('CLIP_KEY' + 'STORE_DIR') -or $x.Contains('CLIP_KEY' + 'CHAIN_EXE'))) { $bad += $f.Name }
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
    foreach ($c in @(([Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Remote-View.ps1'), [ref]$null, [ref]$e)).FindAll({ param($a) $a -is [Management.Automation.Language.InvokeMemberExpressionAst] -and [string]$a.Member.Value -eq $ksSet }, $true))) { $a = @($c.Arguments); if ($a.Count -ge 2 -and $a[1].Extent.Text -eq '$null') { throw "Remote-View.ps1 line $($c.Extent.StartLineNumber): a removal by `$null (under PowerShell 7 it sets an empty variable)" } }      # R16's line (M20)
    foreach ($fn in 'Save-AiKey', 'Remove-AiKey') {
        $d = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $fn }, $true))[0]
        if (-not $d.Body.Extent.Text.Contains('if (Test-ClipKeyStoreRealForbidden)')) { throw "$fn has no guard" }
    }
}
Check 'Home-Model.ps1 writes neither the User nor the Machine scope itself: its key save and remove are Platform.ps1''s key store only (R16 fault 3, M20)' {
    $h = @(Find-ClipRealEnvWrite ([IO.File]::ReadAllText((Join-Path $root 'Home-Model.ps1')))); if ($h.Count) { throw "Home-Model.ps1 $($h -join ' | ')" }
}
Check 'no .ps1 of the app outside Tests\ writes the User or Machine environment scope, touches the registry''s Environment keys or runs the tool that sets them, but Platform.ps1, whose two writers (Set-ClipUserKey, Remove-ClipUserKey) the check above holds; M15''s pass code is a sealed FILE, not the environment (R16 fault 4, M20)' {
    $skip = @('.git', 'tools', 'node_modules', 'Tests'); $n = 0; $hits = @()
    $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) { $d = $stack.Pop()
        foreach ($sub in @(Get-ChildItem -LiteralPath $d -Directory -Force -ErrorAction SilentlyContinue)) { if ($skip -notcontains $sub.Name -and -not ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($sub.FullName) } }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -File -Filter '*.ps1' -Force -ErrorAction SilentlyContinue)) {
            if ($d -eq $root -and $f.Name -eq 'Platform.ps1') { continue }
            $n++; foreach ($h in @(Find-ClipRealEnvWrite ([IO.File]::ReadAllText($f.FullName)))) { $hits += "$($f.FullName.Substring($root.Length).TrimStart('\', '/')) $h" } } }
    if ($n -lt 50) { throw "only $n scripts were read: the walk missed the app" }
    if ($hits.Count) { throw "$($hits.Count) write(s) to the real environment: $($hits -join ' | ')" }
}

if ($ksAlone) {
    Write-Output ''; Write-Output "$($script:pass) passed, $($script:fail) failed."
    exit $(if ($script:fail) { 1 } else { 0 })
}
