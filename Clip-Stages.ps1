# Stages: one recording, shown as the seven stages every clip goes through.
#   the rail        Understand, Story, Cut, Look, Sound, Check, Post: what each did, and how it knows
#   the clips       one row per clip with a dot per stage, then the moments that were held back
#   Needs you       whatever is waiting for you, and why
#   one stage       picked on the rail: what it does, what it refuses to pass on, what is not built yet, and its work
#                   (the kept and held-back moments at Story, every check's result at Check, the songs at Understand)
#   one clip        its history: each thing a stage did to it, why, and who decided (measured, the rules, the AI, you)
# Every stage has a SEAT (Seats.ps1): the rail names the seat and who sat there, a clip's row says who has it now, and
# the stage picked on the rail is shown as that seat's desk (Seat-Desk.ps1, which this file loads).
# The page READS (Stages.ps1 works everything out from the notes the steps already keep). What it writes is only ever
# your own call, recorded in the history as you: at Story, hold a moment back or keep it again (Set-ClipStoryChoice);
# on a clip's page, send it back to a stage with a note (Send-Back.ps1, in its own process; the AI is never called)
# or pass it for posting though Check stopped it (Set-ClipPostAnyway).
# To draw the send-back card filled in:  $env:CLIP_PREVIEW_NOTE = 'shorter'   and   $env:CLIP_PREVIEW_SENDSTAGE = 'cut'
# To draw a chosen view without the app:  $env:CLIP_PREVIEW_STAGE = 'check'   or   $env:CLIP_PREVIEW_CLIP = '1'
# (and CLIP_PREVIEW_REC = '2' for the second newest recording, CLIP_PREVIEW_CHECKOPEN = '1' to open the first list of checks, CLIP_PREVIEW_ROWOPEN = '1' to open the first clip's line)
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$inv = [Globalization.CultureInfo]::InvariantCulture
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [stages] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }
$tmp = Join-Path $env:TEMP 'clip-review'; New-Item -ItemType Directory -Force (Join-Path $tmp 'made-thumbs') | Out-Null
$ffmpeg = $null; try { $ffmpeg = Get-ClipFfmpeg } catch { Add-SilentError $_ }

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$pageW = $(if ($c.Room) { 1288 } else { 1150 }); $chkW = $(if ($c.Room) { 196 } else { 140 })      # Control room: the page uses the width the window gives it (up to the 1340 of the content area less its margins), not a narrow column on the left; every other look keeps its width
# CALM (his word W-0558): ONE colour for "needs YOU to act", the theme's red. Every other state (ready, held, sent back, passed, built)
# is quiet grey. A page is its own module, so these two copies of the theme's look and chip change this page alone: ready, held and
# to-do-again are grey here, not green or amber, and the rail node, the stage dot and every chip that read them follow.
function Get-ClipStateLook([hashtable]$c, [string]$state) {
    switch ($state) {
        'done'      { return @{ Colour = $c.On; Glyph = 'E73E'; Word = 'Done' } }
        'needs you' { return @{ Colour = $c.Bad; Glyph = ''; Word = 'Needs you' } }
        'ready'     { return @{ Colour = $c.Sub; Glyph = 'E724'; Word = 'Ready' } }
        'held'      { return @{ Colour = $c.Sub; Glyph = 'E769'; Word = 'Held' } }
        'to do again' { return @{ Colour = $c.Sub; Glyph = 'E72C'; Word = 'To do again' } }
        'not used'  { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not used' } }
        default     { return @{ Colour = $c.Faint; Glyph = ''; Word = 'Not done yet' } }
    }
}
function Get-ClipStateChipXaml([hashtable]$c, [string]$text, [string]$kind = 'plain', [string]$margin = '0,0,6,0') {
    $bg = $c.Track; $fg = $c.Sub; $bd = $c.SecBorder
    switch ($kind) {
        'done'      { $bg = (Get-ClipSelFill $c); $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = $c.On }
        'needs you' { $bg = Get-ClipTint $c.Bad; $fg = $c.Bad; $bd = $c.Bad }
        'the AI'    { $bg = (Get-ClipSelFill $c); $fg = $(if ($c.Light) { $c.Accent } else { $c.Focus }); $bd = (Get-ClipSelFill $c) }
        'you'       { $bg = $c.Text; $fg = $c.Bottom; $bd = $c.Text }
        'the rules' { $bg = $c.Sec; $fg = $c.Text; $bd = $c.SecBorder }
        'measured'  { $bg = 'Transparent'; $fg = $c.Sub; $bd = $c.SecBorder }
    }
    return "<Border xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' CornerRadius='9' Padding='8,1,8,2' Margin='$margin' VerticalAlignment='Center' Background='$bg' BorderBrush='$bd' BorderThickness='1'>" +
           "<TextBlock Text='$([Security.SecurityElement]::Escape($text))' FontSize='11' FontWeight='SemiBold' Foreground='$fg'/></Border>"
}
$iconFont = 'Segoe Fluent Icons, Segoe MDL2 Assets'
$NS = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
$StageIcon = @{ understand = 'E7B3'; story = 'E8FD'; cut = 'E8C6'; look = 'E790'; sound = 'E767'; check = 'E9D5'; post = 'E724' }
$WhoWord = @{ 'measured' = 'Measured'; 'the rules' = 'The rules'; 'the AI' = 'The AI chose'; 'you' = 'You' }
$stageList = @(Get-StageList)
. (Join-Path $PSScriptRoot 'Seat-Desk.ps1')      # the seats on this page: the rail's chips, the notes passed along, this run, a seat's desk
$lblFg = $(if ($c.Room) { $c.Sub } else { $c.Faint }); $lblFs = $(if ($c.Room) { $c.FsSmall } else { 12 })      # Control room: a section label is the one small size and the one grey, as on every other page
$linkColour = $(if ($light) { $c.Accent } else { $c.Focus })

# one step of the rail: the node, the line on to the next step, and three lines of words
$railXaml = ''; $k = 0
foreach ($s in $stageList) {
    $line = if ($k -lt $stageList.Count - 1) { "<Border x:Name=`"Line_$($s.id)`" Height=`"2`" CornerRadius=`"1`" VerticalAlignment=`"Top`" Margin=`"48,19,-8,0`" Background=`"$($c.Hair)`"/>" } else { '' }
    $railXaml += @"
            <RadioButton x:Name="Rail_$($s.id)" Grid.Column="$k" GroupName="rail" Tag="$($s.id)" Style="{StaticResource RailPick}" AutomationProperties.Name="$(Get-CrewSeatName (Get-CrewSeatOfStage $s.id)), $($s.title)" ToolTip="$([Security.SecurityElement]::Escape($s.does))">
              <Grid>$line
                <StackPanel>
                  <Border x:Name="Node_$($s.id)" Width="40" Height="40" HorizontalAlignment="Left"/>
                  <TextBlock Text="$(if ($c.Room) { $s.title } else { $s.title.ToUpper() })" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" Margin="0,12,0,0"/>
                  <TextBlock x:Name="RN_$($s.id)" Text="$(Get-CrewSeatName (Get-CrewSeatOfStage $s.id))" FontSize="16" FontWeight="SemiBold" Margin="0,2,0,0"/>
                  <WrapPanel x:Name="RW_$($s.id)" Margin="0,6,0,0"/>
                  <TextBlock x:Name="RH_$($s.id)" Text="" FontSize="13" TextWrapping="Wrap" Margin="0,4,0,0"/>
                  <TextBlock x:Name="RS_$($s.id)" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" Margin="0,2,0,0"/>
                </StackPanel>
              </Grid>
            </RadioButton>

"@
    $k++
}
# the five seats a clip can be sent back to, as picks on its history page
$sendHints = [ordered]@{ story = 'a different clip, the headline'; editor = 'start, end, what is out'; designer = 'headline, captions, cover'; sound = 'level it again'; gate = 'check it again' }
$sendPicks = (@($sendHints.Keys) | ForEach-Object { "                  <RadioButton x:Name=`"Send_$_`" GroupName=`"sendstage`" Tag=`"$_`" Style=`"{StaticResource Pick}`" Padding=`"12,8`" Margin=`"0,0,0,6`" AutomationProperties.Name=`"Send it back to $(Get-CrewThe $_)`"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width=`"104`"/><ColumnDefinition Width=`"*`"/></Grid.ColumnDefinitions><TextBlock Text=`"$(Get-CrewSeatName $_)`" FontSize=`"13`" FontWeight=`"SemiBold`"/><TextBlock Grid.Column=`"1`" Text=`"$($sendHints[$_])`" FontSize=`"12`" Foreground=`"$($c.Sub)`" TextWrapping=`"Wrap`" VerticalAlignment=`"Center`"/></Grid></RadioButton>" }) -join "`r`n"
$dotNames = [ordered]@{ story = 'Story'; cut = 'Cut'; look = 'Look'; sound = 'Sound'; check = 'Check'; post = 'Post' }
# one line per clip: the picture, its headline, where it is now, how its checks came out, and an arrow that opens it
$rowCols = "<Grid.ColumnDefinitions><ColumnDefinition Width='30'/><ColumnDefinition Width='*'/><ColumnDefinition Width='200'/><ColumnDefinition Width='$chkW'/><ColumnDefinition Width='14'/></Grid.ColumnDefinitions>"

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Stages" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" ShowInTaskbar="True"
        FontFamily="$($c.Font)" FontSize="14" Foreground="$($c.Text)" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>

  <Grid x:Name="Root" Margin="30">
    <Border CornerRadius="16">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="$($c.Top)" Offset="0"/><GradientStop Color="$($c.Bottom)" Offset="1"/></LinearGradientBrush></Border.Background>
    </Border>
    <StackPanel x:Name="Page" Margin="26,20,26,22" Width="$pageW">

      <!-- nothing to show yet -->
      <Border x:Name="EmptyView" Style="{StaticResource Group}" Height="360" Visibility="Collapsed"/>

      <!-- one recording -->
      <StackPanel x:Name="RecView">
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel>
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="Stages" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Center"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="Crumb" Text="" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/>
            </StackPanel>
            <TextBlock x:Name="RecTitle" Text="" Style="{StaticResource Title}" Margin="0,4,0,0"/>
            <TextBlock x:Name="RecSub" Text="" Style="{StaticResource Sub}" FontSize="13" Margin="0,4,0,0"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
            <StackPanel x:Name="RecPick" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,16,0">
              <Button x:Name="PrevRec" Style="{StaticResource Round}" AutomationProperties.Name="A newer recording" ToolTip="A newer recording"><TextBlock Text="&#xE76B;" FontFamily="$iconFont" FontSize="11" Margin="0,3,0,0"/></Button>
              <TextBlock x:Name="RecCount" Text="" Style="{StaticResource Sub}" VerticalAlignment="Center" Margin="8,0"/>
              <Button x:Name="NextRec" Style="{StaticResource Round}" AutomationProperties.Name="An older recording" ToolTip="An older recording"><TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="11" Margin="0,3,0,0"/></Button>
            </StackPanel>
            <Button x:Name="FolderButton" Tag="&#xE838;" Style="{StaticResource Pill}" Content="Open its folder" Margin="0,0,8,0" ToolTip="The folder this recording's clips are kept in."/>
            <Button x:Name="NextButton" Tag="&#xE768;" Style="{StaticResource Blue}" Content="Watch in the Library"/>
          </StackPanel>
        </Grid>

        <!-- the rail -->
        <Border Style="{StaticResource Group}" Padding="16,16,16,12">
          <StackPanel>
            <Grid Margin="8,0,8,8">
              <Grid.ColumnDefinitions><ColumnDefinition Width="2*"/><ColumnDefinition Width="5*"/></Grid.ColumnDefinitions>
              <Grid Margin="0,0,16,0"><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="THE WHOLE RECORDING" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg"/><Border Grid.Column="1" Style="{StaticResource Hair}" Margin="12,1,0,0" VerticalAlignment="Center"/></Grid>
              <Grid Grid.Column="1" Margin="8,0,0,0"><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="EACH CLIP, ON ITS OWN" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg"/><Border Grid.Column="1" Style="{StaticResource Hair}" Margin="12,1,0,0" VerticalAlignment="Center"/></Grid>
            </Grid>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
$railXaml
            </Grid>
          </StackPanel>
        </Border>

        <!-- the clips, and what needs you -->
        <Grid Margin="0,16,0,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="344"/></Grid.ColumnDefinitions>
          <StackPanel>
          <Border Style="{StaticResource Group}" Padding="0,12,0,4" VerticalAlignment="Top">
            <StackPanel>
              <Grid Margin="16,0,16,10">
                $($rowCols -replace "'", '"')
                <TextBlock x:Name="ClipsHead" Grid.ColumnSpan="2" Text="Clips" FontSize="$lblFs" FontWeight="SemiBold" Foreground="$($c.Sub)"/>
                <TextBlock Grid.Column="2" Text="Where it is now" FontSize="12" Foreground="$($c.Sub)"/>
                <TextBlock Grid.Column="3" Text="Checks" FontSize="12" Foreground="$($c.Sub)"/>
              </Grid>
              <ListBox x:Name="ClipList" Background="Transparent" BorderThickness="0" Padding="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Disabled" ItemContainerStyle="{StaticResource StageRow}"/>
              <Border x:Name="ClipsEmpty" Height="200" Visibility="Collapsed"/>
            </StackPanel>
          </Border>
          </StackPanel>
          <StackPanel Grid.Column="2">
            <Border Style="{StaticResource Group}" Padding="16,12,16,16">
              <StackPanel>
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="Needs you" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  <Border x:Name="NeedsBadge" HorizontalAlignment="Right" VerticalAlignment="Center" MinWidth="24" Height="24" CornerRadius="12" Padding="7,0" BorderThickness="1" BorderBrush="$($c.Bad)" Background="$(Get-ClipTint $c.Bad)">
                    <TextBlock x:Name="NeedsN" Text="0" FontSize="12" FontWeight="SemiBold" Foreground="$($c.Bad)" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
                </Grid>
                <StackPanel x:Name="NeedsList"/>
              </StackPanel>
            </Border>
          </StackPanel>
        </Grid>

        <!-- the stage picked on the rail, as its seat's desk: the work, then ONE fold for how it works (W-0558) -->
        <Border x:Name="Detail" Style="{StaticResource Group}" Padding="20,16,20,20" Margin="0,16,0,0">
          <StackPanel>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Border Width="40" Height="40" CornerRadius="12" Background="$((Get-ClipSelFill $c))" Margin="0,0,12,0"><TextBlock x:Name="DetailIcon" Text="" FontFamily="$iconFont" FontSize="18" Foreground="$linkColour" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal"><TextBlock x:Name="DetailTitle" Text="" FontSize="20" FontFamily="$($c.FontDisplay)" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,12,0"/><Border x:Name="DetailChip" VerticalAlignment="Center"/></StackPanel>
                <TextBlock x:Name="DetailScope" Text="" Style="{StaticResource Sub}" FontSize="13" Margin="0,2,0,0"/>
              </StackPanel>
              <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="16,0,0,0">
                <TextBlock Text="Who works on it" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Center" Margin="0,0,12,0"/>
                <Border x:Name="DeskWhoBox" CornerRadius="12" Background="$($c.Track)" Padding="3">
                  <StackPanel Orientation="Horizontal">
                    <RadioButton x:Name="DeskWho_ai" GroupName="deskwho" Tag="ai" Content="The AI" Style="{StaticResource Seg}" Padding="14,6" ToolTip="The AI does this job, where the app has a call for it. Where it has none yet, the desk says so."/>
                    <RadioButton x:Name="DeskWho_rules" GroupName="deskwho" Tag="rules" Content="The rules" Style="{StaticResource Seg}" Padding="14,6" ToolTip="The plain rules do this job. Nothing is sent anywhere."/>
                    <RadioButton x:Name="DeskWho_you" GroupName="deskwho" Tag="you" Content="You" Style="{StaticResource Seg}" Padding="14,6" ToolTip="This job is yours: a run stops here and waits for you at this desk."/>
                  </StackPanel>
                </Border>
                <Border x:Name="DeskLock" VerticalAlignment="Center"/>
              </StackPanel>
            </Grid>
            <Border CornerRadius="10" Padding="12,8" Margin="0,12,0,0" Background="$($c.Track)"><TextBlock x:Name="DeskSays" Text="" FontSize="13" TextWrapping="Wrap" LineHeight="19"/></Border>
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0,16,0,0">
                  <StackPanel>
                    <Grid Margin="0,0,0,2"><TextBlock Text="What it wrote" FontSize="17" FontWeight="SemiBold"/><TextBlock x:Name="DeskWroteNote" Text="" Style="{StaticResource Sub}" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
                    <TextBlock x:Name="DetailDid" Text="" Style="{StaticResource Sub}" FontSize="13" LineHeight="19" Margin="0,0,0,10"/>
                    <Border x:Name="DeskPickBox" CornerRadius="12" Background="$($c.Group)" Padding="3" Margin="0,0,0,12" HorizontalAlignment="Left"><WrapPanel x:Name="DeskPick"/></Border>
                    <StackPanel x:Name="StageBody"/>
                  </StackPanel>
                </Border>
            <Button x:Name="HowToggle" Style="{StaticResource Link}" Content="Show how it works" HorizontalAlignment="Left" Margin="0,14,0,0" ToolTip="Opens the plan this job works from, its own rules, what it was given, its note to the next job, and what this run sent."/>
            <StackPanel x:Name="HowBody" Visibility="Collapsed" Margin="0,12,0,0">
            <Grid Margin="0,16,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="288"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="272"/></Grid.ColumnDefinitions>
              <StackPanel>
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0">
                  <StackPanel>
                    <Grid><TextBlock Text="The plan" FontSize="17" FontWeight="SemiBold"/><Border x:Name="BriefChip" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
                    <TextBlock x:Name="BriefUse" Text="" Style="{StaticResource Sub}" LineHeight="17" Margin="0,4,0,10"/>
                    <TextBox x:Name="BriefText" Style="{StaticResource Txt}" FontSize="12" IsReadOnly="True" AcceptsReturn="True" Height="232" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="The plan this job works from"/>
                    <Button x:Name="BriefChange" Tag="&#xE70F;" Style="{StaticResource PillS}" Content="Change the plan" HorizontalAlignment="Left" Margin="0,10,0,0" ToolTip="Opens Who does what in Settings, where the plan is changed and the app's own can be put back."/>
                  </StackPanel>
                </Border>
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0,12,0,0">
                  <StackPanel>
                    <TextBlock Text="This job's own rules" FontSize="13" FontWeight="SemiBold"/>
                    <TextBlock Text="Yours. For this job and no other." Style="{StaticResource Sub}" Margin="0,2,0,8"/>
                    <StackPanel x:Name="SeatRules"/>
                    <StackPanel x:Name="RulePanel">
                      <TextBox x:Name="RuleNew" Style="{StaticResource Txt}" FontSize="13" MaxLength="300" Margin="0,2,0,0" AutomationProperties.Name="A new rule for this job" ToolTip="One rule, in plain words. It is kept for this job alone."/>
                      <Button x:Name="RuleAdd" Style="{StaticResource Link}" Content="Add it as a rule for this job" Margin="0,6,0,0"/>
                    </StackPanel>
                    <Border Style="{StaticResource Hair}" Margin="0,12,0,10"/>
                    <TextBlock Text="Holds whatever the plan says" FontSize="13" FontWeight="SemiBold" Foreground="$($c.Sub)"/>
                    <StackPanel x:Name="SeatHolds"/>
                  </StackPanel>
                </Border>
              </StackPanel>
              <StackPanel Grid.Column="2">
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0">
                  <StackPanel>
                    <Grid Margin="0,0,0,4"><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="What it was given" FontSize="17" FontWeight="SemiBold" Margin="0,0,12,0"/><Border x:Name="DeskSent" Grid.Column="1" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
                    <StackPanel x:Name="DeskGiven"/>
                    <TextBlock x:Name="DetailKnows" Text="" Style="{StaticResource Sub}" LineHeight="17" Margin="0,10,0,0"/>
                  </StackPanel>
                </Border>
              </StackPanel>
              <StackPanel Grid.Column="4">
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0">
                  <StackPanel>
                    <TextBlock x:Name="NoteTitle" Text="" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap"/>
                    <TextBlock x:Name="NoteFor" Text="" Style="{StaticResource Sub}" Margin="0,2,0,0"/>
                    <StackPanel x:Name="DeskNote"/>
                    <StackPanel x:Name="KeepPanel">
                      <Border Style="{StaticResource Hair}" Margin="0,14,0,10"/>
                      <TextBlock x:Name="KeepHead" Text="" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" TextWrapping="Wrap" Margin="0,0,0,6"/>
                      <TextBox x:Name="KeepBox" Style="{StaticResource Txt}" FontSize="13" AcceptsReturn="True" Height="58" MaxLength="300" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="What the next job must keep" ToolTip="The one thing the next job must not undo. Written down as yours."/>
                      <CheckBox x:Name="KeepRule" Style="{StaticResource Sw}" FontSize="12" Margin="0,8,0,0" Content="Also make it a rule for this job"/>
                      <Button x:Name="KeepSave" Style="{StaticResource Link}" Content="Save your note" Margin="0,8,0,0"/>
                    </StackPanel>
                  </StackPanel>
                </Border>
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14" Margin="0,12,0,0">
                  <StackPanel>
                    <TextBlock Text="This job" FontSize="13" FontWeight="SemiBold"/>
                    <TextBlock x:Name="DetailDoes" Text="" Style="{StaticResource Sub}" LineHeight="17" Margin="0,4,0,0"/>
                    <TextBlock Text="IT REFUSES TO PASS ON" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" Margin="0,12,0,0"/>
                    <TextBlock x:Name="DetailRefuses" Text="" FontSize="12" TextWrapping="Wrap" LineHeight="17" Margin="0,4,0,0"/>
                    <TextBlock Text="NOT HERE YET" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" Margin="0,12,0,0"/>
                    <TextBlock x:Name="DetailNotYet" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,4,0,0"/>
                  </StackPanel>
                </Border>
              </StackPanel>
              </Grid>
              <Grid Margin="0,16,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Border CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14">
                  <StackPanel>
                    <TextBlock Text="Notes passed along" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,4"/>
                    <StackPanel x:Name="NotesList"/>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" CornerRadius="12" Background="$($c.Track)" BorderBrush="$($c.Hair)" BorderThickness="1" Padding="14,12,14,14">
                  <StackPanel>
                    <TextBlock Text="This run" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,2"/>
                    <StackPanel x:Name="RunFacts"/>
                  </StackPanel>
                </Border>
              </Grid>
            </StackPanel>
          </StackPanel>
        </Border>
      </StackPanel>

      <!-- one clip: how it was made -->
      <StackPanel x:Name="ClipView" Visibility="Collapsed">
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel Margin="0,0,16,0">
            <StackPanel Orientation="Horizontal">
              <Button x:Name="CrumbBack" Style="{StaticResource Link}" Content="Stages" FontWeight="Normal" VerticalAlignment="Center" ToolTip="Back to the recording's stages"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="ClipCrumbRec" Text="" FontSize="12" Foreground="$($c.Sub)" VerticalAlignment="Center"/>
              <TextBlock Text="&#xE76C;" FontFamily="$iconFont" FontSize="8" Foreground="$($c.Faint)" VerticalAlignment="Center" Margin="8,1,8,0"/>
              <TextBlock x:Name="ClipCrumb" Text="" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center" MaxWidth="420" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
            <TextBlock x:Name="ClipTitle" Text="" Style="{StaticResource Title}" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
            <Button x:Name="BackButton" Tag="&#xE72B;" Style="{StaticResource Pill}" Content="All clips" Margin="0,0,8,0"/>
            <Button x:Name="ClipFolderButton" Tag="&#xE838;" Style="{StaticResource Pill}" Content="Open its folder" Margin="0,0,8,0"/>
            <Button x:Name="ClipNextButton" Tag="&#xE768;" Style="{StaticResource Blue}" Content="Watch it in the Library"/>
          </StackPanel>
        </Grid>
        <Grid Margin="4,0,0,16">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel x:Name="MiniRail" Orientation="Horizontal"/>
          <TextBlock x:Name="ClipWhere" Grid.Column="1" Text="" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
        </Grid>
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="244"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="316"/></Grid.ColumnDefinitions>
          <Border Style="{StaticResource Group}" Padding="12" VerticalAlignment="Top">
            <StackPanel>
              <Border x:Name="ClipThumb" HorizontalAlignment="Center"/>
              <WrapPanel x:Name="VersionChips" Margin="0,12,0,0"/>
              <TextBlock x:Name="VersionNote" Text="" Style="{StaticResource Sub}" Margin="0,4,0,0" LineHeight="17"/>
              <Border Style="{StaticResource Hair}" Margin="0,12,0,12"/>
              <TextBlock Text="Rounds" FontSize="$lblFs" FontWeight="SemiBold" Foreground="$($c.Sub)" Margin="0,0,0,8"/>
              <StackPanel x:Name="RoundsBox"/>
              <Border Style="{StaticResource Hair}" Margin="0,12,0,12"/>
              <TextBlock Text="Who decided what" FontSize="$lblFs" FontWeight="SemiBold" Foreground="$($c.Sub)" Margin="0,0,0,8"/>
              <StackPanel x:Name="WhoLegend"/>
            </StackPanel>
          </Border>
          <Border Grid.Column="2" Style="{StaticResource Group}" Padding="20,16,20,8" VerticalAlignment="Top">
            <StackPanel>
              <Grid Margin="0,0,0,16"><TextBlock Text="How this clip was made" FontSize="17" FontWeight="SemiBold"/><TextBlock Text="oldest first" Style="{StaticResource Sub}" HorizontalAlignment="Right" VerticalAlignment="Center"/></Grid>
              <StackPanel x:Name="Timeline"/>
            </StackPanel>
          </Border>
          <StackPanel Grid.Column="4">
            <Border Style="{StaticResource Group}" Padding="16,12,16,8">
              <StackPanel>
                <TextBlock Text="Where it is now" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,8"/>
                <StackPanel x:Name="NowList"/>
              </StackPanel>
            </Border>
            <Border x:Name="SendCard" Style="{StaticResource Group}" Padding="16,12,16,14" Margin="0,16,0,0">
              <StackPanel>
                <TextBlock Text="Send it back yourself" FontSize="17" FontWeight="SemiBold"/>
                <TextBlock x:Name="SendHint" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,4,0,0"/>
                <TextBlock Text="WHO DOES ITS PART AGAIN" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" Margin="0,12,0,6"/>
                <StackPanel>
$sendPicks
                </StackPanel>
                <TextBlock x:Name="SendWhat" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="0,2,0,0"/>
                <TextBlock x:Name="SendNoteHead" Text="YOUR NOTE" FontSize="11" FontWeight="SemiBold" Foreground="$lblFg" Margin="0,12,0,6"/>
                <TextBox x:Name="SendNote" Style="{StaticResource Txt}" FontSize="13" AcceptsReturn="True" Height="72" VerticalScrollBarVisibility="Auto" MaxLength="600" AutomationProperties.Name="Your note" ToolTip="Say what you want, in your own words. It is kept with the clip whatever happens."/>
                <CheckBox x:Name="SendRule" Style="{StaticResource Sw}" FontSize="13" Margin="0,10,0,0" Content="Make this a rule for the Editor" ToolTip="Your note is also kept as a standing rule for that job, and for no other."/>
                <TextBlock x:Name="SendRuleNote" Text="" FontSize="12" Foreground="$($c.Sub)" TextWrapping="Wrap" LineHeight="17" Margin="44,2,0,0"/>
                <StackPanel Margin="0,12,0,0">
                  <Button x:Name="SendButton" Tag="&#xE72B;" Style="{StaticResource Pill}" Content="Send it back" HorizontalAlignment="Stretch" ToolTip="Sets the version there is now aside (it is never deleted), then that job is done again and the jobs after it run again. The AI is not called."/>
                  <Button x:Name="PassButton" Style="{StaticResource Link}" Content="Pass it anyway: your call, written down as yours" HorizontalAlignment="Left" Margin="0,10,0,0" Visibility="Collapsed" ToolTip="Your call, and yours alone: lets this clip go on to Post though the check stopped it. It is written in the clip's history as yours."/>
                </StackPanel>
                <TextBlock x:Name="SendStatus" Text="" FontSize="12" TextWrapping="Wrap" LineHeight="17" Margin="0,10,0,0" Visibility="Collapsed"/>
              </StackPanel>
            </Border>
          </StackPanel>
        </Grid>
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
function Fmt([double]$sec) { if ($sec -lt 0 -or [double]::IsNaN($sec)) { $sec = 0 }; return [TimeSpan]::FromSeconds($sec).ToString('m\:ss') }
function Get-TimeWord([string]$at, [switch]$Day) {
    if (-not $at) { return '' }
    try { $d = [DateTime]::Parse($at, $inv); return $(if ($Day) { $d.ToString('ddd d MMM, ', $inv) } else { '' }) + $d.ToString('h:mm tt', $inv).ToLower() } catch { return '' }
}
# Post waits for your yes: that is "ready" (green), not a fault. Everything else is drawn as the record says.
function Get-DrawState([string]$id, [string]$state) { if ($id -eq 'post' -and $state -eq 'needs you') { return 'ready' }; return $state }
function Go-Page([string]$name) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-nav.txt'), $name) } catch { Add-SilentError $_ } }
function Set-Empty([string]$name, [string]$code = '', [string]$line = '', [string]$sub = '') {
    $box = N $name
    if (-not $line) { $box.Child = $null; $box.Visibility = 'Collapsed'; return }
    try { $box.Child = New-Xaml (Get-ClipEmptyXaml $c $code $(if ($line.StartsWith('{')) { '{}' + $line } else { $line }) $(if ($sub.StartsWith('{')) { '{}' + $sub } else { $sub })) } catch { Add-SilentError $_ }
    $box.Visibility = 'Visible'
}
function Get-Thumb($file) {
    if (-not $file) { return $null }
    $t = Join-Path (Join-Path $tmp 'made-thumbs') ("{0}-{1}-540.jpg" -f $file.BaseName, $file.LastWriteTime.Ticks)
    if (-not (Test-Path -LiteralPath $t) -and $ffmpeg) { try { [void](Invoke-ClipFfmpeg $ffmpeg @('-hide_banner', '-loglevel', 'error', '-y', '-ss', '1', '-i', $file.FullName, '-frames:v', '1', '-update', '1', '-vf', 'scale=-2:540', '-q:v', '4', $t) 'Normal') } catch { Add-SilentError $_ } }
    if (Test-Path -LiteralPath $t) { return $t }; return $null
}
function Get-ThumbXaml($file, [int]$w, [int]$h, [int]$r = 6) {
    $t = Get-Thumb $file
    $img = if ($t) { "<Image Source='$(Esc $t)' Width='$w' Height='$h' Stretch='UniformToFill' RenderOptions.BitmapScalingMode='HighQuality'><Image.Clip><RectangleGeometry Rect='0,0,$w,$h' RadiusX='$r' RadiusY='$r'/></Image.Clip></Image>" } else { '' }
    return (Get-ClipThumbXaml $c $w $h $img $r)
}
function Get-ClipName($clip) { if ($clip.Title) { return $clip.Title }; if ($c.Room) { $sn = Get-ClipShownName $clip.Meta ([string]$clip.Clip) -WithTime; if ($sn) { return $sn } }; return "Clip $($clip.Rank) (no headline yet)" }
$script:sep = $(if ($c.Room) { ', ' } else { "  $([char]0xB7)  " })      # Control room: a comma between the parts of a line, not a middle dot (the AI-tells audit, ruling 6)
function Get-ClipSubLine($clip) {
    $bits = @(); if ($clip.Length -gt 0) { $bits += (Fmt $clip.Length) }
    if ($clip.Song -and [string]$clip.Song.title) { $bits += [string]$clip.Song.title; if ([string]$clip.Song.artist) { $bits += [string]$clip.Song.artist } } elseif ($clip.At) { $bits += "at $($clip.At) of the recording" }
    return ($bits -join $script:sep)
}
# Where a clip is now, in a few words and a colour: the first stage that is not done.
function Get-ClipWhere($clip) {
    $id = [string]$clip.Stage; $stg = $clip.Stages.$id; $state = [string]$stg.state; $title = Get-StageTitle $id
    if ($id -eq 'post' -and $state -eq 'done') { return @{ Head = 'Saved to post'; Colour = $c.Sub; Sub = 'It is on the Post page.' } }
    if ($id -eq 'post' -and $state -eq 'needs you') { return @{ Head = 'Ready to watch'; Colour = $c.Sub; Sub = ([string]$clip.Stages.check.line) } }
    if ($state -eq 'needs you') { return @{ Head = $(if ($id -eq 'check') { 'Stopped at Check' } else { "Needs you at $title" }); Colour = $c.Bad; Sub = ([string]$stg.line) } }
    if ($state -eq 'to do again') { return @{ Head = "Sent back to $title"; Colour = $c.Sub; Sub = ([string]$stg.line) } }
    if ($state -eq 'held') { return @{ Head = "Held at $title"; Colour = $c.Sub; Sub = ([string]$stg.line) } }
    return @{ Head = "Waiting for $title"; Colour = $c.Text; Sub = ([string]$stg.line) }
}
function Get-WhoChip([string]$who) { return (Get-ClipStateChipXaml $c $(if ($WhoWord.ContainsKey($who)) { $WhoWord[$who] } else { $who }) $who) }
# A label on the left and words on the right: the rows of a moment, a song, a fact.
function Get-PairXaml([string]$label, [string]$text, [string]$colour = '', [int]$labelWidth = 128) {
    return "<Grid Margin='0,3,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='$labelWidth'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
           "<TextBlock Text='$(Esc $label)' FontSize='12' Foreground='$($c.Faint)' Margin='0,1,0,0'/><TextBlock Grid.Column='1' Text='$(Esc $text)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Sub })' TextWrapping='Wrap' LineHeight='18'/></Grid>"
}
function Get-SectionHeadXaml([string]$text, [string]$margin = '0,0,0,8') { if ($c.Room) { $text = $text -replace '\((\d+)\)', '[$1]' }; return "<TextBlock $NS Text='$(Esc $text)' FontSize='11' FontWeight='SemiBold' Foreground='$lblFg' Margin='$margin'/>" }
function Get-QuietXaml([string]$text, [string]$colour = '') { return "<TextBlock $NS Text='$(Esc $text)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Sub })' TextWrapping='Wrap' LineHeight='19'/>" }
# What a history line says, without the version's name in front when a chip already names the version.
function Get-LineWhat($h) {
    $what = [string]$h.what
    if ([string]$h.layout) { $lab = (Get-StageLayoutLabel ([string]$h.layout)) + ': '; if ($what.StartsWith($lab)) { $what = $what.Substring($lab.Length); if ($what) { $what = $what.Substring(0, 1).ToUpper() + $what.Substring(1) } } }
    return $what
}

$script:recs = @(); $script:recIndex = 0; $script:data = $null; $script:stage = ''; $script:sig = ''; $script:clip = $null; $script:quiet = $false
$script:nextDo = $null; $script:clipNextDo = $null; $script:wantClip = $null; $script:resting = $null; $script:restSaid = ''

# The recordings that have clips or moments on record, newest first.
function Get-StageRecordings {
    $root = Get-HighlightsRoot
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    return @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Posted' -and ((Test-Path -LiteralPath (Join-Path $_.FullName 'clips.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'moments.json')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'story.json'))) } | Sort-Object Name -Descending | ForEach-Object { $_.FullName })
}
function Get-DirSig([string]$dir) {
    $bits = @()
    foreach ($n in 'clips.json', 'moments.json', 'understanding.json', 'story.json') { $p = Join-Path $dir $n; if ([IO.File]::Exists($p)) { $bits += "$n=$([IO.File]::GetLastWriteTimeUtc($p).Ticks)" } }
    $f = Join-Path $dir 'Formatted'; if ([IO.Directory]::Exists($f)) { $bits += (@(Get-ChildItem -LiteralPath $f -File -Filter '*.mp4' -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name)=$($_.LastWriteTimeUtc.Ticks)" }) -join ',') }
    return ($bits -join ';')
}

# ---------- the recording ----------
function Show-Rail {
    $d = $script:data; $prevDone = $false
    foreach ($s in $stageList) {
        $r = $d.Rail.($s.id); $draw = Get-DrawState $s.id ([string]$r.state)
        (N "Node_$($s.id)").Child = New-Xaml (Get-ClipRailNodeXaml $c $draw ([string]$s.number))
        (N "RH_$($s.id)").Text = [string]$r.head; (N "RS_$($s.id)").Text = [string]$r.sub
        $look = Get-ClipStateLook $c $draw
        (N "RH_$($s.id)").Foreground = Get-Brush $(if ($draw -in 'needs you', 'ready', 'held') { $look.Colour } elseif ($draw -eq 'done') { $c.Text } else { $c.Sub })
        $ln = N "Line_$($s.id)"; if ($ln) { $ln.Background = Get-Brush $(if ($draw -eq 'done') { $c.On } else { $c.Hair }); $ln.Opacity = $(if ($draw -eq 'done') { 0.7 } else { 1.0 }) }
        (N "Rail_$($s.id)").ToolTip = "$(Get-CrewSeatName (Get-CrewSeatOfStage $s.id)): $($s.does) $(if ($s.id -eq $script:stage) { 'Its desk is shown below.' } else { 'Press to see its desk below.' })"
    }
    Show-SeatRail
}
# What a clip's checks came to, in one phrase: the passes over all the checks of its finished versions.
function Get-ClipChecksLine($clip) {
    $s = Get-ClipChecksSummary $clip
    if (-not $s.Total) { return @{ Text = 'Not checked yet'; Colour = $c.Sub; Pass = 0; Total = 0 } }
    return @{ Text = "$($s.Pass) of $($s.Total) checks passed"; Colour = $c.Sub; Pass = $s.Pass; Total = $s.Total }
}
# What opens under a clip's line: who has each stage and what it said, and how each finished version was checked.
function Get-ClipDetail($clip, $w) {
    $rows = ''
    foreach ($id in $dotNames.Keys) {
        $st = $clip.Stages.$id
        $rows += "<Grid Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='28'/><ColumnDefinition Width='104'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
                 "<Border VerticalAlignment='Top'>$((Get-ClipStageDotXaml $c (Get-DrawState $id ([string]$st.state)) 18) -replace " xmlns='[^']+'", '')</Border>" +
                 "<TextBlock Grid.Column='1' Text='$(Esc (Get-CrewSeatName (Get-CrewSeatOfStage $id)))' FontSize='12' FontWeight='SemiBold' VerticalAlignment='Top' Margin='0,1,0,0'/>" +
                 "<TextBlock Grid.Column='2' Text='$(Esc ([string]$st.line))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='16' Margin='0,1,0,0'/></Grid>"
    }
    $vers = ''
    foreach ($lay in @($clip.Made + @(Get-StageLayouts $clip.Meta) | Select-Object -Unique)) {
        $ck = $clip.Meta."check_$lay"; if (-not $ck) { continue }
        $all = @(Get-StageList2 $ck.checks); $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $bad = @($all | Where-Object { [string]$_.result -ne 'pass' })
        $said = ": $pass of $($all.Count) checks passed"; if ($bad.Count) { $said += '. Not passed: ' + ((@($bad | ForEach-Object { [string]$_.name }) -join ', ')) }
        $vers += "<TextBlock Margin='0,8,0,0' FontSize='12' TextWrapping='Wrap' LineHeight='16'><Run FontWeight='SemiBold' Text='$(Esc (Get-StageLayoutLabel $lay))'/><Run Foreground='$($c.Sub)' Text='$(Esc $said)'/></TextBlock>"
    }
    $x = "<Border $NS Margin='30,10,14,2' Visibility='Collapsed'><StackPanel><TextBlock Text='$(Esc ([string]$w.Sub))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='16'/>$rows$vers<WrapPanel Margin='0,8,0,0'/></StackPanel></Border>"
    $o = New-Xaml $x; $acts = $o.Child.Children[$o.Child.Children.Count - 1]
    $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Content = 'Open this clip'; $b.Margin = New-Object Windows.Thickness 0, 0, 16, 0; $b.DataContext = $clip; $b.ToolTip = 'See how it was made, and send it back with a note or pass it anyway.'
    $b.Add_Click({ param($src, $e) Show-Clip $src.DataContext }); [void]$acts.Children.Add($b)
    if ((Get-ClipChecksLine $clip).Total) {
        $b2 = New-Object Windows.Controls.Button; $b2.Style = $win.FindResource('Link'); $b2.Content = 'See every check'; $b2.DataContext = $clip; $b2.ToolTip = 'Opens this clip''s checks, with what each one measured.'
        $b2.Add_Click({ param($src, $e) $cl = $src.DataContext; $script:checkOpenKey = [string]$cl.Clip; Show-Stage 'check'; try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }); [void]$acts.Children.Add($b2)
    }
    return $o
}
function New-ClipRow($clip) {
    $w = Get-ClipWhere $clip; $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($clip.Now) { $w = @{ Head = [string]$clip.Now.Head; Colour = (Get-NowColour ([string]$clip.Now.Kind)); Sub = [string]$clip.Now.Sub } }      # who has it now, as a job (Seats.ps1)
    $ck = Get-ClipChecksLine $clip
    $x = "<StackPanel $NS><Grid>$rowCols" +
         "<Border HorizontalAlignment='Left' VerticalAlignment='Center'>$(Get-ThumbXaml $file 18 32 4)</Border>" +
         "<TextBlock Grid.Column='1' Text='$(Esc (Get-ClipName $clip))' FontSize='14' FontWeight='SemiBold' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
         "<TextBlock Grid.Column='2' Text='$(Esc $w.Head)' FontSize='13' FontWeight='SemiBold' Foreground='$($w.Colour)' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,10,0'/>" +
         "<TextBlock Grid.Column='3' Text='$(Esc $ck.Text)' FontSize='12' Foreground='$($ck.Colour)' VerticalAlignment='Center' TextTrimming='CharacterEllipsis'/>" +
         "<TextBlock Grid.Column='4' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid></StackPanel>"
    $content = New-Xaml $x; [void]$content.Children.Add((Get-ClipDetail $clip $w))
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = $content; $li.Tag = $clip
    $li.ToolTip = "$(Get-ClipSubLine $clip). Press to open or close it."
    [Windows.Automation.AutomationProperties]::SetName($li, "$(Get-ClipName $clip): $($w.Head), $($ck.Text)")
    return $li
}
# one open at a time: the clip whose line is open shows what is under it
$script:rowOpen = ''
function Set-RowOpen([string]$key) {
    $script:rowOpen = $key
    foreach ($it in @((N 'ClipList').Items)) {
        if ($it.Tag -is [string] -or -not $it.Tag) { continue }
        $on = ($key -and [string]$it.Tag.Clip -eq $key); $sp = $it.Content
        $sp.Children[1].Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }); $g = $(if ($on) { 0xE70D } else { 0xE76C }); $sp.Children[0].Children[4].Text = [string][char]$g
    }
}
function Get-HeldTitle($h) {
    $kind = switch ([string]$h.kind) { 'during' { 'while the song plays' } 'after' { 'after the song' } 'pause' { 'where the song was stopped' } 'talk' { 'talk on its own' } default { [string]$h.kind } }
    return "A possible clip at $([string]$h.clock)$(if ($kind) { ", $kind" })"
}
function New-HeldRow($h) {
    $keptYou = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
    $what = $(if ($keptYou) { 'Kept by you: to be cut' } else { "Held back by $(if ((Get-StageWho ([string]$h.decidedBy) -Choice) -eq 'you') { 'you' } else { 'the Story writer' })" })
    $x = "<Grid $NS>$rowCols" +
         "<Border Width='22' Height='22' CornerRadius='6' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(Get-ClipTint $c.Sub)'><TextBlock Text='&#xE769;' FontFamily='$iconFont' FontSize='11' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<TextBlock Grid.Column='1' Text='$(Esc (Get-HeldTitle $h))' FontSize='14' FontWeight='SemiBold' Foreground='$($c.Sub)' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
         "<TextBlock Grid.Column='2' Grid.ColumnSpan='2' Text='$(Esc $what)' FontSize='13' FontWeight='SemiBold' Foreground='$(if ($keptYou) { $c.Sub } else { $c.Sub })' VerticalAlignment='Center' TextTrimming='CharacterEllipsis'/>" +
         "<TextBlock Grid.Column='4' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = New-Xaml $x; $li.Tag = 'held'
    $li.ToolTip = "$([string]$h.why) Not made into a clip, nominated by $([string]$h.nominatedBy). Press to see the Story writer's desk."
    [Windows.Automation.AutomationProperties]::SetName($li, (Get-HeldTitle $h))
    return $li
}
function Get-WaitTitle($w) { if ($w.Title) { return $w.Title }; if ($w.Song -and [string]$w.Song.title) { return "The reaction to `"$([string]$w.Song.title)`", at $($w.Clock)" }; return "A clip at $($w.Clock)" }
# one moment of a run that is waiting after Story: picked, not cut yet
function New-WaitRow($w) {
    $col = if ($w.HeldByYou) { $c.Sub } else { $c.Bad }
    $x = "<Grid $NS>$rowCols" +
         "<Border Width='22' Height='22' CornerRadius='6' HorizontalAlignment='Left' VerticalAlignment='Center' Background='$(Get-ClipTint $col)'><TextBlock Text='$(if ($w.HeldByYou) { '&#xE769;' } else { '&#xE8FD;' })' FontFamily='$iconFont' FontSize='11' Foreground='$col' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
         "<TextBlock Grid.Column='1' Text='$(Esc (Get-WaitTitle $w))' FontSize='14' FontWeight='SemiBold' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
         "<TextBlock Grid.Column='2' Grid.ColumnSpan='2' Text='$(if ($w.HeldByYou) { 'Held back by you' } else { 'Waiting for you, at the Story writer' })' FontSize='13' FontWeight='SemiBold' Foreground='$col' VerticalAlignment='Center' TextTrimming='CharacterEllipsis'/>" +
         "<TextBlock Grid.Column='4' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
    $li = New-Object Windows.Controls.ListBoxItem; $li.Content = New-Xaml $x; $li.Tag = 'held'
    $li.ToolTip = "$(Fmt $w.Length), picked and not cut yet. $(if ($w.HeldByYou) { 'It will not be cut.' } else { 'It is cut when you say so.' }) Press to see the Story writer's desk."
    [Windows.Automation.AutomationProperties]::SetName($li, (Get-WaitTitle $w))
    return $li
}
function Show-Clips {
    $d = $script:data; $list = N 'ClipList'
    $script:quiet = $true; $list.Items.Clear()
    foreach ($w in $d.Waiting) { [void]$list.Items.Add((New-WaitRow $w)) }
    foreach ($cl in $d.Clips) { [void]$list.Items.Add((New-ClipRow $cl)) }
    foreach ($h in $d.Held) { [void]$list.Items.Add((New-HeldRow $h)) }
    if (-not $script:rowOpen -and $env:CLIP_PREVIEW_ROWOPEN -and ($Preview -or $Embedded)) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_ROWOPEN, [ref]$n) -and $n -ge 1 -and $n -le $d.Clips.Count) { $script:rowOpen = [string]$d.Clips[$n - 1].Clip } }
    Set-RowOpen $script:rowOpen
    $script:quiet = $false
    (N 'ClipsHead').Text = "$(if ($d.IsWaiting) { "$($d.Waiting.Count) to cut, " })$(if ($d.IsWaiting) { Get-StagePlural $d.Clips.Count 'earlier clip' } else { Get-StagePlural $d.Clips.Count 'clip' })$(if ($d.Held.Count) { ", $($d.Held.Count) held back" })"
    if ($list.Items.Count) { Set-Empty 'ClipsEmpty' } else { Set-Empty 'ClipsEmpty' 'E8C6' 'No clips from this recording yet.' 'Nothing was kept at Story. The reasons are under Story, below.' }
}
# CALM (W-0558): each thing that needs you is ONE short line. The line is the failed check's own name in a few plain words (Stages.ps1,
# Get-ClipStoppedShort); pressing the line opens the whole reason under it, and "Send it back" and "See how it was made" stay on it.
$script:needsOpen = ''; $script:needsRows = @()
function Set-NeedsOpen([string]$key) {
    $script:needsOpen = $key
    foreach ($r in @($script:needsRows)) { $on = ($key -and $r.Key -eq $key); $r.Body.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }); $g = $(if ($on) { 0xE70D } else { 0xE76C }); $r.Chev.Text = [string][char]$g }
}
function Get-NeedShort($n, $d) {
    $cl = $null; if ([string]$n.Clip) { $cl = $d.Clips | Where-Object { $_.Clip -eq [string]$n.Clip } | Select-Object -First 1 }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check' -and $cl) { $s = Get-ClipStoppedShort $cl; if ($s) { return $s } }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'look') { return 'Needs a headline' }
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'sound') { return 'Not at the level' }
    if ($n.Kind -eq 'stopped') { return 'The check stopped it' }
    return ([string]$n.Head).TrimEnd('.')
}
function Get-NeedReason($n, $d) {
    $bits = @([string]$n.Text)
    if ($n.Kind -eq 'stopped' -and $n.Stage -eq 'check') {
        $cl = $d.Clips | Where-Object { $_.Clip -eq [string]$n.Clip } | Select-Object -First 1
        if ($cl) { foreach ($k in @(Get-ClipStoppedChecks $cl)) { $bits += "$($k.Name): $(if ($k.Said) { $k.Said } else { 'could not be checked' })" } }
    }
    return (@($bits | Select-Object -Unique) -join "`n")
}
function Show-Needs {
    $d = $script:data; $p = N 'NeedsList'; $p.Children.Clear(); $script:needsRows = @()
    $act = @($d.Needs | Where-Object { $_.Kind -ne 'ready' })
    $badge = $(if ($act.Count) { $c.Bad } else { $c.Sub })
    (N 'NeedsN').Text = [string]$d.Needs.Count; (N 'NeedsN').Foreground = Get-Brush $badge; (N 'NeedsBadge').BorderBrush = Get-Brush $badge; (N 'NeedsBadge').Background = Get-Brush (Get-ClipTint $badge)
    (N 'NeedsBadge').Visibility = $(if ($d.Needs.Count) { 'Visible' } else { 'Collapsed' })
    if (-not $d.Needs.Count) {
        [void]$p.Children.Add((New-Xaml "<Grid $NS Margin='0,8,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$($c.Sec)'><TextBlock Text='&#xE73E;' FontFamily='$iconFont' FontSize='14' Foreground='$($c.Sub)' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border><TextBlock Grid.Column='1' Text='Nothing is waiting for you on this recording.' FontSize='13' Foreground='$($c.Sub)' TextWrapping='Wrap' VerticalAlignment='Center'/></Grid>"))
        return
    }
    $first = $true
    foreach ($n in $d.Needs) {
        $col = if ($n.Kind -eq 'ready') { $c.Sub } else { $c.Bad }; $gl = if ($n.Kind -eq 'ready') { 'E724' } elseif ($n.Kind -eq 'story') { 'E8FD' } elseif ($n.Kind -eq 'seat') { 'E70F' } else { 'E7BA' }
        if (-not $first) { [void]$p.Children.Add((New-Xaml "<Border $NS Height='1' Background='$($c.Hair)' Margin='0,12,0,0'/>")) }; $first = $false
        $key = "$($n.Kind)|$($n.Clip)|$($n.Stage)"
        $cl = $null; if ([string]$n.Clip) { $cl = $d.Clips | Where-Object { $_.Clip -eq [string]$n.Clip } | Select-Object -First 1 }
        $who = $(if ($n.Kind -eq 'stopped' -and $cl) { "$(if ($c.Room) { ': ' } else { "  $([char]0xB7)  " })$(Get-StageShort (Get-ClipName $cl) 26)" } else { '' })
        $g = New-Xaml ("<StackPanel $NS Margin='0,12,0,0'>" +
            "<Border Background='Transparent' Cursor='Hand' ToolTip='Press the line to see the whole reason.'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/><ColumnDefinition Width='20'/></Grid.ColumnDefinitions>" +
            "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(Get-ClipTint $col)'><TextBlock Text='&#x$gl;' FontFamily='$iconFont' FontSize='14' Foreground='$col' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
            "<TextBlock Grid.Column='1' FontSize='13' TextWrapping='Wrap' LineHeight='19' VerticalAlignment='Center'><Run FontWeight='SemiBold' Text='$(Esc (Get-NeedShort $n $d))'/><Run Foreground='$($c.Sub)' Text='$(Esc $who)'/></TextBlock>" +
            "<TextBlock Grid.Column='2' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid></Border>" +
            "<Border Margin='44,6,0,0' Visibility='Collapsed'><TextBlock Text='$(Esc (Get-NeedReason $n $d))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17'/></Border>" +
            "<WrapPanel Margin='44,4,0,0'/></StackPanel>")
        $head = $g.Children[0]; $body = $g.Children[1]; $btns = $g.Children[2]; $head.Tag = $key
        $head.Add_MouseLeftButtonUp({ param($src, $e) Set-NeedsOpen $(if ($script:needsOpen -eq [string]$src.Tag) { '' } else { [string]$src.Tag }) })
        $script:needsRows += , ([pscustomobject]@{ Key = $key; Body = $body; Chev = $head.Child.Children[2] })
        if (-not $script:needsOpen -and $first -eq $false -and $script:needsRows.Count -eq 1 -and $env:CLIP_PREVIEW_NEEDSOPEN -and ($Preview -or $Embedded)) { $script:needsOpen = $key }
        $mk = { param([string]$text) $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Content = $text; $b.Margin = New-Object Windows.Thickness 0, 0, 16, 0; return $b }
        if ($n.Kind -eq 'ready') { $b = & $mk 'Watch in the Library'; $b.Add_Click({ Open-Made $null }); [void]$btns.Children.Add($b) }
        elseif ($n.Kind -eq 'story') { $b = & $mk 'Open the Story writer''s desk'; $b.Add_Click({ Show-Stage 'story'; try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }); [void]$btns.Children.Add($b) }
        elseif ($n.Kind -eq 'seat') { $b = & $mk 'Open the desk'; $b.Tag = [string]$n.Stage; $b.Add_Click({ param($src, $e) if ($script:data.CrewWait.Dirty.Count -and -not $script:data.CrewWait.Seat) { $script:deskClip = [string]$script:data.CrewWait.Dirty[0] }; Show-Stage ([string]$src.Tag); try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }); [void]$btns.Children.Add($b) }
        else {
            $b = & $mk 'Send it back'; $b.Tag = [string]$n.Clip; $b.ToolTip = 'Opens the clip, where you pick who does it again and write the note, or pass it anyway.'; $b.Add_Click({ param($src, $e) Show-ClipByName ([string]$src.Tag) }); [void]$btns.Children.Add($b)
            $b = & $mk 'See how it was made'; $b.Tag = [string]$n.Clip; $b.ToolTip = 'Opens the clip: its history, and the door to send it back to a stage with a note or to pass it anyway.'; $b.Add_Click({ param($src, $e) Show-ClipByName ([string]$src.Tag) }); [void]$btns.Children.Add($b)
        }
        [void]$p.Children.Add($g)
    }
    Set-NeedsOpen $script:needsOpen
}
function Add-Fact($panel, [string]$label, [string]$value, [string]$colour = '') {
    [void]$panel.Children.Add((New-Xaml ("<Grid $NS Margin='0,6,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
        "<TextBlock Text='$(Esc $label)' FontSize='13' Foreground='$($c.Sub)' Margin='0,0,12,0'/><TextBlock Grid.Column='1' Text='$(Esc $value)' FontSize='13' Foreground='$(if ($colour) { $colour } else { $c.Text })' TextAlignment='Right' TextWrapping='Wrap'/></Grid>")))
}
# ---------- one stage, picked on the rail ----------
function Get-StageLines($clip, [string]$id) { return @($clip.History | Where-Object { [string]$_.stage -eq $id }) }
# One clip's part in a stage as ONE line (its name and the state of the stage for it) that opens to each thing the stage did,
# with who decided. One is open at a time.
$script:blockOpenKey = ''; $script:blockRows = @()
function Set-BlockOpen([string]$key) {
    $script:blockOpenKey = $key
    foreach ($r in @($script:blockRows)) { $on = ($key -and $r.Key -eq $key); $r.Body.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }); $g = $(if ($on) { 0xE70D } else { 0xE76C }); $r.Chev.Text = [string][char]$g }
}
function Add-ClipBlock($panel, $clip, [string]$id, [bool]$first) {
    $stg = $clip.Stages.$id; $draw = Get-DrawState $id ([string]$stg.state); $look = Get-ClipStateLook $c $draw
    $rows = ''
    foreach ($h in (Get-StageLines $clip $id)) {
        $chips = (Get-WhoChip ([string]$h.who)) + $(if ([string]$h.layout) { Get-ClipStateChipXaml $c (Get-StageLayoutLabel ([string]$h.layout)) 'plain' } else { '' }) + $(if ([int]$h.try -gt 1) { Get-ClipStateChipXaml $c "try $([int]$h.try)" 'plain' } else { '' })
        $rows += "<StackPanel Margin='0,10,0,0'><StackPanel Orientation='Horizontal' Margin='0,0,0,4'>$($chips -replace " xmlns='[^']+'", '')</StackPanel>" +
                 "<StackPanel><TextBlock Text='$(Esc (Get-LineWhat $h))' FontSize='13' TextWrapping='Wrap' LineHeight='19'/>$(if ([string]$h.why) { "<TextBlock Text='$(Esc ([string]$h.why))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,2,0,0'/>" })</StackPanel></StackPanel>"
    }
    if (-not $rows) { $rows = "<TextBlock Text='$(Esc ([string]$stg.line))' FontSize='13' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,8,0,0'/>" }
    $lineCol = $(if ($draw -in 'needs you', 'held') { $look.Colour } else { $c.Sub })
    $head = New-Xaml ("<Border $NS BorderBrush='$($c.Hair)' BorderThickness='0,1,0,0' Padding='4,10' Background='Transparent' Cursor='Hand' ToolTip='$(Esc (Get-ClipName $clip)). Press to open or close it.'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='30'/><ColumnDefinition Width='*'/><ColumnDefinition Width='26'/></Grid.ColumnDefinitions>" +
         "<Border VerticalAlignment='Center'>$((Get-ClipStageDotXaml $c $draw 20) -replace " xmlns='[^']+'", '')</Border>" +
         "<TextBlock Grid.Column='1' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'$(if ($c.Room -and (Get-RoomShortLine ([string]$stg.line))) { " ToolTip='$(Esc ([string]$stg.line))'" })><Run FontSize='14' FontWeight='SemiBold' Text='$(Esc (Get-ClipName $clip))'/><Run FontSize='12' Foreground='$lineCol' Text='$(if ($c.Room) { ': ' } else { "  $([char]0xB7)  " })$(Esc $(if ($c.Room -and (Get-RoomShortLine ([string]$stg.line))) { Get-RoomShortLine ([string]$stg.line) } else { [string]$stg.line }))'/></TextBlock>" +
         "<TextBlock Grid.Column='2' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid></Border>"); $head.Tag = [string]$clip.Clip
    $body = New-Xaml "<Border $NS Margin='30,0,4,12' Visibility='Collapsed'><StackPanel><TextBlock Text='$(Esc ([string]$stg.line))' FontSize='12' Foreground='$lineCol' TextWrapping='Wrap' LineHeight='17' Margin='0,2,0,0'/>$rows</StackPanel></Border>"
    $head.Add_MouseLeftButtonUp({ param($src, $e) Set-BlockOpen $(if ($script:blockOpenKey -eq [string]$src.Tag) { '' } else { [string]$src.Tag }) })
    if (-not $script:blockRows.Count -and -not $script:blockOpenKey -and $env:CLIP_PREVIEW_BLOCKOPEN -and ($Preview -or $Embedded)) { $script:blockOpenKey = [string]$clip.Clip }
    [void]$panel.Children.Add($head); [void]$panel.Children.Add($body)
    $script:blockRows += , ([pscustomobject]@{ Key = [string]$clip.Clip; Body = $body; Chev = $head.Child.Children[2] })
    Set-BlockOpen $script:blockOpenKey
}
function Set-StoryChoice([string]$base, [string]$choice) {
    if (-not $script:data) { return }
    try { [void](Set-ClipStoryChoice (Join-Path $script:data.Dir 'clips.json') $base $choice); Write-Log "${base}: $(if ($choice -eq 'held') { 'held back at Story by you' } else { 'kept again at Story by you' })" }
    catch { Write-Log "the Story choice could not be saved for ${base}: $($_.Exception.Message)" }
    Show-Recording -Keep
}
# Your call on a moment of a run that is waiting after Story, or on one the rules held back.
function Set-WaitChoice([int]$rank, [string]$choice) {
    try { [void](Set-StoryWaitingChoice $script:data.Dir $rank $choice); Write-Log "$($script:data.Name): moment $rank $(if ($choice -eq 'held') { 'held back at Story by you, before it was cut' } else { 'kept again at Story by you' })" } catch { Write-Log "your call at Story could not be saved: $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Set-HeldKeep([double]$at, [bool]$keep) {
    if (-not $script:data) { return }
    try {
        if ($script:data.IsWaiting) { [void](Set-StoryHeldKeep $script:data.Dir $at $keep); Write-Log "$($script:data.Name): the held-back moment at $at s $(if ($keep) { 'will be cut with the rest: kept by you over the rules' } else { 'is left held back again' })" }
        elseif ($keep -and $script:data.RecordingFile -and -not $script:resting) {
            # after a run: the finder cuts and makes this one moment, in its own hidden process (no AI is asked: the rules already spoke)
            $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Find-Highlights.ps1')`" -Path `"$($script:data.RecordingFile)`" -KeepHeld $($at.ToString('0.0', $inv))"
            $script:resting = @{ Proc = $proc; What = 'Cutting and making the clip you kept. This takes a few minutes.' }; Write-Log "$($script:data.Name): keeping the held-back moment at $at s, by you: it is being cut and made now"
        }
    } catch { Write-Log "keeping the held-back moment could not start: $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Start-Rest {
    $d = $script:data; if (-not $d -or -not $d.IsWaiting -or $script:resting) { return }
    if (-not $d.RecordingFile -or -not (Test-Path -LiteralPath $d.RecordingFile)) { $script:restSaid = 'The recording is no longer where it was, so the rest cannot be done. Nothing was changed.'; Show-Recording -Keep; return }
    try {
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Find-Highlights.ps1')`" -Path `"$($d.RecordingFile)`" -FromCut"
        $script:resting = @{ Proc = $proc; What = 'Doing the rest: cutting, making and checking. This takes a few minutes for each clip.' }; $script:restSaid = ''
        Write-Log "$($d.Name): Do the rest for me, pressed by you: carrying on from Cut"
    } catch { $script:restSaid = "The rest could not be started: $($_.Exception.Message)"; Write-Log "the rest could not be started for $($d.Name): $($_.Exception.Message)" }
    Show-Recording -Keep
}
function Check-Resting { $r = $script:resting; if (-not $r -or -not $r.Proc.HasExited) { return }; $script:resting = $null; $script:restSaid = $(if ($r.Proc.ExitCode -ne 0) { 'It stopped with an error. Nothing that was there has been lost. The log on Home says why.' } else { '' }); Show-Recording -Keep }
function Add-StoryBody($panel, [switch]$HeldOnly) {
    $d = $script:data
    if ($d.IsWaiting -and -not $HeldOnly) {
        [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "PICKED, WAITING TO BE CUT ($($d.Waiting.Count))")))
        foreach ($w in $d.Waiting) {
            $mo = $w.Moment; $rows = ''
            if ($mo) {
                $rows += Get-PairXaml 'Stands alone' ([string]$mo.standsAlone)
                if ($mo.firstThreeSeconds) { $rows += Get-PairXaml 'First 3 s, sees' ([string]$mo.firstThreeSeconds.sees); $rows += Get-PairXaml 'First 3 s, hears' ([string]$mo.firstThreeSeconds.hears) }
                if ($mo.after -and [string]$mo.after.words) { $rows += Get-PairXaml 'Said after it' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') }
                $rows += Get-PairXaml 'The cut will be' "$(Get-StagePlural @(Get-StageList2 $mo.pieces).Count 'piece'), $(Fmt $w.Length), with $(Get-StagePlural @(Get-StageList2 $mo.cuts).Count 'stretch' 'stretches') taken out"
            } else { $rows += Get-PairXaml 'Why it was picked' $(if ($w.Source -eq 'you') { 'You clipped it live with a hotkey.' } elseif ($w.Source -eq 'opus') { 'The AI picked it.' } else { 'Picked by loudness.' }) }
            $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
                 "<Border Width='28' Height='28' CornerRadius='14' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(if ($w.HeldByYou) { Get-ClipTint $c.Sub } else { (Get-ClipSelFill $c) })'><TextBlock Text='$($w.Rank)' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($w.HeldByYou) { $c.Sub } else { $linkColour })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
                 "<StackPanel Grid.Column='1'><Grid><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-WaitTitle $w))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' MaxWidth='520' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
                 "$((Get-ClipStateChipXaml $c $(if ($w.HeldByYou) { 'Held back by you' } else { 'Not cut yet' }) $(if ($w.HeldByYou) { 'held' } else { 'plain' })) -replace " xmlns='[^']+'", '')</StackPanel>" +
                 "<TextBlock Text='$(Esc (Fmt $w.Length))' FontSize='12' Foreground='$($c.Sub)' HorizontalAlignment='Right' VerticalAlignment='Center'/></Grid>$rows</StackPanel></Grid>"
            $g = New-Xaml $x
            $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [int]$w.Rank
            if ($w.HeldByYou) { $b.Content = 'Keep it again'; $b.ToolTip = 'Takes the hold off: it is cut with the rest.'; $b.Add_Click({ param($src, $e) Set-WaitChoice ([int]$src.Tag) 'kept' }) }
            else { $b.Content = 'Hold it back'; $b.ToolTip = 'Your call: this clip is not cut. It is listed as held back by you.'; $b.Add_Click({ param($src, $e) Set-WaitChoice ([int]$src.Tag) 'held' }) }
            [void]$g.Children[1].Children.Add($b); [void]$panel.Children.Add($g)
        }
    }
    if (-not $HeldOnly -and (-not $d.IsWaiting -or $d.Clips.Count)) { [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "MADE INTO CLIPS ($($d.Clips.Count))$(if ($d.IsWaiting) { ', IN AN EARLIER SEARCH' })" $(if ($d.IsWaiting) { '0,8,0,8' } else { '0,0,0,8' })))) }
    if (-not $HeldOnly -and -not $d.Clips.Count -and -not $d.IsWaiting) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No clip was kept from this recording.'))) }
    $n = 0
    foreach ($cl in $(if ($HeldOnly) { @() } else { $d.Clips })) {
        $n++; $mo = $cl.Meta.moment; $who = [string]$cl.Stages.story.by
        $rows = ''
        if ($mo) {
            $rows += Get-PairXaml 'Stands alone' ([string]$mo.standsAlone)
            if ($mo.firstThreeSeconds) { $rows += Get-PairXaml 'First 3 s, sees' ([string]$mo.firstThreeSeconds.sees); $rows += Get-PairXaml 'First 3 s, hears' ([string]$mo.firstThreeSeconds.hears) }
            if ($mo.reaction) { if ([string]$mo.reaction.what -and [string]$mo.reaction.what -ne 'not written') { $rows += Get-PairXaml 'The reaction' ([string]$mo.reaction.what) } else { $rows += Get-PairXaml 'The reaction' 'Not written: the plain rules know when it happens, not what it is.' $c.Sub } }
            if ($mo.after -and [string]$mo.after.words) { $rows += Get-PairXaml 'Said after it' ('"' + (Get-StageShort ([string]$mo.after.words) 150) + '"') }
        } else {
            $rows += Get-PairXaml 'Why it was picked' $(if ([string]$cl.Meta.why) { [string]$cl.Meta.why } else { 'Not on record.' })
            if ([string]$cl.Meta.hookNote) { $rows += Get-PairXaml 'The hook' ([string]$cl.Meta.hookNote) }
        }
        $song = if ($cl.Song -and [string]$cl.Song.title) { "<Border CornerRadius='9' Padding='8,1,8,2' Margin='12,0,0,0' VerticalAlignment='Center' Background='$((Get-ClipSelFill $c))'><StackPanel Orientation='Horizontal'><TextBlock Text='&#xE8D6;' FontFamily='$iconFont' FontSize='11' Foreground='$linkColour' VerticalAlignment='Center' Margin='0,1,6,0'/><TextBlock Text='$(Esc ([string]$cl.Song.title))' FontSize='11' FontWeight='SemiBold' Foreground='$linkColour'/></StackPanel></Border>" } else { '' }
        $held = ([string]$cl.Stages.story.state -eq 'held')
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border Width='28' Height='28' CornerRadius='14' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$(if ($held) { Get-ClipTint $c.Sub } else { $c.On })'><TextBlock Text='$n' FontSize='12' FontWeight='SemiBold' Foreground='$(if ($held) { $c.Sub } else { $c.OnText })' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1'><Grid><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-ClipName $cl))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' MaxWidth='460' TextTrimming='CharacterEllipsis'/>$song" +
             "<Border Margin='12,0,0,0' VerticalAlignment='Center'>$((Get-WhoChip $who) -replace " xmlns='[^']+'", '')</Border>$(if ($held) { (Get-ClipStateChipXaml $c 'Held back by you' 'held') -replace " xmlns='[^']+'", '' })</StackPanel>" +
             "<TextBlock Text='$(Esc (Fmt $cl.Length))' FontSize='12' Foreground='$($c.Sub)' HorizontalAlignment='Right' VerticalAlignment='Center'/></Grid>$rows</StackPanel></Grid>"
        $g = New-Xaml $x
        # your call: hold this moment back, or keep it again. Written in the clip's history as yours.
        $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [string]$cl.Clip
        if ($held) { $b.Content = 'Keep it again'; $b.ToolTip = 'Takes the hold off. It goes on from where it was.'; $b.Add_Click({ param($src, $e) Set-StoryChoice ([string]$src.Tag) 'kept' }) }
        else { $b.Content = 'Hold it back'; $b.ToolTip = 'Your call: this clip is held at Post and marked as held back. It is kept, and you can keep it again.'; $b.Add_Click({ param($src, $e) Set-StoryChoice ([string]$src.Tag) 'held' }) }
        [void]$g.Children[1].Children.Add($b)
        [void]$panel.Children.Add($g)
    }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "HELD BACK ($($d.Held.Count))" '0,8,0,8')))
    if (-not $d.Held.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml $(if ($d.Understood) { 'Nothing was held back.' } else { 'Holding a clip back with its reason is done for recordings that were understood first.' })))) }
    foreach ($h in $d.Held) {
        $kept = [bool]($h.PSObject.Properties['keep'] -and $h.keep)
        $rows = (Get-PairXaml 'Why not' ([string]$h.why)) + (Get-PairXaml 'Nominated by' ([string]$h.nominatedBy))
        if ($null -ne $h.attachedTo -and [string]$h.attachedTo) { $rows += Get-PairXaml 'Where it went' "Kept as the close of the clip about song $([string]$h.attachedTo)." }
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-ClipRailNodeXaml $c 'held' '' 28) -replace " xmlns='[^']+'", '')</Border>" +
             "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc (Get-HeldTitle $h))' FontSize='15' FontWeight='SemiBold' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='0,0,12,0'/>" +
             "$((Get-ClipStateChipXaml $c $(if ($kept) { 'Kept by you: it will be cut' } else { 'Held back' }) $(if ($kept) { 'ready' } else { 'held' })) -replace " xmlns='[^']+'", '')$((Get-WhoChip (Get-StageWho ([string]$h.decidedBy) -Choice)) -replace " xmlns='[^']+'", '')</StackPanel>$rows</StackPanel></Grid>"
        $g = New-Xaml $x
        # your call: keep it all the same. The finder cuts it; its clip's history says it was you.
        if ([string]$h.decidedBy -ne 'you' -and ($d.IsWaiting -or $d.RecordingFile)) {
            $b = New-Object Windows.Controls.Button; $b.Style = $win.FindResource('Link'); $b.Margin = New-Object Windows.Thickness 0, 6, 0, 0; $b.Tag = [double]$h.at; $b.IsEnabled = (-not $script:resting)
            $whole = [bool]($h.PSObject.Properties['moment'] -and $h.moment)
            if ($kept) { $b.Content = 'Leave it held back after all'; $b.Add_Click({ param($src, $e) Set-HeldKeep ([double]$src.Tag) $false }) }
            else { $b.Content = $(if ($d.IsWaiting) { 'Keep it: cut it with the rest' } else { 'Keep it: cut and make it now' }); $b.ToolTip = "You overrule the rules for this clip. $(if ($whole) { 'It is cut as the rules had built it.' } else { 'The rules built no clip for it, so it is cut the plain way: a stretch around this point.' }) Its history says it was you."; $b.Add_Click({ param($src, $e) Set-HeldKeep ([double]$src.Tag) $true }) }
            [void]$g.Children[1].Children.Add($b)
        }
        [void]$panel.Children.Add($g)
    }
    foreach ($nt in $d.Notes) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc $nt)' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='$(if ($HeldOnly) { 0 } else { 44 }),0,0,8'/>")) }
}
function Add-UnderstandBody($panel) {
    $d = $script:data; $u = $d.Understood
    if (-not $u) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'Not used for this recording: it was not understood first, so there are no songs, people or words on record for it.'))); return }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml "SONGS FOUND ($($u.SongCount))")))
    foreach ($s in $u.Songs) {
        $parts = @(Get-StageList2 $s.parts); $named = [bool][string]$s.title
        $when = if ($parts.Count) { (@($parts | ForEach-Object { "$(Get-StageClock ([double]$_.start)) to $(Get-StageClock ([double]$_.end))" }) -join ', ') } else { 'not on record' }
        $rows = (Get-PairXaml 'Plays' "$when of the recording" '' 160) + (Get-PairXaml 'How the name is known' $(if ($named) { [string]$s.titleBy } else { 'No name could be read off the player on screen. A name is never guessed.' }) $(if ($named) { '' } else { $c.Sub }) 160)
        if ([string]$s.titleDoubt) { $rows += Get-PairXaml 'In doubt' ([string]$s.titleDoubt) $c.Sub 160 }
        $x = "<Grid $NS Margin='0,0,0,16'><Grid.ColumnDefinitions><ColumnDefinition Width='44'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             "<Border Width='32' Height='32' CornerRadius='8' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$((Get-ClipSelFill $c))'><TextBlock Text='&#xE8D6;' FontFamily='$iconFont' FontSize='14' Foreground='$linkColour' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc $(if ($named) { [string]$s.title } else { 'A song the app could not name' }))' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,0,8,0'/>" +
             "<TextBlock Text='$(Esc ([string]$s.artist))' FontSize='13' Foreground='$($c.Sub)' VerticalAlignment='Center' Margin='0,0,12,0'/>$(if ([string]$s.titleHow) { (Get-ClipStateChipXaml $c ([string]$s.titleHow) 'measured') -replace " xmlns='[^']+'", '' })</StackPanel>$rows</StackPanel></Grid>"
        [void]$panel.Children.Add((New-Xaml $x))
    }
    [void]$panel.Children.Add((New-Xaml (Get-SectionHeadXaml 'WHAT RAN ON THIS PC' '0,8,0,4')))
    $tools = (Read-StageJson (Join-Path $d.Dir 'understanding.json')).tools
    if ($tools) { $rows = ''; foreach ($pair in @(@('Sound', 'sound'), @('The screen', 'screen'), @('Faces', 'faces'), @('Words', 'words'), @('Naming a song by its sound', 'songBySound'))) { if ([string]$tools.($pair[1])) { $rows += Get-PairXaml $pair[0] (([string]$tools.($pair[1])) -replace '\s*Turning it on .*$', '') '' 200 } }
        [void]$panel.Children.Add((New-Xaml "<StackPanel $NS>$rows</StackPanel>")) }
    if (-not $u.SpeakersTold -and $u.SpeakersWhy) { [void]$panel.Children.Add((New-Xaml "<StackPanel $NS>$(Get-PairXaml 'Who is speaking when' $u.SpeakersWhy $c.Sub 200)</StackPanel>")) }
}
# A clip's checks come as ONE line (the clip, what failed, "N of M checks passed" over its finished versions) that opens to
# each version: what failed first (with the frame that failed, when one was saved), then every check. One is open at a time.
$script:checkOpenKey = ''; $script:checkRows = @()
function Get-CheckHeadXaml($clip, $layouts) {
    $all = @(); foreach ($lay in $layouts) { $ck = $clip.Meta."check_$lay"; $all += @(Get-StageList2 $ck.checks) }
    $pass = @($all | Where-Object { [string]$_.result -eq 'pass' }).Count; $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }); $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' })
    $chips = ''
    if ($fail.Count) { $chips += Get-ClipStateChipXaml $c "$($fail.Count) failed" 'needs you' }
    if ($not.Count) { $chips += Get-ClipStateChipXaml $c "$($not.Count) not checked" 'held' }
    $chips += Get-ClipStateChipXaml $c $(if ($all.Count) { "$pass of $($all.Count) passed" } else { 'Not checked' }) $(if ($fail.Count -or $not.Count -or -not $all.Count) { 'plain' } else { 'ready' }) '0,0,0,0'
    return "<Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/><ColumnDefinition Width='26'/></Grid.ColumnDefinitions>" +
           "<TextBlock Text='$(Esc (Get-ClipName $clip))' FontSize='14' FontWeight='SemiBold' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' Margin='0,0,12,0'/>" +
           "<StackPanel Grid.Column='1' Orientation='Horizontal' VerticalAlignment='Center'>$($chips -replace " xmlns='[^']+'", '')</StackPanel>" +
           "<TextBlock Grid.Column='2' Text='&#xE76C;' FontFamily='$iconFont' FontSize='10' Foreground='$($c.Faint)' VerticalAlignment='Center' HorizontalAlignment='Right'/></Grid>"
}
function Get-CheckBodyXaml($clip, [string]$layout) {
    $ck = $clip.Meta."check_$layout"; $all = @(Get-StageList2 $ck.checks)
    $fail = @($all | Where-Object { [string]$_.result -eq 'fail' }); $not = @($all | Where-Object { [string]$_.result -notin 'pass', 'fail' })
    $x = "<StackPanel><TextBlock Text='$(Esc ((Get-StageLayoutLabel $layout) + $(if ([string]$ck.checked) { ", checked $(Get-TimeWord ([string]$ck.checked) -Day)" } else { '' })))' FontSize='12' FontWeight='SemiBold' Foreground='$($c.Sub)' Margin='0,10,0,8'/>"
    if (-not $all.Count) { $x += "<Border CornerRadius='10' Padding='12,10' Background='$(Get-ClipTint $c.Bad '18')' BorderBrush='$($c.Bad)' BorderThickness='1'><TextBlock Text='$(Esc ([string]$ck.said))' FontSize='13' TextWrapping='Wrap' LineHeight='19'/></Border>" }
    foreach ($f in (@($fail) + @($not))) {
        $bad = ([string]$f.result -eq 'fail'); $col = if ($bad) { $c.Bad } else { $c.Sub }
        $pic = ''; if ([string]$f.frame) { $fp = Join-Path (Join-Path $script:data.Dir 'Formatted') ([string]$f.frame); if (Test-Path -LiteralPath $fp) { $pic = "<Border Grid.Column='1' Width='72' Height='128' CornerRadius='6' Margin='12,0,0,0' VerticalAlignment='Top' ToolTip='The frame that failed' ClipToBounds='True' Background='$($c.Stage)'><Image Source='$(Esc $fp)' Stretch='Uniform'/></Border>" } }
        $x += "<Border CornerRadius='10' Padding='12,10' Margin='0,0,0,8' Background='$(Get-ClipTint $col '18')' BorderBrush='$col' BorderThickness='1'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
              "<StackPanel><StackPanel Orientation='Horizontal'><TextBlock Text='$(if ($bad) { '&#xE7BA;' } else { '&#xE946;' })' FontFamily='$iconFont' FontSize='13' Foreground='$col' VerticalAlignment='Center' Margin='0,1,8,0'/><TextBlock Text='$(Esc ([string]$f.name))' FontSize='13' FontWeight='SemiBold' TextWrapping='Wrap'/></StackPanel>" +
              "<TextBlock Text='$(Esc ([string]$f.said))' FontSize='13' TextWrapping='Wrap' LineHeight='19' Margin='0,6,0,0'/>$(if ([string]$f.value) { "<TextBlock Text='$(Esc ('Measured: ' + [string]$f.value))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,4,0,0'/>" })</StackPanel>$pic</Grid></Border>"
    }
    foreach ($k in $all) {
        $r = [string]$k.result; $col = if ($r -eq 'pass') { $c.Sub } elseif ($r -eq 'fail') { $c.Bad } else { $c.Sub }
        $x += "<Grid Margin='0,0,0,0' ToolTip='$(Esc ([string]$k.said + $(if ([string]$k.value) { ' Measured: ' + [string]$k.value } else { '' })))' Background='Transparent'><Grid.ColumnDefinitions><ColumnDefinition Width='20'/><ColumnDefinition Width='Auto'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
              "<Border BorderBrush='$($c.Hair)' BorderThickness='0,1,0,0' Grid.ColumnSpan='3'/><Ellipse Width='8' Height='8' Fill='$col' HorizontalAlignment='Left' VerticalAlignment='Center'/>" +
              "<TextBlock Grid.Column='1' Text='$(Esc ([string]$k.name))' FontSize='13' Margin='0,8,12,8' VerticalAlignment='Center'/>" +
              "<TextBlock Grid.Column='2' Text='$(Esc $(if ($r -eq 'pass' -or $r -eq 'fail') { [string]$k.value } else { 'not checked' }))' FontSize='12' Foreground='$(if ($r -eq 'pass') { $c.Sub } else { $col })' TextTrimming='CharacterEllipsis' TextAlignment='Right' VerticalAlignment='Center'/></Grid>"
    }
    return $x + '</StackPanel>'
}
function Set-CheckOpen([string]$key) {
    $script:checkOpenKey = $key
    foreach ($r in @($script:checkRows)) {
        $on = ($key -and $r.Key -eq $key); $r.Body.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }); $g = $(if ($on) { 0xE70D } else { 0xE76C }); $r.Chev.Text = [string][char]$g
    }
}
function Add-CheckBody($panel) {
    $d = $script:data; $cols = @(); $script:checkRows = @()
    foreach ($cl in $d.Clips) { $lays = @($cl.Made + @(Get-StageLayouts $cl.Meta) | Select-Object -Unique | Where-Object { $cl.Meta."check_$_" }); if ($lays.Count) { $cols += , @($cl, $lays) } }
    if (-not $cols.Count) { [void]$panel.Children.Add((New-Xaml (Get-QuietXaml 'No finished clip of this recording has been checked yet. A clip is checked as soon as it is made.'))) }
    if (-not $script:checkOpenKey -and $env:CLIP_PREVIEW_CHECKOPEN -and ($Preview -or $Embedded)) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_CHECKOPEN, [ref]$n) -and $n -ge 1 -and $n -le $cols.Count) { $script:checkOpenKey = [string]$cols[$n - 1][0].Clip } }
    for ($i = 0; $i -lt $cols.Count; $i++) {
        $cl = $cols[$i][0]; $lays = @($cols[$i][1]); $key = [string]$cl.Clip
        $head = New-Xaml ("<Border $NS BorderBrush='$($c.Hair)' BorderThickness='0,1,0,0' Padding='4,11' Background='Transparent' Cursor='Hand' ToolTip='$(Esc (Get-ClipName $cl)). Press to open or close its checks.'>$(Get-CheckHeadXaml $cl $lays)</Border>"); $head.Tag = $key
        $inner = ''; foreach ($lay in $lays) { $inner += Get-CheckBodyXaml $cl $lay }
        $body = New-Xaml ("<Border $NS Margin='4,0,4,12' Visibility='Collapsed'><StackPanel>$inner</StackPanel></Border>")
        $head.Add_MouseLeftButtonUp({ param($src, $e) Set-CheckOpen $(if ($script:checkOpenKey -eq [string]$src.Tag) { '' } else { [string]$src.Tag }) })
        [void]$panel.Children.Add($head); [void]$panel.Children.Add($body)
        $script:checkRows += , ([pscustomobject]@{ Key = $key; Body = $body; Chev = $head.Child.Children[2] })
        # a clip that Check stopped is offered the door: back to a stage with a note (or passed anyway), on its own page
        $stopped = @($lays | Where-Object { [string]$cl.Meta."check_$_".result -ne 'passed' } | Select-Object -First 1)
        if ($stopped.Count) {
            $sg = Get-SendBackSuggestion $cl.Meta."check_$($stopped[0])"
            $lb = New-Object Windows.Controls.Button; $lb.Style = $win.FindResource('Link'); $lb.Margin = New-Object Windows.Thickness 0, 12, 0, 0; $lb.Tag = [string]$cl.Clip; $lb.HorizontalAlignment = 'Left'
            $lb.Content = "Send `"$(Get-StageShort (Get-ClipName $cl) 40)`" back to $(Get-CrewThe (Get-CrewSeatOfStage $sg.Stage)) with a note, or pass it anyway"; $lb.ToolTip = "$($sg.Why) Opens the clip, where you write the note."
            $lb.Add_Click({ param($src, $e) Show-ClipByName ([string]$src.Tag) }); [void]$body.Child.Children.Add($lb)
        }
    }
    Set-CheckOpen $script:checkOpenKey
    $unchecked = @($d.Clips | Where-Object { [string]$_.Stages.check.state -eq 'not done yet' })
    if ($unchecked.Count -and $cols.Count) { [void]$panel.Children.Add((New-Xaml "<TextBlock $NS Text='$(Esc ("Not checked yet: " + ((@($unchecked | ForEach-Object { Get-ClipName $_ })) -join ', ') + '.'))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' Margin='0,16,0,0'/>")) }
    [void]$panel.Children.Add((New-Xaml "<Grid $NS Margin='0,16,0,0'><Grid.ColumnDefinitions><ColumnDefinition Width='24'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><TextBlock Text='&#xE946;' FontFamily='$iconFont' FontSize='14' Foreground='$($c.Sub)' VerticalAlignment='Top' Margin='0,2,0,0'/><TextBlock Grid.Column='1' Text='Nobody has listened to these clips or watched them through. The checks measure the finished file: levels, lengths, frames and word times. They cannot hear a bad join or judge whether the clip is a good one.' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17'/></Grid>"))
}
function Show-Stage([string]$id) {
    if ($script:StageOrder -notcontains $id) { $id = 'story' }
    $script:stage = $id; $d = $script:data; $s = $stageList | Where-Object { $_.id -eq $id }; $r = $d.Rail.$id
    $script:quiet = $true; foreach ($x in $stageList) { (N "Rail_$($x.id)").IsChecked = ($x.id -eq $id) }; $script:quiet = $false
    (N 'DetailIcon').Text = [string][char][Convert]::ToInt32($StageIcon[$id], 16)
    (N 'DetailTitle').Text = $s.title; (N 'DetailDoes').Text = $s.does
    $draw = Get-DrawState $id ([string]$r.state); (N 'DetailChip').Child = New-Xaml (Get-ClipStateChipXaml $c (Get-ClipStateLook $c $draw).Word $draw '0,0,0,0')
    (N 'DetailDid').Text = "$([string]$r.head). $(([string]$r.sub).Substring(0, 1).ToUpper() + ([string]$r.sub).Substring(1))."
    (N 'DetailKnows').Text = 'How it knows: ' + [string]$r.knows + $(if ($s.scope -eq 'recording') { ' It works on the whole recording.' } else { ' It works on one clip at a time.' }); (N 'DetailRefuses').Text = $s.refuses; (N 'DetailNotYet').Text = $s.notYet
    $p = N 'StageBody'; $p.Children.Clear(); $script:blockRows = @()
    switch ($id) {
        'understand' { Add-UnderstandBody $p }
        'story' { Add-StoryDesk $p }
        'cut' { Add-EditorDesk $p }
        'look' { Add-DesignerDesk $p }
        'check' { Add-CheckBody $p }
        default {
            if (-not $d.Clips.Count) { [void]$p.Children.Add((New-Xaml (Get-QuietXaml 'No clip has reached this stage.'))) }
            Add-DeskSaid $p; $first = $true; foreach ($cl in $d.Clips) { Add-ClipBlock $p $cl $id $first; $first = $false }
        }
    }
    Show-Desk $id
    Show-Rail
}

function Show-Recording([switch]$Keep) {
    $script:recs = @(Get-StageRecordings)
    if (-not $script:recs.Count) {
        (N 'RecView').Visibility = 'Collapsed'; (N 'ClipView').Visibility = 'Collapsed'
        Set-Empty 'EmptyView' 'E8FD' 'No stages to show yet.' 'On Home, pick a recording and press Find clips. Its clips then appear here, stage by stage: what each stage did, and what is waiting for you.'
        $script:data = $null; return
    }
    Set-Empty 'EmptyView'
    if ($script:recIndex -ge $script:recs.Count) { $script:recIndex = 0 }
    $dir = $script:recs[$script:recIndex]
    $script:data = Get-RecordingStages $dir; $script:sig = Get-DirSig $dir; $d = $script:data
    (N 'RecPick').Visibility = $(if ($script:recs.Count -gt 1) { 'Visible' } else { 'Collapsed' })
    (N 'RecCount').Text = "Recording $($script:recIndex + 1) of $($script:recs.Count)"; (N 'PrevRec').IsEnabled = ($script:recIndex -gt 0); (N 'NextRec').IsEnabled = ($script:recIndex -lt $script:recs.Count - 1)
    $whenText = if ($d.When) { $d.When.ToString('dddd d MMMM, ', $inv) + $d.When.ToString('h:mm tt', $inv).ToLower() } else { 'A recording' }
    (N 'Crumb').Text = $(if ($script:recIndex -eq 0) { 'Your newest recording' } else { 'An earlier recording' })
    (N 'RecTitle').Text = $whenText
    $mins = 0; if ($d.Understood -and $d.Understood.Seconds -gt 0) { $mins = [int][Math]::Max(1, [Math]::Round($d.Understood.Seconds / 60.0)) }
    (N 'RecSub').Text = ((@($(if ($mins) { "$mins minute recording" }), $d.Kind, 'every clip goes down the same line of jobs, and each job leaves a note for the next') | Where-Object { $_ }) -join "  $([char]0xB7)  ") + '.'
    if ($c.Room) { (N 'RecSub').ToolTip = ((@($(if ($mins) { "$mins-minute recording" }), $d.Kind, 'every clip goes down the same line of jobs, and each job leaves a note for the next') | Where-Object { $_ }) -join ', ') + '.'; (N 'RecSub').Text = ((@($(if ($mins) { "$mins-minute recording" }), $d.Kind) | Where-Object { $_ }) -join ', ') }      # Control room: a short line; the whole sentence is its tooltip
    # one accent button: the next thing to do
    $stopped = @($d.Needs | Where-Object { $_.Kind -eq 'stopped' }) | Select-Object -First 1; $ready = @($d.Needs | Where-Object { $_.Kind -eq 'ready' }) | Select-Object -First 1
    $b = N 'NextButton'
    $cw = $d.CrewWait
    if ($d.IsWaiting) { $b.Content = $(if ($script:resting) { 'Handing on...' } else { 'Hand on to the Editor' }); $b.Tag = [string][char]0xE72A; $b.IsEnabled = (-not $script:resting); $b.ToolTip = 'You are done at the Story writer''s desk: the clips are cut in your order, with your headlines, and go on down the line.'; $script:nextDo = @{ Do = 'rest' } }
    elseif ($cw.Seat -or $cw.Dirty.Count) { $to = $(if ($cw.Seat) { Get-CrewNextSeat $cw.Seat } else { 'designer' }); $b.Content = $(if ($script:resting) { 'Handing on...' } else { "Hand on to $(Get-CrewThe $to)" }); $b.Tag = [string][char]0xE72A; $b.IsEnabled = (-not $script:resting); $b.ToolTip = 'You are done at this desk: the clips move on down the line. A clip that passes the Designer is made, which takes a few minutes.'; $script:nextDo = @{ Do = 'handon' } }
    elseif ($stopped) { $b.Content = 'See what needs you'; $b.Tag = [string][char]0xE7BA; $script:nextDo = @{ Do = 'clip'; Clip = [string]$stopped.Clip } }
    elseif ($ready) { $b.Content = 'Watch in the Library'; $b.Tag = [string][char]0xE768; $script:nextDo = @{ Do = 'made'; Clip = [string]$ready.Clip } }
    elseif ($d.Clips.Count) { $b.Content = 'Open Found clips'; $b.Tag = [string][char]0xE721; $script:nextDo = @{ Do = 'review' } }
    else { $b.Content = 'Go to Home'; $b.Tag = [string][char]0xE80F; $script:nextDo = @{ Do = 'home' } }
    if (-not $d.IsWaiting -and -not ($cw.Seat -or $cw.Dirty.Count)) { $b.IsEnabled = $true; $b.ToolTip = $null }
    if ($script:resting) { (N 'RecSub').Text = [string]$script:resting.What } elseif ($script:restSaid) { (N 'RecSub').Text = [string]$script:restSaid }
    Show-Clips; Show-Needs; Show-NotesPassed; Show-ThisRun
    $want = $script:stage
    if (-not $Keep -or -not $want) { $want = ''; if ($d.IsWaiting) { $want = 'story' } elseif ($cw.Seat) { $want = Get-CrewStageOfSeat $cw.Seat }; foreach ($id in 'check', 'sound', 'look') { if (-not $want -and [string]$d.Rail.$id.state -eq 'needs you') { $want = $id } }; if (-not $want) { $want = 'story' } }
    if ($env:CLIP_PREVIEW_STAGE -and ($Preview -or $Embedded)) { $want = [string]$env:CLIP_PREVIEW_STAGE }
    Show-Stage $want
    if ($script:clip) { $again = $d.Clips | Where-Object { $_.Clip -eq $script:clip.Clip } | Select-Object -First 1; if ($again) { Show-Clip $again } else { Show-Rec } }
}
function Show-Rec { $script:clip = $null; (N 'ClipView').Visibility = 'Collapsed'; (N 'RecView').Visibility = $(if ($script:data) { 'Visible' } else { 'Collapsed' }); $script:quiet = $true; (N 'ClipList').SelectedIndex = -1; $script:quiet = $false }
function Open-Made($clip) {
    # The Library, on Finished, shows the clip named in this note first
    if (-not $clip -and $script:data) { $clip = $script:data.Clips | Where-Object { $_.Stages.post.state -eq 'needs you' } | Select-Object -First 1 }
    $file = $null; if ($clip) { $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
    if ($file) { try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-select.txt'), $file.FullName) } catch { Add-SilentError $_ } }
    Go-Page 'library'
}

# ---------- one clip: how it was made ----------
function Show-ClipByName([string]$base) { if (-not $script:data) { return }; $cl = $script:data.Clips | Where-Object { $_.Clip -eq $base } | Select-Object -First 1; if ($cl) { Show-Clip $cl } }
function Show-Clip($clip) {
    $script:clip = $clip; $d = $script:data
    (N 'RecView').Visibility = 'Collapsed'; (N 'ClipView').Visibility = 'Visible'
    (N 'ClipCrumbRec').Text = (N 'RecTitle').Text; (N 'ClipCrumb').Text = Get-ClipName $clip; (N 'ClipTitle').Text = Get-ClipName $clip
    # the seven stages in a row, small
    $mr = N 'MiniRail'; $mr.Children.Clear(); $k = 0
    foreach ($s in $stageList) {
        $st = [string]$clip.Stages.($s.id).state; $draw = Get-DrawState $s.id $st; $now = ($s.id -eq $clip.Stage)
        $x = "<StackPanel $NS Orientation='Horizontal' VerticalAlignment='Center' ToolTip='$(Esc ([string]$clip.Stages.($s.id).line))' Background='Transparent'>" +
             $(if ($k) { "<Border Width='20' Height='2' CornerRadius='1' Background='$(if ($draw -eq 'done') { $c.On } else { $c.Hair })' VerticalAlignment='Center' Margin='8,0,8,0'/>" } else { '' }) +
             "<Border CornerRadius='16' Padding='$(if ($now) { '6,4,12,4' } else { '0' })' Background='$(if ($now) { (Get-ClipSelFill $c) } else { 'Transparent' })' BorderBrush='$(if ($now) { (Get-ClipSelEdge $c) } else { 'Transparent' })' BorderThickness='1'><StackPanel Orientation='Horizontal'>" +
             "$((Get-ClipRailNodeXaml $c $draw ([string]$s.number) 24) -replace " xmlns='[^']+'", '')<TextBlock Text='$(Get-CrewSeatName (Get-CrewSeatOfStage $s.id))' FontSize='13' FontWeight='$(if ($now) { 'SemiBold' } else { 'Normal' })' Foreground='$(if ($draw -in 'not done yet', 'not used') { $c.Sub } else { $c.Text })' VerticalAlignment='Center' Margin='8,0,0,0'/></StackPanel></Border></StackPanel>"
        [void]$mr.Children.Add((New-Xaml $x)); $k++
    }
    $w = Get-ClipWhere $clip; if ($clip.Now) { $w = @{ Head = [string]$clip.Now.Head; Colour = (Get-NowColour ([string]$clip.Now.Kind)); Sub = [string]$clip.Now.Sub } }
    Show-Rounds $clip
    (N 'ClipWhere').Text = "$(if ($clip.Length -gt 0) { (Fmt $clip.Length) + $script:sep })$($w.Head)"; (N 'ClipWhere').Foreground = Get-Brush $w.Colour
    # the picture, its versions, who decided
    $file = $clip.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    (N 'ClipThumb').Child = New-Xaml ((Get-ThumbXaml $file 220 391 10) -replace '^<Border ', "<Border $NS ")
    $vc = N 'VersionChips'; $vc.Children.Clear()
    foreach ($lay in $clip.Made) { $ck = $clip.Meta."check_$lay"; $kind = if (-not $ck) { 'plain' } elseif ([string]$ck.result -eq 'passed') { 'ready' } else { 'needs you' }
        $chip = New-Xaml (Get-ClipStateChipXaml $c ((Get-StageLayoutLabel $lay) + $(if (-not $ck) { ': not checked' } elseif ($kind -eq 'ready') { ': passed' } else { ': needs a look' })) $kind '0,0,6,6'); [void]$vc.Children.Add($chip) }
    (N 'VersionNote').Text = if ($clip.Made.Count -gt 1) { "$($clip.Made.Count) finished versions of this clip. Each was dressed, levelled and checked on its own." } elseif ($clip.Made.Count) { 'One finished version.' } else { 'No finished version yet: it has been found and cut, nothing more.' }
    $wl = N 'WhoLegend'; $wl.Children.Clear()
    $said = @{ 'measured' = 'a fact read off the sound or the picture'; 'the rules' = 'a choice made by the plain rules'; 'the AI' = 'a choice the AI made'; 'you' = 'something you chose or wrote' }
    foreach ($who in $script:StageWhos) {
        $n = @($clip.History | Where-Object { [string]$_.who -eq $who }).Count
        [void]$wl.Children.Add((New-Xaml "<Grid $NS Margin='0,0,0,8' Opacity='$(if ($n) { '1' } else { '0.45' })'><Grid.ColumnDefinitions><ColumnDefinition Width='100'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-WhoChip $who) -replace " xmlns='[^']+'", '')</Border><TextBlock Grid.Column='1' Text='$(Esc "${n}: $($said[$who])")' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' VerticalAlignment='Center'/></Grid>"))
    }
    # the history, oldest first
    $tl = N 'Timeline'; $tl.Children.Clear(); $hist = @($clip.History); $i = 0
    if (-not $hist.Count) { [void]$tl.Children.Add((New-Xaml (Get-QuietXaml 'Nothing is on record for this clip.'))) }
    foreach ($h in $hist) {
        $i++; $id = [string]$h.stage; $mark = [string]$h.mark
        $look = if ($mark -in 'stopped', 'sent back') { Get-ClipStateLook $c 'held' } elseif ($mark -eq 'passed') { Get-ClipStateLook $c 'ready' } else { $null }
        $ring = if ($look) { $look.Colour } else { $c.SecBorder }; $fill = if ($look) { Get-ClipTint $look.Colour } else { $c.Track }; $ink = if ($look) { $look.Colour } elseif ([string]$h.who -eq 'you') { $c.Text } else { $linkColour }
        $title = (Get-CrewSeatName (Get-CrewSeatOfStage $id)) + $(if ([int]$h.try -gt 1 -and [string]$h.key -notlike 'desk:*') { ', ' + (Get-CrewTryWord ([int]$h.try)) } else { '' })
        $backCard = ''; if ($mark -eq 'sent back') { $backCard = Get-SentBackCardXaml $clip $h }
        $chips = (Get-SeatWhoChip ([string]$h.who)) + $(if ([string]$h.layout) { Get-ClipStateChipXaml $c (Get-StageLayoutLabel ([string]$h.layout)) 'plain' } else { '' }) + $(if ($mark -eq 'stopped') { Get-ClipStateChipXaml $c 'Stopped it' 'plain' } elseif ($mark -eq 'sent back') { Get-ClipStateChipXaml $c 'Sent it back' 'held' } elseif ($mark -eq 'passed') { Get-ClipStateChipXaml $c 'Passed' 'ready' } else { '' })
        $x = "<Grid $NS><Grid.ColumnDefinitions><ColumnDefinition Width='48'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions>" +
             $(if ($i -lt $hist.Count) { "<Border Width='2' Background='$($c.Hair)' HorizontalAlignment='Left' Margin='15,36,0,0'/>" } else { '' }) +
             "<Border Width='32' Height='32' CornerRadius='16' HorizontalAlignment='Left' VerticalAlignment='Top' Background='$fill' BorderBrush='$ring' BorderThickness='1'><TextBlock Text='&#x$($StageIcon[$id]);' FontFamily='$iconFont' FontSize='13' Foreground='$ink' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>" +
             "<StackPanel Grid.Column='1' Margin='0,4,0,20'><Grid><Grid.ColumnDefinitions><ColumnDefinition Width='*'/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions>" +
             "<StackPanel Orientation='Horizontal'><TextBlock Text='$(Esc $title)' FontSize='15' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,0,10,0'/>$($chips -replace " xmlns='[^']+'", '')</StackPanel>" +
             "<TextBlock Grid.Column='1' Text='$(Esc $(if ([string]$h.at) { Get-TimeWord ([string]$h.at) } else { 'time not kept' }))' FontSize='12' Foreground='$($c.Faint)' VerticalAlignment='Center' ToolTip='$(Esc (Get-TimeWord ([string]$h.at) -Day))'/></Grid>" +
             "<TextBlock Text='$(Esc (Get-LineWhat $h))' FontSize='14' TextWrapping='Wrap' LineHeight='20' Margin='0,6,0,0'/>" +
             $(if ($backCard) { $backCard } elseif ([string]$h.why) { "<TextBlock Text='$(Esc ([string]$h.why))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,3,0,0'/>" } else { '' }) + '</StackPanel></Grid>'
        [void]$tl.Children.Add((New-Xaml $x))
    }
    if (-not $clip.Kept -and $hist.Count) { [void]$tl.Children.Add((New-Xaml "<TextBlock $NS Text='This clip was made before the app kept a history, so these lines were worked out from its notes just now. Times are shown only where the notes kept one.' FontSize='12' Foreground='$($c.Faint)' TextWrapping='Wrap' LineHeight='17' Margin='48,0,0,12'/>")) }
    # where it is now
    $nl = N 'NowList'; $nl.Children.Clear()
    foreach ($s in $stageList) {
        $stg = $clip.Stages.($s.id); $draw = Get-DrawState $s.id ([string]$stg.state); $look = Get-ClipStateLook $c $draw
        [void]$nl.Children.Add((New-Xaml ("<Grid $NS Margin='0,0,0,12'><Grid.ColumnDefinitions><ColumnDefinition Width='32'/><ColumnDefinition Width='*'/></Grid.ColumnDefinitions><Border HorizontalAlignment='Left' VerticalAlignment='Top'>$((Get-ClipStageDotXaml $c $draw) -replace " xmlns='[^']+'", '')</Border>" +
            "<StackPanel Grid.Column='1'><StackPanel Orientation='Horizontal'><TextBlock Text='$(Get-CrewSeatName (Get-CrewSeatOfStage $s.id))' FontSize='13' FontWeight='SemiBold' VerticalAlignment='Center' Margin='0,2,8,0'/><TextBlock Text='$(Esc $look.Word.ToLower())' FontSize='12' Foreground='$(if ($draw -in 'needs you', 'ready', 'held') { $look.Colour } else { $c.Faint })' VerticalAlignment='Center' Margin='0,3,0,0'/></StackPanel>" +
            "<TextBlock Text='$(Esc ([string]$stg.line))' FontSize='12' Foreground='$($c.Sub)' TextWrapping='Wrap' LineHeight='17' Margin='0,2,0,0'/></StackPanel></Grid>")))
    }
    $b = N 'ClipNextButton'
    if ($clip.Files.Count) { $b.Content = 'Watch it in the Library'; $b.Tag = [string][char]0xE768; $script:clipNextDo = 'made' } else { $b.Content = 'Open Found clips'; $b.Tag = [string][char]0xE721; $script:clipNextDo = 'review' }
    Show-SendCard $clip
}

# ---------- send it back to a seat with a note ----------
# Seat-Run.ps1 does the work in its own hidden process, through the one door (Send-ClipBack in Seats.ps1); Send-Back.ps1
# has the seat do its part again by the plain rules. The AI is never called.
$script:sending = $null; $script:sendFor = ''; $script:sendSaid = ''; $script:sendOk = $true
$sendSeats = @($sendHints.Keys)
function Get-SendSeat { foreach ($id in $sendSeats) { if ((N "Send_$id").IsChecked) { return $id } }; return 'editor' }
function Get-SendSeatHelp([string]$seat) {
    if ($seat -eq 'story') { return 'The rules cannot pick a different clip or write a headline, and a send-back never calls the AI. Your note is kept for the Story writer and written in the history; nothing is made again. To change the headline or hold the clip back, use the Story writer''s desk.' }
    return (Get-SendBackHelp (Get-CrewStageOfSeat $seat))
}
function Show-SendSeat([string]$seat) {
    $the = Get-CrewThe $seat
    (N 'SendWhat').Text = Get-SendSeatHelp $seat; (N 'SendNoteHead').Text = $(if ($c.Room) { "Your note to $the" } else { "YOUR NOTE TO $($the.ToUpper())" })
    (N 'SendRule').Content = "Make this a rule for $the"; (N 'SendRuleNote').Text = "Every clip's $(Get-CrewSeatName $seat) gets it from now on. You can delete it on $the's desk."
    (N 'SendButton').Content = "Send back to $the"
}
function Set-SendSeat([string]$seat) {
    if ($script:CrewStageSeat.ContainsKey($seat)) { $seat = [string]$script:CrewStageSeat[$seat] }      # a stage's name is taken as its seat
    if ($sendSeats -notcontains $seat) { $seat = 'editor' }
    foreach ($x in $sendSeats) { (N "Send_$x").IsChecked = ($x -eq $seat) }
    Show-SendSeat $seat
}
function Set-SendStatus([string]$text, [string]$colour = '') { $t = N 'SendStatus'; $t.Text = $text; $t.Visibility = $(if ($text) { 'Visible' } else { 'Collapsed' }); $t.Foreground = Get-Brush $(if ($colour) { $colour } else { $c.Sub }) }
# The card on a clip's page: which seat, your note, whether the note becomes that seat's rule, and what happened the
# last time. When the Gate stopped the clip it says why, and picks the seat the fixed table gives the failed check to.
function Show-SendCard($clip) {
    $meta = $clip.Meta; $stopped = ([string]$clip.Stages.check.state -eq 'needs you')
    $busy = [bool]($script:sending -and $script:sending.Clip -eq $clip.Clip)
    $sb = $null; if ($meta.PSObject.Properties['sendBack']) { $sb = $meta.sendBack }
    $t = Get-CrewSendBackTarget $meta
    if ($script:sendFor -ne $clip.Clip) {
        $script:sendFor = $clip.Clip; $script:sendSaid = ''; (N 'SendNote').Text = $(if ($Preview -or $Embedded) { [string]$env:CLIP_PREVIEW_NOTE } else { '' })
        (N 'SendRule').IsChecked = [bool](($Preview -or $Embedded) -and $env:CLIP_PREVIEW_RULE)
        $want = 'editor'; if ($stopped -and $t.Seat) { $want = [string]$t.Seat }; if ($env:CLIP_PREVIEW_SENDSTAGE -and ($Preview -or $Embedded)) { $want = [string]$env:CLIP_PREVIEW_SENDSTAGE }
        Set-SendSeat $want
    }
    $hint = N 'SendHint'
    if ($stopped -and $t.Kind -ne 'none') {
        $hint.Text = "The check stopped this clip ($(Get-StageLayoutLabel $t.Layout)). $(Get-StageShort ([string]$t.Reason) 170) $($t.Why) Send it back with a note, or pass it anyway: your call, written in its history."; $hint.Foreground = Get-Brush $c.Bad
    } else { $hint.Text = 'Pick who should do its part again, and say what to change. The version there is now is set aside, never deleted. The AI is not called.'; $hint.Foreground = Get-Brush $c.Sub }
    $refused = @($clip.Made | Where-Object { -not (Get-ClipPostGate $meta $_).Ok })
    (N 'PassButton').Visibility = $(if ($refused.Count -and [string]$clip.Stages.story.state -ne 'held' -and -not $busy -and -not ($meta.PSObject.Properties['seatWait'] -and $meta.seatWait)) { 'Visible' } else { 'Collapsed' })
    (N 'SendButton').IsEnabled = (-not $script:sending); (N 'SendNote').IsEnabled = (-not $busy)
    if ($busy) { Set-SendStatus "Sent back to $(Get-CrewThe ([string]$script:sending.Seat)). It is being done again now$(if ([string]$script:sending.Seat -in 'editor', 'designer') { ': making a clip again takes a few minutes' }). You can leave this page." $c.Sub }
    elseif ($script:sendSaid) { Set-SendStatus $script:sendSaid $(if ($script:sendOk) { $c.Text } else { $c.Bad }) }
    elseif ($sb -and [string]$sb.state -eq 'running') { Set-SendStatus "Sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage))) at $(Get-TimeWord ([string]$sb.at)): being done again now, or it was stopped part-way. Send it back again if nothing changes." $c.Sub }
    elseif ($sb) { $with = ''; if ([string]$sb.note) { $with = ' with "' + (Get-StageShort ([string]$sb.note) 60) + '"' }
        Set-SendStatus ("Last time ($(Get-CrewTryWord ([int]$sb.try)), $(Get-TimeWord ([string]$sb.at) -Day)): sent back to $(Get-CrewThe (Get-CrewSeatOfStage ([string]$sb.stage)))$with. " + (Get-StageShort ([string]$sb.said) 260)) $(if ([string]$sb.state -eq 'failed') { $c.Bad } else { '' }) }
    else { Set-SendStatus '' }
}
function Start-SendBack {
    $cl = $script:clip; if (-not $cl -or -not $script:data -or $script:sending) { return }
    $seat = Get-SendSeat; $note = ([string](N 'SendNote').Text).Trim(); $rule = [bool]((N 'SendRule').IsChecked -and $note)
    $res = Join-Path $env:TEMP ('clip-sendback-' + [Guid]::NewGuid().ToString('N') + '.json'); $nf = $res -replace '\.json$', '.txt'
    try {
        [IO.File]::WriteAllText($nf, $note, (New-Object Text.UTF8Encoding($false)))
        $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $PSScriptRoot 'Seat-Run.ps1')`" -SendBack -MetaFile `"$(Join-Path $script:data.Dir 'clips.json')`" -Clip `"$($cl.Clip)`" -Seat $seat -NoteFile `"$nf`" -ResultFile `"$res`"$(if ($rule) { ' -MakeRule' })"
        $script:sending = @{ Proc = $proc; Result = $res; NoteFile = $nf; Clip = [string]$cl.Clip; Seat = $seat }; $script:sendSaid = ''
        Write-Log "$($cl.Clip): sent back to $(Get-CrewThe $seat) by you, with the note `"$note`"$(if ($rule) { ', which is also made a rule for that seat' })"
    } catch { $script:sendOk = $false; $script:sendSaid = "It could not be sent back: $($_.Exception.Message)"; Write-Log "send back could not start for $($cl.Clip): $($_.Exception.Message)" }
    Show-SendCard $cl
}
function Check-Sending {
    $s = $script:sending; if (-not $s -or -not $s.Proc.HasExited) { return }
    $script:sending = $null; $r = $null
    try { if (Test-Path -LiteralPath $s.Result) { $r = Get-Content -LiteralPath $s.Result -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { Add-SilentError $_ }
    Remove-Item -LiteralPath $s.Result, $s.NoteFile -Force -ErrorAction SilentlyContinue
    if ($r) { $script:sendOk = [bool]$r.Ok; $script:sendSaid = [string]$r.Said } else { $script:sendOk = $false; $script:sendSaid = 'Sending it back did not finish, and it left no answer. The version there was is still in place. The log on Home says more.' }
    if ($script:clip -and $script:clip.Clip -eq $s.Clip -and $r -and $r.Ok) { (N 'SendNote').Text = ''; (N 'SendRule').IsChecked = $false }
    Show-Recording -Keep
}
function Set-PassAnyway {
    $cl = $script:clip; if (-not $cl -or -not $script:data) { return }
    $mf = Join-Path $script:data.Dir 'clips.json'; $n = 0
    try { foreach ($lay in $cl.Made) { if (-not (Get-ClipPostGate (Read-StageMeta $mf $cl.Clip) $lay).Ok) { [void](Set-ClipPostAnyway $mf $cl.Clip $lay); $n++ } }; Write-Log "$($cl.Clip): passed for posting anyway by you ($n version(s))"; $script:sendOk = $true; $script:sendSaid = 'Passed anyway, by you. It is written in the history. It can now be saved as ready to post in the Library, under Finished.' }
    catch { $script:sendOk = $false; $script:sendSaid = "Your yes could not be recorded: $($_.Exception.Message)"; Write-Log "pass it anyway failed for $($cl.Clip): $($_.Exception.Message)" }
    Show-Recording -Keep
}

# ---------- behaviour ----------
foreach ($s in $stageList) { (N "Rail_$($s.id)").Add_Click({ param($src, $e) if ($script:quiet -or -not $script:data) { return }; Show-Stage ([string]$src.Tag); try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ } }) }
(N 'ClipList').Add_SelectionChanged({
    if ($script:quiet) { return }; $it = (N 'ClipList').SelectedItem; if (-not $it) { return }
    if ($it.Tag -is [string]) { Show-Stage 'story'; try { (N 'Detail').BringIntoView() } catch { Add-SilentError $_ }; $script:quiet = $true; (N 'ClipList').SelectedIndex = -1; $script:quiet = $false; return }
    $key = [string]$it.Tag.Clip; Set-RowOpen $(if ($script:rowOpen -eq $key) { '' } else { $key })      # a click opens or closes the line; "Open this clip" is inside it
    $script:quiet = $true; (N 'ClipList').SelectedIndex = -1; $script:quiet = $false
})
# a list inside a page that scrolls: the wheel moves the page, not the list
(N 'ClipList').Add_PreviewMouseWheel({ param($src, $e)
    $e.Handled = $true; $ev = New-Object Windows.Input.MouseWheelEventArgs $e.MouseDevice, $e.Timestamp, $e.Delta; $ev.RoutedEvent = [Windows.UIElement]::MouseWheelEvent; $ev.Source = $src
    $par = [Windows.Media.VisualTreeHelper]::GetParent($src); if ($par) { $par.RaiseEvent($ev) } })
(N 'PrevRec').Add_Click({ if ($script:recIndex -gt 0) { $script:recIndex--; $script:stage = ''; Show-Recording } })
(N 'NextRec').Add_Click({ if ($script:recIndex -lt $script:recs.Count - 1) { $script:recIndex++; $script:stage = ''; Show-Recording } })
(N 'FolderButton').Add_Click({ if ($script:data) { Start-Process explorer.exe "`"$($script:data.Dir)`"" } })
(N 'NextButton').Add_Click({
    $a = $script:nextDo; if (-not $a) { return }
    switch ([string]$a.Do) { 'rest' { Start-Rest } 'handon' { Start-HandOn } 'clip' { Show-ClipByName ([string]$a.Clip) } 'made' { Open-Made ($script:data.Clips | Where-Object { $_.Clip -eq [string]$a.Clip } | Select-Object -First 1) } default { Go-Page ([string]$a.Do) } }
})
foreach ($n in 'BackButton', 'CrumbBack') { (N $n).Add_Click({ Show-Rec }) }
(N 'ClipFolderButton').Add_Click({ $cl = $script:clip; if (-not $cl) { return }; $f = $cl.Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($f) { Start-Process explorer.exe "/select,`"$($f.FullName)`"" } elseif ($script:data) { Start-Process explorer.exe "`"$($script:data.Dir)`"" } })
(N 'ClipNextButton').Add_Click({ if ($script:clipNextDo -eq 'made') { Open-Made $script:clip } else { Go-Page 'review' } })
foreach ($id in $sendSeats) { (N "Send_$id").Add_Click({ param($src, $e) Show-SendSeat ([string]$src.Tag) }) }
# a seat's desk: who sits there, a rule of its own, the note to the next seat, the brief
foreach ($k in 'ai', 'rules', 'you') { (N "DeskWho_$k").Add_Click({ param($src, $e) Set-DeskWho ([string]$src.Tag) }) }
(N 'RuleAdd').Add_Click({ Add-DeskRule })
(N 'KeepSave').Add_Click({ Save-DeskKeep })
(N 'BriefChange').Add_Click({ try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'clipstudio-seats-open.txt'), [string]$script:deskSeat) } catch { Add-SilentError $_ }; Go-Page 'seats' })
(N 'SendButton').Add_Click({ Start-SendBack })
# CALM (W-0558): the lower half of the page (the plan, its rules, what it was given, its note, what this run sent, the notes passed
# along) is folded behind ONE "Show how it works". Opened, it is exactly what was there before. Nothing in it was a click deep.
$script:howOpen = $false
function Set-HowOpen([bool]$on) { $script:howOpen = $on; (N 'HowBody').Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }); (N 'HowToggle').Content = $(if ($on) { 'Hide how it works' } else { 'Show how it works' }) }
(N 'HowToggle').Add_Click({ Set-HowOpen (-not $script:howOpen) })
if ($env:CLIP_PREVIEW_HOWOPEN -and ($Preview -or $Embedded)) { Set-HowOpen $true }
(N 'PassButton').Add_Click({ Set-PassAnyway })

