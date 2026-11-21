# Settings window for the clip tools. Open it from the tray icon (right-click > Settings).
. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$s = Get-ClipSettings
$font = New-Object Drawing.Font('Segoe UI', 10)
$bold = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
$small = New-Object Drawing.Font('Segoe UI', 9)

$script:dy = 0
$form = New-Object Windows.Forms.Form
$form.Text = 'Clip settings'; $form.Font = $font
$form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false; $form.MinimizeBox = $false
$form.StartPosition = 'CenterScreen'; $form.ClientSize = New-Object Drawing.Size(460, 690); $form.TopMost = $true

function Add-Label($parent, [string]$text, [int]$x, [int]$y, $useFont = $null, [bool]$muted = $false) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object Drawing.Point($x, ($y + $script:dy)); $l.AutoSize = $true; $l.MaximumSize = New-Object Drawing.Size(420, 0)
    if ($useFont) { $l.Font = $useFont }
    if ($muted) { $l.ForeColor = [Drawing.Color]::DimGray }
    $parent.Controls.Add($l); return $l
}
function Add-Check([string]$text, [int]$y, [bool]$value) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $text; $c.Location = New-Object Drawing.Point(24, ($y + $script:dy)); $c.AutoSize = $true; $c.Checked = $value
    $form.Controls.Add($c); return $c
}
# A row of radio buttons in its own panel so each group is independent.
function Add-Radios([int]$y, [string[]]$options, [string]$selected) {
    $p = New-Object Windows.Forms.Panel
    $p.Location = New-Object Drawing.Point(20, ($y + $script:dy)); $p.Size = New-Object Drawing.Size(420, 30)
    $x = 4; $buttons = @()
    foreach ($o in $options) {
        $r = New-Object Windows.Forms.RadioButton
        $r.Text = $o; $r.AutoSize = $true; $r.Location = New-Object Drawing.Point($x, 3); $r.Checked = ($o -eq $selected)
        $p.Controls.Add($r); $buttons += $r; $x += 100
    }
    if (-not ($buttons | Where-Object Checked)) { $buttons[0].Checked = $true }
    $form.Controls.Add($p); return $buttons
}
function Add-Number([int]$x, [int]$y, [int]$value, [int]$min, [int]$max, [int]$width = 70) {
    $n = New-Object Windows.Forms.NumericUpDown
    $n.Location = New-Object Drawing.Point($x, ($y + $script:dy)); $n.Size = New-Object Drawing.Size($width, 26)
    $n.Minimum = $min; $n.Maximum = $max; $n.Value = [Math]::Max($min, [Math]::Min($max, $value))
    $form.Controls.Add($n); return $n
}

# --- Shape ---
[void](Add-Label $form 'Shape' 20 14 $bold)
$ratioButtons = Add-Radios 38 @('9:16', '16:9', '1:1', '4:5') ([string]$s.ratio)
[void](Add-Label $form '9:16 suits TikTok and Shorts. 16:9 only adds captions.' 24 70 $small $true)

# --- Layouts ---
[void](Add-Label $form 'Layouts to make' 20 104 $bold)
$fill = Add-Check 'Fill: gameplay zoomed to fill the frame, sides cut off' 130 ([bool]$s.layoutFill)
$fit = Add-Check 'Fit: whole picture in the middle, blurred background' 158 ([bool]$s.layoutFit)
$gameplay = Add-Check 'Gameplay: facecam on top, gameplay underneath' 186 ([bool]$s.layoutGameplay)
$story = Add-Check 'Story cut: camera on top, full screen at the big moment' 214 ([bool]$s.layoutStory)
[void](Add-Label $form 'One file per ticked layout. Story cut needs automatic highlights.' 24 242 $small $true)
$script:dy = 28

# --- Fit crop ---
[void](Add-Label $form 'Fit layout: how much of the picture to show' 20 248 $bold)
$fitButtons = Add-Radios 272 @('Original', '4:3', '1:1') $(switch ([string]$s.fitCrop) { '4:3' { '4:3' } '1:1' { '1:1' } default { 'Original' } })
[void](Add-Label $form 'Original shows everything. 4:3 and 1:1 trim the sides so the picture is bigger.' 24 304 $small $true)

