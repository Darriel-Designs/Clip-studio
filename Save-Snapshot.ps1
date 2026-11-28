# Keeps a dated copy of Clip Studio's own scripts and settings, so any change can be rolled back.
# Copies go to _old\snapshots as zip files; the 20 newest are kept. Videos and tools are not included.
#     powershell -NoProfile -ExecutionPolicy Bypass -File Save-Snapshot.ps1 -Note "before changing captions"
# To go back: unzip the snapshot you want over this folder.
# ASCII-only source.
param([string]$Note = '')
. (Join-Path $PSScriptRoot 'Platform.ps1')      # what this machine is (the temp folder)
$dir = Join-Path (Join-Path $PSScriptRoot '_old') 'snapshots'; New-Item -ItemType Directory -Force $dir | Out-Null
$name = (Get-Date -Format 'yyyy-MM-dd HH-mm-ss') + $(if ($Note) { ' ' + ($Note -replace '[\\/:*?"<>|]', '') } else { '' })
$stage = Join-Path (Get-ClipTempDir) ("clipstudio-snap-" + [Guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Force $stage | Out-Null
try {
    Get-ChildItem $PSScriptRoot -File | Where-Object { $_.Extension -in '.ps1', '.json', '.md', '.txt', '.vbs', '.cmd' -and $_.Length -lt 5MB } | Copy-Item -Destination $stage
    foreach ($sub in 'Tests', 'Feedback') { $p = Join-Path $PSScriptRoot $sub; if (Test-Path $p) { Copy-Item $p (Join-Path $stage $sub) -Recurse } }
    $zip = Join-Path $dir "$name.zip"
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
    Get-ChildItem $dir -Filter *.zip | Sort-Object LastWriteTime -Descending | Select-Object -Skip 20 | Remove-Item -Force
    Write-Output "Snapshot saved: $zip"
} finally { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
