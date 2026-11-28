# Seats, in Settings: who works each stage of a clip.
#   the table       one row per seat: who sits there (the AI, the rules, you), "stays on this PC", "wait for me here",
#                   and what leaves the PC for each clip as the seat is set
#   one seat        picked in the table: its brief, open for you to change, "put the app's brief back", the seat's own
#                   rules (each with a delete), and what holds whatever the brief says
#   limits          how many clips get the seats, how often the app may send a clip back by itself, calls in one run
#   what a run costs, as set     WORKED OUT from the choices on the page, never measured
# Everything is kept in your own file (Feedback\seats.json, through Seats.ps1). Save writes who sits where, the two
# switches, the limits and the brief; a rule is added or deleted at once. Nothing here calls an AI or sends anything.
# To draw a chosen seat without the app:  $env:CLIP_PREVIEW_SEAT = 'editor'
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [seats] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$iconFont = 'Segoe Fluent Icons, Segoe MDL2 Assets'
$NS = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
$linkColour = $(if ($light) { $c.Accent } else { $c.Focus })
$seatIds = @($script:CrewOrder)
$cols = '<Grid.ColumnDefinitions><ColumnDefinition Width="132"/><ColumnDefinition Width="230"/><ColumnDefinition Width="72"/><ColumnDefinition Width="72"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>'