# The Library (and anything else) can ask for one clip's history: a note with the clips folder and the clip's name.
function Read-WantedClip {
    $f = Join-Path $env:TEMP 'clipstudio-stages-clip.txt'; if (-not (Test-Path -LiteralPath $f)) { return $null }
    $t = @(); try { $t = @([IO.File]::ReadAllLines($f)) } catch { Add-SilentError $_ }; Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    if ($t.Count -ge 2 -and $t[0] -and $t[1]) { return @{ Dir = $t[0].Trim(); Clip = $t[1].Trim() } }; return $null
}
function Open-Wanted($want) {
    if (-not $want) { return }
    $all = @(Get-StageRecordings); $at = -1; for ($i = 0; $i -lt $all.Count; $i++) { if ($all[$i].TrimEnd('\') -ieq ([string]$want.Dir).TrimEnd('\')) { $at = $i } }
    if ($at -lt 0) { return }
    $script:recIndex = $at; $script:clip = $null; Show-Recording; Show-ClipByName ([string]$want.Clip)
}
$timer = New-Object Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({
    try {
        Check-Sending; Check-Resting
        $want = Read-WantedClip; if ($want) { Open-Wanted $want; return }
        if (-not $script:data) { Show-Recording; return }
        if ((Get-DirSig $script:data.Dir) -ne $script:sig -or @(Get-StageRecordings).Count -ne $script:recs.Count) { Show-Recording -Keep }      # a clip was made, checked or saved: show it
    } catch { Add-SilentError $_ }
})
function Show-First {
    $want = Read-WantedClip
    if ($env:CLIP_PREVIEW_REC) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_REC, [ref]$n) -and $n -ge 1) { $script:recIndex = $n - 1 } }
    Show-Recording -Keep:([bool]$script:stage)
    if ($want) { Open-Wanted $want }
    elseif ($env:CLIP_PREVIEW_CLIP -and $script:data -and $script:data.Clips.Count) { $n = 0; if ([int]::TryParse([string]$env:CLIP_PREVIEW_CLIP, [ref]$n) -and $n -ge 1 -and $n -le $script:data.Clips.Count) { Show-Clip $script:data.Clips[$n - 1] } else { Show-ClipByName ([string]$env:CLIP_PREVIEW_CLIP) } }
}

if ($Embedded) {
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { Show-First; $timer.Start() }
    function Leave-Page { $timer.Stop() }
    function Close-Page { $timer.Stop() }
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
(N 'Root').Add_MouseLeftButtonDown({ param($src, $e) try { $win.DragMove() } catch { Add-SilentError $_ } })
$win.Add_Loaded({ $timer.Start() })
$win.Add_Closed({ $timer.Stop() })
[void]$win.ShowDialog()
