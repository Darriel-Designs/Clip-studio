# AI: who drives Clip Studio. Two seats.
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

$light = $false
try { $light = ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { Add-SilentError $_ }
if ($light) {
    $c = @{ Top = '#F9FFFFFF'; Bottom = '#F5EEF0F6'; Text = '#FF1D1D1F'; Sub = '#A61D1D1F'; Group = '#0D000000'; Hair = '#14000000'; Track = '#14000000'; SegOn = '#FFFFFFFF'; Field = '#FFFFFFFF'; FieldBorder = '#1F000000'; Sec = '#12000000'; SecBorder = '#14000000' }
} else {
    $c = @{ Top = '#F43A3A40'; Bottom = '#F419191D'; Text = '#FFFFFFFF'; Sub = '#C4FFFFFF'; Group = '#0FFFFFFF'; Hair = '#14FFFFFF'; Track = '#1AFFFFFF'; SegOn = '#40FFFFFF'; Field = '#38000000'; FieldBorder = '#30FFFFFF'; Sec = '#26FFFFFF'; SecBorder = '#38FFFFFF' }
}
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
                <Button x:Name="${x}Test" Grid.Column="1" Style="{StaticResource Pill}" Height="34" FontSize="13" Content="Test this seat" ToolTip="Sends one short question and shows whether an answer came back."/>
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
        FontFamily="Segoe UI Variable Display, Segoe UI" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="Margin" Value="4,0,0,7"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
    <Style x:Key="Group" TargetType="Border"><Setter Property="CornerRadius" Value="16"/><Setter Property="Background" Value="$($c.Group)"/><Setter Property="Padding" Value="14,14,14,12"/></Style>
    <Style x:Key="Pill" TargetType="Button">
      <Setter Property="Height" Value="38"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="Background" Value="$($c.Sec)"/><Setter Property="BorderBrush" Value="$($c.SecBorder)"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Grid x:Name="g">
          <Border x:Name="b" CornerRadius="19" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"/>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="14,0,14,1"/>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.66"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.38"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Blue" TargetType="Button" BasedOn="{StaticResource Pill}"><Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#FF0A84FF"/><Setter Property="Background" Value="#FF0A84FF"/></Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="$($c.Sub)"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" CornerRadius="8" Background="Transparent" Padding="6,6"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="$($c.SegOn)"/><Setter Property="Foreground" Value="$($c.Text)"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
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
          <Button x:Name="SaveButton" Style="{StaticResource Blue}" Content="Save the seats" Width="190" HorizontalAlignment="Left"/>
          <TextBlock x:Name="StatusText" Style="{StaticResource Sub}" Margin="4,10,4,0" Text=""/>
          <TextBlock Style="{StaticResource Sub}" Margin="4,12,4,0" Text="Two things still need Claude through the login on this PC, whoever is in the seats: the captions written for the Post tab, and AI free hand. Everything else follows the seats."/>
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
    Write-Log "seats saved: pilot $($seats.pilot.name)$(if ($seats.copilot) { ", co-pilot $($seats.copilot.name) ($($seats.role))" } else { ', no co-pilot' })"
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

foreach ($x in 'P', 'C') {
    foreach ($k in $kinds[$x]) { (N "${x}Kind_$k").Add_Click({ param($src, $e) Show-Seat ([string]$src.Name).Substring(0, 1); Mark-Dirty }) }
    foreach ($k in $presets.Keys) { (N "${x}Svc_$k").Add_Click({ param($src, $e) $xx = ([string]$src.Name).Substring(0, 1); $b = $presets[[string]$src.Tag].base; if ($b) { (N "${xx}Base").Text = $b }; Mark-Dirty }) }
    (N "${x}Base").Add_TextChanged({ Mark-Dirty }); (N "${x}Model").Add_TextChanged({ Mark-Dirty })
    (N "${x}Test").Add_Click({ param($src, $e) Test-Seat ([string]$src.Name).Substring(0, 1) })
    (N "${x}KeySave").Add_Click({ param($src, $e)
        $xx = ([string]$src.Name).Substring(0, 1); $k = ([string](N "${xx}Key").Password).Trim()
        if (-not $k) { (N "${xx}Status").Text = 'Paste the key in the box first.'; return }
        $name = Get-KeyName $xx; [Environment]::SetEnvironmentVariable($name, $k, 'User'); [Environment]::SetEnvironmentVariable($name, $k, 'Process')
        (N "${xx}Key").Clear(); Write-Log "key saved for the $(if ($xx -eq 'P') { 'pilot' } else { 'co-pilot' })"; (N "${xx}Status").Text = 'Key saved. Press Test this seat to check it.'; Show-Seat $xx })
    (N "${x}KeyRemove").Add_Click({ param($src, $e)
        $xx = ([string]$src.Name).Substring(0, 1); $name = Get-KeyName $xx
        [Environment]::SetEnvironmentVariable($name, $null, 'User'); [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        Write-Log "key removed for the $(if ($xx -eq 'P') { 'pilot' } else { 'co-pilot' })"; (N "${xx}Status").Text = 'Key removed.'; Show-Seat $xx })
}
(N 'RoleBackup').Add_Click({ Show-Seat 'C'; Mark-Dirty }); (N 'RoleCheck').Add_Click({ Show-Seat 'C'; Mark-Dirty })
(N 'SaveButton').Add_Click({ [void](Save-Seats) })
Show-Form; (N 'StatusText').Text = ''

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { if (-not $script:dirty) { Show-Form; (N 'StatusText').Text = '' } }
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