# one row of the table for each seat
$rowsXaml = ''
foreach ($id in $seatIds) {
    $i = $script:CrewInfo[$id]; $may = @($i.may); $stage = Get-CrewStageOfSeat $id
    $who = if ($may.Count) {
        $r = ''; foreach ($k in 'ai', 'rules', 'you') { if ($may -contains $k) { $r += "<RadioButton x:Name=`"Who_${id}_$k`" GroupName=`"who_$id`" Tag=`"${id}:$k`" Content=`"$($script:CrewWhoWord[$k])`" Style=`"{StaticResource Seg}`" Padding=`"11,6`" AutomationProperties.Name=`"$($i.name): $($script:CrewWhoWord[$k])`"/>" } }
        "<Border CornerRadius=`"12`" Background=`"$($c.Track)`" Padding=`"3`" HorizontalAlignment=`"Left`" VerticalAlignment=`"Center`"><StackPanel Orientation=`"Horizontal`">$r</StackPanel></Border>"
    } else { "<Border CornerRadius=`"12`" Background=`"$($c.Track)`" Padding=`"12,8`" HorizontalAlignment=`"Left`" VerticalAlignment=`"Center`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#xE72E;`" FontFamily=`"$iconFont`" FontSize=`"12`" Foreground=`"$($c.Faint)`" VerticalAlignment=`"Center`" Margin=`"0,1,8,0`"/><TextBlock Text=`"$($i.lock)`" FontSize=`"13`" Foreground=`"$($c.Sub)`"/></StackPanel></Border>" }
    $stayTip = if ($may.Count) { 'On: this job never sends anything. The rules do it, and its desk says so.' } else { 'Always on: this job is done by the app itself and never sends anything.' }
    $waitTip = if ($script:CrewWaitable -contains $id) { 'On: a run stops at this job and waits for you at its desk, until you hand on.' } elseif ($id -eq 'poster') { 'Always on: nothing is ever posted without your yes.' } else { 'Not built yet: a run cannot stop at this job.' }
    $rowsXaml += @"
            <Grid x:Name="Row_$id">
              <Border x:Name="RowBack_$id" BorderBrush="$($c.Hair)" BorderThickness="0,1,0,0" Background="Transparent"/>
              <Border x:Name="RowBar_$id" Width="3" HorizontalAlignment="Left" Background="Transparent"/>
              <Grid Margin="16,10,16,10">
                $cols
                <Button x:Name="Pick_$id" Tag="$id" Cursor="Hand" Background="Transparent" BorderThickness="0" HorizontalAlignment="Left" VerticalAlignment="Center" FocusVisualStyle="{StaticResource FocusBox}" AutomationProperties.Name="Show the plan of $($i.name)" ToolTip="$([Security.SecurityElement]::Escape($i.job)) Press to see and change its plan.">
                  <Button.Template><ControlTemplate TargetType="Button"><ContentPresenter/></ControlTemplate></Button.Template>
                  <StackPanel><TextBlock Text="$($i.name)" FontSize="15" FontWeight="SemiBold" Foreground="$($c.Text)"/><TextBlock Text="$(if ($c.Room -and $stage) { Get-StageTitle $stage } elseif ($c.Room) { 'Keeps track' } elseif ($stage) { (Get-StageTitle $stage).ToUpper() } else { 'KEEPS TRACK' })" FontSize="11" FontWeight="SemiBold" Foreground="$($c.Faint)" Margin="0,2,0,0"/></StackPanel>
                </Button>
                <Grid Grid.Column="1">$who</Grid>
                <CheckBox x:Name="Stay_$id" Grid.Column="2" Tag="$id" Style="{StaticResource Sw}" HorizontalAlignment="Center" VerticalAlignment="Center" AutomationProperties.Name="$($i.name) stays on this PC" ToolTip="$stayTip"/>
                <CheckBox x:Name="Wait_$id" Grid.Column="3" Tag="$id" Style="{StaticResource Sw}" HorizontalAlignment="Center" VerticalAlignment="Center" AutomationProperties.Name="Wait for me at $($i.name)" ToolTip="$waitTip"/>
                <TextBlock x:Name="Leaves_$id" Grid.Column="4" Text="" FontSize="12" TextWrapping="Wrap" LineHeight="17" VerticalAlignment="Center" Margin="8,0,0,0"/>
              </Grid>
            </Grid>

"@
}
function Get-LimitRow([string]$name, [string]$label, [string]$tag, [bool]$first) {
    return @"
              $(if (-not $first) { "<Border Style=`"{StaticResource Hair}`"/>" })
              <Grid Margin="0,8">
                <TextBlock Text="$label" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,132,0"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                  <Button Style="{StaticResource Round}" Content="&#x2212;" Tag="${name}:-${tag}" AutomationProperties.Name="Fewer: $label"/>
                  <TextBox x:Name="$name" Style="{StaticResource Num}" Width="48" Margin="6,0" AutomationProperties.Name="$label"/>
                  <Button Style="{StaticResource Round}" Content="+" Tag="${name}:${tag}" AutomationProperties.Name="More: $label"/>
                </StackPanel>
              </Grid>
"@
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Who does what" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="16">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
    </Border>
    <StackPanel x:Name="Page" Margin="26,20,26,22" Width="1150">
      <Grid Margin="4,0,0,16">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel Margin="0,0,24,0">
          <StackPanel Orientation="Horizontal">
            <Button x:Name="CrumbBack" Style="{StaticResource Link}" Content="Settings" FontWeight="Normal" VerticalAlignment="Center" ToolTip="Back to Settings"/>
            <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
            <TextBlock Text="Who does what" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/>
          </StackPanel>
          <TextBlock Text="Who does what" Style="{StaticResource Title}" Margin="0,4,0,0"/>
          <TextBlock x:Name="PageSub" Text="" Style="{StaticResource Sub}" FontSize="13" Margin="0,4,0,0" LineHeight="19"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="StagesButton" Tag="&#xE8FD;" Style="{StaticResource Pill}" Content="See them on Stages" Margin="0,0,8,0" ToolTip="The Stages tab shows each job's desk and the notes passed along."/>
          <Button x:Name="SaveButton" Tag="&#xE74E;" Style="{StaticResource Blue}" Content="Save" Width="120"/>
        </StackPanel>
      </Grid>

      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="372"/></Grid.ColumnDefinitions>
        <StackPanel>
          <Border Style="{StaticResource Group}" Padding="0,10,0,0">
            <StackPanel>
              <Grid Margin="16,0,16,8">
                $cols
                <TextBlock Text="Job" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Bottom"/>
                <TextBlock Grid.Column="1" Text="Who works on it" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Bottom"/>
                <TextBlock Grid.Column="2" Text="Stays on this PC" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" TextAlignment="Center" VerticalAlignment="Bottom"/>
                <TextBlock Grid.Column="3" Text="Wait for me here" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" TextAlignment="Center" VerticalAlignment="Bottom"/>
                <TextBlock Grid.Column="4" Text="What leaves this PC, as it is set" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Bottom" Margin="8,0,0,0"/>
              </Grid>
$rowsXaml
            </StackPanel>
          </Border>
          <Grid Margin="0,16,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border Style="{StaticResource Group}" Padding="16,12,16,12" VerticalAlignment="Top">
              <StackPanel>
                <TextBlock Text="Limits" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,4"/>
$(Get-LimitRow 'LimClips' 'Clips worked on in one run' '1:1:30' $true)
$(Get-LimitRow 'LimBacks' 'Times the app may send a clip back by itself' '1:0:5' $false)
$(Get-LimitRow 'LimCalls' 'Calls to the AI in one run, at most' '5:1:400' $false)
                <TextBlock Text="At a limit the rules finish the job, and the page says so. The same reason is never sent to the same job twice." Style="{StaticResource Sub}" LineHeight="17" Margin="0,8,0,0"/>
              </StackPanel>
            </Border>
            <Border Grid.Column="2" Style="{StaticResource Group}" Padding="16,12,16,14" VerticalAlignment="Top">
              <StackPanel>
                <TextBlock Text="What a run costs, as set" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,2"/>
                <StackPanel x:Name="CostFacts"/>
                <TextBlock x:Name="CostNote" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,10,0,0"/>
              </StackPanel>
            </Border>
          </Grid>
        </StackPanel>

        <Border Grid.Column="2" Style="{StaticResource Group}" Padding="16,12,16,16" VerticalAlignment="Top">
          <StackPanel>
            <Grid><TextBlock x:Name="BriefTitle" Text="" FontSize="17" FontWeight="SemiBold"/><Border x:Name="BriefChip" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
            <Expander x:Name="FoldBriefHow" Style="{StaticResource Fold}" Header="How this plan is used" Margin="0,0,0,4" IsExpanded="False">
              <TextBlock x:Name="BriefSub" Text="" Style="{StaticResource Sub}" LineHeight="17" Margin="0,0,0,4"/>
            </Expander>
            <TextBox x:Name="BriefBox" Style="{StaticResource Txt}" FontSize="13" AcceptsReturn="True" Height="300" VerticalScrollBarVisibility="Auto" MaxLength="12000" AutomationProperties.Name="The plan of this job"/>
            <Grid Margin="0,10,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Button x:Name="BriefBack" Tag="&#xE72C;" Style="{StaticResource PillS}" Content="Put the app's plan back" ToolTip="The text goes back to the one the app ships with. Yours is dropped when you press Save."/>
              <TextBlock x:Name="BriefCount" Grid.Column="1" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="12,0,0,0"/>
            </Grid>
            <Border Style="{StaticResource Hair}" Margin="0,14,0,12"/>
            <TextBlock x:Name="RulesTitle" Text="" FontSize="13" FontWeight="SemiBold"/>
            <TextBlock x:Name="RulesSub" Text="" Style="{StaticResource Sub}" Margin="0,2,0,8"/>
            <StackPanel x:Name="SeatRules"/>
            <StackPanel x:Name="RulePanel">
              <TextBox x:Name="RuleNew" Style="{StaticResource Txt}" FontSize="13" MaxLength="300" Margin="0,2,0,0" AutomationProperties.Name="A new rule for this job" ToolTip="One rule, in plain words. It is kept for this job alone."/>
              <Button x:Name="RuleAdd" Style="{StaticResource Link}" Content="Add it as a rule for this job" Margin="0,6,0,0"/>
            </StackPanel>
            <Border Style="{StaticResource Hair}" Margin="0,14,0,10"/>
            <Expander x:Name="FoldHolds" Style="{StaticResource Fold}" Header="Holds whatever the plan says" IsExpanded="False">
              <StackPanel x:Name="SeatHolds"/>
            </Expander>
          </StackPanel>
        </Border>
      </Grid>
      <StackPanel Orientation="Horizontal" Margin="4,16,0,0">
        <Ellipse Width="8" Height="8" Fill="$($c.Faint)" VerticalAlignment="Center" Margin="0,0,10,0"/>
        <TextBlock x:Name="StatusText" Text="" FontSize="13" Foreground="$($c.Sub)" VerticalAlignment="Center" TextWrapping="Wrap" MaxWidth="1100"/>
      </StackPanel>
    </StackPanel>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$name) { return $win.FindName($name) }
function Esc([string]$s) { $s = [string]$s; if ($s.StartsWith('{')) { $s = '{}' + $s }; return [Security.SecurityElement]::Escape($s) }
function New-Xaml([string]$x) { return $global:ClipXaml.Parse($x) }
function Get-Brush([string]$colour) { return (New-Object Windows.Media.BrushConverter).ConvertFromString($colour) }
function Go-Page([string]$name) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), $name) } catch { Add-SilentError $_ } }
function Get-Int([string]$name, [int]$min, [int]$max) { $v = 0; [void][int]::TryParse((N $name).Text, [ref]$v); return [Math]::Max($min, [Math]::Min($max, $v)) }

$script:open = 'story'; $script:briefs = @{}; $script:quiet = $false; $script:dirty = $false
# The seat as the page shows it now, saved or not: what is in your file with the choices on screen laid over it.
function Get-PageSeat([string]$id) {
    $s = Get-CrewSeat $id
    foreach ($k in 'ai', 'rules', 'you') { $rb = N "Who_${id}_$k"; if ($rb -and $rb.IsChecked) { $s.who = $k; $s.whoSet = $true } }
    if ($s.may.Count) { $s.stays = [bool](N "Stay_$id").IsChecked }
    if ($s.canWait) { $s.wait = [bool](N "Wait_$id").IsChecked }
    return $s
}
function Show-Leaves([string]$id) {
    $s = Get-PageSeat $id; $w = Get-CrewSeatWorker $id $s; $t = N "Leaves_$id"; $t.Inlines.Clear()
    $bold = 'Nothing.'; $rest = ''
    if ($w.Sends) { $bold = [string]$s.leaves; $rest = 'No video and no sound.' }
    elseif (-not $s.may.Count) { $rest = [string]$s.leaves }
    elseif ($s.who -eq 'you') { $rest = $(if ($id -eq 'poster') { 'You write the captions. Nothing is ever posted without your yes.' } else { 'You do this job, at its desk.' }) }
    elseif ($s.who -eq 'rules') { $rest = 'The rules do this job.' }
    elseif ($s.stays) { $rest = 'It stays on this PC: the rules do this job.' }
    elseif ($w.NotBuilt) { $rest = $(if ($id -eq 'poster') { 'Not built yet: captions are drafted on the Post page, as before.' } else { 'Not built yet: the rules do this job. The AI has no call for this job.' }) }
    else { $rest = '"Let the AI pick and trim" is off in Settings, so no AI is asked.' }
    $r1 = New-Object Windows.Documents.Run $bold; $r1.FontWeight = 'SemiBold'; $r1.Foreground = Get-Brush $c.Text; [void]$t.Inlines.Add($r1)
    if ($rest) { $r2 = New-Object Windows.Documents.Run (' ' + $rest); $r2.Foreground = Get-Brush $c.Sub; [void]$t.Inlines.Add($r2) }
}
function Add-Fact($panel, [string]$label, [string]$value, [string]$colour = '') {
    [void]$panel.Children.Add((New-Xaml ("<Grid $NS Margin='0,8,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
        "<TextBlock Text='$(Esc $label)' FontSize='13' Foreground='$($c.Sub)' Margin='0,0,12,0'/><TextBlock Grid.Column='1' Text='$(Esc $value)' FontSize='13' FontWeight='SemiBold' Foreground='$(if ($colour) { $colour } else { $c.Text })' TextAlignment='Right' TextWrapping='Wrap'/></Grid>")))
}
# What a run costs with the choices on the page. Worked out, never measured: the page says so.
function Show-Cost {
    $p = N 'CostFacts'; $p.Children.Clear(); $clips = Get-Int 'LimClips' 1 30
    $story = Get-CrewSeatWorker 'story' (Get-PageSeat 'story'); $calls = $(if ($story.By -eq 'the AI') { 1 } else { 0 })
    Add-Fact $p "Calls for $clips clips" $(if ($calls) { '1' } else { 'none' })
    Add-Fact $p 'If every clip is sent back' $(if ($calls) { 'still 1: the rules answer a send-back' } else { 'none' })
    Add-Fact $p 'Paid by' $(if ($calls) { 'your own AI, as set on the AI page' } else { 'nothing to pay' })
    Add-Fact $p 'Still pictures sent' $(if ($calls) { '5 for each clip the rules find' } else { 'none' })
    $nb = @('editor', 'designer', 'gate', 'poster' | Where-Object { (Get-CrewSeatWorker $_ (Get-PageSeat $_)).NotBuilt } | ForEach-Object { Get-CrewSeatName $_ })
    (N 'CostNote').Text = 'Worked out from the choices on this page, not measured. What a run sent is on the Stages tab, under This run.' + $(if ($nb.Count) { " Set to the AI and not built yet, so they add nothing: $($nb -join ', ')." } else { '' })
}
function Set-RowLook {
    foreach ($id in $seatIds) { $on = ($id -eq $script:open); (N "RowBack_$id").Background = Get-Brush $(if ($on) { (Get-ClipSelFill $c) } else { 'Transparent' }); (N "RowBar_$id").Background = Get-Brush $(if ($on) { (Get-ClipSelEdge $c) } else { 'Transparent' }) }
}
function Keep-Brief { if ($script:open) { $script:briefs[$script:open] = [string](N 'BriefBox').Text } }
function Show-Seat([string]$id) {
    if ($seatIds -notcontains $id) { $id = 'story' }
    $script:open = $id; $s = Get-CrewSeat $id; $the = Get-CrewThe $id; Set-RowLook
    $text = [string]$s.brief; if ($script:briefs.ContainsKey($id)) { $text = [string]$script:briefs[$id] }
    $script:quiet = $true; (N 'BriefBox').Text = $text; $script:quiet = $false
    (N 'BriefTitle').Text = "$($s.name)'s plan"; Show-BriefState
    (N 'RulesTitle').Text = "$($s.name)'s own rules"; (N 'RulesSub').Text = $(if ($id -eq 'ops') { 'The app takes no rules of yours: its limits are on this page.' } else { "From your notes. For $the and no other job." })
    $p = N 'SeatRules'; $p.Children.Clear()
    if (-not $s.rules.Count -and $id -ne 'ops') { [void]$p.Children.Add((New-Xaml "<TextBlock $NS Text='None yet. A note you write when you send a clip back can be made a rule for this job.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,0,0,6'/>")) }
    foreach ($r in $s.rules) {
        $g = New-Xaml ("<Border $NS CornerRadius='8' Padding='10,6,6,6' Margin='0,0,0,6' Background='$($c.Field)' BorderBrush='$($c.FieldBorder)' BorderThickness='1'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><TextBlock Text='$(Esc $r)' FontSize='13' TextWrapping='Wrap' LineHeight='18' VerticalAlignment='Center'/></Grid></Border>")
        $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Round'); $b.Width = 24; $b.Height = 24; $b.Margin = New-Object Windows.Thickness 6, 0, 0, 0; $b.VerticalAlignment = 'Top'; $b.ToolTip = 'Delete this rule'; $b.DataContext = [string]$r
        [Windows.Automation.AutomationProperties]::SetName($b, "Delete the rule: $r"); [Windows.Controls.Grid]::SetColumn($b, 1)
        $b.Content = New-Xaml "<TextBlock $NS Text='&#xE8BB;' FontFamily='$iconFont' FontSize='11' Margin='0,2,0,0'/>"
        $b.Add_Click({ param($src, $e) $rule = [string]$src.DataContext; Keep-Brief; try { if (Remove-CrewSeatRule $script:open $rule) { Write-Log "a rule of $(Get-CrewThe $script:open) deleted by you: $rule"; (N 'StatusText').Text = 'The rule was deleted.' } } catch { (N 'StatusText').Text = "The rule could not be deleted: $($_.Exception.Message)" }; Show-Seat $script:open })
        [void]$g.Child.Children.Add($b); [void]$p.Children.Add($g)
    }
    (N 'RulePanel').Visibility = $(if ($id -eq 'ops') { 'Collapsed' } else { 'Visible' })
    $h = N 'SeatHolds'; $h.Children.Clear()
    foreach ($x in $s.holds) { [void]$h.Children.Add((New-Xaml "<Grid $NS Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='22'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><TextBlock Text='&#xE72E;' FontFamily='$iconFont' FontSize='12' Foreground='$($c.Faint)' Margin='0,2,0,0'/><TextBlock Grid.Column='1' Text='$(Esc $x)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17'/></Grid>")) }
}
# Whose text is in the box now (the app's, yours as saved, or yours not saved yet), and how long it is.
function Show-BriefState {
    $s = Get-CrewSeat $script:open; $text = ([string](N 'BriefBox').Text).Trim(); $isApp = ($text -ceq ([string]$s.briefApp).Trim()); $saved = ($text -ceq ([string]$s.brief).Trim())
    (N 'BriefChip').Child = New-Xaml (Get-ClipStateChipXaml $c $(if ($isApp) { 'The app''s plan' } elseif ($saved) { 'Your version' } else { 'Your version, not saved' }) $(if ($isApp) { 'plain' } elseif ($saved) { 'the AI' } else { 'held' }) '0,0,0,0')
    $when = ''; if ($s.briefIs -eq 'yours' -and $saved -and [string]$s.briefChanged) { try { $when = ' You changed it on ' + ([DateTime]::Parse([string]$s.briefChanged, [Globalization.CultureInfo]::InvariantCulture)).ToString('d MMMM', [Globalization.CultureInfo]::InvariantCulture) + '.' } catch { $when = '' } }
    (N 'BriefSub').Text = "$(Get-CrewBriefUse $script:open $s)$when A changed plan is used for every recording until you put the app's back."
    (N 'BriefCount').Text = "$(Get-CrewWordCount $text) words here, $($s.briefAppWords) in the app's"; (N 'BriefBack').IsEnabled = (-not $isApp)
}
function Mark-Dirty { if ($script:quiet) { return }; $script:dirty = $true; (N 'SaveButton').Content = 'Save'; (N 'StatusText').Text = 'Not saved yet. Press Save to keep the choices on this page.' }
function Show-All {
    $script:quiet = $true
    foreach ($id in $seatIds) {
        $s = Get-CrewSeat $id
        foreach ($k in 'ai', 'rules', 'you') { $rb = N "Who_${id}_$k"; if ($rb) { $rb.IsChecked = ($s.who -eq $k) } }
        $st = N "Stay_$id"; $st.IsChecked = [bool]$s.stays; $st.IsEnabled = [bool]$s.may.Count; if (-not $s.may.Count) { $st.Opacity = 0.55 }
        $wt = N "Wait_$id"; $wt.IsChecked = [bool]($s.wait -or $s.who -eq 'you'); $wt.IsEnabled = [bool]($s.canWait -and $s.who -ne 'you'); if ($id -eq 'ops') { $wt.Visibility = 'Hidden' } elseif (-not $s.canWait) { $wt.Opacity = 0.55 }
    }
    $l = Get-CrewLimits; (N 'LimClips').Text = [string]$l.clips; (N 'LimBacks').Text = [string]$l.sendBacks; (N 'LimCalls').Text = [string]$l.calls
    $script:quiet = $false
    foreach ($id in $seatIds) { Show-Leaves $id }
    Show-Cost; Show-Seat $script:open
    $n = 0; try { $n = @(Get-HouseRules).Count } catch { Add-SilentError $_ }
    (N 'PageSub').Text = 'Who works each stage of a clip. The AI here is your own, as set on the AI page. A job the AI does not do is done by the plain rules, or by you. Today the AI has a call for the Story writer only; the other jobs say "not built yet" when set to the AI.'
    if (-not $script:dirty) { (N 'StatusText').Text = "Your house rules still go to every AI call. There $(if ($n -eq 1) { 'is 1' } else { "are $n" }), on Home. A job's own rules are for that job alone." }
}
# A seat that is yours always waits for you: the switch follows the choice and says so.
function Sync-Wait([string]$id) {
    $s = Get-CrewSeat $id; if (-not $s.canWait) { return }
    $you = [bool]((N "Who_${id}_you") -and (N "Who_${id}_you").IsChecked); $wt = N "Wait_$id"
    $script:quiet = $true; if ($you) { $wt.IsChecked = $true }; $wt.IsEnabled = (-not $you); $script:quiet = $false
}
function Save-All {
    Keep-Brief; $said = @()
    try {
        foreach ($id in $seatIds) {
            $s = Get-CrewSeat $id; if (-not $s.may.Count) { continue }
            foreach ($k in 'ai', 'rules', 'you') { $rb = N "Who_${id}_$k"; if ($rb -and $rb.IsChecked -and ($s.who -ne $k -or -not $s.whoSet)) { Set-CrewSeatWho $id $k; if ($s.who -ne $k) { $said += "$($s.name): $($script:CrewWhoWord[$k])" } } }
            $st = [bool](N "Stay_$id").IsChecked; if ($st -ne [bool]$s.stays) { Set-CrewSeatStays $id $st; $said += "$($s.name) $(if ($st) { 'stays on this PC' } else { 'may send' })" }
            if ($s.canWait) { $you = [bool]((N "Who_${id}_you") -and (N "Who_${id}_you").IsChecked); $wt = [bool]((N "Wait_$id").IsChecked -and -not $you); if ($wt -ne [bool]((Get-CrewSeat $id).wait)) { Set-CrewSeatWait $id $wt; $said += "$($s.name) $(if ($wt) { 'waits for you' } else { 'does not wait' })" } }
        }
        foreach ($id in @($script:briefs.Keys)) { $s = Get-CrewSeat $id; $t = ([string]$script:briefs[$id]).Trim(); if ($t -cne ([string]$s.brief).Trim()) { if (Set-CrewBrief $id $t) { $said += "$($s.name)'s plan is yours now" } else { $said += "$($s.name)'s plan is the app's again" } } }
        $l = Get-CrewLimits; $a = Get-Int 'LimClips' 1 30; $b = Get-Int 'LimBacks' 0 5; $c3 = Get-Int 'LimCalls' 1 400
        if ($a -ne $l.clips -or $b -ne $l.sendBacks -or $c3 -ne $l.calls) { Set-CrewLimits $a $b $c3; $said += 'the limits' }
        $script:briefs = @{}; $script:dirty = $false; (N 'SaveButton').Content = 'Saved'
        Write-Log "seats saved by you: $(if ($said.Count) { $said -join '; ' } else { 'nothing was changed' })"
        Show-All; (N 'StatusText').Text = "Saved at $(Get-Date -Format 'h:mm tt'). $(if ($said.Count) { 'Changed: ' + ($said -join '; ') + '. ' })It applies from the next run on."
        return $true
    } catch { (N 'StatusText').Text = "It could not be saved: $($_.Exception.Message)"; Write-Log "seats could not be saved: $($_.Exception.Message)"; return $false }
}

# ---------- behaviour ----------
foreach ($id in $seatIds) {
    (N "Pick_$id").Add_Click({ param($src, $e) Keep-Brief; Show-Seat ([string]$src.Tag) })
    foreach ($k in 'ai', 'rules', 'you') { $rb = N "Who_${id}_$k"; if ($rb) { $rb.Add_Click({ param($src, $e) $sid = ([string]$src.Tag).Split(':')[0]; Sync-Wait $sid; Show-Leaves $sid; Show-Cost; Mark-Dirty }) } }
    (N "Stay_$id").Add_Click({ param($src, $e) Show-Leaves ([string]$src.Tag); Show-Cost; Mark-Dirty })
    (N "Wait_$id").Add_Click({ param($src, $e) Mark-Dirty })
}
foreach ($n in 'LimClips', 'LimBacks', 'LimCalls') {
    (N $n).Add_PreviewTextInput({ param($src, $e) $e.Handled = ($e.Text -notmatch '^\d+$') })
    (N $n).Add_TextChanged({ if (-not $script:quiet) { Show-Cost; Mark-Dirty } })
}
# the round - / + buttons carry "Field:step:min:max" in their Tag
(N 'Page').AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
    param($src, $e)
    $b = $e.OriginalSource
    if ($b -is [Windows.Controls.Button] -and [string]$b.Tag -match '^(Lim\w+):(-?\d+):(\d+):(\d+)$') { $box = N $Matches[1]; $step = [int]$Matches[2]; $lo = [int]$Matches[3]; $hi = [int]$Matches[4]; $v = 0; [void][int]::TryParse($box.Text, [ref]$v); $box.Text = [string][Math]::Max($lo, [Math]::Min($hi, $v + $step)) }
})
(N 'BriefBox').Add_TextChanged({ if ($script:quiet) { return }; Show-BriefState; Mark-Dirty })
(N 'BriefBack').Add_Click({ (N 'BriefBox').Text = [string](Get-CrewSeat $script:open).briefApp })
(N 'RuleAdd').Add_Click({
    $t = ([string](N 'RuleNew').Text).Trim(); if (-not $t) { return }; Keep-Brief
    try { if (Add-CrewSeatRule $script:open $t) { Write-Log "a rule for $(Get-CrewThe $script:open) added by you: $t"; (N 'StatusText').Text = "That is now a rule for $(Get-CrewThe $script:open), and for no other seat."; (N 'RuleNew').Text = '' } else { (N 'StatusText').Text = 'That rule is already there, or it is longer than 300 letters.' } }
    catch { (N 'StatusText').Text = "The rule could not be added: $($_.Exception.Message)" }
    Show-Seat $script:open
})
(N 'SaveButton').Add_Click({ [void](Save-All) })
(N 'CrumbBack').Add_Click({ Go-Page 'settings' })
(N 'StagesButton').Add_Click({ Go-Page 'stages' })

# Another page can ask for one seat to be opened here: a note with the seat's name.
function Read-WantedSeat {
    $f = Join-Path $env:TEMP 'clipstudio-seats-open.txt'; if (-not (Test-Path -LiteralPath $f)) { return '' }
    $t = ''; try { $t = ([IO.File]::ReadAllText($f)).Trim() } catch { Add-SilentError $_ }; Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    return $t
}
function Show-First {
    $want = Read-WantedSeat; if ($want) { $script:open = $want }
    if ($env:CLIP_PREVIEW_SEAT -and ($Preview -or $Embedded)) { $script:open = [string]$env:CLIP_PREVIEW_SEAT }
    Show-All
}

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { if (-not $script:dirty) { $script:briefs = @{} }; Show-First }
    # Leaving the tab keeps what was changed here (the same path as the Save button), only when something was changed.
    function Leave-Page { if ($script:dirty) { try { [void](Save-All) } catch { Add-SilentError $_ } } }
    function Close-Page { if ($script:dirty) { try { [void](Save-All) } catch { Add-SilentError $_ } } }
    return
}
Show-First
if ($Preview) {
    $root = $win.Content
    $root.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $sz = $root.DesiredSize
    $root.Arrange([Windows.Rect]::new(0, 0, $sz.Width, $sz.Height)); $root.UpdateLayout()
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$sz.Width), ([int]$sz.Height), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $rtb.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); try { $enc.Save($fs) } finally { $fs.Close() }
    return
}
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.TextBoxBase]) { try { $win.DragMove() } catch { Add-SilentError $_ } } })
[void]$win.ShowDialog()
