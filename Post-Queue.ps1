# Post queue: the clips saved in Highlights\Posted, one at a time, ready to go on TikTok.
#   Post to TikTok: copies the caption, opens TikTok's upload page in your browser and shows the file
#                   in Explorer so you can drag it in.
#   Mark posted:    moves the file into Highlights\Posted\TikTok and notes it in posted-log.csv.
# Nothing is uploaded by this script: you post on TikTok's own page.
# Post takes only checked clips: a clip whose check failed or was never run, or whose moment you held back, is refused
# with the reason. "Post it anyway" is your yes for that one clip, written in its history as yours (Stages.ps1).
# ASCII-only source; glyphs are character codes.
param([string]$Preview, [switch]$Embedded)   # -Embedded: load as the Post page inside the Clip Studio window

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Hook-Cover.ps1')
. (Join-Path $PSScriptRoot 'Stages.ps1')      # Post takes only checked clips: Get-PostedGate, Set-PostedAnyway
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogFile = Join-Path $PSScriptRoot 'ClipHotkeys.log'
function Write-Log([string]$m) { try { Add-Content -Path $LogFile -Value ("{0}  [post] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding utf8 } catch { Add-SilentError $_ } }

$UploadUrl = 'https://www.tiktok.com/tiktokstudio/upload'
$videos = Get-RecordingFolder
$postedDir = Get-PostedFolder
$doneDir = Join-Path $postedDir 'TikTok'
$prefsFile = Join-Path $PSScriptRoot 'postqueue.json'
$historyFile = Join-Path $PSScriptRoot 'posted-log.csv'
$draftsFile = Join-Path $PSScriptRoot 'postdrafts.json'
$prefs = [pscustomobject]@{ always = (Get-ContentTag); autoOpen = $true; sound = $true; soundDb = -40; autoPost = $false }      # autoPost is off unless you turn it on: it drives a signed-in browser, which TikTok does not allow for
if (Test-Path $prefsFile) { try { $p = Get-Content $prefsFile -Raw -Encoding UTF8 | ConvertFrom-Json; if ($p.always -ne $null) { $prefs.always = [string]$p.always }; if ($p.autoOpen -ne $null) { $prefs.autoOpen = [bool]$p.autoOpen }; if ($p.sound -ne $null) { $prefs.sound = [bool]$p.sound }; if ($p.autoPost -ne $null) { $prefs.autoPost = [bool]$p.autoPost }; if ($p.soundDb -ne $null) { $prefs.soundDb = [int]$p.soundDb } } catch { Add-SilentError $_ } }

# One Post queue window at a time: if it's already open, it refreshes by itself, so a second launch just stops.
if (-not $Preview -and -not $Embedded) {
    # THE LOCK (Platform.ps1): on Windows the named mutex StreamClipPostQueue as always, then the lock file; held until this window ends
    $script:postWindowLock = $null; try { $script:postWindowLock = Enter-ClipFileLock -Name 'StreamClipPostQueue' -TimeoutMs 0 } catch [TimeoutException] { $script:postWindowLock = $null }
    if (-not $script:postWindowLock) { return }
}

# The look comes from Theme.ps1: colours, sizes and the shared controls. No page types a colour of its own.
. (Join-Path $PSScriptRoot 'Theme.ps1')
$c = Get-ClipTheme; $light = [bool]$c.Light
$capH = $(if ($c.Room) { 150 } else { 190 })      # Control room: a shorter caption box, so the foot of the page (Redraft, Copy caption) is not cut off while Claude has a question open

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Post queue" Width="1260" Height="780" WindowStartupLocation="CenterScreen" Background="$($c.Bg)" FontFamily="$($c.Font)" FontSize="13" Foreground="$($c.Text)">
  <Window.Resources>
$(Get-ClipThemeXaml $c)
  </Window.Resources>
  <Grid x:Name="Root">
  <Grid x:Name="Page" Margin="18" Width="1200" Height="680">
    <Grid.ColumnDefinitions><ColumnDefinition Width="290"/><ColumnDefinition Width="18"/><ColumnDefinition Width="320"/><ColumnDefinition Width="18"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <StackPanel Grid.ColumnSpan="5" Margin="0,0,0,14">
      <TextBlock Text="Post queue" FontSize="22" FontWeight="SemiBold"/>
      <TextBlock x:Name="Summary" Foreground="$($c.Sub)" Margin="0,2,0,0"/>
    </StackPanel>
    <!-- IN: the queue -->
    <Border Grid.Row="1" CornerRadius="12" Background="$($c.Panel)" BorderBrush="$($c.Border)" BorderThickness="1">
      <ListBox x:Name="List" ItemContainerStyle="{StaticResource Item}" Background="Transparent" BorderThickness="0" Foreground="$($c.Text)" Margin="6" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
    </Border>
    <!-- OUT: the clip, and the one main action -->
    <Grid Grid.Row="1" Grid.Column="2">
      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Border CornerRadius="12" Background="Black" ClipToBounds="True">
        <Grid>
          <MediaElement x:Name="Media" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform"/>
          <TextBlock x:Name="MediaNote" Foreground="#A6FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center" TextWrapping="Wrap" Margin="20"/>
        </Grid>
      </Border>
      <TextBlock x:Name="GateNote" Grid.Row="1" FontSize="12" FontWeight="SemiBold" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="34" Margin="2,8,0,0"/>
      <Button x:Name="PostButton" Grid.Row="2" Tag="&#xE898;" Margin="0,8,0,0" Height="48" Style="{StaticResource Blue}" Content="Post to TikTok" ToolTip="Uses the drafted caption (waits for it if Claude is still writing), copies it, opens TikTok's upload page and shows the file to drag in."/>
      <Expander x:Name="FoldPostMore" Grid.Row="3" Style="{StaticResource Fold}" Header="More" Margin="0,4,0,0" IsExpanded="False">
        <StackPanel>
          <UniformGrid Rows="1">
            <Button x:Name="ShowButton" Tag="&#xE838;" Height="44" Margin="0,0,4,0" Style="{StaticResource Btn}" Content="Show file"/>
            <Button x:Name="DoneButton" Tag="&#xE73E;" Height="44" Margin="4,0,0,0" Style="{StaticResource Btn}" Content="Mark posted" ToolTip="Takes it off this list and files it with the clips you have already posted. Press it after you post by hand."/>
          </UniformGrid>
          <Button x:Name="AnywayButton" Tag="&#xE7BA;" Height="44" Margin="0,8,0,0" Style="{StaticResource Btn}" Content="Post it anyway" Visibility="Collapsed" ToolTip="Your call: overrules the rule for this one clip. It is written in the clip's history as yours. Nothing is posted until you press Post."/>
        </StackPanel>
      </Expander>
    </Grid>
    <!-- DETAILS: an inspector with two tabs -->
    <StackPanel Grid.Row="1" Grid.Column="4">
      <Border CornerRadius="11" Background="$($c.Track)" Padding="3" Margin="0,0,0,8">
        <UniformGrid Rows="1">
          <RadioButton x:Name="TabBtn_caption" GroupName="posttab" Tag="caption" Content="Caption" Style="{StaticResource Seg}" MinHeight="44" IsChecked="True"/>
          <RadioButton x:Name="TabBtn_settings" GroupName="posttab" Tag="settings" Content="Settings" Style="{StaticResource Seg}" MinHeight="44"/>
        </UniformGrid>
      </Border>
      <Border Style="{StaticResource Group}" Padding="16,14">
        <Grid>
          <StackPanel x:Name="Tab_caption">
            <TextBlock Text="Caption" FontWeight="SemiBold" Margin="0,0,0,4" ToolTip="Written by Claude: hook, search-friendly description and hashtags. Edit freely."/>
            <Border CornerRadius="9" Background="$($c.Panel)" BorderBrush="$($c.Border)" BorderThickness="1">
              <TextBox x:Name="Caption" Background="Transparent" Foreground="$($c.Text)" CaretBrush="$($c.Text)" BorderThickness="0" Margin="8,6" TextWrapping="Wrap" AcceptsReturn="True" Height="$capH" VerticalScrollBarVisibility="Auto"/>
            </Border>
            <TextBlock x:Name="DraftNote" Foreground="$($c.Sub)" FontSize="12" TextWrapping="Wrap" Margin="2,5,0,0"/>
            <Expander x:Name="FoldDraftWhy" Style="{StaticResource Fold}" Header="Why?" Margin="0,2,0,0" IsExpanded="False" Visibility="Collapsed">
              <TextBlock x:Name="DraftWhy" Style="{StaticResource Sub}" Margin="4,0,0,0"/>
            </Expander>
            <Border x:Name="AskPanel" CornerRadius="9" Background="$($c.Panel)" BorderBrush="$(if ($c.Room) { $c.Focus } else { $c.Accent })" BorderThickness="1" Margin="0,8,0,0" Padding="10,8" Visibility="Collapsed">
              <StackPanel>
                <TextBlock Text="Claude has a question:" FontWeight="SemiBold" FontSize="12"/>
                <TextBlock x:Name="AskText" TextWrapping="Wrap" FontSize="12" Margin="0,3,0,6"/>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border CornerRadius="9" Background="$($c.Panel)" BorderBrush="$($c.Border)" BorderThickness="1" MinHeight="44">
                    <TextBox x:Name="AnswerBox" Background="Transparent" Foreground="$($c.Text)" CaretBrush="$($c.Text)" BorderThickness="0" Margin="8,5" VerticalContentAlignment="Center" ToolTip="Answer in a few words. Leave out anything you don't know."/>
                  </Border>
                  <Button x:Name="AnswerButton" Tag="&#xE724;" Grid.Column="1" Height="44" Style="{StaticResource Btn}" Content="Answer and redraft" Margin="8,0,0,0"/>
                </Grid>
              </StackPanel>
            </Border>
            <Grid Margin="0,10,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="Always add these hashtags:" Foreground="$($c.Sub)" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <Border Grid.Column="1" CornerRadius="9" Background="$($c.Panel)" BorderBrush="$($c.Border)" BorderThickness="1" MinHeight="44">
                <TextBox x:Name="Tags" Background="Transparent" Foreground="$($c.Text)" CaretBrush="$($c.Text)" BorderThickness="0" Margin="8,5" VerticalContentAlignment="Center"/>
              </Border>
            </Grid>
            <UniformGrid Rows="1" Margin="0,12,0,0">
              <Button x:Name="RedraftButton" Tag="&#xE72C;" Height="44" Margin="0,0,4,0" Style="{StaticResource Btn}" Content="Redraft" ToolTip="Ask Claude for a fresh caption and hashtags."/>
              <Button x:Name="CopyButton" Tag="&#xE8C8;" Height="44" Margin="4,0,0,0" Style="{StaticResource Btn}" Content="Copy caption"/>
            </UniformGrid>
          </StackPanel>
          <StackPanel x:Name="Tab_settings" Visibility="Collapsed">
            <CheckBox x:Name="AutoPost" Style="{StaticResource Sw}" MinHeight="44" Content="Post for me" Foreground="$($c.Sub)" ToolTip="Off: Post copies the caption, opens TikTok and shows you the file to drag in. On: Clip Studio drives its own signed-in TikTok window and posts for you. TikTok does not allow posting this way, so it could put your account at risk. Your choice."/>
            <CheckBox x:Name="AutoOpen" Style="{StaticResource Sw}" MinHeight="44" Content="Open when a clip is ready to post" Foreground="$($c.Sub)" ToolTip="When a new clip is marked ready to post, this window opens on its own (after your stream if you're live)."/>
            <CheckBox x:Name="SoundOn" Style="{StaticResource Sw}" MinHeight="44" Content="Trending sound, turned down" Foreground="$($c.Sub)" ToolTip="Used when Post for me is on. Posting adds a sound from TikTok's For You suggestions (a GTA one when there is one), turned down to 1% (-40 dB) so it isn't heard."/>
            <Button x:Name="WindowButton" Height="44" Margin="0,8,0,0" HorizontalAlignment="Left" Style="{StaticResource Btn}" Content="TikTok window" ToolTip="Used when Post for me is on. Opens Clip Studio's own TikTok window, where posting happens. Sign in there once."/>
          </StackPanel>
        </Grid>
      </Border>
    </StackPanel>
    <TextBlock x:Name="Status" Grid.Row="2" Grid.ColumnSpan="5" Foreground="$($c.Text)" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="36" Margin="2,10,0,0"/>
  </Grid>
  </Grid>
</Window>
"@

$win = $global:ClipXaml.Parse($xaml)
function N([string]$n) { return $win.FindName($n) }
# The inspector on the right: two tabs, one open at a time.
function Show-PostTab([string]$name) { foreach ($k in 'caption', 'settings') { (N "Tab_$k").Visibility = if ($k -eq $name) { 'Visible' } else { 'Collapsed' }; (N "TabBtn_$k").IsChecked = ($k -eq $name) } }
foreach ($k in 'caption', 'settings') { (N "TabBtn_$k").Add_Checked({ param($src, $e) Show-PostTab ([string]$src.Tag) }) }
$media = N 'Media'

function Get-Title([string]$base) { return ($base -replace '\s*\([^)]*\)\s*$', '').Trim() }
function Get-Queue {
    if (-not (Test-Path $postedDir)) { return @() }
    return @(Get-ChildItem $postedDir -File -Filter *.mp4 | Sort-Object LastWriteTime | ForEach-Object {
        $layout = if ($_.BaseName -match '\(([^)]*)\)\s*$') { $Matches[1] } else { '' }
        $gate = $null; try { $gate = Get-PostedGate $_.FullName } catch { Add-SilentError $_ }
        if (-not $gate) { $gate = [pscustomobject]@{ Ok = $false; Kind = 'not checked'; Why = 'Its check could not be read.'; Line = 'Not checked'; Anyway = $false } }      # fails closed
        [pscustomobject]@{ Path = $_.FullName; Name = $_.Name; Title = Get-Title $_.BaseName; Layout = $layout; Saved = $_.LastWriteTime; Gate = $gate }
    })
}
function Get-CaptionText {
    $cap = (N 'Caption').Text.Trim()
    # Add any always-include hashtag the caption is missing.
    $missing = @([regex]::Matches((N 'Tags').Text, '#\w+') | ForEach-Object { $_.Value } | Where-Object { $cap -notmatch ('(?i)' + [regex]::Escape($_) + '(?!\w)') })
    if ($missing) { $cap = ($cap + ' ' + ($missing -join ' ')).Trim() }
    return $cap
}
# ---------- drafts written by Claude (Draft-Post.ps1), kept in postdrafts.json ----------
$script:drafting = @{}; $script:captionDirty = $false; $script:settingCaption = $false; $script:postWhenReady = $null
function Get-Draft([string]$name) { if (Test-Path $draftsFile) { try { return (Get-Content $draftsFile -Raw -Encoding UTF8 | ConvertFrom-Json).$name } catch { Add-SilentError $_ } }; return $null }
function Test-Drafting { foreach ($k in @($script:drafting.Keys)) { if ($script:drafting[$k].HasExited) { $script:drafting.Remove($k) } }; return [bool]$script:drafting.Count }
function Start-Draft($q, [switch]$Force, [string]$Answers) {
    if ($script:drafting.ContainsKey($q.Path)) { return }
    if ($Preview) { return }      # drawing the page to a picture asks nobody for a caption
    if ($q.Gate -and -not $q.Gate.Ok -and -not $Force) { return }      # refused by the rule: no caption is drafted for it until you overrule that
    $dp = Join-Path $PSScriptRoot 'Draft-Post.ps1'; if (-not (Test-Path $dp)) { return }
    $extra = if ($Force) { ' -Force' } else { '' }
    if ($Answers) { $extra += ' -Answers "' + ($Answers -replace '"', "'") + '"' }
    $script:drafting[$q.Path] = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dp`" -Path `"$($q.Path)`"$extra"
}
function Set-Caption([string]$text) { $script:settingCaption = $true; (N 'Caption').Text = $text; $script:settingCaption = $false; $script:captionDirty = $false }
function Format-Sec($s) { return [TimeSpan]::FromSeconds([double]$s).ToString('m\:ss') }
# Shows the clip's draft if it is ready; returns $true when it is.
function Show-Draft {
    if (-not $script:cur) { return $false }
    $d = Get-Draft $script:cur.Name
    $qs = @(if ($d -and $d.questions -and -not $d.answers) { $d.questions })
    (N 'FoldDraftWhy').Visibility = 'Collapsed'
    (N 'AskPanel').Visibility = if ($qs.Count -and $d.status -ne 'drafting' -and -not $script:drafting.ContainsKey($script:cur.Path)) { 'Visible' } else { 'Collapsed' }
    if ($qs.Count) { (N 'AskText').Text = (($qs | ForEach-Object { "- $_" }) -join "`n") }
    if ($d -and $d.caption -and $d.status -ne 'drafting') {
        if (-not $script:captionDirty) { Set-Caption ([string]$d.caption) }
        $why = if ($d.status -eq 'ready') { "Searches it should rank for: $(@($d.keywords) -join ', ').  Best cover: the frame at $(Format-Sec $d.cover).  $([string]$d.note)" } else { [string]$d.note }
        (N 'DraftNote').Text = 'Caption ready.'; (N 'DraftWhy').Text = $why.Trim(); (N 'FoldDraftWhy').Visibility = if ($why.Trim()) { 'Visible' } else { 'Collapsed' }
        return $true
    }
    if ($script:drafting.ContainsKey($script:cur.Path) -or ($d -and $d.status -eq 'drafting')) { (N 'DraftNote').Text = 'Claude is writing the caption (about a minute)...' }
    return $false
}
# Hands-off posting: the autopilot uploads the clip in Clip Studio's TikTok window, writes the caption with
# real hashtags, clicks Post, then files the clip under Posted\TikTok. If it can't, falls back to doing it by hand.
$script:posting = $null
# The rule of the Post stage for the clip that is up. $true when it may go on. When it may not, the reason is put in
# the status line and the Post it anyway button is shown.
function Test-PostGate {
    if (-not $script:cur) { return $false }
    $g = $null; try { $g = Get-PostedGate $script:cur.Path } catch { Add-SilentError $_ }
    if ($g -and $g.Ok) { (N 'AnywayButton').Visibility = 'Collapsed'; (N 'RedraftButton').Visibility = 'Visible'; return $true }
    $why = if ($g) { [string]$g.Why } else { 'Its check could not be read.' }
    (N 'AnywayButton').Visibility = 'Visible'; (N 'RedraftButton').Visibility = 'Collapsed'; (N 'FoldPostMore').IsExpanded = $true
    Set-Status "Not posted. $(if ($g) { [string]$g.Line } else { 'Not checked' }). Post it anyway is under More." "$why Post it anyway overrules that for this one clip; it is written in the clip's history as your call."
    return $false
}
function Show-Gate {
    if (-not $script:cur) { (N 'AnywayButton').Visibility = 'Collapsed'; (N 'RedraftButton').Visibility = 'Visible'; (N 'RedraftButton').IsEnabled = $false; (N 'GateNote').Text = ''; return }
    $g = $script:cur.Gate; $ok = [bool]($g -and $g.Ok)
    (N 'AnywayButton').Visibility = $(if ($ok) { 'Collapsed' } else { 'Visible' })
    (N 'GateNote').Text = $(if (-not $g) { '' } elseif (-not $ok) { [string]$g.Line } else { [string]$g.Line + '. Nobody has listened.' }); (N 'GateNote').ToolTip = $(if ($g) { [string]$g.Why } else { $null })
    if (-not $ok) { (N 'FoldPostMore').IsExpanded = $true }
    (N 'RedraftButton').Visibility = $(if ($ok) { 'Visible' } else { 'Collapsed' })      # no caption is drafted for a clip the rule refuses, and the button makes room
    (N 'GateNote').Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($(Get-CalmStatusColour $c (-not $ok)))
}
function Do-Post {
    Save-Prefs
    if (-not (Test-PostGate)) { return }
    $ap = Join-Path $PSScriptRoot 'TikTok-Autopilot.ps1'
    $caption = Get-CaptionText
    if (-not $prefs.autoPost) { Do-ManualPost ''; return }      # the default: you post it yourself
    if (-not (Test-Path $ap)) { Do-ManualPost 'The autopilot is missing.'; return }
    $res = Join-Path $env:TEMP ("clip-post-" + [Guid]::NewGuid().ToString('N') + '.json')
    $capFile = $res -replace '\.json$', '.job'
    [IO.File]::WriteAllText($capFile, (@{ path = $script:cur.Path; caption = $caption } | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    $proc = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ap`" -JobFile `"$capFile`" -MarkPosted -ResultFile `"$res`""
    $script:posting = @{ Proc = $proc; Result = $res; CapFile = $capFile; Clip = $script:cur; Started = Get-Date }
    (N 'PostButton').IsEnabled = $false
    Write-Log "posting to TikTok: $($script:cur.Name)"
    Set-Status 'Posting to TikTok. About a minute.' "Uploading the clip and writing the caption in Clip Studio's TikTok window."
}
function Do-ManualPost([string]$why) {
    [Windows.Clipboard]::SetText((Get-CaptionText))
    Start-Process $UploadUrl
    Start-Process explorer.exe "/select,`"$($script:cur.Path)`""
    Set-Status "$why Caption copied. Drag the file in, paste, post." 'Drag the highlighted file into TikTok, paste the caption (Ctrl+V), post it, then click Mark posted (under More).'
}
function Check-Posting {
    if (-not $script:posting -or -not $script:posting.Proc.HasExited) { return }
    $p = $script:posting; $script:posting = $null; (N 'PostButton').IsEnabled = [bool]$script:queue.Count
    $r = $null; try { $r = Get-Content $p.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Add-SilentError $_ }
    Remove-Item $p.Result, $p.CapFile -Force -ErrorAction SilentlyContinue
    if ($r -and $r.ok) {
        $media.Stop(); $media.Source = $null; $script:cur = $null
        Load-List
        Set-Status "Posted: $($p.Clip.Title). Next one is up."
    } else {
        $why = "Could not post it automatically."; $whyTip = if ($r -and $r.message) { [string]$r.message } else { '' }
        if ([string]$r.message -match 'not signed in') { Set-Status 'Signed out of TikTok. Sign in in its window, then Post again.' "TikTok is signed out in Clip Studio's TikTok window, so nothing was posted. It is open on the login page." }
        else { Set-Status "$why Try Post again." "$whyTip The clip may still be waiting in Clip Studio's TikTok window: you can finish it there." }
    }
}
function Save-Prefs {
    $prefs.always = (N 'Tags').Text.Trim(); $prefs.autoOpen = [bool](N 'AutoOpen').IsChecked; $prefs.sound = [bool](N 'SoundOn').IsChecked; $prefs.autoPost = [bool](N 'AutoPost').IsChecked
    try { [IO.File]::WriteAllText($prefsFile, ($prefs | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) } catch { Add-SilentError $_ }
}
function Set-Status([string]$t, [string]$tip = '') { (N 'Status').Text = $t; (N 'Status').ToolTip = $(if ($tip) { $tip } else { $null }) }

function Load-List([string]$keep) {
    $script:queue = Get-Queue
    $script:sig = ($script:queue | ForEach-Object Path) -join '|'; $script:gateSig = ($script:queue | ForEach-Object { [string]$_.Gate.Line }) -join '|'
    $list = N 'List'; $list.Items.Clear()
    foreach ($q in $script:queue) {
        $sp = New-Object Windows.Controls.StackPanel; $sp.Margin = '0,2,0,2'
        $t1 = $null; try { $t1 = $global:ClipXaml.Parse("<TextBlock xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' FontWeight='SemiBold' TextWrapping='Wrap'>$(Get-EmojiXaml $q.Title 13)</TextBlock>") } catch { Add-SilentError $_ }
        if (-not $t1) { $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = $q.Title; $t1.FontWeight = 'SemiBold'; $t1.TextWrapping = 'Wrap' }
        $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = "$($q.Layout)  -  saved $($q.Saved.ToString('MMM d, h:mm tt'))"; $t2.Opacity = 0.65; $t2.FontSize = 12
        [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2)
        $t3 = New-Object Windows.Controls.TextBlock; $t3.Text = [string]$q.Gate.Line; $t3.FontSize = 12; $t3.FontWeight = 'SemiBold'; $t3.TextWrapping = 'Wrap'
        $t3.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($(Get-CalmStatusColour $c (-not $q.Gate.Ok))); [void]$sp.Children.Add($t3)
        $item = New-Object Windows.Controls.ListBoxItem; $item.Content = $sp; $item.Tag = $q
        [void]$list.Items.Add($item)
    }
    $posted = @(Get-ChildItem $doneDir -File -Filter *.mp4 -ErrorAction SilentlyContinue).Count
    $titles = @($script:queue | ForEach-Object Title | Sort-Object -Unique).Count
    $refused = @($script:queue | Where-Object { -not $_.Gate.Ok }).Count
    (N 'Summary').Text = if ($script:queue.Count) { "$($script:queue.Count) waiting$(if ($refused) { ", $refused cannot be posted" }). $posted posted so far." } else { "Nothing waiting. $posted posted so far." }
    (N 'Summary').ToolTip = if ($script:queue.Count) { "$($script:queue.Count) videos waiting ($titles different clips), oldest first. A clip that was not checked, or failed its check, cannot be posted." } else { $null }
    foreach ($b in 'PostButton', 'CopyButton', 'ShowButton', 'DoneButton', 'RedraftButton') { (N $b).IsEnabled = [bool]$script:queue.Count }
    $keepIndex = -1; for ($i = 0; $i -lt $script:queue.Count; $i++) { if ($script:queue[$i].Path -eq $keep) { $keepIndex = $i } }
    if ($keepIndex -ge 0) { $list.SelectedIndex = $keepIndex }
    elseif ($list.Items.Count) { $list.SelectedIndex = 0 } else { $media.Source = $null; (N 'Caption').Text = ''; (N 'MediaNote').Text = 'Press Ready to post in the Library, under Finished.'; $script:cur = $null; Show-Gate }
}

(N 'Tags').Text = $prefs.always
(N 'Caption').Add_TextChanged({ if (-not $script:settingCaption) { $script:captionDirty = $true } })
(N 'List').Add_SelectionChanged({
    $it = (N 'List').SelectedItem; if (-not $it) { return }
    $script:cur = $it.Tag
    (N 'DraftNote').Text = ''; $script:captionDirty = $false
    if (-not (Show-Draft)) {
        Set-Caption $script:cur.Title
        $d = Get-Draft $script:cur.Name
        if (-not ($d -and $d.status -eq 'drafting')) { Start-Draft $script:cur }
        [void](Show-Draft)
    }
    (N 'MediaNote').Text = ''
    try { $media.Source = New-Object Uri($script:cur.Path); $media.Play() } catch { (N 'MediaNote').Text = "This video can't be played here." }
    Set-Status ''; Show-Gate
})
$media.Add_MediaFailed({ (N 'MediaNote').Text = "Can't play this here. Use Show file." })
$media.Add_MediaEnded({ $media.Position = [TimeSpan]::Zero; $media.Play() })

(N 'CopyButton').Add_Click({ [Windows.Clipboard]::SetText((Get-CaptionText)); Save-Prefs; Set-Status 'Caption copied.' })
(N 'ShowButton').Add_Click({ if ($script:cur) { Start-Process explorer.exe "/select,`"$($script:cur.Path)`"" } })
(N 'AnywayButton').Add_Click({
    if (-not $script:cur) { return }
    $g = $null; try { $g = Set-PostedAnyway $script:cur.Path } catch { Add-SilentError $_; Set-Status "Your yes could not be recorded: $($_.Exception.Message)"; return }
    Write-Log "post it anyway, by you: $($script:cur.Name) ($([string]$script:cur.Gate.Why))"
    Load-List $script:cur.Path
    Set-Status $(if ($g -and $g.Ok) { 'Recorded as your call. Nothing is posted yet.' } else { 'Your yes could not be recorded, so the clip is still refused.' })
})
(N 'PostButton').Add_Click({
    if (-not $script:cur) { return }
    if (-not (Test-PostGate)) { return }
    Set-Status 'Working on it...'; $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::Render)
    $d = Get-Draft $script:cur.Name
    if (-not $script:captionDirty -and -not ($d -and $d.caption -and $d.status -ne 'drafting')) {
        # Not drafted yet: start it if needed, and post the moment it is ready.
        if (-not $script:drafting.ContainsKey($script:cur.Path) -and -not ($d -and $d.status -eq 'drafting')) { Start-Draft $script:cur }
        $script:postWhenReady = $script:cur.Path; [void](Show-Draft)
        Set-Status 'Writing the caption. Posting starts when it is ready.'
        return
    }
    # Claude asked something: give one chance to answer before posting as is.
    if ($d -and $d.questions -and -not $d.answers -and $script:askedFor -ne $script:cur.Path) {
        $script:askedFor = $script:cur.Path
        Set-Status 'Claude has a question. Answer it, or press Post again.'
        return
    }
    Do-Post
})
(N 'AnswerButton').Add_Click({
    if (-not $script:cur) { return }
    $a = (N 'AnswerBox').Text.Trim(); if (-not $a) { Set-Status 'Type an answer first.'; return }
    $script:captionDirty = $false; Start-Draft $script:cur -Force -Answers $a
    (N 'AnswerBox').Text = ''; (N 'AskPanel').Visibility = 'Collapsed'
    (N 'DraftNote').Text = 'Thanks. Redrafting (about a minute)...'; Set-Status ''
})
(N 'WindowButton').Add_Click({
    $ap = Join-Path $PSScriptRoot 'TikTok-Autopilot.ps1'
    if (Test-Path $ap) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ap`" -Open" }
    Set-Status "Clip Studio's TikTok window is opening. If TikTok asks, sign in there once; it stays signed in."
})
(N 'RedraftButton').Add_Click({
    if (-not $script:cur) { return }
    $script:captionDirty = $false; Start-Draft $script:cur -Force
    (N 'DraftNote').Text = 'Writing a fresh caption (about a minute)...'; Set-Status ''
})
(N 'DoneButton').Add_Click({
    if (-not $script:cur) { return }
    $media.Stop(); $media.Source = $null
    New-Item -ItemType Directory -Force $doneDir | Out-Null
    $dest = Join-Path $doneDir $script:cur.Name
    if (Test-Path $dest) { $dest = Join-Path $doneDir ("{0} {1}{2}" -f [IO.Path]::GetFileNameWithoutExtension($script:cur.Name), (Get-Date -Format 'yyyyMMdd-HHmmss'), [IO.Path]::GetExtension($script:cur.Name)) }
    try {
        Move-Item -LiteralPath $script:cur.Path -Destination $dest -ErrorAction Stop
        $line = '"{0}","{1}","{2}"' -f (Get-Date -Format 's'), ([IO.Path]::GetFileName($dest) -replace '"', "'"), ((Get-CaptionText) -replace '"', "'" -replace '\r?\n', ' ')
        if (-not (Test-Path $historyFile)) { [IO.File]::WriteAllText($historyFile, "posted,file,caption`r`n", (New-Object Text.UTF8Encoding($false))) }
        [IO.File]::AppendAllText($historyFile, "$line`r`n", (New-Object Text.UTF8Encoding($false)))
        Write-Log "marked posted to TikTok: $([IO.Path]::GetFileName($dest))"
        Load-List
        Set-Status 'Marked posted. Next one is up.'
    } catch { Set-Status "Couldn't move the file: $($_.Exception.Message)" }
})
$win.Add_Closing({ Save-Prefs; try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } })
(N 'AutoOpen').IsChecked = [bool]$prefs.autoOpen
(N 'SoundOn').IsChecked = [bool]$prefs.sound
(N 'AutoPost').IsChecked = [bool]$prefs.autoPost
function Show-AutoParts { $on = [bool](N 'AutoPost').IsChecked; (N 'SoundOn').IsEnabled = $on; (N 'WindowButton').IsEnabled = $on }
Show-AutoParts
(N 'AutoPost').Add_Click({ Save-Prefs; Show-AutoParts; Set-Status $(if ((N 'AutoPost').IsChecked) { 'Post for me is on. At your own risk.' } else { 'Post for me is off. You finish on TikTok.' }) 'On: Clip Studio posts through its own TikTok window. TikTok does not allow this, so it could put your account at risk. Off: Post copies the caption and opens TikTok for you to finish.' })
(N 'SoundOn').Add_Click({ Save-Prefs })
(N 'AutoOpen').Add_Click({ Save-Prefs; Set-Status $(if ((N 'AutoOpen').IsChecked) { 'Opens by itself when a clip is ready.' } else { 'Open it from the Post tab.' }) })

# To draw the page with a chosen clip up:  $env:CLIP_PREVIEW_CLIP = '3'  (the third in the queue), and with
# $env:CLIP_PREVIEW_OPEN = '1' as it looks once Post has been pressed on it (the rule's answer; nothing is posted).
function Show-PreviewPick {
    $n = 0; if (-not [int]::TryParse([string]$env:CLIP_PREVIEW_CLIP, [ref]$n) -or $n -lt 1 -or $n -gt (N 'List').Items.Count) { return }
    (N 'List').SelectedIndex = $n - 1; if ($env:CLIP_PREVIEW_OPEN) { [void](Test-PostGate) }
}
# Keep the list up to date while the window is open: new clips appear and the window comes to the front.
$watch = New-Object Windows.Threading.DispatcherTimer
$watch.Interval = [TimeSpan]::FromSeconds(3)
$watch.Add_Tick({
    Check-Posting
    # Drafts: show one as soon as it lands, post it if you already clicked Post, and pre-draft the rest one at a time.
    if ($script:cur -and -not $script:posting) {
        $wasPending = $script:drafting.ContainsKey($script:cur.Path)
        [void](Test-Drafting)
        $ready = Show-Draft
        if ($ready -and $script:postWhenReady -eq $script:cur.Path) { $script:postWhenReady = $null; Do-Post }
        elseif ($wasPending -and -not $ready -and -not $script:drafting.ContainsKey($script:cur.Path)) { (N 'DraftNote').Text = 'No draft came back. Redraft, or write it yourself.' }
    }
    if (-not (Test-Drafting) -and $script:queue) {
        $next = $script:queue | Where-Object { $_.Gate.Ok } | Where-Object { $d = Get-Draft $_.Name; -not ($d -and $d.caption) -and -not ($d -and $d.status -eq 'drafting' -and ((Get-Date) - [datetime]$d.started).TotalMinutes -lt 6) } | Select-Object -First 1
        if ($next) { Start-Draft $next }
    }
    $q2 = @(Get-Queue); $now = ($q2 | ForEach-Object Path) -join '|'; $gnow = ($q2 | ForEach-Object { [string]$_.Gate.Line }) -join '|'
    if ($now -ne $script:sig -or $gnow -ne $script:gateSig) {
        $added = @(($now -split '\|') | Where-Object { $_ -and -not (($script:sig -split '\|') -contains $_) }).Count
        $keep = if ($script:cur) { $script:cur.Path } else { $null }
        if ($keep -and -not (Test-Path -LiteralPath $keep)) { $keep = $null }
        if (-not $keep) { $media.Stop(); $media.Source = $null }
        Load-List $keep
        if ($added) { Set-Status "$added new clip$(if ($added -gt 1) { 's' }) added to the queue."; if (-not $Embedded) { $win.Activate() | Out-Null } }
    }
})
if (-not $Preview) { $watch.Start() }

Load-List
if ($Embedded) {
    # Hand the page to Clip Studio; it shows it under the Post tab.
    $root = N 'Root'; $page = N 'Page'; $root.Children.Remove($page); $page.Margin = New-Object Windows.Thickness 0
    $script:PageContent = $page
    function Enter-Page { $keep = if ($script:cur) { $script:cur.Path } else { $null }; if ($keep -and -not (Test-Path -LiteralPath $keep)) { $keep = $null }; Load-List $keep; $watch.Start(); Show-PreviewPick }
    function Leave-Page { Save-Prefs; try { $media.Pause() } catch { Add-SilentError $_ }; $watch.Stop() }
    function Close-Page { Save-Prefs; $watch.Stop(); try { $media.Stop(); $media.Close() } catch { Add-SilentError $_ } }
    return
}
if ($Preview) {
    $win.Show(); $media.Pause()
    if ($env:CLIP_POST_TEST_STATUS) { Set-Status $env:CLIP_POST_TEST_STATUS }   # lets a test render check the layout with a long message
    $win.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$win.ActualWidth, [int]$win.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($win); $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($Preview); $enc.Save($fs); $fs.Close(); $win.Close(); return
}
[void]$win.ShowDialog()
