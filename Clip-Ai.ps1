# AI: who drives Clip Studio. Your AI, and an optional second AI.
# (On screen the word "seat" now means a team seat, the seats of the Stages tab: Seats.ps1. This page says "your AI" and
# "second AI". The code keeps its old names, Get-AiSeats and the rest, so nothing that works was renamed.)
#   Pilot     does the work: judges moments, plans the edit, writes headlines, chats.
#   Co-pilot  optional, and meant to be a different AI: it steps in when the pilot fails, or checks the pilot's work.
# Each seat can be Claude through the login on this PC, Claude with an API key, or any other AI service
# (OpenAI, Google Gemini, a free model running on this PC, or any address that speaks the same format).
# Choices are saved in settings.json ("ai"). Keys are saved in your Windows user settings, never in a file here.
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [ai] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$presets = [ordered]@{ openai = @{ label = 'OpenAI'; base = 'https://api.openai.com/v1' }; gemini = @{ label = 'Gemini'; base = 'https://generativelanguage.googleapis.com/v1beta/openai' }; local = @{ label = 'On this PC'; base = 'http://localhost:11434/v1' }; custom = @{ label = 'Custom'; base = '' } }

function Get-SeatCard([string]$x, [string]$title, [string]$what, [bool]$allowNone) {
    $field = { param($name, $tip, $max) "<Border CornerRadius=`"9`" Background=`"$($c.Field)`" BorderBrush=`"$($c.FieldBorder)`" BorderThickness=`"1`" Height=`"34`"><TextBox x:Name=`"$name`" Background=`"Transparent`" BorderThickness=`"0`" Foreground=`"$($c.Text)`" CaretBrush=`"$($c.Text)`" VerticalContentAlignment=`"Center`" Margin=`"8,0`" MaxLength=`"$max`" ToolTip=`"$tip`"/></Border>" }
    $svc = ($presets.Keys | ForEach-Object { "<RadioButton x:Name=`"${x}Svc_$_`" GroupName=`"${x}svc`" Tag=`"$_`" Content=`"$($presets[$_].label)`" Style=`"{StaticResource Seg}`"/>" }) -join ''
    return @"
        <StackPanel>
          <TextBlock Text="$title" FontSize="18" FontWeight="SemiBold" Margin="4,0,0,2"/>
          <TextBlock Text="$what" Style="{StaticResource Sub}" Margin="4,0,0,10"/>
          <Border Style="{StaticResource Group}">
            <StackPanel>
              <Border CornerRadius="11" Background="$($c.Track)" Padding="3">
                <UniformGrid Rows="1">
                  $(if ($allowNone) { "<RadioButton x:Name=`"${x}Kind_none`" GroupName=`"${x}kind`" Tag=`"none`" Content=`"Nobody`" Style=`"{StaticResource Seg}`"/>" })
                  <RadioButton x:Name="${x}Kind_login" GroupName="${x}kind" Tag="claude-login" Content="Claude login" Style="{StaticResource Seg}" ToolTip="Claude, through the Claude tool signed in on this PC. No key. Counts toward your Claude plan."/>
                  <RadioButton x:Name="${x}Kind_key" GroupName="${x}kind" Tag="anthropic" Content="Claude key" Style="{StaticResource Seg}" ToolTip="Claude with an Anthropic API key, billed by use."/>
                  <RadioButton x:Name="${x}Kind_other" GroupName="${x}kind" Tag="other" Content="Another AI" Style="{StaticResource Seg}" ToolTip="OpenAI, Google Gemini, a free model on this PC, or any service that speaks the same format."/>
                </UniformGrid>
              </Border>
              <StackPanel x:Name="${x}Other" Margin="0,12,0,0">
                <Border CornerRadius="11" Background="$($c.Track)" Padding="3"><UniformGrid Rows="1">$svc</UniformGrid></Border>
                <TextBlock Text="Address" Style="{StaticResource Sub}" Margin="2,10,0,5"/>
                $(& $field "${x}Base" 'Where the service answers. Filled in for you when you pick one above.' 200)
                <TextBlock Text="Model name" Style="{StaticResource Sub}" Margin="2,10,0,5"/>
                $(& $field "${x}Model" 'The model, written exactly as the service lists it. It must be one that can look at pictures, because Clip Studio sends frames from your video.' 80)
              </StackPanel>
              <StackPanel x:Name="${x}KeyPanel" Margin="0,12,0,0">
                <TextBlock x:Name="${x}KeyLabel" Text="Key" Style="{StaticResource Sub}" Margin="2,0,0,5"/>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border CornerRadius="9" Background="$($c.Field)" BorderBrush="$($c.FieldBorder)" BorderThickness="1" Height="34">
                    <PasswordBox x:Name="${x}Key" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" CaretBrush="$($c.Text)" VerticalContentAlignment="Center" Margin="8,0" ToolTip="Paste the key here and press Save key. It is stored in your Windows user settings, not in a file. A model on this PC needs no key."/>
                  </Border>
                  <Button x:Name="${x}KeySave" Grid.Column="1" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Save key" Margin="8,0,0,0"/>
                  <Button x:Name="${x}KeyRemove" Grid.Column="2" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Remove" Margin="6,0,0,0"/>
                </Grid>
              </StackPanel>
              <Border Height="1" Background="$($c.Hair)" Margin="0,12,0,10"/>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="${x}Status" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="2,0,10,0" MaxHeight="54" TextTrimming="CharacterEllipsis"/>
                <Button x:Name="${x}Test" Grid.Column="1" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Test this AI" ToolTip="Sends one short question and shows whether an answer came back."/>
              </Grid>
            </StackPanel>
          </Border>
        </StackPanel>
"@
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="30"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <StackPanel x:Name="Page" Width="1040" Margin="26,20,26,22" HorizontalAlignment="Center" VerticalAlignment="Top">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
$(Get-SeatCard 'P' 'Pilot' 'Does the work: judges moments, plans the edit, writes headlines, chats with you.' $false)
        <Grid Grid.Column="2">
$(Get-SeatCard 'C' 'Co-pilot' 'A second, different AI beside the pilot. Leave it empty to fly with one.' $true)
        </Grid>
      </Grid>
      <Grid Margin="0,16,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <StackPanel>
          <Button x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Blue}" Content="Save your AI" Width="190" HorizontalAlignment="Left"/>
          <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" Text=""/>
          <Expander x:Name="FoldAiFree" Style="{StaticResource Fold}" Header="What still needs the Claude login on this PC" Margin="0,6,0,0" IsExpanded="False">
          <TextBlock Style="{StaticResource Sub}" Margin="4,0,4,0" Text="One thing still needs Claude through the login on this PC, whichever AI you choose here: AI free hand. Everything else follows your AI and your second AI. Which stage of a clip the AI works is chosen under Seats, in Settings."/>
          </Expander>
        </StackPanel>
        <StackPanel Grid.Column="2" x:Name="RolePanel">
          <TextBlock Text="What the co-pilot does" Style="{StaticResource Head}"/>
          <Border CornerRadius="11" Background="$($c.Track)" Padding="3">
            <UniformGrid Rows="1">
              <RadioButton x:Name="RoleBackup" GroupName="role" Tag="backup" Content="Steps in if the pilot fails" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="RoleCheck" GroupName="role" Tag="check" Content="Checks the pilot's work" Style="{StaticResource Seg}"/>
            </UniformGrid>
          </Border>
          <TextBlock x:Name="RoleNote" Style="{StaticResource Sub}" Margin="4,10,4,0" Text=""/>
        </StackPanel>
      </Grid>
      <Border Height="1" Background="$($c.Hair)" Margin="0,22,0,16"/>
      <TextBlock Text="Claude logins" FontSize="18" FontWeight="SemiBold" Margin="4,0,0,2"/>
      <Expander x:Name="FoldLoginHow" Style="{StaticResource Fold}" Header="How the logins are tried" Margin="0,0,0,6" IsExpanded="False">
      <TextBlock Style="{StaticResource Sub}" Margin="4,0,0,4" Text="Every call to Claude goes to the first login here that is on. When its answer says it is out of usage, it rests until its reset time and the same call goes to the next one. Any other failure is never sent twice."/>
      </Expander>
      <Border Style="{StaticResource Group}">
        <StackPanel>
          <StackPanel x:Name="LoginRows"/>
          <Border Height="1" Background="$($c.Hair)" Margin="0,10,0,10"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock Text="Sign-ins on this PC" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="2,0,12,0"/>
            <WrapPanel x:Name="LoginFound" Grid.Column="1"/>
          </Grid>
          <Grid Margin="0,8,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock Text="Another folder" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="2,0,12,0"/>
            <TextBox x:Name="LoginFolder" Grid.Column="1" Style="{StaticResource Txt}" TextWrapping="NoWrap" FontSize="13" ToolTip="The folder that holds a Claude sign-in, for one the app did not find."/>
            <Button x:Name="LoginAddFolder" Grid.Column="2" Style="{StaticResource PillS}" Tag="&#xE710;" Content="Add this folder" Margin="8,0,0,0"/>
          </Grid>
          <TextBlock x:Name="LoginSaid" Style="{StaticResource Sub}" Margin="2,10,0,0" Text=""/>
          <Expander Style="{StaticResource Fold}" Header="How to add another sign-in" Margin="0,2,0,0" IsExpanded="False">
          <StackPanel>
          <TextBlock Style="{StaticResource Sub}" Margin="2,2,0,4" Text="Adding another Claude sign-in is a one-time setup on this PC; ask for help with it."/>
          <TextBlock Style="{StaticResource Sub}" Margin="2,2,0,0" Text="Signing in is yours to do, in a terminal: run  set CLAUDE_CONFIG_DIR=&lt;the login's folder&gt;  then  claude, then type /login. The usual sign-in needs no set line. Check sign-in asks the Claude tool about that one login, only when you press it."/>
          </StackPanel>
          </Expander>
        </StackPanel>
      </Border>
    </StackPanel>
  </Grid>
</Window>
"@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
$script:loading = $false; $script:dirty = $false
$kinds = @{ P = 'login', 'key', 'other'; C = 'none', 'login', 'key', 'other' }

function Get-Kind([string]$x) { foreach ($k in $kinds[$x]) { if ((N "${x}Kind_$k").IsChecked) { return [string](N "${x}Kind_$k").Tag } }; return $(if ($x -eq 'C') { 'none' } else { 'claude-login' }) }
function Read-Seat([string]$x) { return [ordered]@{ kind = (Get-Kind $x); base = ([string](N "${x}Base").Text).Trim().TrimEnd('/'); model = ([string](N "${x}Model").Text).Trim() } }
function Get-KeyName([string]$x) { if ((Get-Kind $x) -eq 'anthropic') { return 'ANTHROPIC_API_KEY' }; return $(if ($x -eq 'P') { 'CLIPSTUDIO_PILOT_KEY' } else { 'CLIPSTUDIO_COPILOT_KEY' }) }
function Test-KeyThere([string]$x) { return [bool]([Environment]::GetEnvironmentVariable((Get-KeyName $x), 'User')) }
function Show-Seat([string]$x) {
    $kind = Get-Kind $x
    (N "${x}Other").Visibility = if ($kind -eq 'other') { 'Visible' } else { 'Collapsed' }
    (N "${x}KeyPanel").Visibility = if ($kind -eq 'anthropic' -or $kind -eq 'other') { 'Visible' } else { 'Collapsed' }
    (N "${x}KeyLabel").Text = if ($kind -eq 'anthropic') { "Anthropic API key $(if (Test-KeyThere $x) { '(one is saved)' } else { '(none saved yet)' })" } else { "Key $(if (Test-KeyThere $x) { '(one is saved)' } else { '(none saved; a model on this PC needs none)' })" }
    (N "${x}KeyRemove").IsEnabled = (Test-KeyThere $x)
    (N "${x}Test").IsEnabled = ($kind -ne 'none')
    if ($x -eq 'C') { (N 'RolePanel').Opacity = if ($kind -eq 'none') { 0.4 } else { 1.0 }; (N 'RolePanel').IsEnabled = ($kind -ne 'none') }
    (N 'RoleNote').Text = if ((N 'RoleCheck').IsChecked) { 'Every answer is read a second time by the co-pilot against the same material, and corrected if something is clearly wrong. Slower, and it uses both AIs every time.' } else { 'The co-pilot is only used when the pilot cannot answer: signed out, out of usage, or offline.' }
}
function Set-Kind([string]$x, [string]$kind) { foreach ($k in $kinds[$x]) { (N "${x}Kind_$k").IsChecked = ([string](N "${x}Kind_$k").Tag -eq $kind) }; if (-not ($kinds[$x] | Where-Object { (N "${x}Kind_$_").IsChecked })) { (N "${x}Kind_$($kinds[$x][0])").IsChecked = $true } }
function Show-Form {
    $script:loading = $true
    $ai = $null; try { $ai = (Get-Content $script:SettingsFile -Raw | ConvertFrom-Json).ai } catch { Add-SilentError $_ }
    # nothing chosen yet: show what the app is doing today
    $pk = if ($ai -and $ai.pilot.kind) { [string]$ai.pilot.kind } elseif ([Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', 'User')) { 'anthropic' } else { 'claude-login' }
    Set-Kind 'P' $pk; Set-Kind 'C' $(if ($ai -and $ai.copilot.kind) { [string]$ai.copilot.kind } else { 'none' })
    foreach ($x in 'P', 'C') {
        $s = if ($x -eq 'P') { $ai.pilot } else { $ai.copilot }
        (N "${x}Base").Text = [string]$s.base; (N "${x}Model").Text = [string]$s.model
        $match = $presets.Keys | Where-Object { $presets[$_].base -and $presets[$_].base -eq ([string]$s.base).TrimEnd('/') } | Select-Object -First 1
        foreach ($k in $presets.Keys) { (N "${x}Svc_$k").IsChecked = ($k -eq $(if ($match) { $match } elseif ([string]$s.base) { 'custom' } else { '' })) }
        (N "${x}Status").Text = ''
    }
    (N 'RoleCheck').IsChecked = ($ai -and [string]$ai.copilotRole -eq 'check'); (N 'RoleBackup').IsChecked = -not (N 'RoleCheck').IsChecked
    Show-Seat 'P'; Show-Seat 'C'
    $script:loading = $false; $script:dirty = $false
}
function Mark-Dirty { if (-not $script:loading) { $script:dirty = $true; (N 'StatusText').Text = 'Not saved yet.' } }
function Save-Seats {
    $p = Read-Seat 'P'; $co = Read-Seat 'C'
    foreach ($pair in @(@('Pilot', $p), @('Co-pilot', $co))) { if ($pair[1].kind -eq 'other' -and (-not $pair[1].base -or -not $pair[1].model)) { (N 'StatusText').Text = "$($pair[0]): another AI needs both an address and a model name."; return $false } }
    if ($co.kind -ne 'none' -and $co.kind -eq $p.kind -and $co.base -eq $p.base -and $co.model -eq $p.model) { (N 'StatusText').Text = 'The co-pilot is the same AI as the pilot. Pick a different one, or set the co-pilot to Nobody.'; return $false }
    $o = [ordered]@{}; $j = $null; try { $j = Get-Content $script:SettingsFile -Raw | ConvertFrom-Json } catch { Add-SilentError $_ }
    if ($j) { foreach ($pr in $j.PSObject.Properties) { $o[$pr.Name] = $pr.Value } } else { foreach ($pr in (Get-ClipSettings).PSObject.Properties) { $o[$pr.Name] = $pr.Value } }
    $o['ai'] = [ordered]@{ pilot = $p; copilot = $(if ($co.kind -eq 'none') { $null } else { $co }); copilotRole = $(if ((N 'RoleCheck').IsChecked) { 'check' } else { 'backup' }) }
    Save-ClipSettings $o; $script:dirty = $false
    $seats = Get-AiSeats
    Write-Log "your AI saved: pilot $($seats.pilot.name)$(if ($seats.copilot) { ", co-pilot $($seats.copilot.name) ($($seats.role))" } else { ', no co-pilot' })"
    (N 'StatusText').Text = "Saved. Pilot: $($seats.pilot.name). Co-pilot: $(if ($seats.copilot) { "$($seats.copilot.name), which $(if ($seats.role -eq 'check') { 'checks the pilot''s work' } else { 'steps in if the pilot fails' })" } else { 'nobody' })."
    return $true
}
function Test-Seat([string]$x) {
    $s = Read-Seat $x
    if ($s.kind -eq 'other' -and (-not $s.base -or -not $s.model)) { (N "${x}Status").Text = 'Fill in the address and the model name first.'; return }
    (N "${x}Status").Text = 'Asking it one short question...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $seat = [pscustomobject]@{ kind = $s.kind; base = $s.base; model = $s.model; keyEnv = $(if ($x -eq 'P') { 'CLIPSTUDIO_PILOT_KEY' } else { 'CLIPSTUDIO_COPILOT_KEY' }); name = $(if ($s.model) { $s.model } else { 'Claude' }) }
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $a = Invoke-AiSeat $seat 'You are a connection test. Reply with the single word READY.' @(@{ role = 'user'; content = 'Are you there?' }) 90
        (N "${x}Status").Text = "It answered in $([Math]::Round($sw.Elapsed.TotalSeconds, 1)) s: `"$((([string]$a) -replace '\s+', ' ').Trim().Substring(0, [Math]::Min(40, (([string]$a) -replace '\s+', ' ').Trim().Length)))`""
    } catch { (N "${x}Status").Text = "No answer: $((([string]$_.Exception.Message) -replace '\s+', ' '))" }
}

# ---------- Claude logins: the sign-ins the app takes in turn (settings.json "claudeLogins", Common.ps1) ----------
# Drawing this part reads settings and the app's own note of the logins. Only "Check sign-in" asks the Claude tool
# anything, and only when it is pressed. Signing in is never done here: the page says how.
$script:loginSaid = @{}
function Get-LoginBrush([string]$colour) { return (New-Object Windows.Media.BrushConverter).ConvertFromString($colour) }
function New-LoginText([string]$text, [double]$size = 12, [string]$colour = '') {
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $text; $t.FontSize = $size; $t.Foreground = Get-LoginBrush $(if ($colour) { $colour } else { $c.Sub }); $t.VerticalAlignment = 'Center'; $t.TextTrimming = 'CharacterEllipsis'; return $t
}
# $what rides on the button as its CommandParameter (a button's Tag is its icon in the theme). $icon: a glyph code, or 0.
function New-LoginButton([string]$style, [string]$content, [string]$what, [string]$tip, [int]$icon = 0) {
    $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource($style); $b.Content = $content; $b.CommandParameter = $what; $b.ToolTip = $tip; $b.Margin = New-Object Windows.Thickness 6, 0, 0, 0
    if ($icon) { $b.Tag = [string][char]$icon }; return $b
}
function Get-LoginEdit { return @(Get-ClaudeLogins | ForEach-Object { [pscustomobject]@{ name = $_.name; folder = $_.folder; on = [bool]$_.on } }) }
function Save-LoginList($list, [string]$said) {
    try { Save-ClaudeLogins $list; (N 'LoginSaid').Text = $said; Write-Log "Claude logins: $said" } catch { (N 'LoginSaid').Text = [string]$_.Exception.Message }
    Show-Logins
}
function Get-LoginIndex([string]$key) { $l = @(Get-ClaudeLogins); for ($i = 0; $i -lt $l.Count; $i++) { if ($l[$i].key -eq $key) { return $i } }; return -1 }
function Get-LoginNewName([string]$folder) {
    $taken = @(Get-ClaudeLogins | ForEach-Object { $_.name.ToLowerInvariant() })
    $base = if (-not $folder) { $script:ClaudeUsualName } else { $leaf = (Split-Path $folder -Leaf) -replace '^\.claude[-_. ]*', ''; if ($leaf) { 'Login ' + $leaf.ToUpperInvariant() } else { 'Login' } }
    $n = $base; $k = 2; while ($taken -contains $n.ToLowerInvariant()) { $n = "$base $k"; $k++ }; return $n
}
function Add-Login([string]$folder) {
    $folder = ([string]$folder).Trim().Trim('"').TrimEnd('\', '/')
    if ($folder -and -not (Test-Path -LiteralPath $folder -PathType Container)) { (N 'LoginSaid').Text = 'There is no folder there. Type the whole path of the folder that holds the sign-in.'; return }
    $key = Get-ClaudeLoginKey $folder
    if (@(Get-ClaudeLogins | Where-Object { $_.key -eq $key }).Count) { (N 'LoginSaid').Text = 'That sign-in is in the list already.'; return }
    $list = @(Get-LoginEdit); $name = Get-LoginNewName $folder
    $list += [pscustomobject]@{ name = $name; folder = $folder; on = $true }
    Save-LoginList $list "$name added, last in the order. Type its own name over it if you like."
}
function Show-LoginFound {
    $w = N 'LoginFound'; $w.Children.Clear()
    $have = @(Get-ClaudeLogins | ForEach-Object { $_.key })
    $found = @(Find-ClaudeSignInFolders | Where-Object { $have -notcontains (Get-ClaudeLoginKey $(if ($_.Usual) { '' } else { $_.Folder })) })
    if (-not $found.Count) { [void]$w.Children.Add((New-LoginText 'Every sign-in found here is in the list.')); return }
    foreach ($f in $found) {
        $b = New-LoginButton 'PillS' "Add $($f.Name)" $(if ($f.Usual) { '' } else { $f.Folder }) "$(if ($f.Usual) { 'The usual sign-in' } else { $f.Folder }). Only whether a sign-in is there was looked at." 0xE710
        $b.Margin = New-Object Windows.Thickness 0, 0, 8, 4
        $b.Add_Click({ param($src, $e) Add-Login ([string]$src.CommandParameter) }); [void]$w.Children.Add($b)
    }
}
function Show-Logins {
    $rows = N 'LoginRows'; $rows.Children.Clear()
    $states = @(Get-ClaudeLoginStates); $n = $states.Count
    for ($i = 0; $i -lt $n; $i++) {
        $s = $states[$i]
        $g = New-Object Windows.Controls.Grid; $g.Margin = New-Object Windows.Thickness 0, $(if ($i) { 6 } else { 0 }), 0, 6
        foreach ($wd in 52, 200, -1, -2) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $(if ($wd -eq -1) { New-Object Windows.GridLength 1, 'Star' } elseif ($wd -eq -2) { [Windows.GridLength]::Auto } else { New-Object Windows.GridLength $wd }); $g.ColumnDefinitions.Add($cd) }
        foreach ($h in 0, 1) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = [Windows.GridLength]::Auto; $g.RowDefinitions.Add($rd) }
        $sw = New-Object Windows.Controls.CheckBox; $sw.Style = $win.FindResource('Sw'); $sw.IsChecked = [bool]$s.On; $sw.Tag = $s.Key; $sw.VerticalAlignment = 'Center'; $sw.ToolTip = 'On: this login is asked, in its turn. Off: it is left alone.'
        $sw.Add_Click({ param($src, $e) $list = @(Get-LoginEdit); $ix = Get-LoginIndex ([string]$src.Tag); if ($ix -lt 0) { return }; $list[$ix].on = [bool]$src.IsChecked; Save-LoginList $list "$($list[$ix].name) is $(if ($list[$ix].on) { 'on' } else { 'off' })." })
        [void]$g.Children.Add($sw)
        $tb = New-Object Windows.Controls.TextBox; $tb.Style = $win.FindResource('Txt'); $tb.Text = [string]$s.Name; $tb.Tag = $s.Key; $tb.MaxLength = 40; $tb.FontSize = 13; $tb.TextWrapping = 'NoWrap'; $tb.VerticalAlignment = 'Center'; $tb.ToolTip = 'The name you give this login. It is how the history and the run name it.'
        $tb.Add_LostFocus({ param($src, $e) $list = @(Get-LoginEdit); $ix = Get-LoginIndex ([string]$src.Tag); if ($ix -lt 0) { return }; $new = ([string]$src.Text).Trim(); if (-not $new -or $new -ceq $list[$ix].name) { $src.Text = $list[$ix].name; return }; $was = $list[$ix].name; $list[$ix].name = $new; Save-LoginList $list "$was is now called $new." })
        [Windows.Controls.Grid]::SetColumn($tb, 1); [void]$g.Children.Add($tb)
        $mid = New-Object Windows.Controls.StackPanel; $mid.Margin = New-Object Windows.Thickness 14, 0, 10, 0; $mid.VerticalAlignment = 'Center'
        $top = New-Object Windows.Controls.WrapPanel
        $kind = switch ($s.State) { 'missing' { 'needs you' } default { 'plain' } }      # calm (11-27): ready and signed-out-for-now are plain grey; only a sign-in that is missing needs him
        [void]$top.Children.Add([Windows.Markup.XamlReader]::Parse((Get-ClipStateChipXaml $c $s.Said $kind '0,0,8,0')))
        $used = New-LoginText "$(if ($i -eq 0) { 'Asked first. ' } else { "Asked $(@('first', 'second', 'third', 'fourth', 'fifth', 'sixth')[[Math]::Min($i, 5)]). " })$($s.UsedSaid)." 12; [void]$top.Children.Add($used)
        [void]$mid.Children.Add($top)
        $where = New-LoginText $s.Where 12 $c.Faint; $where.Margin = New-Object Windows.Thickness 0, 3, 0, 0; $where.ToolTip = $s.Where; [void]$mid.Children.Add($where)
        [Windows.Controls.Grid]::SetColumn($mid, 2); [void]$g.Children.Add($mid)
        $bp = New-Object Windows.Controls.StackPanel; $bp.Orientation = 'Horizontal'; $bp.VerticalAlignment = 'Center'
        foreach ($mv in @(@(0xE74A, -1, 'Ask this one sooner'), @(0xE74B, 1, 'Ask this one later'))) {
            $b = New-LoginButton 'Round' ([string][char]$mv[0]) "$($s.Key)|$($mv[1])" $mv[2]; $b.FontFamily = New-Object Windows.Media.FontFamily 'Segoe Fluent Icons, Segoe MDL2 Assets'; $b.FontSize = 12
            $b.IsEnabled = $(if ($mv[1] -lt 0) { $i -gt 0 } else { $i -lt $n - 1 }); if (-not $b.IsEnabled) { $b.Opacity = 0.35 }
            $b.Add_Click({ param($src, $e) $p = ([string]$src.CommandParameter) -split '\|'; $list = @(Get-LoginEdit); $ix = Get-LoginIndex $p[0]; $to = $ix + [int]$p[1]; if ($ix -lt 0 -or $to -lt 0 -or $to -ge $list.Count) { return }; $t = $list[$ix]; $list[$ix] = $list[$to]; $list[$to] = $t; Save-LoginList $list "$($t.name) is now asked $(@('first', 'second', 'third', 'fourth', 'fifth', 'sixth')[[Math]::Min($to, 5)])." })
            [void]$bp.Children.Add($b)
        }
        $chk = New-LoginButton 'PillS' 'Check sign-in' $s.Key 'Asks the Claude tool whether this one login is signed in. Only when you press it.' 0xE72E
        $chk.Add_Click({ param($src, $e)
            $k = [string]$src.CommandParameter; $lg = @(Get-ClaudeLogins | Where-Object { $_.key -eq $k }) | Select-Object -First 1; if (-not $lg) { return }
            (N 'LoginSaid').Text = "Asking the Claude tool about $($lg.name)..."; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
            $res = Test-ClaudeLoginSignIn ([string]$lg.folder); $script:loginSaid[$k] = [string]$res.Said
            Write-Log "Claude logins: Check sign-in for $($lg.name): $(if ($res.LoggedIn) { 'signed in' } else { 'not signed in' })"
            (N 'LoginSaid').Text = ''; Show-Logins })
        [void]$bp.Children.Add($chk)
        $rm = New-LoginButton 'PillS' 'Remove' $s.Key 'Takes this login off the list. Its sign-in on this PC is left as it is.' 0xE74D
        $rm.Add_Click({ param($src, $e) $list = @(Get-LoginEdit); $ix = Get-LoginIndex ([string]$src.CommandParameter); if ($ix -lt 0) { return }; $gone = $list[$ix].name; $list = @(for ($q = 0; $q -lt $list.Count; $q++) { if ($q -ne $ix) { $list[$q] } }); Save-LoginList $list "$gone is off the list. Its sign-in on this PC is untouched." })
        [void]$bp.Children.Add($rm)
        [Windows.Controls.Grid]::SetColumn($bp, 3); [void]$g.Children.Add($bp)
        $line = ''
        if ($script:loginSaid.ContainsKey($s.Key)) { $line = $script:loginSaid[$s.Key] } elseif ($s.State -eq 'out' -and $s.OutSaid) { $line = "The Claude tool said: $($s.OutSaid)" }
        if ($line) { $lt = New-LoginText $line 12 $c.Sub; $lt.TextWrapping = 'Wrap'; $lt.TextTrimming = 'None'; $lt.Margin = New-Object Windows.Thickness 0, 6, 0, 0; [Windows.Controls.Grid]::SetRow($lt, 1); [Windows.Controls.Grid]::SetColumn($lt, 1); [Windows.Controls.Grid]::SetColumnSpan($lt, 3); [void]$g.Children.Add($lt) }
        [void]$rows.Children.Add($g)
        if ($i -lt $n - 1) { $hr = New-Object Windows.Controls.Border; $hr.Height = 1; $hr.Background = Get-LoginBrush $c.Hair; [void]$rows.Children.Add($hr) }
    }
    Show-LoginFound
}

foreach ($x in 'P', 'C') {
    foreach ($k in $kinds[$x]) { (N "${x}Kind_$k").Add_Click({ param($src, $e) Show-Seat ([string]$src.Name).Substring(0, 1); Mark-Dirty }) }
    foreach ($k in $presets.Keys) { (N "${x}Svc_$k").Add_Click({ param($src, $e) $xx = ([string]$src.Name).Substring(0, 1); $b = $presets[[string]$src.Tag].base; if ($b) { (N "${xx}Base").Text = $b }; Mark-Dirty }) }
    (N "${x}Base").Add_TextChanged({ Mark-Dirty }); (N "${x}Model").Add_TextChanged({ Mark-Dirty })
    (N "${x}Test").Add_Click({ param($src, $e) Test-Seat ([string]$src.Name).Substring(0, 1) })
    (N "${x}KeySave").Add_Click({ param($src, $e)
        $xx = ([string]$src.Name).Substring(0, 1); $k = ([string](N "${xx}Key").Password).Trim()
        if (-not $k) { (N "${xx}Status").Text = 'Paste the key in the box first.'; return }
        $name = Get-KeyName $xx; [Environment]::SetEnvironmentVariable($name, $k, 'User'); [Environment]::SetEnvironmentVariable($name, $k, 'Process')
        (N "${xx}Key").Clear(); Write-Log "key saved for the $(if ($xx -eq 'P') { 'pilot' } else { 'co-pilot' })"; (N "${xx}Status").Text = 'Key saved. Press Test this AI to check it.'; Show-Seat $xx })
    (N "${x}KeyRemove").Add_Click({ param($src, $e)
        $xx = ([string]$src.Name).Substring(0, 1); $name = Get-KeyName $xx
        [Environment]::SetEnvironmentVariable($name, $null, 'User'); [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        Write-Log "key removed for the $(if ($xx -eq 'P') { 'pilot' } else { 'co-pilot' })"; (N "${xx}Status").Text = 'Key removed.'; Show-Seat $xx })
}
(N 'RoleBackup').Add_Click({ Show-Seat 'C'; Mark-Dirty }); (N 'RoleCheck').Add_Click({ Show-Seat 'C'; Mark-Dirty })
(N 'SaveButton').Add_Click({ [void](Save-Seats) })
(N 'LoginAddFolder').Add_Click({ $f = ([string](N 'LoginFolder').Text).Trim(); if (-not $f) { (N 'LoginSaid').Text = 'Type the folder that holds the sign-in first.'; return }; Add-Login $f; if ((N 'LoginSaid').Text -match ' added, ') { (N 'LoginFolder').Text = '' } })
Show-Form; (N 'StatusText').Text = ''; Show-Logins

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { if (-not $script:dirty) { Show-Form; (N 'StatusText').Text = '' }; Show-Logins }
    function Leave-Page { if ($script:dirty) { [void](Save-Seats) } }
    function Close-Page { if ($script:dirty) { try { [void](Save-Seats) } catch { Add-SilentError $_ } } }
    return
}
if ($Preview) {
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase] -and $e.OriginalSource -isnot [Windows.Controls.PasswordBox]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
[void]$win.ShowDialog()
