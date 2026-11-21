# Builds Videos\Highlights\index.html: one page where every highlight clip can be played.
#   .\New-Gallery.ps1          build the page
#   .\New-Gallery.ps1 -Open    build it and open it in the browser
param([switch]$Open)

. (Join-Path $PSScriptRoot 'Common.ps1')
$videos = [Environment]::GetFolderPath('MyVideos')
$ini = Join-Path $env:APPDATA 'slobs-client\basic.ini'
if (Test-Path $ini) {
    $line = Get-Content $ini | Where-Object { $_ -match '^FilePath=' } | Select-Object -First 1
    if ($line) { $p = ($line -replace '^FilePath=', '') -replace '\\\\', '\' -replace '/', '\'; if (Test-Path $p) { $videos = $p } }
}
$root = Join-Path $videos 'Highlights'
if (-not (Test-Path $root)) { 'No highlights yet.'; return }

function Rel([string]$path) { (($path.Substring($root.Length + 1) -split '\\') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/' }
function Html([string]$s) { [Net.WebUtility]::HtmlEncode($s) }

$sections = foreach ($dir in (Get-ChildItem $root -Directory | Where-Object { $_.Name -ne 'Posted' } | Sort-Object Name -Descending)) {
    $titles = @{}
    $tf = Join-Path $dir.FullName 'clips.json'
    if (Test-Path $tf) { try { foreach ($t in @((Get-Content $tf -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })) { $titles[$t.clip] = $t } } catch { Add-SilentError $_ } }
    $cards = foreach ($clip in (Get-ChildItem $dir.FullName -File -Filter '*.mp4' | Sort-Object Name)) {
        # Formatted versions: new ones live in "Formatted" (named "<clip> <layout> <shape>"), older ones in "Vertical".
        $versions = @()
        foreach ($sub in 'Formatted', 'Vertical') {
            $folder = Join-Path $dir.FullName $sub
            if (Test-Path $folder) {
                Get-ChildItem $folder -File -Filter '*.mp4' | Where-Object { $_.BaseName.StartsWith($clip.BaseName + ' ') } | ForEach-Object {
                    $versions += [pscustomobject]@{ Path = $_.FullName; Label = $_.BaseName.Substring($clip.BaseName.Length + 1); Old = ($sub -eq 'Vertical') }
                }
            }
        }
        $order = 'story', 'gameplay', 'fit', 'fill', 'captioned', 'blur', 'crop'
        $versions = @($versions | Sort-Object Old, @{ Expression = { $i = [Array]::IndexOf($order, ($_.Label -split ' ')[0]); if ($i -lt 0) { 99 } else { $i } } })
        $main = if ($versions) { $versions[0].Path } else { $clip.FullName }
        $vertical = [bool]$versions -and ($versions[0].Label -notmatch '16x9|captioned')
        $label = if ($clip.BaseName -match 'highlight (\d+) at (\d+)-(\d+)-(\d+)') { "#$([int]$Matches[1]) &middot; at $([int]$Matches[2]):$($Matches[3]):$($Matches[4])" } else { Html $clip.BaseName }
        $links = @($versions | ForEach-Object { "<a href=""$(Rel $_.Path)"">$(Html $_.Label)$(if ($_.Old) { ' (old)' })</a>" })
        $links += "<a href=""$(Rel $clip.FullName)"">widescreen</a>"
        $t = $titles[$clip.BaseName]
        if ($t) { $label = "$(Html $t.title)<br><span style=""font-weight:400"">$label &middot; score $($t.score)/10</span><br><span style=""font-weight:400;color:var(--muted)"">$(Html $t.reason)</span>" }
        $note = if ($versions) { '' } else { '<span class="pending">formatted version not made yet</span>' }
        "<figure class=""$(if ($vertical) { 'v' } else { 'h' })""><video controls preload=""metadata"" src=""$(Rel $main)""></video><figcaption><strong>$label</strong> $note<br>$($links -join ' &middot; ')</figcaption></figure>"
    }
    if ($cards) { "<section><h2>$(Html $dir.Name)</h2><div class=""grid"">$($cards -join "`n")</div></section>" }
}

$page = @"
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Stream highlights</title>
<style>
  :root { --bg:#111418; --card:#1b2027; --text:#e8eaed; --muted:#9aa3ad; --accent:#7cc4ff; }
  body { margin:0; padding:24px 16px 48px; background:var(--bg); color:var(--text); font:15px/1.5 "Segoe UI",system-ui,sans-serif; }
  h1 { font-size:22px; margin:0 0 4px; } .sub { color:var(--muted); margin:0 0 24px; }
  h2 { font-size:16px; margin:28px 0 12px; color:var(--muted); font-weight:600; }
  .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(220px,1fr)); gap:16px; }
  figure { margin:0; background:var(--card); border-radius:10px; overflow:hidden; }
  video { display:block; width:100%; background:#000; } figure.v video { aspect-ratio:9/16; } figure.h video { aspect-ratio:16/9; }
  figcaption { padding:10px 12px 12px; font-size:13px; color:var(--muted); } figcaption strong { color:var(--text); }
  a { color:var(--accent); text-decoration:none; } a:hover { text-decoration:underline; } .pending { color:#e0b060; }
</style></head><body>
<h1>Stream highlights</h1>
<p class="sub">Built $(Get-Date -Format 'yyyy-MM-dd HH:mm'). To teach the picker: delete clips you don't like, and move ones you post into the <b>Posted</b> folder.</p>
$($sections -join "`n")
</body></html>
"@
$index = Join-Path $root 'index.html'
[IO.File]::WriteAllText($index, $page, (New-Object Text.UTF8Encoding($false)))
"Gallery: $index"
if ($Open) { Start-Process $index }