# --- Facecam ---
[void](Add-Label $form 'Facecam area (for the Gameplay layout)' 20 338 $bold)
[void](Add-Label $form 'Left' 24 368); $camX = Add-Number 62 365 ([int]$s.cam.x) 0 3840 62
[void](Add-Label $form 'Top' 134 368); $camY = Add-Number 168 365 ([int]$s.cam.y) 0 2160 62
[void](Add-Label $form 'Width' 240 368); $camW = Add-Number 286 365 ([int]$s.cam.w) 0 3840 62
[void](Add-Label $form 'Height' 356 368); $camH = Add-Number 408 365 ([int]$s.cam.h) 0 2160 44
$camH.Size = New-Object Drawing.Size(48, 26)
$detect = New-Object Windows.Forms.Button
$detect.Text = 'Detect from Streamlabs'; $detect.Size = New-Object Drawing.Size(190, 30); $detect.Location = New-Object Drawing.Point(24, (400 + $script:dy))
$form.Controls.Add($detect)
$detectNote = Add-Label $form 'Reads where your camera sits in the current Streamlabs scene.' 222 406 $small $true
$detectNote.MaximumSize = New-Object Drawing.Size(225, 0)
$detect.add_Click({
    $cam = Get-FacecamFromStreamlabs
    if ($cam) { $camX.Value = $cam.x; $camY.Value = $cam.y; $camW.Value = $cam.w; $camH.Value = $cam.h; $detectNote.Text = "Found it: $($cam.w) x $($cam.h) at $($cam.x), $($cam.y)." }
    else { $detectNote.Text = 'Could not find a camera. Is Streamlabs open with your camera visible?' }
})

# --- Captions ---
[void](Add-Label $form 'Captions' 20 452 $bold)
$captions = Add-Check 'Burn spoken words into the formatted clips' 478 ([bool]$s.captions)
$capNote = if (Test-CaptionSupport) { 'Adds roughly as long as the clip itself to the conversion time.' } else { 'Caption tools are not installed, so this has no effect yet.' }
[void](Add-Label $form $capNote 24 506 $small $true)

# --- Highlights ---
[void](Add-Label $form 'Automatic highlights from full recordings' 20 540 $bold)
[void](Add-Label $form 'Highlights per recording' 24 571); $count = Add-Number 360 568 ([int]$s.highlightCount) 1 30
[void](Add-Label $form 'Length of each highlight (seconds)' 24 603); $seconds = Add-Number 360 600 ([int]$s.highlightSeconds) 15 180

$ai = Add-Check 'Let Claude Opus choose and trim highlights (needs API key)' 632 ([bool]$s.aiPicks)
$smart = Add-Check 'Without Claude: use what was said (slower)' 660 ([bool]$s.smartPicks)
$script:dy += 28
[void](Add-Label $form 'Editing' 20 668 $bold)
$kit = Add-Check 'Also save a CapCut kit (separate camera, game, captions)' 694 ([bool]$s.editKit)
$form.ClientSize = New-Object Drawing.Size(460, 840)

$save = New-Object Windows.Forms.Button
$save.Text = 'Save'; $save.Size = New-Object Drawing.Size(100, 32); $save.Location = New-Object Drawing.Point(230, (738 + $script:dy))
$cancel = New-Object Windows.Forms.Button
$cancel.Text = 'Cancel'; $cancel.Size = New-Object Drawing.Size(100, 32); $cancel.Location = New-Object Drawing.Point(340, (738 + $script:dy))
$form.Controls.AddRange(@($save, $cancel)); $form.AcceptButton = $save; $form.CancelButton = $cancel

$save.add_Click({
    $ratio = ($ratioButtons | Where-Object Checked | Select-Object -First 1).Text
    $fitCrop = ($fitButtons | Where-Object Checked | Select-Object -First 1).Text.ToLower()
    Save-ClipSettings ([ordered]@{
        ratio = $ratio; layoutFill = $fill.Checked; layoutFit = $fit.Checked; layoutGameplay = $gameplay.Checked; layoutStory = $story.Checked; fitCrop = $fitCrop
        cam = [ordered]@{ x = [int]$camX.Value; y = [int]$camY.Value; w = [int]$camW.Value; h = [int]$camH.Value }
        captions = $captions.Checked; smartPicks = $smart.Checked; aiPicks = $ai.Checked; editKit = $kit.Checked; highlightCount = [int]$count.Value; highlightSeconds = [int]$seconds.Value
        blur = $fit.Checked; crop = $fill.Checked
    })
    $form.Close()
})
$cancel.add_Click({ $form.Close() })

if ($args -contains '-Preview') { $form.Show(); [Windows.Forms.Application]::DoEvents(); $bmp = New-Object Drawing.Bitmap($form.Width, $form.Height); $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height))); $bmp.Save($args[($args.IndexOf('-Preview')) + 1]); $form.Close(); return }
[void]$form.ShowDialog()
